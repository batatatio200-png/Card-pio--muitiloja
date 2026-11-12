-- DRAFT / isolated-lab only. Enforce append-only payment audit records,
-- including against trusted service-role DML; correction workflow must be a
-- separate compensating record, never an UPDATE/DELETE of a received payment.
create or replace function public.trade_payments_reject_mutation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'trade payment records are append-only; create a compensating entry' using errcode = '55000';
end;
$$;
revoke all on function public.trade_payments_reject_mutation() from public, anon, authenticated;

create trigger trade_payments_immutable
before update or delete on public.store_trade_payments
for each row execute function public.trade_payments_reject_mutation();
