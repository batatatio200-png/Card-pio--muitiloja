from pathlib import Path

ROOT = Path(__file__).resolve().parent
ui = (ROOT / 'tv-media-library.js').read_text()
web = (ROOT / 'web.html').read_text()
sql = (ROOT / '20261126233000_catalog_playlist_clickthrough.sql').read_text()

assert "select('media_id,display_seconds,sort_order,link_url')" in ui
assert "({media_id:x.media_id,display_seconds:x.display_seconds,link_url:x.link_url||''})" in ui
assert 'data-link="${i}"' in ui and 'https://wa.me/...' in ui
assert "host.querySelectorAll('[data-link]')" in ui
assert "protocol==='https:'" in ui
assert "link_url:String(x.link_url||'').trim()" in ui
assert "link_url:''" in ui
assert "link_url:item.link_url||null" in web
assert "c.catalog_playlist&&/^https:\\/\\//i.test(c.link_url||'')" in web
assert "Ficou interessado? Clique aqui" in web
assert "click.href=c.link_url" in web and "click.target='_blank'" in web

assert 'ADD COLUMN IF NOT EXISTS link_url text NOT NULL DEFAULT' in sql
assert "link_url ~ '^https://[^[:space:]]+$'" in sql
assert '2048' in sql
assert "e.value->>'link_url' !~ '^https://[^[:space:]]+$'" in sql
assert 'INSERT INTO public.store_tv_playlist_media(playlist_id,media_id,sort_order,display_seconds,link_url)' in sql
assert "'sort_order',pm.sort_order,'link_url',pm.link_url" in sql
assert 'public.is_store_admin(p_store_id)' in sql
assert "s.is_published IS TRUE AND s.approval_status='approved'" in sql
print('PASS catalog playlist click-through contract: optional HTTPS destinations, round-trip in playlist editor, secure persistence, public projection, image CTA.')
