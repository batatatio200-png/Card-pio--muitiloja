from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'supabase/migrations/20261127033500_waiter_guest_ready_push.sql').read_text()
WAITER = (ROOT / 'waiter.html').read_text()
INVITES = (ROOT / 'waiter-admin.html').read_text()
ADMIN = (ROOT / 'admin.html').read_text()


class WaiterInstallAndPushContract(unittest.TestCase):
    def test_push_subscription_is_bound_to_active_hashed_guest_invite(self):
        self.assertIn('CREATE TABLE IF NOT EXISTS public.waiter_guest_push_subscriptions', SQL)
        self.assertIn("w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL", SQL)
        self.assertIn("s.approval_status='approved' AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE", SQL)
        self.assertIn('REVOKE ALL ON public.waiter_guest_push_subscriptions FROM PUBLIC,anon,authenticated', SQL)
        self.assertIn('GRANT EXECUTE ON FUNCTION public.register_waiter_guest_push_subscription(text,text,jsonb) TO anon,authenticated', SQL)
        self.assertIn('unregister_waiter_guest_push_subscription', SQL)

    def test_push_only_notifies_assigned_or_explicitly_released_ready_orders(self):
        self.assertIn("IF NEW.status<>'ready' THEN RETURN NEW; END IF;", SQL)
        self.assertIn('NEW.assigned_waiter_guest_id', SQL)
        self.assertIn('NEW.waiter_pool_released_at IS NOT NULL', SQL)
        self.assertIn('orders_waiter_ready_web_push', SQL)
        self.assertIn('AFTER INSERT OR UPDATE ON public.orders', SQL)
        self.assertNotIn('AFTER INSERT OR UPDATE OF status', SQL)
        self.assertIn("'title','Pedido pronto para retirar'", SQL)
        self.assertIn("'url','/waiter.html?loja='||v_slug", SQL)
        self.assertNotIn('customer_name', SQL)
        self.assertNotIn('customer_phone', SQL)

    def test_waiter_can_install_pwa_and_opt_in_to_notifications(self):
        self.assertIn('rel="manifest" href="/manifest-garcom.webmanifest"', WAITER)
        self.assertIn('id="installWaiterApp"', WAITER)
        self.assertIn('beforeinstallprompt', WAITER)
        self.assertIn('id="enableWaiterPush"', WAITER)
        self.assertIn("serviceWorker.register('/service-worker.js'", WAITER)
        self.assertIn("rpc('register_waiter_guest_push_subscription'", WAITER)
        self.assertIn("localStorage.setItem('zapia_waiter_access:'+slug,accessToken)", WAITER)

    def test_owner_has_main_screen_invite_shortcut_and_downloadable_qr(self):
        self.assertIn('id="waiterQuickLink"', ADMIN)
        self.assertIn("waiterQuick.classList.toggle('hidden',!staffAdmin||!currentStore.table_service_enabled)", ADMIN)
        self.assertIn('Baixar QR do convite', INVITES)
        self.assertIn('new QRCode(qrWrap', INVITES)
        self.assertIn('Gerenciar garçons', ADMIN)


if __name__ == '__main__':
    unittest.main()
