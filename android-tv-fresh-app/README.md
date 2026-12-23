# Tio Batata TV — replacement Android TV shell

This is a separate installable Android app (`com.tiobatata.tv.fresh`) wrapping the existing pairing page and Web player. It does not replace the currently installed app. Since Android app preferences are package-scoped, this new package starts at the existing `/tv-pair.html` page unless it has previously saved a validated `/tv-screen.html` URL. A successfully completed pairing redirect is stored locally and reused on later launches; the app does not contain a terminal UUID or use a URL value as device authorization.

## What it does

- Uses the existing `/tv-pair.html` setup and `/tv-screen.html` player; no new server API, native playlist fetch, or synthetic player is active.
- Starts from the pair page on a fresh install, and remembers a paired player URL only after checking its HTTPS host, route, terminal UUID and store slug.
- Reuses the existing Web player behavior. This shell does not add stronger server-side device authentication or change limitations in the legacy player.
- Restricts top-level WebView navigation to the exact HTTPS origin; keeps the old embedded-media host allowlist, rejects TLS errors, disables mixed content, file/content access, arbitrary popups and web permissions.
- Uses landscape immersive mode, keep-screen-on, D-pad access to options, exit confirmation, and an optional boot launch disabled by default.
- Has a distinct package ID to allow side-by-side install during a future replacement test.

## Caution before device testing

A new package cannot read the old package's private saved URL, so the existing TV terminal URL is not migrated automatically. Opening the pair page and completing a new pairing may consume a license slot. Do not re-pair, release the existing slot, or uninstall the current app until the user is ready to install and test this app. Building the APK does not change the store, terminal, license or programming.

## Build and verification

GitHub Actions builds a debug APK, uploads it as an artifact, and runs the source and native schedule contract tests. CI build and source tests do not constitute physical Android TV validation. Confirm the real display, D-pad/pairing behavior and existing player on the device before calling it tested. The debug APK is unsigned for production distribution.
