from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = (ROOT / 'supabase/migrations/20261127030000_shared_media_catalog_playlists.sql').read_text()
ADMIN = (ROOT / 'admin.html').read_text()
LIBRARY = (ROOT / 'tv-media-library.js').read_text()
WEB = (ROOT / 'web.html').read_text()
MASTER = (ROOT / 'platform-admin.html').read_text()


class SharedMediaCatalogPlaylists(unittest.TestCase):
    def test_each_uploaded_or_linked_media_gets_its_own_library_duration(self):
        self.assertIn('ADD COLUMN display_seconds integer NOT NULL DEFAULT 15', MIGRATION)
        self.assertIn('display_seconds BETWEEN 5 AND 300', MIGRATION)
        self.assertIn('tvPendingMediaList', LIBRARY)
        self.assertIn('data-pending-seconds', LIBRARY)
        self.assertIn('display_seconds:Number(item.display_seconds)', LIBRARY)
        self.assertIn('Defina um tempo inteiro entre 5 e 300 segundos para cada mídia.', LIBRARY)
        for field in ['tvYoutubeDuration', 'tvCanvaDuration']:
            self.assertIn('id="' + field + '"', LIBRARY)
        self.assertIn('data-save-media-duration', LIBRARY)
        self.assertIn('As playlists da TV e do cardápio que usam esta mídia foram sincronizadas.', LIBRARY)

    def test_tv_and_catalog_playlists_are_separate_but_use_shared_media(self):
        self.assertIn('CREATE TABLE IF NOT EXISTS public.store_catalog_playlists', MIGRATION)
        self.assertIn('CREATE TABLE IF NOT EXISTS public.store_catalog_playlist_items', MIGRATION)
        self.assertIn('media_id uuid NOT NULL REFERENCES public.store_tv_media(id)', MIGRATION)
        self.assertIn("rpc('save_store_tv_playlist'", LIBRARY)
        self.assertIn("rpc('save_store_catalog_playlist'", LIBRARY)
        self.assertIn('data-tv-tab="playlist"', ADMIN)
        self.assertIn('data-tv-tab="catalog"', ADMIN)
        self.assertIn('data-tv-page="catalog"', ADMIN)
        self.assertIn("pickerTarget==='catalog'", LIBRARY)
        self.assertIn("pickerTarget='tv'", LIBRARY)
        self.assertIn('Number(media.display_seconds)||15', LIBRARY)
        self.assertIn('Number(mediaRows.find(m=>m.id===x.media_id)?.display_seconds)', LIBRARY)
        self.assertNotIn('data-dur="${i}"', LIBRARY)
        self.assertIn('playlists da TV e do cardápio', LIBRARY)
        self.assertIn('pendingMediaFiles', LIBRARY)
        self.assertIn('Defina nome e tempo individualmente antes de salvar.', LIBRARY)

    def test_existing_catalog_assignments_are_migrated_to_separate_playlists(self):
        self.assertIn('source_tv_playlist_id', MIGRATION)
        self.assertNotIn('store_tv_terminals', MIGRATION)
        self.assertNotIn('store_tv_licenses', MIGRATION)
        self.assertIn('FROM public.catalog_display_playlist_assignments a', MIGRATION)
        self.assertIn('catalog_playlist_id=cp.id', MIGRATION)
        self.assertIn('master_set_catalog_display_playlist_v2', MIGRATION)
        self.assertIn('master_set_catalog_display_playlist_v2', MASTER)
        self.assertIn('catalog_playlists:Array.isArray(result.catalog_playlists)', MASTER)
        self.assertIn('p_catalog_playlist_id:select.value||null', MASTER)
        self.assertIn('IF v_result IS NOT NULL THEN RETURN v_result;', MIGRATION)
        self.assertIn('FROM public.store_catalog_playlist_items i JOIN public.store_tv_media m', MIGRATION)

    def test_public_menu_uses_catalog_playlist_duration_and_shared_media_source(self):
        self.assertIn('get_catalog_display_playlist', WEB)
        self.assertIn('item.source_type', WEB)
        self.assertIn('item.display_seconds', WEB)
        self.assertIn("item.play_mode||'seconds'", WEB)
        self.assertIn("!embed&&/^https:\/\//i.test(c.media_url||'')", WEB)


if __name__ == '__main__':
    unittest.main()
