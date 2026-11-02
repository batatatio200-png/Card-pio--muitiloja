-- Prototype migration for isolated lab project svjrwqwtrkmvkvofbera ONLY.
-- Production customer_tv_* linkage is not proven; do not apply there.
CREATE OR REPLACE FUNCTION public.save_customer_tv_playlist_items(p_account_id uuid,p_playlist_id uuid,p_items jsonb)
RETURNS TABLE(id uuid,media_asset_id uuid,display_seconds integer,sort_order integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog
AS $function$
DECLARE v_count integer; v_valid_count integer;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.customer_accounts a WHERE a.id=p_account_id AND a.primary_user_id=auth.uid()) THEN RAISE EXCEPTION 'Account is not owned by the authenticated user' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.customer_feature_license_assignments la JOIN public.customer_feature_licenses l ON l.id=la.license_id WHERE la.account_id=p_account_id AND la.feature_key='tv_screen' AND l.feature_key='tv_screen' AND l.status='active') THEN RAISE EXCEPTION 'Active TV license required' USING ERRCODE = '42501'; END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Playlist items must be a JSON array' USING ERRCODE = '22023'; END IF;
  v_count:=jsonb_array_length(p_items);
  IF v_count<1 OR v_count>100 THEN RAISE EXCEPTION 'Playlist must contain between 1 and 100 items' USING ERRCODE = '22023'; END IF;
  PERFORM 1 FROM public.customer_tv_playlists pl WHERE pl.id=p_playlist_id AND pl.account_id=p_account_id AND pl.store_id IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Playlist does not belong to this account' USING ERRCODE = '42501'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) e(value) WHERE jsonb_typeof(e.value)<>'object' OR NOT (e.value ? 'media_asset_id') OR NOT (e.value ? 'display_seconds') OR (e.value->>'display_seconds') !~ '^[0-9]+$' OR (e.value->>'display_seconds')::integer NOT BETWEEN 5 AND 300) THEN RAISE EXCEPTION 'Each item requires a media_asset_id and 5..300 display_seconds' USING ERRCODE = '22023'; END IF;
  SELECT count(*) INTO v_valid_count FROM jsonb_array_elements(p_items) e(value) JOIN public.customer_tv_media_assets m ON m.id=(e.value->>'media_asset_id')::uuid AND m.account_id=p_account_id AND m.store_id IS NULL AND m.is_active;
  IF v_valid_count<>v_count THEN RAISE EXCEPTION 'One or more media assets are missing, inactive, or outside this account' USING ERRCODE = '42501'; END IF;
  DELETE FROM public.customer_tv_playlist_items i WHERE i.playlist_id=p_playlist_id;
  RETURN QUERY INSERT INTO public.customer_tv_playlist_items AS i (playlist_id,item_type,title,description,image_url,video_url,display_seconds,sort_order,is_active,media_asset_id)
    SELECT p_playlist_id,'custom',m.title,m.description,CASE WHEN m.media_kind='image' THEN m.media_url ELSE NULL END,CASE WHEN m.media_kind='video' THEN m.media_url ELSE NULL END,(e.value->>'display_seconds')::integer,(e.ordinality-1)::integer,true,m.id
    FROM jsonb_array_elements(p_items) WITH ORDINALITY e(value,ordinality)
    JOIN public.customer_tv_media_assets m ON m.id=(e.value->>'media_asset_id')::uuid AND m.account_id=p_account_id AND m.store_id IS NULL AND m.is_active
    ORDER BY e.ordinality RETURNING i.id,i.media_asset_id,i.display_seconds,i.sort_order;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_customer_tv_playlist_items(uuid,uuid,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_customer_tv_playlist_items(uuid,uuid,jsonb) TO authenticated;
