from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
NAV=(ROOT/'owner-workspace.js').read_text()
HUB=(ROOT/'store-workspace.html').read_text()
UP=(ROOT/'store-upgrades.html').read_text()
for token in ('store_members','logo_path','rpc(\'is_platform_admin\')','client_list_partner_store_grants','owner-workspace.js'):
    assert token in NAV or token in HUB, token
for token in ('admin.html','salon-admin.html','lodging-admin.html','waiter-admin.html','reservations-admin.html','platform-admin.html','regional-master-admin.html','store-upgrades.html'):
    assert token in NAV or token in HUB, token
assert 'get_public_partner_ad_slots' in UP
assert 'PartnerAdApplication.init' in UP
assert 'submit_partner_ad_application' not in UP
assert 'Não há pacote comercial com preço público publicado' in UP
assert 'store-workspace.html' in NAV and 'Central do lojista' in HUB
assert "owUpgradePanel').classList.toggle('ow-hide',!['owner','admin'].includes(role))" in NAV
assert "if(['owner','admin'].includes(role))actions.append(link('store-upgrades.html" in HUB
assert "rpc('get_regional_master_scope')" in UP
print('Owner workspace and upgrade page source contract: PASS')
