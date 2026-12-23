-- Per-terminal playlist rotation plus per-item date/time/day restrictions.
-- Additive only: existing TV terminal assignments and stored playlists are preserved.
ALTER TABLE public.store_tv_playlists
  ADD COLUMN IF NOT EXISTS rotation_mode text NOT NULL DEFAULT 'ordered';

DO $rotation_mode_check$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='store_tv_playlists_rotation_mode_check') THEN
    ALTER TABLE public.store_tv_playlists
      ADD CONSTRAINT store_tv_playlists_rotation_mode_check CHECK (rotation_mode IN ('ordered','random'));
  END IF;
END;
$rotation_mode_check$;

ALTER TABLE public.store_tv_playlist_media
  ADD COLUMN IF NOT EXISTS starts_on date,
  ADD COLUMN IF NOT EXISTS ends_on date,
  ADD COLUMN IF NOT EXISTS weekday_mask smallint NOT NULL DEFAULT 127,
  ADD COLUMN IF NOT EXISTS time_start time,
  ADD COLUMN IF NOT EXISTS time_end time;

DO $item_schedule_checks$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='store_tv_playlist_media_dates_check') THEN
    ALTER TABLE public.store_tv_playlist_media
      ADD CONSTRAINT store_tv_playlist_media_dates_check CHECK (starts_on IS NULL OR ends_on IS NULL OR ends_on >= starts_on);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='store_tv_playlist_media_weekdays_check') THEN
    ALTER TABLE public.store_tv_playlist_media
      ADD CONSTRAINT store_tv_playlist_media_weekdays_check CHECK (weekday_mask BETWEEN 1 AND 127);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='store_tv_playlist_media_time_pair_check') THEN
    ALTER TABLE public.store_tv_playlist_media
      ADD CONSTRAINT store_tv_playlist_media_time_pair_check CHECK ((time_start IS NULL) = (time_end IS NULL));
  END IF;
END;
$item_schedule_checks$;

CREATE OR REPLACE FUNCTION public.save_store_tv_playlist_v2(
  p_store_id uuid,p_playlist_id uuid,p_name text,p_description text,
  p_rotation_mode text,p_items jsonb
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_playlist_id uuid; v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Somente administrador da loja pode salvar playlists.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN
    RAISE EXCEPTION 'Loja não aprovada.';
  END IF;
  IF length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'Informe um nome de playlist (até 120 caracteres).'; END IF;
  IF coalesce(p_rotation_mode,'ordered') NOT IN ('ordered','random') THEN RAISE EXCEPTION 'Modo de rotação inválido.'; END IF;
  IF jsonb_typeof(coalesce(p_items,'[]'::jsonb)) <> 'array' THEN RAISE EXCEPTION 'Itens da playlist inválidos.'; END IF;
  SELECT count(*) INTO v_count FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb));
  IF v_count > 500 THEN RAISE EXCEPTION 'A playlist ultrapassa 500 itens.'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) AS e(value)
    LEFT JOIN public.store_tv_media m ON m.id=(e.value->>'media_id')::uuid AND m.store_id=p_store_id
    WHERE m.id IS NULL
      OR coalesce((e.value->>'display_seconds')::integer,15) NOT BETWEEN 5 AND 300
      OR coalesce((e.value->>'weekday_mask')::integer,127) NOT BETWEEN 1 AND 127
      OR coalesce(e.value->>'play_mode','seconds') NOT IN ('seconds','until_end')
      OR (coalesce(e.value->>'link_url','')<>'' AND coalesce(e.value->>'link_url','') !~* '^https://')
      OR (nullif(e.value->>'starts_on','') IS NOT NULL AND nullif(e.value->>'ends_on','') IS NOT NULL AND (e.value->>'ends_on')::date < (e.value->>'starts_on')::date)
      OR ((nullif(e.value->>'time_start','') IS NULL) <> (nullif(e.value->>'time_end','') IS NULL))
  ) THEN RAISE EXCEPTION 'Há mídia inválida ou uma regra de exibição incompleta.'; END IF;
  IF p_playlist_id IS NULL THEN
    INSERT INTO public.store_tv_playlists(store_id,name,description,rotation_mode)
      VALUES(p_store_id,trim(p_name),coalesce(p_description,''),coalesce(p_rotation_mode,'ordered'))
      RETURNING id INTO v_playlist_id;
  ELSE
    UPDATE public.store_tv_playlists
      SET name=trim(p_name),description=coalesce(p_description,''),rotation_mode=coalesce(p_rotation_mode,'ordered'),updated_at=now()
      WHERE id=p_playlist_id AND store_id=p_store_id RETURNING id INTO v_playlist_id;
    IF v_playlist_id IS NULL THEN RAISE EXCEPTION 'Playlist não encontrada nesta loja.'; END IF;
  END IF;
  DELETE FROM public.store_tv_playlist_media WHERE playlist_id=v_playlist_id;
  INSERT INTO public.store_tv_playlist_media(
    playlist_id,media_id,sort_order,display_seconds,link_url,play_mode,starts_on,ends_on,weekday_mask,time_start,time_end
  )
  SELECT v_playlist_id,(e.value->>'media_id')::uuid,(e.ordinality-1)::integer,
    coalesce((e.value->>'display_seconds')::integer,15),coalesce(e.value->>'link_url',''),
    CASE WHEN e.value->>'play_mode'='until_end' THEN 'until_end' ELSE 'seconds' END,
    nullif(e.value->>'starts_on','')::date,nullif(e.value->>'ends_on','')::date,
    coalesce((e.value->>'weekday_mask')::smallint,127),nullif(e.value->>'time_start','')::time,nullif(e.value->>'time_end','')::time
  FROM jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
  RETURN v_playlist_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_tv_playlist_v2(uuid,uuid,text,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_tv_playlist_v2(uuid,uuid,text,text,text,jsonb) TO authenticated;
