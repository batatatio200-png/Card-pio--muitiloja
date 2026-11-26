# Fresh Android TV app — secure programming adapter stage (draft)

This is a separate Android application (`com.tiobatata.tv.fresh`); it does not modify or recover the installed legacy app. It is not yet an operational player and does not load the configured program from a backend.

## Safe progress in this increment

- Adds a small read-only `StoreProgrammingSource` boundary and immutable app-side `StoreProgramming`/slide model. The model is a UI/presentation shape, **not** a claimed server response schema.
- The only implementation, `UnconfiguredStoreProgrammingSource`, returns `SECURE_READ_API_NOT_CONFIGURED`; it does not make a network call or return fixture data. The screen reports why the program remains unavailable.
- The interface accepts no terminal UUID, store slug, API URL, WebView state, or caller-supplied credential. A future implementation must authenticate natively and be wired only after the backend contract is reviewed.
- Adds six source-contract tests for the blocked default, separation from the legacy app/network route, adapter boundary, and local model constraints. The existing Gradle workflow compiles the app and runs these checks.

## Contract audit and decision needed

The current `tv-screen.html` has two distinct data paths. Its legacy `?terminal=<uuid>` path calls `get_store_tv_terminal_content(p_terminal_id uuid)`. Migration `052_tv_terminal_license_runtime_check.sql` defines that function as `SECURITY DEFINER`, grants execution to `anon` and `authenticated`, and updates `store_tv_terminals.last_seen_at`; it checks active/paired terminal and active license, but does not prove possession of a device secret. It returns the store ID/slug, not an assigned scheduled screen or programming. **This UUID-only RPC is explicitly not used by the fresh app.**

The separate `?tela=<screen_slug>` path in the web player reads `customer_tv_screens`, `customer_tv_screen_playlists`, `customer_tv_schedule_slots`, `customer_tv_playlists`, `customer_tv_playlist_items`, and (for product slides) `products` with the browser's Supabase publishable key. It resolves a scheduled playlist and renders ordered items, but the inspected client code does not prove that the requested screen is the one assigned to the active Android terminal/license. The relevant screen-table migrations/auth policies are not established in this branch's checked-in contract, so this cannot yet be treated as a safe native route.

Before implementing the network adapter, the backend must explicitly decide and review:

1. **Terminal-to-screen binding:** which durable relation maps an already-paired `store_tv_terminals` row/license to exactly one existing `customer_tv_screens` row (and existing schedule), preserving the current terminal, store, license, and program rather than creating a replacement or choosing by slug.
2. **Native proof and read API:** how the TV obtains a device credential during the approved pairing/recovery ceremony, how it is stored/rotated/revoked, and which fixed HTTPS read-only endpoint/RPC validates that proof on every bootstrap/refresh. The route must not authorize by UUID, store slug, or URL parameter and must not mutate `last_seen_at` as a side effect of a read.
3. **Resolved response contract:** exact versioned payload for the authenticated screen/program and current schedule result (including empty/no-active schedule), allowed media fields/URLs, expiry/revocation behavior, and server-side validation of active terminal/license/screen. Only after this is defined can a mapper populate `StoreProgramming` and native playback be implemented safely.

## Build and validation

With JDK 17 and Android SDK platform 35:

```sh
gradle --no-daemon :app:assembleDebug
python3 tests/fresh-install-contract.py
```

The repository workflow uses Gradle 8.9, JDK 17, and Android SDK 35. No APK is a release artifact.

## Still blocked

No programming is fetched or displayed yet; the TV app remains on a fail-closed status screen. There is no authenticated native backend adapter, schedule refresh/revocation handling, video/image renderer, target-device test, or production integration. Do not install this draft on the user's existing TV, use production backend for experimentation, or alter any TV/terminal/license/schedule. A backend contract review and, if needed, synthetic-only TEST validation must precede implementation of a real adapter.
