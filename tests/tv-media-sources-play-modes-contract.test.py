from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = (ROOT / 'supabase/migrations/20261127014500_tv_media_sources_play_modes.sql').read_text()
LIBRARY = (ROOT / 'tv-media-library.js').read_text()
PLAYER = (ROOT / 'tv-screen.html').read_text()

class TvMediaSourcesAndPlayModes(unittest.TestCase):
    def test_youtube_sources_are_https_video_links_not_storage_uploads(self):
        self.assertIn("source_type text NOT NULL DEFAULT 'upload'", MIGRATION)
        self.assertIn("source_type='youtube' AND media_type='video' AND storage_path IS NULL AND file_size_bytes=0", MIGRATION)
        self.assertIn("mime_type='application/x-youtube'", MIGRATION)
        self.assertIn('youtube[.]com|m[.]youtube[.]com|youtu[.]be', MIGRATION)
        self.assertIn("source_type='canva' AND media_type='video'", MIGRATION)
        self.assertIn('canva[.]com/design/', MIGRATION)
        self.assertIn("u.protocol!=='https:'", LIBRARY)
        self.assertIn("['youtube.com','m.youtube.com','youtu.be'].includes(host)", LIBRARY)
        self.assertIn("source_type:'youtube'", LIBRARY)
        self.assertIn('Link do YouTube salvo na biblioteca', LIBRARY)
        self.assertIn('validCanvaUrl', LIBRARY)
        self.assertIn("source_type:'canva'", LIBRARY)
        self.assertIn('Link do Canva salvo na biblioteca', LIBRARY)
        self.assertIn('tvCanvaUrl', LIBRARY)
        self.assertIn('validCanvaUrl', LIBRARY)
        self.assertIn('Canva', LIBRARY)

    def test_uploads_stay_library_only_and_exported_capcut_video_can_be_selected(self):
        self.assertIn("store_tv_media').insert", LIBRARY)
        self.assertIn('Não foram adicionados a nenhuma playlist', LIBRARY)
        self.assertIn('exporte o arquivo em MP4 e selecione-o aqui', LIBRARY)
        self.assertIn('Importação automática do Canva depende de autorização da API', LIBRARY)
        self.assertIn('MAX_FILE_BYTES=50*1024*1024', LIBRARY)
        self.assertIn('liveRefreshTimer=setInterval(refreshVisiblePages,10000)', LIBRARY)
        self.assertIn('document.hidden||liveRefreshBusy', LIBRARY)
        self.assertIn('a.contains(document.activeElement)', LIBRARY)
        self.assertIn("store-tv-media').upload(path,file", LIBRARY)
        self.assertIn('liveRefreshTimer=setInterval(refreshVisiblePages,10000)', LIBRARY)
        self.assertIn('document.hidden||liveRefreshBusy', LIBRARY)
        self.assertIn("!a.contains(document.activeElement)", LIBRARY)

    def test_playlist_supports_duration_or_end_of_video_and_explicit_save(self):
        self.assertIn("play_mode text NOT NULL DEFAULT 'seconds'", MIGRATION)
        self.assertIn("play_mode IN ('seconds','until_end')", MIGRATION)
        self.assertIn("m.media_type<>'video'", MIGRATION)
        self.assertIn('Até o final do vídeo', LIBRARY)
        self.assertIn("play_mode:x.play_mode==='until_end'?'until_end':'seconds'", LIBRARY)
        self.assertIn("m.source_type!=='canva'?`<option value=\"until_end\"", LIBRARY)
        self.assertIn("rpc('save_store_tv_playlist'", LIBRARY)
        self.assertIn('data-mode="${i}"', LIBRARY)

    def test_tv_player_advances_on_native_video_end_and_youtube_end_event(self):
        self.assertIn('videoElement.onended=advancePlaylist', PLAYER)
        self.assertIn('ensureYouTubeApi()', PLAYER)
        self.assertIn('event.data===0', PLAYER)
        self.assertIn('enablejsapi', PLAYER)
        self.assertIn("x.play_mode||'seconds'", PLAYER)
        self.assertIn('assignedPlaylistSignature', PLAYER)
        self.assertIn('},10000);render()', PLAYER)

if __name__ == '__main__':
    unittest.main()
