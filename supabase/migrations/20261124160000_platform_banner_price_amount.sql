ALTER TABLE public.platform_banners
  ADD COLUMN IF NOT EXISTS price_amount numeric(12,2);

ALTER TABLE public.platform_banners
  DROP CONSTRAINT IF EXISTS platform_banners_price_amount_nonnegative;

ALTER TABLE public.platform_banners
  ADD CONSTRAINT platform_banners_price_amount_nonnegative
  CHECK (price_amount IS NULL OR (price_amount >= 0 AND price_amount <= 99999999.99));
