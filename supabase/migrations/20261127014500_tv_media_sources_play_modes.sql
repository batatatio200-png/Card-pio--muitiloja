-- Add YouTube link sources and per-item video playback modes to the TV library.
-- Existing uploaded files, playlists, terminal assignments, and pairings remain unchanged.

ALTER TABLE public.store_tv_media
  ADD COLUMN IF NOT EXISTS source_type text NOT NULL DEFAULT 'upload';
ALTER TABLE public.store_tv_media
  ALTER COLUMN storage_path DROP NOT NULL;
ALTER TABLE public.store_tv_media
  DROP CONSTRAINT IF EXISTS store_tv_media_file_size_bytes_check;
ALTER TABLE public.store_tv_media
  DROP CONSTRAINT IF EXISTS store_tv_media_source_metadata_check;
ALTER TABLE public.store_tv_media
  ADD CONSTRAINT store_tv_media_source_metadata_check CHECK (
    (source_type='upload' AND storage_path IS NOT NULL AND file_size_bytes BETWEEN 1 AND 52428800)
    OR
    (source_type='youtube' AND media_type='video' AND storage_path IS NULL AND file_size_bytes=0
      AND mime_type='application/x-youtube'
      AND media_url ~ '^https://(www[.])?(youtube[.]com|m[.]youtube[.]com|youtu[.]be)/')
    OR
    (source_type='canva' AND media_type='video' AND storage_path IS NULL AND file_size_bytes=0
      AND mime_type='application/x-canva-url'
      AND media_url ~ '^https://www[.]canva[.]com/design/[A-Za-z0-9_-]+/')
  );
ALTER TABLE public.store_tv_media
  DROP CONSTRAINT IF EXISTS store_tv_media_source_type_check;
ALTER TABLE public.store_tv_media
  ADD CONSTRAINT store_tv_media_source_type_check CHECK (source_type IN ('upload','youtube','canva'));

ALTER TABLE public.store_tv_playlist_media
  ADD COLUMN IF NOT EXISTS play_mode text NOT NULL DEFAULT 'seconds';
ALTER TABLE public.store_tv_playlist_media
  DROP CONSTRAINT IF EXISTS store_tv_playlist_media_play_mode_check;
ALTER TABLE public.store_tv_playlist_media
  ADD CONSTRAINT store_tv_playlist_media_play_mode_check CHECK (play_mode IN ('seconds','until_end'));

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
      OR coalesce(e.value->>'play_mode','seconds') NOT IN ('seconds','until_end')
      OR (coalesce(e.value->>'play_mode','seconds')='until_end' AND (m.media_type<>'video' OR m.source_type='canva'))
      OR (coalesce(e.value->>'link_url','')<>'' AND (length(e.value->>'link_url')>2048 OR e.value->>'link_url' !~ '^https://[^[:space:]]+$'))
  ) THEN RAISE EXCEPTION 'Há mídia, duração, modo de reprodução ou link inválido. Links precisam usar HTTPS; “até o final” só vale para vídeos.'; END IF;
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
  SELECT v_playlist_id,(e.value->>'media_id')::uuid,(e.ordinality-1)::integer,
    coalesce((e.value->>'display_seconds')::integer,15),coalesce(e.value->>'link_url',''),coalesce(e.value->>'play_mode','seconds')
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
  RETURN v_playlist_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) TO authenticated;
