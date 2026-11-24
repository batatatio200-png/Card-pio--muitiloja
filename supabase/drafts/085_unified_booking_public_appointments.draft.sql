-- Phase 3 draft: generic public catalog, availability and booking request for appointment services.
-- No direct table access is granted; public writes go only through narrow, validated RPCs.

CREATE OR REPLACE FUNCTION public.booking_public_get_catalog(p_slug text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE;
BEGIN
 SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
 IF NOT FOUND OR NOT (public.booking_store_module_enabled(v_store.id,'appointment') OR public.booking_store_module_enabled(v_store.id,'stay')) THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
 SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
 RETURN jsonb_build_object(
  'store',jsonb_build_object('name',v_store.name,'slug',v_store.slug,'phone',v_store.phone),
  'settings',jsonb_build_object('timezone',v_settings.timezone,'days_ahead',v_settings.days_ahead,
    'minimum_notice_minutes',v_settings.minimum_notice_minutes,'slot_interval_minutes',v_settings.slot_interval_minutes),
  'services',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'description',s.description,
    'booking_kind',s.booking_kind,'duration_minutes',s.duration_minutes,'price_cents',s.price_cents,'deposit_cents',s.deposit_cents)
    ORDER BY s.name) FROM public.booking_services s WHERE s.store_id=v_store.id AND s.is_active),'[]'::jsonb),
  'resources',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'name',r.name,'resource_kind',r.resource_kind,'capacity',r.capacity)
    ORDER BY r.name) FROM public.booking_resources r WHERE r.store_id=v_store.id AND r.is_active),'[]'::jsonb)
 );
END; $$;

CREATE OR REPLACE FUNCTION public.booking_public_list_slots(p_slug text,p_service_id uuid,p_local_date date,p_resource_id uuid DEFAULT NULL)
RETURNS TABLE(slot_start timestamptz,local_label text,resource_id uuid,resource_name text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_service public.booking_services%ROWTYPE; v_local_now timestamp;
BEGIN
 SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
 IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
 SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
 SELECT * INTO v_service FROM public.booking_services WHERE id=p_service_id AND store_id=v_store.id AND is_active AND booking_kind='appointment';
 IF NOT FOUND THEN RAISE EXCEPTION 'Serviço de agendamento indisponível.'; END IF;
 IF p_local_date IS NULL OR p_local_date<(now() at time zone v_settings.timezone)::date
   OR p_local_date>(now() at time zone v_settings.timezone)::date+v_settings.days_ahead THEN RAISE EXCEPTION 'Data fora do período de consulta.'; END IF;
 IF p_resource_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.booking_resources WHERE id=p_resource_id AND store_id=v_store.id AND is_active) THEN RAISE EXCEPTION 'Profissional ou recurso indisponível.'; END IF;
 v_local_now:=now() at time zone v_settings.timezone;
 RETURN QUERY
 WITH eligible AS (
   SELECT r.id,r.name FROM public.booking_service_resources sr JOIN public.booking_resources r ON r.id=sr.resource_id AND r.store_id=sr.store_id
   WHERE sr.store_id=v_store.id AND sr.service_id=v_service.id AND r.is_active AND (p_resource_id IS NULL OR r.id=p_resource_id)
   UNION ALL
   SELECT NULL::uuid,NULL::text WHERE NOT EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=v_service.id)
 ), starts AS (
   SELECT e.id AS rid,e.name AS rname,g.local_start
   FROM eligible e JOIN public.booking_availability a ON a.store_id=v_store.id AND a.resource_id IS NOT DISTINCT FROM e.id
     AND a.weekday_iso=extract(isodow from p_local_date)::smallint AND a.is_open
   CROSS JOIN LATERAL generate_series(p_local_date+a.opens_at,
      p_local_date+a.closes_at-make_interval(mins=>v_service.duration_minutes),
      make_interval(mins=>v_settings.slot_interval_minutes)) AS g(local_start)
   WHERE g.local_start>=v_local_now+make_interval(mins=>v_settings.minimum_notice_minutes)
     AND g.local_start+make_interval(mins=>v_service.duration_minutes)<=p_local_date+a.closes_at
 )
 SELECT (x.local_start at time zone v_settings.timezone),to_char(x.local_start,'HH24:MI'),x.rid,x.rname
 FROM starts x WHERE NOT EXISTS(
   SELECT 1 FROM public.service_bookings b WHERE b.store_id=v_store.id AND b.resource_id IS NOT DISTINCT FROM x.rid
     AND b.status IN ('requested','awaiting_deposit','confirmed') AND (b.status='confirmed' OR b.expires_at>now())
     AND b.starts_at < (x.local_start+make_interval(mins=>v_service.duration_minutes)) at time zone v_settings.timezone
     AND b.ends_at > x.local_start at time zone v_settings.timezone
 ) ORDER BY x.local_start,x.rname;
END; $$;

CREATE OR REPLACE FUNCTION public.booking_public_request_appointment(
 p_slug text,p_service_id uuid,p_resource_id uuid,p_local_date date,p_local_time time,
 p_customer_name text,p_customer_phone text,p_customer_email text,p_customer_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_service public.booking_services%ROWTYPE;
 v_digits text; v_start timestamptz; v_end timestamptz; v_customer_id uuid; v_booking_id uuid; v_status text; v_deposit_status text;
BEGIN
 SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
 IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
 SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
 SELECT * INTO v_service FROM public.booking_services WHERE id=p_service_id AND store_id=v_store.id AND is_active AND booking_kind='appointment';
 IF NOT FOUND THEN RAISE EXCEPTION 'Serviço de agendamento indisponível.'; END IF;
 IF length(trim(coalesce(p_customer_name,''))) NOT BETWEEN 1 AND 120 OR length(trim(coalesce(p_customer_phone,''))) NOT BETWEEN 8 AND 30
   OR length(coalesce(p_customer_email,''))>254 OR length(coalesce(p_customer_note,''))>1000 OR p_local_date IS NULL OR p_local_time IS NULL THEN RAISE EXCEPTION 'Dados do pedido de horário inválidos.'; END IF;
 v_digits:=pg_catalog.regexp_replace(p_customer_phone,'[^0-9]','','g');
 IF length(v_digits) NOT BETWEEN 8 AND 15 THEN RAISE EXCEPTION 'Informe um telefone válido.'; END IF;
 IF nullif(trim(coalesce(p_customer_email,'')),'') IS NOT NULL AND p_customer_email !~* '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' THEN RAISE EXCEPTION 'E-mail inválido.'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':phone:'||v_digits,0));
 IF EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=v_service.id) AND p_resource_id IS NULL THEN RAISE EXCEPTION 'Escolha um profissional ou recurso para este serviço.'; END IF;
 IF p_resource_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=v_service.id AND resource_id=p_resource_id) THEN RAISE EXCEPTION 'O recurso não está associado a este serviço.'; END IF;
 IF p_resource_id IS NULL THEN
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':shared',0));
 ELSE
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':'||p_resource_id::text,0));
 END IF;
 v_start:=(p_local_date+p_local_time) at time zone v_settings.timezone;
 v_end:=v_start+make_interval(mins=>v_service.duration_minutes);
 IF NOT EXISTS(SELECT 1 FROM public.booking_public_list_slots(p_slug,p_service_id,p_local_date,p_resource_id) s WHERE s.slot_start=v_start AND s.resource_id IS NOT DISTINCT FROM p_resource_id) THEN RAISE EXCEPTION 'Esse horário acabou de ficar indisponível; escolha outro.'; END IF;
 INSERT INTO public.booking_customers(store_id,display_name,phone,phone_digits,email)
 VALUES(v_store.id,trim(p_customer_name),trim(p_customer_phone),v_digits,nullif(trim(coalesce(p_customer_email,'')),''))
 ON CONFLICT(store_id,phone_digits) DO UPDATE SET display_name=excluded.display_name,phone=excluded.phone,
 email=coalesce(excluded.email,public.booking_customers.email),updated_at=now() RETURNING id INTO v_customer_id;
 IF (SELECT count(*) FROM public.service_bookings b WHERE b.store_id=v_store.id AND b.customer_id=v_customer_id AND b.created_at>now()-interval '10 minutes')>=3 THEN RAISE EXCEPTION 'Muitos pedidos de horário em sequência; fale diretamente com o estabelecimento.'; END IF;
 v_status:=CASE WHEN coalesce(v_service.deposit_cents,0)>0 THEN 'awaiting_deposit' WHEN v_settings.require_manual_confirmation THEN 'requested' ELSE 'confirmed' END;
 v_deposit_status:=CASE WHEN coalesce(v_service.deposit_cents,0)>0 THEN 'pending' ELSE 'not_required' END;
 INSERT INTO public.service_bookings(store_id,customer_id,service_id,resource_id,booking_kind,starts_at,ends_at,status,deposit_status,
  service_name_snapshot,price_cents_snapshot,deposit_cents_snapshot,customer_note,expires_at)
 VALUES(v_store.id,v_customer_id,v_service.id,p_resource_id,'appointment',v_start,v_end,v_status,v_deposit_status,
  v_service.name,v_service.price_cents,v_service.deposit_cents,nullif(trim(coalesce(p_customer_note,'')),''),now()+interval '30 minutes') RETURNING id INTO v_booking_id;
 INSERT INTO public.booking_audit_events(store_id,booking_id,event_type,to_status,details)
 VALUES(v_store.id,v_booking_id,'requested',v_status,jsonb_build_object('public_request',true,'resource_id',p_resource_id));
 RETURN jsonb_build_object('booking_id',v_booking_id,'status',v_status,'message','Pedido enviado; aguarde a confirmação do estabelecimento.');
END; $$;

REVOKE ALL ON FUNCTION public.booking_public_get_catalog(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.booking_public_list_slots(text,uuid,date,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.booking_public_get_catalog(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_list_slots(text,uuid,date,uuid) TO anon,authenticated;
-- Booking writes are fail-closed for browser roles until the trusted server gateway is deployed.
GRANT EXECUTE ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) TO service_role;
