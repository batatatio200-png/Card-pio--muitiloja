# Android TV schema discovery / TEST-only migration gate

## What was verified (read-only, 2026-11-25)

- **TEST project:** Supabase ref `ejsiymcevzdxeefptvmq`, dashboard name **Tio Batata TV Integration Test**. In its SQL Editor, ran only a `SELECT` from `information_schema.columns` for `customer_tv_%` across schemas. Result: **0 rows**. No screen/schedule row data was queried.
- **Production project:** Supabase ref `ghwzufzxshigdglyqksj`, dashboard name **Cardápio -muitilojas**. The same read-only `information_schema.columns` query returned **0 rows** across schemas; Table Editor search in schema `public` returned no `customer_tv` results; its read-only PostgREST OpenAPI catalog also exposes no `customer_tv_*` relations. The repository `config.js` points the current web player at this production project.
- The TEST project's own database branch is labeled `main Production`; this is **not** the separate production project. Always select/check the project ref, not only the branch label.
- Repository history and current TV player identify these client-side names: `customer_tv_screens`, `customer_tv_screen_playlists`, `customer_tv_schedule_slots`, `customer_tv_playlists`, `customer_tv_playlist_items`. Their actual DDL, constraints, ownership, RLS, and durable terminal/license binding remain unverified.
- No Supabase migration/write, deploy, terminal/license/screen/schedule modification, or device action was performed. Native source remains fail-closed.

## Operator steps before any TEST migration

1. Open the TEST project and verify ref `ejsiymcevzdxeefptvmq` and dashboard title **Tio Batata TV Integration Test**. Never infer TEST from the `main Production` branch label.
2. Run the read-only catalog queries A–E in `supabase/drafts/customer_tv_schema_discovery.draft.sql` in TEST. Save/export only query results containing schema metadata (no customer or device rows). Confirm whether any relevant relation exists outside `public`.
3. Review the catalog output and the repository `tv-screen.html` queries together. Record authoritative relation names, exact columns/types, keys/FKs, unique/check constraints, RLS policies, routine definitions/grants, schedule ordering/time-zone semantics, and item/media fields. If any object is absent/ambiguous, stop; do not guess names or create replacement programming.
4. Design a separate, reviewed, **TEST-only** migration for a durable same-store binding from the existing paired terminal and its active license to one existing scheduled screen. Preserve existing IDs and programming. Include server-only device proof, revocation, single-use challenge/expiry, and a read-only resolved schedule result with an explicit empty state/expiry. Do not add client-visible secrets or authorize by UUID/slug/URL.
5. Before applying that migration, obtain explicit authorization and re-verify the selected project ref is `ejsiymcevzdxeefptvmq`. Apply only in TEST; never run it in `ghwzufzxshigdglyqksj` (production). Test with disposable synthetic rows only, then verify rollback/deletion plan before fixture creation.
6. Keep the Android app blocked until backend security review, challenge/replay/revocation/expiry/empty-schedule tests, and a disposable-device Keystore-attestation capability check pass. No install or pairing on the in-use TV.

The accompanying SQL file is a commented discovery/design draft, not a runnable migration. There is intentionally no fabricated DDL or endpoint in this PR.
