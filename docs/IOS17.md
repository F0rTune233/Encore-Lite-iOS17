# iOS 17

`dev.px86.encore-lite17` runs App Store apps that require up to iOS 18 on iOS 17.0 to 17.3.1, on rootless (`iphoneos-arm64`) and RootHide
(`iphoneos-arm64e`) jailbreaks. With a saved FairPlay credential the extended package also downloads, decrypts and patches apps that
require iOS 26 (see [Offline FairPlay decryption](#offline-fairplay-decryption)).
It shares the installer hook, the patcher and the control app with the package for iOS 16 ([TWEAK.md](TWEAK.md)); what differs is built
with `ENCORE_SYSTEM=17` or is in [tweak/ios17](../tweak/ios17). Since ios26.25 the control app also drops decrypt.day downloads and the
App Store button redirect, so the iOS 17 package no longer installs `EncoreStore`; the extended workflow only builds iOS 17.

It needs ElleKit (1.2 or later recommended), AppSync Unified, ldid and launchctl. SpringBoard has to be restarted once after AppSync Unified is installed.

## Extended branch and upstream 0.5.x

This branch retains the separate `dev.px86.encore-lite17` package. The extended workflow builds its library for 17.0.
The [upstream 0.5.5 package](https://github.com/px86-dev/Encore-Lite/blob/45d16b318bd9a456edacd2f6c94522c17086477b/tweak/package/control)
replaces the separate package. Keep only one installed.

Synced from upstream 0.5.0 to 0.5.5:

- The iOS 17 library additions of 0.5.0: SwiftData `ModelContainer.init(for:configurations:)`
  ([ModelContainer17.s](../tweak/ios17/compat/ModelContainer17.s)), `CameraCaptureIntent.AppContext` found in an app's own
  conformance ([AssociatedWitness17.c](../tweak/ios17/compat/AssociatedWitness17.c)), `LockedCameraCaptureManager`
  ([LockedCamera17.swift](../tweak/ios17/compat/LockedCamera17.swift)), `PurchaseIntent.offer`
  ([StoreKit17.swift](../tweak/ios17/compat/StoreKit17.swift)) and the variadic AppIntents resolver
  ([Resolvers17.s](../tweak/ios17/compat/Resolvers17.s)).
- ElleKit 1.2 repair ([shims/common/ElleKitRepair.h](../shims/common/ElleKitRepair.h), 0.5.5): two mistakes in ElleKit 1.2 can
  end an app as it opens. Libraries for apps replace, for ElleKit alone, `memcpy` and `thread_suspend` with bounded versions.
- Microsoft Teams on 17.2 and 17.3: a refused exception request now reports success with no handlers instead of returning
  an error ([ExceptionPorts17.c](../tweak/ios17/compat/ExceptionPorts17.c), 0.5.5).
- The control app allows itself Wi-Fi and mobile data again after each registration (0.5.4), so an update of the package no
  longer leaves it without network; Export Logs reports the current state. App Store requests also replace the iOS version
  and build in their User-Agent each time the compatibility switch changes (0.5.1).
- The isolated-deinit backport (`shims/missing/runtime/DeinitOnExecutor.c`) runs the isolated deinit of a default actor in
  place when the last reference is released off its executor, as Apple's runtime does after its internal `tryLock`.
  Enqueuing that deinit as a job on the actor itself retained it while being deallocated, so iOS 17's runtime aborted in
  `swift_deallocClassInstance` (Google Antigravity on launch, `DefaultActorImpl::unlock`).
- The upstream UI fixes checked against the platform and library export lists:

- The Objective-C and Swift forms of UITraitListEnvironment allow registration for changes and return the unspecified default.
- UISearchTab uses the existing UITab implementation, a localized title and a magnifying glass.
- ContainerBackgroundPlacement.navigationSplitView uses the navigation background.

The iOS 26 text selection adapter uses the first range, clamped to the current text. The TipKit fallback uses the
generic iOS 17 presentation API. It does not update a presentation binding or honor a custom attachment anchor.
The UIKit TipKit controller uses the generic iOS 17 initializer, forwarding the source item and action.
A per-tip eligibility reset leaves existing records intact on iOS 17.0. It cannot make dismissed tips eligible again.
Symbol transitions keep their effect and options in memory. Archived transitions reopen with defaults.
Buttons update their image immediately and report no pending transition. Continued background processing
still requires OS support: the exported classes let Pure Writer create and submit a request, but the
system cannot deliver a continued-processing task on iOS 17.

Not synced: the upstream combined installer/package layout and build without Xcode, iOS 16 composer sizing
(`RepresentableTracking`, which is not part of the library for iOS 17), the `swift_getWitnessTable` authentication hook
(`packs.cpp`, used only by the iOS 16 modern runtime build), the 0.5.3 state-folder/no-op run handling, and the 0.5.5
library-driven patch classification and "Patch Anyway" (they depend on the unified package and launcher changes).

## Tested

| System | Device | |
|---|---|---|
| iOS 17.0 | iPhone 12 mini, Dopamine | ChatGPT, Claude, Gemini, Google Meet, Life Time, Muse, Perplexity and Slack open |
| iOS 17.1.1 | iPhone 15 Pro, Dopamine | 0.4.11 installs and patches ChatGPT, Claude, FlashScore, Google Calendar, Grok, Mastodon, Muse, Perplexity and Shazam; what 0.4.11 fixes was tested on 17.0 only |
| iOS 17.2.1 | iPhone 15 Pro Max, RootHide | Claude opens with 0.4.12; nothing else was reported |
| iOS 17.2 to 17.3.1, rootless | none | never ran |
| iOS 17.3, 17.3.1 | none | the library is built from the system's exports, and never ran with 0.4.12 |

That an app opens does not say that all of it works. Known problems: Airalo ends itself in its payment library, ChatGPT's widget exceeds
the memory limit, and features that need a whole framework of iOS 18, such as Vision's new requests, are not there.
Apps that require iOS 26 can be downloaded, decrypted and patched when a FairPlay credential is available (below); features that need iOS 26 frameworks
which were not backported may still be missing.

## Changes since 0.4.15-ios17.0-ios26.34

- **Per-app store version reporting.** Update lists are fetched as iOS 18.7. A single App Store download is now
  reported according to the app's latest `MinimumOSVersion`: at most 17.0 -> iOS 17.0/21A329, up to 18.7 -> iOS
  18.7/22H20, and 26 or later -> iOS 27.2.1/24B156 when a FairPlay credential is saved. `appstored` gets the chosen
  version over a Darwin notification for that download, so its app-thinning variant filtering no longer uses the 27.2.1
  store OS for ordinary updates. The switch remains the manual override; with it off everything reports the real iOS.
- **Diagnostics for update routing.** A `buy-route` line records the App Store app ID, bundle ID, latest minimum, chosen
  version and the plist keys of each `buyProduct` request; `download-version` records what `appstored` received.

Released as [ios26.35](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.35)
(CI [`52440969898`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52440969898) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.33

- **The compatibility switch is effective again.** `.33` turned compatibility on automatically when a credential was saved,
  which overrode turning the switch off and made the App Store keep seeing iOS 27.2.1. `.34` removes those automatic
  switch changes: with the switch off the App Store sees the real iOS version again. The `.33` update changes remain:
  updates are not held and the extended package runs `encore-patch auto`, so updates and new installs are adapted
  automatically.
- **Update diagnostics.** Every third-party bundle compatibility check now appends one `install-check` line to the
  installer status log (bundle ID, `minimumOSVersion`, OS being validated, original and final answer, switch state and
  reported store version). This does not change the decision; it shows whether a failed update reached the installer hook
  and what version the App Store delivered.

Released as [ios26.34](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.34)
(CI [`52437154314`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52437154314) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.32

- **iOS 26 compatibility is automatic, and updates install and adapt normally.** In the extended build, updates of existing
  apps are no longer held when the new version needs a newer iOS: the App Store installs them and the extended package's
  `encore-patch auto` job adapts them afterwards, like the package for iOS 18. New App Store installs are adapted
  automatically too. With a FairPlay credential saved, compatibility is turned on automatically at package install,
  Encore Lite launch (`sync-ready`) and credential changes; the App Store then sees iOS 27.2.1. The switch is kept for now:
  turning it off lasts until the next sync while a credential is saved, so it can still be used for a comparison.
  `Apps You Can Update` remains as a shortcut for starting an update now, but no longer blocks other paths. Previous
  Versions still records only updates whose new `MinimumOSVersion` is above the real iOS, so normal-compatible updates do
  not pile up.
- **Gemini diagnostics.** The `.32` log archive from 10:24 contained only the `.30` Gemini diagnostics (the same four
  launches, with no `manager.context` lines), so this round has no new Gemini runtime evidence and the root cause is not
  yet confirmed. The diagnostic header now carries `diag=5`, so a later archive can be told apart from stale copies.

Released as [ios26.33](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.33)
(CI [`52434182480`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52434182480) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.31

- **Gemini diagnostics refined again (observation only).** The temporary log now records which onboarding manager is
  constructed (`ASTOnboardingManagerImpl -initWithGaiaAccountID:onboardingStorage:` versus
  `ASTOnboardingManagerSignedOutImpl -initWithNoAccountID:`), prints `NO_ACCOUNT` literally for `GIPNoAccountID`
  (Gaia IDs stay hashed), logs `blockingOOBEEvaluationReason` and the return value of
  `presentZeroStateTermsOfServiceIfNeeded...`, and logs `liveTermsVersionAcceptedOnServer` reads/writes. Export Logs
  now scans each Gemini/Google container's whole directory tree for `KeyValuePersistenceStore`/`onboarding`/`tagore`
  files instead of only a few subdirectories. `.30`/`.31` App Store fixes and the update-holding explanation remain.
- **Pure Writer (and any @2x-only app) icon fixed.** `iconOf` now reads the app's bundle icon first from
  `CFBundleIcons`/`CFBundleIconName` (`@3x`, then `@2x`, then plain, then `imageNamed:inBundle:`), falling back to the
  private `_applicationIconImageForBundleIdentifier:format:scale:` API at device/2x/1x scale and only then to
  `app.dashed`. Pure Writer ships only `AppIcon60x60@2x.png`; on a 3x device the private API returned a blank icon
  while the home screen scaled it. Icons in lists get an 8 pt corner radius.
- **Previous Versions now only keeps updates that need a newer iOS.** `noteVersions` records an old version only when
  the newly installed version's `MinimumOSVersion` is above the real system; the control app's `VersionsController`
  applies the same filter (falling back to `status.plist` when a record has no minimum). Normal App Store updates such
  as 拦截猫 and Sorted are no longer piled into Previous Versions; the installer already only holds updates whose new
  version is not compatible with the real iOS.
- **`.30` device logs confirmed the App Store fix.** `AppStore` read the new readiness marker, reported
  `27.2.1/24B156` (`pagesHook=1 storeHook=1 uaHook=1 aaHook=1 reqHook=1`), and Antigravity and Pure Writer were
  installed from the App Store and patched successfully. The Gemini log showed the TOS flags are set to 1 in every
  launch (and read back 1 in that process) but read 0 at the start of the next launch, with
  `isEnableServerDrivenOnboarding=1`; `.32` adds manager-account KVC/ivar diagnostics and store-file listings to tell
  an account-scope mismatch from a KeyValuePersistenceStore write.

Released as [ios26.32](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.32)
(CI [`52429860431`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52429860431) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.30

- **Gemini diagnostics go deeper.** The temporary log for `com.google.gemini` now also records the account object class
  and `identifier`/`gaiaID` fingerprint (`GIPNoAccountID` is printed by name, Gaia IDs only as length and FNV-1a
  hash), `GEMTermsOfServiceManagerImpl -requiredTermsOfServiceDialogType`, `-getTermsOfServiceVersion`,
  `-logBlockingOOBEEvaluationReason`, and `GEMBlockingOOBEInterstitialCoordinator -startInWindow:onCompletion:`. When
  Export Logs runs, the root daemon also lists Gemini's and Google's app-group containers for files related to
  `KeyValuePersistenceStore`, `onboarding` or `tagore` (account-like path components are hashed) and appends that to
  `encore-gemini-diag.log`. This only observes; it does not change TOS state or consent.
- **Update holding is now stated in the control app.** `store.enabled` and `hook.on` (English and Simplified Chinese)
  explain that updates of existing apps which need a newer iOS are held unless started from **Apps You Can Update**;
  new app installs are unaffected. This behaviour itself is unchanged from `.30`.

Released as [ios26.31](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.31)
(CI [`52425809244`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52425809244) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.29

- **The App Store was told a version/build pair that does not exist.** Compatibility mode reported iOS `27.2` with build
  `24B156`, but Apple's releases pair `24B156` with **iOS 27.2.1** (and iOS 18.7 with `22H20`). iOS 18 apps still
  downloaded because 18.7/22H20 is valid; iOS 26 apps saw the invalid combination. The target is now **27.2.1 / 24B156**
  everywhere: the installer, the App Store's native `NSProcessInfo`/`UIDevice` values, the page script's
  `isOSAtLeast:::` comparison (which now also compares the patch version), the control app's text and the tests.
- **Missing store daemons and version sources were added.** The App Store spoof now also runs in `appstorecomponentsd`
  and `itunesstored`, and hooks `Device -productVersion` (the cached value used by app-thinning variant filtering),
  `SSDevice -productVersion`, `AMSUserAgent`'s cached/registration methods (so a real-OS User-Agent is not reused),
  `AADeviceInfo -clientInfoHeader` (rewrites `X-MMe-Client-Info`), the App Store's `NSMutableURLRequest`
  `ams_addUserAgentHeaderFromClient:`/`ams_addMMeClientInfoAndDeviceHeaders`, and installd's
  `MIBundle -currentOSVersionForValidationUsingPlatform:withError:` (returns the target version; leaves `BuildVersion`
  and its migration record alone). Requests to `bag.itunes.apple.com` and `*.mzstatic.com` keep the real OS so iOS 17
  does not download JetPack JS built for iOS 18+/27+.
- `postinst` now terminates `AppStore`, `appstorecomponentsd`, `itunesstored` and the other installer processes so new
  hooks load. Status lines add `uaHook`, `aaHook`, `devHook`, `ssHook`, `reqHook` and `validationHook` next to the
  existing `markersRead`/`page`/`store` fields. The credential-marker copies and Gemini diagnostics from `.29` remain;
  `.30` does not change the "Get Newer iOS Apps" update-blocking behaviour.

Released as [ios26.30](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.30)
(CI [`52423554162`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52423554162) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.28

- **The App Store still saw iOS 18.7, so iOS 18 apps downloaded but iOS 26 apps did not.** Device testing of `.28` showed
  that the installer processes never created the status file in `/private/var/tmp`, and the App Store had only reached
  18.7. The readiness marker beside the credential list was therefore not visible to App Store/appstored. The root daemon
  now has a `sync-ready` request that copies the marker into the App Store's own caches, the mobile/installd/root caches,
  and the `systemgroup.com.apple.installcoordinationd` (and ondemandresources/osanalytics) system groups; the installer
  checks every copy. The control app sends `sync-ready` on launch and after credential changes; `postinst` sends it on
  upgrade as well. `postinst` also terminates App Store itself, so the new `EncoreInstaller.dylib` is loaded into a fresh
  process (reopen the App Store after installing).
- **Installer status and diagnostics are collected from sandboxes.** Each installer process writes
  `encore-installer-status-<process>.log` to its own caches/temporary directory as well as `/private/var/tmp`; the line
  records `uid`, `enabled`, `credentials`, `marker`, `markerRead`, `markersRead`, `listRead`, `page`, `store`,
  `pagesHook`, `storeHook` and `os`. The root daemon's `collect-logs` request (sent by Export Logs) gathers those files and
  Gemini's diagnostics into `/private/var/tmp/encore-installer-status.log` and `encore-gemini-diag.log`, with a source
  path before each. If Export Logs waits longer than about 8 seconds, export again when patching has stopped.
- **Gemini's `<major>.9.9` hypothesis was rejected on device.** Reporting 18.7 instead of 18.9.9 did not stop the repeated
  "Let's get started" dialog. `.29` therefore adds temporary runtime diagnostics in `GeminiDiag17.m` for
  `com.google.gemini` only: the onboarding storage's account ID (length and FNV-1a fingerprint, never the full value),
  TOS/onboarding/OOBE getters and setters, the TOS manager's presentation/accept entry points, and the workspace OOBE
  update and forced-onboarding gates. It does not change behaviour or consent state. The log's location and the test
  steps are in that file's comments and in the release notes.
- **Get Newer iOS Apps and existing-app updates.** The switch makes the App Store request versions for iOS 27.2, so the
  "latest" version of an existing app may require iOS 18 or 26. Encore blocks those updates outside **Apps You Can
  Update**, by design, to keep automatic updates and Update All from replacing a working app; new app installs are not
  affected. Letting ordinary updates proceed would require per-app version reporting in the App Store requests, which is
  not part of this release.

Released as [ios26.29](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.29)
(CI [`52421322675`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52421322675) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.27

- **App Store version reporting fixed for iOS 26 downloads.** Two things could leave the App Store on iOS 18.7:
  the App Store/appstored processes might not be able to read the 0600 credential list inside its 0700 folder, and the
  App Store process had only its web-page script hooked, not its own `NSProcessInfo`/`UIDevice` and AppleMediaServices
  version queries. The control app now keeps a world-readable, secret-free marker `/private/var/tmp/encore-fairplay.ready`
  (`1` when at least one credential is saved, removed with the last one); `postinst` creates it for an existing list. The
  installer uses it when it cannot read the list, and in the App Store process also hooks `NSProcessInfo`,
  `UIDevice.systemVersion` and `AMSDevice` to report iOS 27.2/24B156 while compatibility is on and a credential is saved.
  The installer writes `AppStore`, `appstored` and `installd` state to `/private/var/tmp/encore-installer-status.log`
  (which Export Logs includes): process, enabled, credentials, marker, page/store version, and whether each hook was
  installed.
- **Upstream 0.5.6 widget-memory performance fix integrated.** The iOS 17 extended package now ships
  `usr/libexec/encore-lite/widget-memory` and its launch daemon. It includes upstream commits `de67356`/`9223759`
  ("Back off widget-memory polling after startup and fork settling" and "Hold the widgets' memory limit without listing
  every process twenty times a second"): widget limits are read every 50 ms only while a widget is starting or has just
  been woken, and processes are listed only after a spawn. Settled, this uses about 0.1% of a processor instead of 7% or
  more (upstream issue 136). RootHide builds sign the daemon with the platform/no-container/no-sandbox entitlements so it
  can see other processes.
- **Reported app OS version is now a real release.** `shims/mobile/OSVersion.m` used to tell apps whose minimum is newer
  than the device `<major>.9.9` (for example 18.9.9). A non-existent OS version can make server-driven onboarding treat
  the client as unknown and keep requiring a TOS/OOBE update; this is the leading hypothesis for Gemini showing
  "Let's get started" every launch. It now reports a real latest release of the minimum major line: 18.7, 26.7 or 27.2
  (other majors keep `.9.9`). This is a generic change to the compatibility layer, not a Gemini-specific hook. The
  troubleshooting override `/private/var/tmp/encore-osversion-<bundle id>` still works, so the same test can be repeated
  with another value. Device testing in `.28` did not stop the dialog; `.29` adds runtime diagnostics instead.

Released as [ios26.28](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.28)
(CI [`52415448646`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52415448646) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.26

- **FairPlay credentials are now a list.** A gear in the top-right of the home tab opens the credential manager.
  Each entry has an optional label, the Apple ID that bought its apps (optional), the date it was added and a short fingerprint; it can
  be edited or swiped to delete. Add one by pasting 32 hex characters (Base64 of 16 bytes is also accepted) or choosing a file. The list
  is `/private/var/tmp/encore-fairplay/credentials.plist` (folder 0700, file 0600, owner `mobile`). A single legacy `credential.bin` is
  migrated into the list on launch; an existing list, including an empty one, hides every legacy copy. The full credential is never shown,
  logged or exported.
- **encore-patch chooses the credential by itself.** It reads the Apple ID from the app's `iTunesMetadata.plist` (`appleId`, `apple-id`,
  `userName`, `downloader-id`), tries the credentials naming that Apple ID first and then the rest, each on a fresh copy. If none opens
  the app, the original decrypt helper is tried as before. A requested IPA job may name one credential id to try first; otherwise every
  saved credential is tried.
- **The App Store is told iOS 27.2 only while a credential is saved.** With App Store compatibility on and at least one credential,
  `EncoreInstaller` reports iOS 27.2 (24B156) to appstored, in buy requests and to the App Store's pages, so apps that require iOS 26 are
  offered, download and install. Without a credential it keeps reporting iOS 18.7 (22H20). It only knows that *a* credential exists; if
  the downloaded app belongs to another Apple ID, patching stops at decryption and the app stays unpatched.
- **Waiting updates are forgotten when that version changes** (from upstream 0.5.7): `hookUpdates`/`forgetOldUpdates` remove queued
  `app_updates`/`mapi_app_update` rows (`update_state = 0`) when the version reported to the App Store changes, so updates cached for
  iOS 18 do not stay after a credential raises the version to 27.2, and updates cached for iOS 26 do not stay after the last credential
  is removed. The installer now links sqlite3.
- **Patching an iOS 26 app decrypts and patches it automatically.** After installing one, use Patch in Encore Lite as before: the
  daemon decrypts it with the saved credential, rewrites and signs it, and the app then opens. No separate manual decryption step is
  needed. `Apps You Can Update` also lists updates whose minimum is iOS 26 or later while compatibility is on and a credential is saved.
- **The Decrypt tab and the local-decryption prompts are gone.** With decryption part of Patch, the separate Decrypt tab and the home
  tab's **Local Decryption** row (and the "decrypt.day is no longer available" prompt) were removed in ios26.27. The control app now
  has two tabs, Home and Troubleshooting; credentials are managed from the gear, and encrypted apps are decrypted while patching.
  The daemon and command line still accept manual `fairplay-decrypt`, `fairplay-ipa`, `decrypt-ipa` and `decrypt-app` requests
  (below), but the app no longer has screens for decrypting a chosen IPA or an installed app by hand.
- **ChatGPT 1.2026.342 text crash fixed.** OpenAIXPlat's Valdi text engine calls
  `+[NSAttributedString attributedStringWithAttachment:attributes:]`, an iOS 18 API, when a reply contains an inline attachment.
  On iOS 17.0 the missing selector was answered with `nil` by the generic selector-gap forwarder, and the following
  `-appendAttributedString:` threw `NSInvalidArgumentException` during layout. [TextAttachment17.c](../tweak/ios17/compat/TextAttachment17.c)
  now installs the existing implementation in [Traits.h](../shims/uikit/Traits.h) (the one-argument iOS 17 constructor plus the
  caller's attributes). Re-Patch ChatGPT after installing this package to embed the new library. The full analysis is in
  `local/audit/chatgpt-crash-deep.md`; this still needs a device test with an image/attachment reply.
- **The two Swift 6.2 conformances Antigravity still imported are supplied** (from upstream 0.5.7): `EnumeratedSequence: Collection`
  ([Enumerated26.swift](../tweak/ios17/compat/Enumerated26.swift)) and `AsyncThrowingStream.Continuation: Equatable`
  ([Swift26.swift](../tweak/ios17/compat/Swift26.swift)), built with `-module-abi-name Swift`. To avoid a duplicate conformance,
  `build_compat.py` compiles against a copy of the SDK's `Swift.swiftinterface` with the SDK's own `EnumeratedSequence` extensions
  removed. Antigravity's unmatched strong imports go from 2 to 0.
- **Other upstream 0.5.6/0.5.7 fixes that reach this build:** an empty shader snapshot shows the original view instead of the previous
  shader image ([ShaderEffects.swift](../shims/missing/swiftui/ShaderEffects.swift)); Metal shaders the patcher converts are retargeted
  to iOS 16.0 and libraries it converted as 16.7 earlier are converted again ([metallib.cpp](../tweak/patcher/metallib.cpp),
  [retarget_metallib.py](../scripts/modern/retarget_metallib.py)); the Network proxy configuration classes also cover SOCKS5, failover
  and username/password ([ServiceClasses.m](../shims/missing/uikit/ServiceClasses.m)); the rewriter logs up to 250 `nothing provides`
  names, and an encrypted library that is not loaded at launch is left in place instead of failing the whole app
  ([rewrite.cpp](../tweak/patcher/rewrite.cpp), [main.mm](../tweak/patcher/main.mm)). `Apps You Can Update` compares more than three
  version components and no longer drops a row when `versions.plist` has no recorded version.
- **Tests.** [FairPlayCredentialsTest.m](../tests/mobile/FairPlayCredentialsTest.m) checks the list format, permissions, legacy
  fallback, Apple ID ordering, malformed entries and that an empty or damaged list hides legacy copies.
  [StoreVersion.m](../tweak/tests/StoreVersion.m) checks the reported version with and without a credential and the sqlite cleanup of
  waiting updates. CI also checks both conformance symbols and the text-attachment constructor in the built library.
- Neither the credential UI nor the iOS 26 download/patch path has been verified on a device in this release.
- **Gemini's repeated "Let's get started" TOS dialog was not fixed in .27; .28 tests the OS-version hypothesis above.** Static analysis of Gemini 1.2026.5070000
  found the onboarding flags are kept in Google's account-scoped disk `KeyValuePersistenceStore` (not Keychain and not
  `UserDefaults`), and acceptance also involves the `GetTermsOfServiceVersion`/`AcceptTermsOfService` RPCs and server-driven or
  blocking-OOBE flags. The earlier app-group and `UserDefaults` checks therefore do not test this store. No missing Encore symbol
  explains the dialog, and faking TOS consent would be wrong; the next step is a Gemini-only diagnostic build that logs the account
  ID, getter/setter calls and the TOS/OOBE gate reasons. The analysis is in `local/audit/gemini-onboarding-deep.md`.

## Changes since 0.4.15-ios17.0-ios26.21

- A weak-link audit of every Mach-O in the known Antigravity 1.1 and Pure Writer 1.0.34 packages found no
  hidden frameworks or extensions (Antigravity has one binary; Pure Writer's two Firebase/Google
  frameworks import nothing). Their remaining unmatched strong imports were classified by what the
  patcher does with them, and the iOS 17 library now supplies the callable ones:
  - `Observation.Observations` (Swift 6.2): the six symbols Antigravity imports are built from Apple's
    implementation in [Observations17.swift](../tweak/ios17/compat/Observations17.swift). The earlier
    NULL async function pointer would be dereferenced at eight call sites. The Swift 6
    `AsyncSequence`/`AsyncIteratorProtocol` conformance descriptors are deliberately not emitted: iOS 17
    has the Swift 5.9 protocol layouts, and Antigravity only calls `makeAsyncIterator()` and
    `next(isolation:)` directly. A client that dynamically needs those conformances still cannot use it.
  - `Swift.Span` metadata accessor/descriptor (`SpanDecl.swift`, compiled with the other Swift 6.2
    declarations) and `SerialExecutor.isIsolatingCurrentContext()` (returns `nil`, Apple's "unknown"
    answer, plus its requirement descriptor).
  - `StoreKit.InvalidRequestError` (`code: Int64`, `message: String`), `WKWebsiteDataTypeScreenTime`,
    `os_security_config_get()` (no hardened-heap/TPRO/MTE flags on iOS 17), and
    `Foundation.Bundle.init?(__dsoHandle:)` (swift-foundation's `dladdr` lookup, so resource bundles
    resolve instead of receiving nil).
  - `BackgroundTasks.BGContinuedProcessingTaskRequest` and `BGContinuedProcessingTask` are subclasses
    of the iOS 17 `BGProcessingTaskRequest`/`BGProcessingTask` classes. Pure Writer has no class
    availability guard in its cloud-sync path; its real gate is registration for the iOS 26 wildcard
    identifier, which is expected to fail on iOS 17. Requests can be built and submitted, but the system
    still cannot deliver a continued-processing task; the app's cast-failure path remains.
   - After these ports, Antigravity's two remaining unmatched strong imports were Swift 6.2 conformance
    descriptors (`EnumeratedSequence: Collection`, `AsyncThrowingStream.Continuation: Equatable`). They are
    supplied since ios26.27 (see above); this entry describes the state at ios26.26.
    Pure Writer has no unmatched strong imports. Static analysis only; new device crashes still need logs.
- Two CI checks compile the extension sources and compare their emitted/imported names:
  [FrameworkBackports26.py](../tests/mobile/FrameworkBackports26.py) and
  [Observations17Test.py](../tests/mobile/Observations17Test.py).
- The home tab's app list is split into **iOS 17.1–18 Apps** and **iOS 26+ Apps**. The Decrypt tab that listed **iOS 26+ Encrypted Apps**
  and the other encrypted apps was removed in ios26.27 (see above).
- decrypt.day downloads, the `Download by App Store Link / ID` entry, the download screen, the `encorelite://` URL scheme and the App Store
  GET* redirect were removed. The home tab pointed to the local Decryption tab; both that row and the Decrypt tab were removed in ios26.27. The package no longer builds or installs `EncoreStore`;
  the control app no longer builds `DecryptDay.m` or `Install.m`, and the install script removes the old
  `/private/var/tmp/encore-decryptday.on` switch. The App Store compatibility switch remains.
- Older SQLite lacks `octet_length`. `EncoreApps17.dylib` now wraps `sqlite3_open_v2`: on the first open it probes a disposable
  `:memory:` connection and, only if the function is missing, registers UTF-8 and UTF-16 fallbacks for that connection. It no longer
  depends on SQL strings being in the main executable's `__cstring` or on dyld image index 0, which injected libraries can displace.
  Pure Writer's in-app diagnostic should show `octet_length：通过` after its embedded runtime is refreshed.
- Antigravity's 21:38 crash on ios26.23 came from missing `SwiftUI.SearchToolbarBehavior` symbols: a generic witness accessor passed a
  NULL conformance descriptor to `swift_getOpaqueTypeConformance2`. The SearchToolbar26 backport added in ios26.24 supplies them.
- The 22:18 Antigravity crash on ios26.24 was a call through a weakly linked `swift_task_immediate`, an entry point iOS 17 does not
  have. `shims/mobile/ExecutorCheck.c` now exports it and retains and enqueues the task on its target executor, so Swift 6.2 immediate
  tasks start soon instead of synchronously.
- Both fixes reach an app only through a new Patch: updating the embedded libraries alone does not rewrite imports that were added in a
  newer runtime. Restore and re-Patch (or Patch/Update Patch with the new runtime) after installing a new package.
- Earlier ios26.22 to ios26.24 changes remain: opt-in local save/path checks, general system capability detection, Swift task
  cancellation export, container-directory repair, SQLite error classification, network recheck, the SQLite fallback and SwiftUI search
  toolbar metadata.
- Pure regular Liquid Glass (no tint) now gets an opaque backing in both the SwiftUI and UIKit fallbacks, so its shape and labels stay
  visible on uniform backgrounds. Clear and tinted glass keep their translucency.
- CI no longer looks for commit-message markers: every push builds both the standalone iOS 17 runtime and the RootHide `.deb`.

## What differs from iOS 16

- **Updates adapt automatically in the extended build.** The iOS 26 extended package runs `encore-patch auto` when an app
  arrives or a request is made, so App Store installs and updates are patched without opening the control app, as in the
  package for iOS 18. The regular iOS 17 package keeps `encore-patch requests`, which only does what the control app asks
  for. There is no hook in SpringBoard or CommCenter.
- **App updates are installed and then adapted.** The App Store offers versions for iOS 18 (and iOS 26 while a credential is
  saved) also for installed apps; the extended build lets those updates install and `encore-patch` adapts them afterwards,
  as the package for iOS 18 does. The standard iOS 17 build keeps its update hold and `/private/var/tmp/encore-update.<bundle id>`
  markers. `Apps You Can Update` still lists them and can start an update now; it no longer blocks other paths. To make the
  list, the control app asks Apple's public lookup service (`itunes.apple.com/lookup`) what the apps with an update need.
- **Crash reporters are refused from 17.2 on.** Since iOS 17.2 the kernel can end an app whose crash reporter asks for its exceptions the usual
  way; Claude was gone at launch. `compat/ExceptionPorts17.c` answers such a request with no handlers and a success, only in the libraries
  for 17.2 and 17.3; an error made Microsoft Teams give back ports it never had and end too.
- **Previous versions are noted.** `versions.plist`, in the state folder, has the version of each app and the ones before, with the
  App Store's identifier of the version.
- **A library for each system.** 17.0, 17.1, 17.2 and 17.3 each have their own `EncoreApps16.dylib` (the name the shims look for). iOS 17
  already has much of what iOS 16 lacks, such as Observation and SwiftData, and a type that exists twice breaks apps, so a library
  never has a type its system has.
- **Swift's hook sections are renamed.** An app can bring its own conformance lookups in a section named after the Swift runtime,
  `__swift60_hooks` or later. iOS 17's runtime reads `__swift59_hooks`, so the patcher gives the section that name (Claude).
- **Names with a pack of conformances are rewritten.** iOS 17's Swift cannot read `HX` in a mangled type name.
  [PackNames17.cpp](../tweak/ios17/compat/PackNames17.cpp) finds where the list starts, and `compat.c` writes it the older way.
- **The list of apps is asked for again when the control app opens**, and `requests` waits up to 15 minutes for an app that is still arriving:
  launchd only tells of new folders, not of what lands in one later. An app whose Info.plist asks for a newer iOS than its program does is
  listed too, as one that needs no patch.
- **UIKit gives up earlier on icon names it does not list**, before it asks the catalog, so `SymbolNames.m` also answers in `_UIAssetManager`.
- **iOS 17 normally applies SVG transforms itself.** The extended build flattens a compact single-group symbol only
  when its raw coordinates extend outside the canvas and its matrix fits the coordinate envelope to the viewBox.
  This works across apps without the iOS 16 vertical offset. Nested, padded and already normalized images pass through.
  The newer TipKit popover falls back to the iOS 17 presentation API, which manages its own visibility and anchor.
  Bottom tab accessories use a bottom safe-area inset and do not collapse into the tab bar.
  Native version overrides leave WebKit's user agent, page scripts and cookie settings alone.
- **Other iOS 16 fixes are omitted.** `OpusAudio.m`, `SceneIdentifier.m`, `DataSourceInvalidation.m`, `WeakReferences.c` and `missing/runtime/ClassNames.cpp`
  repair what iOS 17.0 does right by itself.
- **The control app gets permission for the network.** iPhones made for mainland China ask for each app, but may not ask for one that a
  jailbreak installed. `encore-patch network` allows it once, on those iPhones only; `encore-patch network always` does it on any.
  This has not been tried on such an iPhone.
- decrypt.day downloads are no longer included; the local-decryption row and the Decrypt tab were removed in ios26.27, so credentials
  are managed from the gear and decryption happens automatically during Patch. Exporting an app as an IPA,
  TestFlight betas, and the App Store page without its "Requires iOS" banner are for iOS 16 only.

`/private/var/tmp/encore-installer.off` turns the hook off, as on iOS 16.

## Offline FairPlay decryption

The extended package includes a native CommonCrypto port of [EthanArbuckle/fairplay-decrypt](../tweak/patcher/fairplay_offline.mm)
and uses it automatically while patching. Decryption runs on the phone in `encore-patch`; no computer, external decryptor or
`fairplayd` launch is involved. It supports version 3 and version 5 SUPF records and 448-byte or 440-byte SINF `priv`
records, for encrypted arm64 Mach-O slices.

The 16-byte credential belongs to the Apple ID that bought the apps. The gear at the top right of the home tab opens the credential
manager. Add a credential by pasting its 32 hex characters (Base64 of 16 bytes is also accepted) or by
choosing the `credential.bin` made by `credential-retrieval`; an optional label and Apple ID can be given to each. The list is
`/private/var/tmp/encore-fairplay/credentials.plist` (folder 0700, file 0600, owner `mobile`). On launch a single old
`credential.bin` in that folder, or a copy left in `/var/mobile/Documents/credential.bin`,
`/var/mobile/Documents/fairplay-ios-bundle/credential.bin` or an app group's `Documents/credential.bin` or
`Documents/fairplay-ios-bundle/credential.bin`, is migrated into the list. An existing list, even an empty one, hides those older
copies, so deleting the last credential in the manager sticks. The full credential is never shown, written to the logs or included
in an exported log archive; only a short fingerprint is displayed.
Because the App Store, appstored and installd processes may not be able to read that owner-only list, the control app also keeps
a secret-free `/private/var/tmp/encore-fairplay.ready` marker (`1` while a credential is saved); the installer uses it only as a
fallback and never exposes the credential itself.

When a credential is saved, `encore-patch` reads the Apple ID from the installed app's `iTunesMetadata.plist` and tries the
credentials that name it first, then every other one, each on a fresh copy. If none opens the app, the original decrypt helper is
tried as before. A requested IPA job can name one credential id in `job.plist` to try first; without one, every saved credential is
tried.

The control app no longer has a Decrypt tab: decrypting an installed app or a chosen IPA by hand in the app was removed in ios26.27
along with the local-decryption and decrypt.day prompts. The daemon and command line still support it for manual use. The daemon
handles the requests `fairplay-decrypt` (an app's bundle ID) and `fairplay-ipa` (a job in
`/private/var/tmp/encore-fairplay/job.plist`; the job may name a credential id to try first). A plain IPA made this way is left in
`/private/var/tmp/encore-exports`, where older app builds shared it; the served file is removed after a completed share, and
exported files that nobody fetched are removed after a day. From a terminal the same engine can be used directly:

```
encore-patch decrypt-ipa <encrypted.ipa> <decrypted.ipa> [credential.bin]
encore-patch decrypt-app <bundle id> <decrypted.ipa> [credential.bin]
```

Without a credential path both read the saved list (or the older locations above), trying credentials in the same order as
patching. The output file must not exist.

When a credential is stored, patching an encrypted installed app (the home tab's Patch, or `encore-patch patch`) decrypts a
copy of it with FairPlay first, so apps for iOS 26 can be adapted on iOS 17 without decrypting them elsewhere. This is how an
iOS 26 app installed from the App Store is handled after the installer lets it install. If FairPlay cannot open the app (for
example no saved credential names the Apple ID that bought it, or a library whose SUPF/SINF layout it does not recognise), the
reason is written to `encore-patch.log` and the original `ipadecrypt` helper is tried as before.
Without a credential nothing changes: only the helper is used. Error strings returned by the native engine are strong
references: an earlier build stored them in a per-binary autorelease pool, which crashed `encore-patch` while it was
reporting a failed FairPlay decryption (Gmail on 6.0.261207).

## Building it

On an Apple silicon Mac with Xcode, `ldid`, `ipsw` and Python 3 with NumPy:

```
scripts/modern/swiftrt/fetch_sources.sh                          Swift's sources, for RangeSet
ipsw extract --dyld --dyld-arch arm64e --remote <url of .ipsw>   the shared cache of iOS 17.0, 17.1, 17.2, 17.3 and 18.6
python3 tweak/ios17/reference.py 17.0 <folder of the cache>      once for each of them: what that system exports
python3 tweak/ios17/build_compat.py 17.0                         once for each of 17.0 to 17.3: its library
python3 tweak/ios17/package.py                                   build/ios17/dev.px86.encore-lite17_<version>_iphoneos-arm64.deb
```

`package.py --roothide` makes the package for RootHide (`iphoneos-arm64e`). It ran on iOS 17.2.1.
`package.py 17.0` makes a test package for one system only. `tweak/ios17/package/control` holds the base version and
`tweak/ios17/package.py` appends the `ios26.N` suffix. The GitHub workflow builds both the standalone runtime and the `.deb` on every push.

`build_compat.py` compiles the shims this repository has for iOS 16 together with [tweak/ios17/compat](../tweak/ios17/compat), and exports
what the SDK or iOS 18.6 has and the system lacks. `salvage.py` and `without_dups.py` leave out declarations the system has.

## Finding what is missing

```
encore-patch needs > needs.tsv                      on the phone: every name the installed apps for a newer iOS count on
python3 tweak/ios17/needs.py needs.tsv 17.0 17.1    those that neither the system nor the library has, most wanted first
python3 tweak/ios17/coverage.py 17.0                how much of shims/missing/wanted.txt is covered
```

The extended build produces a separate, short-lived platform index for local import checks. Each sorted
12-byte record is the first 12 bytes of SHA-256 of a UTF-8 iOS 17.0 export name, including its leading underscore.
Compare an app's imports with the index and the built library's exports. Unmatched names are candidates for
review. Weak imports, app frameworks and re-exports still need checking. A match cannot verify runtime behavior.
