from pathlib import Path
s=(Path(__file__).resolve().parents[1]/'waiter.html').read_text()
f=s[s.index('async function openServiceSession'):s.index("$('newServiceSession').onclick")]
for term in ['renderMenu()', "showServiceSessionQr(s)", "$('tableWork').scrollIntoView", 'loadOrders()']:
 assert term in f,term
assert f.index('renderMenu()') < f.index("$('tableWork').scrollIntoView")
assert 'Cardápio para o garçom' in s and 'Abrir cardápio do cliente' in s
assert 'até as 18h' not in s
print('PASS opening service session shows internal waiter menu, QR card, and scrolls to working panel')
