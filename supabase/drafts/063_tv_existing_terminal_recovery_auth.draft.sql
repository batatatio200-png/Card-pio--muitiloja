-- DRAFT / TEST-LAB ONLY. This patch targets tv_recovery_lab, not public production tables.
-- It is intentionally not registered as an applied migration and must not be deployed.
-- Fixes null-code acceptance and enforces a consistent terminal-before-challenge lock order.
CREATE OR REPLACE FUNCTION tv_recovery_lab.approve_recovery(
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
  c tv_recovery_lab.challenges%rowtype;
  t tv_recovery_lab.terminals%rowtype;
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
BEGIN
  IF v_actor IS NULL
     OR p_challenge_id IS NULL
     OR p_terminal_id IS NULL
     OR p_display_code IS NULL
     OR p_display_code !~ $re$^[0-9]{8}$$re$ THEN
    RETURN false;
  END IF;

  -- Peek without locking so both begin and approve acquire locks in terminal -> challenge order.
  SELECT * INTO c
  FROM tv_recovery_lab.challenges
  WHERE id = p_challenge_id AND terminal_id = p_terminal_id;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  SELECT * INTO t
  FROM tv_recovery_lab.terminals
  WHERE id = c.terminal_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  -- Re-read under lock: begin may have expired/replaced the challenge while terminal lock was pending.
  SELECT * INTO c
  FROM tv_recovery_lab.challenges
  WHERE id = p_challenge_id AND terminal_id = t.id
  FOR UPDATE;
  IF NOT FOUND
     OR c.consumed_at IS NOT NULL
     OR c.expires_at <= v_now
     OR c.failed_attempts >= 5 THEN
    RETURN false;
  END IF;

  IF NOT t.active
     OR t.paired_at IS NULL
     OR t.store_id <> c.store_id
     OR t.verifier_hash IS NOT NULL
     OR c.verifier_hash !~ $re$^[0-9a-f]{64}$$re$ THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM tv_recovery_lab.store_admins a
    WHERE a.store_id = c.store_id
      AND a.user_id = v_actor
      AND a.role IN ($$owner$$, $$admin$$)
  ) THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM tv_recovery_lab.licenses l
    WHERE l.id = t.license_id
      AND l.store_id = t.store_id
      AND l.status = $$active$$
  ) THEN
    RETURN false;
  END IF;

  IF NOT tv_recovery_lab.digest_equal(
    extensions.digest(p_display_code, $$sha256$$),
    c.code_hash
  ) THEN
    UPDATE tv_recovery_lab.challenges
    SET failed_attempts = failed_attempts + 1
    WHERE id = c.id;
    RETURN false;
  END IF;

  -- The only terminal field changed is the verifier. Identity, entitlement and schedule remain intact.
  UPDATE tv_recovery_lab.terminals
  SET verifier_hash = c.verifier_hash
  WHERE id = t.id;

  UPDATE tv_recovery_lab.challenges
  SET consumed_at = v_now
  WHERE id = c.id;

  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION tv_recovery_lab.approve_recovery(uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION tv_recovery_lab.approve_recovery(uuid, uuid, text) TO authenticated;
