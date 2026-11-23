-- Web Push pilot. Apply to TEST only; production rollout needs an approved worker trigger.
-- Private data is accessible only to service_role through the Edge Function.
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  store_id uuid references public.stores(id) on delete cascade,
  audience text not null check (audience in ('store_admin','waiter','platform_master')),
  endpoint_hash text not null unique,
  encrypted_subscription text not null,
  encryption_iv text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  revoked_at timestamptz,
  last_success_at timestamptz,
  constraint push_subscription_scope check (
    (audience = 'platform_master' and store_id is null) or
    (audience in ('store_admin','waiter') and store_id is not null)
  )
);
create index if not exists push_subscriptions_active_scope_idx
  on public.push_subscriptions(store_id, audience, user_id) where revoked_at is null;
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from public, anon, authenticated;
grant select, insert, update, delete on public.push_subscriptions to service_role;

create table if not exists public.push_outbox (
  id uuid primary key default gen_random_uuid(),
  event_type text not null check (event_type in ('order_created')),
  store_id uuid not null references public.stores(id) on delete cascade,
  dedupe_key text not null unique,
  payload jsonb not null,
  state text not null default 'pending' check (state in ('pending','processing','retry','sent','dead')),
  attempts integer not null default 0 check (attempts >= 0),
  available_at timestamptz not null default now(),
  locked_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
create index if not exists push_outbox_ready_idx on public.push_outbox(available_at, created_at) where state in ('pending','retry');
alter table public.push_outbox enable row level security;
revoke all on public.push_outbox from public, anon, authenticated;
grant select, insert, update, delete on public.push_outbox to service_role;

create table if not exists public.push_deliveries (
  event_id uuid not null references public.push_outbox(id) on delete cascade,
  subscription_id uuid not null references public.push_subscriptions(id) on delete cascade,
  state text not null default 'pending' check (state in ('pending','retry','sent','dead')),
  attempts integer not null default 0 check (attempts >= 0),
  last_error text,
  updated_at timestamptz not null default now(),
  primary key(event_id, subscription_id)
);
alter table public.push_deliveries enable row level security;
revoke all on public.push_deliveries from public, anon, authenticated;
grant select, insert, update, delete on public.push_deliveries to service_role;

create or replace function public.queue_order_created_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_store record;
begin
  select s.id, s.name, s.slug into v_store from public.stores s where s.id = new.store_id;
  if not found then return new; end if;
  insert into public.push_outbox(event_type, store_id, dedupe_key, payload)
  values (
    'order_created', v_store.id, 'order-created:' || new.id::text,
    jsonb_build_object(
      'title', left(coalesce(v_store.name, 'Sua loja') || ' — novo pedido', 100),
      'body', 'Um novo pedido chegou. Toque para abrir o painel.',
      'url', '/admin.html?loja=' || coalesce(v_store.slug, ''),
      'tag', 'order-created:' || new.id::text
    )
  ) on conflict (dedupe_key) do nothing;
  return new;
end;
$$;
revoke all on function public.queue_order_created_push() from public, anon, authenticated;
drop trigger if exists orders_queue_push_after_insert on public.orders;
create trigger orders_queue_push_after_insert after insert on public.orders
for each row execute function public.queue_order_created_push();

-- Atomic, retry-safe worker claim. Only the Edge Function's service_role may call it.
create or replace function public.claim_push_outbox(p_limit integer default 25)
returns setof public.push_outbox language plpgsql security definer set search_path = '' as $$
begin
  return query
  update public.push_outbox p
     set state = 'processing', locked_at = now(), attempts = p.attempts + 1
   where p.id in (
     select q.id from public.push_outbox q
      where (q.state in ('pending','retry') and q.available_at <= now())
         or (q.state = 'processing' and q.locked_at < now() - interval '5 minutes')
      order by q.created_at
      for update skip locked
      limit greatest(1, least(coalesce(p_limit,25),100))
   )
  returning p.*;
end;
$$;
revoke all on function public.claim_push_outbox(integer) from public, anon, authenticated;
grant execute on function public.claim_push_outbox(integer) to service_role;
