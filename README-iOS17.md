# Encore Lite for iOS 17.0 (Dopamine-RootHide)

Encore Lite for iOS 17.0 runs App Store apps that require iOS 17.1–18 on a jailbroken iPhone or iPad with iOS 17.0.
The experimental iOS 26+ path also downloads, decrypts and adapts apps that require iOS 26 or later, using the bundled
hermes decryptor; it needs a signed-in App Store account and network access on first use. The source is GPL-3.0; no
Apple closed-source binaries are included.

## Current build

The RootHide workflow builds **0.5.7-ios17.0-ios26.70** for iOS 17.0. This fork ports selected
[upstream changes](docs/IOS17.md#extended-branch-and-upstream-05x) and adds glass button, menu,
toolbar and app-lock backdrop fallbacks. Page coverage is relative to the window safe area. Verify each app lock with
non-sensitive content before relying on it. See [glass limitations](docs/IOS17.md#liquid-glass-on-ios-170).

This build also covers StoreKit group selection, shared-album presentation, zoom transitions, HDR image
metadata, and authorized on-device speech recognition. The photo bridge requires existing library access
and an editable shared album. Speech accepts caller-supplied audio only. AlarmKit cannot schedule a
system alarm on 17.0 and reports this explicitly.

## Current release

[v0.5.7-ios17.0-ios26.69](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.5.7-ios17.0-ios26.69) is
the current release. It is the RootHide package `dev.px86.encore-lite17` for `iphoneos-arm64e`, built by
[`build-encore-lite17-ios26-roothide.yml`](.github/workflows/build-encore-lite17-ios26-roothide.yml).
The companion AppSync Unified RootHide package is
[appsync-v118.0-ios17-roothide2](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/appsync-v118.0-ios17-roothide2).

The release artifact contains the **iOS 17.0** compatibility library (`usr/lib/encore-lite/17.0`) and targets
iOS 17.0 with RootHide (`iphoneos-arm64e`). Only iOS 17.0 is supported.

## What changed in ios26.70

- SwiftUI subview metadata is now resolved on a matching tag or value request. The typed
  projection borrows modifier fields and caches the result, with explicit overrides and
  inherited values preserved. This targets the .69 startup stack in Unsplash.
- Rounded containers use an ordinary modifier body for lists and the native single-view path.
  This targets the .69 SwiftUI list assertion seen in Countdown.
- Text fields and search bars forward legacy editing callbacks to newer multi-range delegates
  when the app supplies only the newer method. Existing single-range methods win.
- The build runs additional tests for multi-row layout, tags, editing and menu callbacks.
  Real-device startup still needs verification on iOS 17.0.

## What changed in ios26.69

- **SwiftUI row-projection crash fix (`ModifiedContent.writesTag17`).** Tightened modifier-name matching to inspect
  only the outermost modifier type (before `<`), preventing composite modifiers (such as `_OverlayModifier`,
  `_BackgroundModifier`, `_SheetModifier`, `_ContextMenuModifier`) that wrap nested `.tag(...)` views from being
  misclassified and corrupting large SwiftUI modifier copies during `ForEach` row projection (insufficient for the later Unsplash metadata crash).
- **StoreKit `AppTransaction` & `Transaction` accessors.** Implemented `AppTransaction.appTransactionID` (JSON-backed,
  returning `""` instead of a zero stand-in that crashed `_StringObject.getSharedUTF8Start()` at `0x18` in Countdown),
  plus `Transaction.priceStorage`, `Transaction.currencyStorage`, `Transaction.billingPlanType`,
  `Product.PurchaseOption.introductoryOfferEligibility(compactJWS:)`, and `StoreKitError.unsupported`.
- **Moved `CoreLocation` provider redirect (`rewrite.cpp`).** Redirects symbols moved out of `CoreLocation` on
  iOS 18+/26 (such as `_OBJC_CLASS_$_CLLocation` imported via `MapKit` / `CoreLocationEssentials` in Unsplash and its
  widgets) back to `/System/Library/Frameworks/CoreLocation.framework/CoreLocation`.
- **Runtime & UIKit/SwiftUI/AppIntents/Swift 6.2 compatibility.** Hardened `BGTaskScheduler` continued-task
  registration with unconditional swizzling and `@try/@catch`; added runtime `UIInteraction` protocol attachment on
  `UIScrollEdgeElementContainerInteraction`; implemented `AXAssistiveAccessEnabled`, `UIMenuDisplayPreferences`,
  `Date.<=`/`>=`, `DynamicProperty._propertyStorageSize` (`nil`), `PreferenceKey._preferenceValuesEqual` default,
  `EnvironmentValues.toolbarVerticalEdge` (`nil`), `ToolbarItemPlacement.topBarPinnedTrailing`,
  `ToolbarItemVisibilityPriority.automatic`/`init(higherThan:)`, `ToolbarMinimizationBehavior`,
  `ToolbarVerticalBehavior`, `ReservedRegion` (SwiftUI & UIKit), `View.containerCornerOffset`/`swipeActionsContainer`,
  `UITraitCollection.systemTraitsAffectingVerticalBarEdge`, `Task`/`UnsafeCurrentTask.escalatePriority(to:)`,
  `CSSearchableItemAttributeSet.associateAppEntity(_:priority:)`, `AppIntents.ConfirmationConditions`, and
  `EnvironmentValues.isDynamicIslandLimitedInWidth`; aligned `@frozen` layouts for `Color.ResolvedHDR`,
  `TupleSliderTickContent`, `Text.Layout.TypographicBounds`, and `Text.Layout.DrawingOptions`.

Reapply compatibility to previously adapted apps (especially Unsplash, Countdown, Chrome, OmniFocus, Claude, and
Gemini) after updating so the patcher picks up the new `CoreLocation` redirect and newly exported symbols.

## What changed in ios26.68

- **Hermes is bundled; iOS 26+ no longer uses saved credentials.** The prebuilt hermes v5 decryptor now ships in the
  package as `usr/libexec/encore-lite/hermes` (SHA-256 pinned; no runtime download). App Store routing, iOS 26+ update
  offers and downloads no longer require a saved credential; hermes uses the App Store account signed in to the phone.
  Saved 16-byte credentials remain only for apps below iOS 26.
- Removed the legacy manual credential-decryption commands and IPA request endpoints, and the credential readiness
  markers the installer used for the old gate. The credentials gear stays for apps below iOS 26. First use of hermes per
  account still needs network for its Apple restore-image and account cache. See
  [implementation and limitations](docs/IOS17.md#hermes-bundled-and-ios-26-credential-gate-removed-in-ios2668).

## What changed in ios26.67

- Project structural SwiftUI rows through their concrete type. Defer single-row
  conditionals and extract tagged row metadata on demand.
- Bridge rounded containers through the iOS 17 native shape modifier and
  supply the matching shape and modifier conformances.
- Carry app entity identifiers on view-local UIKit attachments and supply the
  adaptive image glyph attribute key. System intent services still depend on iOS.
- Keep Vision settings on the worker queue, discard results after cancellation,
  and provide normalized point and rectangle conversions.

## What changed in ios26.66

- Keep the iOS 17.0 implementations of MKMapItemIdentifier, MKMapItemRequest and UIColorEffect.
  New constructors are supplied only when absent. Existing map feature lookups remain native.
  An identifier-only lookup without system support reports an error.
- Extend MapKit address and geocoding support, UIKit menu and scene integration, Vision,
  Metal and Swift concurrency compatibility. These additions still depend on the device's capabilities.
- Retain the typed SwiftUI row and background registration fixes from ios26.65.

## What changed in ios26.65

- Construct SwiftUI rows and collapsible sections with their actual view types. Defer leaf builders
  until SwiftUI requests their bodies. This targets a launch crash while enumerating subviews.
- Provide typed container tags, Equatable preference comparisons, the principal toolbar position and
  a real result type for list margins. On 17.0, margins use the scroll container and can affect adjacent sections.
- Decline wildcard-only continued processing registrations before reaching the iOS 17 scheduler.
  Ordinary tasks and explicitly listed identifiers still use the system scheduler.
- Adopt UIInteraction for the capture bridge. iOS 17.0 has no native capture button event source.

Reapply compatibility to previously adapted apps and their extensions to replace old placeholder bindings.

## What changed in ios26.64

- **iOS 26/27 v5 FairPlay with hermes.** Apps whose minimum is iOS 26 or later now decrypt through the upstream hermes
  v5 path (`encore-decrypt`). Fresh versions such as Pure Writer 1.0.39 and Unsplash 2026.09.1, which the old 16-byte
  credential path reported as a credential mismatch, no longer use that path. Apps below iOS 26 keep the native offline
  decryptor.
- **Performance.** The hermes wrapper downloads the first-run binary while it packs the app; older apps preflight their
  main SINF so a credential that cannot decode the license no longer copies the whole app before failing.
- First iOS 26+ decryption needs network: hermes (about 18.7 MB, SHA-256 pinned) is downloaded on first use, and hermes
  prepares its account cache (upstream reports about 7 minutes for the first app and about 1 minute for later ones). It
  also needs an App Store account signed in to the phone. See
  [v5 FairPlay via hermes](docs/IOS17.md#v5-fairplay-via-hermes-in-ios2664).

## What changed in ios26.60

- **iOS 17.1–17.7 and runtime hardening:** Fixes iOS 17.1–17.7 OS version spoofing (`OSVersion.m`), wraps
  `sqlite3_open` and `sqlite3_open16` alongside `sqlite3_open_v2`, clears Swift 6 `ExtendedFlagsMask` before
  forwarding to legacy function metadata entry points, rewrites `__swift60_hooks`/`__swift62_hooks`/`__swift64_hooks`,
  and adds `ScrollTargetBehavior._updateEnvironment` witness descriptor (reducing absent weak imports to 13, with 0 absent strong).
- **Recovered shims (0 `NOT COMPILED`, 6,976 exports):** Restores `_StoreKit_SwiftUI` `StoreContent` and
  subscription option group builders (`EncoreStoreContent17`) cleanly against a stripped iOS 17.0 SDK interface;
  adds `TabGroup17.m` (`UITabGroup`), `AVCaptureEventInteraction` / `initWithTabs:`, `ImagePlayground` controller,
  `AppIntents` Spotlight bridge, leap-month/year-day recurrence fixes, and `UIKitOverlay`/`WebCallback`/`Location17`/`GlassChrome17` fixes.
- **Patcher, installer and credential security:** Switches offline FairPlay decryption to mmap + 64 MiB chunked writes,
  replaces non-thread-safe `umask(077)` credential writes with `O_NOFOLLOW` atomic temp files + `fchmod`, hardens
  `EncoreLite.m` and `EncoreInstaller.m`, and accompanies `appsync-v118.0-ios17-roothide2` (arm64e fat-slice ranking,
  SHA-384/truncated SHA-256, overflow-safe `cdhash.m`/`dump.cpp`, standalone Mach-O CdHash).
- See [implementation and limitations](docs/IOS17.md#audit-hardening-and-recovered-shims-in-ios2660).
  The [previous build](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.5.7-ios17.0-ios26.59)
  remains available for rollback.

## What changed in ios26.59

Custom `TabContent` types now register direct dynamic properties (`@Environment`, `@EnvironmentObject`,
`@State`) via the iOS 17.0 reflection runtime before evaluating `body`. Standard bottom sheets keep the
adaptive opaque backing with a softer one-pixel top-corner highlight that fades down the sides, while
floating panels retain a gentle lower edge. See
[implementation and limitations](docs/IOS17.md#custom-tabs-and-sheet-edges-in-ios2659).
The [previous build](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.5.7-ios17.0-ios26.58)
remains available for rollback.

## What changed in ios26.58

Standard sheets gain a backing during presentation and toolbar buttons refresh while the sheet moves.
This update also improves text edits, navigation subtitles and login cancellation. It removes temporary
app-specific diagnostics. See [implementation and limitations](docs/IOS17.md#panel-layout-and-swift-metadata-in-ios2658).
The [previous build](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.5.7-ios17.0-ios26.57)
remains available for rollback.

## What changed in ios26.57

- Automatic glass follows the original deployment target and respects design compatibility.
  Full-window views are excluded from sheet outlines.
- Nearby compatible SwiftUI glass elements share a surface. UIKit navigation items use
  the visible bounds of their text and images. See the [layout notes](docs/IOS17.md#layout-and-materials-in-ios2657).
- Editor viewport, scroll and zoom control, tab visibility and content guides use UIKit state.
  These remain approximations on iOS 17.0 and need on-device validation.

## What changed in ios26.55

- **App Store purchases are routed in `appstored`, not only in App Store.app.** The `PurchaseService` purchase and
  StoreServices `buyProduct` headers and body now use the per-app version (17.0, 18.7, or 27.2.1 with a credential).
  A 26+ app no longer passes the page check and password prompt only to be refused with "requires a newer iOS".
- **Store daemons report the chosen version** through `Device`, `SSDevice` and `ISDevice`, while update lists stay on
  the iOS 18.7 baseline. Status lines add `mreqHook`, `bodyHook` and `purchaseHook`; the action log adds
  `purchase-route` and `buy-route(header)` / `buy-route(body)`.

## What changed in ios26.37

- **Apps You Can Update** checks every installed App Store app through Apple's public lookup service and finds
  updates whose latest version needs more than the iOS 18.7 update-list baseline, including iOS 26+ versions.
- **Previous Versions** records the version replaced by those updates again. The extended build runs
  `encore-patch auto`, which now records version history before patching.
- **The compatibility switch is gone.** Smart per-app version reporting is always on.
- Export Logs now also includes `versions.plist` and `installed-apps.plist` (no credentials).

## Install

1. Install **ElleKit**, **AppSync Unified**, `ldid` and `launchctl`. The package suggests AppSync Unified and conflicts
   with `dev.px86.encore-lite`; keep only one Encore Lite package installed.
2. Install the `.deb` with Sileo or another package manager. Restart SpringBoard if Sileo asks.
3. SpringBoard has to be restarted once after AppSync Unified is installed, or it refuses adapted apps because of
   their signature.
4. On RootHide, open **RootHide Manager → App List** and enable **Tweak Injection** for the apps you want adapted.
   Also check that the App Store and the system download processes have injection enabled.
5. Open **Encore Lite** from the Home Screen. No app is patched during installation.

## Use

- **Apps** lists only apps that need a patch or are already patched. Apps that run as the App Store delivered them
  are hidden. Tap an app to patch it now, update its patch, restore it, or open it.
- **Automatic patching.** The extended package runs `encore-patch auto`; App Store installs and updates are adapted in
  the background, usually within 20–60 seconds. If an app still shows as unpatched or fails, use **Patch** in Encore
  Lite. iOS 26+ patching is experimental and may need a manual retry.
- **Credentials.** The gear at the top right manages 16-byte credentials and their optional labels and Apple IDs, for
  apps below iOS 26. They stay on the phone and are never written to logs or exports. Patching tries the credential
  matching the app's Apple ID first, then the others. iOS 26+ needs no saved credential: the bundled hermes decryptor
  uses the App Store account signed in to the phone.
- **Updates.** The App Store update list is fetched as iOS 18.7. A single-app download is reported as iOS 17.0, 18.7
  or 27.2.1 according to the app's minimum iOS; iOS 26+ versions use 27.2.1 and need no saved credential. Normal updates
  appear in the App Store's own Updates tab.
- **Apps You Can Update** is for updates that the iOS 18.7 update list cannot name. It reads every installed app,
  queries Apple's public lookup service by storefront, and lists newer versions whose minimum iOS is above 18.7.
  Tap one to open the App Store page and update; iOS 26+ versions are decrypted automatically with bundled hermes and
  need no saved credential. Pull down to look again.
- **Previous Versions** shows the versions replaced by updates of apps that need a newer iOS than the phone. The
  extended build records them from ios26.37 on. Earlier history was not recorded by ios26.36 and older, so it cannot
  be filled in retroactively.
- **No compatibility switch.** App Store compatibility is always on; update lists stay at 18.7 and each download gets
  the version above. An old `/private/var/tmp/encore-installer.off` file is ignored and removed at install.

## Logs and troubleshooting

- **Export Logs** in Encore Lite collects the logs, crash reports concerning Encore, `status.plist`, `failures.plist`,
  `versions.plist`, `installed-apps.plist` and app records. It never includes credentials.
- **Live Log** shows `encore-patch` and the decrypt helper as they write.
- If an app crashes after automatic adaptation, try **Patch** once more in Encore Lite and export the logs.
- To log every missing symbol an adapted app asks for, create `/private/var/tmp/encore-log-missing`; the calls are
  written to `/private/var/tmp/encore-missing-calls.txt`.
- iOS 26+ compatibility is experimental: not every app and library layout works. Features that need iOS 26
  frameworks which were not backported may still be missing.

## Documentation and builds

- Behavior, credentials, update checks, limitations and builds: [docs/IOS17.md](docs/IOS17.md)
- Shared installer, patcher and control-app background: [docs/TWEAK.md](docs/TWEAK.md) describes the iOS 16 package
  and shared source history; the iOS 17 differences are in [docs/IOS17.md](docs/IOS17.md).
- CI workflow: [`.github/workflows/build-encore-lite17-ios26-roothide.yml`](.github/workflows/build-encore-lite17-ios26-roothide.yml)
- AppSync Unified for iOS 17 RootHide: see the separate AppSync release and `appsync-ios17-roothide/`
- License: [GPL-3.0](LICENSE); third-party terms: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Not affiliated with Apple or any app developer. App names belong to their owners.
