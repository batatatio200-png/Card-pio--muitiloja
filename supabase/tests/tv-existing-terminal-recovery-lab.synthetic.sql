-- Synthetic-only regression test. Run together with tv-recovery-hardening.draft.sql inside a transaction;
-- the test ends with ROLLBACK so no lab rows or function changes persist.
BEGIN;

DO $test$
DECLARE
  v_store uuid := gen_random_uuid();
  v_other_store uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_other_admin uuid := gen_random_uuid();
  v_terminal uuid := gen_random_uuid();
  v_license uuid := gen_random_uuid();
  v_challenge uuid;
  v_code text;
  v_expires timestamptz;
  v_wrong_code text;
  v_original_pair timestamp with time zone := clock_timestamp() - interval '90 days';
  v_verifier text := repeat($x$a$x$, 64);
  v_seen text;
  v_before integer;
  v_i integer;
BEGIN
  INSERT INTO tv_recovery_lab.stores(id, name) VALUES (v_store, $$Synthetic recovery test store$$);
  INSERT INTO tv_recovery_lab.stores(id, name) VALUES (v_other_store, $$Synthetic wrong-store test$$);
  INSERT INTO tv_recovery_lab.licenses(id, store_id, status) VALUES (v_license, v_store, $$active$$);
  INSERT INTO tv_recovery_lab.store_admins(store_id, user_id, role)
    VALUES (v_store, v_admin, $$owner$$), (v_other_store, v_other_admin, $$admin$$);
  INSERT INTO tv_recovery_lab.terminals(
    id, store_id, license_id, name, paired_at, active, verifier_hash, schedule_ref, seat_number
  ) VALUES (
    v_terminal, v_store, v_license, $$synthetic existing terminal$$, v_original_pair,
    true, NULL, $$synthetic-schedule-keep$$, 7
  );

  SELECT challenge_id, display_code, expires_at
  INTO v_challenge, v_code, v_expires
  FROM tv_recovery_lab.begin_recovery(v_terminal, v_verifier);
  IF v_challenge IS NULL OR v_code !~ $re$^[0-9]{8}$$re$ OR v_expires <= clock_timestamp() THEN
    RAISE EXCEPTION USING MESSAGE = $$begin must issue a live synthetic challenge$$;
  END IF;

  -- An authenticated admin from another store cannot approve this exact terminal.
  PERFORM set_config($$request.jwt.claim.sub$$, v_other_admin::text, true);
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$cross-store admin was accepted$$;
  END IF;
  SELECT failed_attempts INTO v_before FROM tv_recovery_lab.challenges WHERE id = v_challenge;
  IF v_before <> 0 THEN
    RAISE EXCEPTION USING MESSAGE = $$unauthorized admin must not consume code attempts$$;
  END IF;

  -- Null and malformed codes must fail closed; five incorrect guesses lock this challenge.
  PERFORM set_config($$request.jwt.claim.sub$$, v_admin::text, true);
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, NULL) THEN
    RAISE EXCEPTION USING MESSAGE = $$null display code was accepted$$;
  END IF;
  v_wrong_code := left(v_code, 7) || CASE WHEN right(v_code, 1) = $$0$$ THEN $$1$$ ELSE $$0$$ END;
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_wrong_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$incorrect display code was accepted$$;
  END IF;
  IF tv_recovery_lab.approve_recovery(v_challenge, gen_random_uuid(), v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$challenge was accepted for a different terminal id$$;
  END IF;
  IF NOT tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$valid same-store approval failed$$;
  END IF;

  -- Successful approval consumes the challenge once and changes only the verifier.
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$replayed approval was accepted$$;
  END IF;
  SELECT verifier_hash, schedule_ref INTO v_seen, v_wrong_code
  FROM tv_recovery_lab.terminals WHERE id = v_terminal;
  IF v_seen <> v_verifier OR v_wrong_code <> $$synthetic-schedule-keep$$ THEN
    RAISE EXCEPTION USING MESSAGE = $$verifier write or schedule preservation failed$$;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.terminals t
    WHERE t.id = v_terminal AND t.store_id = v_store AND t.license_id = v_license
      AND t.active AND t.paired_at = v_original_pair AND t.seat_number = 7
  ) THEN
    RAISE EXCEPTION USING MESSAGE = $$terminal identity, license, active state or seat changed$$;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM tv_recovery_lab.challenges c
    WHERE c.id = v_challenge AND c.terminal_id = v_terminal
      AND c.store_id = v_store AND c.consumed_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION USING MESSAGE = $$successful challenge was not consumed$$;
  END IF;

  -- A second terminal fixture proves expiry and bounded attempts fail closed too.
  v_terminal := gen_random_uuid();
  v_license := gen_random_uuid();
  INSERT INTO tv_recovery_lab.licenses(id, store_id, status) VALUES (v_license, v_store, $$active$$);
  INSERT INTO tv_recovery_lab.terminals(
    id, store_id, license_id, name, paired_at, active, verifier_hash, schedule_ref, seat_number
  ) VALUES (
    v_terminal, v_store, v_license, $$synthetic expired terminal$$, v_original_pair,
    true, NULL, $$synthetic-schedule-expired$$, 8
  );
  SELECT challenge_id, display_code INTO v_challenge, v_code
  FROM tv_recovery_lab.begin_recovery(v_terminal, v_verifier);
  UPDATE tv_recovery_lab.challenges
    SET expires_at = clock_timestamp() - interval '1 second'
    WHERE id = v_challenge;
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$expired challenge was accepted$$;
  END IF;

  v_terminal := gen_random_uuid();
  v_license := gen_random_uuid();
  INSERT INTO tv_recovery_lab.licenses(id, store_id, status) VALUES (v_license, v_store, $$active$$);
  INSERT INTO tv_recovery_lab.terminals(
    id, store_id, license_id, name, paired_at, active, verifier_hash, schedule_ref, seat_number
  ) VALUES (
    v_terminal, v_store, v_license, $$synthetic attempt-cap terminal$$, v_original_pair,
    true, NULL, $$synthetic-schedule-attempt-cap$$, 9
  );
  SELECT challenge_id, display_code INTO v_challenge, v_code
  FROM tv_recovery_lab.begin_recovery(v_terminal, v_verifier);
  v_wrong_code := left(v_code, 7) || CASE WHEN right(v_code, 1) = $$0$$ THEN $$1$$ ELSE $$0$$ END;
  FOR v_i IN 1..5 LOOP
    IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_wrong_code) THEN
      RAISE EXCEPTION USING MESSAGE = $$incorrect code unexpectedly approved$$;
    END IF;
  END LOOP;
  IF tv_recovery_lab.approve_recovery(v_challenge, v_terminal, v_code) THEN
    RAISE EXCEPTION USING MESSAGE = $$challenge ignored its five-attempt cap$$;
  END IF;
  IF EXISTS (SELECT 1 FROM tv_recovery_lab.terminals WHERE id = v_terminal AND verifier_hash IS NOT NULL) THEN
    RAISE EXCEPTION USING MESSAGE = $$failed recovery altered the existing terminal$$;
  END IF;
END;
$test$;

ROLLBACK;
