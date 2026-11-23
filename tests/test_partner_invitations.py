from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
JS = (ROOT / 'partner-carousel-slots.js').read_text()
APP = (ROOT / 'partner-ad-application.js').read_text()
WEB = (ROOT / 'web.html').read_text()

class PartnerInvitationContract(unittest.TestCase):
    def test_each_top_slot_has_exact_keyed_invitation_and_paid_slot_suppression(self):
        self.assertIn("slot_key: `home-featured-${i + 1}`", JS)
        self.assertIn("id: `invite-${slot.slot_key}`", JS)
        self.assertIn("paid.get(slot.slot_key) || (occupiedSlotKeys.has(slot.slot_key) ? null : invitationCard(slot))", JS)
        self.assertIn("/^paid-(home-featured-[1-5])$/", JS)
        self.assertIn("button.dataset.adSlotKey = slotKey", JS)
        self.assertIn("`home-featured-${match[1]}`", JS)
        self.assertIn("new root.MutationObserver(decorateFeaturedCarousel)", JS)
        self.assertIn("eligibleFeatured(storefrontCards)", WEB)
        self.assertIn("await loadApprovedPartnerAds();await loadPartnerInvitations()", WEB)
        self.assertIn("if (unavailable) button.dataset.adUnavailable = 'true'", JS)
        self.assertIn("A consulta de disponibilidade falhou. Esta posição está indisponível no momento; nenhuma proposta foi enviada.", APP)

    def test_each_nearby_invitation_uses_single_nearby_inventory_with_category_context(self):
        self.assertIn("addCta(body, 'nearby-highlight', slot.category", JS)
        self.assertIn("Todos estes convites usam a mesma posição única de parceiros próximos", JS)
        self.assertIn("if (!occupancyKnown) return SLOTS", JS)
        self.assertIn("const categories = new Set(real.map(p => norm(p.category)))", JS)
        self.assertIn("real.some(p => p.slot_key === 'nearby-highlight' || p.paid_placement === true)", JS)
        self.assertIn('single Master inventory key nearby-highlight', JS)
        self.assertIn("db.rpc('get_qr_nearby_partners'", WEB)

    def test_application_has_no_global_cta_and_preselects_exact_slot_or_explains_closed(self):
        self.assertNotIn("textContent='Anuncie aqui';cta.style", APP)
        self.assertNotIn("anchor.insertAdjacentElement('afterend',cta)", APP)
        self.assertIn("document.addEventListener('click'", APP)
        self.assertIn("cta.dataset.adSlotKey", APP)
        self.assertIn("get_public_partner_ad_slots", APP)
        self.assertIn("x.slot_key===key", APP)
        self.assertIn("p_slot_key:key", APP)
        self.assertIn('Esta posição está fechada ou indisponível no momento', APP)
        self.assertIn("if(!match){msg.textContent", APP)

    def test_invitations_are_tio_batata_only_and_no_inventory_or_pricing_is_seeded(self):
        self.assertIn("if (norm(storeSlug) !== 'tio-batata') return []", JS)
        self.assertIn("if (!occupancyKnown) return SLOTS", JS)
        self.assertIn("if (!targetStoreEnabled) return active", JS)
        self.assertNotRegex(JS, r'asking_price\s*[:=]\s*\d')
        self.assertNotRegex(JS, r'is_available\s*[:=]\s*true')
        self.assertNotIn('Anuncie aqui', WEB)

if __name__ == '__main__':
    unittest.main()
