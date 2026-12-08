from pathlib import Path
sql=(Path('supabase/drafts/084_unified_booking_admin_rpcs.draft.sql') if Path('supabase/drafts/084_unified_booking_admin_rpcs.draft.sql').exists() else Path('scratch/unified-booking-admin-rpcs.draft.sql')).read_text().lower()
required={
 'admin writes check store authority':sql.count('public.is_store_admin(p_store_id)')>=7,
 'shared endpoints gate by business model':'booking_store_module_enabled' in sql and "s.business_model in ('salon','catalog_appointments','appointments')" in sql and "s.business_model='hospitality'" in sql,
 'service catalog supports both modes':"('appointment','stay')" in sql,
 'resource eligibility is store scoped':'store_id=p_store_id and service_id=p_service_id and resource_id=p_resource_id' in sql,
 'split shifts reject overlapping hours':'p_opens_at<a.closes_at and p_closes_at>a.opens_at' in sql,
 'booking list restricted to store admin':'booking_admin_list_bookings' in sql and 'b.store_id=p_store_id' in sql,
 'deposit verified before confirming':'confirme o sinal recebido antes de confirmar' in sql,
 'payment reference required to verify':'informe a referência conferida do pagamento' in sql,
 'service history author and private notes saved':'recorded_by,summary,private_notes,follow_up_at' in sql,
 'customer history restricted by store admin and phone':'booking_admin_customer_history' in sql and 'store_id=p_store_id and phone_digits=v_digits' in sql,
 'audit log private and writes via functions':'booking_audit_events' in sql and 'enable row level security' in sql and 'revoke all on public.booking_audit_events' in sql,
 'RPCs not executable by anon':'revoke all on function public.booking_admin_customer_history(uuid,text) from public,anon' in sql,
}
for label,ok in required.items(): print(('PASS' if ok else 'FAIL'),label)
if not all(required.values()): raise SystemExit(1)
print('PASS unified booking admin RPC source contract (static only; runtime user-flow proof pending)')
