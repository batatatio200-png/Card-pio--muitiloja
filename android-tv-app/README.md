# Tio Batata TV — Android foundation (phone/tablet + Android TV)

One Android app project/package with two device profiles, not a deployed product integration. The current functionality is intentionally narrow: Android TV opens the existing legacy web player `https://tio-batata-cardapio.netlify.app/tv.html` in kiosk mode; phone/tablet shows a clear unavailable/integration-required state. **The mobile ADM, TV-management screens, pairing UI, composition editor and save/preview workflows are not implemented or accessible in this PR.** Do not interpret them as available just because related web drafts exist.

## Build

Open `android-tv-app/` in Android Studio with JDK 17 and Android SDK 35. The recovery lab is built only with `:app:assembleInternalTestDebug`; unit tests use `:app:testInternalTestDebugUnitTest`, and release safety is checked with `:app:testInternalTestReleaseUnitTest :app:assembleInternalTestRelease`. Ordinary debug and every release variant keep the recovery flag off and the endpoint blank. Debug APKs are not signed for release. The editing environment may lack Java/Gradle/Android SDK; in that case no local Android build has been verified.

## Existing-terminal recovery — isolated TEST prototype only

- The D-pad screen is reachable only from first-install onboarding on Android TV; it is not added to the mobile profile. A valid legacy player URL still takes the in-place migration path without interruption.
- Only the explicit `internalTestDebug` variant may call the fixed TEST Supabase endpoint. It has a distinct `.recoverytest` Android application ID so it cannot overwrite the normal app. It uses POST JSON, TLS hostname verification, fixed Netlify `Origin`, bounded bodies/timeouts, strict response validation, a physical-screen-only 10-digit code, a five-minute expiry and roughly three-second polling. Secrets/codes are never put in URLs or logs.
- A validated approval restores only the missing local secret to Android Keystore. Resuming the actual player/program is not integrated; the screen says so and stops instead of silently starting a new pairing flow.
- This is not ready for installation/use with a real TV. The API/backend deployment and admin approval UI (PR #148) must be merged, deployed and verified in the isolated test project first. Any CI artifact is explicitly test-only and untested on hardware.

## Device profile behavior

- `android.software.leanback` is optional (`required=false`), so phones/tablets remain installable. The app advertises standard launcher and Leanback launcher entries.
- The app detects a TV using the current UI mode or Leanback feature. Only the TV profile requests landscape, holds `FLAG_KEEP_SCREEN_ON` while active, enters immersive full-screen mode, suppresses app-level Back navigation, and renders the legacy player with D-pad-focusable onboarding/retry controls. No runtime permission is needed to keep the display awake; it is not held by phone/tablet profile.
- First TV launch shows a D-pad-accessible onboarding with an opt-in for best-effort start after `BOOT_COMPLETED`. The manifest declares `RECEIVE_BOOT_COMPLETED` (no runtime permission dialog); it is not requested or activated on phones/tablets. Android TV/firmware/OEM may restrict background activity launches or expose proprietary autostart settings, so the receiver is best-effort and must be tested on each target device. It does not guarantee launch after power-on. There is no notifications feature in this foundation, so no Android 13+ notification permission is requested. No microphone, camera, location, or generic runtime permission is requested.
- `WebSettings.mediaPlaybackRequiresUserGesture=false` only removes the WebView's user-gesture requirement; it cannot override browser/provider autoplay policies. Existing legacy player embeds request autoplay muted and expose provider controls. Native script also attempts muted autoplay for same-origin HTML5 `<video>` elements, retries after rejection, then shows a D-pad-accessible explicit retry. The user can unmute through the video provider's own controls; audible autoplay is not promised, and cross-origin embed play state is not observable to the app.
- Full immersive mode and handling the app's Back key do not prevent the user from leaving with Home, Settings, or system controls. A stronger dedicated kiosk requires device-owner provisioning/lock-task allowlisting or a managed launcher configured on the device; this foundation does not force lock task or pretend a runtime permission can enable it. Physical target-TV validation is required.
- On phone/tablet the intended future role is touch-first ADM/control of TVs and editing/previewing their composition. That role is a planned architecture, **not an implemented app feature** in this PR; its present screen states that secure integration is pending and has no fake save controls.
- In a future mobile ADM profile, use touch-sized controls and responsive layouts; don't impose TV landscape/immersive policies on handhelds. TV playback remains a focused D-pad/kiosk experience. Both profiles must keep the same strict WebView/origin security policy when a WebView is used.

## Layer boundaries and security baseline

`MainActivity` selects a presentation profile and hosts views; `PlayerViewModel` owns UI state/retry; `PlayerRepository` owns the fixed legacy entry URL and navigation decision; `PlayerWebViewClient` enforces WebView navigation/error behavior; `OriginBoundCredentialBridge` is the narrow origin-scoped message interface; `SecretVault` owns encrypted credential storage; `SecurityRules` validates exact URL/UUID/secret formats. TV composition APIs, pairing endpoints, and credentials are not active integrations.

- Only exact HTTPS origin `https://tio-batata-cardapio.netlify.app` may navigate (port default/443 only). Cleartext is disabled; Safe Browsing on; mixed content/files/access/popups/WebView permissions denied; TLS failures cancel/fail closed.
- The native bridge is installed only in TV WebView when AndroidX supports `WEB_MESSAGE_LISTENER`, scoped to the exact origin and main frame; secret reads are further restricted to the exact `/tv-screen.html` top-level document with a single `terminal` query parameter matching the requested UUID. A document-start adapter exposes read-only `getDeviceSecret` and explicitly local-only `revokeLocal` methods to that page before its own scripts run. Messages are size-limited and validate terminal UUID. The vault uses Android Keystore AES-GCM; preferences contain ciphertext only. The trusted page can read its own device secret for the future token exchange, so this remains a trusted-page boundary rather than a secret-hidden/native-network bridge.
- `provisionDeviceSecret` is denied even for valid-shaped data, and the document-start adapter does not expose any write/provision method. This remains blocked until a genuine, server-authenticated, one-use pairing proof bound to the expected terminal is implemented and verified. No page-provided value is proof. Get/revoke are local vault operations only; revoke explicitly reports `serverRevocationRequested: false`, so it cannot be mistaken for remote revocation. Android backup and Android 12+ data extraction/transfer are disabled for secret-bearing app data.
- The composition feature flag must remain `false`. Draft pairing/composition SQL, functions, APIs, UI adapters, PR #50 and PR #51 are **draft/non-deployed**; this Android PR does not call them. Do not enable integration based on local UI behavior.

## Planned mobile ADM architecture (not present yet)

When real backend contracts are deployed and reviewed, add a handheld navigation shell for authenticated ADM, terminal list/status, securely authenticated pairing, composition editor, responsive preview and explicit save/version-conflict handling. Keep data/repository/network code separate from touch UI and from TV player; expose capability states so absent APIs never appear as successful operations. The mobile editor must use server-authoritative permissions, store terminal credentials only via the native vault, and report saves only after verified server success. Composition remains feature-gated off until the real endpoint, schema, auth, revocation, and target-device end-to-end tests all pass.

## Release gates

1. Define/deploy reviewed server pairing endpoints authenticating the responsible ADM, issuing a one-use expiring proof bound to the expected terminal UUID, resistant to replay, plus server-side rotation/revocation. Implement verifier with a testable contract; do not bypass.
2. Match API/bridge contracts against real implementations from PR #50; implement and test mobile ADM/pairing only after secure auth is deployed. Verify origin binding on supported Android System WebView versions.
3. Integrate composition APIs and schemas from PR #51 only after review/deployment; keep feature flag false until end-to-end authorization, tenant/license gates, conflict behavior, privacy and rollback pass.
4. Run unit/instrumentation tests and test phone, tablet, and target Android TV hardware (touch, focus/D-pad/back, reconnect/offline/TLS, rotation, sleep/restart, responsive display, remote playback).
5. Configure signing/provenance securely and produce a signed release only after review. No APK is released by this foundation PR.

No production deployment, migration application, terminal pairing, TV configuration changes, order changes, or database operations are part of this source foundation.


### Pairing integration is not enabled

The Android app now installs a document-start adapter that maps `window.TV_DEVICE_CREDENTIALS.getDeviceSecret` to the origin-bound native message bridge on the existing trusted player route. It intentionally does not expose `.storeDeviceSecret`; `provisionDeviceSecret` is still rejected and `SecretVault.provision` remains disabled until the authenticated one-use server ceremony is reviewed and implemented. The PR #50 browser helper and secure pairing flow are still not integrated with the live player. Keep provisioning and release blocked until the contracts, trusted page, server proof/replay protection and revocation path have been reconciled and tested.
