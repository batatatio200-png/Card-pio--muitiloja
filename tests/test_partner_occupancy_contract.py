from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JS = (ROOT / 'partner-carousel-slots.js').read_text()
WEB = (ROOT / 'web.html').read_text()
SQL = (ROOT / 'supabase/drafts/081_partner_ad_occupancy.draft.sql').read_text()

class PartnerOccupancyContract(unittest.TestCase):
    def test_unknown_occupancy_fails_closed_and_known_occupied_slots_suppress_invites(self):
        self.assertIn('let occupancyKnown = false', JS)
        self.assertIn('function setOccupiedSlots(value)', JS)
        self.assertIn('if (!occupancyKnown) return [...regular, ...FEATURED.map(slot => paid.get(slot.slot_key) || invitationCard(slot, true))]', JS)
        self.assertIn('if (!occupancyKnown) return SLOTS', JS)
        self.assertIn("if (unavailable) button.dataset.adUnavailable = 'true'", JS)
        self.assertIn('if(forceUnavailable)', (ROOT / 'partner-ad-application.js').read_text())
        self.assertIn('occupiedSlotKeys.has(slot.slot_key) ? null : invitationCard(slot)', JS)
        self.assertIn("occupiedSlotKeys.has('nearby-highlight')", JS)

    def test_nearby_demo_cards_share_one_guarded_inventory_key(self):
        self.assertIn("addCta(body, 'nearby-highlight', slot.category", JS)
        self.assertIn('Todos estes convites usam a mesma posição única de parceiros próximos', JS)
        self.assertIn("occupiedSlotKeys.has('nearby-highlight')", JS)

    def test_web_reads_occupancy_before_render_and_repaints_carousel(self):
        self.assertIn("db.rpc('get_public_partner_ad_occupancy'", WEB)
        self.assertIn('Inventário de anúncios indisponível; convites ocultos', WEB)
        self.assertIn("if(!s){notice.textContent='Esta loja ainda não publicou o cardápio ou o link está incorreto.';if(slug==='tio-batata'){await loadApprovedPartnerAds();await loadPartnerInvitations()}return}", WEB)
        self.assertIn('window.PartnerCarouselSlots.render(anchor,slug,nearby);renderPartnerCarousel()', WEB)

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
