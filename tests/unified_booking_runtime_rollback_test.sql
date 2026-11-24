BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES('70000000-0000-0000-0000-000000000101','authenticated','authenticated','booking-core-test@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('70000000-0000-0000-0000-000000000101');
SELECT set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000101',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('70000000-0000-0000-0000-000000000111','Booking Core Test','booking-core-test','70000000-0000-0000-0000-000000000101','approved','salon',false);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('70000000-0000-0000-0000-000000000112','Booking Catalog Test','booking-core-catalog','70000000-0000-0000-0000-000000000101','approved','catalog',false);
DELETE FROM public.platform_admins WHERE user_id='70000000-0000-0000-0000-000000000101';
SET LOCAL ROLE authenticated;
DO $$
DECLARE d date := (now() at time zone 'America/Sao_Paulo')::date+2; sid uuid; rid uuid; bid uuid; slots integer; res jsonb; hist jsonb; err text;
BEGIN
 BEGIN
  PERFORM public.booking_public_get_catalog('booking-core-catalog');
  RAISE EXCEPTION 'FAIL: public booking endpoint enabled for catalog-only store';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err<>'Estabelecimento não encontrado.' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000112','America/Sao_Paulo',0,30,30,true,true);
  RAISE EXCEPTION 'FAIL: booking admin setup enabled for catalog-only store';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err<>'Acesso restrito ao administrador de um negócio com agenda.' THEN RAISE; END IF; END;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id='70000000-0000-0000-0000-000000000111' AND slug='booking-core-test' AND approval_status='approved') THEN RAISE EXCEPTION 'FAIL: fixture store fields: %',(SELECT row_to_json(s) FROM public.stores s WHERE id='70000000-0000-0000-0000-000000000111'); END IF;
 PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000111','America/Sao_Paulo',0,30,30,true,true);
 sid:=public.booking_admin_save_service('70000000-0000-0000-0000-000000000111',null,'Corte teste','serviço fictício','appointment',60,10000,0,true);
 rid:=public.booking_admin_save_resource('70000000-0000-0000-0000-000000000111',null,'Profissional A','professional',1,true);
 PERFORM public.booking_admin_assign_resource('70000000-0000-0000-0000-000000000111',sid,rid,true);
 PERFORM public.booking_admin_save_availability('70000000-0000-0000-0000-000000000111',null,rid,extract(isodow from d)::smallint,true,'09:00','18:00');
 PERFORM public.booking_public_get_catalog('booking-core-test');
 SELECT count(*) INTO slots FROM public.booking_public_list_slots('booking-core-test',sid,d,rid) WHERE local_label='10:00';
 IF slots<>1 THEN RAISE EXCEPTION 'FAIL: expected a free 10:00 slot, got %',slots; END IF;
 res:=public.booking_public_request_appointment('booking-core-test',sid,rid,d,'10:00','Cliente Fictício','11988887777','cliente@example.invalid','teste rollback');
 bid:=(res->>'booking_id')::uuid;
 IF res->>'status'<>'requested' THEN RAISE EXCEPTION 'FAIL: request should be pending manual confirmation: %',res; END IF;
 SELECT count(*) INTO slots FROM public.booking_public_list_slots('booking-core-test',sid,d,rid) WHERE local_label IN ('10:00','10:30');
 IF slots<>0 THEN RAISE EXCEPTION 'FAIL: occupied and overlapping slots remained available'; END IF;
 BEGIN
  PERFORM public.booking_public_request_appointment('booking-core-test',sid,rid,d,'10:00','Outro cliente','11988887776',null,null);
  RAISE EXCEPTION 'FAIL: duplicate booking was accepted';
 EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS err=MESSAGE_TEXT;
  IF err NOT LIKE 'Esse horário acabou de ficar indisponível%' THEN RAISE; END IF;
 END;
 PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',bid,'confirmed','not_required',null);
 PERFORM public.booking_admin_record_service('70000000-0000-0000-0000-000000000111',bid,'Corte realizado no teste',null,d::timestamptz);
 hist:=public.booking_admin_customer_history('70000000-0000-0000-0000-000000000111','11988887777');
 IF hist->'customer'->>'display_name'<>'Cliente Fictício' OR jsonb_array_length(hist->'bookings')<>1
   OR jsonb_array_length(hist->'bookings'->0->'records')<>1 THEN RAISE EXCEPTION 'FAIL: customer service history missing: %',hist; END IF;
 res:=public.booking_admin_list_bookings('70000000-0000-0000-0000-000000000111',now(),now()+interval '60 days',null);
 IF jsonb_array_length(res)<>1 THEN RAISE EXCEPTION 'FAIL: store admin booking list mismatch: %',res; END IF;
 RAISE NOTICE 'PASS: free slots, resource, public request, overlap rejection, manual confirmation, completed service history and tenant-scoped admin read';
END $$;
RESET ROLE;
UPDATE public.service_bookings SET status='requested',expires_at=now()-interval '1 second' WHERE store_id='70000000-0000-0000-0000-000000000111';
SET LOCAL ROLE authenticated;
DO $$
DECLARE d date := (now() at time zone 'America/Sao_Paulo')::date+2; old_id uuid; sid uuid; rid uuid; new_result jsonb; err text;
BEGIN
 SELECT (x->>'id')::uuid,(x->>'service_id')::uuid,(x->>'resource_id')::uuid INTO old_id,sid,rid
 FROM jsonb_array_elements(public.booking_admin_list_bookings('70000000-0000-0000-0000-000000000111',now(),now()+interval '60 days',null)) x LIMIT 1;
 IF NOT EXISTS(SELECT 1 FROM public.booking_public_list_slots('booking-core-test',sid,d,rid) WHERE local_label='10:00') THEN RAISE EXCEPTION 'FAIL: expired hold did not release the slot'; END IF;
 new_result:=public.booking_public_request_appointment('booking-core-test',sid,rid,d,'10:00','Cliente Alternativo','11988887776',null,null);
 BEGIN
  PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',old_id,'confirmed','not_required',null);
  RAISE EXCEPTION 'FAIL: expired request confirmed into newly occupied slot';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Este horário já foi ocupado%' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
ROLLBACK;
