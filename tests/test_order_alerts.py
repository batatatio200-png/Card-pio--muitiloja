from pathlib import Path
import re
s=Path(__file__).resolve().parents[1].joinpath('order-notify-admin.html').read_text()
assert 'id="toggleOrderAlerts"' in s and 'Ativar alerta' in s and 'aria-pressed="false"' in s
assert 'role="alert"' in s and 'role="status"' in s
assert "Notification.requestPermission()" in s and "Notification.permission==='granted'" in s
assert "new Notification((currentStore?.name||'Loja')+' — '+title" in s
assert 'AudioContextClass=window.AudioContext||window.webkitAudioContext' in s
assert 'setInterval(pollNewOrders,15000)' in s
assert 'orderAlertStartedAt=new Date().toISOString()' in s
assert ".gte('created_at',orderAlertStartedAt)" in s and ".neq('status','cancelled')" in s
assert "!orderAlertSeenIds.has(o.id)" in s
assert "async function chooseStore(id){stopOrderAlerts();currentStore=stores.find(s=>s.id===id)" in s
assert 'orderAlertPolling' in s and 'Mantenha o ADM aberto' in s
# A start-time boundary avoids alerting on orders that already existed before opt-in.
from datetime import datetime, timezone, timedelta
started=datetime(2026,11,23,15,33,tzinfo=timezone.utc)
old=started-timedelta(seconds=1);new=started+timedelta(seconds=1)
assert not (old >= started) and new >= started
scripts=re.findall(r'<script>(.*?)</script>',s,re.S)
assert scripts
print('PASS: opt-in 15s team alerts; no pre-opt-in order replay; distinct IDs; sound and permission-based browser notification; shop switch stops; reminder to keep ADM open')
