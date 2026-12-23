from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class RokuRotationScheduleContract(unittest.TestCase):
    def test_additive_schema_and_owner_guarded_playlist_save(self):
        sql = (ROOT / "supabase/migrations/20261127074000_tv_terminal_rotation_and_schedules.sql").read_text().lower()
        for col in ("rotation_mode", "starts_on", "ends_on", "weekday_mask", "time_start", "time_end"):
            self.assertIn(col, sql)
        self.assertIn("save_store_tv_playlist_v2", sql)
        self.assertIn("public.is_store_admin(p_store_id)", sql)
        self.assertIn("rotation_mode in ('ordered','random')", sql)
        self.assertIn("grant execute", sql)

    def test_media_library_exposes_rotation_schedule_and_optional_assignment(self):
        js = (ROOT / "tv-media-library.js").read_text()
        self.assertIn("Ordem aleatória", js)
        self.assertIn("save_store_tv_playlist_v2", js)
        for key in ("starts_on", "ends_on", "weekday_mask", "time_start", "time_end"):
            self.assertIn(key, js)
        self.assertIn("Usar programação da loja", js)
        self.assertIn("playlist_id:x.value||null", js)
        self.assertIn("assign_store_tv_terminal_playlists", js)

    def test_roku_filters_by_schedule_shuffles_and_rechecks(self):
        scene = (ROOT / "components/SignageScene.brs").read_text()
        self.assertIn("playlistItemAvailableNow(scheduleRow)", scene)
        self.assertIn('GetDayOfWeek()', scene)
        self.assertIn('time_start,time_end', scene)
        self.assertIn('rotation_mode', scene)
        self.assertIn('shufflePlayOrder()', scene)
        self.assertIn('m.forcePlaylistReload = true', scene)
        self.assertIn('m.terminalPlaylistId <> "" and m.hasScheduleRules', scene)
        self.assertIn('or m.forcePlaylistReload', scene)

if __name__ == "__main__":
    unittest.main()
