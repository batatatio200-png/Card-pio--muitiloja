-- Customer identity and addresses are scoped to a single store.
CREATE TABLE IF NOT EXISTS public.store_customers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text NOT NULL CHECK (length(trim(full_name)) BETWEEN 1 AND 100),
  phone text NOT NULL CHECK (length(trim(phone)) BETWEEN 7 AND 30),
  email text,
  phone_normalized text GENERATED ALWAYS AS (regexp_replace(phone,'[^0-9]','','g')) STORED,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (store_id,user_id),
  UNIQUE (store_id,phone_normalized),
  UNIQUE (store_id,id)
);
CREATE TABLE IF NOT EXISTS public.store_customer_addresses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  label text NOT NULL DEFAULT 'Casa',
  postal_code text,
  street text,
  house_number text,
  complement text,
  neighborhood text,
  city text,
  state text,
  is_default boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_customer_addresses_customer_fk FOREIGN KEY (store_id,customer_id)
    REFERENCES public.store_customers(store_id,id) ON DELETE CASCADE,
  UNIQUE(store_id,id)
);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_account_id uuid;
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_customer_account_fk;
ALTER TABLE public.orders ADD CONSTRAINT orders_customer_account_fk
  FOREIGN KEY (store_id,customer_account_id) REFERENCES public.store_customers(store_id,id);

CREATE TABLE IF NOT EXISTS public.loyalty_campaigns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 100),
  description text NOT NULL DEFAULT '',
  goal_type text NOT NULL CHECK (goal_type IN ('paid_orders','spend_total','product_quantity')),
  goal_value numeric(12,2) NOT NULL CHECK (goal_value > 0),
  qualifying_product_id uuid,
  is_active boolean NOT NULL DEFAULT false,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT loyalty_campaign_product_fk FOREIGN KEY (store_id,qualifying_product_id)
    REFERENCES public.products(store_id,id),
  CHECK ((goal_type='product_quantity' AND qualifying_product_id IS NOT NULL) OR goal_type<>'product_quantity'),
  UNIQUE(store_id,id)
);
CREATE TABLE IF NOT EXISTS public.loyalty_campaign_rewards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  campaign_id uuid NOT NULL,
  reward_type text NOT NULL CHECK (reward_type IN ('product','cashback','discount','free_delivery')),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 120),
  product_id uuid,
  amount numeric(10,2) NOT NULL DEFAULT 0 CHECK (amount >= 0),
  weight integer NOT NULL DEFAULT 1 CHECK (weight BETWEEN 1 AND 10000),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT loyalty_reward_campaign_fk FOREIGN KEY (store_id,campaign_id)
    REFERENCES public.loyalty_campaigns(store_id,id) ON DELETE CASCADE,
  CONSTRAINT loyalty_reward_product_fk FOREIGN KEY (store_id,product_id)
    REFERENCES public.products(store_id,id),
  CHECK ((reward_type='product' AND product_id IS NOT NULL) OR reward_type<>'product'),
  CHECK ((reward_type IN ('cashback','discount') AND amount>0) OR reward_type NOT IN ('cashback','discount')),
  UNIQUE(store_id,id)
);
CREATE TABLE IF NOT EXISTS public.loyalty_campaign_progress (
  store_id uuid NOT NULL,
  campaign_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  metric_value numeric(14,2) NOT NULL DEFAULT 0,
  rewards_earned integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(store_id,campaign_id,customer_id),
  FOREIGN KEY(store_id,campaign_id) REFERENCES public.loyalty_campaigns(store_id,id) ON DELETE CASCADE,
  FOREIGN KEY(store_id,customer_id) REFERENCES public.store_customers(store_id,id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS public.loyalty_scratchcards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  campaign_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  source_order_id uuid NOT NULL REFERENCES public.orders(id),
  reward_id uuid NOT NULL,
  milestone integer NOT NULL CHECK (milestone>0),
  status text NOT NULL DEFAULT 'ready' CHECK (status IN ('ready','revealed','reserved','redeemed','revoked')),
  awarded_at timestamptz NOT NULL DEFAULT now(),
  revealed_at timestamptz,
  reserved_order_id uuid REFERENCES public.orders(id),
  redeemed_at timestamptz,
  CONSTRAINT loyalty_card_campaign_fk FOREIGN KEY(store_id,campaign_id) REFERENCES public.loyalty_campaigns(store_id,id),
  CONSTRAINT loyalty_card_customer_fk FOREIGN KEY(store_id,customer_id) REFERENCES public.store_customers(store_id,id),
  CONSTRAINT loyalty_card_reward_fk FOREIGN KEY(store_id,reward_id) REFERENCES public.loyalty_campaign_rewards(store_id,id),
  UNIQUE(store_id,campaign_id,customer_id,milestone),
  UNIQUE(store_id,source_order_id,campaign_id,milestone)
);
CREATE TABLE IF NOT EXISTS public.loyalty_processed_orders (
  store_id uuid NOT NULL,
  order_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(store_id,order_id),
  FOREIGN KEY(store_id,order_id) REFERENCES public.orders(store_id,id) ON DELETE CASCADE,
  FOREIGN KEY(store_id,customer_id) REFERENCES public.store_customers(store_id,id) ON DELETE CASCADE
);

ALTER TABLE public.store_customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_customer_addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_campaign_rewards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_campaign_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_scratchcards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_processed_orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS store_customers_self_manage ON public.store_customers;
CREATE POLICY store_customers_self_manage ON public.store_customers FOR ALL TO authenticated
USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
DROP POLICY IF EXISTS store_customer_addresses_self_manage ON public.store_customer_addresses;
CREATE POLICY store_customer_addresses_self_manage ON public.store_customer_addresses FOR ALL TO authenticated
USING(EXISTS(SELECT 1 FROM public.store_customers c WHERE c.id=customer_id AND c.store_id=store_id AND c.user_id=auth.uid()))
WITH CHECK(EXISTS(SELECT 1 FROM public.store_customers c WHERE c.id=customer_id AND c.store_id=store_id AND c.user_id=auth.uid()));
DROP POLICY IF EXISTS loyalty_campaigns_admin_manage ON public.loyalty_campaigns;
CREATE POLICY loyalty_campaigns_admin_manage ON public.loyalty_campaigns FOR ALL TO authenticated
USING(public.is_store_admin(store_id)) WITH CHECK(public.is_store_admin(store_id));
DROP POLICY IF EXISTS loyalty_rewards_admin_manage ON public.loyalty_campaign_rewards;
CREATE POLICY loyalty_rewards_admin_manage ON public.loyalty_campaign_rewards FOR ALL TO authenticated
USING(public.is_store_admin(store_id)) WITH CHECK(public.is_store_admin(store_id));
DROP POLICY IF EXISTS loyalty_progress_admin_read ON public.loyalty_campaign_progress;
CREATE POLICY loyalty_progress_admin_read ON public.loyalty_campaign_progress FOR SELECT TO authenticated
USING(public.is_store_admin(store_id));
DROP POLICY IF EXISTS loyalty_cards_customer_read ON public.loyalty_scratchcards;
CREATE POLICY loyalty_cards_customer_read ON public.loyalty_scratchcards FOR SELECT TO authenticated
USING(EXISTS(SELECT 1 FROM public.store_customers c WHERE c.id=customer_id AND c.store_id=store_id AND c.user_id=auth.uid()));
DROP POLICY IF EXISTS loyalty_cards_admin_read ON public.loyalty_scratchcards;
CREATE POLICY loyalty_cards_admin_read ON public.loyalty_scratchcards FOR SELECT TO authenticated
USING(public.is_store_admin(store_id));
GRANT SELECT,INSERT,UPDATE,DELETE ON public.store_customers,public.store_customer_addresses TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.loyalty_campaigns,public.loyalty_campaign_rewards TO authenticated;
GRANT SELECT ON public.loyalty_campaign_progress,public.loyalty_scratchcards TO authenticated;
REVOKE ALL ON public.loyalty_processed_orders FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.attach_store_customer_to_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    SELECT c.id INTO NEW.customer_account_id FROM public.store_customers c
    WHERE c.store_id=NEW.store_id AND c.user_id=auth.uid();
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_attach_store_customer ON public.orders;
CREATE TRIGGER orders_attach_store_customer BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.attach_store_customer_to_order();

CREATE OR REPLACE FUNCTION public.issue_loyalty_scratchcards_for_paid_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign record; prog record; metric_add numeric; new_metric numeric; eligible integer; next_milestone integer; total_weight bigint; chosen_reward uuid;
BEGIN
  IF NEW.payment_status IS DISTINCT FROM 'paid' OR OLD.payment_status='paid'
     OR NEW.status='cancelled' OR NEW.customer_account_id IS NULL THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.loyalty_processed_orders(store_id,order_id,customer_id)
  VALUES(NEW.store_id,NEW.id,NEW.customer_account_id)
  ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN NEW; END IF;
  FOR campaign IN
    SELECT c.* FROM public.loyalty_campaigns c
    WHERE c.store_id=NEW.store_id AND c.is_active
      AND (c.starts_at IS NULL OR c.starts_at<=now())
      AND (c.ends_at IS NULL OR c.ends_at>now())
      AND EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=c.store_id AND r.campaign_id=c.id AND r.is_active)
  LOOP
    IF campaign.goal_type='paid_orders' THEN
      metric_add:=1;
    ELSIF campaign.goal_type='spend_total' THEN
      metric_add:=NEW.subtotal;
    ELSE
      SELECT coalesce(sum(oi.quantity),0) INTO metric_add FROM public.order_items oi
      WHERE oi.store_id=NEW.store_id AND oi.order_id=NEW.id AND oi.product_id=campaign.qualifying_product_id;
    END IF;
    IF metric_add<=0 THEN CONTINUE; END IF;
    INSERT INTO public.loyalty_campaign_progress(store_id,campaign_id,customer_id,metric_value,rewards_earned)
    VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,metric_add,0)
    ON CONFLICT(store_id,campaign_id,customer_id) DO UPDATE
      SET metric_value=public.loyalty_campaign_progress.metric_value+EXCLUDED.metric_value,updated_at=now();
    SELECT * INTO prog FROM public.loyalty_campaign_progress p
      WHERE p.store_id=NEW.store_id AND p.campaign_id=campaign.id AND p.customer_id=NEW.customer_account_id FOR UPDATE;
    eligible:=floor(prog.metric_value/campaign.goal_value)::integer;
    WHILE prog.rewards_earned<eligible LOOP
      SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r
        WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active;
      IF total_weight<=0 THEN EXIT; END IF;
      SELECT r.id INTO chosen_reward FROM public.loyalty_campaign_rewards r
        WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
          AND (SELECT sum(r2.weight) FROM public.loyalty_campaign_rewards r2
               WHERE r2.store_id=r.store_id AND r2.campaign_id=r.campaign_id AND r2.is_active)
            * random() < (SELECT sum(r3.weight) FROM public.loyalty_campaign_rewards r3
               WHERE r3.store_id=r.store_id AND r3.campaign_id=r.campaign_id AND r3.is_active AND r3.id<=r.id)
        ORDER BY r.id LIMIT 1;
      next_milestone:=prog.rewards_earned+1;
      INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone)
      VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,NEW.id,chosen_reward,next_milestone)
      ON CONFLICT DO NOTHING;
      UPDATE public.loyalty_campaign_progress SET rewards_earned=next_milestone,updated_at=now()
        WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id;
      prog.rewards_earned:=next_milestone;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_issue_loyalty_scratchcards ON public.orders;
CREATE TRIGGER orders_issue_loyalty_scratchcards AFTER UPDATE OF payment_status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.issue_loyalty_scratchcards_for_paid_order();

CREATE OR REPLACE FUNCTION public.revoke_loyalty_cards_for_refunded_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  IF NEW.payment_status='refunded' AND OLD.payment_status IS DISTINCT FROM 'refunded' THEN
    UPDATE public.loyalty_scratchcards SET status='revoked'
    WHERE store_id=NEW.store_id AND source_order_id=NEW.id AND status IN ('ready','revealed');
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_revoke_loyalty_cards_refund ON public.orders;
CREATE TRIGGER orders_revoke_loyalty_cards_refund AFTER UPDATE OF payment_status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.revoke_loyalty_cards_for_refunded_order();
