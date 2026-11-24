BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES('70000000-0000-0000-0000-000000000301','authenticated','authenticated','stay-test@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('70000000-0000-0000-0000-000000000301');
SELECT set_config('request.jwt.claim.sub','70000000-0000-0000-0000-000000000301',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('70000000-0000-0000-0000-000000000311','Camping Test','stay-core-test','70000000-0000-0000-0000-000000000301','approved','hospitality',false);
DELETE FROM public.platform_admins WHERE user_id='70000000-0000-0000-0000-000000000301';
SET LOCAL ROLE authenticated;
DO $$
DECLARE s uuid; r uuid; rsmall uuid; d1 date := (now() at time zone 'America/Sao_Paulo')::date+5; d2 date := (now() at time zone 'America/Sao_Paulo')::date+8; out jsonb; slots integer; err text;
BEGIN
 PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000311','America/Sao_Paulo',0,30,15,true,true);
 s:=public.booking_admin_save_service('70000000-0000-0000-0000-000000000311',null,'Chalé','Unidade fictícia','stay',null,20000,5000,true);
 r:=public.booking_admin_save_resource('70000000-0000-0000-0000-000000000311',null,'Chalé 1','unit',4,true);
 rsmall:=public.booking_admin_save_resource('70000000-0000-0000-0000-000000000311',null,'Barraca 2 pessoas','unit',2,true);
 PERFORM public.booking_admin_assign_resource('70000000-0000-0000-0000-000000000311',s,r,true);
 PERFORM public.booking_admin_assign_resource('70000000-0000-0000-0000-000000000311',s,rsmall,true);
 out:=public.booking_public_get_catalog('stay-core-test');
 SELECT count(*) INTO slots FROM public.booking_public_list_stays('stay-core-test',s,d1,d2,3);
 IF slots<>1 THEN RAISE EXCEPTION 'FAIL: expected only unit with capacity for 3 guests; got %',slots; END IF;
 out:=public.booking_public_request_stay('stay-core-test',s,r,d1,d2,3,'Cliente Teste','11988887770','stay-test@example.invalid','TESTE, não atender');
 IF out->>'status'<>'awaiting_deposit' OR out->>'nights'<>'3' OR out->>'total_price_cents'<>'60000' THEN RAISE EXCEPTION 'FAIL: stay request snapshots/status wrong: %',out; END IF;
 IF EXISTS(SELECT 1 FROM public.booking_public_list_stays('stay-core-test',s,d1,d2,2) WHERE resource_id=r) THEN RAISE EXCEPTION 'FAIL: requested stay unit not held'; END IF;
 SELECT count(*) INTO slots FROM public.booking_public_list_stays('stay-core-test',s,d2,d2+3,2) WHERE resource_id=r;
 IF slots<>1 THEN RAISE EXCEPTION 'FAIL: checkout day should be available on same unit (exclusive); got %',slots; END IF;
 BEGIN
  PERFORM public.booking_public_request_stay('stay-core-test',s,r,d1,d2,5,'Cliente Maior','11988887771',null,null);
  RAISE EXCEPTION 'FAIL: guest count above unit capacity accepted';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Unidade indisponível para este tipo de estadia%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_public_request_stay('stay-core-test',s,r,d1,d2,2,'Outro Cliente','11988887772',null,null);
  RAISE EXCEPTION 'FAIL: overlapping stay accepted';
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=MESSAGE_TEXT; IF err NOT LIKE 'Esta unidade acabou de ficar indisponível%' THEN RAISE; END IF; END;
 out:=public.booking_admin_list_bookings('70000000-0000-0000-0000-000000000311',now(),now()+interval '30 days',null);
 IF jsonb_array_length(out)<>1 THEN RAISE EXCEPTION 'FAIL: store admin list missing stay'; END IF;
 PERFORM public.booking_admin_save_settings('70000000-0000-0000-0000-000000000311','America/Sao_Paulo',0,30,15,true,false);
 PERFORM public.booking_admin_save_service('70000000-0000-0000-0000-000000000311',s,'Chalé','Unidade fictícia','stay',null,20000,0,true);
 out:=public.booking_public_request_stay('stay-core-test',s,r,d2,d2+2,2,'Cliente Sem Sinal','11988887779','nosinal@example.invalid','TESTE');
 IF out->>'status'<>'requested' THEN RAISE EXCEPTION 'FAIL: stay without deposit must still wait for store confirmation: %',out; END IF;
 RAISE NOTICE 'PASS: date-range search, occupancy, exclusive check-out, capacity, deposit state, per-night total, overlap block and admin list';
END $$;
RESET ROLE;
ROLLBACK;
