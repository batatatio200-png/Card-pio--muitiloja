-- DRAFT ONLY — canonical per-terminal composition contract for PR #51.
-- Do not apply to any database. Requires security review + isolated DB tests.
-- This is the sole canonical draft migration; 061 is an inert superseded stub.

CREATE TABLE IF NOT EXISTS public.tv_terminal_compositions (
  terminal_id uuid PRIMARY KEY REFERENCES public.store_tv_terminals(id) ON DELETE CASCADE,
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  layout jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT tv_terminal_compositions_store_terminal_unique UNIQUE (store_id, terminal_id)
);
ALTER TABLE public.tv_terminal_compositions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.tv_terminal_compositions FROM PUBLIC, anon, authenticated;

-- Strict v1 schema mirrors TVCompositionRenderer.normalizedLayout().
-- Persist layout/settings only: no products, orders, customer names or other live data.
CREATE OR REPLACE FUNCTION public.tv_layout_v1_is_valid(p_layout jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $fn$
DECLARE
  v_m jsonb; v_ids text[] := ARRAY[]::text[]; v_key text; v_num numeric;
  v_type text; v_src text;
BEGIN
  IF p_layout IS NULL OR jsonb_typeof(p_layout) <> 'object'
    OR octet_length(p_layout::text) > 32768
    OR NOT (p_layout ?& ARRAY['version','modules','background','textColor','queueEnabled'])
    OR p_layout->'version' <> '1'::jsonb
    OR jsonb_typeof(p_layout->'modules') <> 'array'
    OR jsonb_typeof(p_layout->'background') <> 'string'
    OR (p_layout->>'background') !~ '^#[0-9A-Fa-f]{6}$'
    OR jsonb_typeof(p_layout->'textColor') <> 'string'
    OR (p_layout->>'textColor') !~ '^#[0-9A-Fa-f]{6}$'
    OR jsonb_typeof(p_layout->'queueEnabled') <> 'boolean' THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_layout) AS keys(key) WHERE key NOT IN ('version','modules','background','textColor','queueEnabled'))
    OR jsonb_array_length(p_layout->'modules') > 30 THEN RETURN false; END IF;

  FOR v_m IN SELECT value FROM jsonb_array_elements(p_layout->'modules') LOOP
    IF jsonb_typeof(v_m) <> 'object'
      OR NOT (v_m ?& ARRAY['id','type','x','y','w','h','z'])
      OR jsonb_typeof(v_m->'id') <> 'string'
      OR (v_m->>'id') !~ '^[A-Za-z0-9_-]{1,80}$'
      OR (v_m->>'id') = ANY(v_ids)
      OR jsonb_typeof(v_m->'type') <> 'string' THEN RETURN false; END IF;
    v_type := v_m->>'type';
    IF v_type NOT IN ('catalog','image','video','clock','text','queue') THEN RETURN false; END IF;
    v_ids := array_append(v_ids,v_m->>'id');

    IF EXISTS (
      SELECT 1 FROM jsonb_object_keys(v_m) AS keys(key)
      WHERE key NOT IN ('id','type','x','y','w','h','z')
        AND NOT (v_type IN ('text','queue') AND key = 'title')
        AND NOT (v_type = 'text' AND key = 'text')
        AND NOT (v_type = 'image' AND key IN ('src','fit','alt'))
        AND NOT (v_type = 'video' AND key IN ('src','muted','controls'))
    ) THEN RETURN false; END IF;

    FOREACH v_key IN ARRAY ARRAY['x','y','w','h','z'] LOOP
      IF jsonb_typeof(v_m->v_key) <> 'number' THEN RETURN false; END IF;
      v_num := (v_m->>v_key)::numeric;
      IF v_num < 0 OR v_num > 100 THEN RETURN false; END IF;
    END LOOP;
    IF (v_m->>'w')::numeric < 8 OR (v_m->>'h')::numeric < 8
      OR (v_m->>'x')::numeric + (v_m->>'w')::numeric > 100
      OR (v_m->>'y')::numeric + (v_m->>'h')::numeric > 100
      OR trunc((v_m->>'z')::numeric) <> (v_m->>'z')::numeric THEN RETURN false; END IF;

    IF v_type IN ('text','queue') AND v_m ? 'title' AND
      (jsonb_typeof(v_m->'title') <> 'string' OR length(v_m->>'title') > 80) THEN RETURN false; END IF;
    IF v_type = 'text' THEN
      IF NOT (v_m ? 'text') OR jsonb_typeof(v_m->'text') <> 'string' OR length(v_m->>'text') > 500 THEN RETURN false; END IF;
    ELSIF v_type = 'image' THEN
      IF NOT (v_m ?& ARRAY['src','fit','alt']) OR jsonb_typeof(v_m->'src') <> 'string'
        OR length(v_m->>'src') > 2048 OR jsonb_typeof(v_m->'fit') <> 'string'
        OR v_m->>'fit' NOT IN ('contain','cover') OR jsonb_typeof(v_m->'alt') <> 'string'
        OR length(v_m->>'alt') > 160 THEN RETURN false; END IF;
      v_src := v_m->>'src';
      IF v_src !~* '^https://[a-z0-9]{20}\.supabase\.(co|in)(/[^?#]*)?(\?[^#]*)?(#.*)?$' THEN RETURN false; END IF;
    ELSIF v_type = 'video' THEN
      IF NOT (v_m ?& ARRAY['src','muted','controls']) OR jsonb_typeof(v_m->'src') <> 'string'
        OR length(v_m->>'src') > 2048 OR jsonb_typeof(v_m->'muted') <> 'boolean'
        OR jsonb_typeof(v_m->'controls') <> 'boolean' THEN RETURN false; END IF;
      v_src := v_m->>'src';
      IF NOT (
        v_src ~* '^https://(www\.|m\.)?youtube\.com/[^?#]*(\?[^#]*)?(#.*)?$'
        OR v_src ~* '^https://youtu\.be/[^?#]*(\?[^#]*)?(#.*)?$'
        OR v_src ~* '^https://(www\.)?vimeo\.com/[^?#]*(\?[^#]*)?(#.*)?$'
        OR (v_src ~* '^https://[a-z0-9]{20}\.supabase\.(co|in)/[^?#]+\.(mp4|webm|ogv|ogg)(\?[^#]*)?(#.*)?$')
      ) THEN RETURN false; END IF;
    END IF;
  END LOOP;
  RETURN true;
EXCEPTION WHEN numeric_value_out_of_range OR invalid_text_representation THEN RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION public.tv_layout_v1_is_valid(jsonb) FROM PUBLIC, anon, authenticated;

-- Admin-only read of an approved store's currently active, paired and licensed terminal.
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
  SELECT * INTO v_row FROM public.tv_terminal_compositions c
    WHERE c.terminal_id=p_terminal_id AND c.store_id=v_store;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('version',0,'layout',jsonb_build_object(
      'version',1,'modules','[]'::jsonb,'background','#101827','textColor','#f5f7fa','queueEnabled',false));
  END IF;
  RETURN jsonb_build_object('version',v_row.version,'layout',v_row.layout,'updated_at',v_row.updated_at);
END;
$fn$;
REVOKE ALL ON FUNCTION public.get_tv_terminal_composition_admin(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_tv_terminal_composition_admin(uuid) TO authenticated;

-- Optimistic save. Lock and re-check terminal/license/store scope inside the transaction.
CREATE OR REPLACE FUNCTION public.save_tv_terminal_composition_admin(p_terminal_id uuid,p_expected_version bigint,p_layout jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_store uuid; v_new_version bigint; v_saved_at timestamptz;
BEGIN
  IF p_expected_version IS NULL OR p_expected_version < 0 OR NOT public.tv_layout_v1_is_valid(p_layout)
    THEN RAISE EXCEPTION 'Layout inválido ou versão ausente.' USING ERRCODE='22023'; END IF;
  SELECT tv.store_id INTO v_store FROM public.store_tv_terminals tv
  JOIN public.stores s ON s.id=tv.store_id AND s.approval_status='approved'
  JOIN public.store_tv_licenses l ON l.id=tv.license_id AND l.store_id=tv.store_id AND l.status='active'
  WHERE tv.id=p_terminal_id AND tv.is_active AND tv.paired_at IS NOT NULL FOR UPDATE OF tv,s,l;
  IF v_store IS NULL OR auth.uid() IS NULL OR NOT public.is_store_admin(v_store)
    THEN RAISE EXCEPTION 'Terminal indisponível ou sem permissão.' USING ERRCODE='42501'; END IF;
  IF p_expected_version=0 THEN
    INSERT INTO public.tv_terminal_compositions(terminal_id,store_id,version,layout)
    VALUES(p_terminal_id,v_store,1,p_layout) ON CONFLICT(terminal_id) DO NOTHING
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


-- Secure TV player read contract paired with PR #50's tv-device-token/content
-- Edge Functions. Service role only; every call revalidates terminal/store/license.
CREATE OR REPLACE FUNCTION public.tv_device_minimal_content(p_terminal_id uuid,p_expected_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_version bigint; v_layout jsonb; v_products jsonb;
BEGIN
  IF p_terminal_id IS NULL OR p_expected_store_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.store_tv_terminals t
    JOIN public.stores s ON s.id=t.store_id AND s.id=p_expected_store_id
    JOIN public.store_tv_licenses l ON l.id=t.license_id AND l.store_id=t.store_id AND l.status='active'
    WHERE t.id=p_terminal_id AND t.store_id=p_expected_store_id
      AND t.is_active AND t.paired_at IS NOT NULL AND s.is_published AND s.approval_status='approved'
  ) THEN RETURN NULL; END IF;
  SELECT c.version,c.layout INTO v_version,v_layout FROM public.tv_terminal_compositions c
    WHERE c.terminal_id=p_terminal_id AND c.store_id=p_expected_store_id;
  IF v_version IS NULL THEN
    RETURN jsonb_build_object('enabled',false,'terminal_id',p_terminal_id,'store_id',p_expected_store_id,
      'version',0,'layout',jsonb_build_object('version',1,'modules','[]'::jsonb,
        'background','#101827','textColor','#f5f7fa','queueEnabled',false),
      'products','[]'::jsonb,'queue_enabled',false);
  END IF;
  IF NOT public.tv_layout_v1_is_valid(v_layout) THEN RETURN NULL; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_layout->'modules') AS m WHERE m->>'type'='catalog') THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('name',p.name,'price',p.price) ORDER BY p.sort_order,p.name),'[]'::jsonb)
      INTO v_products FROM (SELECT name,price,sort_order FROM public.products
        WHERE store_id=p_expected_store_id AND is_available=true ORDER BY sort_order,name LIMIT 100) p;
  ELSE v_products := '[]'::jsonb; END IF;
  UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id AND store_id=p_expected_store_id;
  RETURN jsonb_build_object('enabled',true,'terminal_id',p_terminal_id,'store_id',p_expected_store_id,
    'version',v_version,'layout',v_layout,'products',v_products,
    'queue_enabled',coalesce((v_layout->>'queueEnabled')::boolean,false));
END;
$fn$;
REVOKE ALL ON FUNCTION public.tv_device_minimal_content(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tv_device_minimal_content(uuid,uuid) TO service_role;
