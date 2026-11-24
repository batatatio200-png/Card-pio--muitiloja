from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]

class RegionalBannerAddonContract(unittest.TestCase):
 def test_addon_has_server_price_and_grant_snapshot_checks(self):
  sql=(ROOT/'supabase/migrations/20261124150000_regional_banner_addon.sql').read_text()
  self.assertIn('store_banner_addon_price numeric(12,2)',sql)
  self.assertIn('store_banner_addon_price_snapshot numeric(12,2)',sql)
  self.assertIn("NOT ('store_banner'=ANY(capabilities))",sql)
  self.assertIn("'store_banner'=ANY(capabilities)",sql)
  self.assertIn('price_snapshot',sql)
  self.assertIn('owner_save_regional_package_with_banner_addon',sql)
  self.assertIn('owner_create_regional_grant_from_package_with_banner_addon',sql)
  self.assertIn('owner_assign_regional_package_with_banner_addon',sql)
  self.assertIn('store_banner_addon_price_snapshot=NULL',sql)
  for fn in ('owner_save_regional_package_with_banner_addon','owner_create_regional_grant_from_package_with_banner_addon','owner_assign_regional_package_with_banner_addon'):
   self.assertIn('REVOKE ALL ON FUNCTION public.'+fn,sql)
   self.assertIn('GRANT EXECUTE ON FUNCTION public.'+fn+'(',sql)

 def test_master_offers_optional_banner_price_and_explicit_client_selection(self):
  html=(ROOT/'regional-master-admin.html').read_text()
  self.assertIn('id="packageBannerAddonPrice"',html)
  self.assertIn('id="grantBannerAddon"',html)
  self.assertIn('owner_save_regional_package_with_banner_addon',html)
  self.assertIn('owner_create_regional_grant_from_package_with_banner_addon',html)
  self.assertIn('owner_assign_regional_package_with_banner_addon',html)
  self.assertIn('grantBannerAddonPaid',html)
  self.assertIn('recebi e conferi o pagamento',html)
  self.assertIn('store_banner_addon_price_snapshot',html)
  self.assertIn('não da taxa única de adesão',html)
  self.assertIn('Confirmo que recebi e conferi o pagamento deste adicional',html)

 def test_banner_image_expands_to_intrinsic_image_not_crop(self):
  js=(ROOT/'offer-carousel.js').read_text()
  css=(ROOT/'origin-ui.css').read_text()
  self.assertIn('hero-card-has-image',js)
  self.assertIn('image.onerror',js)
  self.assertIn('height:auto; max-height:70vh; object-fit:contain',css)
  self.assertIn('.hero-card-has-image .sticky-partner-copy',css)
  self.assertIn('height:auto;',css)
  self.assertNotIn('object-fit:cover;',css.split('.hero-card-has-image .hero-image',1)[1].split('}',1)[0])

if __name__=='__main__': unittest.main()
