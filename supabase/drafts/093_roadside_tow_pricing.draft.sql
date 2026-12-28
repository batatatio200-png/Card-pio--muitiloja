-- Draft for TEST review only. Do not apply to production.
-- Store-only Socorro/Guincho: scoped to the existing Mecânica do Crioulo listing (catalog_appointments).
-- No public write RPC, public price listing, or direct table grants are created here.

CREATE TABLE public.roadside_service_settings (
 store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
 is_enabled boolean NOT NULL DEFAULT false,
 base_price_cents integer NOT NULL CHECK(base_price_cents BETWEEN 0 AND 100000000),
 price_per_km_cents integer NOT NULL CHECK(price_per_km_cents BETWEEN 0 AND 10000000),
 origin_address text NOT NULL CHECK(length(trim(origin_address)) BETWEEN 5 AND 500),
 updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid REFERENCES auth.users(id)
);
ALTER TABLE public.roadside_service_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.roadside_service_settings FROM PUBLIC,anon,authenticated;
CREATE TABLE public.roadside_service_requests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 idempotency_key uuid NOT NULL, customer_name text NOT NULL CHECK(length(trim(customer_name)) BETWEEN 1 AND 120),
 customer_phone text NOT NULL CHECK(length(trim(customer_phone)) BETWEEN 8 AND 30), destination_address text NOT NULL CHECK(length(trim(destination_address)) BETWEEN 5 AND 500),
 origin_address_snapshot text NOT NULL CHECK(length(trim(origin_address_snapshot)) BETWEEN 5 AND 500),
 distance_method text NOT NULL CHECK(distance_method IN ('real_route','estimated_manual')),
 outbound_distance_km numeric(9,3) NOT NULL CHECK(outbound_distance_km>0 AND outbound_distance_km<=500),
 return_distance_km numeric(9,3) NOT NULL CHECK(return_distance_km>0 AND return_distance_km<=500),
 distance_total_km numeric(10,3) GENERATED ALWAYS AS(outbound_distance_km+return_distance_km) STORED,
 base_price_cents_snapshot integer NOT NULL CHECK(base_price_cents_snapshot>=0), price_per_km_cents_snapshot integer NOT NULL CHECK(price_per_km_cents_snapshot>=0),
 total_price_cents_snapshot bigint NOT NULL CHECK(total_price_cents_snapshot>=0),
 status text NOT NULL DEFAULT 'requested' CHECK(status IN ('requested','accepted','completed','cancelled')),
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(store_id,idempotency_key), UNIQUE(id,store_id)
);
CREATE INDEX roadside_requests_store_created_idx ON public.roadside_service_requests(store_id,created_at DESC);
ALTER TABLE public.roadside_service_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.roadside_service_requests FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.roadside_admin_get_settings(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.roadside_service_settings%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao administrador da loja.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.slug='mecanica-do-crioulo' AND s.business_model='catalog_appointments') THEN RAISE EXCEPTION 'Socorro/guincho não está disponível para esta loja.'; END IF;
 SELECT * INTO v FROM public.roadside_service_settings WHERE store_id=p_store_id;
 IF NOT FOUND THEN RETURN jsonb_build_object('configured',false,'is_enabled',false); END IF;
 RETURN jsonb_build_object('configured',true,'is_enabled',false,'base_price_cents',v.base_price_cents,'price_per_km_cents',v.price_per_km_cents,'origin_address',v.origin_address,'updated_at',v.updated_at);
END; $$;
CREATE OR REPLACE FUNCTION public.roadside_admin_save_settings(p_store_id uuid,p_base_price_cents integer,p_price_per_km_cents integer,p_origin_address text,p_is_enabled boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao administrador da loja.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.slug='mecanica-do-crioulo' AND s.business_model='catalog_appointments') THEN RAISE EXCEPTION 'Socorro/guincho não está disponível para esta loja.'; END IF;
 IF p_base_price_cents IS NULL OR p_base_price_cents NOT BETWEEN 0 AND 100000000 OR p_price_per_km_cents IS NULL OR p_price_per_km_cents NOT BETWEEN 0 AND 10000000 OR length(trim(coalesce(p_origin_address,''))) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'Configure valores válidos e o endereço de origem.'; END IF;
 IF coalesce(p_is_enabled,false) THEN RAISE EXCEPTION 'Ativação bloqueada até validar o cálculo de rota e o canal seguro.'; END IF;
 INSERT INTO public.roadside_service_settings(store_id,base_price_cents,price_per_km_cents,origin_address,is_enabled,updated_by)
 VALUES(p_store_id,p_base_price_cents,p_price_per_km_cents,trim(p_origin_address),false,auth.uid())
 ON CONFLICT(store_id) DO UPDATE SET base_price_cents=excluded.base_price_cents,price_per_km_cents=excluded.price_per_km_cents,origin_address=excluded.origin_address,is_enabled=false,updated_at=now(),updated_by=auth.uid();
END; $$;
-- Trusted-server-only future write path. Route legs must be computed by a trusted provider or recorded
-- as estimated_manual by authorized server code. Never accept client-provided km. Not wired/public yet.
CREATE OR REPLACE FUNCTION public.roadside_server_create_request(p_store_id uuid,p_idempotency_key uuid,p_customer_name text,p_customer_phone text,p_destination_address text,p_outbound_distance_km numeric,p_return_distance_km numeric,p_distance_method text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_cfg public.roadside_service_settings%ROWTYPE; v_id uuid; v_total bigint; v_digits text;
BEGIN
 IF auth.role()<>'service_role' THEN RAISE EXCEPTION 'Canal de solicitação indisponível.'; END IF;
 SELECT * INTO v_cfg FROM public.roadside_service_settings WHERE store_id=p_store_id AND is_enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Socorro/guincho ainda não está configurado.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.slug='mecanica-do-crioulo' AND s.approval_status='approved' AND s.business_model='catalog_appointments') THEN RAISE EXCEPTION 'Estabelecimento indisponível.'; END IF;
 IF p_idempotency_key IS NULL OR length(trim(coalesce(p_customer_name,''))) NOT BETWEEN 1 AND 120 OR length(trim(coalesce(p_customer_phone,''))) NOT BETWEEN 8 AND 30 OR length(trim(coalesce(p_destination_address,''))) NOT BETWEEN 5 AND 500 OR p_distance_method NOT IN('real_route','estimated_manual') OR p_outbound_distance_km IS NULL OR p_outbound_distance_km<=0 OR p_outbound_distance_km>500 OR p_return_distance_km IS NULL OR p_return_distance_km<=0 OR p_return_distance_km>500 THEN RAISE EXCEPTION 'Dados do pedido ou distância inválidos.'; END IF;
 v_digits:=pg_catalog.regexp_replace(p_customer_phone,'[^0-9]','','g'); IF length(v_digits) NOT BETWEEN 8 AND 15 THEN RAISE EXCEPTION 'Informe um telefone válido.'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text||':roadside:'||p_idempotency_key::text,0));
 SELECT id INTO v_id FROM public.roadside_service_requests WHERE store_id=p_store_id AND idempotency_key=p_idempotency_key;
 IF FOUND THEN RETURN jsonb_build_object('request_id',v_id,'duplicate',true,'total_price_cents',(SELECT total_price_cents_snapshot FROM public.roadside_service_requests WHERE id=v_id AND store_id=p_store_id)); END IF;
 v_total:=v_cfg.base_price_cents+round(v_cfg.price_per_km_cents::numeric*(p_outbound_distance_km+p_return_distance_km))::bigint;
 INSERT INTO public.roadside_service_requests(store_id,idempotency_key,customer_name,customer_phone,destination_address,origin_address_snapshot,distance_method,outbound_distance_km,return_distance_km,base_price_cents_snapshot,price_per_km_cents_snapshot,total_price_cents_snapshot)
 VALUES(p_store_id,p_idempotency_key,trim(p_customer_name),trim(p_customer_phone),trim(p_destination_address),v_cfg.origin_address,p_distance_method,p_outbound_distance_km,p_return_distance_km,v_cfg.base_price_cents,v_cfg.price_per_km_cents,v_total) RETURNING id INTO v_id;
 RETURN jsonb_build_object('request_id',v_id,'duplicate',false,'total_price_cents',v_total);
END; $$;
REVOKE ALL ON FUNCTION public.roadside_admin_get_settings(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.roadside_admin_save_settings(uuid,integer,integer,text,boolean) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.roadside_server_create_request(uuid,uuid,text,text,text,numeric,numeric,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.roadside_admin_get_settings(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.roadside_admin_save_settings(uuid,integer,integer,text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.roadside_server_create_request(uuid,uuid,text,text,text,numeric,numeric,text) TO service_role;
