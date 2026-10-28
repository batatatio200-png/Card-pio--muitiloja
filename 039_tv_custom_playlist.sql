ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS content_source text NOT NULL DEFAULT 'storefront'
  CHECK (content_source IN ('storefront','custom_playlist'));

CREATE TABLE IF NOT EXISTS public.store_tv_playlist_items (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 item_type text NOT NULL CHECK(item_type IN ('product','custom')),
 product_id uuid,
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 150),
 description text NOT NULL DEFAULT '',
 image_url text,
 video_url text,
 link_url text,
 display_seconds integer NOT NULL DEFAULT 15 CHECK(display_seconds BETWEEN 5 AND 300),
 sort_order integer NOT NULL DEFAULT 0,
 is_active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT store_tv_playlist_item_product_fk FOREIGN KEY(store_id,product_id) REFERENCES public.products(store_id,id),
 CHECK((item_type='product' AND product_id IS NOT NULL) OR (item_type='custom' AND product_id IS NULL)),
 CHECK(image_url IS NULL OR image_url ~ '^https://'),
 CHECK(video_url IS NULL OR video_url ~ '^https://'),
 CHECK(link_url IS NULL OR link_url ~ '^https://')
);
CREATE INDEX IF NOT EXISTS store_tv_playlist_items_order_idx ON public.store_tv_playlist_items(store_id,sort_order,created_at);
ALTER TABLE public.store_tv_playlist_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_tv_playlist_public_read ON public.store_tv_playlist_items;
DROP POLICY IF EXISTS store_tv_playlist_admin_manage ON public.store_tv_playlist_items;
CREATE POLICY store_tv_playlist_public_read ON public.store_tv_playlist_items FOR SELECT TO anon,authenticated
USING(EXISTS(SELECT 1 FROM public.stores s WHERE s.id=store_tv_playlist_items.store_id AND s.is_published AND s.approval_status='approved'));
CREATE POLICY store_tv_playlist_admin_manage ON public.store_tv_playlist_items FOR ALL TO authenticated
USING(public.is_store_admin(store_id) AND EXISTS(SELECT 1 FROM public.stores s WHERE s.id=store_tv_playlist_items.store_id AND s.approval_status='approved'))
WITH CHECK(public.is_store_admin(store_id) AND EXISTS(SELECT 1 FROM public.stores s WHERE s.id=store_tv_playlist_items.store_id AND s.approval_status='approved'));
GRANT SELECT ON public.store_tv_playlist_items TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.store_tv_playlist_items TO authenticated;
