from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
ADMIN = (ROOT / 'admin.html').read_text()
MIGRATION = (ROOT / 'supabase/migrations/20261127024500_tv_terminal_name_edit.sql').read_text()


class TvTerminalLocationContract(unittest.TestCase):
    def test_terminal_name_edit_is_scoped_to_admin_and_one_field(self):
        self.assertIn("textContent='Editar nome'", ADMIN)
        self.assertIn("rpc('rename_store_tv_terminal'", ADMIN)
        self.assertIn('p_terminal_id:t.id,p_terminal_name:name', ADMIN)
        self.assertIn('public.is_store_admin(v_store_id)', MIGRATION)
        self.assertIn('SET terminal_name=trim(p_terminal_name),updated_at=now()', MIGRATION)
        for field in ['store_id=', 'is_active=', 'license_id=', 'playlist_id=', 'paired_at=', 'pairing_token_hash=']:
            self.assertNotIn(field, MIGRATION.split('UPDATE public.store_tv_terminals', 1)[1].split('WHERE', 1)[0])

    def test_gps_and_cep_only_fill_until_explicit_location_save(self):
        self.assertIn("getElementById('tvUseCurrentLocation').onclick", ADMIN)
        self.assertIn('tvReverseGeocode(lat,lon)', ADMIN)
        self.assertIn('if(value)document.getElementById(id).value=value', ADMIN)
        self.assertIn("getElementById('tvCep').addEventListener('input'", ADMIN)
        self.assertIn('lookupTvCep(true)', ADMIN)
        self.assertIn("getElementById('saveTvLocation').onclick", ADMIN)
        self.assertIn("from('store_tv_settings').upsert(row,{onConflict:'store_id'})", ADMIN)
        gps = ADMIN.split("getElementById('tvUseCurrentLocation').onclick", 1)[1].split("getElementById('tvLookupCep').onclick", 1)[0]
        self.assertNotIn("from('store_tv_settings').upsert", gps)

    def test_location_save_is_separate_from_other_tv_preferences(self):
        self.assertIn('Salvar endereço e localização', ADMIN)
        self.assertIn("getElementById('saveTvLocation').onclick", ADMIN)
        self.assertIn("getElementById('saveTvSettings').onclick", ADMIN)
        loc = ADMIN.split("getElementById('saveTvLocation').onclick", 1)[1].split("let tvSettings={};", 1)[0]
        self.assertIn('latitude:', loc)
        self.assertIn('store_address:', loc)
        self.assertNotIn("getElementById('saveTvSettings').click()", loc)


if __name__ == '__main__':
    unittest.main()
