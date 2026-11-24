-- Safety upgrade: public stay requests never self-confirm, even when no deposit is configured.
CREATE OR REPLACE FUNCTION public.booking_public_request_stay(
 p_slug text,p_service_id uuid,p_resource_id uuid,p_check_in date,p_check_out date,p_guest_count integer,
 p_customer_name text,p_customer_phone text,p_customer_email text,p_customer_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_service public.booking_services%ROWTYPE;
 v_resource public.booking_resources%ROWTYPE; v_digits text; v_start timestamptz; v_end timestamptz;
 v_customer_id uuid; v_booking_id uuid; v_status text; v_deposit_status text; v_nights integer; v_total bigint;
BEGIN
 SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
 IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'stay') THEN RAISE EXCEPTION 'Hospedagem não encontrada.'; END IF;
 SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'A consulta pública ainda não está ativa.'; END IF;
 SELECT * INTO v_service FROM public.booking_services WHERE id=p_service_id AND store_id=v_store.id AND is_active AND booking_kind='stay';
 IF NOT FOUND THEN RAISE EXCEPTION 'Hospedagem ou tipo de unidade indisponível.'; END IF;
 IF length(trim(coalesce(p_customer_name,''))) NOT BETWEEN 1 AND 120 OR length(trim(coalesce(p_customer_phone,''))) NOT BETWEEN 8 AND 30
   OR length(coalesce(p_customer_email,''))>254 OR length(coalesce(p_customer_note,''))>1000 THEN RAISE EXCEPTION 'Dados do pedido inválidos.'; END IF;
 v_digits:=pg_catalog.regexp_replace(p_customer_phone,'[^0-9]','','g');
 IF length(v_digits) NOT BETWEEN 8 AND 15 THEN RAISE EXCEPTION 'Informe um telefone válido.'; END IF;
 IF nullif(trim(coalesce(p_customer_email,'')),'') IS NOT NULL AND p_customer_email !~* '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' THEN RAISE EXCEPTION 'E-mail inválido.'; END IF;
 IF p_check_in IS NULL OR p_check_out IS NULL OR p_check_out<=p_check_in OR p_check_out-p_check_in>365
   OR p_check_in<(now() at time zone v_settings.timezone)::date
   OR p_check_out>(now() at time zone v_settings.timezone)::date+v_settings.days_ahead THEN RAISE EXCEPTION 'Período fora da janela de consulta.'; END IF;
 IF p_guest_count IS NULL OR p_guest_count NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'Quantidade de hóspedes inválida.'; END IF;
 SELECT * INTO v_resource FROM public.booking_resources WHERE id=p_resource_id AND store_id=v_store.id AND is_active AND resource_kind='unit' AND capacity>=p_guest_count;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=v_service.id AND resource_id=v_resource.id) THEN RAISE EXCEPTION 'Unidade indisponível para este tipo de estadia.'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':phone:'||v_digits,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':'||v_resource.id::text,0));
 v_start:=p_check_in::timestamp at time zone v_settings.timezone;
 v_end:=p_check_out::timestamp at time zone v_settings.timezone;
 v_nights:=(p_check_out-p_check_in)::integer;
 IF EXISTS(SELECT 1 FROM public.service_bookings b WHERE b.store_id=v_store.id AND b.resource_id=v_resource.id
   AND b.booking_kind='stay' AND b.status IN ('requested','awaiting_deposit','confirmed')
   AND (b.status='confirmed' OR b.expires_at>now()) AND b.starts_at<v_end AND b.ends_at>v_start) THEN
   RAISE EXCEPTION 'Esta unidade acabou de ficar indisponível; escolha outra.';
 END IF;
 INSERT INTO public.booking_customers(store_id,display_name,phone,phone_digits,email)
 VALUES(v_store.id,trim(p_customer_name),trim(p_customer_phone),v_digits,nullif(trim(coalesce(p_customer_email,'')),''))
 ON CONFLICT(store_id,phone_digits) DO UPDATE SET display_name=excluded.display_name,phone=excluded.phone,
 email=coalesce(excluded.email,public.booking_customers.email),updated_at=now() RETURNING id INTO v_customer_id;
 IF (SELECT count(*) FROM public.service_bookings b WHERE b.store_id=v_store.id AND b.customer_id=v_customer_id AND b.created_at>now()-interval '10 minutes')>=3 THEN RAISE EXCEPTION 'Muitos pedidos em sequência; fale diretamente com a hospedagem.'; END IF;
 v_status:=CASE WHEN coalesce(v_service.deposit_cents,0)>0 THEN 'awaiting_deposit' ELSE 'requested' END; -- all public stay requests require manual confirmation, including zero-deposit stays
 v_deposit_status:=CASE WHEN coalesce(v_service.deposit_cents,0)>0 THEN 'pending' ELSE 'not_required' END;
 v_total:=CASE WHEN v_service.price_cents IS NULL THEN NULL ELSE v_service.price_cents::bigint*v_nights END;
 INSERT INTO public.service_bookings(store_id,customer_id,service_id,resource_id,booking_kind,starts_at,ends_at,status,deposit_status,
   service_name_snapshot,price_cents_snapshot,deposit_cents_snapshot,customer_note,expires_at,guest_count,stay_nights,total_price_cents_snapshot)
 VALUES(v_store.id,v_customer_id,v_service.id,v_resource.id,'stay',v_start,v_end,v_status,v_deposit_status,v_service.name,
   v_service.price_cents,v_service.deposit_cents,nullif(trim(coalesce(p_customer_note,'')),''),now()+interval '30 minutes',p_guest_count,v_nights,v_total)
 RETURNING id INTO v_booking_id;
 INSERT INTO public.booking_audit_events(store_id,booking_id,event_type,to_status,details)
 VALUES(v_store.id,v_booking_id,'requested',v_status,jsonb_build_object('public_request',true,'check_in',p_check_in,'check_out',p_check_out,'guest_count',p_guest_count,'nights',v_nights));
 RETURN jsonb_build_object('booking_id',v_booking_id,'status',v_status,'check_in',p_check_in,'check_out',p_check_out,
   'guest_count',p_guest_count,'nights',v_nights,'price_per_night_cents',v_service.price_cents,'total_price_cents',v_total,
   'deposit_cents',v_service.deposit_cents,'message','Pedido enviado; aguarde a confirmação da hospedagem.');
END; $$;
