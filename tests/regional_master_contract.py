from pathlib import Path

root = Path(__file__).resolve().parent.parent
if not (root / '063_regional_master_delegation.sql').exists():
    root = Path(__file__).resolve().parent
sql = (root / '063_regional_master_delegation.sql').read_text()
owner_ui = (root / 'regional-master-admin.html').read_text()
regional_ui = (root / 'regional-master.html').read_text()

def require(text, part, label):
    assert part in text, f"missing {label}: {part}"

for table in ('regional_master_grants', 'regional_store_licenses', 'regional_master_grant_audit'):
    require(sql, f'create table if not exists public.{table}', table)
    require(sql, f'alter table public.{table} enable row level security', f'RLS {table}')
    require(sql, f'revoke all on public.{table} from public', f'private grants {table}')
for fn in ('owner_create_regional_grant', 'owner_list_regional_grants', 'owner_activate_regional_grant', 'owner_update_regional_grant', 'owner_set_regional_grant_status'):
    body = sql.split(f'function public.{fn}', 1)[1].split('$$;', 1)[0]
    require(body, 'public.is_platform_admin()', f'owner guard {fn}')
    require(sql, f'grant execute on function public.{fn}', f'authenticated execute {fn}')
require(sql, "email_confirmed_at is not null", 'confirmed identity binding')
require(sql, "status='active'", 'active grant check')
require(sql.split('function public.regional_master_create_store',1)[1].split('$$;',1)[0], 'for update', 'transactional quota lock')
require(sql, 'stores_consumed >= v_grant.store_license_quota', 'quota exhaustion refusal')
require(sql, "set_config('app.regional_store_create'", 'guarded regional store path')
require(sql, 'guard_regional_store_insert', 'direct insert and request_store bypass guard')
guard_body = sql.split('function public.guard_regional_store_insert', 1)[1].split('$$;', 1)[0]
require(guard_body, 'where g.regional_user_id=auth.uid()) then', 'revoked/suspended identities stay quota-guarded')
require(sql, "'catalog_store'=any(v_grant.capabilities)", 'capability enforcement')
require(sql, 'p_store_id is null or exists', 'store-scoped module check')
require(sql, "'base_store'", 'base menu license is separate')
require(sql, "'pending_store_approval'", 'store approval before license active')
require(sql, 'owner_set_regional_grant_status', 'owner suspend/revoke')
require(sql, "status='active'", 'revocation/suspension blocks scope')
require(sql, 'regional_master_create_store', 'store create RPC')
require(sql, 'revoke all on function public.regional_master_create_store(uuid,text,text,text) from public,anon', 'anon denied store RPC')
require(owner_ui, 'id="createForm" class="grid hidden"', 'owner controls hidden until server authorizes')
require(owner_ui, "owner_list_regional_grants", 'owner UI uses guarded owner RPC')
require(owner_ui, "owner_activate_regional_grant", 'owner UI requires manual activation')
require(owner_ui, "owner_set_regional_grant_status", 'owner UI can suspend/revoke')
require(owner_ui, "p_capabilities:['catalog_store',...($('packageStoreBanner').checked?['store_banner']:[])", 'owner UI capability package selection')
require(owner_ui, 'id="packagePartnerDirectory"', 'owner UI partner directory module')
require(owner_ui, 'id="packagePartnerAds"', 'owner UI partner ads module')
require(owner_ui, 'id="packageSublicense"', 'owner UI requires explicit sublicense package capability')
require(owner_ui, "'catalog_sublicense'", 'owner UI sends explicit sublicense capability to guarded package RPC')
require(regional_ui, 'get_regional_master_scope', 'regional UI uses current-user scope')
require(regional_ui, 'regional_master_create_store', 'regional UI only uses delegated create RPC')
require(sql, 'function public.regional_has_capability', 'server-side capability predicate')
assert 'owner_list_regional_grants' not in regional_ui, 'regional UI must not load global grant listing'
assert 'get_platform_admin_queue' not in regional_ui, 'regional UI must not expose owner queue'
assert 'is_platform_admin' not in regional_ui, 'regional roles must not be elevated to platform admins'
print('PASS: regional master source contract (static; not a live Supabase authorization test)')
