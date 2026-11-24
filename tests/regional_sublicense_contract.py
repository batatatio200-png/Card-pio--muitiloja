from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'supabase/migrations/20261124130000_regional_partner_sublicenses.sql').read_text()
CLIENT = (ROOT / 'client-marketing.html').read_text()
OWNER = (ROOT / 'regional-master-admin.html').read_text()


def fn(name):
    m = re.search(rf'CREATE OR REPLACE FUNCTION public\.{re.escape(name)}\b(.*?)(?=\n(?:CREATE OR REPLACE FUNCTION|-- |ALTER TABLE|DROP FUNCTION|REVOKE ALL|GRANT EXECUTE|CREATE TRIGGER|DROP TRIGGER)|\Z)', SQL, re.S | re.I)
    assert m, f'missing {name}'
    return m.group(0)

# Explicit package authority; no inherited banner/marketing capabilities on child.
assert "'catalog_sublicense'" in SQL
assert 'public.is_platform_admin()' in fn('owner_save_regional_package')
assert "NOT ('catalog_store'=ANY(p_capabilities))" in fn('owner_save_regional_package')
assert "ARRAY['catalog_store']::text[]" in fn('client_create_partner_store_grant')

# Only an active root grant owner can create children; email account already exists
# and is confirmed; quota and region are checked on the server.
create = fn('client_create_partner_store_grant')
for token in ('regional_user_id=auth.uid()', 'parent_grant_id IS NULL FOR UPDATE', "v_parent.status<>'active'",
              "'catalog_store'=ANY(v_parent.capabilities)", "'catalog_sublicense'=ANY(v_parent.capabilities)",
              'regional_master_regions', 'email_confirmed_at IS NOT NULL',
              'regional_parent_remaining(v_parent.id)', "'pending_payment'"):
    assert token in create, token

# Child activation is controlled by the parent only, and parent platform activation
# RPC explicitly refuses child rows.
confirm = fn('client_confirm_partner_store_payment')
assert 'regional_user_id=auth.uid()' in confirm and "v_parent.status<>'active'" in confirm
assert "'catalog_sublicense'=ANY(v_parent.capabilities)" in confirm
assert "v_child.status<>'pending_payment'" in confirm
assert "ARRAY['catalog_store']::text[]" in confirm
assert "payment_confirmed_by=auth.uid()" in confirm and "status='active'" in confirm
assert 'v_row.parent_grant_id IS NOT NULL' in fn('owner_activate_regional_grant')

# Allocation arithmetic counts own consumed quota plus child reservations. Locks
# serialize allocation/store consumption, and region validation inherits root.
remaining = fn('regional_parent_remaining')
assert "ch.status='revoked' THEN ch.stores_consumed ELSE ch.store_license_quota" in remaining
store = fn('regional_master_create_store')
assert 'FOR UPDATE' in store and 'v_grant.parent_grant_id IS NULL' in store
assert "v_grant.capabilities IS DISTINCT FROM ARRAY['catalog_store']::text[]" in store
assert 'WHERE grant_id=v_root.id' in store and 'regional_point_inside_boundary' in store
assert 'SET stores_consumed=stores_consumed+1 WHERE id=v_grant.id' in store
assert 'g.parent_grant_id=NEW.grant_id' in fn('guard_regional_region_for_sublicenses')
assert 'coalesce(g.parent_grant_id,g.id)' in fn('guard_regional_store_location')
assert "p.status='active'" in fn('regional_has_capability')
assert "UPDATE public.regional_master_grants SET status='suspended'" in fn('cascade_regional_parent_status')

# Direct grants to base tables remain unavailable; narrowly scoped SECURITY DEFINER
# APIs are executable by authenticated clients, with RLS and append-only audit.
for rpc in ('client_list_partner_store_grants', 'client_create_partner_store_grant',
            'client_confirm_partner_store_payment', 'client_set_partner_store_grant_status'):
    assert f'GRANT EXECUTE ON FUNCTION public.{rpc}' in SQL
    assert f'REVOKE ALL ON FUNCTION public.{rpc}' in SQL
    assert rpc in CLIENT
assert 'packageSublicense' in OWNER and "['catalog_sublicense']" in OWNER
assert 'Licenças para parceiros' in CLIENT
assert 'Nenhum convite ou e-mail foi enviado' in CLIENT
assert 'client_confirm_partner_store_payment' in CLIENT
assert 'parentGrantSelect' in CLIENT
assert 'parent_grant_id' in (ROOT / 'regional-master.html').read_text()
assert 'regional_grant_audit_no_mutation' in SQL

# Schema-only migration; no seed grants, users, payments or shops.
DDL_ONLY = re.sub(r'\$\$.*?\$\$', '$$BODY$$', SQL, flags=re.S)
assert not re.search(r'\bINSERT\s+INTO\s+(auth\.users|public\.(regional_package_templates|regional_master_grants))\b', DDL_ONLY, re.I)
assert not re.search(r'\bDELETE\s+FROM\s+public\.(regional_master_grants|regional_store_licenses)\b', DDL_ONLY, re.I)
# The store-create gate cannot trust a caller-set custom GUC. Its internal
# single-use authorization is bound to this transaction/session and exact row.
RUNTIME = (ROOT / 'tests/regional_sublicense_runtime_rollback.sql').read_text()
for token in ("'polygon'",'polygon inside/edge/outside/invalid geofence runtime mismatch','outside inherited polygon'):
    assert token in RUNTIME, token
HARDENING = (ROOT / 'supabase/migrations/20261124140000_regional_store_create_context_hardening.sql').read_text()
for token in ('REVOKE ALL ON SCHEMA regional_private',
              'REVOKE ALL ON TABLE regional_private.store_create_contexts',
              'pg_catalog.pg_backend_pid()', 'pg_catalog.txid_current()',
              'c.owner_user_id=auth.uid()', 'c.store_id=NEW.id',
              'DELETE FROM regional_private.store_create_contexts',
              "app.regional_store_create_token", "INSERT INTO regional_private.store_create_contexts"):
    assert token in HARDENING, token
assert "set_config('app.regional_store_create'," not in HARDENING

print('Regional sublicensing source contract: PASS')
