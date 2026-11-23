from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parent
SQL = (ROOT / 'migration.sql').read_text()
FIX = (ROOT / 'corrective.sql').read_text()
EDGE = (ROOT / 'index.ts').read_text()

class PushContract(unittest.TestCase):
    def test_private_tables_have_rls_and_no_public_grants(self):
        for table in ('push_subscriptions', 'push_outbox', 'push_deliveries'):
            self.assertIn(f'alter table public.{table} enable row level security', SQL)
            self.assertIn(f'revoke all on public.{table} from public, anon, authenticated', SQL)

    def test_new_order_payload_is_generic_admin_path_and_token_free(self):
        self.assertIn("'body', 'Um novo pedido chegou. Toque para abrir o painel.'", SQL)
        self.assertIn("'/admin.html?loja='", SQL)
        for field in ('customer_name', 'phone', 'address', 'tracking_token', 'access_token'):
            self.assertNotIn(field, SQL.lower())
        self.assertIn("'order-created:' || new.id::text", SQL)

    def test_dispatch_audience_and_database_errors_are_checked(self):
        self.assertIn(".eq('store_id', event.store_id).eq('audience', 'store_admin')", EDGE)
        self.assertNotIn('platform_master` :', EDGE)
        self.assertNotIn("select('state')", EDGE)
        self.assertIn("select('state,attempts')", EDGE)
        for marker in ('subscription_lookup_failed', 'delivery_lookup_failed', 'delivery_record_failed', 'event_finalize_failed', 'claim_failed'):
            self.assertIn(marker, EDGE)

    def test_fencing_token_is_issued_checked_and_required_for_finalize(self):
        for marker in ('lease_token = gen_random_uuid()', 'lease_until = now() + interval', 'push_outbox_lease_is_current'):
            self.assertIn(marker, FIX)
        self.assertIn(".eq('lease_token', event.lease_token)", EDGE)
        self.assertIn(".eq('state', 'processing')", EDGE)
        self.assertIn('SKIP LOCKED', FIX.upper())

    def test_delivery_at_least_once_and_not_exactly_once(self):
        self.assertIn('at-least-once', EDGE)
        self.assertIn('not exactly-once', EDGE)

    def test_nonadmin_audiences_do_not_get_new_order(self):
        self.assertIn(".eq('audience', 'store_admin')", EDGE)
        # No query widening to master/waiter exists in this event dispatcher.
        self.assertNotIn('platform_master` :', EDGE)
        self.assertNotIn(".eq('audience', 'waiter')", EDGE)

if __name__ == '__main__':
    unittest.main(verbosity=2)
