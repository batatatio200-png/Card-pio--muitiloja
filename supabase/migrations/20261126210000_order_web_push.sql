-- Opt-in Web Push for store staff (new orders) and customers (their own order only).
CREATE EXTENSION IF NOT EXISTS pg_net;

CREATE TABLE IF NOT EXISTS public.order_push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  order_id uuid,
  audience text NOT NULL CHECK (audience IN ('store','customer')),
  endpoint text NOT NULL CHECK (endpoint ~ '^https://'),
  subscription jsonb NOT NULL CHECK (jsonb_typeof(subscription) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((audience = 'store' AND order_id IS NULL) OR (audience = 'customer' AND order_id IS NOT NULL)),
  FOREIGN KEY (store_id, order_id) REFERENCES public.orders(store_id, id) ON DELETE CASCADE
);
CREATE UNIQUE INDEX IF NOT EXISTS order_push_store_endpoint_uq
  ON public.order_push_subscriptions(store_id, endpoint) WHERE audience = 'store';
CREATE UNIQUE INDEX IF NOT EXISTS order_push_customer_endpoint_uq
  ON public.order_push_subscriptions(order_id, endpoint) WHERE audience = 'customer';
CREATE INDEX IF NOT EXISTS order_push_subscriptions_order_idx
  ON public.order_push_subscriptions(order_id) WHERE audience = 'customer';
ALTER TABLE public.order_push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_push_subscriptions FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.register_store_push_subscription(p_store_id uuid, p_subscription jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_endpoint text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.store_members m
    WHERE m.store_id = p_store_id AND m.user_id = auth.uid()
      AND m.role IN ('owner','admin','kitchen','cashier')
  ) THEN RAISE EXCEPTION 'Apenas a equipe autorizada pode ativar alertas desta loja.'; END IF;
  v_endpoint := p_subscription->>'endpoint';
  IF v_endpoint IS NULL OR v_endpoint !~* '^https://(fcm\.googleapis\.com|push\.services\.mozilla\.com|web\.push\.apple\.com|[^/:?#]+\.notify\.windows\.com)(/|$)' OR length(v_endpoint) > 2048
     OR length(coalesce(p_subscription#>>'{keys,p256dh}','')) < 20
     OR length(coalesce(p_subscription#>>'{keys,auth}','')) < 10 THEN
    RAISE EXCEPTION 'Inscrição de notificações inválida.';
  END IF;
  INSERT INTO public.order_push_subscriptions(store_id,audience,endpoint,subscription)
  VALUES(p_store_id,'store',v_endpoint,p_subscription)
  ON CONFLICT (store_id,endpoint) WHERE audience='store'
  DO UPDATE SET subscription=EXCLUDED.subscription,updated_at=now();
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_store_push_subscription(uuid,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_store_push_subscription(uuid,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.unregister_store_push_subscription(p_store_id uuid, p_endpoint text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.store_members m
    WHERE m.store_id=p_store_id AND m.user_id=auth.uid()
      AND m.role IN ('owner','admin','kitchen','cashier')
  ) THEN RAISE EXCEPTION 'Apenas a equipe autorizada pode desativar alertas desta loja.'; END IF;
  DELETE FROM public.order_push_subscriptions
  WHERE store_id=p_store_id AND audience='store' AND endpoint=p_endpoint;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.unregister_store_push_subscription(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.unregister_store_push_subscription(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.register_customer_order_push_subscription(p_tracking_token uuid, p_subscription jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_order public.orders%rowtype; v_endpoint text;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE tracking_token=p_tracking_token;
  IF NOT FOUND OR v_order.status IN ('delivered','cancelled') THEN
    RAISE EXCEPTION 'Este pedido não pode receber novos avisos.';
  END IF;
  v_endpoint := p_subscription->>'endpoint';
  IF v_endpoint IS NULL OR v_endpoint !~* '^https://(fcm\.googleapis\.com|push\.services\.mozilla\.com|web\.push\.apple\.com|[^/:?#]+\.notify\.windows\.com)(/|$)' OR length(v_endpoint) > 2048
     OR length(coalesce(p_subscription#>>'{keys,p256dh}','')) < 20
     OR length(coalesce(p_subscription#>>'{keys,auth}','')) < 10 THEN
    RAISE EXCEPTION 'Inscrição de notificações inválida.';
  END IF;
  INSERT INTO public.order_push_subscriptions(store_id,order_id,audience,endpoint,subscription)
  VALUES(v_order.store_id,v_order.id,'customer',v_endpoint,p_subscription)
  ON CONFLICT (order_id,endpoint) WHERE audience='customer'
  DO UPDATE SET subscription=EXCLUDED.subscription,updated_at=now();
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_customer_order_push_subscription(uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer_order_push_subscription(uuid,jsonb) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.unregister_customer_order_push_subscription(p_tracking_token uuid, p_endpoint text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
BEGIN
  IF p_endpoint IS NULL OR p_endpoint !~* '^https://(fcm\.googleapis\.com|push\.services\.mozilla\.com|web\.push\.apple\.com|[^/:?#]+\.notify\.windows\.com)(/|$)' THEN
    RAISE EXCEPTION 'Inscrição de notificações inválida.';
  END IF;
  DELETE FROM public.order_push_subscriptions s
  USING public.orders o
  WHERE o.tracking_token=p_tracking_token AND s.order_id=o.id
    AND s.store_id=o.store_id AND s.audience='customer' AND s.endpoint=p_endpoint;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.unregister_customer_order_push_subscription(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unregister_customer_order_push_subscription(uuid,text) TO anon, authenticated;

-- Netlify's sender secret is held only in Supabase Vault and Netlify's secret environment.
CREATE OR REPLACE FUNCTION public.dispatch_order_web_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE
  v_secret text;
  v_store_slug text;
  v_sub record;
  v_title text;
  v_body text;
  v_url text;
  v_status text;
  v_audience text;
BEGIN
  IF TG_OP='UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW; END IF;
  SELECT decrypted_secret INTO v_secret
  FROM vault.decrypted_secrets WHERE name='netlify_push_webhook' LIMIT 1;
  IF coalesce(v_secret,'')='' THEN RETURN NEW; END IF;
  SELECT slug INTO v_store_slug FROM public.stores WHERE id=NEW.store_id;
  IF TG_OP='INSERT' THEN
    v_audience := 'store';
    v_title := 'Novo pedido #'||NEW.order_number;
    v_body := CASE WHEN NEW.fulfillment='delivery' THEN 'Novo pedido de delivery.'
                   WHEN NEW.fulfillment='pickup' THEN 'Novo pedido para retirada.'
                   WHEN NEW.fulfillment='table' THEN 'Novo pedido para a mesa '||coalesce(NEW.table_number,'')||'.'
                   ELSE 'Chegou um pedido novo.' END;
    v_url := '/admin.html?loja='||v_store_slug||'&painel=orders';
  ELSE
    v_audience := 'customer';
    v_status := CASE NEW.status WHEN 'new' THEN 'Pedido recebido' WHEN 'confirmed' THEN 'Pedido confirmado'
      WHEN 'preparing' THEN 'Seu pedido está em preparo' WHEN 'ready' THEN 'Seu pedido está pronto'
      WHEN 'out_for_delivery' THEN 'Seu pedido saiu para entrega' WHEN 'delivered' THEN 'Pedido entregue'
      WHEN 'cancelled' THEN 'Pedido cancelado' ELSE 'Seu pedido foi atualizado' END;
    v_title := 'Pedido #'||NEW.order_number||' • '||v_status;
    v_body := 'Toque para acompanhar este pedido.';
    v_url := '/track.html?token='||NEW.tracking_token::text;
  END IF;
  FOR v_sub IN
    SELECT subscription FROM public.order_push_subscriptions
    WHERE store_id=NEW.store_id AND audience=v_audience
      AND ((TG_OP='INSERT' AND order_id IS NULL) OR (TG_OP='UPDATE' AND order_id=NEW.id))
  LOOP
    PERFORM net.http_post(
      url := 'https://tio-batata-cardapio.netlify.app/.netlify/functions/push-order',
      headers := jsonb_build_object('content-type','application/json','authorization','Bearer '||v_secret),
      body := jsonb_build_object(
        'subscription',v_sub.subscription,
        'notification',jsonb_build_object(
          'title',v_title,'body',v_body,'url',v_url,
          'tag','order-'||NEW.order_number,
          'icon','/pwa-icon-192.png'
        )
      ),
      timeout_milliseconds := 10000
    );
  END LOOP;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.dispatch_order_web_push() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS orders_push_new_order ON public.orders;
CREATE TRIGGER orders_push_new_order AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.dispatch_order_web_push();
DROP TRIGGER IF EXISTS orders_push_status_update ON public.orders;
CREATE TRIGGER orders_push_status_update AFTER UPDATE OF status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.dispatch_order_web_push();
