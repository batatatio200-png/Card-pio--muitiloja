-- One shared media library; TV and catalog/menu keep separate playlists.
-- The media duration is the source of truth. Existing per-playlist timings are
-- copied unchanged during migration and sync to the media when it is edited.
-- Initialize the shared duration once using each media's first existing TV use.
-- Subsequent migration re-runs never overwrite an edited media duration.
DO $migration$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='store_tv_media' AND column_name='display_seconds') THEN
    ALTER TABLE public.store_tv_media ADD COLUMN display_seconds integer NOT NULL DEFAULT 15;
    WITH first_use AS (
      SELECT DISTINCT ON (pm.media_id) pm.media_id,pm.display_seconds
      FROM public.store_tv_playlist_media pm
      ORDER BY pm.media_id,pm.sort_order,pm.created_at,pm.playlist_id
    )
    UPDATE public.store_tv_media m SET display_seconds=u.display_seconds
    FROM first_use u WHERE m.id=u.media_id AND u.display_seconds BETWEEN 5 AND 300;
  END IF;
END;
$migration$;
ALTER TABLE public.store_tv_media DROP CONSTRAINT IF EXISTS store_tv_media_display_seconds_check;
ALTER TABLE public.store_tv_media ADD CONSTRAINT store_tv_media_display_seconds_check CHECK (display_seconds BETWEEN 5 AND 300);

CREATE TABLE IF NOT EXISTS public.store_catalog_playlists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  description text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  source_tv_playlist_id uuid UNIQUE REFERENCES public.store_tv_playlists(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(store_id,id)
);
CREATE INDEX IF NOT EXISTS store_catalog_playlists_store_updated_idx
  ON public.store_catalog_playlists(store_id,updated_at DESC);

CREATE TABLE IF NOT EXISTS public.store_catalog_playlist_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  playlist_id uuid NOT NULL REFERENCES public.store_catalog_playlists(id) ON DELETE CASCADE,
  media_id uuid NOT NULL REFERENCES public.store_tv_media(id) ON DELETE RESTRICT,
  sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order>=0),
  display_seconds integer NOT NULL DEFAULT 15 CHECK (display_seconds BETWEEN 5 AND 300),
  play_mode text NOT NULL DEFAULT 'seconds' CHECK (play_mode IN ('seconds','until_end')),
  link_url text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(playlist_id,sort_order)
);
CREATE INDEX IF NOT EXISTS store_catalog_playlist_items_order_idx
  ON public.store_catalog_playlist_items(playlist_id,sort_order,created_at);

ALTER TABLE public.catalog_display_playlist_assignments
  ALTER COLUMN playlist_id DROP NOT NULL;
ALTER TABLE public.catalog_display_playlist_assignments
  ADD COLUMN IF NOT EXISTS catalog_playlist_id uuid;
DO $migration$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='catalog_display_catalog_playlist_same_store_fk') THEN
    ALTER TABLE public.catalog_display_playlist_assignments
      ADD CONSTRAINT catalog_display_catalog_playlist_same_store_fk
      FOREIGN KEY (store_id,catalog_playlist_id)
      REFERENCES public.store_catalog_playlists(store_id,id) ON DELETE CASCADE;
  END IF;
END;
$migration$;
CREATE INDEX IF NOT EXISTS catalog_display_catalog_playlist_idx
  ON public.catalog_display_playlist_assignments(store_id,catalog_playlist_id)
  WHERE catalog_playlist_id IS NOT NULL;

ALTER TABLE public.store_catalog_playlists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_catalog_playlist_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_catalog_playlists_admin_manage ON public.store_catalog_playlists;
DROP POLICY IF EXISTS store_catalog_playlist_items_admin_manage ON public.store_catalog_playlist_items;
REVOKE ALL ON public.store_catalog_playlists,public.store_catalog_playlist_items FROM PUBLIC,anon,authenticated;
CREATE POLICY store_catalog_playlists_admin_manage ON public.store_catalog_playlists
  FOR ALL TO authenticated USING (public.is_store_admin(store_id)) WITH CHECK (public.is_store_admin(store_id));
CREATE POLICY store_catalog_playlist_items_admin_manage ON public.store_catalog_playlist_items
  FOR ALL TO authenticated USING (EXISTS (
    SELECT 1 FROM public.store_catalog_playlists p
    WHERE p.id=playlist_id AND public.is_store_admin(p.store_id)
  )) WITH CHECK (EXISTS (
    SELECT 1 FROM public.store_catalog_playlists p
    JOIN public.store_tv_media m ON m.id=media_id AND m.store_id=p.store_id
    WHERE p.id=playlist_id AND public.is_store_admin(p.store_id)
  ));
GRANT SELECT,INSERT,UPDATE,DELETE ON public.store_catalog_playlists,public.store_catalog_playlist_items TO authenticated;

-- Separate catalog playlist for every existing assigned TV playlist. Copy the
-- current item order/timings/links and keep the old TV playlist assignment intact.
INSERT INTO public.store_catalog_playlists(store_id,name,description,source_tv_playlist_id,is_active)
SELECT DISTINCT p.store_id,p.name,p.description,p.id,p.is_active
FROM public.catalog_display_playlist_assignments a
JOIN public.store_tv_playlists p ON p.id=a.playlist_id AND p.store_id=a.store_id
ON CONFLICT (source_tv_playlist_id) DO NOTHING;
INSERT INTO public.store_catalog_playlist_items(playlist_id,media_id,sort_order,display_seconds,play_mode,link_url)
SELECT cp.id,pm.media_id,pm.sort_order,pm.display_seconds,
  CASE WHEN pm.play_mode IN ('seconds','until_end') THEN pm.play_mode ELSE 'seconds' END,
  coalesce(pm.link_url,'')
FROM public.store_catalog_playlists cp
JOIN public.store_tv_playlist_media pm ON pm.playlist_id=cp.source_tv_playlist_id
ON CONFLICT (playlist_id,sort_order) DO NOTHING;
UPDATE public.catalog_display_playlist_assignments a
SET catalog_playlist_id=cp.id
FROM public.store_catalog_playlists cp
WHERE cp.source_tv_playlist_id=a.playlist_id AND cp.store_id=a.store_id AND a.catalog_playlist_id IS NULL;

-- Keep all existing playlist slots synchronized with the shared library's
-- saved per-media duration, including catalog carousel instances.
CREATE OR REPLACE FUNCTION public.sync_shared_media_duration_to_playlists()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
  IF NEW.display_seconds IS DISTINCT FROM OLD.display_seconds THEN
    UPDATE public.store_tv_playlist_media SET display_seconds=NEW.display_seconds WHERE media_id=NEW.id;
    UPDATE public.store_catalog_playlist_items SET display_seconds=NEW.display_seconds WHERE media_id=NEW.id;
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS sync_shared_media_duration_to_playlists_trigger ON public.store_tv_media;
CREATE TRIGGER sync_shared_media_duration_to_playlists_trigger
AFTER UPDATE OF display_seconds ON public.store_tv_media
FOR EACH ROW EXECUTE FUNCTION public.sync_shared_media_duration_to_playlists();

-- Normalize saved playlist instances to their shared library media duration.
UPDATE public.store_tv_playlist_media pm SET display_seconds=m.display_seconds FROM public.store_tv_media m WHERE m.id=pm.media_id AND pm.display_seconds IS DISTINCT FROM m.display_seconds;
UPDATE public.store_catalog_playlist_items ci SET display_seconds=m.display_seconds FROM public.store_tv_media m WHERE m.id=ci.media_id AND ci.display_seconds IS DISTINCT FROM m.display_seconds;

CREATE OR REPLACE FUNCTION public.save_store_tv_playlist(p_store_id uuid,p_playlist_id uuid,p_name text,p_description text,p_items jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_playlist_id uuid; v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Somente administrador da loja pode salvar playlists.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN RAISE EXCEPTION 'Loja não aprovada.'; END IF;
  IF length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'Informe um nome de playlist (até 120 caracteres).'; END IF;
  IF jsonb_typeof(coalesce(p_items,'[]'::jsonb)) <> 'array' THEN RAISE EXCEPTION 'Itens da playlist inválidos.'; END IF;
  SELECT count(*) INTO v_count FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb));
  IF v_count > 500 THEN RAISE EXCEPTION 'A playlist ultrapassa 500 itens.'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) AS e(value)
    LEFT JOIN public.store_tv_media m ON m.id=(e.value->>'media_id')::uuid AND m.store_id=p_store_id
    WHERE m.id IS NULL
      OR coalesce((e.value->>'display_seconds')::integer,m.display_seconds) NOT BETWEEN 5 AND 300
      OR coalesce(e.value->>'play_mode','seconds') NOT IN ('seconds','until_end')
      OR (coalesce(e.value->>'play_mode','seconds')='until_end' AND (m.media_type<>'video' OR m.source_type='canva'))
      OR (coalesce(e.value->>'link_url','')<>'' AND (length(e.value->>'link_url')>2048 OR e.value->>'link_url' !~ '^https://[^[:space:]]+$'))
  ) THEN RAISE EXCEPTION 'Há mídia, duração, modo de reprodução ou link inválido.'; END IF;
  IF p_playlist_id IS NULL THEN
    INSERT INTO public.store_tv_playlists(store_id,name,description)
      VALUES(p_store_id,trim(p_name),coalesce(p_description,'')) RETURNING id INTO v_playlist_id;
  ELSE
    UPDATE public.store_tv_playlists SET name=trim(p_name),description=coalesce(p_description,''),updated_at=now()
      WHERE id=p_playlist_id AND store_id=p_store_id RETURNING id INTO v_playlist_id;
    IF v_playlist_id IS NULL THEN RAISE EXCEPTION 'Playlist não encontrada nesta loja.'; END IF;
  END IF;
  DELETE FROM public.store_tv_playlist_media WHERE playlist_id=v_playlist_id;
  INSERT INTO public.store_tv_playlist_media(playlist_id,media_id,sort_order,display_seconds,link_url,play_mode)
  SELECT v_playlist_id,m.id,(e.ordinality-1)::integer,m.display_seconds,
    coalesce(e.value->>'link_url',''),coalesce(e.value->>'play_mode','seconds')
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
  JOIN public.store_tv_media m ON m.id=(e.value->>'media_id')::uuid AND m.store_id=p_store_id;
  RETURN v_playlist_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.save_store_catalog_playlist(p_store_id uuid,p_playlist_id uuid,p_name text,p_description text,p_items jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_playlist_id uuid; v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Somente administrador da loja pode salvar playlists do cardápio.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN RAISE EXCEPTION 'Loja não aprovada.'; END IF;
  IF length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'Informe um nome de playlist (até 120 caracteres).'; END IF;
  IF jsonb_typeof(coalesce(p_items,'[]'::jsonb)) <> 'array' THEN RAISE EXCEPTION 'Itens da playlist inválidos.'; END IF;
  SELECT count(*) INTO v_count FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb));
  IF v_count > 500 THEN RAISE EXCEPTION 'A playlist ultrapassa 500 itens.'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) AS e(value)
    LEFT JOIN public.store_tv_media m ON m.id=(e.value->>'media_id')::uuid AND m.store_id=p_store_id
    WHERE m.id IS NULL
      OR coalesce((e.value->>'display_seconds')::integer,m.display_seconds) NOT BETWEEN 5 AND 300
      OR coalesce(e.value->>'play_mode','seconds') NOT IN ('seconds','until_end')
      OR (coalesce(e.value->>'play_mode','seconds')='until_end' AND (m.media_type<>'video' OR m.source_type='canva'))
      OR (coalesce(e.value->>'link_url','')<>'' AND (length(e.value->>'link_url')>2048 OR e.value->>'link_url' !~ '^https://[^[:space:]]+$'))
  ) THEN RAISE EXCEPTION 'Há mídia, duração, modo de reprodução ou link inválido.'; END IF;
  IF p_playlist_id IS NULL THEN
    INSERT INTO public.store_catalog_playlists(store_id,name,description)
      VALUES(p_store_id,trim(p_name),coalesce(p_description,'')) RETURNING id INTO v_playlist_id;
  ELSE
    UPDATE public.store_catalog_playlists SET name=trim(p_name),description=coalesce(p_description,''),updated_at=now()
      WHERE id=p_playlist_id AND store_id=p_store_id RETURNING id INTO v_playlist_id;
    IF v_playlist_id IS NULL THEN RAISE EXCEPTION 'Playlist de cardápio não encontrada nesta loja.'; END IF;
  END IF;
  DELETE FROM public.store_catalog_playlist_items WHERE playlist_id=v_playlist_id;
  INSERT INTO public.store_catalog_playlist_items(playlist_id,media_id,sort_order,display_seconds,play_mode,link_url)
  SELECT v_playlist_id,m.id,(e.ordinality-1)::integer,m.display_seconds,
    coalesce(e.value->>'play_mode','seconds'),coalesce(e.value->>'link_url','')
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
  JOIN public.store_tv_media m ON m.id=(e.value->>'media_id')::uuid AND m.store_id=p_store_id;
  RETURN v_playlist_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_catalog_playlist(uuid,uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_catalog_playlist(uuid,uuid,text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.master_list_catalog_display_locations()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_result jsonb;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage catalog displays'; END IF;
  SELECT jsonb_build_object(
    'stores',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug) ORDER BY s.name) FROM public.stores s WHERE s.is_published IS TRUE AND s.approval_status='approved'),'[]'::jsonb),
    'origins',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',q.id,'store_id',q.store_id,'store_name',s.name,'store_slug',s.slug,'origin_key',q.origin_key,'label',q.label,'sector',q.sector,'address',q.address,'city',q.city,'neighborhood',q.neighborhood,'latitude',q.latitude,'longitude',q.longitude,'is_active',q.is_active,'playlist_id',a.catalog_playlist_id,'playlist_name',cp.name) ORDER BY s.name,q.label,q.origin_key) FROM public.store_qr_origins q JOIN public.stores s ON s.id=q.store_id AND s.is_published IS TRUE AND s.approval_status='approved' LEFT JOIN public.catalog_display_playlist_assignments a ON a.origin_id=q.id AND a.store_id=q.store_id LEFT JOIN public.store_catalog_playlists cp ON cp.id=a.catalog_playlist_id AND cp.store_id=a.store_id),'[]'::jsonb),
    'catalog_playlists',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',p.id,'store_id',p.store_id,'name',p.name,'description',p.description,'is_active',p.is_active) ORDER BY s.name,p.name) FROM public.store_catalog_playlists p JOIN public.stores s ON s.id=p.store_id WHERE p.is_active IS TRUE AND s.is_published IS TRUE AND s.approval_status='approved'),'[]'::jsonb),
    'media',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',m.id,'store_id',m.store_id,'title',m.title,'media_type',m.media_type,'display_seconds',m.display_seconds) ORDER BY m.title) FROM public.store_tv_media m JOIN public.stores s ON s.id=m.store_id WHERE s.is_published IS TRUE AND s.approval_status='approved'),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public.master_list_catalog_display_locations() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.master_list_catalog_display_locations() TO authenticated;

CREATE OR REPLACE FUNCTION public.master_set_catalog_display_playlist_v2(p_origin_id uuid,p_catalog_playlist_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_store uuid;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can assign catalog playlists'; END IF;
  SELECT q.store_id INTO v_store FROM public.store_qr_origins q JOIN public.stores s ON s.id=q.store_id WHERE q.id=p_origin_id AND s.is_published IS TRUE AND s.approval_status='approved' AND q.is_active IS TRUE;
  IF v_store IS NULL THEN RAISE EXCEPTION 'Active catalog location not found'; END IF;
  IF p_catalog_playlist_id IS NULL THEN
    UPDATE public.catalog_display_playlist_assignments SET catalog_playlist_id=NULL,playlist_id=NULL,updated_at=now() WHERE origin_id=p_origin_id AND store_id=v_store;
    RETURN;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.store_catalog_playlists p WHERE p.id=p_catalog_playlist_id AND p.store_id=v_store AND p.is_active) THEN RAISE EXCEPTION 'Choose an active catalog playlist belonging to this catalog'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.store_catalog_playlist_items i WHERE i.playlist_id=p_catalog_playlist_id) THEN RAISE EXCEPTION 'Add media before assigning a catalog playlist'; END IF;
  INSERT INTO public.catalog_display_playlist_assignments(origin_id,store_id,playlist_id,catalog_playlist_id,updated_at)
  VALUES(p_origin_id,v_store,NULL,p_catalog_playlist_id,now())
  ON CONFLICT(origin_id) DO UPDATE SET store_id=excluded.store_id,playlist_id=NULL,catalog_playlist_id=excluded.catalog_playlist_id,updated_at=now();
END;
$function$;
REVOKE ALL ON FUNCTION public.master_set_catalog_display_playlist_v2(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.master_set_catalog_display_playlist_v2(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_catalog_display_playlist(p_store_slug text,p_origin_key text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_result jsonb;
BEGIN
  SELECT jsonb_build_object('playlist_id',p.id,'playlist_name',p.name,'items',COALESCE((
    SELECT jsonb_agg(jsonb_build_object('media_id',m.id,'media_type',m.media_type,'source_type',m.source_type,'title',m.title,'media_url',m.media_url,'description',m.description,'display_seconds',m.display_seconds,'play_mode',i.play_mode,'sort_order',i.sort_order,'link_url',i.link_url) ORDER BY i.sort_order,i.created_at)
    FROM public.store_catalog_playlist_items i JOIN public.store_tv_media m ON m.id=i.media_id AND m.store_id=p.store_id WHERE i.playlist_id=p.id
  ),'[]'::jsonb)) INTO v_result
  FROM public.stores s JOIN public.store_qr_origins q ON q.store_id=s.id AND q.origin_key=lower(trim(p_origin_key)) AND q.is_active IS TRUE
  JOIN public.catalog_display_playlist_assignments a ON a.origin_id=q.id AND a.store_id=s.id
  JOIN public.store_catalog_playlists p ON p.id=a.catalog_playlist_id AND p.store_id=s.id AND p.is_active IS TRUE
  WHERE s.slug=lower(trim(p_store_slug)) AND s.is_published IS TRUE AND s.approval_status='approved' LIMIT 1;
  IF v_result IS NOT NULL THEN RETURN v_result; END IF;
  -- Fallback keeps any legacy assignment readable if its playlist wasn't migrated.
  SELECT jsonb_build_object('playlist_id',p.id,'playlist_name',p.name,'items',COALESCE((
    SELECT jsonb_agg(jsonb_build_object('media_id',m.id,'media_type',m.media_type,'source_type',m.source_type,'title',m.title,'media_url',m.media_url,'description',m.description,'display_seconds',m.display_seconds,'play_mode',pm.play_mode,'sort_order',pm.sort_order,'link_url',pm.link_url) ORDER BY pm.sort_order,pm.created_at)
    FROM public.store_tv_playlist_media pm JOIN public.store_tv_media m ON m.id=pm.media_id AND m.store_id=p.store_id WHERE pm.playlist_id=p.id
  ),'[]'::jsonb)) INTO v_result
  FROM public.stores s JOIN public.store_qr_origins q ON q.store_id=s.id AND q.origin_key=lower(trim(p_origin_key)) AND q.is_active IS TRUE
  JOIN public.catalog_display_playlist_assignments a ON a.origin_id=q.id AND a.store_id=s.id
  JOIN public.store_tv_playlists p ON p.id=a.playlist_id AND p.store_id=s.id AND p.is_active IS TRUE
  WHERE s.slug=lower(trim(p_store_slug)) AND s.is_published IS TRUE AND s.approval_status='approved' LIMIT 1;
  RETURN COALESCE(v_result,jsonb_build_object('playlist_id',NULL,'playlist_name',NULL,'items','[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.get_catalog_display_playlist(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_catalog_display_playlist(text,text) TO anon,authenticated;
