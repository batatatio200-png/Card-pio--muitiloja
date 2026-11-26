-- Central catalog/QR display locations and playlist assignment.
-- A catalog display is NOT a TV terminal and consumes no TV license.
ALTER TABLE public.store_qr_origins ADD COLUMN IF NOT EXISTS address text;
ALTER TABLE public.store_qr_origins ADD COLUMN IF NOT EXISTS sector text;
ALTER TABLE public.store_tv_media ADD COLUMN IF NOT EXISTS description text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS public.catalog_display_playlist_assignments (
  origin_id uuid PRIMARY KEY REFERENCES public.store_qr_origins(id) ON DELETE CASCADE,
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  playlist_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT catalog_display_playlist_same_store_fk
    FOREIGN KEY (store_id, playlist_id)
    REFERENCES public.store_tv_playlists(store_id, id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS catalog_display_playlist_store_idx
  ON public.catalog_display_playlist_assignments(store_id, playlist_id);
ALTER TABLE public.catalog_display_playlist_assignments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.catalog_display_playlist_assignments FROM PUBLIC, anon, authenticated;

-- Owner-only inventory across published catalogs, existing locations, and reusable playlists.
CREATE OR REPLACE FUNCTION public.master_list_catalog_display_locations()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_result jsonb;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage catalog displays'; END IF;
  SELECT jsonb_build_object(
    'stores', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug) ORDER BY s.name)
      FROM public.stores s WHERE s.is_published IS TRUE AND s.approval_status='approved'
    ),'[]'::jsonb),
    'origins', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',q.id,'store_id',q.store_id,'store_name',s.name,'store_slug',s.slug,
        'origin_key',q.origin_key,'label',q.label,'sector',q.sector,'address',q.address,
        'city',q.city,'neighborhood',q.neighborhood,'latitude',q.latitude,
        'longitude',q.longitude,'is_active',q.is_active,
        'playlist_id',a.playlist_id,'playlist_name',p.name
      ) ORDER BY s.name,q.label,q.origin_key)
      FROM public.store_qr_origins q
      JOIN public.stores s ON s.id=q.store_id AND s.is_published IS TRUE AND s.approval_status='approved'
      LEFT JOIN public.catalog_display_playlist_assignments a ON a.origin_id=q.id AND a.store_id=q.store_id
      LEFT JOIN public.store_tv_playlists p ON p.id=a.playlist_id AND p.store_id=a.store_id
    ),'[]'::jsonb),
    'playlists', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'store_id',p.store_id,'name',p.name,'description',p.description,'is_active',p.is_active) ORDER BY s.name,p.name)
      FROM public.store_tv_playlists p JOIN public.stores s ON s.id=p.store_id
      WHERE p.is_active IS TRUE AND s.is_published IS TRUE AND s.approval_status='approved'
    ),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public.master_list_catalog_display_locations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.master_list_catalog_display_locations() TO authenticated;

-- Create/update a named QR/catalog location. origin_key is the value embedded in ?origem=.
CREATE OR REPLACE FUNCTION public.master_save_catalog_display_location(
  p_store_id uuid,p_origin_key text,p_label text,p_sector text,p_address text,
  p_city text,p_neighborhood text,p_latitude numeric,p_longitude numeric,p_is_active boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_id uuid;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage catalog locations'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id AND is_published IS TRUE AND approval_status='approved') THEN
    RAISE EXCEPTION 'Choose a published and approved catalog';
  END IF;
  IF p_origin_key IS NULL OR lower(trim(p_origin_key)) !~ '^[a-z0-9][a-z0-9-]{0,49}$' THEN RAISE EXCEPTION 'Invalid catalog location key'; END IF;
  IF p_label IS NULL OR length(trim(p_label)) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'Enter a location name (1–80 characters)'; END IF;
  IF p_sector IS NOT NULL AND length(trim(p_sector)) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'Sector must be 1–80 characters'; END IF;
  IF p_address IS NOT NULL AND length(trim(p_address))>240 THEN RAISE EXCEPTION 'Address is too long'; END IF;
  IF p_city IS NOT NULL AND length(trim(p_city))>100 OR p_neighborhood IS NOT NULL AND length(trim(p_neighborhood))>100 THEN RAISE EXCEPTION 'Locality is too long'; END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR (p_latitude IS NOT NULL AND p_latitude NOT BETWEEN -90 AND 90) OR (p_longitude IS NOT NULL AND p_longitude NOT BETWEEN -180 AND 180) THEN RAISE EXCEPTION 'Invalid coordinate pair'; END IF;
  INSERT INTO public.store_qr_origins(store_id,origin_key,label,latitude,longitude,city,neighborhood,address,sector,is_active,updated_at)
  VALUES(p_store_id,lower(trim(p_origin_key)),trim(p_label),p_latitude,p_longitude,nullif(trim(p_city),''),nullif(trim(p_neighborhood),''),nullif(trim(p_address),''),nullif(trim(p_sector),''),coalesce(p_is_active,false),now())
  ON CONFLICT(store_id,origin_key) DO UPDATE SET label=excluded.label,latitude=excluded.latitude,longitude=excluded.longitude,city=excluded.city,neighborhood=excluded.neighborhood,address=excluded.address,sector=excluded.sector,is_active=excluded.is_active,updated_at=now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.master_save_catalog_display_location(uuid,text,text,text,text,text,text,numeric,numeric,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.master_save_catalog_display_location(uuid,text,text,text,text,text,text,numeric,numeric,boolean) TO authenticated;

-- Set or clear a playlist for one registered catalog QR location. Never writes to TV terminals.
CREATE OR REPLACE FUNCTION public.master_set_catalog_display_playlist(p_origin_id uuid,p_playlist_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_store uuid;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can assign catalog playlists'; END IF;
  SELECT q.store_id INTO v_store
  FROM public.store_qr_origins q JOIN public.stores s ON s.id=q.store_id
  WHERE q.id=p_origin_id AND s.is_published IS TRUE AND s.approval_status='approved' AND q.is_active IS TRUE;
  IF v_store IS NULL THEN RAISE EXCEPTION 'Active catalog location not found'; END IF;
  IF p_playlist_id IS NULL THEN
    DELETE FROM public.catalog_display_playlist_assignments WHERE origin_id=p_origin_id AND store_id=v_store;
    RETURN;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.store_tv_playlists p WHERE p.id=p_playlist_id AND p.store_id=v_store AND p.is_active IS TRUE) THEN
    RAISE EXCEPTION 'Choose an active playlist belonging to this catalog';
  END IF;
  INSERT INTO public.catalog_display_playlist_assignments(origin_id,store_id,playlist_id,updated_at)
  VALUES(p_origin_id,v_store,p_playlist_id,now())
  ON CONFLICT(origin_id) DO UPDATE SET store_id=EXCLUDED.store_id,playlist_id=EXCLUDED.playlist_id,updated_at=now();
END;
$function$;
REVOKE ALL ON FUNCTION public.master_set_catalog_display_playlist(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.master_set_catalog_display_playlist(uuid,uuid) TO authenticated;

-- Public projection for the menu player: only its own active location's assigned playlist.
CREATE OR REPLACE FUNCTION public.get_catalog_display_playlist(p_store_slug text,p_origin_key text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
SELECT COALESCE((
  SELECT jsonb_build_object(
    'playlist_id',p.id,'playlist_name',p.name,
    'items',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'media_id',m.id,'media_type',m.media_type,'title',m.title,
        'media_url',m.media_url,'description',m.description,'display_seconds',pm.display_seconds,'sort_order',pm.sort_order
      ) ORDER BY pm.sort_order,pm.created_at)
      FROM public.store_tv_playlist_media pm
      JOIN public.store_tv_media m ON m.id=pm.media_id AND m.store_id=p.store_id
      WHERE pm.playlist_id=p.id
    ),'[]'::jsonb)
  )
  FROM public.stores s
  JOIN public.store_qr_origins q ON q.store_id=s.id AND q.origin_key=lower(trim(p_origin_key)) AND q.is_active IS TRUE
  JOIN public.catalog_display_playlist_assignments a ON a.origin_id=q.id AND a.store_id=s.id
  JOIN public.store_tv_playlists p ON p.id=a.playlist_id AND p.store_id=s.id AND p.is_active IS TRUE
  WHERE s.slug=lower(trim(p_store_slug)) AND s.is_published IS TRUE AND s.approval_status='approved'
  LIMIT 1
),jsonb_build_object('playlist_id',NULL,'playlist_name',NULL,'items','[]'::jsonb));
$function$;
REVOKE ALL ON FUNCTION public.get_catalog_display_playlist(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_catalog_display_playlist(text,text) TO anon, authenticated;
