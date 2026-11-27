-- Opt-in Web Push for direct-link waiter invitations.
-- A waiter receives only ready orders assigned to that waiter or released to the waiter pool.
CREATE TABLE IF NOT EXISTS public.waiter_guest_push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  waiter_id uuid NOT NULL REFERENCES public.store_guest_waiters(id) ON DELETE CASCADE,
  endpoint text NOT NULL CHECK (endpoint ~ '^https://'),
  subscription jsonb NOT NULL CHECK (jsonb_typeof(subscription)='object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(waiter_id,endpoint)
);
CREATE INDEX IF NOT EXISTS waiter_guest_push_store_idx
  ON public.waiter_guest_push_subscriptions(store_id,waiter_id);
ALTER TABLE public.waiter_guest_push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.waiter_guest_push_subscriptions FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.register_waiter_guest_push_subscription(
  p_store_slug text,p_token text,p_subscription jsonb
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_waiter_id uuid; v_endpoint text;
BEGIN
  SELECT s.id,w.id INTO v_store_id,v_waiter_id
  FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,'')))
    AND s.approval_status='approved' AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL
  LIMIT 1;
  IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Convite do garçom inválido ou removido.'; END IF;
  v_endpoint:=p_subscription->>'endpoint';
  IF jsonb_typeof(coalesce(p_subscription,'null'::jsonb))<>'object'
     OR v_endpoint IS NULL
     OR v_endpoint !~* '^https://(fcm\.googleapis\.com|push\.services\.mozilla\.com|web\.push\.apple\.com|[^/:?#]+\.notify\.windows\.com)(/|$)'
     OR length(v_endpoint)>2048
     OR length(coalesce(p_subscription#>>'{keys,p256dh}',''))<20
     OR length(coalesce(p_subscription#>>'{keys,auth}',''))<10 THEN
    RAISE EXCEPTION 'Inscrição de notificações inválida.';
  END IF;
  INSERT INTO public.waiter_guest_push_subscriptions(store_id,waiter_id,endpoint,subscription)
  VALUES(v_store_id,v_waiter_id,v_endpoint,p_subscription)
  ON CONFLICT(waiter_id,endpoint) DO UPDATE SET store_id=excluded.store_id,subscription=excluded.subscription,updated_at=now();
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_waiter_guest_push_subscription(text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_waiter_guest_push_subscription(text,text,jsonb) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.unregister_waiter_guest_push_subscription(
  p_store_slug text,p_token text,p_endpoint text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_waiter_id uuid;
BEGIN
  SELECT w.id INTO v_waiter_id
  FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,'')))
    AND s.approval_status='approved' AND s.is_published IS TRUE
    AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL
  LIMIT 1;
  IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Convite do garçom inválido ou removido.'; END IF;
  IF p_endpoint IS NULL OR p_endpoint !~* '^https://(fcm\.googleapis\.com|push\.services\.mozilla\.com|web\.push\.apple\.com|[^/:?#]+\.notify\.windows\.com)(/|$)' THEN
    RAISE EXCEPTION 'Inscrição de notificações inválida.';
  END IF;
  DELETE FROM public.waiter_guest_push_subscriptions WHERE waiter_id=v_waiter_id AND endpoint=p_endpoint;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.unregister_waiter_guest_push_subscription(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unregister_waiter_guest_push_subscription(text,text,text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.dispatch_waiter_ready_order_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_secret text; v_slug text; v_sub record; v_body text;
BEGIN
  IF NEW.status<>'ready' THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' THEN
    IF OLD.status IS NOT DISTINCT FROM NEW.status
       AND OLD.assigned_waiter_guest_id IS NOT DISTINCT FROM NEW.assigned_waiter_guest_id
       AND OLD.waiter_pool_released_at IS NOT DISTINCT FROM NEW.waiter_pool_released_at THEN
      RETURN NEW;
    END IF;
  END IF;
  IF NEW.assigned_waiter_guest_id IS NULL AND NEW.waiter_pool_released_at IS NULL THEN RETURN NEW; END IF;
  SELECT decrypted_secret INTO v_secret FROM vault.decrypted_secrets WHERE name='netlify_push_webhook' LIMIT 1;
  IF coalesce(v_secret,'')='' THEN RETURN NEW; END IF;
  SELECT slug INTO v_slug FROM public.stores WHERE id=NEW.store_id;
  v_body:='Pedido #'||NEW.order_number||CASE WHEN NEW.table_number IS NOT NULL THEN ' • Mesa '||NEW.table_number ELSE '' END||' está pronto para retirar.';
  FOR v_sub IN
    SELECT sub.subscription
    FROM public.waiter_guest_push_subscriptions sub
    JOIN public.store_guest_waiters w ON w.id=sub.waiter_id AND w.store_id=sub.store_id AND w.revoked_at IS NULL
    WHERE sub.store_id=NEW.store_id
      AND (sub.waiter_id=NEW.assigned_waiter_guest_id
           OR (NEW.assigned_waiter_guest_id IS NULL AND NEW.waiter_pool_released_at IS NOT NULL))
  LOOP
    PERFORM net.http_post(
      url:='https://tio-batata-cardapio.netlify.app/.netlify/functions/push-order',
      headers:=jsonb_build_object('content-type','application/json','authorization','Bearer '||v_secret),
      body:=jsonb_build_object('subscription',v_sub.subscription,'notification',jsonb_build_object(
        'title','Pedido pronto para retirar','body',v_body,
        'url','/waiter.html?loja='||v_slug,
        'tag','waiter-ready-'||NEW.order_number,'icon','/pwa-icon-192.png')),
      timeout_milliseconds:=10000
    );
  END LOOP;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.dispatch_waiter_ready_order_push() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS orders_waiter_ready_web_push ON public.orders;
CREATE TRIGGER orders_waiter_ready_web_push
AFTER INSERT OR UPDATE OF status,assigned_waiter_guest_id,waiter_pool_released_at ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.dispatch_waiter_ready_order_push();
