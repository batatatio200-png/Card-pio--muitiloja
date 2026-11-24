from pathlib import Path
sql=(Path('supabase/drafts/083_unified_service_booking_core.draft.sql') if Path('supabase/drafts/083_unified_service_booking_core.draft.sql').exists() else Path('scratch/unified-booking-core.draft.sql')).read_text().lower()
doc=(Path('docs/unified-service-booking-core-phase1.md') if Path('docs/unified-service-booking-core-phase1.md').exists() else Path('scratch/unified-booking-core-phase1.md')).read_text().lower()
required={
 'services are tenant scoped':'booking_services' in sql and 'store_id uuid not null references public.stores' in sql,
 'supports appointments and stays':"'appointment','stay'" in sql,
 'pending requests have an expiring slot hold':'expires_at timestamptz not null default (now()+interval \'30 minutes\')' in sql,
 'staff and physical resources':'booking_resources' in sql and "'professional'" in sql and "'bay'" in sql and "'unit'" in sql,
 'maps services to eligible resources':'booking_service_resources' in sql,
 'split daily hours allowed':'multiple windows per day are allowed' in sql,
 'repeat customer identity stays tenant scoped':'unique (store_id,phone_digits)' in sql,
 'keeps lifecycle and financial snapshots':'awaiting_deposit' in sql and 'deposit_status' in sql and 'price_cents_snapshot' in sql,
 'stores completed service history':'booking_service_records' in sql and 'follow_up_at' in sql,
 'history stores author and private notes':'recorded_by uuid not null references auth.users(id)' in sql and 'private_notes' in sql,
 'all direct data access revoked':'revoke all on public.booking_services' in sql and sql.count('enable row level security')==8,
 'health scope bounded':'não substitui prontuário clínico' in doc,
}
for label,ok in required.items(): print(('PASS' if ok else 'FAIL'),label)
if not all(required.values()): raise SystemExit(1)
print('PASS unified booking schema contract (static only; not runtime/security proof)')
