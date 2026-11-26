# Fresh Android TV app — isolated shell (draft)

This is a separate, independently buildable Android application project. It does not modify or recover the installed legacy app. Its package ID is `com.tiobatata.tv.fresh`, so it cannot replace the old package. This is a fresh-install native shell only; it is **not** a working player or a recovery client.

## What is implemented

- Standalone Gradle Android application under this directory, with a Leanback launcher entry and a TV-oriented landscape screen.
- The first screen states that playback is unavailable until secure pairing and playback APIs are implemented.
- No legacy preference reads, terminal lookup, pairing, network calls, Supabase access, TV writes, or playback fallback. It deliberately fails closed.
- A GitHub Actions workflow compiles the app and runs source-contract checks on pull requests affecting this project.

## Build

From this directory, with JDK 17 and Android SDK platform 35 installed:

```sh
gradle --no-daemon :app:assembleDebug
python3 tests/fresh-install-contract.py
```

The workflow uses Gradle 8.9, JDK 17, and Android SDK 35. No APK is a release artifact.

## Explicit blockers

The native shell is not the requested finished player. Secure pairing, device authentication, schedule/content payload, playback rendering, revocation behavior, and target-TV validation are not implemented here. The previous draft PR's legacy recovery/player flow is not copied into this project. Do not install on a production or existing TV or enable backend access until those contracts are implemented, reviewed, and tested in an isolated environment.
