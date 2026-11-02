-- DRAFT ONLY. Do not apply: fixture/security/integration review required.
-- Additive per-terminal persistence. No grants to anon, no direct client writes.
CREATE TABLE IF NOT EXISTS public.tv_terminal_compositions (
  terminal_id uuid PRIMARY KEY REFERENCES public.store_tv_terminals(id) ON DELETE CASCADE,
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  layout jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.tv_terminal_compositions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.tv_terminal_compositions FROM PUBLIC, anon, authenticated;

-- This strict server validator deliberately allows only structural modules.
-- Media sources, video URLs and real-order data are NOT yet enabled.
CREATE OR REPLACE FUNCTION public.tv_layout_v1_is_valid(p_layout jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $fn$
DECLARE
  v_m jsonb; v_ids text[] := ARRAY[]::text[]; v_key text; v_num numeric;
BEGIN
  IF p_layout IS NULL OR jsonb_typeof(p_layout) <> 'object'
    OR octet_length(p_layout::text) > 32768
    OR NOT (p_layout ? 'version' AND p_layout ? 'modules')
    OR p_layout->'version' <> '1'::jsonb
    OR jsonb_typeof(p_layout->'modules') <> 'array' THEN RETURN false; END IF;
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(p_layout) k WHERE k NOT IN ('version','modules'))
    OR jsonb_array_length(p_layout->'modules') > 30 THEN RETURN false; END IF;
  FOR v_m IN SELECT value FROM jsonb_array_elements(p_layout->'modules') LOOP
    IF jsonb_typeof(v_m) <> 'object'
      OR EXISTS (SELECT 1 FROM jsonb_object_keys(v_m) k WHERE k NOT IN ('id','type','x','y','w','h','z','title'))
      OR NOT (v_m ?& ARRAY['id','type','x','y','w','h','z','title'])
      OR jsonb_typeof(v_m->'id') <> 'string'
      OR (v_m->>'id') !~ '^[A-Za-z0-9_-]{1,80}$'
      OR (v_m->>'id') = ANY(v_ids)
      OR jsonb_typeof(v_m->'type') <> 'string'
      OR (v_m->>'type') NOT IN ('catalog','clock','text')
      OR jsonb_typeof(v_m->'title') <> 'string'
      OR length(v_m->>'title') > 100 THEN RETURN false; END IF;
    v_ids := array_append(v_ids,v_m->>'id');
    FOREACH v_key IN ARRAY ARRAY['x','y','w','h','z'] LOOP
      IF jsonb_typeof(v_m->v_key) <> 'number' THEN RETURN false; END IF;
      v_num := (v_m->>v_key)::numeric;
      IF v_num < 0 OR v_num > 1000 THEN RETURN false; END IF;
    END LOOP;
    IF (v_m->>'w')::numeric < 8 OR (v_m->>'h')::numeric < 8
      OR (v_m->>'w')::numeric > 100 OR (v_m->>'h')::numeric > 100
      OR (v_m->>'x')::numeric + (v_m->>'w')::numeric > 100
      OR (v_m->>'y')::numeric + (v_m->>'h')::numeric > 100
      OR (v_m->>'z')::numeric < 1 OR (v_m->>'z')::numeric > 1000
      OR trunc((v_m->>'z')::numeric) <> (v_m->>'z')::numeric THEN RETURN false; END IF;
  END LOOP;
  RETURN true;
EXCEPTION WHEN numeric_value_out_of_range OR invalid_text_representation THEN RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION public.tv_layout_v1_is_valid(jsonb) FROM PUBLIC, anon, authenticated;

-- Only the authenticated administrator of the actual store can read the draft.
CREATE OR REPLACE FUNCTION public.get_tv_terminal_composition_admin(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_store uuid; v_row public.tv_terminal_compositions%ROWTYPE;
BEGIN
  SELECT tv.store_id INTO v_store FROM public.store_tv_terminals tv
  JOIN public.stores s ON s.id=tv.store_id AND s.approval_status='approved'
  JOIN public.store_tv_licenses l ON l.id=tv.license_id AND l.store_id=tv.store_id AND l.status='active'
  WHERE tv.id=p_terminal_id AND tv.is_active AND tv.paired_at IS NOT NULL;
  IF v_store IS NULL OR auth.uid() IS NULL OR NOT public.is_store_admin(v_store)
    THEN RAISE EXCEPTION 'Terminal indisponível ou sem permissão.' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_row FROM public.tv_terminal_compositions c WHERE c.terminal_id=p_terminal_id AND c.store_id=v_store;
  IF NOT FOUND THEN RETURN jsonb_build_object('version',0,'layout',jsonb_build_object('version',1,'modules','[]'::jsonb)); END IF;
  RETURN jsonb_build_object('version',v_row.version,'layout',v_row.layout,'updated_at',v_row.updated_at);
END;
$fn$;
REVOKE ALL ON FUNCTION public.get_tv_terminal_composition_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_tv_terminal_composition_admin(uuid) TO authenticated;

-- Save checks version to avoid overwriting concurrent edits or unrelated settings.
CREATE OR REPLACE FUNCTION public.save_tv_terminal_composition_admin(p_terminal_id uuid,p_expected_version bigint,p_layout jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_store uuid; v_new_version bigint; v_saved_at timestamptz;
BEGIN
  IF p_expected_version IS NULL OR p_expected_version < 0 OR NOT public.tv_layout_v1_is_valid(p_layout)
    THEN RAISE EXCEPTION 'Layout inválido ou versão ausente.' USING ERRCODE='22023'; END IF;
  SELECT tv.store_id INTO v_store FROM public.store_tv_terminals tv
  JOIN public.stores s ON s.id=tv.store_id AND s.approval_status='approved'
  JOIN public.store_tv_licenses l ON l.id=tv.license_id AND l.store_id=tv.store_id AND l.status='active'
  WHERE tv.id=p_terminal_id AND tv.is_active AND tv.paired_at IS NOT NULL
  FOR UPDATE OF tv;
  IF v_store IS NULL OR auth.uid() IS NULL OR NOT public.is_store_admin(v_store)
    THEN RAISE EXCEPTION 'Terminal indisponível ou sem permissão.' USING ERRCODE='42501'; END IF;
  IF p_expected_version=0 THEN
    INSERT INTO public.tv_terminal_compositions(terminal_id,store_id,version,layout)
    VALUES(p_terminal_id,v_store,1,p_layout)
    ON CONFLICT(terminal_id) DO NOTHING
    RETURNING version,updated_at INTO v_new_version,v_saved_at;
  ELSE
    UPDATE public.tv_terminal_compositions SET layout=p_layout,version=version+1,updated_at=now()
    WHERE terminal_id=p_terminal_id AND store_id=v_store AND version=p_expected_version
    RETURNING version,updated_at INTO v_new_version,v_saved_at;
  END IF;
  IF v_new_version IS NULL THEN RAISE EXCEPTION 'Layout alterado por outra sessão. Recarregue antes de salvar.' USING ERRCODE='40001'; END IF;
  RETURN jsonb_build_object('version',v_new_version,'updated_at',v_saved_at);
END;
$fn$;
REVOKE ALL ON FUNCTION public.save_tv_terminal_composition_admin(uuid,bigint,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_tv_terminal_composition_admin(uuid,bigint,jsonb) TO authenticated;
