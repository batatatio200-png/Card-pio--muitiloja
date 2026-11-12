-- DRAFT / LAB-ONLY migration. Must not be applied to production or enabled publicly.
-- Separate credit orders: no changes to public orders, checkout, or payment RPCs.
-- First version accepts integer unit quantities only. Existing products table has no
-- sale_type; therefore products must be explicitly enabled for unit credit ordering.

alter table public.store_trade_catalog_items
  add column if not exists unit_order_enabled boolean not null default false;

create table public.store_trade_orders (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  placed_by uuid not null references auth.users(id) on delete restrict,
  idempotency_key text not null check (length(trim(idempotency_key)) between 1 and 128),
  request_fingerprint text not null check (request_fingerprint ~ '^[0-9a-f]{32}$'),
  status text not null default 'reserved' check (status in ('reserved','cancelled','paid')),
  subtotal numeric(12,2) not null check (subtotal > 0 and subtotal <= 999999.99),
  due_date date not null,
  timezone text not null default 'America/Sao_Paulo' check (timezone = 'America/Sao_Paulo'),
  created_at timestamptz not null default now(),
  foreign key (store_id, customer_id)
    references public.store_trade_customers(store_id, id) on delete restrict,
  unique (store_id, customer_id, id),
  unique (store_id, customer_id, idempotency_key)
);

create table public.store_trade_order_items (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  trade_order_id uuid not null,
  product_id uuid not null,
  product_name text not null,
  quantity integer not null check (quantity between 1 and 99),
  unit_price numeric(10,2) not null check (unit_price > 0),
  line_total numeric(12,2) not null check (line_total > 0 and line_total <= 999999.99),
  created_at timestamptz not null default now(),
  foreign key (store_id, customer_id, trade_order_id)
    references public.store_trade_orders(store_id, customer_id, id) on delete restrict,
  foreign key (store_id, product_id)
    references public.products(store_id, id) on delete restrict,
  check (line_total = round(quantity * unit_price, 2))
);

create table public.store_trade_receivables (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  trade_order_id uuid not null,
  amount numeric(12,2) not null check (amount > 0 and amount <= 999999.99),
  due_date date not null,
  status text not null default 'open' check (status in ('open','cancelled','paid')),
  created_at timestamptz not null default now(),
  foreign key (store_id, customer_id, trade_order_id)
    references public.store_trade_orders(store_id, customer_id, id) on delete restrict,
  unique (store_id, customer_id, trade_order_id)
);

create index store_trade_orders_customer_date_idx
  on public.store_trade_orders(store_id, customer_id, created_at desc);
create index store_trade_receivables_customer_due_idx
  on public.store_trade_receivables(store_id, customer_id, status, due_date);
create index store_trade_order_items_order_idx
  on public.store_trade_order_items(store_id, customer_id, trade_order_id);

alter table public.store_trade_orders enable row level security;
alter table public.store_trade_order_items enable row level security;
alter table public.store_trade_receivables enable row level security;
revoke all on public.store_trade_orders, public.store_trade_order_items,
  public.store_trade_receivables from public, anon, authenticated;
grant select on public.store_trade_orders, public.store_trade_order_items,
  public.store_trade_receivables to authenticated;

create policy trade_orders_read_scoped on public.store_trade_orders
for select to authenticated using (
  public.is_store_admin(store_id) or exists (
    select 1 from public.store_trade_customers c
    where c.store_id = store_trade_orders.store_id
      and c.id = store_trade_orders.customer_id
      and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  )
);
create policy trade_order_items_read_scoped on public.store_trade_order_items
for select to authenticated using (
  public.is_store_admin(store_id) or exists (
    select 1 from public.store_trade_customers c
    where c.store_id = store_trade_order_items.store_id
      and c.id = store_trade_order_items.customer_id
      and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  )
);
create policy trade_receivables_read_scoped on public.store_trade_receivables
for select to authenticated using (
  public.is_store_admin(store_id) or exists (
    select 1 from public.store_trade_customers c
    where c.store_id = store_trade_receivables.store_id
      and c.id = store_trade_receivables.customer_id
      and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  )
);

-- Intentionally schema-only: no RPC can create an order, reserve credit, mark a
-- receivable paid/cancelled, or mutate the ledger. All new objects have no client
-- write grants or write policies. A reviewed atomic lifecycle must be added later.
