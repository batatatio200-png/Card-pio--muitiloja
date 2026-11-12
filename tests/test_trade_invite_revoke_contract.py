from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/072_trade_invite_revoke.draft.sql').read_text().lower()
LISTSQL=(ROOT/'supabase/drafts/073_trade_invite_list.draft.sql').read_text().lower()
TEST=(ROOT/'tests/invite_revoke_runtime_lab_rollback.sql').read_text().lower()
EDGE=(ROOT/'supabase/functions/trade-invite-create/index.ts').read_text()
ADMIN=(ROOT/'trade-admin.html').read_text()
class TradeInviteRevokeContract(unittest.TestCase):
 def test_rpc_is_admin_scoped_and_non_public(self):
  self.assertIn('security definer',SQL)
  self.assertIn("set search_path = ''",SQL)
  self.assertIn('public.is_store_admin(v_store_id)',SQL)
  self.assertIn('only an unused invitation can be revoked',SQL)
  self.assertIn('revoke all on function public.trade_invite_revoke(uuid) from public, anon',SQL)
  self.assertIn('grant execute on function public.trade_invite_revoke(uuid) to authenticated',SQL)
 def test_invite_list_is_admin_scoped_and_does_not_return_secret(self):
  self.assertIn('public.is_store_admin(p_store_id)',LISTSQL)
  self.assertIn('recipient_email',LISTSQL)
  self.assertNotIn('token_hash',LISTSQL.split('returns table',1)[1].split('language',1)[0])
  self.assertIn("db.rpc('trade_invite_list'",ADMIN)
  self.assertIn('Convites recentes',ADMIN)
  self.assertIn('non-admin listed invitations',TEST)
 def test_ui_uses_rpc_confirmation_and_no_token_reveal(self):
  self.assertIn("db.rpc('trade_invite_revoke'",ADMIN)
  self.assertIn('Revogar este convite',ADMIN)
  self.assertIn('data.invite_id',ADMIN)
  self.assertIn('invite_id: data',EDGE)
  self.assertNotIn('SUPABASE_SERVICE_ROLE_KEY',EDGE)
 def test_rollback_runtime_covers_scope_replay_and_claim_rejection(self):
  self.assertIn('non-admin revoked invite',TEST)
  self.assertIn('revoke replay not idempotent',TEST)
  self.assertIn('revoked invite claim succeeded',TEST)
  self.assertIn('rollback;',TEST)
if __name__=='__main__':unittest.main()
