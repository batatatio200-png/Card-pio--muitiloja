from pathlib import Path
sql=(Path('supabase/drafts/085_unified_booking_public_appointments.draft.sql') if Path('supabase/drafts/085_unified_booking_public_appointments.draft.sql').exists() else Path('scratch/unified-booking-public-appointments.draft.sql')).read_text().lower()
checks={
 'public catalog only exposes approved, explicitly listed stores':"approval_status='approved'" in sql and 'public_listing_enabled' in sql,
 'availability is appointment-only and date-windowed':"booking_kind='appointment'" in sql and 'v_settings.days_ahead' in sql,
 'uses eligible store resources and configured hours':'booking_service_resources' in sql and 'booking_availability' in sql,
 'filters overlapping active requests and reservations':"b.status in ('requested','awaiting_deposit','confirmed')" in sql and 'b.ends_at > x.local_start at time zone v_settings.timezone' in sql,
 'request validates resource mapping':'o recurso não está associado a este serviço' in sql,
 'serializes customer and slot creation':'pg_advisory_xact_lock' in sql and ':phone:' in sql and "':shared'" in sql,
 'rechecks selected slot before insertion':'s.slot_start=v_start and s.resource_id is not distinct from p_resource_id' in sql,
 'customer matching is store scoped':'on conflict(store_id,phone_digits)' in sql,
 'initial request requires store action when configured':'when v_settings.require_manual_confirmation then' in sql,
 'deposit request is not confirmed before payment':'then \'awaiting_deposit\'' in sql and "then 'pending'" in sql,
 'rate limits repeated requests by customer':'count(*) from public.service_bookings b where b.store_id=v_store.id and b.customer_id=v_customer_id' in sql,
 'audit records requests':'booking_audit_events(store_id,booking_id,event_type,to_status,details)' in sql,
 'public write RPC only executable by service_role': 'grant execute on function public.booking_public_request_appointment' in sql and 'to service_role' in sql and 'to anon,authenticated' not in sql.split('grant execute on function public.booking_public_request_appointment',1)[1],
}
for name,ok in checks.items(): print(('PASS' if ok else 'FAIL'),name)
if not all(checks.values()): raise SystemExit(1)
print('PASS public appointment workflow source contract (static only; runtime conflict tests pending)')
