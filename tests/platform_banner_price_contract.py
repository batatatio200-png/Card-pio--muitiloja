from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class PlatformBannerPriceContract(unittest.TestCase):
    def test_price_is_a_nullable_nonnegative_per_banner_db_value(self):
        sql = (ROOT / '20261124160000_platform_banner_price_amount.sql').read_text()
        self.assertIn('ADD COLUMN IF NOT EXISTS price_amount numeric(12,2)', sql)
        self.assertIn('price_amount IS NULL OR (price_amount >= 0 AND price_amount <= 99999999.99)', sql)

    def test_master_editor_reads_edits_and_saves_each_banner_price(self):
        html = (ROOT / 'platform-admin.html').read_text()
        self.assertIn('id="platformBannerPrice"', html)
        self.assertIn('price_amount', html)
        self.assertIn('price_amount:priceAmount', html)
        self.assertIn('money(item.price_amount)', html)
        self.assertIn('priceAmount<0', html)
        self.assertIn('priceAmount>99999999.99', html)

    def test_only_platform_banners_with_their_own_price_show_price_badge(self):
        carousel = (ROOT / 'offer-carousel.js').read_text()
        self.assertIn('card.platform_banner && card.price_amount !== null', carousel)
        self.assertIn("currency: 'BRL'", carousel)
        self.assertIn("className = 'hero-price'", carousel)
        self.assertIn('price_amount:b.price_amount', (ROOT / 'web.html').read_text())
        self.assertIn('price_amount,sort_order,is_active', (ROOT / 'web.html').read_text())

    def test_tracking_banner_query_carries_value_for_same_shared_carousel(self):
        js = (ROOT / 'track-entry-ui.js').read_text()
        self.assertIn('price_amount,sort_order,is_active', js)
        self.assertIn('price_amount: row.price_amount', js)

if __name__ == '__main__':
    unittest.main()
