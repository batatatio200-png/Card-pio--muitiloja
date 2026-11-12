-- DRAFT / isolated-lab only. Strengthen payment-row relational scope so a
-- payment's receivable and order must be the same order, not merely same customer.
alter table public.store_trade_receivables
  add constraint store_trade_receivables_order_scope_id_unique
  unique (store_id, customer_id, trade_order_id, id);

alter table public.store_trade_payments
  add constraint store_trade_payments_receivable_order_scope_fkey
  foreign key (store_id, customer_id, trade_order_id, receivable_id)
  references public.store_trade_receivables(store_id, customer_id, trade_order_id, id)
  on delete restrict;
