ALTER TABLE public.store_customers ADD COLUMN IF NOT EXISTS phone_normalized text GENERATED ALWAYS AS (regexp_replace(phone,'[^0-9]','','g')) STORED;
CREATE UNIQUE INDEX IF NOT EXISTS store_customers_store_phone_normalized_uidx ON public.store_customers(store_id,phone_normalized);
