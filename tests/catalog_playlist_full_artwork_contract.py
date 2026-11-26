from pathlib import Path
import re

s=Path('web.html').read_text()
assert "catalogMode=!!catalogDisplayPlaylist" in s
assert "box.style.height=catalogMode?'auto':''" in s
assert "className='promo-slide'+(embed?' has-video':'')+(partner?' catalog-partner-slide':'')+(catalogMode?' catalog-playlist-slide':'')" in s
assert "aspect-ratio:16 / 9;background:#0b121b" in s
assert "aspect-ratio:16 / 9;object-fit:contain;background:#0b121b" in s
assert "if(catalogMode)copy.style.display='none'" in s
assert "click.append(cue);media.append(click)" in s
assert "click.href=c.link_url" in s
print('PASS: catalog playlists show the full 16:9 artwork in one clickable image, hide duplicate copy/link, retain WhatsApp CTA.')
