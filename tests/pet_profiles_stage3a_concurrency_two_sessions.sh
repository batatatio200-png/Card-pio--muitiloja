#!/usr/bin/env bash
# REAL two-session concurrency test for the pet appointment booking lock.
# TEST ONLY. Requires psql and TEST_DATABASE_URL pointing to project ejsiymcevzdxeefptvmq.
# The DB password belongs in PGPASSWORD / a secure credential, never in this file.
set -Eeuo pipefail
: "${TEST_DATABASE_URL:?Set TEST_DATABASE_URL to the TEST project PostgreSQL connection URI}"
: "${PGPASSWORD:?Set PGPASSWORD to the TEST database password}"
REF='ejsiymcevzdxeefptvmq'
if [[ "$TEST_DATABASE_URL" != *"$REF"* ]]; then echo 'REFUSED: connection URI does not identify the approved TEST project.' >&2; exit 2; fi
command -v psql >/dev/null || { echo 'psql is required'; exit 2; }
psqlx(){ psql "$TEST_DATABASE_URL" -X -v ON_ERROR_STOP=1 "$@"; }
STORE='98400000-0000-0000-0000-000000000011'
OWNER='98400000-0000-0000-0000-000000000001'
RES='98400000-0000-0000-0000-000000000061'
SAME='98400000-0000-0000-0000-000000000051'
LONG='98400000-0000-0000-0000-000000000052'
MID='98400000-0000-0000-0000-000000000053'
SHORT='98400000-0000-0000-0000-000000000054'
LOGDIR="${TMPDIR:-/tmp}/stage3a-concurrency-$$"; mkdir -p "$LOGDIR"
cleanup(){
  psqlx -q <<SQL >/dev/null 2>&1 || true
DELETE FROM public.stores WHERE id='$STORE';
DELETE FROM public.platform_admins WHERE user_id='$OWNER';
DELETE FROM auth.users WHERE id='$OWNER';
SQL
  rm -rf "$LOGDIR"
}
trap cleanup EXIT
# Dedicated synthetic store and fixtures; committed so both sessions see identical state.
psqlx -q <<SQL
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES('$OWNER','authenticated','authenticated','stage3a-concurrency@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('$OWNER');
SELECT set_config('request.jwt.claim.sub','$OWNER',false);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('$STORE','Stage3A Concurrent TEST','stage3a-concurrent-test','$OWNER','approved','salon',false);
DELETE FROM public.platform_admins WHERE user_id='$OWNER';
INSERT INTO public.booking_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled,require_manual_confirmation)
VALUES('$STORE','America/Sao_Paulo',0,14,15,true,true);
INSERT INTO public.booking_resources(id,store_id,name,resource_kind,capacity,is_active)
VALUES('$RES','$STORE','Synthetic Concurrent Resource','professional',1,true);
INSERT INTO public.booking_services(id,store_id,name,description,booking_kind,duration_minutes,price_cents,deposit_cents,is_active) VALUES
('$SAME','$STORE','same-slot','synthetic','appointment',30,1000,0,true),
('$LONG','$STORE','overlap-long','synthetic','appointment',60,1000,0,true),
('$MID','$STORE','partial-long','synthetic','appointment',45,1000,0,true),
('$SHORT','$STORE','overlap-short','synthetic','appointment',30,1000,0,true);
INSERT INTO public.booking_service_resources(store_id,service_id,resource_id)
SELECT '$STORE',x,'$RES' FROM unnest(ARRAY['$SAME'::uuid,'$LONG'::uuid,'$MID'::uuid,'$SHORT'::uuid]) x;
INSERT INTO public.booking_availability(store_id,resource_id,weekday_iso,is_open,opens_at,closes_at)
VALUES('$STORE','$RES',extract(isodow FROM ((now() AT TIME ZONE 'America/Sao_Paulo')::date+5))::smallint,true,'09:00','17:00');
SQL

local_date=$'(now() AT TIME ZONE \'America/Sao_Paulo\')::date+5'
make_call(){
  local svc="$1" tm="$2" label="$3" phone="$4"
  printf "public.booking_public_request_pet_appointment('stage3a-concurrent-test','%s','%s',%s,time '%s','%s','%s',NULL,NULL,'Synthetic Pet','cachorro',NULL,NULL,'pequeno','curta',NULL,false,NULL,NULL,NULL)" "$svc" "$RES" "$local_date" "$tm" "$label" "$phone"
}
run_pair(){
 local case_name="$1" svc_a="$2" time_a="$3" svc_b="$4" time_b="$5" phone_a="$6" phone_b="$7"
 local appa="stage3a-a-$case_name" appb="stage3a-b-$case_name" start end elapsed
 local call_a call_b saw_lock=false waited=0 lock_count=0 bpid
 local lock_query="SELECT count(*) FROM pg_stat_activity WHERE application_name='$appb' AND state='active' AND wait_event_type='Lock';"
 call_a="$(make_call "$svc_a" "$time_a" "A-$case_name" "$phone_a")"
 call_b="$(make_call "$svc_b" "$time_b" "B-$case_name" "$phone_b")"
 # Session A takes the resource advisory xact lock inside the production RPC,
 # writes the booking, then intentionally keeps the transaction/lock open for 8s.
 PGAPPNAME="$appa" psqlx -q -c "BEGIN; SELECT $call_a; SELECT pg_sleep(8); COMMIT;" >"$LOGDIR/$case_name-A.log" 2>&1 & local pid_a=$!
 sleep 0.7
 start=$(date +%s%N)
 # Session B is a distinct psql connection to the same TEST database. Catch only the
 # expected 'slot became unavailable' outcome; any other error fails the harness.
 PGAPPNAME="$appb" psqlx -q <<SQL >"$LOGDIR/$case_name-B.log" 2>&1 &
DO \$\$ DECLARE m text; r jsonb; BEGIN
  BEGIN
    r:=$call_b;
    RAISE EXCEPTION 'HARNESS_FAIL_BOTH_RESERVATIONS_ACCEPTED';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS m=MESSAGE_TEXT;
    IF m LIKE 'Esse horário acabou de ficar indisponível%' THEN RAISE NOTICE 'EXPECTED_REJECT_AFTER_LOCK: %',m;
    ELSE RAISE; END IF;
  END;
END \$\$;
SQL
 bpid=$!
 # Observe Session B blocked on a PostgreSQL advisory lock while Session A holds it.
 for _ in $(seq 1 60); do
   lock_count=$(PGAPPNAME=stage3a-observer psqlx -Atq -c "$lock_query" 2>/dev/null || echo 0)
   if [[ "$lock_count" =~ ^[0-9]+$ ]] && (( lock_count > 0 )); then saw_lock=true; break; fi
   if ! kill -0 "$bpid" 2>/dev/null; then break; fi
   sleep 0.1
 done
 wait "$bpid"
 end=$(date +%s%N); wait "$pid_a"
 elapsed=$(( (end-start)/1000000 ))
 if [[ "$saw_lock" != true ]]; then echo "$case_name: could not observe B waiting on a PostgreSQL lock in pg_stat_activity" >&2; exit 1; fi
 grep -q 'EXPECTED_REJECT_AFTER_LOCK' "$LOGDIR/$case_name-B.log" || { cat "$LOGDIR/$case_name-B.log" >&2; echo "$case_name: B was not rejected as expected" >&2; exit 1; }
 if (( elapsed < 5000 )); then echo "$case_name: B returned in ${elapsed}ms; did not prove waiting behind session A" >&2; exit 1; fi
 printf '%s: PASS — A accepted; B rejected after waiting (%sms).\n' "$case_name" "$elapsed"
}

# Same single-capacity slot; two durations overlap; and partial overlap.
run_pair same_last_slot "$SAME" '09:00' "$SAME" '09:00' '11984000001' '11984000002'
run_pair different_durations_overlap "$LONG" '10:00' "$SHORT" '10:30' '11984000003' '11984000004'
run_pair partial_overlap "$MID" '13:00' "$SHORT" '13:15' '11984000005' '11984000006'
# Exactly one booking per race (the winner) and no fixture survivors after cleanup.
psqlx -Atq <<SQL | grep -qx '3'
SELECT count(*) FROM public.service_bookings WHERE store_id='$STORE' AND status='requested';
SQL
printf 'PASS: all 3 two-session races serialized without overbooking; cleanup runs on exit.\n'
