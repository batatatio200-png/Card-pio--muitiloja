-- TEST project only. Entire fixture is synthetic and must be rolled back.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES
 ('70000000-0000-0000-0000-000000000101','authenticated','authenticated','booking-workspace-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('70000000-0000-0000-0000-000000000102','authenticated','authenticated','booking-workspace-other@example.invalid','',now(),'{}','{}',now(),now()),
 ('70000000-0000-0000-0000-000000000103','authenticated','authenticated','booking-workspace-admin@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('70000000-0000-0000-0000-000000000101');
SELECT set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000101',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('70000000-0000-0000-0000-000000000111','Booking Workspace Test','booking-workspace-test','70000000-0000-0000-0000-000000000101','approved','salon',false),
 ('70000000-0000-0000-0000-000000000112','Booking Catalog Appointments Test','booking-workspace-appointments','70000000-0000-0000-0000-000000000101','approved','catalog_appointments',false),
 ('70000000-0000-0000-0000-000000000113','Booking Other Tenant Test','booking-workspace-other','70000000-0000-0000-0000-000000000102','approved','salon',false);
DELETE FROM public.platform_admins WHERE user_id='70000000-0000-0000-0000-000000000101';
INSERT INTO public.store_members(store_id,user_id,role) VALUES
 ('70000000-0000-0000-0000-000000000111','70000000-0000-0000-0000-000000000101','owner'),
 ('70000000-0000-0000-0000-000000000111','70000000-0000-0000-0000-000000000103','admin'),
 ('70000000-0000-0000-0000-000000000113','70000000-0000-0000-0000-000000000102','owner')
ON CONFLICT DO NOTHING;
SET LOCAL ROLE authenticated;
DO $$
DECLARE d date := (now() at time zone 'America/Sao_Paulo')::date+2; sid uuid; rid uuid; bid uuid; old_bid uuid; canceled_id uuid; res jsonb; setup jsonb; hist jsonb; err text; slots integer;
BEGIN
 SELECT public.booking_admin_get_setup('70000000-0000-0000-0000-000000000111') INTO setup;
 IF setup->'settings'->>'timezone'<>'America/Sao_Paulo' OR jsonb_array_length(setup->'services')<>0 THEN RAISE EXCEPTION 'FAIL: setup defaults or empty service list incorrect: %',setup; END IF;
 IF has_table_privilege('authenticated','public.booking_customers','SELECT') OR has_table_privilege('authenticated','public.service_bookings','SELECT') THEN
  RAISE EXCEPTION 'FAIL: private tables have direct client SELECT grants';
 END IF;
 PERFORM set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000103',true);
 SELECT public.booking_admin_get_setup('70000000-0000-0000-0000-000000000111') INTO setup;
 PERFORM set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000102',true);
 BEGIN
  PERFORM public.booking_admin_get_setup('70000000-0000-0000-0000-000000000111');
  RAISE EXCEPTION 'FAIL: a different tenant accessed the admin setup';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Acesso restrito ao administrador%' THEN RAISE; END IF; END;
 PERFORM set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000101',true);
 PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000112','America/Sao_Paulo',0,30,30,true,true);
 PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000111','America/Sao_Paulo',0,30,30,true,true);
 sid:=public.booking_admin_save_service('70000000-0000-0000-0000-000000000111',null,'Serviço fictício','somente teste','appointment',30,5000,1500,true);
 rid:=public.booking_admin_save_resource('70000000-0000-0000-0000-000000000111',null,'Profissional sintético','professional',1,true);
 PERFORM public.booking_admin_assign_resource('70000000-0000-0000-0000-000000000111',sid,rid,true);
 PERFORM public.booking_admin_save_availability('70000000-0000-0000-0000-000000000111',null,rid,extract(isodow from d)::smallint,true,'09:00','18:00');
 setup:=public.booking_admin_get_setup('70000000-0000-0000-0000-000000000111');
 IF jsonb_array_length(setup->'services')<>1 OR jsonb_array_length(setup->'resources')<>1
  OR jsonb_array_length(setup->'assignments')<>1 OR jsonb_array_length(setup->'availability')<>1 THEN RAISE EXCEPTION 'FAIL: admin setup did not return store setup: %',setup; END IF;
 res:=public.booking_public_request_appointment('booking-workspace-test',sid,rid,d,'10:00','Cliente teste A','11977776601',null,'fixture'); bid:=(res->>'booking_id')::uuid;
 IF res->>'status'<>'awaiting_deposit' THEN RAISE EXCEPTION 'FAIL: deposit request should await manual verification: %',res; END IF;
 BEGIN
  PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',bid,'confirmed','pending',null);
  RAISE EXCEPTION 'FAIL: confirmed without verified deposit';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Confirme o sinal recebido%' THEN RAISE; END IF; END;
 PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',bid,'confirmed','verified','TEST-PAYMENT-REF');
 BEGIN
  PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',bid,'no_show','verified','TEST-PAYMENT-REF');
  RAISE EXCEPTION 'FAIL: marked no-show before appointment start';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Não é possível marcar ausência antes%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_public_request_appointment('booking-workspace-test',sid,rid,d,'10:00','Cliente teste B','11977776602',null,null);
  RAISE EXCEPTION 'FAIL: duplicate confirmed slot was accepted';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Esse horário acabou de ficar indisponível%' THEN RAISE; END IF; END;
 res:=public.booking_public_request_appointment('booking-workspace-test',sid,rid,d,'11:00','Cliente teste C','11977776603',null,null); old_bid:=(res->>'booking_id')::uuid;
 RESET ROLE;
 UPDATE public.service_bookings SET expires_at=now()-interval '1 second' WHERE id=old_bid AND store_id='70000000-0000-0000-0000-000000000111';
 SET LOCAL ROLE authenticated;
 BEGIN
  PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',old_bid,'confirmed','verified','TEST-EXPIRED-REF');
  RAISE EXCEPTION 'FAIL: an expired request was confirmed';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Solicitação expirada%' THEN RAISE; END IF; END;
 PERFORM public.booking_admin_set_status('70000000-0000-0000-0000-000000000111',old_bid,'cancelled','pending',null);
 SELECT x->>'status' INTO err FROM jsonb_array_elements(public.booking_admin_list_bookings('70000000-0000-0000-0000-000000000111',now()-interval '1 day',now()+interval '60 days',null)) x WHERE x->>'id'=old_bid::text;
 IF err<>'cancelled' THEN RAISE EXCEPTION 'FAIL: expired request could not be cancelled safely'; END IF;
 res:=public.booking_public_request_appointment('booking-workspace-test',sid,rid,d,'11:00','Cliente teste D','11977776604',null,null);
 IF res->>'status'<>'awaiting_deposit' THEN RAISE EXCEPTION 'FAIL: cancellation did not release the slot'; END IF;
 -- Simulate elapsed time on a synthetic confirmed fixture before recording service.
 RESET ROLE;
 UPDATE public.service_bookings SET starts_at=now()-interval '90 minutes',ends_at=now()-interval '60 minutes' WHERE id=bid AND store_id='70000000-0000-0000-0000-000000000111';
 SET LOCAL ROLE authenticated;
 BEGIN
  PERFORM public.booking_admin_record_service('70000000-0000-0000-0000-000000000111',old_bid,'too early',null,null);
  RAISE EXCEPTION 'FAIL: expired unconfirmed booking was completed';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Só é possível registrar o serviço%' THEN RAISE; END IF; END;
 PERFORM public.booking_admin_record_service('70000000-0000-0000-0000-000000000111',bid,'Atendimento fictício realizado','nota privada sintética',d::timestamptz);
 hist:=public.booking_admin_customer_history('70000000-0000-0000-0000-000000000111','11977776601');
 IF hist->'customer'->>'display_name'<>'Cliente teste A' OR jsonb_array_length(hist->'bookings')<>1
  OR jsonb_array_length(hist->'bookings'->0->'records')<>1 OR hist->'bookings'->0->'records'->0->>'private_notes'<>'nota privada sintética' THEN
  RAISE EXCEPTION 'FAIL: private service history missing or mismatched: %',hist;
 END IF;
 BEGIN
  PERFORM public.booking_admin_customer_history('70000000-0000-0000-0000-000000000113','11977776601');
  RAISE EXCEPTION 'FAIL: cross-tenant history query succeeded';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Acesso restrito ao administrador%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS: authenticated owner/admin setup, unauthorized tenant rejection, catalog_appointments gate, manual deposit verification, overlap prevention, no-show/completion timing guards, expired-hold rejection, cancellation slot release, private per-store history; all fixtures are rolled back';
END $$;
ROLLBACK;
