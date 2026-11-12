-- DRAFT ONLY — do not apply to production.
-- Initial schema foundation for the store-scoped B2B / customer-credit portal.
-- No checkout/order RPC, invoice issuance, credit reservation, or payment path is
-- created here. Direct client writes to the ledger are intentionally prohibited.
-- See docs/customer-credit-invoicing-proposal.md before any future migration.

-- Approved, per-customer invitation records are created before the customer signs
-- up. The opaque link token itself is NEVER persisted here, only its hash. A
-- separate authenticated claim RPC must validate the hash and bind auth.uid() to
-- this invitation; a link alone never authorizes reads or orders. No client grants
-- or RLS policy are added for this table in this draft.
create table public.store_trade_invites (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  recipient_email text not null check (length(trim(recipient_email)) > 3),
  customer_type text not null check (customer_type in ('pf','cnpj')),
  display_name text not null check (length(trim(display_name)) > 0),
  token_hash text not null unique check (length(token_hash) >= 64),
  status text not null default 'approved'
    check (status in ('approved','claimed','revoked','expired')),
  expires_at timestamptz not null,
  invited_by uuid not null references auth.users(id) on delete restrict,
  claimed_by uuid references auth.users(id) on delete restrict,
  customer_id uuid,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  unique (store_id, id),
  check (
    (status = 'claimed' and claimed_by is not null and customer_id is not null and claimed_at is not null) or
    (status <> 'claimed' and claimed_by is null and customer_id is null and claimed_at is null)
  )
);

-- No client inserts: a future one-time invite claim RPC must provision the row.
create table public.store_trade_customers (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  customer_type text not null check (customer_type in ('pf','cnpj')),
  display_name text not null check (length(trim(display_name)) > 0),
  email text,
  approval_status text not null default 'pending'
    check (approval_status in ('pending','approved','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (store_id, user_id),
  unique (store_id, id)
);

alter table public.store_trade_invites
  add constraint store_trade_invites_customer_fk
  foreign key (store_id, customer_id)
  references public.store_trade_customers(store_id, id) on delete cascade;

create table public.store_trade_credit_terms (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  enabled boolean not null default false,
  overall_limit numeric(12,2) not null default 0 check (overall_limit >= 0),
  weekly_limit numeric(12,2) not null default 0 check (weekly_limit >= 0 and weekly_limit <= overall_limit),
  due_frequency text not null default 'monthly'
    check (due_frequency in ('daily','weekly','monthly')),
  -- Daily: null; weekly: ISO weekday 1..7 (Mon..Sun); monthly: 1..31.
  due_day smallint,
  payment_term_days smallint not null default 0 check (payment_term_days between 0 and 365),
  timezone text not null default 'America/Sao_Paulo'
    check (timezone = 'America/Sao_Paulo'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (store_id, customer_id),
  foreign key (store_id, customer_id)
    references public.store_trade_customers(store_id, id) on delete cascade,
  check (
    (due_frequency = 'daily' and due_day is null) or
    (due_frequency = 'weekly' and due_day between 1 and 7) or
    (due_frequency = 'monthly' and due_day between 1 and 31)
  )
);

create table public.store_trade_catalog_items (
  store_id uuid not null,
  customer_id uuid not null,
  product_id uuid not null,
  is_visible boolean not null default true,
  price_mode text not null default 'standard'
    check (price_mode in ('standard','fixed','discount_percent')),
  fixed_price numeric(10,2),
  discount_percent numeric(5,2),
  updated_at timestamptz not null default now(),
  primary key (store_id, customer_id, product_id),
  foreign key (store_id, customer_id)
    references public.store_trade_customers(store_id, id) on delete cascade,
  foreign key (store_id, product_id)
    references public.products(store_id, id) on delete cascade,
  check (fixed_price is null or fixed_price >= 0),
  check (discount_percent is null or discount_percent between 0 and 100),
  check (
    (price_mode = 'standard' and fixed_price is null and discount_percent is null) or
    (price_mode = 'fixed' and fixed_price is not null and discount_percent is null) or
    (price_mode = 'discount_percent' and fixed_price is null and discount_percent is not null)
  )
);

-- Append-only accounting foundation. Positive delta increases reserved/outstanding
-- exposure; negative delta releases exposure / records payment. Idempotency is
-- per customer/store. Writers must be added only through a reviewed, atomic server
-- RPC that locks the credit terms row and checks both limits before inserting.
create table public.store_trade_credit_ledger (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  entry_type text not null
    check (entry_type in ('reservation','purchase','payment','release','adjustment')),
  delta numeric(12,2) not null check (delta <> 0),
  idempotency_key text not null check (length(trim(idempotency_key)) > 0),
  source_ref uuid,
  -- Period key for weekly-limit accounting, derived server-side in São Paulo time.
  week_start date,
  memo text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (store_id, customer_id)
    references public.store_trade_customers(store_id, id) on delete cascade,
  unique (store_id, customer_id, idempotency_key),
  check (
    (entry_type in ('reservation','purchase') and delta > 0) or
    (entry_type in ('payment','release') and delta < 0) or
    (entry_type = 'adjustment')
  ),
  check (week_start is null or extract(isodow from week_start) = 1)
);

-- Invitation hashes are private server-side data. They are created, claimed, and
-- revoked only through reviewed SECURITY DEFINER RPCs; clients get no table access.
alter table public.store_trade_invites enable row level security;
revoke all on public.store_trade_invites from public, anon, authenticated;

create index store_trade_customers_user_idx
  on public.store_trade_customers(user_id, store_id);
create index store_trade_ledger_period_idx
  on public.store_trade_credit_ledger(store_id, customer_id, week_start);

create or replace function public.is_approved_trade_customer(p_store_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.store_trade_customers c
    where c.store_id = p_store_id
      and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  );
$$;

revoke all on function public.is_approved_trade_customer(uuid) from public, anon;
grant execute on function public.is_approved_trade_customer(uuid) to authenticated;

alter table public.store_trade_customers enable row level security;
alter table public.store_trade_credit_terms enable row level security;
alter table public.store_trade_catalog_items enable row level security;
alter table public.store_trade_credit_ledger enable row level security;

grant select, update, delete on public.store_trade_customers to authenticated;
grant select, insert, update, delete on
  public.store_trade_credit_terms, public.store_trade_catalog_items to authenticated;
revoke insert on public.store_trade_customers from public, anon, authenticated;
-- No direct customer-row inserts: customers are provisioned only by an atomic,
-- one-time invitation claim RPC after verifying the invite and auth.uid().
grant select on public.store_trade_credit_ledger to authenticated;
revoke insert, update, delete on public.store_trade_credit_ledger from anon, authenticated;

create policy trade_customers_read_scoped on public.store_trade_customers
for select to authenticated
using (user_id = auth.uid() or public.is_store_admin(store_id));
create policy trade_customers_admin_update on public.store_trade_customers
for update to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));
create policy trade_customers_admin_delete on public.store_trade_customers
for delete to authenticated using (public.is_store_admin(store_id));

create policy trade_terms_admin_manage on public.store_trade_credit_terms
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));
create policy trade_terms_customer_read on public.store_trade_credit_terms
for select to authenticated
using (public.is_approved_trade_customer(store_id) and exists (
  select 1 from public.store_trade_customers c
  where c.id = store_trade_credit_terms.customer_id
    and c.store_id = store_trade_credit_terms.store_id
    and c.user_id = auth.uid()
));

create policy trade_catalog_admin_manage on public.store_trade_catalog_items
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));
create policy trade_catalog_customer_read on public.store_trade_catalog_items
for select to authenticated
using (public.is_approved_trade_customer(store_id) and exists (
  select 1 from public.store_trade_customers c
  where c.id = store_trade_catalog_items.customer_id
    and c.store_id = store_trade_catalog_items.store_id
    and c.user_id = auth.uid()
) and is_visible = true);

create policy trade_ledger_scoped_read on public.store_trade_credit_ledger
for select to authenticated
using (
  public.is_store_admin(store_id) or
  (public.is_approved_trade_customer(store_trade_credit_ledger.store_id) and exists (
    select 1 from public.store_trade_customers c
    where c.id = store_trade_credit_ledger.customer_id
      and c.store_id = store_trade_credit_ledger.store_id
      and c.user_id = auth.uid()
  ))
);
-- No client ledger write policy. Atomic server-side reservation/payment RPC is a
-- prerequisite to any operational use; this draft deliberately does not add one.
