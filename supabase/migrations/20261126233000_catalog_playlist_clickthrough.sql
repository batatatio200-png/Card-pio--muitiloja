-- Optional HTTPS click destination for each item in the menu/catalog playlist.
-- A blank value preserves existing no-click behavior; nothing is assigned or published.
ALTER TABLE public.store_tv_playlist_media
  ADD COLUMN IF NOT EXISTS link_url text NOT NULL DEFAULT '';

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.store_tv_playlist_media'::regclass
      AND conname='store_tv_playlist_media_link_url_https_check'
  ) THEN
    ALTER TABLE public.store_tv_playlist_media
      ADD CONSTRAINT store_tv_playlist_media_link_url_https_check
      CHECK (link_url='' OR (length(link_url)<=2048 AND link_url ~ '^https://[^[:space:]]+$'));
  END IF;
END;
$migration$;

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
      OR coalesce((e.value->>'display_seconds')::integer,15) NOT BETWEEN 5 AND 300
      OR (coalesce(e.value->>'link_url','')<>'' AND (length(e.value->>'link_url')>2048 OR e.value->>'link_url' !~ '^https://[^[:space:]]+$'))
  ) THEN RAISE EXCEPTION 'Há mídia, duração ou link inválido. Links precisam usar HTTPS.'; END IF;
  IF p_playlist_id IS NULL THEN
    INSERT INTO public.store_tv_playlists(store_id,name,description) VALUES(p_store_id,trim(p_name),coalesce(p_description,'')) RETURNING id INTO v_playlist_id;
  ELSE
    UPDATE public.store_tv_playlists SET name=trim(p_name),description=coalesce(p_description,''),updated_at=now()
      WHERE id=p_playlist_id AND store_id=p_store_id RETURNING id INTO v_playlist_id;
    IF v_playlist_id IS NULL THEN RAISE EXCEPTION 'Playlist não encontrada nesta loja.'; END IF;
  END IF;
  DELETE FROM public.store_tv_playlist_media WHERE playlist_id=v_playlist_id;
  INSERT INTO public.store_tv_playlist_media(playlist_id,media_id,sort_order,display_seconds,link_url)
  SELECT v_playlist_id,(e.value->>'media_id')::uuid,(e.ordinality-1)::integer,
    coalesce((e.value->>'display_seconds')::integer,15),coalesce(e.value->>'link_url','')
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
  RETURN v_playlist_id;
END;$function$;
REVOKE ALL ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_catalog_display_playlist(p_store_slug text,p_origin_key text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
SELECT COALESCE((
  SELECT jsonb_build_object(
    'playlist_id',p.id,'playlist_name',p.name,
    'items',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'media_id',m.id,'media_type',m.media_type,'title',m.title,
        'media_url',m.media_url,'description',m.description,'display_seconds',pm.display_seconds,
        'sort_order',pm.sort_order,'link_url',pm.link_url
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
