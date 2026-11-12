-- DRAFT / lab only. Server-side complete account summary across all receivables.
-- No writes, email, fiscal invoice, payment collection, or production changes.
create or replace function public.trade_account_summary(
  p_store_id uuid,
  p_customer_id uuid
) returns table (
  open_balance numeric,
  open_count bigint,
  overdue_balance numeric,
  overdue_count bigint,
  due_soon_balance numeric,
  due_soon_count bigint
)
language plpgsql
security definer
stable
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if auth.uid() is null or p_store_id is null or p_customer_id is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if not public.is_store_admin(p_store_id) and not exists (
    select 1 from public.store_trade_customers c
    where c.store_id=p_store_id and c.id=p_customer_id
      and c.user_id=(select auth.uid()) and c.approval_status='approved'
  ) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  return query
  with balances as (
    select r.id,r.due_date,
      greatest(r.amount-coalesce(sum(p.amount),0),0)::numeric(12,2) remaining
    from public.store_trade_receivables r
    left join public.store_trade_payments p
      on p.store_id=r.store_id and p.customer_id=r.customer_id
     and p.receivable_id=r.id and p.trade_order_id=r.trade_order_id
    where r.store_id=p_store_id and r.customer_id=p_customer_id and r.status='open'
    group by r.id,r.due_date,r.amount
  )
  select coalesce(sum(b.remaining),0)::numeric(12,2),count(*)::bigint,
    coalesce(sum(b.remaining) filter(where b.due_date<v_today),0)::numeric(12,2),
    count(*) filter(where b.due_date<v_today)::bigint,
    coalesce(sum(b.remaining) filter(where b.due_date between v_today and v_today+3),0)::numeric(12,2),
    count(*) filter(where b.due_date between v_today and v_today+3)::bigint
  from balances b where b.remaining>0;
end;
$$;
revoke all on function public.trade_account_summary(uuid,uuid) from public, anon;
grant execute on function public.trade_account_summary(uuid,uuid) to authenticated;
