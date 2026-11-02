-- DRAFT ONLY: do not apply. Backward-compatible device-authentication transition.
-- Existing terminal UUID RPCs remain for legacy paired TVs; new secure clients must use Edge endpoints.
ALTER TABLE public.store_tv_terminals
  ADD COLUMN IF NOT EXISTS device_verifier_hash text;

CREATE TABLE IF NOT EXISTS public.tv_device_auth_limits (
  rate_key text PRIMARY KEY,
  window_started_at timestamptz NOT NULL,
  request_count integer NOT NULL DEFAULT 0,
  CHECK (request_count BETWEEN 0 AND 101)
);
ALTER TABLE public.tv_device_auth_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tv_device_auth_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.tv_device_auth_rate_limit(p_rate_key text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_count integer; v_now timestamptz := now();
BEGIN
 IF p_rate_key IS NULL OR p_rate_key !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_rate_key, 99281));
 INSERT INTO public.tv_device_auth_limits(rate_key,window_started_at,request_count) VALUES(p_rate_key,v_now,1)
 ON CONFLICT(rate_key) DO UPDATE SET
   window_started_at=CASE WHEN public.tv_device_auth_limits.window_started_at<=v_now-interval '1 minute' THEN v_now ELSE public.tv_device_auth_limits.window_started_at END,
   request_count=CASE WHEN public.tv_device_auth_limits.window_started_at<=v_now-interval '1 minute' THEN 1 ELSE least(public.tv_device_auth_limits.request_count+1,101) END
 RETURNING request_count INTO v_count;
 RETURN v_count<=30;
END;
$function$;
REVOKE ALL ON FUNCTION public.tv_device_auth_rate_limit(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tv_device_auth_rate_limit(text) TO service_role;

CREATE TABLE IF NOT EXISTS public.tv_pairing_request_limits (
  rate_key text PRIMARY KEY,
  window_started_at timestamptz NOT NULL,
  request_count integer NOT NULL DEFAULT 0,
  CHECK (request_count BETWEEN 0 AND 20)
);
ALTER TABLE public.tv_pairing_request_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tv_pairing_request_limits FROM PUBLIC, anon, authenticated;

-- Keeps the established pairing authorization/token flow, but avoids replacing the
-- old RPC signature. Verifier is SHA-256(secret), never the device secret itself.
CREATE OR REPLACE FUNCTION public.create_tv_terminal_pairing_request_secure(
  p_terminal_name text, p_device_verifier_hash text, p_rate_key text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_token text; v_name text; v_now timestamptz := now(); v_count integer;
BEGIN
  IF p_device_verifier_hash IS NULL OR p_device_verifier_hash !~ '^[0-9a-f]{64}$'
     OR p_rate_key IS NULL OR p_rate_key !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invalid secure pairing request.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_rate_key, 887201));
  INSERT INTO public.tv_pairing_request_limits(rate_key, window_started_at, request_count)
  VALUES (p_rate_key, v_now, 1)
  ON CONFLICT(rate_key) DO UPDATE SET
    window_started_at = CASE WHEN public.tv_pairing_request_limits.window_started_at <= v_now - interval '10 minutes' THEN v_now ELSE public.tv_pairing_request_limits.window_started_at END,
    request_count = CASE WHEN public.tv_pairing_request_limits.window_started_at <= v_now - interval '10 minutes' THEN 1 ELSE least(public.tv_pairing_request_limits.request_count + 1, 21) END
  RETURNING request_count INTO v_count;
  IF v_count > 10 THEN RAISE EXCEPTION 'Pairing request rate limit exceeded.'; END IF;
  PERFORM pg_advisory_xact_lock(407249102813::bigint);
  -- Only expired *pending* rows are cleaned; never delete unpaired non-expired rows.
  DELETE FROM public.store_tv_terminals
   WHERE store_id IS NULL AND paired_at IS NULL AND pairing_expires_at <= v_now;
  v_name := left(coalesce(nullif(trim(p_terminal_name), ''), 'TV / Totem'), 80);
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.store_tv_terminals(store_id, terminal_name, pairing_token_hash, pairing_expires_at, paired_at, is_active, updated_at, device_verifier_hash)
  VALUES (NULL, v_name, encode(extensions.digest(v_token, 'sha256'), 'hex'), v_now + interval '5 minutes', NULL, true, v_now, p_device_verifier_hash)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('terminal_id', v_id, 'token', v_token, 'expires_at', v_now + interval '5 minutes');
END;
$function$;
REVOKE ALL ON FUNCTION public.create_tv_terminal_pairing_request_secure(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_tv_terminal_pairing_request_secure(text,text,text) TO service_role;

-- New signature consumes the same one-use 5 minute authorization, with verifier bound at pairing.
-- Existing complete_store_tv_terminal_pairing(text,uuid,text) remains untouched for legacy devices.
CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing_secure(
  p_pairing_token text, p_store_id uuid, p_terminal_name text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_name text; v_slug text; v_license uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Store administrator required.'; END IF;
 IF p_pairing_token IS NULL OR length(p_pairing_token)<>64 OR p_pairing_token !~ '^[0-9a-f]{64}$'
   THEN RAISE EXCEPTION 'Invalid pairing data.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'Store unavailable.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_store_id::text,815927));
 SELECT id INTO v_license FROM public.store_tv_licenses WHERE store_id=p_store_id AND status='active'
   AND NOT EXISTS(SELECT 1 FROM public.store_tv_terminals t WHERE t.license_id=store_tv_licenses.id AND t.paired_at IS NOT NULL AND t.is_active=true)
   ORDER BY CASE license_kind WHEN 'base' THEN 0 ELSE 1 END,created_at,id LIMIT 1 FOR UPDATE;
 IF v_license IS NULL THEN RAISE EXCEPTION 'No active TV seat.'; END IF;
 UPDATE public.store_tv_terminals t SET store_id=p_store_id,license_id=v_license,
   terminal_name=left(coalesce(nullif(trim(p_terminal_name),''),t.terminal_name),80),
   pairing_token_hash=NULL,pairing_code_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.device_verifier_hash IS NOT NULL
   AND t.pairing_token_hash=encode(extensions.digest(p_pairing_token,'sha256'),'hex') AND t.pairing_expires_at>now()
 RETURNING t.id,t.terminal_name INTO v_id,v_name;
 IF v_id IS NULL THEN RAISE EXCEPTION 'Pairing authorization expired or already used.'; END IF;
 SELECT slug INTO v_slug FROM public.stores WHERE id=p_store_id;
 RETURN jsonb_build_object('terminal_id',v_id,'store_slug',v_slug,'terminal_name',v_name);
END;
$function$;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing_secure(text,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing_secure(text,uuid,text) TO authenticated;

-- Called only by trusted Edge Functions using service_role. No public UUID-only auth.
CREATE OR REPLACE FUNCTION public.tv_device_authenticate(p_terminal_id uuid, p_verifier_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_store_id uuid; v_slug text; v_license uuid;
BEGIN
 IF p_verifier_hash IS NULL OR p_verifier_hash !~ '^[0-9a-f]{64}$' THEN RETURN NULL; END IF;
 SELECT t.store_id, s.slug, t.license_id INTO v_store_id, v_slug, v_license
 FROM public.store_tv_terminals t JOIN public.stores s ON s.id=t.store_id
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
   AND t.device_verifier_hash=p_verifier_hash AND s.is_published=true AND s.approval_status='approved'
   AND EXISTS (SELECT 1 FROM public.store_tv_licenses l WHERE l.id=t.license_id AND l.store_id=t.store_id AND l.status='active');
 IF v_store_id IS NULL THEN RETURN NULL; END IF;
 UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
 RETURN jsonb_build_object('terminal_id',p_terminal_id,'store_id',v_store_id,'store_slug',v_slug);
END;
$function$;

-- Rechecks active terminal, approval and entitlement on every content request.
-- Minimal allowlist intentionally excludes orders, customer data, private layouts,
-- license identifiers and arbitrary URLs; legacy endpoints remain unchanged.
CREATE OR REPLACE FUNCTION public.tv_device_minimal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v jsonb;
BEGIN
 SELECT jsonb_build_object(
   'store', jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug,'logo_url',s.logo_path,'promo_text',s.promo_text),
   'cards', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind',c.kind,'title',c.title,'description',c.description,'image_url',c.image_path,'display_seconds',c.display_seconds) ORDER BY c.sort_order)
     FROM public.storefront_cards c WHERE c.store_id=s.id AND c.is_active=true AND c.kind IN ('promotion','partnership')), '[]'::jsonb)
 ) INTO v
 FROM public.store_tv_terminals t JOIN public.stores s ON s.id=t.store_id
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
   AND s.is_published=true AND s.approval_status='approved'
   AND EXISTS (SELECT 1 FROM public.store_tv_licenses l WHERE l.id=t.license_id AND l.store_id=t.store_id AND l.status='active');
 IF v IS NOT NULL THEN UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id; END IF;
 RETURN v;
END;
$function$;
REVOKE ALL ON FUNCTION public.tv_device_authenticate(uuid,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tv_device_minimal_content(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tv_device_authenticate(uuid,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.tv_device_minimal_content(uuid) TO service_role;
