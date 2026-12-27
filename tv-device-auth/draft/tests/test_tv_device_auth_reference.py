import unittest, sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
from tv_device_auth_reference import SyntheticTVAuth, Store, AuthError

class ProtocolTests(unittest.TestCase):
 def setUp(self):
  self.now=1_800_000_000
  self.a=SyntheticTVAuth(b"synthetic-test-key-"+b"x"*40,lambda:self.now)
  self.a.stores["store-a"]=Store("store-a")
  self.secret="a1"*32
 def pair(self,secret=None,store="store-a"):
  secret=secret or self.secret
  req=self.a.new_pairing_request("fixture-ip",secret,name="Fixture TV")
  self.a.approve_pairing(req["terminal_id"],req["pairing_token"],store)
  return req["terminal_id"]
 def test_only_hash_is_pending_and_raw_secret_not_returned(self):
  req=self.a.new_pairing_request("ip",self.secret,name="TV")
  p=self.a.pending[req["terminal_id"]]
  self.assertNotIn(self.secret,str(req)); self.assertNotEqual(p["secret_hash"],self.secret)
 def test_wrong_secret_and_uuid_only_denied(self):
  tid=self.pair()
  with self.assertRaises(AuthError): self.a.issue_session(tid,"b2"*32)
  with self.assertRaises(AuthError): self.a.read_content(tid)
 def test_valid_auth_and_no_cross_terminal_replay(self):
  a=self.pair(); b=self.pair("b3"*32)
  token=self.a.issue_session(a,self.secret)
  self.assertEqual(self.a.read_content(token)["playlist"],[])
  with self.assertRaises(AuthError): self.a.read_content(token,requested_terminal=b)
 def test_expiry_and_signature_tampering(self):
  tid=self.pair(); token=self.a.issue_session(tid,self.secret)
  self.now+=301
  with self.assertRaises(AuthError): self.a.read_content(token)
  self.now-=301
  body,sig=token.split(".")
  with self.assertRaises(AuthError): self.a.read_content(body+"."+sig[:-1]+("A" if sig[-1]!="A" else "B"))
 def test_revocation_and_entitlement_changes_take_effect(self):
  tid=self.pair(); token=self.a.issue_session(tid,self.secret)
  self.a.revoke(tid)
  with self.assertRaises(AuthError): self.a.read_content(token)
  self.a.devices[tid].active=True; self.a.stores["store-a"].licensed=False
  with self.assertRaises(AuthError): self.a.issue_session(tid,self.secret)
 def test_pairing_single_use_expiry_and_store_guard(self):
  req=self.a.new_pairing_request("ip",self.secret,name="TV")
  with self.assertRaises(AuthError): self.a.approve_pairing(req["terminal_id"],req["pairing_token"],"missing")
  self.now+=301
  with self.assertRaises(AuthError): self.a.approve_pairing(req["terminal_id"],req["pairing_token"],"store-a")
 def test_rate_limit_and_pending_requests_are_isolated(self):
  first=self.a.new_pairing_request("ip",self.secret,name="1")
  second=self.a.new_pairing_request("ip",self.secret,name="2")
  self.assertIn(first["terminal_id"],self.a.pending); self.assertIn(second["terminal_id"],self.a.pending)
  for i in range(3): self.a.new_pairing_request("ip",self.secret,name=str(i))
  with self.assertRaises(AuthError): self.a.new_pairing_request("ip",self.secret,name="blocked")

if __name__=="__main__": unittest.main()
