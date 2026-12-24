BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) VALUES
('92700000-0000-0000-0000-000000000001','authenticated','authenticated','qa-owner@example.invalid','',now(),'{}','{}',now(),now()),
('92700000-0000-0000-0000-000000000002','authenticated','authenticated','qa-waiter@example.invalid','',now(),'{}','{}',now(),now()),
('92700000-0000-0000-0000-000000000003','authenticated','authenticated','qa-inactive@example.invalid','',now(),'{}','{}',now(),now()),
('92700000-0000-0000-0000-000000000004','authenticated','authenticated','qa-outsider@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('92700000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claim.sub','92700000-0000-0000-0000-000000000001',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled)
VALUES('92700000-0000-0000-0000-000000000011','QA synthetic','qa-assign-927','92700000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true);
INSERT INTO public.store_members(store_id,user_id,role) VALUES
('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000002','waiter'),
('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000003','waiter');
INSERT INTO public.store_waiter_profiles(store_id,user_id,display_name,phone,active) VALUES
('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000002','Conta QA','11900000002',true),
('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000003','Inativo QA','11900000003',false);
INSERT INTO public.store_guest_waiters(id,store_id,display_name,token_hash,created_by)
VALUES('92700000-0000-0000-0000-000000000021','92700000-0000-0000-0000-000000000011','Link QA',extensions.digest('qa-guest-token-927','sha256'),'92700000-0000-0000-0000-000000000001'),
('92700000-0000-0000-0000-000000000022','92700000-0000-0000-0000-000000000011','Revogado QA',extensions.digest('qa-revoked-token-927','sha256'),'92700000-0000-0000-0000-000000000001');
UPDATE public.store_guest_waiters SET revoked_at=now() WHERE id='92700000-0000-0000-0000-000000000022';
INSERT INTO public.waiter_service_sessions(id,store_id,public_token,customer_name,created_by_user_id,created_by_name,status,expires_at)
VALUES('92700000-0000-0000-0000-000000000031','92700000-0000-0000-0000-000000000011','9270000a-0000-0000-0000-000000000031','Cliente QA','92700000-0000-0000-0000-000000000001','QA owner','open',now()+interval '1 hour');
SELECT set_config('app.waiter_service_session_id','92700000-0000-0000-0000-000000000031',true);
INSERT INTO public.orders(id,store_id,order_number,customer_name,customer_phone,status,payment_method,payment_status,fulfillment,subtotal,total,service_session_id)
VALUES
('92700000-0000-0000-0000-000000000041','92700000-0000-0000-0000-000000000011',927041,'Conta QA','11900000001','ready','cash','paid','pickup',10,10,'92700000-0000-0000-0000-000000000031'),
('92700000-0000-0000-0000-000000000042','92700000-0000-0000-0000-000000000011',927042,'Guest QA','11900000001','ready','cash','paid','pickup',10,10,'92700000-0000-0000-0000-000000000031'),
('92700000-0000-0000-0000-000000000044','92700000-0000-0000-0000-000000000011',927044,'Novo QA','11900000001','new','cash','paid','pickup',10,10,'92700000-0000-0000-0000-000000000031'),
('92700000-0000-0000-0000-000000000045','92700000-0000-0000-0000-000000000011',927045,'Pendente QA','11900000001','ready','cash','pending','pickup',10,10,'92700000-0000-0000-0000-000000000031');
SELECT set_config('app.waiter_service_session_id','off',true);
INSERT INTO public.store_tables(id,store_id,table_number,status,is_active,occupied_since) VALUES('92700000-0000-0000-0000-000000000051','92700000-0000-0000-0000-000000000011',1,'occupied',true,now());
INSERT INTO public.orders(id,store_id,order_number,customer_name,customer_phone,status,payment_method,payment_status,fulfillment,table_number,table_id,subtotal,total)
VALUES('92700000-0000-0000-0000-000000000043','92700000-0000-0000-0000-000000000011',927043,'Mesa QA','11900000001','ready','cash','paid','table','1','92700000-0000-0000-0000-000000000051',10,10);
INSERT INTO public.order_items(store_id,order_id,product_name_snapshot,unit_price,quantity,line_total)
VALUES('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000041','Conta item QA',10,1,10),
('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000042','Guest item QA',10,1,10);
CREATE FUNCTION pg_temp.expect_failure(p_sql text,p_pattern text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_err text;
BEGIN
 BEGIN EXECUTE p_sql; EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM; END;
 IF v_err IS NULL THEN RAISE EXCEPTION 'ASSERT FAILURE: expected error matching %',p_pattern; END IF;
 IF v_err NOT LIKE p_pattern THEN RAISE EXCEPTION 'ASSERT FAILURE: expected %, got %',p_pattern,v_err; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','92700000-0000-0000-0000-000000000001',true);
DO $$BEGIN
 PERFORM public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000041',NULL,'92700000-0000-0000-0000-000000000002');
 PERFORM public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000042','92700000-0000-0000-0000-000000000021',NULL);
 IF NOT EXISTS(SELECT 1 FROM public.orders WHERE id='92700000-0000-0000-0000-000000000041' AND assigned_waiter_user_id='92700000-0000-0000-0000-000000000002') THEN RAISE EXCEPTION 'ASSERT FAILURE: account assignment missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.orders WHERE id='92700000-0000-0000-0000-000000000042' AND assigned_waiter_guest_id='92700000-0000-0000-0000-000000000021') THEN RAISE EXCEPTION 'ASSERT FAILURE: guest assignment missing'; END IF;
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000041',NULL,NULL)$q$,'Escolha exatamente um garçom ativo.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000041',NULL,'92700000-0000-0000-0000-000000000003')$q$,'Garçom indisponível ou desativado.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000041','92700000-0000-0000-0000-000000000099',NULL)$q$,'Link do garçom indisponível ou removido.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000044',NULL,'92700000-0000-0000-0000-000000000002')$q$,'Só é possível liberar uma comanda avulsa paga e marcada como pronta.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000045',NULL,'92700000-0000-0000-0000-000000000002')$q$,'Só é possível liberar uma comanda avulsa paga e marcada como pronta.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000043',NULL,'92700000-0000-0000-0000-000000000002')$q$,'Só é possível liberar uma comanda avulsa paga e marcada como pronta.%');
END$$;
SELECT set_config('request.jwt.claim.sub','92700000-0000-0000-0000-000000000004',true);
DO $$BEGIN
 PERFORM pg_temp.expect_failure($q$SELECT public.assign_ready_service_session_order('92700000-0000-0000-0000-000000000041',NULL,'92700000-0000-0000-0000-000000000002')$q$,'Pedido não encontrado ou sem permissão.%');
END$$;
SELECT set_config('request.jwt.claim.sub','92700000-0000-0000-0000-000000000002',true);
DO $$BEGIN
 PERFORM pg_temp.expect_failure($q$SELECT public.waiter_guest_service_pickup_ready_order('qa-assign-927','qa-guest-token-927','92700000-0000-0000-0000-000000000041')$q$,'Este pedido não está atribuído a você.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.waiter_service_handoff_ready_order('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000041')$q$,'Confirme a retirada de um pedido pago e pronto antes de marcar a entrega.%');
 PERFORM public.waiter_service_pickup_ready_order('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000041');
 PERFORM public.waiter_service_handoff_ready_order('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000041');
 PERFORM pg_temp.expect_failure($q$SELECT public.waiter_service_pickup_ready_order('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000042')$q$,'Este pedido não está atribuído a você.%');
END$$;
SELECT set_config('request.jwt.claim.sub','92700000-0000-0000-0000-000000000004',true);
DO $$BEGIN PERFORM pg_temp.expect_failure($q$SELECT public.waiter_service_pickup_ready_order('92700000-0000-0000-0000-000000000011','92700000-0000-0000-0000-000000000042')$q$,'Garçom não autorizado nesta loja.%'); END$$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$BEGIN
 PERFORM pg_temp.expect_failure($q$SELECT public.waiter_guest_service_pickup_ready_order('qa-assign-927','bad-token','92700000-0000-0000-0000-000000000042')$q$,'Link do garçom inválido ou revogado.%');
 PERFORM pg_temp.expect_failure($q$SELECT public.waiter_guest_service_pickup_ready_order('qa-assign-927','qa-revoked-token-927','92700000-0000-0000-0000-000000000042')$q$,'Link do garçom inválido ou revogado.%');
 PERFORM public.waiter_guest_service_pickup_ready_order('qa-assign-927','qa-guest-token-927','92700000-0000-0000-0000-000000000042');
 PERFORM public.waiter_guest_service_handoff_ready_order('qa-assign-927','qa-guest-token-927','92700000-0000-0000-0000-000000000042');

END$$;
RESET ROLE;
DO $$BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.orders WHERE id='92700000-0000-0000-0000-000000000043' AND fulfillment='table' AND service_session_id IS NULL AND assigned_waiter_user_id IS NULL AND assigned_waiter_guest_id IS NULL AND status='ready') THEN RAISE EXCEPTION 'ASSERT FAILURE: table order changed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.order_item_delivery_audit WHERE order_id='92700000-0000-0000-0000-000000000041' AND actor_user_id='92700000-0000-0000-0000-000000000002') THEN RAISE EXCEPTION 'ASSERT FAILURE: account delivery audit absent'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.order_item_delivery_audit WHERE order_id='92700000-0000-0000-0000-000000000042' AND guest_waiter_id='92700000-0000-0000-0000-000000000021') THEN RAISE EXCEPTION 'ASSERT FAILURE: guest delivery audit absent'; END IF;
END$$;
SELECT 'PASS assignment, rejection rules, account/guest pickup+handoff, audit, and table isolation; synthetic transaction rolled back.' AS result;
ROLLBACK;
