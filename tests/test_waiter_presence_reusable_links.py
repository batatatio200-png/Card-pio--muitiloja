from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parent
class WaiterFeature(unittest.TestCase):
 def test_crypto_and_auth(self):
  s=(ROOT/'migration.sql').read_text().lower()
  for x in ['vault.create_secret','pgp_sym_encrypt','pgp_sym_decrypt','public.is_store_admin(p_store_id)','waiter_guest_get_share_link']:
   self.assertIn(x,s)
 def test_no_duplicate_and_rename_same_record(self):
  s=(ROOT/'migration.sql').read_text().lower()
  self.assertIn('já existe um cadastro de garçom com esse nome',s)
  self.assertIn('pg_advisory_xact_lock',s)
  self.assertIn('waiter_account_reactivate',s)
  self.assertIn('p.revoked_at is null and pr.last_seen_at',s)
  self.assertIn('p.active is true and pr.last_seen_at',s)
  self.assertIn('where id=v_guest.id and store_id=p_store_id',s)
  self.assertIn('waiter_admin_rename',s)
  self.assertIn('old links were stored only as hashes',s)
 def test_presence_private_and_online_window(self):
  s=(ROOT/'migration.sql').read_text().lower()
  for x in ['waiter_guest_presence_heartbeat','waiter_account_presence_heartbeat',"interval '2 minutes'",'revoke all on public.store_waiter_presence from public,anon,authenticated']:
   self.assertIn(x,s)
 def test_admin_shares_and_edits(self):
  s=(ROOT/'waiter-admin.html').read_text()
  for x in ['Online agora','Offline','Sem registro de presença','Acesso removido','Editar nome','Reativar esta conta','Reativar este cadastro','Ver / reenviar QR e link','Ativar QR/link reutilizável','waiter_guest_get_share_link','Já existe um cadastro de garçom com esse nome']:
   self.assertIn(x,s)
 def test_waiter_presence_heartbeat(self):
  s=(ROOT/'waiter.html').read_text()
  for x in ['waiter_guest_presence_heartbeat','waiter_account_presence_heartbeat','touchWaiterPresence()},30000']:
   self.assertIn(x,s)
if __name__=='__main__':unittest.main()
