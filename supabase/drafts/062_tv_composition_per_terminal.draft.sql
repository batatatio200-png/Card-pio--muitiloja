-- Draft only. Keep composition persistence separate from legacy store TV settings.
-- This table must be protected by RPCs; no direct anon client access.
CREATE TABLE IF NOT EXISTS public.store_tv_terminal_compositions (
  terminal_id uuid PRIMARY KEY REFERENCES public.store_tv_terminals(id) ON DELETE CASCADE,
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  layout jsonb NOT NULL DEFAULT '{"version":1,"modules":[]}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_tv_terminal_compositions_layout_object CHECK (jsonb_typeof(layout) = 'object'),
  CONSTRAINT store_tv_terminal_compositions_layout_version CHECK ((layout->>'version') = '1'),
  CONSTRAINT store_tv_terminal_compositions_modules_array CHECK (jsonb_typeof(layout->'modules') = 'array'),
  CONSTRAINT store_tv_terminal_compositions_module_limit CHECK (jsonb_array_length(layout->'modules') <= 30)
);

ALTER TABLE public.store_tv_terminal_compositions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.store_tv_terminal_compositions FROM anon, authenticated;

-- RPC design note (not implemented/applied in this draft):
-- Save is authenticated and must prove is_store_admin(store_id); terminal must
-- be active, paired, licensed and belong to that store. Validate each module's
-- type, id, numeric geometry, length-limited text, media URL and bounds before
-- upsert. Get is read-only and validates paired + active license + approved
-- published store. Use an explicit versioned payload, default-off gate, and
-- scoped terminal ID; never accept store_id or bypass RLS from the browser.
