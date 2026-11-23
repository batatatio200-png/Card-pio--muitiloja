from pathlib import Path
from bs4 import BeautifulSoup
import json
root=Path(__file__).resolve().parent
apps={
 'web.html':'manifest-cardapio.webmanifest',
 'admin.html':'manifest-adm.webmanifest',
 'platform-admin.html':'manifest-master.webmanifest',
 'regional-master-admin.html':'manifest-regional-master.webmanifest',
 'waiter.html':'manifest-garcom.webmanifest',
}
ids=set();starts=set()
for page,manifest in apps.items():
 html=BeautifulSoup((root/page).read_text(),'html.parser')
 link=html.find('link',rel='manifest')
 assert link and link.get('href')=='/'+manifest,(page,link)
 assert html.find('script',src='/install-app.js'),page
 assert html.find('link',rel='apple-touch-icon'),page
 data=json.loads((root/manifest).read_text())
 assert data['display']=='standalone' and data['scope']=='/',manifest
 assert len(data['icons'])>=2,manifest
 assert data['id'] not in ids and data['start_url'] not in starts,manifest
 ids.add(data['id']);starts.add(data['start_url'])
install=(root/'install-app.js').read_text()
assert 'beforeinstallprompt' in install
assert 'function applyStoreBrand(store)' in install and 'store.logo_path' in install
assert 'application/manifest+json' in install and 'logo_path' in install
assert 'Adicionar à Tela de Início' in (root/'install-app.js').read_text()
assert "addEventListener('push'" in (root/'service-worker.js').read_text()
assert "addEventListener('notificationclick'" in (root/'service-worker.js').read_text()
w=(root/'waiter.html').read_text()
assert 'localStorage.getItem(\'zapia_waiter_access:\'+slug)' in w
assert 'localStorage.removeItem(\'zapia_waiter_access:\'+slug)' in w
assert 'zapia-store-ready' in w and 'zapia-store-ready' in (root/'admin.html').read_text()
assert "get('loja')" in (root/'admin.html').read_text()
assert not any(x in install for x in ['Access Token','service_role'])
assert 'zapia-store-ready' in (root/'admin.html').read_text() and 'zapia-store-ready' in (root/'web.html').read_text() and 'zapia-store-ready' in (root/'waiter.html').read_text()
assert "get('loja')" in (root/'admin.html').read_text()
print('PASS 5 distinct installable manifests; per-store name/logo/id/start URL; install prompt/iOS help; waiter token scope; service-worker push and click handlers.')
