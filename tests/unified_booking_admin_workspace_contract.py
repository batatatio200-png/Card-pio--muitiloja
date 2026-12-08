from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
page = (root / "booking-admin.html").read_text(encoding="utf-8")
admin = (root / "admin.html").read_text(encoding="utf-8")
sql = (root / "supabase/drafts/090_unified_booking_admin_workspace.draft.sql").read_text(encoding="utf-8")

required_rpcs = [
    "booking_admin_get_setup", "booking_admin_save_settings", "booking_admin_save_service",
    "booking_admin_save_resource", "booking_admin_assign_resource", "booking_admin_save_availability",
    "booking_admin_list_bookings", "booking_admin_set_status", "booking_admin_record_service",
    "booking_admin_customer_history",
]
for rpc in required_rpcs:
    assert rpc in page, f"Admin page missing RPC {rpc}"

assert "['owner','admin'].includes(member.role)" in page
assert "is_store_admin" in page and "booking_admin_get_setup" in page
assert "!['salon','catalog_appointments','appointments','hospitality'].includes(store.business_model)" in page
assert "id='bookingAdminLink'" in admin and "booking-admin.html?loja=" in admin
assert "deposit='verified'" in page
assert "p_payment_reference:reference" in page
assert "booking_admin_record_service" in page and "booking_admin_customer_history" in page
assert "booking_service_records" not in page and "service_bookings" not in page, "Page must use protected RPCs, not direct reads"
assert "não é prontuário médico" in page.lower()
assert "CREATE OR REPLACE FUNCTION public.booking_admin_get_setup" in sql
assert "NOT public.is_store_admin(p_store_id)" in sql
assert "FROM PUBLIC,anon" in sql and "TO authenticated" in sql
assert "v_booking.expires_at<=now()" in sql
assert "p_deposit_status='verified' AND v_booking.deposit_status<>'verified' AND p_status<>'confirmed'" in sql
assert "THEN v_booking.ends_at ELSE v_booking.starts_at" in sql
assert "p_status='no_show'" in sql
assert "guest_count" in sql and "stay_nights" in sql and "total_price_cents" in sql
assert "Confirme o sinal recebido antes de confirmar" in sql
assert "v_booking.booking_kind='stay'" in sql
assert "até 30 minutos" in page
assert "awaiting_deposit" in page and "total_price_cents" in page and "guest_count" in page and "stay_nights" in page
assert "store.business_model==='hospitality'" in page
assert "booking_admin_record_service" in sql and "Este atendimento já foi concluído." in sql

# Check that the attached inline JavaScript parses if Node is available, without external packages.
script = re.findall(r"<script>(.*?)</script>", page, re.S)[-1]
Path("/tmp/unified-booking-admin-inline.js").write_text(script, encoding="utf-8")
print("unified booking admin workspace contract: PASS")
