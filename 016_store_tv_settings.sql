CREATE TABLE IF NOT EXISTS public.store_tv_settings (
  store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
  orientation text NOT NULL DEFAULT 'landscape' CHECK (orientation IN ('landscape','portrait')),
  show_promotions boolean NOT NULL DEFAULT true,
  show_partners boolean NOT NULL DEFAULT true,
  show_products boolean NOT NULL DEFAULT true,
  show_clock boolean NOT NULL DEFAULT true,
  promotion_seconds integer NOT NULL DEFAULT 15 CHECK (promotion_seconds BETWEEN 15 AND 180),
  partner_seconds integer NOT NULL DEFAULT 15 CHECK (partner_seconds BETWEEN 15 AND 180),
  product_seconds integer NOT NULL DEFAULT 15 CHECK (product_seconds BETWEEN 15 AND 180),
  audio_stream_url text CHECK (audio_stream_url IS NULL OR audio_stream_url ~ '^https://'),
  audio_enabled boolean NOT NULL DEFAULT false,
  show_weather boolean NOT NULL DEFAULT false,
  weather_seconds integer NOT NULL DEFAULT 15 CHECK (weather_seconds BETWEEN 15 AND 180),
  show_order_notifications boolean NOT NULL DEFAULT false,
  order_notification_seconds integer NOT NULL DEFAULT 15 CHECK (order_notification_seconds BETWEEN 15 AND 180),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.store_tv_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_tv_settings_public_read ON public.store_tv_settings;
DROP POLICY IF EXISTS store_tv_settings_admin_manage ON public.store_tv_settings;
CREATE POLICY store_tv_settings_public_read ON public.store_tv_settings FOR SELECT TO anon,authenticated USING (
  EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_tv_settings.store_id AND s.is_published=true)
);
CREATE POLICY store_tv_settings_admin_manage ON public.store_tv_settings FOR ALL TO authenticated USING (
  public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_tv_settings.store_id AND s.approval_status='approved')
) WITH CHECK (
  public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_tv_settings.store_id AND s.approval_status='approved')
);
GRANT SELECT ON public.store_tv_settings TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.store_tv_settings TO authenticated;
