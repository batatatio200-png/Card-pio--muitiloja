-- TV media library and playlists, kept separate from the current store playlist.
-- No existing TV content, pairing, license, or terminal assignment is changed.
-- Upload limit is intentionally capped at the current Free global ceiling (50 MB).

CREATE TABLE IF NOT EXISTS public.store_tv_media (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  media_type text NOT NULL CHECK (media_type IN ('image','video')),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 150),
  media_url text NOT NULL CHECK (media_url ~ '^https://'),
  storage_path text NOT NULL,
  file_size_bytes bigint NOT NULL CHECK (file_size_bytes > 0 AND file_size_bytes <= 52428800),
  mime_type text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(store_id, storage_path)
);
CREATE INDEX IF NOT EXISTS store_tv_media_store_created_idx ON public.store_tv_media(store_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.store_tv_playlists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  description text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(store_id, id)
);
CREATE INDEX IF NOT EXISTS store_tv_playlists_store_updated_idx ON public.store_tv_playlists(store_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.store_tv_playlist_media (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  playlist_id uuid NOT NULL REFERENCES public.store_tv_playlists(id) ON DELETE CASCADE,
  media_id uuid NOT NULL REFERENCES public.store_tv_media(id) ON DELETE RESTRICT,
  sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order >= 0),
  display_seconds integer NOT NULL DEFAULT 15 CHECK (display_seconds BETWEEN 5 AND 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS store_tv_playlist_media_order_idx ON public.store_tv_playlist_media(playlist_id, sort_order, created_at);

ALTER TABLE public.store_tv_terminals ADD COLUMN IF NOT EXISTS playlist_id uuid;
DO $migration$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='store_tv_terminals_playlist_id_fkey') THEN
    ALTER TABLE public.store_tv_terminals ADD CONSTRAINT store_tv_terminals_playlist_id_fkey
      FOREIGN KEY (playlist_id) REFERENCES public.store_tv_playlists(id) ON DELETE SET NULL;
  END IF;
END;
$migration$;
CREATE INDEX IF NOT EXISTS store_tv_terminals_playlist_idx ON public.store_tv_terminals(store_id, playlist_id) WHERE playlist_id IS NOT NULL;

ALTER TABLE public.store_tv_media ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_tv_playlists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_tv_playlist_media ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_tv_media_admin_manage ON public.store_tv_media;
CREATE POLICY store_tv_media_admin_manage ON public.store_tv_media FOR ALL TO authenticated
  USING (public.is_store_admin(store_id)) WITH CHECK (public.is_store_admin(store_id));
DROP POLICY IF EXISTS store_tv_playlists_admin_manage ON public.store_tv_playlists;
CREATE POLICY store_tv_playlists_admin_manage ON public.store_tv_playlists FOR ALL TO authenticated
  USING (public.is_store_admin(store_id)) WITH CHECK (public.is_store_admin(store_id));
DROP POLICY IF EXISTS store_tv_playlists_public_read ON public.store_tv_playlists;
CREATE POLICY store_tv_playlists_public_read ON public.store_tv_playlists FOR SELECT TO anon, authenticated
  USING (is_active AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_tv_playlists.store_id AND s.is_published AND s.approval_status='approved'));
DROP POLICY IF EXISTS store_tv_playlist_media_admin_manage ON public.store_tv_playlist_media;
CREATE POLICY store_tv_playlist_media_admin_manage ON public.store_tv_playlist_media FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.store_tv_playlists p WHERE p.id=store_tv_playlist_media.playlist_id AND public.is_store_admin(p.store_id)))
  WITH CHECK (EXISTS (SELECT 1 FROM public.store_tv_playlists p JOIN public.store_tv_media m ON m.id=store_tv_playlist_media.media_id AND m.store_id=p.store_id WHERE p.id=store_tv_playlist_media.playlist_id AND public.is_store_admin(p.store_id)));
DROP POLICY IF EXISTS store_tv_playlist_media_public_read ON public.store_tv_playlist_media;
CREATE POLICY store_tv_playlist_media_public_read ON public.store_tv_playlist_media FOR SELECT TO anon, authenticated
  USING (EXISTS (SELECT 1 FROM public.store_tv_playlists p JOIN public.stores s ON s.id=p.store_id WHERE p.id=store_tv_playlist_media.playlist_id AND p.is_active AND s.is_published AND s.approval_status='approved'));
GRANT SELECT ON public.store_tv_media TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.store_tv_media TO authenticated;
GRANT SELECT ON public.store_tv_playlists, public.store_tv_playlist_media TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.store_tv_playlists, public.store_tv_playlist_media TO authenticated;

-- Separate public bucket. Raise its per-bucket limit later only after Pro is active
-- and the Storage global limit has been changed by an administrator.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('store-tv-media','store-tv-media',true,52428800,
  ARRAY['image/png','image/jpeg','image/webp','video/mp4','video/quicktime','video/webm'])
ON CONFLICT (id) DO UPDATE SET public=EXCLUDED.public, file_size_limit=EXCLUDED.file_size_limit, allowed_mime_types=EXCLUDED.allowed_mime_types;
DROP POLICY IF EXISTS store_tv_media_objects_public_read ON storage.objects;
CREATE POLICY store_tv_media_objects_public_read ON storage.objects FOR SELECT TO anon, authenticated USING (bucket_id='store-tv-media');
DROP POLICY IF EXISTS store_tv_media_objects_admin_insert ON storage.objects;
CREATE POLICY store_tv_media_objects_admin_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id='store-tv-media' AND public.is_store_admin((storage.foldername(name))[1]::uuid));
DROP POLICY IF EXISTS store_tv_media_objects_admin_update ON storage.objects;
CREATE POLICY store_tv_media_objects_admin_update ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id='store-tv-media' AND public.is_store_admin((storage.foldername(name))[1]::uuid))
  WITH CHECK (bucket_id='store-tv-media' AND public.is_store_admin((storage.foldername(name))[1]::uuid));
DROP POLICY IF EXISTS store_tv_media_objects_admin_delete ON storage.objects;
CREATE POLICY store_tv_media_objects_admin_delete ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id='store-tv-media' AND public.is_store_admin((storage.foldername(name))[1]::uuid));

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
    WHERE m.id IS NULL OR coalesce((e.value->>'display_seconds')::integer,15) NOT BETWEEN 5 AND 300
  ) THEN RAISE EXCEPTION 'Há uma mídia inválida ou tempo fora de 5 a 300 segundos.'; END IF;
  IF p_playlist_id IS NULL THEN
    INSERT INTO public.store_tv_playlists(store_id,name,description) VALUES(p_store_id,trim(p_name),coalesce(p_description,'')) RETURNING id INTO v_playlist_id;
  ELSE
    UPDATE public.store_tv_playlists SET name=trim(p_name),description=coalesce(p_description,''),updated_at=now()
      WHERE id=p_playlist_id AND store_id=p_store_id RETURNING id INTO v_playlist_id;
    IF v_playlist_id IS NULL THEN RAISE EXCEPTION 'Playlist não encontrada nesta loja.'; END IF;
  END IF;
  DELETE FROM public.store_tv_playlist_media WHERE playlist_id=v_playlist_id;
  INSERT INTO public.store_tv_playlist_media(playlist_id,media_id,sort_order,display_seconds)
  SELECT v_playlist_id,(e.value->>'media_id')::uuid,(e.ordinality-1)::integer,coalesce((e.value->>'display_seconds')::integer,15)
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
  RETURN v_playlist_id;
END;$function$;
REVOKE ALL ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_tv_playlist(uuid,uuid,text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.assign_store_tv_terminal_playlists(p_store_id uuid,p_assignments jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_row jsonb; v_terminal uuid; v_playlist uuid; v_count integer:=0;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Somente administrador da loja pode atribuir playlists.'; END IF;
  IF jsonb_typeof(coalesce(p_assignments,'[]'::jsonb)) <> 'array' THEN RAISE EXCEPTION 'Atribuições inválidas.'; END IF;
  FOR v_row IN SELECT value FROM jsonb_array_elements(coalesce(p_assignments,'[]'::jsonb)) LOOP
    v_terminal:=(v_row->>'terminal_id')::uuid;
    v_playlist:=nullif(v_row->>'playlist_id','')::uuid;
    IF v_playlist IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.store_tv_playlists p WHERE p.id=v_playlist AND p.store_id=p_store_id AND p.is_active) THEN
      RAISE EXCEPTION 'Playlist inválida para esta loja.';
    END IF;
    UPDATE public.store_tv_terminals SET playlist_id=v_playlist,updated_at=now()
      WHERE id=v_terminal AND store_id=p_store_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Terminal inválido para esta loja.'; END IF;
    v_count:=v_count+1;
  END LOOP;
  RETURN v_count;
END;$function$;
REVOKE ALL ON FUNCTION public.assign_store_tv_terminal_playlists(uuid,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.assign_store_tv_terminal_playlists(uuid,jsonb) TO authenticated;

-- Extend the existing pairing lookup with a selected playlist. Existing callers
-- still receive the same keys and old unassigned terminals keep legacy playback.
CREATE OR REPLACE FUNCTION public.get_store_tv_terminal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_slug text; v_playlist_id uuid;
BEGIN
  SELECT t.store_id,s.slug,t.playlist_id INTO v_store_id,v_slug,v_playlist_id
  FROM public.store_tv_terminals t
  JOIN public.stores s ON s.id=t.store_id
  JOIN public.store_tv_licenses l ON l.id=t.license_id AND l.store_id=t.store_id AND l.status='active'
  WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
    AND s.is_published=true AND s.approval_status='approved';
  IF v_store_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
  RETURN jsonb_build_object('store_slug',v_slug,'store_id',v_store_id,'playlist_id',v_playlist_id);
END;$function$;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
DROP POLICY IF EXISTS store_tv_media_public_read ON public.store_tv_media;
CREATE POLICY store_tv_media_public_read ON public.store_tv_media FOR SELECT TO anon, authenticated
  USING (EXISTS (
    SELECT 1 FROM public.store_tv_playlist_media pm
    JOIN public.store_tv_playlists p ON p.id=pm.playlist_id AND p.is_active
    JOIN public.stores s ON s.id=p.store_id AND s.is_published AND s.approval_status='approved'
    WHERE pm.media_id=store_tv_media.id AND p.store_id=store_tv_media.store_id
  ));
