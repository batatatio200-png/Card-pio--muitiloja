CREATE TABLE IF NOT EXISTS public.store_delivery_pricing (
  store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
  pricing_mode text NOT NULL DEFAULT 'area' CHECK (pricing_mode IN ('area','per_km')),
  base_fee numeric(10,2) NOT NULL DEFAULT 0 CHECK (base_fee BETWEEN 0 AND 500),
  price_per_km numeric(10,2) NOT NULL DEFAULT 0 CHECK (price_per_km BETWEEN 0 AND 100),
  max_delivery_km numeric(6,2) NOT NULL DEFAULT 20 CHECK (max_delivery_km BETWEEN 0.5 AND 100),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.store_delivery_pricing ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_delivery_pricing_admin_manage ON public.store_delivery_pricing;
DROP POLICY IF EXISTS store_delivery_pricing_public_read ON public.store_delivery_pricing;
CREATE POLICY store_delivery_pricing_admin_manage ON public.store_delivery_pricing FOR ALL TO authenticated USING (
  public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_delivery_pricing.store_id AND s.approval_status='approved')
) WITH CHECK (
  public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_delivery_pricing.store_id AND s.approval_status='approved')
);
CREATE POLICY store_delivery_pricing_public_read ON public.store_delivery_pricing FOR SELECT TO anon,authenticated USING (
  pricing_mode='per_km' AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_delivery_pricing.store_id AND s.is_published=true AND s.approval_status='approved' AND s.delivery_enabled=true)
);
GRANT SELECT ON public.store_delivery_pricing TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.store_delivery_pricing TO authenticated;
