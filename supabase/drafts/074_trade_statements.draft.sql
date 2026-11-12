-- DRAFT / lab only. Creates immutable informational statements for private trade
-- receivables. This is NOT a Brazilian fiscal invoice (NF-e/NFS-e) or payment.
-- No public checkout, external payment integration, email, or production changes.

create table public.store_trade_statements (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  trade_order_id uuid not null,
  receivable_id uuid not null,
  statement_ref text not null unique,
  snapshot jsonb not null check (jsonb_typeof(snapshot) = 'object'),
  issued_at timestamptz not null default now(),
  foreign key (store_id, customer_id, trade_order_id)
    references public.store_trade_orders(store_id, customer_id, id) on delete restrict,
  foreign key (store_id, customer_id, trade_order_id, receivable_id)
    references public.store_trade_receivables(store_id, customer_id, trade_order_id, id) on delete restrict,
  unique (store_id, customer_id, receivable_id),
  unique (store_id, customer_id, id)
);

create index store_trade_statements_customer_issued_idx
  on public.store_trade_statements(store_id, customer_id, issued_at desc);

alter table public.store_trade_statements enable row level security;
revoke all on public.store_trade_statements from public, anon, authenticated;
grant select on public.store_trade_statements to authenticated;

create policy trade_statements_read_scoped on public.store_trade_statements
for select to authenticated using (
  public.is_store_admin(store_id) or exists (
    select 1 from public.store_trade_customers c
    where c.store_id = store_trade_statements.store_id
      and c.id = store_trade_statements.customer_id
      and c.user_id = (select auth.uid())
      and c.approval_status = 'approved'
  )
);

create or replace function public.trade_statement_issue_for_receivable()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.store_trade_orders%rowtype;
  v_customer public.store_trade_customers%rowtype;
  v_store public.stores%rowtype;
  v_lines jsonb;
  v_ref text;
begin
  select o.* into v_order from public.store_trade_orders o
  where o.id = new.trade_order_id and o.store_id = new.store_id
    and o.customer_id = new.customer_id;
  if not found then raise exception 'statement order scope not found' using errcode = '55000'; end if;

  select c.* into v_customer from public.store_trade_customers c
  where c.id = new.customer_id and c.store_id = new.store_id;
  if not found then raise exception 'statement customer scope not found' using errcode = '55000'; end if;

  select s.* into v_store from public.stores s where s.id = new.store_id;
  if not found then raise exception 'statement store scope not found' using errcode = '55000'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'product_id', i.product_id,
    'description', i.product_name,
    'quantity', i.quantity,
    'unit_price', i.unit_price,
    'line_total', i.line_total
  ) order by i.id), '[]'::jsonb)
  into v_lines
  from public.store_trade_order_items i
  where i.store_id = new.store_id and i.customer_id = new.customer_id
    and i.trade_order_id = new.trade_order_id;
  if jsonb_array_length(v_lines) = 0 then raise exception 'statement requires order items' using errcode = '55000'; end if;

  v_ref := 'COB-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into public.store_trade_statements
    (store_id, customer_id, trade_order_id, receivable_id, statement_ref, snapshot)
  values (
    new.store_id, new.customer_id, new.trade_order_id, new.id, v_ref,
    jsonb_build_object(
      'document_type', 'informational_private_charge_statement',
      'not_a_fiscal_invoice', true,
      'statement_ref', v_ref,
      'store_name', v_store.name,
      'customer_name', v_customer.display_name,
      'customer_type', v_customer.customer_type,
      'order_id', v_order.id,
      'order_date', v_order.created_at,
      'issued_at', now(),
      'due_date', new.due_date,
      'timezone', v_order.timezone,
      'currency', 'BRL',
      'amount', new.amount,
      'items', v_lines
    )
  );
  return new;
end;
$$;
revoke all on function public.trade_statement_issue_for_receivable() from public, anon, authenticated;

create trigger trade_statement_on_receivable_insert
  after insert on public.store_trade_receivables
  for each row execute function public.trade_statement_issue_for_receivable();

create or replace function public.trade_statement_reject_mutation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'trade statements are immutable; issue a separate correction record' using errcode = '55000';
end;
$$;
revoke all on function public.trade_statement_reject_mutation() from public, anon, authenticated;
create trigger trade_statements_immutable
  before update or delete on public.store_trade_statements
  for each row execute function public.trade_statement_reject_mutation();
