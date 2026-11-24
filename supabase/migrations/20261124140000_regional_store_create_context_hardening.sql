-- Harden regional store creation against caller-forged custom GUCs.
-- Additive TEST-first follow-up to regional_partner_sublicenses.
-- A custom GUC alone is caller-forgeable. Use an unexposed, single-use transaction
-- authorization row bound to backend, transaction, user, grant, and exact store id.
CREATE SCHEMA IF NOT EXISTS regional_private;
REVOKE ALL ON SCHEMA regional_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE IF NOT EXISTS regional_private.store_create_contexts (
  token uuid PRIMARY KEY,
  backend_pid integer NOT NULL,
  transaction_id bigint NOT NULL,
  grant_id uuid NOT NULL REFERENCES public.regional_master_grants(id) ON DELETE RESTRICT,
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  store_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (backend_pid,transaction_id,store_id)
);
ALTER TABLE regional_private.store_create_contexts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE regional_private.store_create_contexts FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.guard_regional_store_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_token uuid; v_grant uuid;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RETURN NEW; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=auth.uid()) THEN RETURN NEW; END IF;
  BEGIN v_token:=nullif(current_setting('app.regional_store_create_token',true),'')::uuid;
  EXCEPTION WHEN OTHERS THEN v_token:=NULL; END;
  DELETE FROM regional_private.store_create_contexts c
  USING public.regional_master_grants g
  LEFT JOIN public.regional_master_grants p ON p.id=g.parent_grant_id
  WHERE c.token=v_token AND c.backend_pid=pg_catalog.pg_backend_pid()
    AND c.transaction_id=pg_catalog.txid_current() AND c.owner_user_id=auth.uid()
    AND c.store_id=NEW.id AND c.grant_id=g.id AND g.regional_user_id=auth.uid()
    AND g.status='active' AND 'catalog_store'=ANY(g.capabilities)
    AND g.stores_consumed<=g.store_license_quota
    AND (g.parent_grant_id IS NULL OR (p.status='active' AND 'catalog_sublicense'=ANY(p.capabilities)))
  RETURNING c.grant_id INTO v_grant;
  IF NOT FOUND OR NEW.owner_user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Conta com licença regional: cadastre lojas somente pelo fluxo autorizado e dentro da quota.';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.guard_regional_store_insert() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.regional_master_create_store(
  p_grant_id uuid,p_name text,p_slug text,p_phone text,p_latitude double precision,p_longitude double precision
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_grant public.regional_master_grants%rowtype; v_root public.regional_master_grants%rowtype;
  v_region public.regional_master_regions%rowtype; v_store_id uuid; v_create_token uuid; v_remaining integer;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Entre em uma conta licenciada para cadastrar loja.'; END IF;
  SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid();
  IF NOT FOUND OR v_grant.status<>'active' OR NOT ('catalog_store'=ANY(v_grant.capabilities)) THEN
    RAISE EXCEPTION 'Licença ativa de catálogo não encontrada.';
  END IF;
  IF v_grant.parent_grant_id IS NULL THEN
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.id AND status='active' FOR UPDATE;
    v_grant:=v_root;
    v_remaining:=public.regional_parent_remaining(v_root.id);
    IF v_remaining<1 THEN RAISE EXCEPTION 'Quota de lojas esgotada ou reservada para parceiros.'; END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  ELSE
    -- Lock root first, then child: serialize with parent allocation/status changes.
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.parent_grant_id FOR UPDATE;
    IF NOT FOUND OR v_root.status<>'active' OR NOT ('catalog_sublicense'=ANY(v_root.capabilities)) THEN
      RAISE EXCEPTION 'A licença principal está indisponível.';
    END IF;
    SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid() FOR UPDATE;
    IF NOT FOUND OR v_grant.status<>'active' OR v_grant.parent_grant_id<>v_root.id
       OR v_grant.capabilities IS DISTINCT FROM ARRAY['catalog_store']::text[]
       OR v_grant.stores_consumed>=v_grant.store_license_quota THEN
      RAISE EXCEPTION 'Quota da licença de parceiro esgotada ou licença inativa.';
    END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'A região da licença principal ainda não foi delimitada.'; END IF;
  IF NOT public.regional_point_inside_boundary(p_latitude,p_longitude,v_region.boundary_type,v_region.center_latitude,
      v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) THEN
    RAISE EXCEPTION 'O ponto informado fica fora da região autorizada da licença principal.';
  END IF;
  IF coalesce(length(trim(p_name)),0)=0 OR length(trim(p_name))>120 THEN RAISE EXCEPTION 'Informe um nome válido para a loja.'; END IF;
  IF p_slug IS NULL OR coalesce(length(trim(p_slug)),0)=0 OR length(trim(p_slug))>80 OR trim(p_slug) ~ '[^a-z0-9-]'
     OR left(trim(p_slug),1)='-' OR right(trim(p_slug),1)='-' OR position('--' in trim(p_slug))>0 THEN
    RAISE EXCEPTION 'Use letras minúsculas, números e hífens no endereço.';
  END IF;
  v_store_id:=pg_catalog.gen_random_uuid();
  v_create_token:=pg_catalog.gen_random_uuid();
  UPDATE public.regional_master_grants SET stores_consumed=stores_consumed+1 WHERE id=v_grant.id;
  INSERT INTO regional_private.store_create_contexts(token,backend_pid,transaction_id,grant_id,owner_user_id,store_id)
    VALUES(v_create_token,pg_catalog.pg_backend_pid(),pg_catalog.txid_current(),v_grant.id,auth.uid(),v_store_id);
  PERFORM pg_catalog.set_config('app.regional_store_create_token',v_create_token::text,true);
  INSERT INTO public.stores(id,name,slug,phone,owner_user_id,is_published,approval_status)
    VALUES(v_store_id,trim(p_name),lower(trim(p_slug)),nullif(trim(p_phone),''),auth.uid(),false,'payment_pending');
  PERFORM pg_catalog.set_config('app.regional_store_create_token','',true);
  INSERT INTO public.regional_store_licenses(grant_id,store_id,license_kind,status)
    VALUES(v_grant.id,v_store_id,'base_store','pending_store_approval');
  INSERT INTO public.store_locations(store_id,latitude,longitude) VALUES(v_store_id,p_latitude,p_longitude);
  RETURN jsonb_build_object('store_id',v_store_id,'license_status','pending_store_approval',
    'stores_consumed',v_grant.stores_consumed+1,'remaining',greatest(0,v_grant.store_license_quota-v_grant.stores_consumed-1),
    'parent_grant_id',v_grant.parent_grant_id);
END; $$;
