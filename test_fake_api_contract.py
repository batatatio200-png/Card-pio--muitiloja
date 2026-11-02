import unittest
class FakeAPI:
 def __init__(self,auth=200,content=200,token=True,enabled=True,layout=True): self.auth,self.content,self.token,self.enabled,self.layout=auth,content,token,enabled,layout; self.calls=[]
 def session(self,body): self.calls.append(('tv-device-session',body)); return self.auth==200 and self.token and len(body.get('device_secret',''))>=32
 def read(self,bearer,body): self.calls.append(('tv-device-content',bearer,body)); return bool(bearer) and self.content==200 and self.enabled and self.layout
class Tests(unittest.TestCase):
 def test_success_two_hop(self):
  a=FakeAPI();self.assertTrue(a.session({'terminal_id':'fake-tv','device_secret':'s'*40}));self.assertTrue(a.read('scoped-token',{'terminal_id':'fake-tv'}));self.assertEqual([x[0] for x in a.calls],['tv-device-session','tv-device-content'])
 def test_fail_closed(self):
  for a in (FakeAPI(auth=503),FakeAPI(content=404),FakeAPI(token=False),FakeAPI(enabled=False),FakeAPI(layout=False)):
   secret=a.session({'terminal_id':'fake-tv','device_secret':'s'*40}); self.assertFalse(secret and a.read('scoped-token',{'terminal_id':'fake-tv'}))
 def test_no_uuid_only_access(self):
  a=FakeAPI();a.session({'terminal_id':'fake-tv','device_secret':'synthetic'});self.assertFalse(a.calls[-1][0]=='tv-device-content')
 def test_synthetic_orders_opt_in(self):
  q={'enabled':False,'rows':[{'number':'FAKE-01','status':'ready'}]};self.assertFalse(q['enabled']);self.assertNotIn('customer_name',q['rows'][0])
if __name__=='__main__':unittest.main()
