from pathlib import Path
sql=(Path('supabase/drafts/088_unified_booking_public_stays.draft.sql') if Path('supabase/drafts/088_unified_booking_public_stays.draft.sql').exists() else Path('scratch/unified-booking-stay-public.draft.sql')).read_text().lower()
ui=(Path('booking-stay-public.html') if Path('booking-stay-public.html').exists() else Path('scratch/booking-stay-public.html')).read_text()
checks={
 'stay date search uses nights and returns explicit unit capacity':'booking_public_list_stays' in sql and 'resource_kind=\'unit\'' in sql and 'resource_capacity' in sql,
 'checkout boundary is exclusive':'b.starts_at < (p_check_out::timestamp at time zone v_settings.timezone)' in sql and 'b.ends_at > (p_check_in::timestamp at time zone v_settings.timezone)' in sql,
 'occupied unit must match the same service and store':'sr.store_id=v_store.id and sr.service_id=v_service.id' in sql,
 'server enforces guest capacity':'r.capacity>=p_guest_count' in sql and "capacity>=p_guest_count" in sql,
 'request serializes same unit and customer':'pg_advisory_xact_lock' in sql and "':'||v_resource.id::text" in sql,
 'request rechecks overlap after lock':'if exists(select 1 from public.service_bookings b where b.store_id=v_store.id and b.resource_id=v_resource.id' in sql,
 'stay requires deposit if configured and never auto-confirms':"v_status:=case when coalesce(v_service.deposit_cents,0)>0 then 'awaiting_deposit' else 'requested' end" in sql,
 'price is snapshotted by night and total':'total_price_cents_snapshot bigint' in sql and 'v_service.price_cents::bigint*v_nights' in sql,
 'store admin list exposes dates/guest/totals':all(x in (Path('supabase/drafts/084_unified_booking_admin_rpcs.draft.sql') if Path('supabase/drafts/084_unified_booking_admin_rpcs.draft.sql').exists() else Path('scratch/unified-booking-admin-rpcs.draft.sql')).read_text().lower() for x in ["'guest_count',b.guest_count","'stay_nights',b.stay_nights","'total_price_cents',b.total_price_cents_snapshot"]),
 'public page has date range, guests, unit selection and customer form':all(f'id="{x}"' in ui for x in ['checkIn','checkOut','guests','units','name','phone']),
 'public write request is sent through Netlify gateway':"booking_public_list_stays" in ui and "/.netlify/functions/booking-stay-request" in ui and "db.rpc('booking_public_request_stay'" not in ui,
 'confirmation copy does not falsely confirm':'não confirma reserva' in ui and 'Aguarde a confirmação da hospedagem' in ui,
}
for name,ok in checks.items():print(('PASS' if ok else 'FAIL'),name)
if not all(checks.values()):raise SystemExit(1)
print('PASS unified lodging/camping source contract (static only; runtime evidence recorded separately)')
