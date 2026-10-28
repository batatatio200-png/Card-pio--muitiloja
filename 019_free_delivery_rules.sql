ALTER TABLE public.store_delivery_pricing
  ADD COLUMN IF NOT EXISTS free_delivery_mode text NOT NULL DEFAULT 'none'
    CHECK (free_delivery_mode IN ('none','all','radius','areas'));
ALTER TABLE public.store_delivery_pricing
  ADD COLUMN IF NOT EXISTS free_delivery_radius_km numeric(6,2) NOT NULL DEFAULT 0
    CHECK (free_delivery_radius_km BETWEEN 0 AND 100);
CREATE TABLE IF NOT EXISTS public.store_delivery_free_areas (
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  area_id uuid NOT NULL,
  PRIMARY KEY (store_id,area_id),
  CONSTRAINT store_delivery_free_areas_area_fk FOREIGN KEY (store_id,area_id)
    REFERENCES public.store_delivery_areas(store_id,id) ON DELETE CASCADE
);
ALTER TABLE public.store_delivery_free_areas ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_delivery_free_areas_admin_manage ON public.store_delivery_free_areas;
CREATE POLICY store_delivery_free_areas_admin_manage ON public.store_delivery_free_areas FOR ALL TO authenticated
USING (public.is_store_admin(store_id))
WITH CHECK (public.is_store_admin(store_id));
GRANT SELECT,INSERT,DELETE ON public.store_delivery_free_areas TO authenticated;
