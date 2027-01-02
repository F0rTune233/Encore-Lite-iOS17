# hermes — the v5 FairPlay decryptor (bundled prebuilt; source not vendored here)

`hermes` decrypts App Store apps protected by FairPlay **v5** (iOS 26/27), which the
iOS 16 kernel path used by the native decrypt helper cannot open. This iOS 17 fork does
not carry hermes' source tree: it ports the on-device pieces that drive it and bundles the
prebuilt binary, copied verbatim from upstream Encore-Lite.

## Provenance

- Upstream project: [majd/hermes](https://github.com/majd/hermes) — MIT, Copyright (c) 2026
  Majd Alfhaily.
- Modified and vendored upstream by [Encore-Lite](https://github.com/px86-dev/Encore-Lite) in
  its `third_party/hermes/`. Encore-Lite's notes on its changes (device-token reuse,
  Unicorn W^X, pinned restore images, ...) are in
  [their ENCORE_README.md](https://github.com/px86-dev/Encore-Lite/blob/main/third_party/hermes/ENCORE_README.md).
- Prebuilt binary: `hermes-arm64-3`, as distributed by Encore-Lite and bundled here byte for
  byte. This fork does not rebuild or re-sign it.
- License text shipped in the package: `docs/licenses/hermes.txt` (copied from
  `docs/licenses/` like the other third-party licenses).

## Bundled binary

- Repository path: `third_party/hermes/hermes-arm64-3`
- Size: 18,716,256 bytes
- SHA-256: `a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82`
- Package path: `usr/libexec/encore-lite/hermes`, mode 0755 (under `/var/jb` on rootless
  jailbreaks)

`tweak/ios17/package.py` pins the digest in `HERMES_SHA256`; `hermes_binary()` hashes the
repository copy before building and stops the package on a mismatch. The checked bytes are
then packaged at the path above, untouched: hermes keeps its own code signature and
entitlements and is not passed through `ldid` or `codesign`. Because it is upstream's
binary, its strings include the paths it was built at (`/Users/px86/hermes-eval` and
`/Users/Shared/SC Info`); the package's `/Users/` content assertion exempts only this file.

There is no runtime download. `encore-patch` sets `HERMES_BIN` to the bundled path, and
`tweak/decrypt/encore-decrypt.go` checks that it names an existing regular file before
packing and running it. `HERMES_URL` and `HERMES_SHA256` are no longer used. The device's
StoreServices session is still passed to the wrapper and on to hermes in `HERMES_TOKEN`,
`HERMES_DSID` and `HERMES_STOREFRONT`.

`tests/mobile/CheckRuntime17.py` checks the packaged member's SHA-256 and that it is a thin
arm64 Mach-O executable built for iOS with a minimum OS no later than 17.0 (it targets
iOS 13.0). It does not run the general iOS 17.0 minos/import verifier on this file, because
hermes is prebuilt with its own code signature and imports.

If the bundled binary is replaced, update `HERMES_SHA256` in both `tweak/ios17/package.py`
and `tests/mobile/CheckRuntime17.py`, the size above, this file and `THIRD_PARTY_NOTICES.md`
together.

## What lives in this fork

- `tweak/decrypt/encore-decrypt.go` — wrapper: validates the bundled binary from
  `HERMES_BIN`, packs the app into an IPA, runs hermes against it, and extracts the
  decrypted app. `tweak/decrypt/entitlements.plist` is the wrapper's ldid entitlements.
- `tweak/patcher/StoreAccounts.h` — finds the device's signed-in App Store account(s) so the
  patcher can supply the StoreServices session to hermes.
- `tweak/ios17/package.py` (`decrypt_v5`, `hermes_binary`) — Go cross-build with `GOOS=ios`,
  `GOARCH=arm64`, `CGO_ENABLED=1` and
  `clang -arch arm64 -isysroot <iPhoneOS SDK> -miphoneos-version-min=17.0` (this fork targets
  iOS 17.0 only; upstream builds the wrapper for older iOS), `-trimpath -ldflags '-s -w'`;
  the wrapper is ldid-signed with `tweak/decrypt/entitlements.plist` and installed at
  `usr/libexec/encore-lite/encore-decrypt` (0755). The prebuilt hermes binary is checked and
  installed at `usr/libexec/encore-lite/hermes` (0755) in the same package.
- `.github/workflows/build-encore-lite17-ios26-roothide.yml` — installs Go 1.27.x
  (`actions/setup-go@v6`) for that build and runs `tests/mobile/CheckRuntime17.py` on the
  package.
