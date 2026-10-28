CREATE TABLE IF NOT EXISTS public.platform_banners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 240),
  image_url text NOT NULL CHECK (image_url ~* '^https://'),
  link_url text CHECK (link_url IS NULL OR link_url ~* '^https://'),
  sort_order integer NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.platform_banners ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS platform_banners_public_read ON public.platform_banners;
CREATE POLICY platform_banners_public_read ON public.platform_banners
  FOR SELECT TO anon, authenticated USING (is_active);
DROP POLICY IF EXISTS platform_banners_owner_manage ON public.platform_banners;
CREATE POLICY platform_banners_owner_manage ON public.platform_banners
  FOR ALL TO authenticated
  USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());
GRANT SELECT ON public.platform_banners TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.platform_banners TO authenticated;
CREATE INDEX IF NOT EXISTS platform_banners_active_order_idx
  ON public.platform_banners(is_active, sort_order, created_at);
