-- SYNTHETIC ROLLBACK HARNESS. Run this entire file only on the isolated TV Integration Test project.
-- It includes 064 draft DDL and synthetic-only fixtures in one transaction, ending with ROLLBACK.
-- No production tables, store/admin identities, terminals, licenses, schedules or seats are used.
BEGIN;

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

DO $test$
DECLARE
  v_store uuid := extensions.gen_random_uuid();
  v_other_store uuid := extensions.gen_random_uuid();
  v_admin uuid := extensions.gen_random_uuid();
  v_other_admin uuid := extensions.gen_random_uuid();
  v_terminal uuid := extensions.gen_random_uuid();
  v_other_terminal uuid := extensions.gen_random_uuid();
  v_license uuid := extensions.gen_random_uuid();
  v_other_license uuid := extensions.gen_random_uuid();
  v_challenge uuid;
  v_code text;
  v_expiry timestamptz;
  v_wrong text;
  v_device_secret text := repeat('A', 43);
  v_verifier text := encode(extensions.digest(repeat('A', 43), 'sha256'), 'hex');
  v_old_verifier text := repeat('a', 64);
  v_schedule text;
  v_pair timestamptz := clock_timestamp() - interval '90 days';
  v_terminal_count bigint;
  v_before_failed integer;
  v_i integer;
BEGIN
  INSERT INTO tv_recovery_lab.stores(id, name)
  VALUES (v_store, 'Synthetic idless-recovery store'), (v_other_store, 'Synthetic other store');
  INSERT INTO tv_recovery_lab.licenses(id, store_id, status)
  VALUES (v_license, v_store, 'active'), (v_other_license, v_other_store, 'active');
  INSERT INTO tv_recovery_lab.store_admins(store_id, user_id, role)
  VALUES (v_store, v_admin, 'owner'), (v_other_store, v_other_admin, 'admin');
  INSERT INTO tv_recovery_lab.terminals(
    id, store_id, license_id, name, paired_at, active, verifier_hash, schedule_ref, seat_number
  ) VALUES
    (v_terminal, v_store, v_license, 'Synthetic already-paired TV', v_pair, true,
     v_old_verifier, 'keep-existing-schedule', 7),
    (v_other_terminal, v_other_store, v_other_license, 'Synthetic other-store TV', v_pair, true,
     v_old_verifier, 'other-schedule', 4);

  SELECT count(*) INTO v_terminal_count FROM tv_recovery_lab.terminals;
  -- Crucial bootstrap: request accepts no terminal UUID and creates no terminal/license/seat.
  SELECT challenge_id, display_code, expires_at
  INTO v_challenge, v_code, v_expiry
  FROM tv_recovery_lab.begin_unbound_recovery(
    v_verifier, encode(extensions.digest(v_terminal::text, 'sha256'), 'hex')
  );
  IF v_challenge IS NULL OR v_code !~ '^[0-9]{10}$' OR v_expiry <= clock_timestamp() THEN
    RAISE EXCEPTION 'unbound begin did not issue a short-lived challenge';
  END IF;
  IF (SELECT count(*) FROM tv_recovery_lab.terminals) <> v_terminal_count THEN
    RAISE EXCEPTION 'begin created a terminal or consumed a seat';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.unbound_challenges c
    WHERE c.id = v_challenge AND c.consumed_at IS NULL
      AND c.approved_terminal_id IS NULL AND c.approved_store_id IS NULL
  ) THEN RAISE EXCEPTION 'challenge was bound before an admin selected an existing terminal'; END IF;

  PERFORM set_config('request.jwt.claim.sub', v_other_admin::text, true);
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION 'cross-store admin approved recovery';
  END IF;
  SELECT failed_attempts INTO v_before_failed
  FROM tv_recovery_lab.unbound_challenges WHERE id = v_challenge;
  IF v_before_failed <> 0 THEN RAISE EXCEPTION 'unauthorized admin consumed a code attempt'; END IF;

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_wrong := left(v_code, 9) || CASE WHEN right(v_code, 1) = '0' THEN '1' ELSE '0' END;
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_wrong) THEN
    RAISE EXCEPTION 'incorrect display code was accepted';
  END IF;
  IF NOT tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION 'authorized same-store admin could not recover the selected terminal';
  END IF;
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION 'one-use challenge replay succeeded';
  END IF;

  SELECT verifier_hash, schedule_ref INTO v_old_verifier, v_schedule
  FROM tv_recovery_lab.terminals WHERE id = v_terminal;
  IF v_old_verifier <> v_verifier OR v_schedule <> 'keep-existing-schedule' THEN
    RAISE EXCEPTION 'recovery failed to update verifier or altered schedule';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.terminals t
    WHERE t.id = v_terminal AND t.store_id = v_store AND t.license_id = v_license
      AND t.name = 'Synthetic already-paired TV' AND t.active AND t.paired_at = v_pair
      AND t.seat_number = 7
  ) THEN RAISE EXCEPTION 'terminal identity, pairing or seat changed'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.unbound_challenges c
    WHERE c.id = v_challenge AND c.consumed_at IS NOT NULL
      AND c.approved_terminal_id = v_terminal AND c.approved_store_id = v_store
  ) THEN RAISE EXCEPTION 'challenge approval binding/audit was not recorded'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.check_unbound_recovery_approved(v_challenge, v_device_secret) a
    WHERE a.challenge_id = v_challenge AND a.terminal_id = v_terminal
      AND a.verifier_hash = v_verifier AND a.approved_at IS NOT NULL
  ) THEN RAISE EXCEPTION 'TV secret proof did not retrieve verified existing-terminal approval'; END IF;
  IF EXISTS (
    SELECT 1 FROM tv_recovery_lab.check_unbound_recovery_approved(v_challenge, repeat('B', 43))
  ) THEN RAISE EXCEPTION 'poll without the matching TV secret disclosed terminal identity'; END IF;
  IF (SELECT count(*) FROM tv_recovery_lab.terminals) <> v_terminal_count THEN
    RAISE EXCEPTION 'recovery created another terminal or consumed a seat';
  END IF;

  -- The UUID alone is insufficient: same-store admin still needs the matching one-use code.
  SELECT challenge_id, display_code INTO v_challenge, v_code
  FROM tv_recovery_lab.begin_unbound_recovery(
    v_verifier, encode(extensions.digest((v_terminal::text || '2'), 'sha256'), 'hex')
  );
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, NULL) THEN
    RAISE EXCEPTION 'null code was accepted';
  END IF;
  UPDATE tv_recovery_lab.unbound_challenges
  SET expires_at = clock_timestamp() - interval '1 second'
  WHERE id = v_challenge;
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION 'expired recovery challenge was accepted';
  END IF;

  -- Wrong-code guesses are bounded per challenge and cannot replace credentials.
  SELECT challenge_id, display_code INTO v_challenge, v_code
  FROM tv_recovery_lab.begin_unbound_recovery(
    v_verifier, encode(extensions.digest((v_terminal::text || '3'), 'sha256'), 'hex')
  );
  v_wrong := left(v_code, 9) || CASE WHEN right(v_code, 1) = '0' THEN '1' ELSE '0' END;
  FOR v_i IN 1..5 LOOP
    IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_wrong) THEN
      RAISE EXCEPTION 'wrong code unexpectedly approved';
    END IF;
  END LOOP;
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION 'challenge ignored its five-attempt cap';
  END IF;
  IF (SELECT verifier_hash FROM tv_recovery_lab.terminals WHERE id = v_terminal) <> v_verifier THEN
    RAISE EXCEPTION 'failed recovery changed verifier';
  END IF;

  -- An unpaired terminal, inactive terminal, or terminal with a revoked license cannot recover.
  UPDATE tv_recovery_lab.terminals SET active = false WHERE id = v_other_terminal;
  SELECT challenge_id, display_code INTO v_challenge, v_code
  FROM tv_recovery_lab.begin_unbound_recovery(
    v_verifier, encode(extensions.digest((v_terminal::text || '4'), 'sha256'), 'hex')
  );
  PERFORM set_config('request.jwt.claim.sub', v_other_admin::text, true);
  IF tv_recovery_lab.approve_unbound_recovery(v_challenge, v_other_terminal, v_code) THEN
    RAISE EXCEPTION 'inactive terminal recovery succeeded';
  END IF;
  IF (SELECT count(*) FROM tv_recovery_lab.terminals) <> v_terminal_count THEN
    RAISE EXCEPTION 'negative case created an extra terminal';
  END IF;
END;
$test$;

ROLLBACK;
