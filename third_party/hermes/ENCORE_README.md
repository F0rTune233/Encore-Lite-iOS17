# hermes — the v5 FairPlay decryptor (runtime download; source not vendored here)

`hermes` decrypts App Store apps protected by FairPlay **v5** (iOS 26/27), which the
iOS 16 kernel path used by the native decrypt helper cannot open. This iOS 17 fork does
not carry hermes' source tree or its binary: it ports the on-device pieces that drive it
and downloads the hosted binary on first use.

## Provenance

- Upstream project: [majd/hermes](https://github.com/majd/hermes) — MIT, Copyright (c) 2026
  Majd Alfhaily.
- Modified and vendored upstream by [Encore-Lite](https://github.com/px86-dev/Encore-Lite) in
  its `third_party/hermes/`. Encore-Lite's notes on its changes (device-token reuse,
  Unicorn W^X, pinned restore images, ...) are in
  [their ENCORE_README.md](https://github.com/px86-dev/Encore-Lite/blob/main/third_party/hermes/ENCORE_README.md).
- License text shipped in the package: `docs/licenses/hermes.txt` (copied from
  `docs/licenses/` like the other third-party licenses).

## Runtime binary

hermes is not in this repository or in the `.deb`. The package's
`usr/libexec/encore-lite/encore-decrypt` wrapper downloads it on the phone, into
`usr/libexec/encore-lite/hermes` (under `/var/jb` on rootless jailbreaks).

- URL: <https://repo.px86.dev/encore-lite/hermes-arm64-3>
- SHA-256: `a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82`

The URL and digest are pinned in `tweak/patcher/main.mm` (`kHermesURL`, `kHermesSHA256`)
and handed to the wrapper as `HERMES_BIN`, `HERMES_URL` and `HERMES_SHA256` (together with
the device's StoreServices session in `HERMES_TOKEN`, `HERMES_DSID`, `HERMES_STOREFRONT`).
`ensureHermes` in the wrapper verifies the digest, retries the download, and keeps an older
working binary if the new build cannot be had. If the hosted build is replaced, update
these values, this file and `THIRD_PARTY_NOTICES.md` together.

## What lives in this fork

- `tweak/decrypt/encore-decrypt.go` — wrapper: packs the app into an IPA, runs hermes against
  it, extracts the decrypted app. The first-run hermes download starts concurrently with
  packing. `tweak/decrypt/entitlements.plist` is the wrapper's ldid entitlements.
- `tweak/patcher/StoreAccounts.h` — finds the device's signed-in App Store account(s) so the
  patcher can supply the StoreServices session to hermes.
- `tweak/ios17/package.py` (`decrypt_v5`) — Go cross-build with `GOOS=ios`, `GOARCH=arm64`,
  `CGO_ENABLED=1` and `clang -arch arm64 -isysroot <iPhoneOS SDK> -miphoneos-version-min=17.0`
  (this fork targets iOS 17.0 only; upstream builds the wrapper for older iOS),
  `-trimpath -ldflags '-s -w'`; ldid-signed with `tweak/decrypt/entitlements.plist` and
  installed at `usr/libexec/encore-lite/encore-decrypt` (0755).
- `.github/workflows/build-encore-lite17-ios26-roothide.yml` — installs Go 1.27.x
  (`actions/setup-go@v6`) for that build.
