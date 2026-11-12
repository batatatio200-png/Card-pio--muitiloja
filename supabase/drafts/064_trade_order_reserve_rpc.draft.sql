-- DRAFT / isolated-lab only. Never apply to production.
-- Atomic authenticated credit-order reservation. No payment/release/cancel lifecycle.
-- Unit eligibility is explicit and opt-in: product.trade_sale_type must be set to
-- 'unit' AND customer catalog unit_order_enabled must be true. NULL/weight rejects.

-- Existing products schema has no sale-type marker; NULL deliberately means
-- unknown and therefore not eligible for this credit-only unit-order RPC.
alter table public.products
  add column if not exists trade_sale_type text
    check (trade_sale_type is null or trade_sale_type in ('unit','weight'));

-- Store the canonical JSON payload itself rather than a short hash: idempotency
-- comparison then has no hash-collision ambiguity. Orders were empty at 063.
alter table public.store_trade_orders
  drop constraint if exists store_trade_orders_request_fingerprint_check;
alter table public.store_trade_orders
  add constraint store_trade_orders_request_fingerprint_check
    check (length(request_fingerprint) between 2 and 8192);

-- No row may silently imply reservation/receivable state without an explicit
-- atomic lifecycle writer. This migration's RPC supplies both values itself.
alter table public.store_trade_orders alter column status drop default;
alter table public.store_trade_receivables alter column status drop default;

create or replace function public.trade_order_reserve(
  p_store_id uuid,
  p_idempotency_key text,
  p_items jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_customer_id uuid;
  v_terms public.store_trade_credit_terms%rowtype;
  v_existing public.store_trade_orders%rowtype;
  v_fingerprint text;
  v_canonical jsonb;
  v_item_count integer;
  v_unique_count integer;
  v_item record;
  v_price numeric(10,2);
  v_line_total numeric(12,2);
  v_subtotal numeric(12,2) := 0;
  v_lines jsonb := '[]'::jsonb;
  v_order_id uuid;
  v_local_date date;
  v_due_base date;
  v_due_date date;
  v_week_start date;
  v_outstanding numeric(12,2);
  v_weekly_spend numeric(12,2);
  v_month_start date;
  v_due_day date;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_store_id is null
     or p_idempotency_key is null
     or length(trim(p_idempotency_key)) not between 1 and 128
     or p_items is null
     or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) not between 1 and 50 then
    raise exception 'invalid order request' using errcode = '22023';
  end if;

  -- Reject any fields beyond product_id + quantity, non-integer quantities,
  -- malformed UUIDs, and duplicate products before computing the fingerprint.
  if exists (
    select 1
    from jsonb_array_elements(p_items) e(value)
    where case when jsonb_typeof(e.value) = 'object' then
      (select count(*) from jsonb_object_keys(e.value)) <> 2
       or not (e.value ? 'product_id')
       or not (e.value ? 'quantity')
       or jsonb_typeof(e.value->'product_id') <> 'string'
       or jsonb_typeof(e.value->'quantity') <> 'number'
       or (e.value->>'quantity') !~ '^(?:[1-9]|[1-9][0-9])$'
    else true end
  ) then
    raise exception 'items must contain only product_id and integer quantity 1..99' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) e(value)
    where (e.value->>'product_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ) then
    raise exception 'invalid product id' using errcode = '22023';
  end if;

  select count(*), count(distinct (e.value->>'product_id')::uuid)
    into v_item_count, v_unique_count
  from jsonb_array_elements(p_items) e(value);
  if v_item_count <> v_unique_count then
    raise exception 'duplicate products are not allowed' using errcode = '22023';
  end if;

  select jsonb_agg(jsonb_build_object(
           'product_id', (e.value->>'product_id')::uuid,
           'quantity', (e.value->>'quantity')::integer
         ) order by (e.value->>'product_id')::uuid)
    into v_canonical
  from jsonb_array_elements(p_items) e(value);
  v_fingerprint := v_canonical::text;

  -- Customer identity comes only from auth.uid(); terms row serializes every
  -- order for this customer, including idempotency and concurrent limit checks.
  select c.id into v_customer_id
  from public.store_trade_customers c
  where c.store_id = p_store_id
    and c.user_id = v_user_id
    and c.approval_status = 'approved';
  if not found then
    raise exception 'approved customer required' using errcode = '42501';
  end if;

  select t.* into v_terms
  from public.store_trade_credit_terms t
  where t.store_id = p_store_id and t.customer_id = v_customer_id
  for update;
  if not found then
    raise exception 'credit terms not configured' using errcode = '22023';
  end if;
  -- Same key + canonical payload returns the original order. Different payload
  -- under the same key is an explicit conflict. No second ledger entry is added.
  select o.* into v_existing
  from public.store_trade_orders o
  where o.store_id = p_store_id and o.customer_id = v_customer_id
    and o.idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_fingerprint <> v_fingerprint then
      raise exception 'idempotency key reused with different payload' using errcode = '23505';
    end if;
    return v_existing.id;
  end if;
  if not v_terms.enabled or v_terms.overall_limit <= 0 or v_terms.weekly_limit <= 0 then
    raise exception 'credit ordering is disabled' using errcode = '42501';
  end if;

  -- Price/availability are read from the server-side product and customer
  -- catalog, never accepted from the client. Locks hold through order commit.
  for v_item in
    select (e.value->>'product_id')::uuid as product_id,
           (e.value->>'quantity')::integer as quantity,
           p.name as product_name,
           p.price as base_price,
           p.trade_sale_type,
           p.is_available,
           c.is_visible,
           c.unit_order_enabled,
           c.price_mode,
           c.fixed_price,
           c.discount_percent
    from jsonb_array_elements(v_canonical) e(value)
    join public.products p
      on p.id = (e.value->>'product_id')::uuid and p.store_id = p_store_id
    join public.store_trade_catalog_items c
      on c.store_id = p_store_id and c.customer_id = v_customer_id
     and c.product_id = p.id
    order by p.id
    for share of p, c
  loop
    if v_item.trade_sale_type is distinct from 'unit'
       or not v_item.unit_order_enabled
       or not v_item.is_visible
       or not v_item.is_available then
      raise exception 'product is not eligible for credit ordering' using errcode = '22023';
    end if;
    if v_item.price_mode = 'standard' then
      v_price := round(v_item.base_price, 2);
    elsif v_item.price_mode = 'fixed' then
      v_price := round(v_item.fixed_price, 2);
    elsif v_item.price_mode = 'discount_percent' then
      v_price := round(v_item.base_price * (1 - v_item.discount_percent / 100), 2);
    else
      raise exception 'invalid catalog pricing mode' using errcode = '22023';
    end if;
    if v_price is null or v_price <= 0 then
      raise exception 'effective product price must be positive' using errcode = '22023';
    end if;
    v_line_total := round(v_price * v_item.quantity, 2);
    v_subtotal := v_subtotal + v_line_total;
    if v_subtotal > 999999.99 then
      raise exception 'order total exceeds supported maximum' using errcode = '22023';
    end if;
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_item.product_id,
      'product_name', v_item.product_name,
      'quantity', v_item.quantity,
      'unit_price', v_price,
      'line_total', v_line_total
    ));
  end loop;
  if jsonb_array_length(v_lines) <> v_item_count then
    raise exception 'one or more products are not in this customer catalog' using errcode = '22023';
  end if;

  v_local_date := (now() at time zone 'America/Sao_Paulo')::date;
  -- Due-date interpretation: first add payment_term_days to the current date in
  -- São Paulo; then daily uses that date, weekly uses the configured weekday on
  -- or after it, and monthly uses the configured day (clamped to month end) on
  -- or after it. This avoids a due date earlier than the configured term.
  v_due_base := v_local_date + v_terms.payment_term_days;
  if v_terms.due_frequency = 'daily' then
    v_due_date := v_due_base;
  elsif v_terms.due_frequency = 'weekly' then
    v_due_date := v_due_base + ((v_terms.due_day - extract(isodow from v_due_base)::integer + 7) % 7);
  elsif v_terms.due_frequency = 'monthly' then
    v_month_start := date_trunc('month', v_due_base)::date;
    v_due_day := v_month_start + (least(v_terms.due_day, extract(day from ((v_month_start + interval '1 month') - interval '1 day'))::integer) - 1);
    if v_due_day < v_due_base then
      v_month_start := (v_month_start + interval '1 month')::date;
      v_due_day := v_month_start + (least(v_terms.due_day, extract(day from ((v_month_start + interval '1 month') - interval '1 day'))::integer) - 1);
    end if;
    v_due_date := v_due_day;
  else
    raise exception 'invalid due schedule' using errcode = '22023';
  end if;

  v_week_start := date_trunc('week', now() at time zone 'America/Sao_Paulo')::date;
  select coalesce(sum(l.delta), 0) into v_outstanding
  from public.store_trade_credit_ledger l
  where l.store_id = p_store_id and l.customer_id = v_customer_id
    and l.entry_type in ('reservation','purchase','payment','release');
  if v_outstanding < 0 then
    raise exception 'credit ledger balance requires review' using errcode = '55000';
  end if;
  select coalesce(sum(l.delta), 0) into v_weekly_spend
  from public.store_trade_credit_ledger l
  where l.store_id = p_store_id and l.customer_id = v_customer_id
    and l.week_start = v_week_start and l.delta > 0
    and l.entry_type in ('reservation','purchase');
  -- Payments/releases never reduce this week's positive usage; those entries
  -- affect outstanding exposure only. Every reservation carries its Monday key.
  if v_outstanding + v_subtotal > v_terms.overall_limit then
    raise exception 'overall credit limit exceeded' using errcode = '23514';
  end if;
  if v_weekly_spend + v_subtotal > v_terms.weekly_limit then
    raise exception 'weekly credit limit exceeded' using errcode = '23514';
  end if;

  insert into public.store_trade_orders
    (store_id, customer_id, placed_by, idempotency_key, request_fingerprint,
     status, subtotal, due_date, timezone)
  values
    (p_store_id, v_customer_id, v_user_id, p_idempotency_key, v_fingerprint,
     'reserved', v_subtotal, v_due_date, 'America/Sao_Paulo')
  returning id into v_order_id;

  insert into public.store_trade_order_items
    (store_id, customer_id, trade_order_id, product_id, product_name,
     quantity, unit_price, line_total)
  select p_store_id, v_customer_id, v_order_id,
         (x.value->>'product_id')::uuid,
         x.value->>'product_name',
         (x.value->>'quantity')::integer,
         (x.value->>'unit_price')::numeric,
         (x.value->>'line_total')::numeric
  from jsonb_array_elements(v_lines) x(value);

  insert into public.store_trade_receivables
    (store_id, customer_id, trade_order_id, amount, due_date, status)
  values (p_store_id, v_customer_id, v_order_id, v_subtotal, v_due_date, 'open');

  insert into public.store_trade_credit_ledger
    (store_id, customer_id, entry_type, delta, idempotency_key,
     source_ref, week_start, memo, created_by)
  values
    (p_store_id, v_customer_id, 'reservation', v_subtotal,
     'trade-order:' || v_order_id::text, v_order_id, v_week_start,
     'Credit order reservation', v_user_id);

  return v_order_id;
end;
$$;

revoke all on function public.trade_order_reserve(uuid,text,jsonb) from public, anon;
grant execute on function public.trade_order_reserve(uuid,text,jsonb) to authenticated;

-- No table write grants/policies are added. This function is the sole order
-- reservation writer; payment/release/cancel must be separately designed/tested.
