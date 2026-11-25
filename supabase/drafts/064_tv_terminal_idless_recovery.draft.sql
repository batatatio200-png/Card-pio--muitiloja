-- DRAFT / ISOLATED TEST-LAB ONLY. This extends tv_recovery_lab, never production public tables.
-- A TV that lost local preferences cannot provide its old terminal UUID. This creates an
-- unbound, short-lived challenge; only an authenticated same-store admin can bind it to
-- an explicitly selected existing terminal. The UUID is a selector, never a credential.
-- Do not apply/deploy until endpoint, admin UI and Android Keystore flow are reviewed.

CREATE TABLE IF NOT EXISTS tv_recovery_lab.unbound_challenges (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  verifier_hash text NOT NULL CHECK (verifier_hash ~ '^[0-9a-f]{64}$'),
  code_hash bytea NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 5),
  approved_store_id uuid,
  approved_terminal_id uuid
);
CREATE UNIQUE INDEX IF NOT EXISTS unbound_challenges_live_code_hash_uq
  ON tv_recovery_lab.unbound_challenges(code_hash) WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS tv_recovery_lab.unbound_begin_limits (
  rate_key text PRIMARY KEY CHECK (rate_key ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz NOT NULL,
  requests integer NOT NULL CHECK (requests >= 0)
);
CREATE TABLE IF NOT EXISTS tv_recovery_lab.unbound_approval_limits (
  user_id uuid PRIMARY KEY,
  window_started_at timestamptz NOT NULL,
  attempts integer NOT NULL CHECK (attempts >= 0)
);

CREATE OR REPLACE FUNCTION tv_recovery_lab.begin_unbound_recovery(
  p_verifier_hash text,
  p_rate_key text
)
RETURNS TABLE(challenge_id uuid, display_code text, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, tv_recovery_lab, extensions
AS $function$
DECLARE
  v_now timestamptz := clock_timestamp();
  v_count integer;
  v_code text;
  v_code_hash bytea;
  v_id uuid;
  v_try integer;
  v_digit integer;
BEGIN
  IF p_verifier_hash IS NULL OR p_verifier_hash !~ '^[0-9a-f]{64}$'
     OR p_rate_key IS NULL OR p_rate_key !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invalid recovery request.';
  END IF;

  -- Only the fixed-origin server endpoint may call this function; rate_key is a server hash
  -- of the client network identity, never an untrusted request field.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_rate_key, 815927));
  INSERT INTO tv_recovery_lab.unbound_begin_limits(rate_key, window_started_at, requests)
  VALUES (p_rate_key, v_now, 1)
  ON CONFLICT (rate_key) DO UPDATE SET
    window_started_at = CASE
      WHEN tv_recovery_lab.unbound_begin_limits.window_started_at <= v_now - interval '10 minutes'
      THEN v_now ELSE tv_recovery_lab.unbound_begin_limits.window_started_at END,
    requests = CASE
      WHEN tv_recovery_lab.unbound_begin_limits.window_started_at <= v_now - interval '10 minutes'
      THEN 1 ELSE least(tv_recovery_lab.unbound_begin_limits.requests + 1, 11) END
  RETURNING requests INTO v_count;
  IF v_count > 10 THEN RAISE EXCEPTION 'Recovery request rate limit exceeded.'; END IF;

  -- Serialize code allocation to avoid even a theoretical collision among live display codes.
  PERFORM pg_advisory_xact_lock(407249102813::bigint);
  DELETE FROM tv_recovery_lab.unbound_challenges
  WHERE consumed_at IS NULL AND expires_at <= v_now;

  FOR v_try IN 1..20 LOOP
    v_code := '';
    FOR v_digit IN 1..10 LOOP
      v_code := v_code || (get_byte(extensions.gen_random_bytes(1), 0) % 10)::text;
    END LOOP;
    v_code_hash := extensions.digest(v_code, 'sha256');
    EXIT WHEN NOT EXISTS (
      SELECT 1 FROM tv_recovery_lab.unbound_challenges c
      WHERE c.code_hash = v_code_hash AND c.consumed_at IS NULL
    );
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM tv_recovery_lab.unbound_challenges c
    WHERE c.code_hash = v_code_hash AND c.consumed_at IS NULL
  ) THEN RAISE EXCEPTION 'Could not allocate recovery challenge.'; END IF;

  INSERT INTO tv_recovery_lab.unbound_challenges(verifier_hash, code_hash, created_at, expires_at)
  VALUES (p_verifier_hash, v_code_hash, v_now, v_now + interval '5 minutes')
  RETURNING id INTO v_id;

  RETURN QUERY SELECT v_id, v_code, v_now + interval '5 minutes';
END;
$function$;
REVOKE ALL ON FUNCTION tv_recovery_lab.begin_unbound_recovery(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION tv_recovery_lab.begin_unbound_recovery(text, text) TO service_role;

CREATE OR REPLACE FUNCTION tv_recovery_lab.approve_unbound_recovery(
  p_challenge_id uuid,
  p_terminal_id uuid,
  p_display_code text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, tv_recovery_lab, extensions
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_terminal tv_recovery_lab.terminals%rowtype;
  v_challenge tv_recovery_lab.unbound_challenges%rowtype;
  v_count integer;
BEGIN
  IF v_actor IS NULL OR p_challenge_id IS NULL OR p_terminal_id IS NULL
     OR p_display_code IS NULL OR p_display_code !~ '^[0-9]{10}$' THEN
    RETURN false;
  END IF;

  -- Terminal-first locking is consistent across approval paths. An ID selects a row only;
  -- authorization and the physical code are still required.
  SELECT * INTO v_terminal FROM tv_recovery_lab.terminals
  WHERE id = p_terminal_id FOR UPDATE;
  IF NOT FOUND OR NOT v_terminal.active OR v_terminal.paired_at IS NULL THEN RETURN false; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.store_admins a
    WHERE a.store_id = v_terminal.store_id AND a.user_id = v_actor
      AND a.role IN ('owner', 'admin')
  ) THEN RETURN false; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.licenses l
    WHERE l.id = v_terminal.license_id AND l.store_id = v_terminal.store_id
      AND l.status = 'active'
  ) THEN RETURN false; END IF;

  INSERT INTO tv_recovery_lab.unbound_approval_limits(user_id, window_started_at, attempts)
  VALUES (v_actor, v_now, 1)
  ON CONFLICT (user_id) DO UPDATE SET
    window_started_at = CASE
      WHEN tv_recovery_lab.unbound_approval_limits.window_started_at <= v_now - interval '10 minutes'
      THEN v_now ELSE tv_recovery_lab.unbound_approval_limits.window_started_at END,
    attempts = CASE
      WHEN tv_recovery_lab.unbound_approval_limits.window_started_at <= v_now - interval '10 minutes'
      THEN 1 ELSE least(tv_recovery_lab.unbound_approval_limits.attempts + 1, 21) END
  RETURNING attempts INTO v_count;
  IF v_count > 20 THEN RETURN false; END IF;

  SELECT * INTO v_challenge FROM tv_recovery_lab.unbound_challenges
  WHERE id = p_challenge_id FOR UPDATE;
  IF NOT FOUND OR v_challenge.consumed_at IS NOT NULL OR v_challenge.expires_at <= v_now
     OR v_challenge.failed_attempts >= 5 THEN RETURN false; END IF;

  IF NOT tv_recovery_lab.digest_equal(
    v_challenge.code_hash,
    extensions.digest(p_display_code, 'sha256')
  ) THEN
    UPDATE tv_recovery_lab.unbound_challenges
    SET failed_attempts = failed_attempts + 1
    WHERE id = v_challenge.id;
    RETURN false;
  END IF;

  -- In-place credential recovery: change only verifier_hash on the already-paired terminal.
  -- No terminal/license/seat/schedule identity or active/paired fields are reassigned.
  UPDATE tv_recovery_lab.terminals
  SET verifier_hash = v_challenge.verifier_hash
  WHERE id = v_terminal.id;

  UPDATE tv_recovery_lab.unbound_challenges
  SET consumed_at = v_now,
      approved_store_id = v_terminal.store_id,
      approved_terminal_id = v_terminal.id
  WHERE id = v_challenge.id;

  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION tv_recovery_lab.approve_unbound_recovery(uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION tv_recovery_lab.approve_unbound_recovery(uuid, uuid, text) TO authenticated;

-- The TV proves possession after approval. The caller must send the encoded secret only in a
-- fixed-origin HTTPS request body; this service-role-only function reveals no terminal ID without it.
CREATE OR REPLACE FUNCTION tv_recovery_lab.check_unbound_recovery_approved(
  p_challenge_id uuid,
  p_device_secret text
)
RETURNS TABLE(challenge_id uuid, terminal_id uuid, verifier_hash text, expires_at timestamptz, approved_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, tv_recovery_lab, extensions
AS $function$
DECLARE
  c tv_recovery_lab.unbound_challenges%rowtype;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF p_challenge_id IS NULL OR p_device_secret IS NULL
     OR p_device_secret !~ '^[A-Za-z0-9_-]{43}$' THEN RETURN; END IF;

  SELECT * INTO c FROM tv_recovery_lab.unbound_challenges WHERE id = p_challenge_id;
  IF NOT FOUND OR c.consumed_at IS NULL OR c.expires_at <= v_now
     OR c.approved_store_id IS NULL OR c.approved_terminal_id IS NULL THEN RETURN; END IF;

  IF NOT tv_recovery_lab.digest_equal(
    decode(c.verifier_hash, 'hex'),
    extensions.digest(p_device_secret, 'sha256')
  ) THEN RETURN; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.terminals t
    JOIN tv_recovery_lab.licenses l ON l.id = t.license_id AND l.store_id = t.store_id
    WHERE t.id = c.approved_terminal_id AND t.store_id = c.approved_store_id
      AND t.active AND t.paired_at IS NOT NULL AND l.status = 'active'
  ) THEN RETURN; END IF;

  RETURN QUERY SELECT c.id, c.approved_terminal_id, c.verifier_hash, c.expires_at, c.consumed_at;
END;
$function$;
REVOKE ALL ON FUNCTION tv_recovery_lab.check_unbound_recovery_approved(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION tv_recovery_lab.check_unbound_recovery_approved(uuid, text) TO service_role;
