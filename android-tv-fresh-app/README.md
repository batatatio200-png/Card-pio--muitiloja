# Fresh Android TV app — secure programming source (draft)

This is a separate Android application (`com.tiobatata.tv.fresh`), not a replacement or recovery of the installed TV app. It remains fail-closed and does not fetch programming.

## Actual programming model discovered

Read-only Supabase TEST catalog inspection (project `ejsiymcevzdxeefptvmq`, dashboard **Tio Batata TV Integration Test**) found the existing `public.store_tv_settings` + `public.store_tv_playlist_items` model. Settings are per-store; items are per-store and ordered with `sort_order`, with title/media/duration/active fields. No `customer_tv_*`, screen, separate playlist, or schedule-slot relations appeared in the enumerated TEST catalog. Thus the current web player's `?tela=` branch asks for missing relations and is the immediate schema mismatch. The actual schema supports store-level ordered active items, not scheduled screens/time slots. Full evidence and approval gate are in `SCHEMA-DISCOVERY-CHECKLIST.md`.

The source boundary is corrected to describe a future server-resolved store-program snapshot based on these verified relations. No direct native Supabase read is safe: the rows are public-readable for published stores, terminal UUID is not device proof, and legacy `get_store_tv_terminal_content(uuid)` is forbidden for native auth/fallback. The existing `UnconfiguredStoreProgrammingSource` still returns `SECURE_READ_API_NOT_CONFIGURED`.

`ScheduleResolver` and its JVM tests are an isolated hypothetical security/schedule model only; they are not connected to the source and are not evidence that schedule tables exist. Do not infer scheduled playlist support from these classes.

## Required next work (not authorized/applied here)

- Complete corrected read-only FK/unique constraints and TV routine definition/grant inspection in TEST.
- Review a server-only, device-key/nonce-authenticated Edge Function that derives store from the authenticated terminal; rechecks terminal/license/store on every request and returns settings plus active items ordered by `sort_order,id`.
- Decide whether scheduled slots are a real requirement; add their schema only after product approval and a separate reviewed TEST migration.
- Implement/test endpoint in isolated TEST after explicit approval. No production, pairing, terminal/license writes or device install.

No Supabase write/deploy or device action occurred. This is a programming-source blocker fix in design/tests, not an operational player or release.
