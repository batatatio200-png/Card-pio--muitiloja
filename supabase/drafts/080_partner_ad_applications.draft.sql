-- Draft only: Tio Batata paid partner placements. Home premium slots, nearby highlight, post-order highlight, and sticky menu highlight are separate priced inventory. Review/test on isolated Supabase before any production migration.
CREATE TABLE IF NOT EXISTS public.partner_ad_slots (
 slot_key text PRIMARY KEY CHECK(slot_key ~ '^(home-featured-[1-5]|nearby-highlight|post-order-highlight|menu-sticky-highlight)$'),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 slot_type text NOT NULL CHECK(slot_type IN ('featured','nearby','post_order','menu_sticky')),
 position smallint, is_available boolean NOT NULL DEFAULT false, asking_price numeric(10,2), updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK ((slot_type='featured' AND position BETWEEN 1 AND 5 AND slot_key='home-featured-'||position::text) OR (slot_type IN ('nearby','post_order','menu_sticky') AND position IS NULL AND slot_key=CASE slot_type WHEN 'nearby' THEN 'nearby-highlight' WHEN 'post_order' THEN 'post-order-highlight' ELSE 'menu-sticky-highlight' END)),
 CHECK (asking_price IS NULL OR asking_price>=0)
);
CREATE TABLE IF NOT EXISTS public.partner_ad_applications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 slot_key text NOT NULL REFERENCES public.partner_ad_slots(slot_key), quoted_price numeric(10,2) NOT NULL CHECK(quoted_price>=0), email text NOT NULL, business_name text NOT NULL,
 category text NOT NULL, city text NOT NULL, area text, ad_title text NOT NULL, description text NOT NULL,
 promo_text text, creative_url text, creative_path text NOT NULL,
 status text NOT NULL DEFAULT 'pending_review' CHECK(status IN ('pending_review','awaiting_payment','payment_confirmed','approved','rejected')),
 payment_confirmed_at timestamptz, reviewed_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'), CHECK(length(btrim(business_name)) BETWEEN 1 AND 100),
 CHECK(length(btrim(category)) BETWEEN 1 AND 80), CHECK(length(btrim(city)) BETWEEN 1 AND 100), CHECK(length(btrim(ad_title)) BETWEEN 1 AND 100),
 CHECK(length(btrim(description)) BETWEEN 1 AND 500), CHECK(creative_path ~ '^tio-batata/[0-9a-f-]{36}\.(jpg|png|webp)$'),
 CHECK(creative_url IS NULL OR (creative_url ~* '^https://' AND length(creative_url)<=500))
);
CREATE TABLE IF NOT EXISTS public.partner_ad_publications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), application_id uuid NOT NULL UNIQUE REFERENCES public.partner_ad_applications(id) ON DELETE CASCADE,
 slot_key text NOT NULL REFERENCES public.partner_ad_slots(slot_key), is_active boolean NOT NULL DEFAULT true,
 activated_at timestamptz NOT NULL DEFAULT now(), deactivated_at timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS partner_ad_one_active_per_slot ON public.partner_ad_publications(slot_key) WHERE is_active IS TRUE;
ALTER TABLE public.partner_ad_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_ad_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_ad_publications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.partner_ad_slots,public.partner_ad_applications,public.partner_ad_publications FROM PUBLIC,anon,authenticated;

-- Private storage. Browser uploads are limited by path, claimed image MIME, and size; SVG is never accepted/rendered.
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('partner-ad-pending','partner-ad-pending',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT(id) DO UPDATE SET public=false,file_size_limit=5242880,allowed_mime_types=ARRAY['image/jpeg','image/png','image/webp'];
DROP POLICY IF EXISTS partner_ad_applicant_upload ON storage.objects;
CREATE POLICY partner_ad_applicant_upload ON storage.objects FOR INSERT TO anon
 WITH CHECK(bucket_id='partner-ad-pending' AND name ~ '^tio-batata/[0-9a-f-]{36}\.(jpg|png|webp)$'
 AND metadata->>'mimetype' IN ('image/jpeg','image/png','image/webp') AND (metadata->>'size')::bigint BETWEEN 1 AND 5242880);
CREATE OR REPLACE FUNCTION public.partner_ad_asset_is_public(p_asset_path text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $f$
 SELECT EXISTS(SELECT 1 FROM public.partner_ad_applications a JOIN public.partner_ad_publications p ON p.application_id=a.id JOIN public.stores s ON s.id=a.store_id WHERE p.is_active IS TRUE AND a.status='approved' AND s.is_published IS TRUE AND a.creative_path=p_asset_path);
$f$;
REVOKE ALL ON FUNCTION public.partner_ad_asset_is_public(text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.partner_ad_asset_is_public(text) TO anon,authenticated;
DROP POLICY IF EXISTS partner_ad_assets_review_read ON storage.objects;
CREATE POLICY partner_ad_assets_review_read ON storage.objects FOR SELECT TO anon,authenticated
 USING(bucket_id='partner-ad-pending' AND (public.is_platform_admin() OR public.partner_ad_asset_is_public(name)));

-- Public choices include only open, unoccupied placements; each configured price belongs to that exact slot.
CREATE OR REPLACE FUNCTION public.get_public_partner_ad_slots(p_store_slug text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store uuid; v_result jsonb;
BEGIN
 IF p_store_slug<>'tio-batata' OR NOT public.is_partner_module_enabled() THEN RETURN '[]'::jsonb; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' AND is_published IS TRUE LIMIT 1;
 SELECT coalesce(jsonb_agg(jsonb_build_object('slot_key',s.slot_key,'slot_type',s.slot_type,'position',s.position,'asking_price',s.asking_price,'surface',CASE s.slot_type WHEN 'featured' THEN 'home' WHEN 'nearby' THEN 'nearby' WHEN 'post_order' THEN 'post_order' ELSE 'menu_sticky' END) ORDER BY s.slot_type,s.position),'[]'::jsonb) INTO v_result FROM public.partner_ad_slots s WHERE s.store_id=v_store AND s.is_available IS TRUE AND s.asking_price IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.partner_ad_publications p WHERE p.slot_key=s.slot_key AND p.is_active IS TRUE);
 RETURN v_result;
END; $f$;
REVOKE ALL ON FUNCTION public.get_public_partner_ad_slots(text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.get_public_partner_ad_slots(text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.submit_partner_ad_application(p_store_slug text,p_slot_key text,p_email text,p_business_name text,p_category text,p_city text,p_area text,p_ad_title text,p_description text,p_promo_text text,p_creative_url text,p_creative_path text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store uuid; v_id uuid; v_price numeric(10,2); v_email text:=lower(btrim(coalesce(p_email,'')));
BEGIN
 IF auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Use the public application form without signing in'; END IF;
 IF p_store_slug<>'tio-batata' OR NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Applications are not open'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_email,0));
 IF length(v_email)>254 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' OR length(btrim(coalesce(p_business_name,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_category,''))) NOT BETWEEN 1 AND 80 OR length(btrim(coalesce(p_city,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_ad_title,''))) NOT BETWEEN 1 AND 100 OR length(btrim(coalesce(p_description,''))) NOT BETWEEN 1 AND 500 OR length(coalesce(p_area,''))>100 OR length(coalesce(p_promo_text,''))>180 OR (p_creative_url IS NOT NULL AND (p_creative_url !~* '^https://' OR length(p_creative_url)>500) OR p_creative_path !~ '^tio-batata/[0-9a-f-]{36}\.(jpg|png|webp)$') THEN RAISE EXCEPTION 'Invalid application fields'; END IF;
 IF (SELECT count(*) FROM public.partner_ad_applications WHERE email=v_email AND created_at>now()-interval '24 hours')>=3 THEN RAISE EXCEPTION 'Application limit reached; try again later'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' AND is_published IS TRUE LIMIT 1;
 IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata not found'; END IF;
 SELECT asking_price INTO v_price FROM public.partner_ad_slots WHERE store_id=v_store AND slot_key=p_slot_key AND is_available IS TRUE AND asking_price IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Selected position is unavailable or not priced'; END IF;
 IF EXISTS(SELECT 1 FROM public.partner_ad_publications WHERE slot_key=p_slot_key AND is_active IS TRUE) THEN RAISE EXCEPTION 'Selected position is already occupied'; END IF;
 IF NOT EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='partner-ad-pending' AND o.name=p_creative_path AND o.metadata->>'mimetype'='image/webp' AND CASE WHEN o.metadata->>'size' ~ '^[0-9]+$' THEN (o.metadata->>'size')::bigint BETWEEN 1 AND 5242880 ELSE false END) THEN RAISE EXCEPTION 'Creative upload missing or invalid'; END IF;
 INSERT INTO public.partner_ad_applications(store_id,slot_key,quoted_price,email,business_name,category,city,area,ad_title,description,promo_text,creative_url,creative_path,status)
 VALUES(v_store,p_slot_key,(SELECT asking_price FROM public.partner_ad_slots WHERE store_id=v_store AND slot_key=p_slot_key),v_email,btrim(p_business_name),btrim(p_category),btrim(p_city),nullif(btrim(p_area),''),btrim(p_ad_title),btrim(p_description),nullif(btrim(p_promo_text),''),nullif(btrim(p_creative_url),''),p_creative_path,'pending_review') RETURNING id INTO v_id;
 RETURN v_id;
END; $f$;
REVOKE ALL ON FUNCTION public.submit_partner_ad_application(text,text,text,text,text,text,text,text,text,text,text,text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.submit_partner_ad_application(text,text,text,text,text,text,text,text,text,text,text,text) TO anon;

-- Public projection contains approved creative only and never returns email/contact fields.
CREATE OR REPLACE FUNCTION public.get_public_partner_ads(p_store_slug text,p_origin_key text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store uuid; v_result jsonb;
BEGIN
 IF p_store_slug<>'tio-batata' OR NOT public.is_partner_module_enabled() THEN RETURN '[]'::jsonb; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' AND is_published IS TRUE LIMIT 1;
 SELECT coalesce(jsonb_agg(jsonb_build_object('slot_key',s.slot_key,'slot_type',s.slot_type,'position',s.position,'priority',CASE WHEN s.slot_type='nearby' THEN 0 ELSE coalesce(s.position,1) END,'title',a.ad_title,'business_name',a.business_name,'category',a.category,'description',a.description,'promo_text',a.promo_text,'creative_path',a.creative_path,'creative_url',a.creative_url) ORDER BY s.slot_type,s.position),'[]'::jsonb) INTO v_result
 FROM public.partner_ad_publications p JOIN public.partner_ad_applications a ON a.id=p.application_id JOIN public.partner_ad_slots s ON s.slot_key=p.slot_key JOIN public.stores st ON st.id=a.store_id
 WHERE p.is_active IS TRUE AND s.is_available IS TRUE AND st.id=v_store AND st.is_published IS TRUE AND a.status='approved'
 AND (s.slot_type IN ('featured','post_order','menu_sticky') OR (s.slot_type='nearby' AND EXISTS(SELECT 1 FROM public.store_qr_origins q WHERE q.store_id=v_store AND q.origin_key=p_origin_key AND q.is_active IS TRUE AND q.latitude IS NOT NULL AND q.longitude IS NOT NULL)));
 RETURN v_result;
END; $f$;
REVOKE ALL ON FUNCTION public.get_public_partner_ads(text,text) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public.get_public_partner_ads(text,text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.master_partner_ad_inventory() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; v_result jsonb; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can access partner advertising'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY slot_type,position),'[]'::jsonb) INTO v_result FROM public.partner_ad_slots s WHERE store_id=v_store;
 RETURN jsonb_build_object('slots',v_result,'applications',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY created_at DESC) FROM public.partner_ad_applications a WHERE a.store_id=v_store),'[]'::jsonb)); END; $f$;
REVOKE ALL ON FUNCTION public.master_partner_ad_inventory() FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_partner_ad_inventory() TO authenticated;
CREATE OR REPLACE FUNCTION public.master_set_partner_ad_slot(p_slot_key text,p_is_available boolean,p_asking_price numeric) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; v_type text; v_pos smallint; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can configure ad positions'; END IF;
 IF p_slot_key NOT IN ('home-featured-1','home-featured-2','home-featured-3','home-featured-4','home-featured-5','nearby-highlight','post-order-highlight','menu-sticky-highlight') OR (p_asking_price IS NOT NULL AND p_asking_price<0) THEN RAISE EXCEPTION 'Invalid slot or asking price'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1; IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata not found'; END IF;
 v_type:=CASE WHEN p_slot_key='nearby-highlight' THEN 'nearby' WHEN p_slot_key='post-order-highlight' THEN 'post_order' WHEN p_slot_key='menu-sticky-highlight' THEN 'menu_sticky' ELSE 'featured' END; v_pos:=CASE WHEN v_type='featured' THEN substring(p_slot_key from 15)::smallint ELSE NULL END;
 IF coalesce(p_is_available,false) AND p_asking_price IS NULL THEN RAISE EXCEPTION 'Set this placement price before opening it for applications'; END IF;
 IF NOT coalesce(p_is_available,false) AND EXISTS(SELECT 1 FROM public.partner_ad_publications WHERE slot_key=p_slot_key AND is_active IS TRUE) THEN RAISE EXCEPTION 'Deactivate the current ad before closing this position'; END IF;
 INSERT INTO public.partner_ad_slots(slot_key,store_id,slot_type,position,is_available,asking_price) VALUES(p_slot_key,v_store,v_type,v_pos,coalesce(p_is_available,false),p_asking_price) ON CONFLICT(slot_key) DO UPDATE SET is_available=excluded.is_available,asking_price=excluded.asking_price,updated_at=now(); END; $f$;
REVOKE ALL ON FUNCTION public.master_set_partner_ad_slot(text,boolean,numeric) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_set_partner_ad_slot(text,boolean,numeric) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_review_partner_ad_application(p_application_id uuid,p_action text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$ DECLARE v_store uuid; v_slot text; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can review applications'; END IF;
 IF p_action NOT IN ('awaiting_payment','payment_confirmed','approved','rejected') THEN RAISE EXCEPTION 'Invalid review action'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 IF p_action='approved' THEN
  SELECT slot_key INTO v_slot FROM public.partner_ad_applications WHERE id=p_application_id AND store_id=v_store AND status='payment_confirmed' FOR UPDATE;
  IF v_slot IS NULL THEN RAISE EXCEPTION 'Application not found or payment is not confirmed'; END IF;
  PERFORM 1 FROM public.partner_ad_slots WHERE slot_key=v_slot AND store_id=v_store AND is_available IS TRUE AND asking_price IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Selected placement is closed, unpriced, or unavailable'; END IF;
  IF EXISTS(SELECT 1 FROM public.partner_ad_publications WHERE slot_key=v_slot AND is_active IS TRUE) THEN RAISE EXCEPTION 'Selected placement already has an active ad'; END IF;
  INSERT INTO public.partner_ad_publications(application_id,slot_key,is_active) VALUES(p_application_id,v_slot,true);
 END IF;
 UPDATE public.partner_ad_applications SET status=p_action, payment_confirmed_at=CASE WHEN p_action IN ('payment_confirmed','approved') THEN coalesce(payment_confirmed_at,now()) ELSE payment_confirmed_at END,reviewed_at=now()
 WHERE id=p_application_id AND store_id=v_store AND ((p_action='approved' AND status='payment_confirmed') OR (p_action='payment_confirmed' AND status='awaiting_payment') OR (p_action IN ('awaiting_payment','rejected') AND status='pending_review'));
 IF NOT FOUND THEN RAISE EXCEPTION 'Application not found or invalid status transition'; END IF;
END; $f$;
REVOKE ALL ON FUNCTION public.master_review_partner_ad_application(uuid,text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_review_partner_ad_application(uuid,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_deactivate_partner_ad(p_application_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$ BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can deactivate ads'; END IF;
 UPDATE public.partner_ad_publications p SET is_active=false,deactivated_at=now() FROM public.partner_ad_applications a WHERE p.application_id=a.id AND a.id=p_application_id AND a.store_id=(SELECT id FROM public.stores WHERE slug='tio-batata' LIMIT 1) AND p.is_active IS TRUE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active placement not found'; END IF;
END; $f$;
REVOKE ALL ON FUNCTION public.master_deactivate_partner_ad(uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_deactivate_partner_ad(uuid) TO authenticated;
