from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JS = (ROOT / 'partner-carousel-slots.js').read_text()
APP = (ROOT / 'partner-ad-application.js').read_text()
WEB = (ROOT / 'web.html').read_text()

class PartnerInvitationContract(unittest.TestCase):
    def test_premium_home_slots_keep_their_exact_inventory_and_approval_gate(self):
        self.assertIn("slot_key: `home-featured-${i + 1}`", JS)
        self.assertIn("id: `invite-${slot.slot_key}`", JS)
        self.assertIn("paid.get(slot.slot_key) || (occupiedSlotKeys.has(slot.slot_key) ? null : invitationCard(slot))", JS)
        self.assertIn("/^paid-(home-featured-[1-5])$/", JS)
        self.assertIn('eligibleFeatured', JS)
        self.assertIn("if (unavailable) button.dataset.adUnavailable = 'true'", JS)
        self.assertIn('A consulta de disponibilidade falhou. Esta posição está indisponível no momento; nenhuma proposta foi enviada.', APP)

    def test_nearby_empty_state_does_not_render_demo_partner_cards(self):
        self.assertIn('function render(anchor)', JS)
        self.assertIn("if (existing) existing.remove()", JS)
        self.assertIn('return null;', JS)
        self.assertNotIn('partner-invitation-area', JS)
        self.assertNotIn('Sua empresa pode aparecer aqui', JS)
        self.assertNotIn('ESPAÇOS DEMONSTRATIVOS', JS)
        self.assertIn("db.rpc('get_qr_nearby_partners'", WEB)
        self.assertIn("window.PartnerCarouselSlots.render(anchor,slug,nearby);renderPartnerCarousel()", WEB)

    def test_application_remains_private_and_keyed_to_master_inventory(self):
        self.assertIn("document.addEventListener('click'", APP)
        self.assertIn('cta.dataset.adSlotKey', APP)
        self.assertIn('get_public_partner_ad_slots', APP)
        self.assertIn('x.slot_key===key', APP)
        self.assertIn('p_slot_key:key', APP)
        self.assertIn('Esta posição está fechada ou indisponível no momento', APP)
        self.assertIn('if(!match){msg.textContent', APP)

if __name__ == '__main__':
    unittest.main()
