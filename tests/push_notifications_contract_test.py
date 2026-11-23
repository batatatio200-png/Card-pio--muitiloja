from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'supabase/migrations/20261124110000_push_notifications_pilot.sql').read_text()
EDGE = (ROOT / 'supabase/functions/push-notifications/index.ts').read_text()
CLIENT = (ROOT / 'install-app.js').read_text()

class PushContract(unittest.TestCase):
    def test_subscription_and_outbox_are_not_publicly_granted(self):
        for table in ('push_subscriptions', 'push_outbox', 'push_deliveries'):
            self.assertIn(f'alter table public.{table} enable row level security', SQL)
            self.assertIn(f'revoke all on public.{table} from public, anon, authenticated', SQL)

    def test_pilot_payload_is_generic_and_token_free(self):
        self.assertIn("'body', 'Um novo pedido chegou. Toque para abrir o painel.'", SQL)
        self.assertIn("'url', '/admin.html?loja='", SQL)
        for field in ('customer_name', 'phone', 'address', 'tracking_token', 'access_token'):
            self.assertNotIn(field, SQL.lower())
        self.assertIn("'order-created:' || new.id::text", SQL)

    def test_edge_auth_scope_and_secret_encryption(self):
        for text in ('auth.getUser()', 'platform_admins', 'store_members', 'store_waiter_profiles', 'AES-GCM', 'PUSH_VAPID_PRIVATE_KEY', 'PUSH_SUBSCRIPTION_ENCRYPTION_KEY', 'PUSH_DISPATCH_SECRET'):
            self.assertIn(text, EDGE)
        self.assertIn('endpointAllowed', EDGE)
        self.assertIn('status === 404 || status === 410', EDGE)
        self.assertIn(".lte('created_at', event.created_at)", EDGE)
        self.assertIn("body.action === 'unsubscribe'", EDGE)
        self.assertNotIn('console.log', EDGE)

    def test_client_requires_direct_click_and_never_serializes_waiter_token(self):
        self.assertIn("pushButton.addEventListener('click'", CLIENT)
        self.assertIn('Notification.requestPermission()', CLIENT)
        self.assertIn("subscription:subscription.toJSON()", CLIENT)
        self.assertNotIn('acesso:', CLIENT)
        self.assertIn("kind==='adm'?'store_admin':'waiter'", CLIENT)

if __name__ == '__main__':
    unittest.main()
