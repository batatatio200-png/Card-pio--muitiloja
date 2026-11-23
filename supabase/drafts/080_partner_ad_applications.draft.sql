-- Draft only: public applications for the Tio Batata pilot; no activation/payment gateway.
CREATE TABLE IF NOT EXISTS public.partner_ad_slots (
 slot_key text PRIMARY KEY CHECK(slot_key ~ '^(featured-[1-5]|nearby)$'),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 slot_type text NOT NULL CHECK(slot_type IN ('featured','nearby')),
 position smallint,
 is_available boolean NOT NULL DEFAULT false,
 asking_price numeric(10,2),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK ((slot_type='featured' AND position BETWEEN 1 AND 5 AND slot_key='featured-'||position::text) OR (slot_type='nearby' AND position IS NULL AND slot_key='nearby')),
 CHECK (asking_price IS NULL OR asking_price>=0)
);
CREATE TABLE IF NOT EXISTS public.partner_ad_applications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 slot_key text NOT NULL REFERENCES public.partner_ad_slots(slot_key), email text NOT NULL, business_name text NOT NULL,
 category text NOT NULL, city text NOT NULL, area text, ad_title text NOT NULL, description text NOT NULL,
 promo_text text, creative_url text NOT NULL, status text NOT NULL DEFAULT 'pending_review' CHECK(status IN ('pending_review','awaiting_payment','payment_confirmed','approved','rejected')),
 payment_confirmed_at timestamptz, reviewed_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'), CHECK(length(btrim(business_name)) BETWEEN 1 AND 100),
 CHECK(length(btrim(category)) BETWEEN 1 AND 80), CHECK(length(btrim(city)) BETWEEN 1 AND 100), CHECK(length(btrim(ad_title)) BETWEEN 1 AND 100),
 CHECK(length(btrim(description)) BETWEEN 1 AND 500), CHECK(creative_url ~ '^https://')
);
ALTER TABLE public.partner_ad_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_ad_applications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.partner_ad_slots,public.partner_ad_applications FROM PUBLIC,anon,authenticated;
-- Public read returns available choices only; price can remain unset and then is not displayed as a fee.
CREATE OR REPLACE FUNCTION public.get_public_partner_ad_slots(p_store_slug text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store uuid; v_result jsonb;
BEGIN
 IF p_store_slug<>'tio-batata' OR NOT public.is_partner_module_enabled() THEN RETURN '[]'::jsonb; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' AND is_published IS TRUE LIMIT 1;
 SELECT coalesce(jsonb_agg(jsonb_build_object('slot_key',slot_key,'slot_type',slot_type,'position',position,'asking_price',asking_price) ORDER BY slot_type,position),'[]'::jsonb) INTO v_result FROM public.partner_ad_slots WHERE store_id=v_store AND is_available IS TRUE;
 RETURN v_result;
END; $f$;
REVOKE ALL ON FUNCTION public.get_public_partner_ad_slots(text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.get_public_partner_ad_slots(text) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.submit_partner_ad_application(p_store_slug text,p_slot_key text,p_email text,p_business_name text,p_category text,p_city text,p_area text,p_ad_title text,p_description text,p_promo_text text,p_creative_url text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store uuid; v_id uuid; v_email text:=lower(btrim(coalesce(p_email,'')));
BEGIN
 IF auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Use the public application form without signing in'; END IF;
 IF p_store_slug<>'tio-batata' OR NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Applications are not open'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_email,0));
 IF length(v_email)>254 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' OR length(btrim(coalesce(p_business_name,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_category,''))) NOT BETWEEN 1 AND 80 OR length(btrim(coalesce(p_city,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_ad_title,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_description,''))) NOT BETWEEN 1 AND 500 OR length(coalesce(p_area,''))>100 OR length(coalesce(p_promo_text,''))>180 OR p_creative_url !~ '^https://' THEN RAISE EXCEPTION 'Invalid application fields'; END IF;
 IF (SELECT count(*) FROM public.partner_ad_applications WHERE email=v_email AND created_at>now()-interval '24 hours')>=3 THEN RAISE EXCEPTION 'Application limit reached; try again later'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' AND is_published IS TRUE LIMIT 1;
 IF v_store IS NULL OR NOT EXISTS(SELECT 1 FROM public.partner_ad_slots WHERE store_id=v_store AND slot_key=p_slot_key AND is_available IS TRUE) THEN RAISE EXCEPTION 'Selected position is unavailable'; END IF;
 INSERT INTO public.partner_ad_applications(store_id,slot_key,email,business_name,category,city,area,ad_title,description,promo_text,creative_url,status)
 VALUES(v_store,p_slot_key,v_email,btrim(p_business_name),btrim(p_category),btrim(p_city),nullif(btrim(p_area),''),btrim(p_ad_title),btrim(p_description),nullif(btrim(p_promo_text),''),p_creative_url,'pending_review') RETURNING id INTO v_id;
 RETURN v_id;
END; $f$;
REVOKE ALL ON FUNCTION public.submit_partner_ad_application(text,text,text,text,text,text,text,text,text,text,text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.submit_partner_ad_application(text,text,text,text,text,text,text,text,text,text,text) TO anon;
-- Master-only inventory and application RPCs; no public path can mark payment or publish.
CREATE OR REPLACE FUNCTION public.master_partner_ad_inventory() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; v_result jsonb; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can access partner advertising'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY slot_type,position),'[]'::jsonb) INTO v_result FROM public.partner_ad_slots s WHERE store_id=v_store;
 RETURN jsonb_build_object('slots',v_result,'applications',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY created_at DESC) FROM public.partner_ad_applications a WHERE a.store_id=v_store),'[]'::jsonb)); END; $f$;
REVOKE ALL ON FUNCTION public.master_partner_ad_inventory() FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_partner_ad_inventory() TO authenticated;
CREATE OR REPLACE FUNCTION public.master_set_partner_ad_slot(p_slot_key text,p_is_available boolean,p_asking_price numeric) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; v_type text; v_pos smallint; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can configure ad positions'; END IF;
 IF p_slot_key NOT IN ('featured-1','featured-2','featured-3','featured-4','featured-5','nearby') OR p_asking_price<0 THEN RAISE EXCEPTION 'Invalid slot or asking price'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1; IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata not found'; END IF;
 v_type:=CASE WHEN p_slot_key='nearby' THEN 'nearby' ELSE 'featured' END; v_pos:=CASE WHEN p_slot_key='nearby' THEN NULL ELSE substring(p_slot_key from 10)::smallint END;
 INSERT INTO public.partner_ad_slots(slot_key,store_id,slot_type,position,is_available,asking_price) VALUES(p_slot_key,v_store,v_type,v_pos,coalesce(p_is_available,false),p_asking_price) ON CONFLICT(slot_key) DO UPDATE SET is_available=excluded.is_available,asking_price=excluded.asking_price,updated_at=now(); END; $f$;
REVOKE ALL ON FUNCTION public.master_set_partner_ad_slot(text,boolean,numeric) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_set_partner_ad_slot(text,boolean,numeric) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_review_partner_ad_application(p_application_id uuid,p_action text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can review applications'; END IF;
 IF p_action NOT IN ('awaiting_payment','payment_confirmed','approved','rejected') THEN RAISE EXCEPTION 'Invalid review action'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 UPDATE public.partner_ad_applications SET status=p_action, payment_confirmed_at=CASE WHEN p_action IN ('payment_confirmed','approved') THEN coalesce(payment_confirmed_at,now()) ELSE payment_confirmed_at END,reviewed_at=now()
 WHERE id=p_application_id AND store_id=v_store AND ((p_action='approved' AND status='payment_confirmed') OR (p_action='payment_confirmed' AND status='awaiting_payment') OR (p_action IN ('awaiting_payment','rejected') AND status='pending_review'));
 IF NOT FOUND THEN RAISE EXCEPTION 'Application not found or invalid status transition'; END IF;
 -- Approval leaves the application approved; public listing integration/activation is deliberately not performed in this slice.
END; $f$;
REVOKE ALL ON FUNCTION public.master_review_partner_ad_application(uuid,text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_review_partner_ad_application(uuid,text) TO authenticated;
