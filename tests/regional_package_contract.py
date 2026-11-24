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


def test_panel_only_offers_protected_catalog_and_keeps_payment_manual():
    assert "owner_create_regional_grant_from_package" in HTML
    assert "owner_assign_regional_package" in HTML
    assert "owner_save_regional_package" in HTML
    assert "owner_set_regional_package_active" in HTML
    assert "regional_partner_directory" not in HTML or "diretório de parceiros" in HTML.lower()
    for locked in ("diretório de parceiros", "anúncios de parceiros", "banners por cliente", "sublicenciar catálogo"):
        assert locked in HTML.lower()
    assert "sem proteção e gestão completas por cliente; ainda não liberado" in HTML.lower()
    assert "owner_activate_regional_grant" in HTML
    assert "Ainda falta conferir o pagamento e ativar manualmente" in HTML
    assert "package_template_id" in HTML


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_"):
            fn()
            print("PASS", name)
