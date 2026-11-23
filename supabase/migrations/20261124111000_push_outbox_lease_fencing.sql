-- TEST-only correction for the Web Push worker lease. No customer/order changes.
alter table public.push_outbox
  add column if not exists lease_token uuid,
  add column if not exists lease_until timestamptz;

-- Normalize any interrupted pilot leases. There are no live pushes/scheduler in TEST.
update public.push_outbox
   set lease_token = case when state = 'processing' then coalesce(lease_token, gen_random_uuid()) else null end,
       lease_until = case when state = 'processing' then coalesce(lease_until, locked_at + interval '5 minutes', now() - interval '1 second') else null end,
       locked_at = case when state = 'processing' then coalesce(locked_at, now() - interval '5 minutes' + interval '1 second') else null end;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'push_outbox_processing_lease_check') then
    alter table public.push_outbox add constraint push_outbox_processing_lease_check
      check (state <> 'processing' or (lease_token is not null and lease_until is not null));
  end if;
end $$;

create or replace function public.claim_push_outbox(p_limit integer default 25)
returns setof public.push_outbox
language plpgsql security definer set search_path = '' as $$
begin
  return query
  update public.push_outbox p
     set state = 'processing',
         locked_at = now(),
         lease_until = now() + interval '5 minutes',
         lease_token = gen_random_uuid(),
         attempts = p.attempts + 1
   where p.id in (
     select q.id from public.push_outbox q
      where (q.state in ('pending','retry') and q.available_at <= now())
         or (q.state = 'processing' and q.lease_until <= now())
      order by q.created_at
      for update skip locked
      limit greatest(1, least(coalesce(p_limit,25),100))
   )
  returning p.*;
end;
$$;

create or replace function public.push_outbox_lease_is_current(p_event_id uuid, p_lease_token uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.push_outbox p
     where p.id = p_event_id and p.state = 'processing'
       and p.lease_token = p_lease_token and p.lease_until > now()
  );
$$;

revoke all on function public.claim_push_outbox(integer) from public, anon, authenticated;
grant execute on function public.claim_push_outbox(integer) to service_role;
revoke all on function public.push_outbox_lease_is_current(uuid, uuid) from public, anon, authenticated;
grant execute on function public.push_outbox_lease_is_current(uuid, uuid) to service_role;
