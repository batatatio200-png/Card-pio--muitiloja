-- DRAFT / isolated-lab only. Cover lifecycle payment foreign keys.
create index store_trade_payments_order_scope_idx
  on public.store_trade_payments(store_id, customer_id, trade_order_id);
create index store_trade_payments_recorded_by_idx
  on public.store_trade_payments(recorded_by);
