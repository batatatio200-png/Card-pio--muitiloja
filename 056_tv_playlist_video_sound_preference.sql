-- Store an optional per-video audio preference for custom TV playlist items.
-- Default to muted so existing content remains unchanged and autoplay-safe.
ALTER TABLE public.store_tv_playlist_items
  ADD COLUMN IF NOT EXISTS sound_enabled boolean NOT NULL DEFAULT false;
