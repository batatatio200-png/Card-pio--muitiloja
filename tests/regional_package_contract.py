"""Static safety/contract tests for the owner-only package-template draft."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "supabase/migrations/065_regional_package_templates.sql").read_text()
HTML = (ROOT / "regional-master-admin.html").read_text()


def test_package_storage_is_private_and_not_directly_grantable():
    assert "create table if not exists public.regional_package_templates" in SQL
    assert "enable row level security" in SQL
    assert "revoke all on public.regional_package_templates from public, anon, authenticated" in SQL
    assert "created_by uuid not null references auth.users(id)" in SQL
    assert "updated_by uuid not null references auth.users(id)" in SQL
    assert "is_active boolean not null default true" in SQL


def test_allowlist_and_owner_rpc_acl_are_fail_closed():
    assert "capabilities <@ array['catalog_store']::text[]" in SQL
    assert "not (p_capabilities <@ array['catalog_store']::text[])" in SQL
    for name in (
        "owner_list_regional_package_templates()",
        "owner_save_regional_package(uuid,text,text,text[],integer,text)",
        "owner_set_regional_package_active(uuid,boolean)",
        "owner_create_regional_grant_from_package(text,uuid,integer,text)",
        "owner_assign_regional_package(uuid,uuid,integer,text)",
    ):
        assert f"revoke all on function public.{name} from public,anon,authenticated" in SQL
        assert f"grant execute on function public.{name} to authenticated" in SQL
    assert SQL.count("not public.is_platform_admin()") >= 5


def test_existing_grants_remain_nullable_and_snapshots_are_explicit():
    assert "add column if not exists package_template_id uuid references public.regional_package_templates(id) on delete restrict" in SQL
    assert "add column if not exists package_name_snapshot text" in SQL
    assert "package_template_id is null and package_name_snapshot is null" in SQL
    assert "package_template_id is not null and package_name_snapshot is not null" in SQL
    assert "package_name_snapshot=v_package.name" in SQL
    assert "'package_name_snapshot',g.package_name_snapshot" in SQL
    assert "where id=p_package_id and is_active for share" in SQL
    assert "status<>'revoked' for update" in SQL
    assert "p_store_license_quota<v_used" in SQL


def test_panel_offers_only_server_protected_modules_and_explicit_sublicensing_control():
    assert "owner_create_regional_grant_from_package" in HTML
    assert "owner_assign_regional_package" in HTML
    assert "owner_save_regional_package" in HTML
    assert "owner_set_regional_package_active" in HTML
    for capability in ("packageStoreBanner", "packagePartnerDirectory", "packagePartnerAds"):
        assert capability in HTML
    assert 'id="packageSublicense"' in HTML
    assert "catalog_sublicense" in HTML
    assert "distribuir licenças de catálogo aos parceiros" in HTML.lower()
    assert "owner_activate_regional_grant" in HTML
    assert "Ainda falta conferir o pagamento e ativar manualmente" in HTML
    assert "package_template_id" in HTML
    migration=(ROOT / "supabase/migrations/20261124110000_client_scoped_marketing.sql").read_text().lower()
    for cap in ("catalog_store", "store_banner", "partner_directory", "partner_ads"):
        assert cap in migration
    assert "p_capabilities <@ array['catalog_store','store_banner','partner_directory','partner_ads']::text[]" in migration
    assert "not ('catalog_store'=any(p_capabilities))" in migration
    assert "client_list_marketing_stores" in migration
    assert "store_has_marketing_capability" in migration
    assert "store_public_marketing_enabled" in migration
    assert "c.is_active=true" in migration and "s.is_published=true" in migration
    assert "drop policy if exists storefront_cards_public_read" in migration
    assert "p_capabilities is distinct from v_current" in migration
    assert "owner_assign_regional_package" in migration


def test_marketing_backend_is_tenant_scoped_and_owner_only():
    migration=(ROOT / "supabase/migrations/20261124110000_client_scoped_marketing.sql").read_text().lower()
    assert "m.user_id=auth.uid() and m.role='owner'" in migration
    assert "g.regional_user_id=auth.uid() and g.status='active'" in migration
    assert "l.store_id=p_store_id and l.status='active'" in migration
    assert "if exists (select 1 from public.regional_store_licenses l where l.store_id=p_store_id)" in migration
    assert "return not v_has_any_grant" in migration
    assert "g.regional_user_id=auth.uid() and g.status='active'" in migration
    assert "and p_capability=any(g.capabilities)" in migration
    assert "revoke all on public.store_client_partners from public,anon,authenticated" in migration
    assert "grant select,insert,update,delete on public.store_client_partners to authenticated" in migration
    assert "with check (" in migration and "public.store_has_marketing_capability(store_id,'partner_directory')" in migration
    assert "s.approval_status='approved'" in migration
    assert "case when storefront_cards.kind='partnership' then 'partner_ads' else 'store_banner' end" in migration
    assert "revoke all on function public.client_list_marketing_stores() from public,anon,authenticated" in migration
    assert "grant execute on function public.client_list_marketing_stores() to authenticated" in migration


def test_client_marketing_panel_uses_session_and_tenant_filtering():
    panel=(ROOT / "client-marketing.html").read_text()
    admin=(ROOT / "admin.html").read_text()
    assert "client_list_marketing_stores" in panel and "auth.getSession" in panel
    assert "store_client_partners" in panel and "storefront_cards" in panel
    assert "eq('store_id',current.store_id)" in panel
    assert "clientMarketingLink" in admin and "client_list_marketing_stores" in admin
    assert "partner_directory" in panel and "partner_ads" in panel and "store_banner" in panel
    assert "payment" not in panel.lower() or "package" in panel.lower()


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_"):
            fn()
            print("PASS", name)
