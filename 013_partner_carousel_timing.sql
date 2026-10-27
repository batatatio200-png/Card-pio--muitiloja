ALTER TABLE public.storefront_cards ADD COLUMN IF NOT EXISTS display_seconds integer NOT NULL DEFAULT 15;
ALTER TABLE public.storefront_cards ADD COLUMN IF NOT EXISTS advance_on_video_end boolean NOT NULL DEFAULT false;
ALTER TABLE public.storefront_cards DROP CONSTRAINT IF EXISTS storefront_cards_display_seconds_check;
ALTER TABLE public.storefront_cards ADD CONSTRAINT storefront_cards_display_seconds_check CHECK (display_seconds = 0 OR display_seconds BETWEEN 15 AND 300);
