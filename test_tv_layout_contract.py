"""Offline server/admin contract checks; no DB/network/prod IDs or orders."""
import json, unittest
from pathlib import Path
ROOT=Path(__file__).parent
SQL=(ROOT/'supabase/drafts/062_terminal_layout_draft.sql').read_text() if (ROOT/'supabase/drafts/062_terminal_layout_draft.sql').exists() else (ROOT/'062_terminal_layout_draft.sql').read_text(); ADMIN=(ROOT/'tv-terminal-composition-admin.js').read_text(); R=(ROOT/'tv-composition-renderer.js').read_text(); PLAYER=(ROOT/'tv-device-composition.js').read_text()
def layout():
 b={'x':0,'y':0,'w':40,'h':30,'z':1}
 return {'version':1,'background':'#101827','textColor':'#f5f7fa','queueEnabled':False,'modules':[
 dict(b,id='catalog-1',type='catalog'),dict(b,id='image-1',type='image',src='https://project.supabase.co/storage/v1/a.jpg',fit='contain',alt='Promo'),dict(b,id='video-1',type='video',src='https://youtu.be/dQw4w9WgXcQ',muted=True,controls=True),dict(b,id='clock-1',type='clock'),dict(b,id='text-1',type='text',title='Aviso',text='Bem-vindos')]}
class Tests(unittest.TestCase):
 def test_six_module_contract(self):
  d=layout(); types={'catalog','image','video','clock','text'}; self.assertEqual({m['type'] for m in d['modules']},types)
  self.assertIn("v_type NOT IN ('catalog','image','video','clock','text')",SQL)
  for t in types:self.assertIn("'"+t+"'",SQL);self.assertIn("'"+t+"'",R)
  self.assertEqual(d['modules'][1]['fit'],'contain');self.assertTrue(d['modules'][2]['muted']);self.assertTrue(d['modules'][2]['controls'])
 def test_strict_shapes_and_limits(self):
  for s in ['CREATE TABLE IF NOT EXISTS public.tv_terminal_compositions','tv_layout_v1_is_valid','jsonb_object_keys',"'queueEnabled'","'src','fit','alt'","'src','muted','controls'", "length(v_m->>'text') > 500", "length(v_m->>'alt') > 160", "v_m->>'fit' NOT IN ('contain','cover')",'octet_length(p_layout::text) > 32768',"v_m->>'x')::numeric + (v_m->>'w')::numeric > 100", "v_m->>'y')::numeric + (v_m->>'h')::numeric > 100"]:self.assertIn(s,SQL)
 def test_allowlist_and_controls(self):
  for s in ['supabase\\.(co|in)','youtube\\.com','youtu\\.be','vimeo\\.com']:self.assertIn(s,SQL)
  self.assertIn('m.controls = item.controls !== false',R);self.assertIn('player.muted = m.muted !== false',R);self.assertIn('queueEnabled: input.queueEnabled === true',R)
 def test_rpc_result_and_rpc_only(self):
  self.assertIn('get_tv_terminal_composition_admin',ADMIN);self.assertIn('save_tv_terminal_composition_admin',ADMIN);self.assertIn('p_expected_version:version',ADMIN);self.assertNotIn(".from('tv_terminal_compositions')",ADMIN)
  self.assertIn("typeof data.version!=='number'",ADMIN);self.assertIn("RETURN jsonb_build_object('version',v_new_version",SQL);self.assertIn("jsonb_build_object('version',0,'layout'",SQL)
 def test_auth_tenant_license_pair_rls_version(self):
  for s in ["s.approval_status='approved'","l.status='active'",'l.store_id=tv.store_id','tv.is_active AND tv.paired_at IS NOT NULL','public.is_store_admin(v_store)','auth.uid() IS NULL','FOR UPDATE OF tv',"USING ERRCODE='40001'",'ENABLE ROW LEVEL SECURITY','FROM PUBLIC, anon, authenticated','TO authenticated']:self.assertIn(s,SQL)
  self.assertNotIn('GRANT SELECT',SQL);self.assertNotIn('GRANT INSERT',SQL)
 def test_queue_is_opt_in_and_privacy_safe(self):
  self.assertFalse(layout()['queueEnabled']);self.assertIn("'queueEnabled',false",SQL);self.assertIn('Fila de pedidos indisponível nesta etapa',ADMIN);self.assertNotIn('tvCompositionQueueOptIn',ADMIN);self.assertIn("'Pedido #' + safeText(o.number, 20)",R);self.assertNotIn('customer_name',R)
 def test_legacy_gate(self):
  self.assertIn('tv_composition_enabled === true',ADMIN);self.assertIn('if(!this.enabled())return false;',PLAYER)
if __name__=='__main__':unittest.main(verbosity=2)
