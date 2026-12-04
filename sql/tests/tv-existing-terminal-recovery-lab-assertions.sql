DO $$
DECLARE
  v_ch uuid; v_exp timestamptz; v_code text;
  v_hash text := repeat('a',64); v_before tv_recovery_lab.terminals%rowtype; v_after tv_recovery_lab.terminals%rowtype;
  v_ok boolean; v_other_code text := '00000000';
BEGIN
  DELETE FROM tv_recovery_lab.challenges WHERE terminal_id='40000000-0000-0000-0000-000000000001';
  UPDATE tv_recovery_lab.terminals SET verifier_hash=NULL WHERE id='40000000-0000-0000-0000-000000000001';
  DELETE FROM tv_recovery_lab.begin_limits WHERE terminal_id='40000000-0000-0000-0000-000000000001';
  -- All rows are fictional, reserved fixture IDs in the isolated project only.
  SELECT * INTO v_before FROM tv_recovery_lab.terminals WHERE id='40000000-0000-0000-0000-000000000001';
  IF v_before.id IS NULL THEN RAISE EXCEPTION 'missing fixture'; END IF;
  -- Wrong code must fail and be counted; editor and other-store admin cannot approve.
  SELECT challenge_id,display_code,expires_at INTO v_ch,v_code,v_exp FROM tv_recovery_lab.begin_recovery(v_before.id,v_hash);
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',true);
  IF tv_recovery_lab.approve_recovery(v_ch,v_before.id,v_code) THEN RAISE EXCEPTION 'editor unexpectedly approved'; END IF;
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',true);
  IF tv_recovery_lab.approve_recovery(v_ch,v_before.id,v_code) THEN RAISE EXCEPTION 'cross-store admin unexpectedly approved'; END IF;
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',true);
  IF tv_recovery_lab.approve_recovery(v_ch,v_before.id,v_other_code) THEN RAISE EXCEPTION 'wrong code unexpectedly approved'; END IF;
  IF (SELECT failed_attempts FROM tv_recovery_lab.challenges WHERE id=v_ch) <> 1 THEN RAISE EXCEPTION 'wrong-code attempt not accounted'; END IF;
  IF NOT tv_recovery_lab.approve_recovery(v_ch,v_before.id,v_code) THEN RAISE EXCEPTION 'positive approval failed'; END IF;
  IF tv_recovery_lab.approve_recovery(v_ch,v_before.id,v_code) THEN RAISE EXCEPTION 'replay unexpectedly approved'; END IF;
  SELECT * INTO v_after FROM tv_recovery_lab.terminals WHERE id=v_before.id;
  IF v_after.store_id<>v_before.store_id OR v_after.license_id<>v_before.license_id OR v_after.name<>v_before.name OR v_after.paired_at<>v_before.paired_at OR v_after.active<>v_before.active OR v_after.schedule_ref<>v_before.schedule_ref OR v_after.seat_number<>v_before.seat_number OR v_after.verifier_hash<>v_hash THEN RAISE EXCEPTION 'terminal identity/schedule/license invariant failed'; END IF;
  -- No second enrollment: once verifier is enrolled, new begin is denied.
  BEGIN PERFORM * FROM tv_recovery_lab.begin_recovery(v_before.id,repeat('b',64)); RAISE EXCEPTION 'second begin unexpectedly succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- Expiry, failed license, inactive terminal and inconsistent store/license rows are denied.
  INSERT INTO tv_recovery_lab.terminals VALUES ('40000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','expired fixture','2026-01-01Z',true,null,'schedule-exp',1) ON CONFLICT DO NOTHING;
  INSERT INTO tv_recovery_lab.challenges(id,terminal_id,store_id,code_hash,verifier_hash,expires_at)
  VALUES ('50000000-0000-0000-0000-000000000005','40000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001',digest(v_code,'sha256'),repeat('c',64),clock_timestamp()-interval '1 second') ON CONFLICT DO NOTHING;
  IF tv_recovery_lab.approve_recovery('50000000-0000-0000-0000-000000000005','40000000-0000-0000-0000-000000000005',v_code) THEN RAISE EXCEPTION 'expired challenge approved'; END IF;
  BEGIN PERFORM * FROM tv_recovery_lab.begin_recovery('40000000-0000-0000-0000-000000000004',repeat('d',64)); RAISE EXCEPTION 'revoked-license begin unexpectedly succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM * FROM tv_recovery_lab.begin_recovery('40000000-0000-0000-0000-000000000003',repeat('e',64)); RAISE EXCEPTION 'cross-store license begin unexpectedly succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- Demonstrate transaction rollback leaves no verifier/challenge after forced failure.
  BEGIN
    UPDATE tv_recovery_lab.terminals SET verifier_hash=repeat('f',64) WHERE id='40000000-0000-0000-0000-000000000005';
    RAISE EXCEPTION 'forced rollback';
  EXCEPTION WHEN OTHERS THEN NULL; END;
  IF (SELECT verifier_hash FROM tv_recovery_lab.terminals WHERE id='40000000-0000-0000-0000-000000000005') IS NOT NULL THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $$;
SELECT 'all assertions passed; synthetic fixture only' AS result;
