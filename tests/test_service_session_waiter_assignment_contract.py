from pathlib import Path

root = Path(__file__).resolve().parents[1]
admin = (root / "admin.html").read_text()
migration = (root / "supabase/migrations/20261224103000_assign_ready_service_session_order.sql").read_text()
assert "(o.fulfillment==='table'||o.service_session_id)" in admin
assert "assign_ready_service_session_order" in admin
assert "o.fulfillment==='table'?'assign_ready_table_order'" not in admin
assert "public.assign_ready_table_order" not in migration
assert "v_order.service_session_id IS NULL" in migration
assert "v_order.status <> 'ready' OR v_order.payment_status <> 'paid'" in migration
assert "public.is_store_admin(v_order.store_id)" in migration
assert "p.active" in migration and "m.role = 'waiter'" in migration
print("PASS service-session assignment is parallel, ready+paid+service-session-only, admin-authorized and requires active waiter.")
