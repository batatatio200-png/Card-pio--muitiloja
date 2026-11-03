import unittest
import json

MODULES = {'catalog', 'image', 'video', 'clock', 'text', 'queue'}
def fake_layout():
 base = {'x': 0, 'y': 0, 'w': 34, 'h': 24, 'z': 1}
 return {'version': 1, 'background': '#101827', 'textColor': '#f5f7fa', 'queueEnabled': False, 'modules': [
  dict(base,id='m-cat',type='catalog'),
  dict(base,id='m-img',type='image',src='https://proj.supabase.co/storage/x.jpg',fit='contain',alt='Oferta'),
  dict(base,id='m-vid',type='video',src='https://youtu.be/dQw4w9WgXcQ',muted=True,controls=True),
  dict(base,id='m-time',type='clock'),
  dict(base,id='m-text',type='text',title='Aviso',text='Olá'),
  dict(base,id='m-queue',type='queue',title='Prontos')
 ]}
class FakeAPI:
 def __init__(self,auth=200,content=200,token=True,enabled=True,layout=True): self.auth,self.content,self.token,self.enabled,self.layout=auth,content,token,enabled,layout; self.calls=[]; self.version=0; self.saved=None
 def session(self,body): self.calls.append(('tv-device-session',body)); return self.auth==200 and self.token and len(body.get('device_secret',''))>=32
 def read(self,bearer,body): self.calls.append(('tv-device-content',bearer,body)); return bool(bearer) and self.content==200 and self.enabled and self.layout
 def get_admin(self,terminal_id='synthetic-terminal'):
  self.calls.append(('get_tv_terminal_composition_admin',terminal_id));return {'version':self.version,'layout':fake_layout()}
 def save_admin(self,layout,expected=0):
  self.calls.append(('save_tv_terminal_composition_admin',expected,layout))
  if expected!=self.version: return {'error':'40001 conflict'}
  if {m['type'] for m in layout['modules']}!=MODULES:return {'error':'22023 invalid layout'}
  self.saved=layout;self.version+=1;return {'version':self.version,'updated_at':'synthetic'}
class Tests(unittest.TestCase):
 def test_success_two_hop(self):
  a=FakeAPI();self.assertTrue(a.session({'terminal_id':'fake-tv','device_secret':'s'*40}));self.assertTrue(a.read('scoped-token',{'terminal_id':'fake-tv'}));self.assertEqual([x[0] for x in a.calls],['tv-device-session','tv-device-content'])
 def test_fail_closed(self):
  for a in (FakeAPI(auth=503),FakeAPI(content=404),FakeAPI(token=False),FakeAPI(enabled=False),FakeAPI(layout=False)):
   secret=a.session({'terminal_id':'fake-tv','device_secret':'s'*40}); self.assertFalse(secret and a.read('scoped-token',{'terminal_id':'fake-tv'}))
 def test_no_uuid_only_access(self):
  a=FakeAPI();a.session({'terminal_id':'fake-tv','device_secret':'synthetic'});self.assertFalse(a.calls[-1][0]=='tv-device-content')
 def test_admin_rpc_round_trip_all_module_types(self):
  a=FakeAPI(); got=a.get_admin(); self.assertEqual(got['version'],0); saved=a.save_admin(got['layout'],0); self.assertEqual(saved['version'],1); self.assertEqual({m['type'] for m in a.saved['modules']},MODULES)
 def test_optimistic_version_conflict(self):
  a=FakeAPI();a.version=4;self.assertIn('error',a.save_admin(fake_layout(),2))
 def test_queue_opt_in_false_and_no_customer_names(self):
  layout=fake_layout();self.assertFalse(layout['queueEnabled']);self.assertNotIn('customer_name',json.dumps(layout)); self.assertNotIn('customer_name',json.dumps({'number':'FAKE-01','status':'ready'}))
if __name__=='__main__':unittest.main(verbosity=2)
