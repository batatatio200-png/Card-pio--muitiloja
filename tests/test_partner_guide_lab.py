from pathlib import Path

root = Path(__file__).resolve().parents[1]
html = (root / 'partner-guide-lab.html').read_text(encoding='utf-8')
sql = (root / 'supabase/drafts/077_partner_profiles.draft.sql').read_text(encoding='utf-8')
docs = (root / 'docs/partner-guide-phase1.md').read_text(encoding='utf-8')

assert '<html lang="pt-BR">' in html
assert 'dados fictícios' in html.lower() and 'não consulta lojas, catálogos ou disponibilidade reais' in html
assert 'window.APP_CONFIG' not in html and 'supabase' not in html.lower()
assert all(f'id="{i}"' in html for i in ('where', 'category', 'capacity', 'budget', 'clear', 'cards'))
assert 'x.capacity>=group' in html and 'x.min<=budget' in html
assert all(f"category:'{c}'" in html for c in ('hospedagem', 'camping', 'barraca', 'beleza', 'lazer', 'mesa'))
assert "setAttribute('role','dialog')" in html and 'aria-live="polite"' in html
assert 'create table if not exists public.partner_profiles' in sql
assert "s.approval_status = ''approved''" in sql and 's.is_published = true' in sql
assert 'public.is_partner_store_public(store_id)' in sql
assert 'public.is_store_admin(store_id)' in sql and 'public.is_store_member(store_id)' in sql
assert 'default false' in sql and 'min_price numeric' in sql and 'capacity integer' in sql
assert 'storefront_cards' in docs and 'não foi editado' in docs
assert 'não estão implementados' in docs and 'nunca executar no projeto de produção' in docs
print('OK: interface demo isolada, filtros, políticas no rascunho e limites documentados.')
