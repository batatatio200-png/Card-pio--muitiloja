ALTER TABLE public.store_tv_terminals
  ADD COLUMN IF NOT EXISTS pairing_code_hash text,
  ADD COLUMN IF NOT EXISTS pairing_attempts integer NOT NULL DEFAULT 0;

DO $constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.store_tv_terminals'::regclass AND conname='store_tv_terminals_pairing_code_hash_check') THEN
    ALTER TABLE public.store_tv_terminals ADD CONSTRAINT store_tv_terminals_pairing_code_hash_check CHECK (pairing_code_hash IS NULL OR pairing_code_hash ~ '^[0-9a-f]{64}$');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.store_tv_terminals'::regclass AND conname='store_tv_terminals_pairing_attempts_check') THEN
    ALTER TABLE public.store_tv_terminals ADD CONSTRAINT store_tv_terminals_pairing_attempts_check CHECK (pairing_attempts BETWEEN 0 AND 10);
  END IF;
END;
$constraints$;

CREATE UNIQUE INDEX IF NOT EXISTS store_tv_terminals_pairing_code_hash_key
  ON public.store_tv_terminals(pairing_code_hash) WHERE pairing_code_hash IS NOT NULL;

CREATE OR REPLACE FUNCTION public.create_tv_terminal_pairing_request(p_terminal_name text DEFAULT 'TV / Totem')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_token text; v_code text; v_name text;
BEGIN
  PERFORM pg_advisory_xact_lock(407249102813::bigint);
  v_name := left(coalesce(nullif(trim(p_terminal_name), ''), 'TV / Totem'), 80);
  DELETE FROM public.store_tv_terminals WHERE store_id IS NULL AND paired_at IS NULL;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_code := lpad(mod(
    pg_catalog.get_byte(pg_catalog.decode(substr(v_token, 1, 8), 'hex'), 0)::bigint * 16777216 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_token, 1, 8), 'hex'), 1)::bigint * 65536 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_token, 1, 8), 'hex'), 2)::bigint * 256 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_token, 1, 8), 'hex'), 3)::bigint,
    100000000
  )::text, 8, '0');
  INSERT INTO public.store_tv_terminals(store_id, terminal_name, pairing_token_hash, pairing_code_hash, pairing_attempts, pairing_expires_at, paired_at, is_active, updated_at)
  VALUES(NULL, v_name, encode(extensions.digest(v_token, 'sha256'), 'hex'), encode(extensions.digest(v_code, 'sha256'), 'hex'), 0, now() + interval '5 minutes', NULL, true, now())
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('terminal_id', v_id, 'token', v_token, 'code', v_code, 'expires_at', now() + interval '5 minutes');
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing(p_token text, p_store_id uuid, p_terminal_name text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_name text; v_slug text; v_license uuid; v_token_hash text; v_code_hash text; v_attempts integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Entre com uma conta administradora da loja para parear a TV.';
  END IF;
  IF p_token IS NULL OR NOT (p_token ~ '^[0-9a-f]{64}$' OR p_token ~ '^[0-9]{8}$') THEN
    RAISE EXCEPTION 'Informe o código de 8 dígitos ou leia o QR de pareamento.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN
    RAISE EXCEPTION 'Esta loja ainda não está aprovada e publicada.';
  END IF;
  v_token_hash := CASE WHEN p_token ~ '^[0-9a-f]{64}$' THEN encode(extensions.digest(p_token, 'sha256'), 'hex') END;
  v_code_hash := CASE WHEN p_token ~ '^[0-9]{8}$' THEN encode(extensions.digest(p_token, 'sha256'), 'hex') END;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_store_id::text, 815927));
  SELECT id INTO v_license FROM public.store_tv_licenses
  WHERE store_id=p_store_id AND status='active'
    AND NOT EXISTS (SELECT 1 FROM public.store_tv_terminals t WHERE t.license_id=store_tv_licenses.id AND t.paired_at IS NOT NULL AND t.is_active=true)
  ORDER BY CASE license_kind WHEN 'base' THEN 0 ELSE 1 END, created_at, id LIMIT 1 FOR UPDATE;
  IF v_license IS NULL THEN RAISE EXCEPTION 'Não há uma licença de TV livre para esta loja.'; END IF;
  UPDATE public.store_tv_terminals t
  SET store_id=p_store_id, license_id=v_license,
      terminal_name=left(coalesce(nullif(trim(p_terminal_name), ''), t.terminal_name), 80),
      pairing_token_hash=NULL, pairing_code_hash=NULL, pairing_attempts=0,
      pairing_expires_at=NULL, paired_at=now(), last_seen_at=now(), updated_at=now()
  WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true
    AND t.pairing_expires_at>now() AND t.pairing_attempts<10
    AND ((v_token_hash IS NOT NULL AND t.pairing_token_hash=v_token_hash)
      OR (v_code_hash IS NOT NULL AND t.pairing_code_hash=v_code_hash))
  RETURNING t.id, t.terminal_name INTO v_id, v_name;
  IF v_id IS NULL THEN
    IF v_code_hash IS NOT NULL THEN
      UPDATE public.store_tv_terminals t
      SET pairing_attempts=least(t.pairing_attempts+1, 10),
          is_active=CASE WHEN t.pairing_attempts+1>=10 THEN false ELSE t.is_active END,
          pairing_token_hash=CASE WHEN t.pairing_attempts+1>=10 THEN NULL ELSE t.pairing_token_hash END,
          pairing_code_hash=CASE WHEN t.pairing_attempts+1>=10 THEN NULL ELSE t.pairing_code_hash END,
          pairing_expires_at=CASE WHEN t.pairing_attempts+1>=10 THEN NULL ELSE t.pairing_expires_at END,
          updated_at=now()
      WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.pairing_expires_at>now() AND t.pairing_attempts<10;
    END IF;
    RETURN jsonb_build_object('error', 'Código ou QR inválido, expirado ou já utilizado. Gere um novo na TV.');
  END IF;
  SELECT slug INTO v_slug FROM public.stores WHERE id=p_store_id;
  RETURN jsonb_build_object('terminal_id', v_id, 'store_slug', v_slug, 'terminal_name', v_name, 'license_id', v_license);
END;
$function$;

REVOKE ALL ON FUNCTION public.create_tv_terminal_pairing_request(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_tv_terminal_pairing_request(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text, uuid, text) TO authenticated;
