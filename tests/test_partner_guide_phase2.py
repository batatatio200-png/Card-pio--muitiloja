from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
html = (root / 'partner-guide-phase2-lab.html').read_text(encoding='utf-8')
config = (root / 'partner-guide-test-config.js').read_text(encoding='utf-8')
sql = (root / 'supabase/drafts/078_partner_guide_context_api.draft.sql').read_text(encoding='utf-8')
docs = (root / 'docs/partner-guide-phase2.md').read_text(encoding='utf-8')
assert 'ghwzufzxshigdglyqksj' not in html + config
assert 'ejsiymcevzdxeefptvmq' in config and 'SUPABASE_URL' in config
assert 'src="config.js"' not in html and 'APP_CONFIG' not in html
assert all(s in html for s in ('id="entry"', 'id="company"', 'id="logo"', 'id="bg"', 'id="presentation"', 'id="catalogButton"', 'id="tipsButton"'))
assert 'Simular pedido concluído (somente demonstração)' in html
assert 'classList.remove(\'hidden\')' in html and 'postOrderFeature' in html
assert all(w in html for w in ('Mesa','Restaurante','Hospedagem','Praia','Entrada geral'))
assert 'fetch(cfg.SUPABASE_URL+\'/rest/v1/rpc/get_public_partner_guide\'' in html
assert all(f'id="{i}"' in html for i in ('guidePlace','guideCategory','guideGroup','guideBudget'))
assert all(x in html for x in ('p_place:$(', 'p_category:$(', 'p_group_size:$(', 'p_max_price:$(', 'p_context:ctx.value'))
assert "if(!cfg||cfg.PROJECT_REF!=='ejsiymcevzdxeefptvmq'" in html
assert 'entry_contexts text[]' in sql and 'welcome_featured boolean' in sql
assert 'public.is_platform_admin()' in sql and 'get_public_partner_guide' in sql and 'get_featured_partner_for_entry' in sql
assert 'revoke all on function public.is_partner_store_public(uuid) from public, anon, authenticated' in sql
assert 'revoke select on public.partner_profiles from public, anon' in sql and 'drop policy if exists partner_profiles_public_read' in sql
assert "pp.is_active is true" in sql and "s.is_published is true" in sql and "s.approval_status = ''approved''" in sql
assert "btrim(p_context) = any(pp.entry_contexts)" in sql
assert 'checkout' in docs.lower() and 'não há integração de catálogo' in docs.lower()
assert 'pedido concluído real' in docs.lower() and 'configuráveis' in docs.lower()
print('OK: brand/context lab is isolated; test-only RPC, opt-in gates and Master curation are documented.')
