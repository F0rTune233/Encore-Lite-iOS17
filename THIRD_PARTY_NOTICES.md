# Third-party notices

| Part | From | License |
| --- | --- | --- |
| `third_party/ipadecrypt-helper/` | [londek/ipadecrypt](https://github.com/londek/ipadecrypt) | MIT, `third_party/ipadecrypt-helper/LICENSE` |
| `tweak/patcher/fairplay_offline.h`, `tweak/patcher/fairplay_offline.mm` | [EthanArbuckle/fairplay-decrypt](https://github.com/EthanArbuckle/fairplay-decrypt), modified (native CommonCrypto port) | GPL-3.0, `docs/licenses/fairplay-decrypt.txt` |
| hermes v5 FairPlay decryptor (run-time binary; source vendored upstream, not here) | [majd/hermes](https://github.com/majd/hermes), modified and vendored by [Encore-Lite](https://github.com/px86-dev/Encore-Lite) | MIT, `docs/licenses/hermes.txt` |
| `shims/observation/` | [Swift](https://github.com/swiftlang/swift), modified | Apache 2.0 with Runtime Library Exception, `docs/licenses/swift.txt` |
| `scripts/modern/swiftrt/proto/` | Ports of parts of the Swift 6.4 runtime and standard library, modified | same |
| `shims/missing/runtime/Int128/` | `Int128` and `UInt128` of the Swift standard library, modified | same |
| `shims/modern/swift/Foundation/`, `shims/synchronization/` | API and parts of [swift-foundation](https://github.com/swiftlang/swift-foundation) and Swift, modified | same |
| `tweak/ios17/compat/Enumerated26.swift`, `tweak/ios17/compat/Observations17.swift` | `EnumeratedSequence` and `Observations` of the Swift standard library, modified | same |
| Opus, linked into the libraries when built | [Opus](https://opus-codec.org) | BSD, `docs/licenses/opus.txt` |

`scripts/modern/swiftrt/fetch_sources.sh` and `scripts/modern/foundation/upstream.py` download further Swift sources at build time.

The v5 (iOS 26/27) decryptor is not in this repository or in the package. `tweak/decrypt/encore-decrypt.go` is the wrapper around [hermes](https://github.com/majd/hermes), which [Encore-Lite](https://github.com/px86-dev/Encore-Lite) modified and vendors upstream in `third_party/hermes/`; `tweak/patcher/StoreAccounts.h` is the App Store account lookup for it. On first use the wrapper downloads the hosted build from <https://repo.px86.dev/encore-lite/hermes-arm64-3> and checks it against the SHA-256 pinned in `tweak/patcher/main.mm` (`kHermesSHA256`, currently `a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82`). Its MIT license is in `docs/licenses/hermes.txt`; provenance and the wrapper's build command are in `third_party/hermes/ENCORE_README.md`.
