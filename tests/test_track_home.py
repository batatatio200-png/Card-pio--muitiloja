from pathlib import Path
import unittest


class TrackHomeLinkContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.html = (Path(__file__).resolve().parents[1] / 'track.html').read_text()

    def test_link_opens_new_tab_and_keeps_tracking_and_pix_here(self):
        self.assertIn('id="returnToMenu"', self.html)
        self.assertIn('target="_blank" rel="noopener noreferrer"', self.html)
        self.assertIn('O acompanhamento do pedido e qualquer pagamento Pix pendente continuam disponíveis nesta aba.', self.html)

    def test_store_slug_and_qr_origin_are_validated_without_forwarding_tokens(self):
        self.assertIn("setReturnToMenu(order.store_slug,receipt)", self.html)
        self.assertIn("home.searchParams.set('loja',slug.toLowerCase())", self.html)
        self.assertIn("/^[a-z0-9][a-z0-9-]{0,49}$/i.test(origin)", self.html)
        self.assertNotIn("home.searchParams.set('token'", self.html)
        self.assertNotIn("home.searchParams.set('comanda'", self.html)

    def test_table_receipt_context_is_preserved_without_session_secret(self):
        self.assertIn("receipt&&receipt.fulfillment==='table'", self.html)
        self.assertIn("receipt.table_number", self.html)
        self.assertIn("home.searchParams.set('mesa',tableNumber)", self.html)
        self.assertIn("const receipt=await loadReceipt();setReturnToMenu(order.store_slug,receipt)", self.html)

    def test_malformed_slug_hides_link_and_hint(self):
        self.assertIn("link.classList.add('hidden');link.removeAttribute('href');hint.classList.add('hidden')", self.html)


if __name__ == '__main__':
    unittest.main()
