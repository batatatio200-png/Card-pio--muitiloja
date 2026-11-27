from pathlib import Path
import unittest

TV = (Path(__file__).resolve().parents[1] / 'tv-screen.html').read_text()


class TvOrderPollBootContract(unittest.TestCase):
    def test_first_real_order_poll_runs_after_playlist_render(self):
        self.assertIn('if(settings.show_order_notifications){orderPoll=setInterval(pollOrders,2000)}', TV)
        self.assertNotIn('if(settings.show_order_notifications){pollOrders();orderPoll=setInterval(pollOrders,2000)}', TV)
        self.assertIn('},10000);render();if(settings?.show_order_notifications)pollOrders()}', TV)

    def test_demo_marker_is_filtered_out_of_change_signature(self):
        self.assertIn("const visibleItems=(itemResult.data||[]).filter(i=>!(i.item_type==='custom'&&i.title===TV_LIVE_DEMO_TITLE&&i.description===TV_LIVE_DEMO_TOKEN));", TV)


if __name__ == '__main__':
    unittest.main()
