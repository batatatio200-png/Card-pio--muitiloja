-- DRAFT / isolated-lab only. Append-only operator-confirmed payment entries and
-- atomic cancellation/release for the private trade-credit experiment.
-- p_record_trade_payment is an owner/admin attestation that an external payment
-- was manually received/verified (cash, Pix, etc.). It is NOT a payment provider,
-- webhook, bank reconciliation, or proof-of-payment integration.

alter table public.store_trade_receivables
  add constraint store_trade_receivables_scope_id_unique unique (store_id, customer_id, id);

create table public.store_trade_payments (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  customer_id uuid not null,
  receivable_id uuid not null,
  trade_order_id uuid not null,
  amount numeric(12,2) not null check (amount > 0 and amount <= 999999.99),
  idempotency_key text not null check (length(trim(idempotency_key)) between 1 and 128),
  recorded_by uuid not null references auth.users(id) on delete restrict,
  operator_attestation text not null default 'manual_external_receipt_confirmed'
    check (operator_attestation = 'manual_external_receipt_confirmed'),
  created_at timestamptz not null default now(),
  foreign key (store_id, customer_id, trade_order_id)
    references public.store_trade_orders(store_id, customer_id, id) on delete restrict,
  foreign key (store_id, customer_id, receivable_id)
    references public.store_trade_receivables(store_id, customer_id, id) on delete restrict,
  unique (store_id, customer_id, idempotency_key),
  unique (store_id, customer_id, id),
  check (length(trim(idempotency_key)) > 0)
);

create index store_trade_payments_receivable_idx
  on public.store_trade_payments(store_id, customer_id, receivable_id, created_at);

alter table public.store_trade_payments enable row level security;
revoke all on public.store_trade_payments from public, anon, authenticated;

create policy trade_payments_read_scoped on public.store_trade_payments
for select to authenticated using (
  public.is_store_admin(store_id) or exists (
    select 1 from public.store_trade_customers c
    where c.store_id = store_trade_payments.store_id
      and c.id = store_trade_payments.customer_id
      and c.user_id = auth.uid()
      and c.approval_status = 'approved'
  )
);
grant select on public.store_trade_payments to authenticated;

create or replace function public.trade_record_payment(
  p_store_id uuid,
  p_receivable_id uuid,
  p_amount numeric,
  p_idempotency_key text,
  p_confirmed_external_receipt boolean
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_customer_id uuid;
  v_terms_id uuid;
  v_receivable public.store_trade_receivables%rowtype;
  v_order public.store_trade_orders%rowtype;
  v_existing public.store_trade_payments%rowtype;
  v_payment_id uuid;
  v_paid numeric(12,2);
  v_reserved numeric(12,2);
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_store_id is null or p_receivable_id is null
     or p_amount is null or p_amount <= 0 or p_amount > 999999.99
     or p_amount <> round(p_amount, 2)
     or p_idempotency_key is null
     or length(trim(p_idempotency_key)) not between 1 and 128
     or p_confirmed_external_receipt is distinct from true then
    raise exception 'invalid payment request; explicit external-receipt confirmation required' using errcode = '22023';
  end if;
  if not public.is_store_admin(p_store_id) then
    raise exception 'store owner/admin required' using errcode = '42501';
  end if;

  -- Resolve the store-scoped customer before taking locks. Every lifecycle RPC
  -- locks the per-customer terms row, then receivable, then order, in that order.
  select r.customer_id into v_customer_id
  from public.store_trade_receivables r
  where r.id = p_receivable_id and r.store_id = p_store_id;
  if not found then
    raise exception 'receivable not found for store' using errcode = 'P0002';
  end if;
  select t.id into v_terms_id
  from public.store_trade_credit_terms t
  where t.store_id = p_store_id and t.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'credit terms not configured' using errcode = '55000';
  end if;

  select r.* into v_receivable
  from public.store_trade_receivables r
  where r.id = p_receivable_id and r.store_id = p_store_id
    and r.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'receivable not found for store' using errcode = 'P0002';
  end if;
  select o.* into v_order
  from public.store_trade_orders o
  where o.id = v_receivable.trade_order_id and o.store_id = p_store_id
    and o.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'order/receivable scope mismatch' using errcode = '55000';
  end if;

  -- Retry only returns the already-recorded payment if both target and amount
  -- match. Reusing a key for another payment is a hard conflict, not a new row.
  select p.* into v_existing
  from public.store_trade_payments p
  where p.store_id = p_store_id and p.customer_id = v_customer_id
    and p.idempotency_key = p_idempotency_key;
  if found then
    if v_existing.receivable_id <> p_receivable_id or v_existing.amount <> p_amount then
      raise exception 'idempotency key reused with different payment' using errcode = '23505';
    end if;
    return v_existing.id;
  end if;
  if v_receivable.status <> 'open' or v_order.status <> 'reserved' then
    raise exception 'only an open reserved order can receive payment' using errcode = '55000';
  end if;

  select coalesce(sum(p.amount), 0) into v_paid
  from public.store_trade_payments p
  where p.store_id = p_store_id and p.customer_id = v_customer_id
    and p.receivable_id = p_receivable_id;
  if v_paid < 0 or v_paid + p_amount > v_receivable.amount then
    raise exception 'payment exceeds remaining receivable balance' using errcode = '23514';
  end if;
  select coalesce(sum(l.delta), 0) into v_reserved
  from public.store_trade_credit_ledger l
  where l.store_id = p_store_id and l.customer_id = v_customer_id
    and l.source_ref = v_order.id
    and l.entry_type in ('reservation','payment','release');
  if v_reserved <> v_receivable.amount - v_paid then
    raise exception 'ledger/receivable balance requires review' using errcode = '55000';
  end if;

  insert into public.store_trade_payments
    (store_id, customer_id, receivable_id, trade_order_id, amount,
     idempotency_key, recorded_by)
  values
    (p_store_id, v_customer_id, p_receivable_id, v_order.id, p_amount,
     p_idempotency_key, v_user_id)
  returning id into v_payment_id;

  -- This append-only negative ledger line records reduced outstanding exposure;
  -- the positive reservation remains untouched in weekly usage accounting.
  insert into public.store_trade_credit_ledger
    (store_id, customer_id, entry_type, delta, idempotency_key,
     source_ref, week_start, memo, created_by)
  values
    (p_store_id, v_customer_id, 'payment', -p_amount,
     'trade-payment:' || p_idempotency_key, v_order.id, null,
     'Operator-attested external payment; manual receipt verification only', v_user_id);

  if v_paid + p_amount = v_receivable.amount then
    update public.store_trade_receivables set status = 'paid'
    where id = p_receivable_id and store_id = p_store_id and customer_id = v_customer_id;
    update public.store_trade_orders set status = 'paid'
    where id = v_order.id and store_id = p_store_id and customer_id = v_customer_id;
  end if;
  return v_payment_id;
end;
$$;

create or replace function public.trade_cancel_reserved_order(
  p_store_id uuid,
  p_order_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_customer_id uuid;
  v_terms_id uuid;
  v_order public.store_trade_orders%rowtype;
  v_receivable public.store_trade_receivables%rowtype;
  v_paid numeric(12,2);
  v_reservation numeric(12,2);
  v_release_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_store_id is null or p_order_id is null then
    raise exception 'invalid cancellation request' using errcode = '22023';
  end if;
  if not public.is_store_admin(p_store_id) then
    raise exception 'store owner/admin required' using errcode = '42501';
  end if;
  select o.customer_id into v_customer_id
  from public.store_trade_orders o
  where o.id = p_order_id and o.store_id = p_store_id;
  if not found then
    raise exception 'order not found for store' using errcode = 'P0002';
  end if;
  select t.id into v_terms_id
  from public.store_trade_credit_terms t
  where t.store_id = p_store_id and t.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'credit terms not configured' using errcode = '55000';
  end if;
  select r.* into v_receivable
  from public.store_trade_receivables r
  where r.trade_order_id = p_order_id and r.store_id = p_store_id
    and r.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'order receivable missing' using errcode = '55000';
  end if;
  select o.* into v_order
  from public.store_trade_orders o
  where o.id = p_order_id and o.store_id = p_store_id
    and o.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'order scope mismatch' using errcode = '55000';
  end if;

  select coalesce(sum(p.amount), 0) into v_paid
  from public.store_trade_payments p
  where p.store_id = p_store_id and p.customer_id = v_customer_id
    and p.receivable_id = v_receivable.id;
  if v_paid <> 0 then
    raise exception 'cannot cancel an order with any recorded payment' using errcode = '55000';
  end if;

  if v_order.status = 'cancelled' and v_receivable.status = 'cancelled' then
    select count(*) into v_release_count
    from public.store_trade_credit_ledger l
    where l.store_id = p_store_id and l.customer_id = v_customer_id
      and l.source_ref = p_order_id and l.entry_type = 'release'
      and l.idempotency_key = 'trade-cancel:' || p_order_id::text
      and l.delta = -v_receivable.amount;
    if v_release_count <> 1 then
      raise exception 'cancelled order release ledger requires review' using errcode = '55000';
    end if;
    return v_order.id;
  end if;
  if v_order.status <> 'reserved' or v_receivable.status <> 'open' then
    raise exception 'only an unpaid reserved order can be cancelled' using errcode = '55000';
  end if;

  select coalesce(sum(l.delta), 0) into v_reservation
  from public.store_trade_credit_ledger l
  where l.store_id = p_store_id and l.customer_id = v_customer_id
    and l.source_ref = p_order_id and l.entry_type = 'reservation';
  if v_reservation <> v_receivable.amount then
    raise exception 'reservation/receivable balance requires review' using errcode = '55000';
  end if;

  update public.store_trade_orders set status = 'cancelled'
  where id = p_order_id and store_id = p_store_id and customer_id = v_customer_id;
  update public.store_trade_receivables set status = 'cancelled'
  where id = v_receivable.id and store_id = p_store_id and customer_id = v_customer_id;
  insert into public.store_trade_credit_ledger
    (store_id, customer_id, entry_type, delta, idempotency_key,
     source_ref, week_start, memo, created_by)
  values
    (p_store_id, v_customer_id, 'release', -v_receivable.amount,
     'trade-cancel:' || p_order_id::text, p_order_id, null,
     'Reserved credit released by owner/admin order cancellation', v_user_id);
  return p_order_id;
end;
$$;

revoke all on function public.trade_record_payment(uuid,uuid,numeric,text,boolean) from public, anon;
revoke all on function public.trade_cancel_reserved_order(uuid,uuid) from public, anon;
grant execute on function public.trade_record_payment(uuid,uuid,numeric,text,boolean) to authenticated;
grant execute on function public.trade_cancel_reserved_order(uuid,uuid) to authenticated;
