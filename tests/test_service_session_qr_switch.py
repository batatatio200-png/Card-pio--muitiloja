from pathlib import Path
s=(Path(__file__).resolve().parents[1]/'waiter.html').read_text()
table=s[s.index("b.textContent=t.status==='occupied'"):s.index('async function refreshTableStatuses')]
for v in ["serviceSessionQrCard').classList.add('hidden')", "serviceSessionQr').replaceChildren()", "tableBillClosePanel').classList.remove('hidden')", "release').classList.remove('hidden')", "sendOrderClose').classList.remove('hidden')", "closeServiceSession').classList.add('hidden')", "showTableQr(t)"]:
 assert v in table,v
assert table.index("serviceSessionQrCard').classList.add('hidden')")<table.index('showTableQr(t)')
close=s[s.index("$('closeServiceSession').onclick"):s.index('function reportServiceOrderPayment')]
assert "serviceSessionQrCard').classList.add('hidden')" in close
print('PASS switching from avulsa to table and closure clears QR and restores table controls')
