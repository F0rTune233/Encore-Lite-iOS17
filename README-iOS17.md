# Encore Lite for iOS 17.0 (Dopamine-RootHide)

This repository carries the iOS 17.0 Dopamine-RootHide package and its iOS 26+ compatibility work. The source is
GPL-3.0; no Apple closed-source binaries are included.

The current package is `dev.px86.encore-lite17` for `iphoneos-arm64e`. It runs App Store apps that require iOS 17.1–18
on iOS 17.0–17.3.1. With a saved credential, the experimental iOS 26+ path also downloads and adapts apps that require
iOS 26 or later.

- Install, behavior and credentials: [docs/IOS17.md](docs/IOS17.md)
- On-device patcher and packaging: [docs/TWEAK.md](docs/TWEAK.md)
- Build the iOS 17 package: [docs/IOS17.md](docs/IOS17.md#building-it)
- CI workflow: [`.github/workflows/build-encore-lite17-ios26-roothide.yml`](.github/workflows/build-encore-lite17-ios26-roothide.yml)
- AppSync Unified for iOS 17 RootHide: see the separate AppSync release and `appsync-ios17-roothide/`

iOS 26+ compatibility is experimental. The package reports the App Store update list as iOS 18.7 and reports each
single-app download according to its minimum iOS (17.0, 18.7 or 27.2.1 when a credential is saved). Updates install
normally; apps that need no patch are not listed in Encore Lite. There is no compatibility switch: smart version
reporting is always on. `Apps You Can Update` checks the installed apps with Apple's public lookup service for versions
that need more than iOS 18.7, and Previous Versions records the versions replaced by those updates.
