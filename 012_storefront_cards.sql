CREATE TABLE IF NOT EXISTS public.storefront_cards (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 kind text NOT NULL CHECK (kind IN ('promotion','partnership','announcement')),
 title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
 description text NOT NULL DEFAULT '' CHECK (length(description) <= 500),
 image_path text,
 link_url text CHECK (link_url IS NULL OR link_url ~ '^https://'),
 video_url text,
 sort_order integer NOT NULL DEFAULT 0,
 is_active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.storefront_cards ADD COLUMN IF NOT EXISTS video_url text;
ALTER TABLE public.storefront_cards ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS storefront_cards_public_order_idx ON public.storefront_cards(store_id,kind,is_active,sort_order);
DROP POLICY IF EXISTS storefront_cards_public_read ON public.storefront_cards;
DROP POLICY IF EXISTS storefront_cards_admin_manage ON public.storefront_cards;
CREATE POLICY storefront_cards_public_read ON public.storefront_cards FOR SELECT TO anon, authenticated USING (
 is_active AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.is_published=true)
);
CREATE POLICY storefront_cards_admin_manage ON public.storefront_cards FOR ALL TO authenticated USING (
 public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.approval_status='approved')
) WITH CHECK (
 public.is_store_admin(store_id) AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.approval_status='approved')
);
GRANT SELECT ON public.storefront_cards TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.storefront_cards TO authenticated;
