#!/usr/bin/env bash
# Two independent psql sessions racing against the TEST-only pet booking RPC.
# Secret safety: TEST_DATABASE_URL is read only from the environment, parsed in memory,
# converted to libpq PG* env vars, then unset. The connection string/password is never
# passed in psql argv, written to a file, or printed. Logs contain RPC outputs only.
set -Eeuo pipefail
REF='ejsiymcevzdxeefptvmq'
: "${TEST_DATABASE_URL:?Set TEST_DATABASE_URL in the environment to the TEST project PostgreSQL URI}"
command -v psql >/dev/null || { echo 'psql is required' >&2; exit 2; }
command -v python3 >/dev/null || { echo 'python3 is required for safe URI validation' >&2; exit 2; }

# Strict destination check: only the canonical direct host, or Supabase shared
# pooler with the project ref embedded in its username, is accepted.
mapfile -d '' -t _pgparts < <(python3 - <<'PY'
import os,sys
from urllib.parse import urlsplit,unquote
ref='ejsiymcevzdxeefptvmq'
s=os.environ.get('TEST_DATABASE_URL','')
u=urlsplit(s)
host=(u.hostname or '').lower()
user=unquote(u.username or '')
if u.scheme not in ('postgres','postgresql') or not u.password or not u.path.strip('/'):
    print('REFUSED: expected a PostgreSQL URI with database and password.',file=sys.stderr); sys.exit(2)
direct=(host==f'db.{ref}.supabase.co' and user=='postgres')
pooler=(host.endswith('.pooler.supabase.com') and user==f'postgres.{ref}')
if not (direct or pooler):
    print('REFUSED: URI does not identify the approved TEST project ref.',file=sys.stderr); sys.exit(2)
vals=[host,str(u.port or (5432 if direct else 5432)),user,unquote(u.password),u.path.lstrip('/'), 'require']
for v in vals: sys.stdout.buffer.write(v.encode()+b'\0')
PY
)
if (( ${#_pgparts[@]} != 6 )); then echo 'REFUSED: could not validate TEST PostgreSQL URI.' >&2; exit 2; fi
export PGHOST="${_pgparts[0]}" PGPORT="${_pgparts[1]}" PGUSER="${_pgparts[2]}" PGPASSWORD="${_pgparts[3]}" PGDATABASE="${_pgparts[4]}" PGSSLMODE="${_pgparts[5]}"
unset TEST_DATABASE_URL _pgparts
psqlx(){ psql -X -v ON_ERROR_STOP=1 "$@"; }

STORE='98400000-0000-0000-0000-000000000011'
OWNER='98400000-0000-0000-0000-000000000001'
RES='98400000-0000-0000-0000-000000000061'
SAME='98400000-0000-0000-0000-000000000051'
LONG='98400000-0000-0000-0000-000000000052'
MID='98400000-0000-0000-0000-000000000053'
SHORT='98400000-0000-0000-0000-000000000054'
LOGDIR="${TMPDIR:-/tmp}/stage3a-concurrency-$$"
mkdir -m 700 "$LOGDIR"
fixtures_started=0

cleanup(){
  local rc=$?
  trap - EXIT
  set +e
  if (( fixtures_started )); then
    echo 'Cleanup: removing only the synthetic Stage 3A fixture…'
    psqlx -q <<SQL
DELETE FROM public.booking_pet_audit_events WHERE store_id='$STORE';
DELETE FROM public.booking_audit_events WHERE store_id='$STORE';
DELETE FROM public.service_bookings WHERE store_id='$STORE';
DELETE FROM public.booking_pets WHERE store_id='$STORE';
DELETE FROM public.booking_customers WHERE store_id='$STORE';
DELETE FROM public.booking_service_pet_pricing_rules WHERE store_id='$STORE';
DELETE FROM public.booking_pet_store_options WHERE store_id='$STORE';
DELETE FROM public.booking_service_resources WHERE store_id='$STORE';
DELETE FROM public.booking_availability WHERE store_id='$STORE';
DELETE FROM public.booking_settings WHERE store_id='$STORE';
DELETE FROM public.booking_services WHERE store_id='$STORE';
DELETE FROM public.booking_resources WHERE store_id='$STORE';
DELETE FROM public.platform_admins WHERE user_id='$OWNER';
DELETE FROM public.stores WHERE id='$STORE';
DELETE FROM auth.users WHERE id='$OWNER';
SQL
    local cleanup_rc=$?
    if (( cleanup_rc == 0 )); then
      local cleanup_counts
      cleanup_counts=$(psqlx -Atq <<SQL
SELECT jsonb_build_object(
 'users',(SELECT count(*) FROM auth.users WHERE id='$OWNER'),
 'platform_admins',(SELECT count(*) FROM public.platform_admins WHERE user_id='$OWNER'),
 'stores',(SELECT count(*) FROM public.stores WHERE id='$STORE'),
 'members',(SELECT count(*) FROM public.store_members WHERE store_id='$STORE'),
 'settings',(SELECT count(*) FROM public.booking_settings WHERE store_id='$STORE'),
 'services',(SELECT count(*) FROM public.booking_services WHERE store_id='$STORE'),
 'resources',(SELECT count(*) FROM public.booking_resources WHERE store_id='$STORE'),
 'service_resources',(SELECT count(*) FROM public.booking_service_resources WHERE store_id='$STORE'),
 'availability',(SELECT count(*) FROM public.booking_availability WHERE store_id='$STORE'),
 'customers',(SELECT count(*) FROM public.booking_customers WHERE store_id='$STORE'),
 'pets',(SELECT count(*) FROM public.booking_pets WHERE store_id='$STORE'),
 'bookings',(SELECT count(*) FROM public.service_bookings WHERE store_id='$STORE'),
 'pet_audit',(SELECT count(*) FROM public.booking_pet_audit_events WHERE store_id='$STORE'),
 'booking_audit',(SELECT count(*) FROM public.booking_audit_events WHERE store_id='$STORE'),
 'pet_options',(SELECT count(*) FROM public.booking_pet_store_options WHERE store_id='$STORE'),
 'pet_rules',(SELECT count(*) FROM public.booking_service_pet_pricing_rules WHERE store_id='$STORE'));
SQL
      )
      echo "ROLLBACK/CLEANUP fixture counts (all must be 0): $cleanup_counts"
      if ! printf '%s' "$cleanup_counts" | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if all(v==0 for v in d.values()) else 1)'; then rc=1; fi
    else
      echo 'CLEANUP ERROR: fixture cleanup did not complete; do not rerun until inspected.' >&2
      rc=1
    fi
  fi
  rm -rf "$LOGDIR"
  exit "$rc"
}
trap cleanup EXIT

# Refuse to touch anything if any reserved fixture key already exists.
preflight=$(psqlx -Atq <<SQL
SELECT CASE WHEN
 EXISTS(SELECT 1 FROM auth.users WHERE id='$OWNER' OR email='stage3a-concurrency@example.invalid') OR
 EXISTS(SELECT 1 FROM public.platform_admins WHERE user_id='$OWNER') OR
 EXISTS(SELECT 1 FROM public.stores WHERE id='$STORE' OR slug='stage3a-concurrent-test') OR
 EXISTS(SELECT 1 FROM public.booking_resources WHERE id='$RES') OR
 EXISTS(SELECT 1 FROM public.booking_services WHERE id IN ('$SAME','$LONG','$MID','$SHORT'))
 THEN 'occupied' ELSE 'clear' END;
SQL
)
[[ "$preflight" == 'clear' ]] || { echo 'REFUSED: reserved synthetic fixture identifiers already exist; nothing was changed.' >&2; exit 3; }
fixtures_started=1

# One synthetic store/resource, capacity 1. The fixtures are committed so both sessions see them.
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
  local call_a call_b saw_lock=false lock_count=0 bpid overlap_count
  local lock_query="SELECT count(*) FROM pg_stat_activity WHERE application_name='$appb' AND state='active' AND wait_event_type='Lock' AND wait_event='advisory' AND query ILIKE '%booking_public_request_pet_appointment%';"
  call_a="$(make_call "$svc_a" "$time_a" "A-$case_name" "$phone_a")"
  call_b="$(make_call "$svc_b" "$time_b" "B-$case_name" "$phone_b")"
  # Session A books inside the RPC, then holds its resource advisory xact lock for 8s.
  PGAPPNAME="$appa" psqlx -Atq -c "BEGIN; SELECT $call_a; SELECT pg_sleep(8); COMMIT;" >"$LOGDIR/$case_name-A.log" 2>&1 & local pid_a=$!
  sleep 0.7
  start=$(date +%s%N)
  # Independent Session B calls the same RPC using another PostgreSQL backend.
  PGAPPNAME="$appb" psqlx -q <<SQL >"$LOGDIR/$case_name-B.log" 2>&1 &
DO \$\$ DECLARE m text; r jsonb; BEGIN
  BEGIN
    r:=$call_b;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS m=MESSAGE_TEXT;
    IF m LIKE 'Esse horário acabou de ficar indisponível%' THEN RAISE NOTICE 'EXPECTED_REJECT_AFTER_LOCK: %',m;
    ELSE RAISE; END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'HARNESS_FAIL_BOTH_RESERVATIONS_ACCEPTED';
END \$\$;
SQL
  bpid=$!
  # Observe B specifically blocked on the PostgreSQL advisory lock while A is open.
  for _ in $(seq 1 100); do
    lock_count=$(PGAPPNAME=stage3a-observer psqlx -Atq -c "$lock_query" 2>/dev/null || echo 0)
    if [[ "$lock_count" =~ ^[0-9]+$ ]] && (( lock_count > 0 )); then saw_lock=true; break; fi
    if ! kill -0 "$bpid" 2>/dev/null; then break; fi
    sleep 0.1
  done
  wait "$bpid"
  end=$(date +%s%N); wait "$pid_a"
  elapsed=$(( (end-start)/1000000 ))
  if [[ "$saw_lock" != true ]]; then echo "$case_name: FAIL — B was not observed waiting on advisory lock" >&2; cat "$LOGDIR/$case_name-B.log" >&2; return 1; fi
  grep -q '"status": "requested"' "$LOGDIR/$case_name-A.log" || { echo "$case_name: FAIL — Session A did not return an accepted requested booking" >&2; cat "$LOGDIR/$case_name-A.log" >&2; return 1; }
  grep -q 'EXPECTED_REJECT_AFTER_LOCK' "$LOGDIR/$case_name-B.log" || { echo "$case_name: FAIL — B was not rejected by the slot check" >&2; cat "$LOGDIR/$case_name-B.log" >&2; return 1; }
  if (( elapsed < 5000 )); then echo "$case_name: FAIL — B did not demonstrably wait long enough (${elapsed}ms)" >&2; return 1; fi
  # Exactly one accepted booking may overlap B's candidate interval for capacity=1.
  overlap_count=$(PGAPPNAME=stage3a-observer psqlx -Atq -c "WITH s AS (SELECT (($local_date + time '$time_b') AT TIME ZONE 'America/Sao_Paulo') AS starts_at), c AS (SELECT starts_at, starts_at + make_interval(mins=>(SELECT duration_minutes FROM public.booking_services WHERE id='$svc_b')) AS ends_at FROM s) SELECT count(*) FROM public.service_bookings b CROSS JOIN c WHERE b.store_id='$STORE' AND b.resource_id='$RES' AND b.status='requested' AND b.starts_at<c.ends_at AND b.ends_at>c.starts_at;")
  [[ "$overlap_count" == '1' ]] || { echo "$case_name: FAIL — expected 1 booking covering B's interval, found $overlap_count" >&2; return 1; }
  printf '\n=== %s | Session A ===\n' "$case_name"; cat "$LOGDIR/$case_name-A.log"
  printf '=== %s | Session B ===\n' "$case_name"; cat "$LOGDIR/$case_name-B.log"
  printf '=== %s | Observed lock wait ===\nB waited %sms; pg_stat_activity showed wait_event_type=Lock, wait_event=advisory. Overlapping accepted bookings: %s (capacity 1). PASS.\n' "$case_name" "$elapsed" "$overlap_count"
}

run_pair same_last_slot "$SAME" '09:00' "$SAME" '09:00' '11984000001' '11984000002'
run_pair different_durations_overlap "$LONG" '10:00' "$SHORT" '10:30' '11984000003' '11984000004'
run_pair partial_overlap "$MID" '13:00' "$SHORT" '13:15' '11984000005' '11984000006'

final_count=$(psqlx -Atq -c "SELECT count(*) FROM public.service_bookings WHERE store_id='$STORE' AND status='requested';")
[[ "$final_count" == '3' ]] || { echo "FAIL: expected 3 winners across three disjoint races, got $final_count" >&2; exit 1; }
printf '\nFINAL: accepted bookings across the three independent test windows = %s; each contested interval had exactly one winner at capacity 1.\n' "$final_count"
