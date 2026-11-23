from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
admin = (ROOT / "admin.html").read_text()
sql = (ROOT / "supabase/drafts/078_manual_table_open.draft.sql").read_text()

checks = {
    "UI exposes attendant action": "open.textContent='Abrir mesa'" in admin,
    "UI calls scoped RPC with table ID": "sb.rpc('open_store_table',{p_table_id:t.id})" in admin,
    "UI shows open only for available table without unpaid orders or read error": "t.status==='available'&&!oe&&!unpaid.length" in admin,
    "unknown table status is not displayed as available": "t.status==='available'?'Disponível':'Indisponível'" in admin,
    "existing close safeguards remain wired": "sb.rpc('close_store_table',{p_table_id:t.id})" in admin,
    "QR table URL behavior remains": "function tableUrl(n){return new URL('web.html?loja='+encodeURIComponent(currentStore.slug)+'&mesa='+encodeURIComponent(n),location.origin).href}" in admin,
    "reservation distinction and arrival handling explained in UI": "Reservas continuam separadas" in admin and "Após marcar a chegada em Reservas" in admin,
    "RPC requires authenticated identity": "IF auth.uid() IS NULL" in sql,
    "RPC only authorizes owner/admin/cashier staff": "m.user_id = auth.uid()" in sql and "m.role IN ('owner', 'admin', 'cashier')" in sql,
    "RPC takes store lock before table row lock": sql.index("pg_advisory_xact_lock") < sql.index("FOR UPDATE OF t"),
    "RPC scopes to active approved table-service store": "t.is_active = true" in sql and "s.approval_status = 'approved'" in sql and "s.table_service_enabled = true" in sql,
    "RPC is idempotent for already occupied table": "IF v_status = 'occupied' THEN\n    RETURN true;" in sql,
    "RPC rejects an existing unpaid non-cancelled order": "o.status <> 'cancelled'" in sql and "o.payment_status <> 'paid'" in sql,
    "RPC blocks pending/confirmed reservations without mutating them": "r.status IN ('pending', 'confirmed')" in sql and "r.slot_end > pg_catalog.now()" in sql and "UPDATE public.store_table_reservations" not in sql,
    "order trigger accepts first and later orders in an open table session": "ELSIF v_table_status = 'occupied' AND v_occupied_since IS NOT NULL" in sql and "CREATE OR REPLACE FUNCTION public.validate_order_service_mode_and_reserve_table()" in sql,
    "delivery/pickup behavior remains in order trigger": "IF NEW.fulfillment = 'delivery' THEN" in sql and "ELSIF NEW.fulfillment = 'pickup' THEN" in sql,
    "execute privilege restricted to authenticated": "REVOKE ALL ON FUNCTION public.open_store_table(uuid) FROM PUBLIC" in sql and "REVOKE ALL ON FUNCTION public.open_store_table(uuid) FROM anon" in sql and "GRANT EXECUTE ON FUNCTION public.open_store_table(uuid) TO authenticated" in sql,
}
for label, ok in checks.items():
    print(("PASS" if ok else "FAIL") + " — " + label)
if not all(checks.values()):
    raise SystemExit(1)
print(f"{len(checks)} contract checks passed")
