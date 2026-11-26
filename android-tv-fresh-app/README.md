# Fresh Android TV app — secure programming adapter stage (draft)

This is a separate Android application (`com.tiobatata.tv.fresh`); it does not modify or recover the installed legacy app. It is not yet an operational player and does not load the configured program from a backend.

## Safe progress in this increment

- Adds a small read-only `StoreProgrammingSource` boundary and immutable app-side `StoreProgramming`/slide model. The model is a UI/presentation shape, **not** a claimed server response schema.
- The only implementation, `UnconfiguredStoreProgrammingSource`, returns `SECURE_READ_API_NOT_CONFIGURED`; it does not make a network call or return fixture data. The screen reports why the program remains unavailable.
- The interface accepts no terminal UUID, store slug, API URL, WebView state, or caller-supplied credential. A future implementation must authenticate natively and be wired only after the backend contract is reviewed.
- Existing source-contract tests still enforce the blocked default. Added a pure native schedule resolver model with JVM tests; it cannot fetch data, establish device proof, or authorize itself.

## Contract audit and decision needed

The current `tv-screen.html` has two distinct data paths. Its legacy `?terminal=<uuid>` path calls `get_store_tv_terminal_content(p_terminal_id uuid)`. Migration `052_tv_terminal_license_runtime_check.sql` defines that function as `SECURITY DEFINER`, grants execution to `anon` and `authenticated`, and updates `store_tv_terminals.last_seen_at`; migration 053 continues the same UUID-only lookup and returns store ID/slug/license ID. They check paired/active terminal, active license and approved/published store, but do not prove possession of a device credential, bind a screen, or return a schedule. **Neither legacy RPC is suitable for the fresh app or used by it.**

The separate `?tela=<screen_slug>` path in the web player reads `customer_tv_screens`, `customer_tv_screen_playlists`, `customer_tv_schedule_slots`, `customer_tv_playlists`, `customer_tv_playlist_items`, and (for product slides) `products` with the browser's Supabase publishable key. It resolves a scheduled playlist and renders ordered items, but the inspected client code does not prove that the requested screen is the one assigned to the active Android terminal/license. The current repository has no checked-in table DDL for those `customer_tv_*` schedule tables, so their exact shape, RLS, assignment constraints, and overlap rules cannot be safely implemented from the client query alone.

**Read-only project/catalog check (2026-11-25):** TEST is Supabase project ref `ejsiymcevzdxeefptvmq`, dashboard name **Tio Batata TV Integration Test**. A read-only `information_schema.columns` SELECT for `customer_tv_%` across schemas returned **0 rows** there. Production is the separate project ref `ghwzufzxshigdglyqksj`, dashboard name **Cardápio -muitilojas**; `config.js` points the app at this production ref. The same all-schema catalog SELECT returned **0 rows** in production; its `public` Table Editor search also returned no `customer_tv` results, and its PostgREST public catalog exposes no `customer_tv_*` paths. Thus no authoritative schedule schema exists in either checked project. The TEST project's own branch label `main Production` does not make it the production project; check project ref every time. See `SCHEMA-DISCOVERY-CHECKLIST.md` and the read-only query pack in `supabase/drafts/customer_tv_schema_discovery.draft.sql` for exact results, queries, and the TEST-only next-step gate. No screen/device/schedule rows were queried.

The new schema discovery file is also comments-only: no relation names/columns or executable migration are invented while the authoritative schedule schema is absent.

The binding blocker remains unresolved: no authoritative `customer_tv_*` DDL or durable same-store terminal/license-to-scheduled-screen relation was discoverable in the checked-in migrations or the TEST catalog query. Accordingly, no network endpoint or native backend adapter is shipped; the secure source stays unconfigured and fail-closed.

A concise operator gate for completing catalog discovery and later proposing a **TEST-only** migration is in `SCHEMA-DISCOVERY-CHECKLIST.md`. First run catalog queries A–E against TEST, review actual keys/RLS/function grants and schedule semantics, then draft and get explicit authorization for a TEST-only migration. Production remains out of scope.

A comment-only, unapplied proposal is in `supabase/drafts/062_tv_android_programming_read_contract.draft.sql`. It specifies explicit admin binding of an existing active paired terminal/license to an existing same-store screen; a Keystore signing key and verified hardware-backed attestation; one-use expiring nonce/signature proof on every read; live checks of terminal, license, store, screen, and key status; and typed EMPTY/revoked behavior that clears stale content. It also documents that the current license table has no expiry column. The proposal is not a migration, RPC, Edge Function, or live backend change.

`ScheduleResolver` and its JUnit tests model a future **already-verified server snapshot** only: require verified proof and unused/unexpired challenge; reject unpaired/inactive terminal, inactive/expired license/key, inactive/unassigned screen, and cross-store binding; select the single current schedule slot before the ordered active-link fallback used by the web player; fail closed on overlapping slots; and produce EMPTY rather than stale/fallback content when no schedule or no active items exist. This native model deliberately has no HTTP, Supabase, key/attestation, or terminal/slug input and is not connected to `StoreProgrammingSource`.

Before a real adapter can be implemented, the backend must:

1. Add/review authoritative TEST migrations for the `customer_tv_*` schedule tables and a durable terminal/license-to-screen binding, preserving the existing terminal, license and program.
2. Implement the secure Edge Function and device-key enrollment/revocation lifecycle in isolated TEST. Never grant native clients the legacy UUID RPC as fallback.
3. Confirm on a disposable Android TV whether hardware-backed Keystore key attestation is available and can be verified by the chosen backend. If not, leave pairing/playback blocked and decide on an equally strong reviewed proof design.
4. Test the real store/admin/screen/schedule fixtures end-to-end in TEST, including expiry, revocation, replay, empty schedule, stale-cache clearing, and schedule transition, before any production or in-use TV work.

## Build and validation

With JDK 17 and Android SDK platform 35:

```sh
gradle --no-daemon :app:assembleDebug
gradle --no-daemon :app:testDebugUnitTest
python3 tests/fresh-install-contract.py
python3 tests/native-schedule-contract.py
```

The repository workflow uses Gradle 8.9, JDK 17, and Android SDK 35. No APK is a release artifact.

## Still blocked

No programming is fetched or displayed yet; the TV app remains on a fail-closed status screen. There is no authenticated native backend adapter, schedule refresh/revocation handling, video/image renderer, target-device test, or production integration. Do not install this draft on the user's existing TV, use production backend for experimentation, or alter any TV/terminal/license/schedule. Backend schema/Edge Function review and disposable hardware attestation verification must precede implementation of a real adapter.
