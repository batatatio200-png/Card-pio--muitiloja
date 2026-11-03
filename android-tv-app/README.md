# Tio Batata TV — Android source foundation

An unshipped Android TV/WebView foundation for the existing legacy player at `https://tio-batata-cardapio.netlify.app/tv.html`. It keeps that legacy web playback as the fallback. TV composition, device pairing APIs, terminal provisioning, and server integration are **not active or complete**.

## Build

Open `android-tv-app/` in Android Studio with JDK 17 and Android SDK 35, then run `:app:assembleDebug` (or `:app:testDebugUnitTest`). The debug APK is not signed for release and is not a release artifact. This source was not built in the editing environment if Java/Android SDK are unavailable.

## Security baseline

- Only HTTPS on the exact `tio-batata-cardapio.netlify.app` host is navigable; HTTP, subdomains, other ports, popups and TLS errors are rejected. Cleartext is disabled, Safe Browsing is enabled, and WebView permissions are denied.
- The bridge uses AndroidX WebMessageListener origin scoping and accepts main-frame messages only. Contract: JSON `{action, requestId, terminalId, secret?}`; responses echo `requestId`.
- AES-GCM/AndroidKeyStore vault code stores only ciphertext in private app preferences; key material is non-exportable. Secret input is validated as exactly 32 bytes in unpadded base64url. No secrets are logged.
- `provisionDeviceSecret` is deliberately denied, even for valid inputs. No existing server pairing response is currently securely bound to an expected terminal ID with a one-use authenticated ceremony. Do not enable it based on data supplied by the page. `getDeviceSecret` returns no credential until a separately reviewed provisioner exists. Revoke only clears the matching app-local record.

## Before any integration/release

1. Define and implement server pairing endpoints that authenticate the responsible ADM, return a one-use expiring response bound to the exact expected terminal UUID, resist replay, and rotate/revoke credentials server-side.
2. Bind provisioning to that verified response and expected terminal ID in native code; never trust a page-provided secret or terminal ID by itself. Add instrumentation/security tests and review origin-bound bridge behavior against supported Android System WebView versions.
3. Wire the currently draft web auth/player interfaces only after reviewing their API contracts against server implementation. Keep composition disabled until reviewed end-to-end.
4. Test on target Android TV devices, verify legacy fallback, remote-control focus, sleep/restart behavior, and safe recovery from offline/TLS errors.
5. Configure release signing securely, verify dependency/build provenance, produce and test a signed APK; do not distribute this debug scaffold.
