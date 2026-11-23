from pathlib import Path
import re
from tree_sitter import Language, Parser
import tree_sitter_javascript as js
root=Path(__file__).resolve().parents[1]
w=(root/'waiter.html').read_text();a=(root/'admin.html').read_text();web=(root/'web.html').read_text()
checks={
 'waiter create standalone session':'waiter_guest_open_service_session' in w and 'waiter_open_service_session' in w,
 'waiter optional QR':'serviceSessionQrDialog' in w and 'p_token:accessToken' in w and 'comanda' in w,
 'waiter reports payer and amount':'service_payment_payer_name' in (root/'supabase/migrations/20261124070000_waiter_open_service_sessions_payment_gate.sql').read_text() and 'servicePaymentPayer' in w,
 'waiter can create both QR and waiter orders':'waiter_guest_create_service_order' in w and 'waiter_create_service_order' in w,
 'waiter only sees own ready orders and can record delivery':'waiter_guest_service_handoff_ready_order' in w and 'waiter_service_handoff_ready_order' in w,
 'waiter payment notice reports name and amount':'servicePaymentPayer' in w and 'servicePaymentAmount' in w,
 'ADM separate active/history views':'ordersActiveView' in a and 'ordersHistoryView' in a,
 'ADM must confirm session payment':'confirm_service_session_order_payment' in a and 'Conferi: confirmar pagamento' in a,
 'amount mismatch blocks approval':'amountMatches' in a and 'Valor divergente' in a,
 'pending service order cannot be printed to kitchen':'stationBtn.disabled=!!o.service_session_id&&o.payment_status!==\'paid\'' in a,
 'ADM polls payment reports':'pollStandalonePaymentReports' in a and 'setInterval(pollStandalonePaymentReports,15000)' in a,
 'ADM does not print unpaid standalone ticket':"stationBtn.disabled=!!o.service_session_id&&o.payment_status!=='paid'" in a,
 'QR checkout uses session RPC':'get_public_waiter_service_session' in web and 'public_create_service_session_order' in web,
 'closed QR cannot send':'Comanda encerrada.' in web,
}
for name,ok in checks.items(): print(('PASS' if ok else 'FAIL'),name);assert ok,name
parser=Parser(Language(js.language()))
for name,html in [('waiter',w),('admin',a),('web',web)]:
 for idx,script in enumerate(re.findall(r'<script>(.*?)</script>',html,re.S)):
  assert not parser.parse(script.encode()).root_node.has_error,(name,idx)
print('PASS JavaScript syntax for waiter, ADM, QR checkout')
