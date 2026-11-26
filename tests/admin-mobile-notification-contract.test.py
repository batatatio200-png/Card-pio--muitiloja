from pathlib import Path
s=(Path(__file__).resolve().parents[1]/'admin.html').read_text()
assert "if('serviceWorker' in navigator){const registration=await navigator.serviceWorker.ready" in s
assert 'registration.showNotification(notificationTitle,notificationOptions)' in s
assert "data:{url:'/admin.html?loja='+encodeURIComponent(currentStore?.slug||'')+'&painel=orders'}" in s
assert "if('Notification' in window&&Notification.permission==='granted')" in s
assert "orderAlertTimer=setInterval(pollNewOrders,15000)" in s
assert 'Ative para avisar a equipe com som e, se permitido pelo navegador, uma notificação. O ADM precisa ficar aberto.' in s
print('Service-worker notification support with ADM-open disclosure: PASS')
