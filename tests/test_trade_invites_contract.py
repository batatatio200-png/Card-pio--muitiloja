from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'supabase/drafts/062_trade_invite_lifecycle.draft.sql').read_text()
EDGE = (ROOT / 'supabase/functions/trade-invite-create/index.ts').read_text()
ADMIN = (ROOT / 'trade-admin.html').read_text()
PORTAL = (ROOT / 'trade-portal.html').read_text()

class TradeInviteContract(unittest.TestCase):
    def test_invite_auth_and_server_owned_creation(self):
        self.assertIn('public.is_store_admin(p_store_id)', SQL)
        self.assertIn('auth.uid() is null', SQL)
        self.assertIn('p_token_hash !~', SQL)
        self.assertIn('trade_invite_create', EDGE)
        self.assertIn("'SUPABASE_ANON_KEY'", EDGE)
        self.assertNotIn('SUPABASE_SERVICE_ROLE_KEY', EDGE)
        self.assertIn(".functions.invoke('trade-invite-create'", ADMIN)
        self.assertNotIn('.insert(', ADMIN)

    def test_single_use_claim_bound_to_verified_email(self):
        self.assertIn('u.email_confirmed_at', SQL)
        self.assertIn('lower(v_inv.recipient_email) <> v_email', SQL)
        self.assertIn('for update', SQL.lower())
        self.assertIn("status = 'claimed'", SQL)
        self.assertIn('trade_invite_claim', PORTAL)
        self.assertIn('SHA-256', PORTAL)

    def test_token_is_random_hashed_and_rpc_restricted(self):
        self.assertIn('token_hash', SQL)
        self.assertIn('revoke all on function public.trade_invite_create', SQL)
        self.assertIn('grant execute on function public.trade_invite_create', SQL)
        self.assertIn('crypto.getRandomValues', EDGE)
        self.assertIn('crypto.subtle.digest', EDGE)

if __name__ == '__main__':
    unittest.main()
