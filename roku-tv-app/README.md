# Roku TV — isolated native player sandbox

**This branch now contains a usable local SceneGraph playlist demo, not a connected store TV.** The packaged `content/demo-playlist.json` drives native on-screen cards; each card has a bounded display duration, the sequence advances automatically, D-pad arrows move backward/forward, OK pauses/resumes, and OPTIONS toggles help. It is separate from `android-tv-app/` and does not use a WebView.

The demo is explicitly local-only. It shows fixture text, not a real store's programming or video. It makes no network request and uses no account, store identifier, terminal identifier, credential, pairing request, database, license or live order. No TEST or production service was contacted or written during this implementation.

## Why pairing and live programming remain blocked

I reviewed the current pairing/database contracts and draft PR #50 (`[DRAFT] Add secure authentication protocol for TV terminals`). The branch's legacy TV content RPC accepts a terminal UUID and returns store-scoped content; that UUID is an identifier, not a new-client authentication protocol. A Roku client must not use the legacy UUID-only path as its credential.

PR #50 deliberately requires native secure credential storage and refuses browser-storage fallback. Its secure pairing/auth Edge Function and SQL work is still draft/unapplied and was not exposed as a verified TEST endpoint in this task. PR #50 itself lists the missing native bridge and incomplete runtime/deployment validation as release blockers. The repository's Android TV directory has only Gradle metadata and a README, not an Android player/credential bridge that could be ported or treated as a protocol reference. Existing playlist behavior is visible in the web TV renderer, but it is a Supabase/browser implementation, not a documented/tested Roku API contract.

Roku documents that `roRegistry` is encrypted persistent storage ([official documentation](https://developer.roku.com/dev/docs/roregistry)). That property alone does not supply a verified device-secret generation, proof/HMAC/token protocol, server endpoint, revocation behavior or tenant/entitlement check. This demo does not invent or claim those contracts and does not store a device identity or secret. No production or TEST endpoint has been enabled or called, no pairing has been requested, and no license has been consumed.

**Not implemented:** account login, one-time server-authorized pairing, server-issued/revocable credentials, live store programming, clock/weather/orders, images/video/network media, and synchronization with Android TV. Live compatibility must wait for a reviewed TEST-only endpoint contract, an implementation that proves native crypto and storage behavior on Roku, server-side entitlement/revocation validation, and physical-device testing. The legacy public RPC must not be used as a workaround. Do not merge or deploy this sandbox as a live TV client.

## Checks

Run from the repository root:

```sh
python3 roku-tv-app/tests/contract_test.py
python3 roku-tv-app/tests/package_test.py
```

Pull request CI additionally runs the BrighterScript compiler against `roku-tv-app/bsconfig.json`. The package test assembles a ZIP in memory and verifies that `manifest`, code, fixture and image files sit at the archive root. This checks packaging layout; it is not Roku signing or device validation.

## Physical test remains pending

No Roku device was used. Do not sideload this build onto the user's Roku or replace an existing sideloaded app without explicit approval: Roku developer-mode installation can replace the existing sideloaded app. No merge, release, production deploy, device pairing or license provisioning is part of this draft.
