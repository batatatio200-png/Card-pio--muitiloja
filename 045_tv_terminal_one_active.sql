CREATE UNIQUE INDEX IF NOT EXISTS store_tv_terminals_one_active_per_store_idx
ON public.store_tv_terminals(store_id)
WHERE store_id IS NOT NULL AND paired_at IS NOT NULL AND is_active=true;
