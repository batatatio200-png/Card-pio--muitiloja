from pathlib import Path
import unittest

class TrackHomeLinkContract(unittest.TestCase):
    def test_valid_store_gets_a_home_card_menu_link_without_order_token(self):
        html = (Path(__file__).resolve().parents[1] / 'track.html').read_text()
        self.assertIn('id="returnToMenu"', html)
        self.assertIn('Voltar ao início do cardápio', html)
        self.assertIn("setReturnToMenu(order.store_slug)", html)
        self.assertIn("home.searchParams.set('loja',slug)", html)
        self.assertNotIn("home.searchParams.set('token'", html)
        self.assertIn("link.classList.remove('hidden')", html)

    def test_malformed_slug_keeps_link_hidden(self):
        html = (Path(__file__).resolve().parents[1] / 'track.html').read_text()
        self.assertIn("if(!/^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$/i.test(slug))", html)
        self.assertIn("link.removeAttribute('href')", html)

if __name__ == '__main__':
    unittest.main()
