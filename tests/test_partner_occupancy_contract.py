from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JS = (ROOT / 'partner-carousel-slots.js').read_text()
WEB = (ROOT / 'web.html').read_text()
SQL = (ROOT / 'supabase/drafts/081_partner_ad_occupancy.draft.sql').read_text()

class PartnerOccupancyContract(unittest.TestCase):
    def test_unknown_occupancy_fails_closed_for_paid_slots(self):
        self.assertIn('let occupancyKnown = false', JS)
        self.assertIn('function setOccupiedSlots(value)', JS)
        self.assertIn('if (!occupancyKnown) return [...regular, ...FEATURED.map(slot => paid.get(slot.slot_key) || invitationCard(slot, true))]', JS)
        self.assertIn("if (unavailable) button.dataset.adUnavailable = 'true'", JS)
        self.assertIn('if(forceUnavailable)', (ROOT / 'partner-ad-application.js').read_text())
        self.assertIn('occupiedSlotKeys.has(slot.slot_key) ? null : invitationCard(slot)', JS)
        self.assertIn("occupiedSlotKeys.has('nearby-highlight')", JS)

    def test_nearby_demo_partner_area_is_removed_even_when_inventory_is_unknown(self):
        self.assertIn('function render(anchor)', JS)
        self.assertIn("if (existing) existing.remove()", JS)
        self.assertIn('return null;', JS)
        self.assertNotIn('addCta(body,', JS)
        self.assertNotIn('invitationSlots(', JS)

    def test_web_reads_partner_data_and_invocation_removes_any_stale_demo_section(self):
        self.assertIn("db.rpc('get_public_partner_ad_occupancy'", WEB)
        self.assertIn('Inventário de anúncios indisponível; convites ocultos', WEB)
        self.assertIn("window.PartnerCarouselSlots.render(anchor,slug,nearby);renderPartnerCarousel()", WEB)
        self.assertIn("db.rpc('get_qr_nearby_partners'", WEB)

    def test_public_rpc_returns_only_active_slot_keys_and_no_private_ad_fields(self):
        self.assertIn('RETURNS jsonb', SQL)
        self.assertIn('jsonb_agg(DISTINCT p.slot_key ORDER BY p.slot_key)', SQL)
        self.assertIn('p.is_active IS TRUE', SQL)
        self.assertIn('s.is_published IS TRUE', SQL)
        self.assertIn('GRANT EXECUTE ON FUNCTION public.get_public_partner_ad_occupancy(text) TO anon, authenticated', SQL)
        for private_field in ['email', 'business_name', 'creative_path', 'creative_url', 'payment_confirmed_at']:
            self.assertNotIn(private_field, SQL)

if __name__ == '__main__':
    unittest.main()
