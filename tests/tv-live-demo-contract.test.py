from pathlib import Path
import re
import unittest

ROOT = Path(__file__).parent
PLAYER = (ROOT / "tv-screen.html").read_text()
ADMIN = (ROOT / "admin.html").read_text()
TITLE = "DEMONSTRAÇÃO INTERATIVA TV TIO BATATA"
TOKEN = "__tio_batata_tv_live_order_demo_v1__"


class LiveTvDemoContract(unittest.TestCase):
    def test_demo_has_store_scoped_explicit_marker_and_admin_only_toggle(self):
        self.assertIn(TITLE, PLAYER)
        self.assertIn(TOKEN, PLAYER)
        self.assertIn(TITLE, ADMIN)
        self.assertIn(TOKEN, ADMIN)
        self.assertIn(".eq('store_id',currentStore.id)", ADMIN)
        self.assertIn(".eq('store_id',store.id)", PLAYER)
        self.assertIn("confirm('Ativar a demonstração interativa", ADMIN)
        self.assertIn("delete().eq('store_id',currentStore.id)", ADMIN)

    def test_marker_is_not_rendered_as_playlist_item(self):
        self.assertRegex(PLAYER, re.compile(r"if\(item\.item_type==='custom'&&item\.title===TV_LIVE_DEMO_TITLE&&item\.description===TV_LIVE_DEMO_TOKEN\)continue;playlist\.push", re.S))
        self.assertIn("x.title==='DEMONSTRAÇÃO INTERATIVA TV TIO BATATA'&&x.description==='__tio_batata_tv_live_order_demo_v1__'", ADMIN)

    def test_real_order_poll_continues_during_demo_and_real_alerts_are_distinct(self):
        self.assertNotIn("clearInterval(orderPoll)", PLAYER)
        self.assertIn("if(!settings?.show_order_notifications)return", PLAYER)
        self.assertNotIn("isLiveOrderDemo||!settings", PLAYER)
        self.assertIn("PEDIDO REAL • NOVO", PLAYER)
        self.assertIn("PEDIDO REAL • PRONTO", PLAYER)
        self.assertIn("z-index:31", PLAYER)

    def test_synthetic_queue_is_dom_text_only_and_clearly_watermarked(self):
        self.assertIn("'RECEBIDO'", PLAYER)
        self.assertIn("'EM PREPARO'", PLAYER)
        self.assertIn("'PRONTO'", PLAYER)
        self.assertIn("CENÁRIO SINTÉTICO • NÃO ENVIADO À COZINHA • SEM COBRANÇA", PLAYER)
        self.assertIn("DEMONSTRAÇÃO • PEDIDO #D-00", PLAYER)
        # Demo stage renderer only changes the dedicated demo overlay, not orders.
        renderer = PLAYER.split("function renderLiveDemo()", 1)[1].split("async function syncLiveDemo()", 1)[0]
        self.assertNotIn("db.", renderer)
        self.assertNotIn("fetch(", renderer)

    def test_demo_poll_is_reversible_without_changing_real_poll_or_orientation(self):
        self.assertIn("liveDemoPoll=setInterval(syncLiveDemo,5000)", PLAYER)
        self.assertIn("orderPoll=setInterval(pollOrders,10000)", PLAYER)
        self.assertNotIn("resumeOrderPollQuietly", PLAYER)
        self.assertIn("document.body.classList.toggle('portrait',settings.orientation==='portrait')", PLAYER)
        self.assertIn(".portrait .live-demo-grid{grid-template-columns:1fr}", PLAYER)
        self.assertIn(".live-demo-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr))", PLAYER)
        self.assertNotIn("orientation:", PLAYER.split("async function syncLiveDemo()",1)[1].split("async function pollOrders()",1)[0])

    def test_default_settings_and_terminal_pairing_calls_remain(self):
        self.assertIn("if(settings.show_order_notifications){pollOrders();orderPoll=setInterval(pollOrders,10000)}", PLAYER)
        self.assertIn("get_store_tv_terminal_content", PLAYER)
        self.assertIn("get_tv_order_notifications", PLAYER)
        self.assertIn("customer_tv_screens", PLAYER)


if __name__ == "__main__":
    unittest.main(verbosity=2)
