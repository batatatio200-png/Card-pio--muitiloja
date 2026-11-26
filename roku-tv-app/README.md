# Roku TV channel — draft / sandbox

**Status: draft prototype shell only. This is not a playable TV app.** It contains a local SceneGraph placeholder and remote focus navigation only. Roku pairing, authentication, account/store configuration, backend access, content, and playback are not connected. The app intentionally has no network code, endpoints, keys, tokens, or credentials. It displays no simulated channel or media content.

This is deliberately separate from `android-tv-app/`: it does not reuse the Android APK, WebView, player, pairing flow, license, or implementation. No production/test API, database, license, existing player, or deployment is accessed or changed by this folder.

## Roku SDK concepts used

The shell follows Roku's documented SDK layout: a root `manifest`, BrightScript entrypoint under `source/`, SceneGraph XML and component BrightScript under `components/`, and local assets in `images/`. The two visible controls are local placeholders: the Roku remote's D-pad moves focus between them; OK is deliberately inert. There is no media node, account/session state, request, or content URI.

Official Roku developer documentation:

- [Manifest file](https://developer.roku.com/dev/docs/channel-manifest) — root-level manifest attributes and local packaged assets.
- [Developing SceneGraph applications](https://developer.roku.com/dev/docs/developing-scenegraph-applications) — package layout, `source/main.brs`, and component directories.
- [Defining SceneGraph components](https://developer.roku.com/dev/docs/defining-scenegraph-components) — XML component structure and `Scene` extension.
- [Activating developer mode](https://developer.roku.com/dev/docs/developer-setup) — Roku developer-mode setup and Development Application Installer.
- [Packaging Roku apps](https://developer.roku.com/dev/docs/packaging-channels) — developer packaging and signing process.

## Local static check

From this directory, run:

```sh
python3 tests/contract_test.py
```

This standard-library test validates manifest fields, local asset references, SceneGraph XML parsing, scene entrypoint, D-pad focus handlers, and absence of URLs/credential-like markers in executable source. It does **not** compile BrightScript or prove Roku OS runtime behavior.

## Device test gate (not yet performed)

A real Roku check requires a Roku device in developer mode and the Development Application Installer. Create a ZIP with the contents of this folder at the archive root (so `manifest`, `source/`, `components/`, and `images/` are at its root), then use the installer to sideload it. Roku documents that only one sideloaded app can be present at a time; installing another replaces the previous sideloaded app. Do not use a Roku device containing a needed sideloaded app without first accepting that replacement risk. Developer mode requires enabling the installer and setting its device password. No device has been sideloaded or tested as part of this draft.

Before any real pairing or playback work can begin, require a separately reviewed design and explicit approval covering: device identity and ownership, short-lived one-time pairing, authenticated session issuance and revocation, tenant/store authorization enforced server-side, transport security, secret handling (never embed privileged credentials in the channel), and a test-only environment. Playback additionally needs an approved native Roku playback design, supported media/DRM requirements, failure and recovery behavior, and physical-device testing. None of those capabilities are implemented here; do not connect this shell to production or call it a recovery path.
