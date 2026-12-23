-- DRAFT ONLY — not a numbered migration under supabase/migrations and not auto-applied.
-- Status: this exact privilege reduction was already applied manually only to TEST, project
-- ref ejsiymcevzdxeefptvmq (dashboard: Tio Batata TV Integration Test), on 2026-11-26,
-- after read-only inspection. Production project ref ghwzufzxshigdglyqksj was not touched.
-- This file documents a reproducible, idempotent TEST-only change; do not run it in production.
--
-- The single statement applied manually was exactly the following. Re-running this REVOKE is
-- idempotent: it removes only these grants from authenticated if they are still present.
-- It does not grant/revoke any other privilege or change other roles' grants.
REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE public.store_tv_licenses FROM authenticated;

-- Read-back verification: expected effective table privileges for authenticated after the
-- TEST-only change are DELETE/INSERT/SELECT/UPDATE=true and TRUNCATE/REFERENCES/TRIGGER=false.
-- Each row must return matches_expected=true. This query makes no database changes.
WITH expected(privilege, expected_granted) AS (
    VALUES
        ('DELETE', true),
        ('INSERT', true),
        ('SELECT', true),
        ('UPDATE', true),
        ('TRUNCATE', false),
        ('REFERENCES', false),
        ('TRIGGER', false)
)
SELECT privilege,
       expected_granted,
       has_table_privilege('authenticated', 'public.store_tv_licenses', privilege) AS actual_granted,
       has_table_privilege('authenticated', 'public.store_tv_licenses', privilege) = expected_granted AS matches_expected
FROM expected
ORDER BY privilege;
