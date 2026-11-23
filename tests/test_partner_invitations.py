from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
JS = (ROOT / 'partner-carousel-slots.js').read_text()
WEB = (ROOT / 'web.html').read_text()

class PartnerInvitationContract(unittest.TestCase):
    def test_store_scope_originless_fallback_and_category_replacement(self):
        categories = re.findall(r"\{ id: '[^']+', category: '([^']+)'", JS)
        self.assertEqual(len(categories), 5)
        self.assertIn("if (norm(storeSlug) !== 'tio-batata') return []", JS)
        # With no origin or no partner results, all defined invitation slots remain visible.
        self.assertIn('return SLOTS.filter(slot => !categories.has(norm(slot.category)))', JS)
        self.assertRegex(WEB, r"if\s*\(slug\s*!==\s*'tio-batata'\s*\|\|\s*!window\.PartnerCarouselSlots\)")
        self.assertIn("p_store_slug:'tio-batata'", WEB)
        self.assertRegex(WEB, r"PartnerCarouselSlots\.render\(document\.getElementById\('partnerFeatureArea'\),slug,\[\]\);start\(\)")
        # The existing safe public RPC is the only source used for replacing a placeholder.
        self.assertIn("db.rpc('get_qr_nearby_partners'", WEB)
        self.assertIn("p.partner_type === 'hosted_store' || p.partner_type === 'external'", JS)
        self.assertIn("const xml = value => String(value).replace(/&/g, '&amp;')", JS)
        self.assertIn('${xml(slot.label)}', JS)
        # No city, distance, contacts, fabricated partner names, or CTAs in synthetic creatives.
        for forbidden in ['distance_km', 'telefone', 'whatsapp', 'cidade', 'Garantimos', 'Acessar parceiro']:
            self.assertNotIn(forbidden.lower(), JS.lower())

    def test_featured_real_carousel_stays_capped_at_five(self):
        self.assertIn('.slice(0, 5)', JS)
        self.assertIn('eligibleFeatured(storefrontCards)', WEB)

if __name__ == '__main__':
    unittest.main()
