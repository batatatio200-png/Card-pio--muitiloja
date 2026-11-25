ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS display_name text
    CHECK (display_name IS NULL OR length(btrim(display_name)) BETWEEN 1 AND 80),
  ADD COLUMN IF NOT EXISTS display_logo_url text
    CHECK (display_logo_url IS NULL OR display_logo_url ~ '^https://');
