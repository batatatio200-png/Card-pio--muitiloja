ALTER TABLE public.service_bookings ADD COLUMN IF NOT EXISTS expires_at timestamptz NOT NULL DEFAULT (now()+interval '30 minutes');

CREATE OR REPLACE FUNCTION public.booking_store_module_enabled(p_store_id uuid,p_module text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND
  ((p_module='appointment' AND s.business_model IN ('salon','catalog_appointments','appointments'))
   OR (p_module='stay' AND s.business_model='hospitality')))
$$;

CREATE OR REPLACE FUNCTION public.booking_admin_list_bookings(p_store_id uuid,p_from timestamptz,p_to timestamptz,p_status text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) OR NOT (public.booking_store_module_enabled(p_store_id,'appointment') OR public.booking_store_module_enabled(p_store_id,'stay')) THEN RAISE EXCEPTION 'Acesso restrito ao administrador de um negócio com agenda.'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR p_to<=p_from OR p_to-p_from>interval '366 days'
   OR (p_status IS NOT NULL AND p_status NOT IN ('requested','awaiting_deposit','confirmed','completed','cancelled','no_show')) THEN RAISE EXCEPTION 'Filtro de período ou estado inválido.'; END IF;
 RETURN coalesce((SELECT jsonb_agg(x.row_json ORDER BY x.starts_at) FROM (
  SELECT b.starts_at,jsonb_build_object('id',b.id,'customer_id',b.customer_id,'customer_name',c.display_name,
   'customer_phone',c.phone,'customer_email',c.email,'service_id',b.service_id,'service_name',b.service_name_snapshot,
   'resource_id',b.resource_id,'resource_name',r.name,'booking_kind',b.booking_kind,'starts_at',b.starts_at,'ends_at',b.ends_at,
   'status',b.status,'expires_at',b.expires_at,'deposit_status',b.deposit_status,'price_cents',b.price_cents_snapshot,'deposit_cents',b.deposit_cents_snapshot,
   'payment_reference',b.payment_reference,'customer_note',b.customer_note) AS row_json
  FROM public.service_bookings b JOIN public.booking_customers c ON c.id=b.customer_id AND c.store_id=b.store_id
  LEFT JOIN public.booking_resources r ON r.id=b.resource_id AND r.store_id=b.store_id
  WHERE b.store_id=p_store_id AND b.starts_at>=p_from AND b.starts_at<p_to AND (p_status IS NULL OR b.status=p_status)
  ORDER BY b.starts_at LIMIT 200) x),'[]'::jsonb);
END; $$;

CREATE OR REPLACE FUNCTION public.booking_admin_set_status(
 p_store_id uuid,p_booking_id uuid,p_status text,p_deposit_status text,p_payment_reference text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_booking public.service_bookings%ROWTYPE; v_deposit text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) OR NOT (public.booking_store_module_enabled(p_store_id,'appointment') OR public.booking_store_module_enabled(p_store_id,'stay')) THEN RAISE EXCEPTION 'Acesso restrito ao administrador de um negócio com agenda.'; END IF;
 IF p_status IS NULL OR p_deposit_status IS NULL OR p_status NOT IN ('requested','awaiting_deposit','confirmed','completed','cancelled','no_show')
   OR p_deposit_status NOT IN ('not_required','pending','verified','refunded') OR length(coalesce(p_payment_reference,''))>160 THEN RAISE EXCEPTION 'Estado ou referência inválidos.'; END IF;
 SELECT * INTO v_booking FROM public.service_bookings WHERE id=p_booking_id AND store_id=p_store_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Agendamento não encontrado.'; END IF;
 IF p_status='completed' THEN RAISE EXCEPTION 'Use o registro do serviço para concluir e guardar o histórico.'; END IF;
 IF p_status<>v_booking.status AND NOT (
   (v_booking.status='requested' AND p_status IN ('awaiting_deposit','confirmed','cancelled'))
   OR (v_booking.status='awaiting_deposit' AND p_status IN ('confirmed','cancelled'))
   OR (v_booking.status='confirmed' AND p_status IN ('cancelled','no_show'))
 ) THEN RAISE EXCEPTION 'Transição de estado inválida para este agendamento.'; END IF;
 IF p_status='confirmed' AND v_booking.status<>'confirmed' THEN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text||':'||coalesce(v_booking.resource_id::text,'shared'),0));
  IF EXISTS(SELECT 1 FROM public.service_bookings other WHERE other.store_id=p_store_id AND other.id<>p_booking_id
    AND other.resource_id IS NOT DISTINCT FROM v_booking.resource_id AND other.status IN ('requested','awaiting_deposit','confirmed')
    AND (other.status='confirmed' OR other.expires_at>now())
    AND other.starts_at<v_booking.ends_at AND other.ends_at>v_booking.starts_at) THEN
   RAISE EXCEPTION 'Este horário já foi ocupado; não é possível confirmar.';
  END IF;
 END IF;
 IF p_status='confirmed' AND coalesce(v_booking.deposit_cents_snapshot,0)>0 AND p_deposit_status<>'verified' THEN RAISE EXCEPTION 'Confirme o sinal recebido antes de confirmar o agendamento.'; END IF;
 IF p_deposit_status='verified' AND length(trim(coalesce(p_payment_reference,v_booking.payment_reference,'')))=0 THEN RAISE EXCEPTION 'Informe a referência conferida do pagamento.'; END IF;
 v_deposit:=p_deposit_status;
 UPDATE public.service_bookings SET status=p_status,deposit_status=v_deposit,payment_reference=coalesce(nullif(trim(p_payment_reference),''),payment_reference),updated_at=now()
 WHERE id=p_booking_id AND store_id=p_store_id;
 INSERT INTO public.booking_audit_events(store_id,booking_id,actor_id,event_type,from_status,to_status,details)
 VALUES(p_store_id,p_booking_id,auth.uid(),CASE WHEN p_deposit_status='verified' AND v_booking.deposit_status<>'verified' THEN 'deposit_verified' ELSE 'status_changed' END,
 v_booking.status,p_status,jsonb_build_object('deposit_status',v_deposit,'payment_reference',coalesce(nullif(trim(p_payment_reference),''),v_booking.payment_reference)));
 RETURN jsonb_build_object('saved',true,'status',p_status,'deposit_status',v_deposit);
END; $$;

CREATE OR REPLACE FUNCTION public.booking_admin_record_service(
 p_store_id uuid,p_booking_id uuid,p_summary text,p_private_notes text,p_follow_up_at timestamptz
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_booking public.service_bookings%ROWTYPE; v_id uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) OR NOT (public.booking_store_module_enabled(p_store_id,'appointment') OR public.booking_store_module_enabled(p_store_id,'stay')) THEN RAISE EXCEPTION 'Acesso restrito ao administrador de um negócio com agenda.'; END IF;
 IF length(trim(coalesce(p_summary,''))) NOT BETWEEN 1 AND 2000 OR length(coalesce(p_private_notes,''))>5000 THEN RAISE EXCEPTION 'Resumo ou anotação fora do limite.'; END IF;
 SELECT * INTO v_booking FROM public.service_bookings WHERE id=p_booking_id AND store_id=p_store_id FOR UPDATE;
 IF NOT FOUND OR v_booking.status NOT IN ('confirmed','completed') THEN RAISE EXCEPTION 'Só é possível registrar o serviço de um agendamento confirmado.'; END IF;
 UPDATE public.service_bookings SET status='completed',updated_at=now() WHERE id=p_booking_id AND store_id=p_store_id;
 INSERT INTO public.booking_service_records(store_id,booking_id,customer_id,recorded_by,summary,private_notes,follow_up_at)
 VALUES(p_store_id,p_booking_id,v_booking.customer_id,auth.uid(),trim(p_summary),nullif(trim(coalesce(p_private_notes,'')),''),p_follow_up_at) RETURNING id INTO v_id;
 INSERT INTO public.booking_audit_events(store_id,booking_id,actor_id,event_type,from_status,to_status,details)
 VALUES(p_store_id,p_booking_id,auth.uid(),'service_recorded',v_booking.status,'completed',jsonb_build_object('record_id',v_id));
 RETURN v_id;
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

REVOKE ALL ON FUNCTION public.booking_store_module_enabled(uuid,text) FROM PUBLIC,anon,authenticated;

REVOKE ALL ON FUNCTION public.booking_public_list_slots(text,uuid,date,uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.booking_public_list_slots(text,uuid,date,uuid) TO anon,authenticated;

GRANT EXECUTE ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) TO anon,authenticated;