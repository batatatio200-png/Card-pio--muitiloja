ALTER TABLE public.store_tv_playlist_items DROP CONSTRAINT IF EXISTS store_tv_playlist_items_check;
ALTER TABLE public.store_tv_playlist_items ADD CONSTRAINT store_tv_playlist_items_type_product_check CHECK ((item_type='product' AND product_id IS NOT NULL) OR (item_type='custom' AND product_id IS NULL));
