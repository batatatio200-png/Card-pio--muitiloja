"""Offline contract regression tests; never calls Supabase or real TV data."""
import base64, hashlib, hmac, json, unittest
from pathlib import Path
R=Path(__file__).resolve().parents[1]
AUTH=(R/'supabase/drafts/061_tv_device_auth.draft.sql').read_text(); LAYOUT=(R/'supabase/drafts/062_terminal_layout_draft.sql').read_text(); TOKEN=(R/'supabase/edge-function-drafts/tv-device-token/index.ts').read_text(); CONTENT=(R/'supabase/edge-function-drafts/tv-device-content/index.ts').read_text(); PLAYER=(R/'tv-device-composition.js').read_text()
def b64(v): return base64.urlsafe_b64encode(v).rstrip(b'=').decode()
def jwt(secret,claims,alg='HS256'):
 h=b64(json.dumps({'alg':alg,'typ':'JWT'},separators=(',',':')).encode()); p=b64(json.dumps(claims,separators=(',',':')).encode()); u=h+'.'+p
 return u+'.'+b64(hmac.new(secret.encode(),u.encode(),hashlib.sha256).digest())
def accepted(token,secret,now):
 try:
  h,p,s=token.split('.'); expected=hmac.new(secret.encode(),(h+'.'+p).encode(),hashlib.sha256).digest()
  if not hmac.compare_digest(expected,base64.urlsafe_b64decode(s+'='*((4-len(s)%4)%4))): return False
  hd=json.loads(base64.urlsafe_b64decode(h+'='*((4-len(h)%4)%4))); c=json.loads(base64.urlsafe_b64decode(p+'='*((4-len(p)%4)%4)))
  return hd=={'alg':'HS256','typ':'JWT'} and c['iss']=='tv-device' and c['aud']=='tv-content' and c['exp']>now and c['exp']-c['iat']<=300 and 'tv:content:read' in c['scope'] and len(c['sub'])==36 and len(c['store'])==36
 except Exception: return False
class CrossPR(unittest.TestCase):
 def test_endpoint_name_and_session_contract(self):
  self.assertIn("endpoint+'tv-device-token'",PLAYER)
  self.assertIn("'tv-device-content'",PLAYER); self.assertIn('expires_in:300',TOKEN); self.assertIn('store_id:device.store_id',TOKEN)
 def test_signature_expiry_and_tamper(self):
  k='K'*32; c={'iss':'tv-device','aud':'tv-content','sub':'12345678-1234-1234-1234-123456789012','store':'abcdefab-cdef-abcd-efab-cdefabcdefab','iat':100,'exp':400,'scope':['tv:content:read']}; t=jwt(k,c)
  self.assertTrue(accepted(t,k,200)); self.assertFalse(accepted(t+'x',k,200)); self.assertFalse(accepted(t,k,400)); self.assertFalse(accepted(jwt(k,{**c,'exp':500},'none'),k,200))
 def test_server_rechecks_claimed_store_and_tenant_license(self):
  self.assertIn('tv_device_minimal_content',CONTENT); self.assertIn('p_expected_store_id:claims.store',CONTENT)
  for phrase in ['t.store_id=p_expected_store_id','l.store_id=t.store_id','l.status=\'active\'','t.is_active AND t.paired_at IS NOT NULL','s.is_published AND s.approval_status=\'approved\'']: self.assertIn(phrase,LAYOUT)
 def test_no_orders_or_queue_data_and_selected_layout(self):
  self.assertIn('WHERE c.terminal_id=p_terminal_id AND c.store_id=p_expected_store_id',LAYOUT)
  self.assertIn("'queue_enabled',false",LAYOUT)
  self.assertIn("p_layout->'queueEnabled' <> 'false'::jsonb",LAYOUT)
 def test_adm_scripts_are_loaded_once(self):
  admin=(R/'admin.html').read_text()
  self.assertEqual(admin.count('tv-composition-renderer.js'),1)
  self.assertEqual(admin.count('tv-terminal-composition-admin.js'),1)
  self.assertNotIn('public.orders',LAYOUT); self.assertNotIn('customer_name',LAYOUT)
  self.assertIn("WHERE store_id=p_expected_store_id AND is_available=true",LAYOUT)
 def test_all_auth_failures_closed_and_feature_gate_kept(self):
  self.assertIn('failClosed(',PLAYER); self.assertIn('if(!this.enabled())return false;',PLAYER)
  self.assertNotIn('tv-device-session',PLAYER); self.assertIn('tv-device-token',PLAYER)
if __name__=='__main__':unittest.main(verbosity=2)
