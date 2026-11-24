-- 090: authenticated admin workspace API and lifecycle guards. Depends on 083-089 and updated 084/088 fields.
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
   'status',b.status,'expires_at',b.expires_at,'guest_count',b.guest_count,'stay_nights',b.stay_nights,'total_price_cents',b.total_price_cents_snapshot,'deposit_status',b.deposit_status,'price_cents',b.price_cents_snapshot,'deposit_cents',b.deposit_cents_snapshot,
   'payment_reference',b.payment_reference,'customer_note',b.customer_note) AS row_json
  FROM public.service_bookings b JOIN public.booking_customers c ON c.id=b.customer_id AND c.store_id=b.store_id
  LEFT JOIN public.booking_resources r ON r.id=b.resource_id AND r.store_id=b.store_id
  WHERE b.store_id=p_store_id AND b.starts_at>=p_from AND b.starts_at<p_to AND (p_status IS NULL OR b.status=p_status)
  ORDER BY b.starts_at LIMIT 200) x),'[]'::jsonb);
END; $$;

CREATE OR REPLACE FUNCTION public.booking_admin_get_setup(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id)
   OR NOT (public.booking_store_module_enabled(p_store_id,'appointment') OR public.booking_store_module_enabled(p_store_id,'stay')) THEN
  RAISE EXCEPTION 'Acesso restrito ao administrador de um negócio com agenda.';
 END IF;
 RETURN jsonb_build_object(
  'settings',coalesce((SELECT jsonb_build_object('timezone',x.timezone,'minimum_notice_minutes',x.minimum_notice_minutes,
    'days_ahead',x.days_ahead,'slot_interval_minutes',x.slot_interval_minutes,'public_listing_enabled',x.public_listing_enabled,
    'require_manual_confirmation',x.require_manual_confirmation) FROM public.booking_settings x WHERE x.store_id=p_store_id),
    jsonb_build_object('timezone','America/Sao_Paulo','minimum_notice_minutes',120,'days_ahead',30,'slot_interval_minutes',15,
      'public_listing_enabled',false,'require_manual_confirmation',true)),
  'services',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'description',s.description,
    'booking_kind',s.booking_kind,'duration_minutes',s.duration_minutes,'price_cents',s.price_cents,'deposit_cents',s.deposit_cents,
    'is_active',s.is_active) ORDER BY s.name) FROM public.booking_services s WHERE s.store_id=p_store_id),'[]'::jsonb),
  'resources',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'name',r.name,'resource_kind',r.resource_kind,
    'capacity',r.capacity,'is_active',r.is_active) ORDER BY r.name) FROM public.booking_resources r WHERE r.store_id=p_store_id),'[]'::jsonb),
  'assignments',coalesce((SELECT jsonb_agg(jsonb_build_object('service_id',sr.service_id,'resource_id',sr.resource_id)
    ORDER BY sr.service_id,sr.resource_id) FROM public.booking_service_resources sr WHERE sr.store_id=p_store_id),'[]'::jsonb),
  'availability',coalesce((SELECT jsonb_agg(jsonb_build_object('id',a.id,'resource_id',a.resource_id,'weekday_iso',a.weekday_iso,
    'opens_at',a.opens_at,'closes_at',a.closes_at) ORDER BY a.weekday_iso,a.resource_id,a.opens_at)
    FROM public.booking_availability a WHERE a.store_id=p_store_id AND a.is_open),'[]'::jsonb)
 );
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
 IF p_status='confirmed' AND v_booking.status<>'confirmed' AND v_booking.expires_at<=now() THEN
  RAISE EXCEPTION 'Solicitação expirada; peça ao cliente para enviar um novo pedido.';
 END IF;
 IF p_deposit_status='verified' AND v_booking.deposit_status<>'verified' AND p_status<>'confirmed' THEN RAISE EXCEPTION 'Só confirme o sinal junto com a confirmação manual do agendamento.'; END IF;
 IF p_status='no_show' AND p_status<>v_booking.status AND (CASE WHEN v_booking.booking_kind='stay' THEN v_booking.ends_at ELSE v_booking.starts_at END)>now() THEN RAISE EXCEPTION 'Não é possível marcar ausência antes do fim da reserva/atendimento.'; END IF;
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
 IF v_booking.status='completed' THEN RAISE EXCEPTION 'Este atendimento já foi concluído.'; END IF;
 IF (CASE WHEN v_booking.booking_kind='stay' THEN v_booking.ends_at ELSE v_booking.starts_at END)>now() THEN RAISE EXCEPTION 'Não é possível concluir antes do fim da estadia/horário agendado.'; END IF;
 UPDATE public.service_bookings SET status='completed',updated_at=now() WHERE id=p_booking_id AND store_id=p_store_id;
 INSERT INTO public.booking_service_records(store_id,booking_id,customer_id,recorded_by,summary,private_notes,follow_up_at)
 VALUES(p_store_id,p_booking_id,v_booking.customer_id,auth.uid(),trim(p_summary),nullif(trim(coalesce(p_private_notes,'')),''),p_follow_up_at) RETURNING id INTO v_id;
 INSERT INTO public.booking_audit_events(store_id,booking_id,actor_id,event_type,from_status,to_status,details)
 VALUES(p_store_id,p_booking_id,auth.uid(),'service_recorded',v_booking.status,'completed',jsonb_build_object('record_id',v_id));
 RETURN v_id;
END; $$;
REVOKE ALL ON FUNCTION public.booking_admin_get_setup(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.booking_admin_get_setup(uuid) TO authenticated;
