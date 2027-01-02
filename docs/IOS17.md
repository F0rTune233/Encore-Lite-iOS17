# iOS 17.0

`dev.px86.encore-lite17` runs App Store apps that require up to iOS 18 on iOS 17.0 with RootHide (`iphoneos-arm64e`).
The package contains only the iOS 17.0 compatibility library; only iOS 17.0 is supported (see
[Current release and support](#current-release-and-support)).
The extended package also downloads, decrypts and patches apps that require iOS 26 or later using the bundled hermes
decryptor (experimental; see [iOS 26+ compatibility](#ios-26-compatibility-experimental)). iOS 26+ needs no saved
credential; when hermes decrypts an app, the App Store account signed in to the phone is used.
For installation and day-to-day use, see [README-iOS17.md](../README-iOS17.md).

It shares the installer hook, the patcher and the control app with the package for iOS 16 ([TWEAK.md](TWEAK.md) describes
the iOS 16 package and the shared source history; this file is the iOS 17 guide). What differs is built with
`ENCORE_SYSTEM=17` or is in [tweak/ios17](../tweak/ios17). Since ios26.25 the control app drops decrypt.day downloads and
the App Store button redirect, so the iOS 17 package no longer installs `EncoreStore`.

It needs ElleKit (1.2 or later recommended), AppSync Unified, ldid and launchctl. SpringBoard has to be restarted once after
AppSync Unified is installed. On RootHide, enable Tweak Injection for the apps to adapt in RootHide Manager → App List.

## Current release and support

The current release package is `dev.px86.encore-lite17_0.5.7-ios17.0-ios26.69_iphoneos-arm64e.deb`.
Its control app reports 0.5.7, build 69. GitHub Actions artifacts are separate from tagged releases.

The latest tagged release is [v0.5.7-ios17.0-ios26.69](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.5.7-ios17.0-ios26.69).
The companion AppSync Unified RootHide release is
[appsync-v118.0-ios17-roothide2](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/appsync-v118.0-ios17-roothide2).

- The artifact contains `usr/lib/encore-lite/17.0` only and is intended for **iOS 17.0** with RootHide
  (`iphoneos-arm64e`). Other iOS versions are not supported.
- The previous release, `ios26.68`, remains on the release page for rollback.

## Extended branch and upstream 0.5.x

This branch retains the separate `dev.px86.encore-lite17` package. The extended workflow builds its library for 17.0.
The [upstream 0.5.7 package](https://github.com/px86-dev/Encore-Lite/blob/299a9d6605dbff9cf04c24a26c7b33092bcaa374/tweak/package/control)
replaces the separate package. Keep only one installed.

### Real-device crash fixes and iOS 18/26 stand-in eliminations in ios26.69

- **SwiftUI `ForEach` row projection (`shims/subviews/Sections.swift`):** `ModifiedContent.writesTag17` now strips
  generic parameters before checking whether the outermost modifier is `_TagTraitWritingModifier` or
  `_TraitWritingModifier`, avoiding false matches on composite modifiers (overlay/background/sheet/contextMenu) wrapping
  nested `.tag(...)` views that caused a `SIGBUS` crash during row projection in Unsplash (regression test added in
  `tests/mobile/ForEach17.swift`).
- **StoreKit `AppTransaction` / `Transaction` (`tweak/ios17/compat/ExternalPurchase17.swift`, `FrameworkSymbols26.m`):**
  Exports JSON-backed `AppTransaction.appTransactionID` (fixing Countdown's NULL-String crash in
  `_StringObject.getSharedUTF8Start()`), `Transaction.priceStorage`, `Transaction.currencyStorage`,
  `Transaction.billingPlanType`, `Product.PurchaseOption.introductoryOfferEligibility(compactJWS:)`, and
  `StoreKitError.unsupported`.
- **Moved `CoreLocation` provider redirect (`tweak/patcher/rewrite.cpp`):** Generalized `movedProvider` so
  `_OBJC_CLASS_$_CLLocation` imported from `MapKit`/`CoreLocationEssentials` redirects to `CoreLocation.framework`
  (adding `LC_LOAD_DYLIB` if absent; tested by `tests/mobile/NativeProviders17.cpp`).
- **Background task hardening, UIKit/SwiftUI/AppIntents/Swift 6.2 additions & `@frozen` ABI alignment:** Hardened
  `BackgroundContinued26.m` (`@try/@catch` + unconditional swizzle; tested in `ContinuedTask17.m`), attached runtime
  `UIInteraction` protocol on `UIScrollEdgeElementContainerInteraction`, added `AXAssistiveAccessEnabled`,
  `UIMenuDisplayPreferences`, `Date.<=`/`>=`, `DynamicProperty._propertyStorageSize`,
  `PreferenceKey._preferenceValuesEqual` default, `EnvironmentValues.toolbarVerticalEdge`,
  `ToolbarItemPlacement.topBarPinnedTrailing`, `ToolbarItemVisibilityPriority.automatic`/`init(higherThan:)`,
  `ToolbarMinimizationBehavior`, `ToolbarVerticalBehavior`, SwiftUI & UIKit `ReservedRegion`,
  `View.containerCornerOffset`/`swipeActionsContainer`, `UITraitCollection.systemTraitsAffectingVerticalBarEdge`,
  `Task`/`UnsafeCurrentTask.escalatePriority(to:)`, `CSSearchableItemAttributeSet.associateAppEntity(_:priority:)`,
  `AppIntents.ConfirmationConditions`, and `EnvironmentValues.isDynamicIslandLimitedInWidth`, and aligned `@frozen`
  layouts for `Color.ResolvedHDR`, `TupleSliderTickContent`, `TypographicBounds`, and `DrawingOptions`.
- Build metrics: 65/65 overlay groups compiled with 0 compiler omissions, 9,841 linked names (9,866 defined external
  symbols), 5,149 iOS 17.0 imports checked with 0 absent strong (6 absent weak).

### Hermes bundled and iOS 26+ credential gate removed in ios26.68

- **hermes is bundled.** The prebuilt hermes v5 decryptor is now packaged as `usr/libexec/encore-lite/hermes` (about
  18.7 MB, installed 0755) instead of being downloaded at runtime. `tweak/ios17/package.py` checks
  `third_party/hermes/hermes-arm64-3` against the pinned SHA-256 before packaging; the binary is copied verbatim with
  its own signature. The wrapper starts no download. First use per App Store account still needs network for hermes'
  Apple restore-image and account cache.
- **No saved credential is needed for iOS 26+.** The installer no longer checks the saved 16-byte credentials for its
  iOS 26+ routing. The extended build reports 27.2.1 / 24B156 on App Store pages and routes each purchase or download
  to 17.0, 18.7 or 27.2.1 by the app's minimum (unknown minimum: 27.2.1; above 27.2.1: not routed). Store daemons keep
  the 18.7 / 22H20 baseline for update lists, and **Apps You Can Update** now offers iOS 26+ updates without requiring
  a saved credential.
- **Old iOS 26+ credential machinery removed.** The legacy manual `decrypt-ipa` / `decrypt-app` commands, the
  `fairplay-ipa` / `fairplay-decrypt` request endpoints, the `fairplay-apps.plist` list, the `encore-fairplay.ready`
  markers and the `sync-ready` request are gone. The credentials gear and the offline credential engine remain for apps
  **below iOS 26**; their SINF preflight and fallback decrypt helper are unchanged.

### v5 FairPlay via hermes in ios26.64

**Update (ios26.68):** hermes is now bundled and the installer no longer requires a saved credential for iOS 26+.
The paragraphs below describe the `.64` integration history.

New App Store downloads of apps whose minimum is iOS 26 or later can use v5 FairPlay key material. The 16-byte offline
credential route reports this as `credential does not match this app's Apple ID`, and the old helper cannot open it on
iOS 17. In .64 those apps skip both routes and use **hermes**, the v5 decryptor that upstream Encore-Lite integrated:
it emulates the macOS 27 FairPlay stack on the phone and gets the account material from the device's StoreServices
session. The old native offline decryptor remains for apps below iOS 26.

- `tweak/decrypt/encore-decrypt.go` (installed as `usr/libexec/encore-lite/encore-decrypt`) packages the installed
  app, runs hermes, and extracts the decrypted copy. `tweak/patcher/StoreAccounts.h` finds the signed-in App Store
  account matching the app's SINF; the patcher has the required `itunesstored`/keychain entitlements.
- hermes is not bundled. On first use the wrapper downloads the hosted build (about 18.7 MB) from
  `https://repo.px86.dev/encore-lite/hermes-arm64-3`, verifies the pinned SHA-256, and caches it beside the wrapper
  as `usr/libexec/encore-lite/hermes`. First use per account also needs network for hermes' Apple restore-image
  preparation; upstream reports about 7 minutes, then about 1 minute for later apps. A signed-in App Store account is
  required; hermes selects the account from the SINF `user` field, or falls back to the active account.
- **Performance:** iOS 26+ apps go straight to hermes, so they no longer copy the app and try the 16-byte credential or
  old helper first. For apps below iOS 26, a cheap main-SINF preflight skips copying the whole app for a saved
  credential that cannot decode its license. The wrapper starts the first-run hermes download concurrently with IPA
  packing. Decryption is still limited by hermes; a cold account cache is intentionally slow and is reused afterwards.
- The build now installs Go 1.27.x (`actions/setup-go`) and cross-compiles the wrapper for iOS 17.0 with cgo; the
  patcher links `Security` and `sqlite3`. See [Building it](#building-it).

### Audit hardening and recovered shims in ios26.60

This release consolidates fixes from the full-repository and multi-era (iOS 17.1–27) audits:

- **Host & runtime:** `OSVersion.m` now reports `17.7` for iOS 17.1–17.7 targets with full `(major, minor, patch)`
  comparison (verified by `OSVersion17.m`). `SQLiteOctets17.c` wraps `sqlite3_open` and `sqlite3_open16` in addition to
  `sqlite3_open_v2` and exports all three in `FORCED`. `shims/runtime/compat.c` clears `ExtendedFlagsMask` before
  forwarding Swift 6 function metadata lookups to iOS 17.0's legacy entry points. `tweak/patcher/rewrite.cpp` rewrites
  `__swift60_hooks`, `__swift62_hooks`, and `__swift64_hooks` to `__swift59_hooks`. `Descriptors17.s` supplies
  `ScrollTargetBehavior._updateEnvironment...Tq` (absent weak imports drop from 14 to 13; absent strong remains 0).
- **Recovered `_StoreKit_SwiftUI` and iOS 18 UI shims:** `build_compat.py` strips iOS 18+ declarations and orphaned
  extensions from a private copy of `_StoreKit_SwiftUI.swiftinterface` so `EncoreStoreContent17` (`StoreContent.swift`)
  compiles with zero conflicts and zero `NOT COMPILED` modules (6,976 exported names total). `TabGroup17.m` provides
  `UITabGroup`, `UIKitGaps.m` adds `AVCaptureEventInteraction` and `initWithTabs:`, and `ImagePlayground`/`AppIntents`
  Spotlight/`Recurrence.swift` (`isLeapMonth`, `daysOfTheYear` negative offsets)/`UIKitOverlay`/`WebCallback`/`Location17`/
  `GlassChrome17` are updated.
- **Patcher, credentials and AppSync RootHide:** `fairplay_offline.mm` uses mmap-backed reads and 64 MiB chunked writes;
  `FairPlayCredentials.h` replaces process-wide `umask(077)` with `O_NOFOLLOW` atomic temp files and `fchmod`;
  `EncoreLite.m` and `EncoreInstaller.m` harden zlib/dlopen/symlink/plist/EINTR paths; and companion
  `appsync-v118.0-ios17-roothide2` fixes arm64e fat-slice selection, SHA-384/truncated SHA-256 CdHash, overflow-safe
  `cdhash.m`/`dump.cpp` parsing, and standalone Mach-O CdHash support (tested by `AppSyncMachO17.mm`).

### Custom tabs and sheet edges in ios26.59

The tab adaptor registers dynamic properties stored directly on a custom TabContent
before evaluating its body, using the iOS 17.0 reflection runtime entry points so it
builds cleanly even when Xcode omits Swift's `_forEachField` SPI. This lets the
surrounding SwiftUI hierarchy supply its own objects, state and environment. A rendering
test uses independent model objects in two roots. The runtime still requires the app to
supply those objects.

Standard bottom sheets keep the opaque backing introduced in .58. A one-pixel
highlight follows the top corners and fades down the sides. Floating panels retain a
weaker lower edge. Increased contrast uses a stronger stroke. These changes do not
alter selection of detents or the app's controls. Verify actual sheets and custom tab
startup on iOS 17.0.

### Panel layout and Swift metadata in ios26.58

For opted-in apps, standard sheet chrome puts an opaque adaptive gradient behind the presented
children and a single thin contour above them. The two layers follow the rounded host
and detach together. Layout refreshes the visible bars during detent changes. A visible
action can supply the geometry while UIKit replaces the item view. Existing glass and
explicitly hidden shared backgrounds take priority. The system still owns presentation,
input and accessibility. Custom presentations and visual-effect hosts keep their own
background. Verify animated bars and user-drawn panels on a device.

Toolbar visibility is scoped to the hosted SwiftUI row. A partial icon surface still
allows a plate behind the rest of the content. The 17.0 SDK has one constructible
default toolbar kind. If a search controller and an expanded split view are both present,
the fallback prefers the active search affordance. The newer number-pad preference can
be read and changed, but the keyboard still uses its native 17.0 presentation. Text view
delegates with only the newer callbacks receive a single range for each edit or edit menu.
Existing legacy callbacks take priority. A scene delegate can receive a previous geometry
snapshot when the scene connects before the first geometry change.

The tag adapter calls SwiftUI from a separate module to keep the frozen type distinct
from the SDK initializer. Editable text bindings report an estimated insertion point on
accepted string changes. Cursor-only moves, selection driven from app code and multiple
ranges still need native support. Navigation zoom uses matched geometry for SwiftUI
insertion where the origin is still present. UIKit continues to own interactive navigation.
Custom glyph drawing, arbitrary toolbar groups, and a system Control Center gallery
remain outside this implementation.

The release excludes app-specific diagnostics. Version lookups run asynchronously in
the device locale, so a cold cache can fall back to the installed minimum or the package
default. Conflicting version hints no longer identify an app. The build verifies the
downloaded ldid binary. If the Actions cache expires, a local iOS 17.0 shared cache can
rebuild the reference with `scripts/build_ios17_tbds.py`. Hosted runners can instead
use a maintainer-provided HTTPS tar archive of that script's output through
`IOS17_TBDS_URL` and `IOS17_TBDS_SHA256`. Missing reference data stops the build.

The inventory scans public header and Swift availability annotations and extracts
symbol graphs for thirteen frameworks. The later Objective-C candidate table includes
properties, setters, methods and constants after 17.0 through 26.x. Its names do not
prove receiver or ABI compatibility. It never installs guessed zero-return handlers.
The omission log separates declarations already provided from compiler diagnostics,
which can cascade from a single type. Neither count measures visual fidelity.

The 17.0 Swift type reader recognizes parsed sending parameter and result markers.
When the synthetic protocol mechanism is unavailable it can use the legacy spelling
of simple Objective-C protocols without substitutions. Failed internal lookups log
the image offset and length for diagnosis. A SwiftUI associated-type abort alone
does not identify which type failed. These changes do not establish a fix for any
particular application's launch crash.

### Selected upstream 0.6.x changes

This release keeps the separate 0.5.7 package version. It adapts the [upstream 0.6.5 source](https://github.com/px86-dev/Encore-Lite/tree/a2d14927b7fc2533a0df6acf0b16a5bcf4e7e9c0)
for control primary actions, setter encodings, QuartzCore dynamic range constants, font resolution
and scaling, line height and localized text fields. The line spacing approximation uses the
resolved font metrics. Scaling is recalculated when the view is rebuilt. Dynamic range strings
do not change the display hardware. The UIKit glass factories here already supply all four
upstream button configurations with additional material rendering. The older OS library
targets and the plain-text replacement for attributed text editing are excluded.

### Layout and materials in ios26.57

SwiftUI groups adjacent glass of the same tint and kind within one container. Explicit unions
keep their namespace. Views with their own matched geometry or transition stay local. Nested
containers and glass buttons signal that they already supplied a background. UIKit restores
the clipping and corners it changed on effect removal. Floating form sheets get bottom corners.
Shared toolbar plates measure the full label and icon area and use a single foreground stroke.
An individual glass icon does not suppress a larger compound button's backing.

The editor viewport uses scroll bounds, insets, ancestor clipping and bottom controls in text-input
coordinates. It does not subtract the keyboard a second time. A tab content guide follows the
visible bar and expanded shelf. Scroll stopping uses visible offsets, bounds and paging. Zoom
uses the presentation transform when the delegate supplies the zoom view. Native implementations
take precedence. The fallback cannot inspect every private UIKit animation or custom obstruction.

### Automatic glass scope in ios26.56

Only an original minimum deployment target of iOS 26 or later enables automatic bar and panel
decoration. The saved EncoreMinimumOSVersion takes precedence over MinimumOSVersion.
Neither the SDK version nor a reported system version opts in an older app. Missing or invalid
versions and UIDesignRequiresCompatibility retain the older appearance. Full-window presentations
and root controllers are excluded from the panel frame, including after detent changes.

Navigation bars resolve single items as well as groups. When a backing view is unavailable,
the fallback looks for the item's own title or an unambiguous edge control. A foreground stroke
and a material behind the item keep the label and its original action intact.

### App Store purchase routing in ios26.55

The App Store page and the purchase do not always ask Apple in the same process. App Store.app's AMS requests were
already routed per app by `withStoreVersion`; the purchase can instead be started by `appstored`: App Store.app hands
an `ASDPurchase` to `appstored`'s `PurchaseService`, which builds a StoreServices `buyProduct` request rather than an
AMSURLSession request. With only the App Store.app hooks, the page reported 27.2.1 while the purchase and its download
still used the 18.7 baseline (or the real OS), so Apple could reject a newer-iOS app after the password prompt.

- `-[PurchaseService startPurchase:withReplyHandler:]` and `processPurchase:withReplyHandler:` now read
  `ASDPurchase.itemID`, `bundleID` and `buyParameters`, select the version for the app's latest minimum, and keep that
  version active for the download.
- In `appstored`, `appstorecomponentsd` and `itunesstored`, the `NSMutableURLRequest` hooks for
  `setValue:forHTTPHeaderField:`, `addValue:forHTTPHeaderField:`, `setAllHTTPHeaderFields:`, `setHTTPBody:` and
  `setURL:` rewrite `User-Agent`, `X-MMe-Client-Info` and the `buyProduct` plist body (`osVersion`, `mtOsVersion`,
  `osBuildNumber`, `mtOsBuildNumber`), keeping `Content-Length` correct.
- Store daemons report the chosen version through `Device`, `SSDevice` and `ISDevice` `productVersion` and
  `buildVersion`. App Store.app keeps its existing AMS hooks, and update lists stay on the iOS 18.7 baseline.
  `appstored` also announces the chosen version over Darwin notify so the other store daemons use it for the following
  download.
- A minimum is read from the purchase or request when present, otherwise from the process-cached
  `itunes.apple.com/lookup` answer. If the lookup gives no answer, the request falls back to 27.2.1 (in `.55` this
  fallback required a saved credential; since `.68` hermes is bundled and no saved credential is required).
- Diagnostics: status lines add `mreqHook`, `bodyHook` and `purchaseHook`; the action log adds
  `purchase-route track=... bundle=... minimum=... chosen=...` and `buy-route(header|body) ...`. If a download is
  still refused, these lines together with `install-check` distinguish a purchase refusal from install validation.

The offline tests cover purchase objects (properties and dictionaries), the StoreServices headers and body,
`Content-Length`, and the per-minimum routing choices. CI cannot verify Apple's server response; a device run is
still needed.

### iOS 26 interface review in ios26.54

In .54 the host for a panel border follows the visible rounded surface through detent changes.
Navigation items can share a material or opt out. Their original tap targets stay in place.
For the newer PhotosUI callbacks, the two default implementations forward compatible delegate
selectors. The two requirement descriptors have explicit absolute-null markers, as required when
the older protocol lacks these slots. The system picker still owns selection and cancellation.
Media loading uses 17.0 key loading with per-key error handling. CI rejects unknown weak imports
and rejects a weak default witness if its absent protocol requirement is missing from the pair.

The SDK inventory artifact separates availability annotations from public symbol graphs. Name matches
do not verify drawing, hit testing, callbacks or runtime availability. Inspect module errors in summary.json.
The toolbar fallback lays out multiple safe-area children along the bar. Explicit shared backgrounds
can be drawn for direct items with recognizable content and placement. Unknown layouts are preserved.
The container blends nearby horizontal and vertical glass shapes and interactive highlights follow touches.

Views and controllers overriding updateProperties receive an initial pass before layout, with
coalesced invalidation, explicit flushing and one-shot Observation tracking. The attachment hooks
depend on the subclass calling its superclass and the update runs with iOS 17 layout timing.
The adapter checks glass controls for overlapping images, or a glyph sharing its parent with
a stroked shape. It leaves the control and its hit area in place. The bottom fade follows floating
glass actions above scrollable content. Neither behavior requires an application ID. Custom renderers,
sibling overlays and changes between layout passes can escape detection. Check the editor with and
without the keyboard, during sync, while paging and in split view on iOS 17.0. The compact test renders
geometry on macOS and does not exercise the app.

### UIKit bars, corners, glass buttons and UI modifiers in ios26.41 through ios26.45

- Both bottom accessory setters show the supplied content in a rounded material above the standard
  iOS 17 tab bar. The shelf reserves space in the child controllers, releases it on removal, and
  tracks tab-bar visibility via `UITabBarController.viewDidLayoutSubviews` (without KVO on `UITabBar`
  or forcing premature `loadView`) so pushed screens that hide the tab bar also hide the accessory
  and release its bottom inset. `.tabBarMinimizeBehavior(.onScrollDown / .onScrollUp)` propagates to
  the enclosing `UITabBarController` and smoothly collapses/restores the bottom accessory shelf on
  vertical scroll pans (requiring vertical dominance so horizontal swipes never trigger it, and
  keeping `additionalSafeAreaInsets` stable during active drags).
- Toolbar badges support numbers, text, dots and styling on `customView` (in either assignment order)
  and fall back cleanly to standard bar item views when available.
- On iOS 17.0, the four Swift `UIButton.Configuration` glass factories (`glass`, `prominentGlass`,
  `clearGlass`, `prominentClearGlass`) are built directly with public Swift APIs in `UIKit26.swift`
  with translucent prominent tinting so the blur remains visible behind prominent glass buttons.
- `UIView.cornerConfiguration` lazily tracks only dynamic `.capsule` / `.containerConcentric` views
  during `layoutSubviews` (with an ObjC fast-path check and 3-level ancestor lookup for nested
  `contentView`s), keeping static corners at zero runtime overhead.
- Replaced no-op UI, TipKit, Symbols and shared-shim stubs with real iOS 17 behavior:
  - Bidirectional `scrollEdgeEffectStyle(_:for:)` (frosted `.soft` material fade / `.hard` hairline)
    and `scrollEdgeEffectHidden(_:for:)` in both SwiftUI and UIKit (`UIScrollView.frameLayoutGuide`),
    verified pixel-by-pixel in `CheckLocal17` across both modifier orders and partial-edge hiding.
  - `GlassEffectContainer` and `UIGlassContainerEffect` suppress redundant outer blur/slabs whenever
    child glass controls are present while preserving solid/frosted backing for pure-container menus.
  - `EncoreGlassButton` honors destructive roles and uses neutral `.primary` foreground; `ToolbarSpacer(.flexible)`
    emits a real `Spacer()`; `tabViewBottomAccessory` uses a floating glass capsule.
  - `sliderThumbVisibility(_:)` and `listSectionIndexVisibility(_:)` guard non-empty bounds and re-apply
    on `layoutSubviews` without leaking across sibling views.
  - `View.popoverTip` honors `isPresented` via a real `@Binding` host, supports `attachmentAnchor`,
    and exports the iOS 18 non-`isPresented` existential overload.
  - `Symbols17` forwards `.byLayer`/`.wholeSymbol`/`.up`/`.down` and adds `DrawOnSymbolEffect` /
    `DrawOffSymbolEffect`; `ChartsPlots.swift` is linked for `LinePlot` / `AreaPlot`.
  - Shared-shim fixes: `LimitedAvailabilityToolbarContent` (4 → 10 slots), localized `Tab(role: .search)`,
    `ScrollPosition.==` + `ScrollGeometry` `.animating` phase completion, native iOS 17 `extraLargeTitle`
    preserved, `MeshGradient` dark mode & background fallback, `UIViewRepresentableContext.animate`,
    live `Stopwatch` at `Date()`, 120Hz `UIUpdateLink`, and `Glyph17` `hash`/`isEqual:` consistency.

### Container bar, button corner parity & sheet hooks in ios26.49

- **Keep `UIGlassContainerEffect` transparent at all heights when hosting child glass views**
  (`GlassChrome17.m`): fixes the full-width top navigation container bar (`>= 72pt` including safe area)
  incorrectly rendering an opaque rounded slab behind floating glass pills.
- **Exact button corner-radius parity** (`GlassChrome17.m`): inside `UIButton`'s `_UISystemBackgroundView`,
  `EncoreGlassRim17` no longer overwrites `host.layer.cornerRadius` with a capsule radius, instead
  mirroring the button's exact `cornerStyle` (`.large`, `.medium`, `.capsule`) onto both the gradient
  wash and luminous border.
- **Subclass sheet/popover hooks & sandbox-safe diagnostics** (`LiquidGlassUIKit26.m`, `GlassChrome17.m`):
  swizzles `containerViewDidLayoutSubviews` directly on `UISheetPresentationController` and
  `UIPopoverPresentationController` (which override `UIPresentationController`), reads real sheet corner
  radii, and writes opt-in view-tree dumps to `Documents/encore-glass-tree.txt`.

### Liquid Glass buttons, floating panels & sheet chrome in ios26.48

- **UIKit glass buttons** (`UIKit26.swift`, `LiquidGlassUIKit26.m`, `GlassChrome17.m`):
  `UIButton.Configuration.glass()`, `.prominentGlass()`, `.clearGlass()`, and `.prominentClearGlass()`
  now use `encoreButtonGlassEffect17` (`UIGlassEffect` with `isEqual:`/`hash` and `prominent` flag)
  instead of plain `UIBlurEffect` + flat gray stroke, giving every UIKit glass button the full
  4-stop specular sheen, bottom caustic bounce, and luminous diagonal gradient rim.
- **Floating glass panels, drawers & sheets** (`GlassChrome17.m`, `LiquidGlassUIKit26.m`):
  `UIGlassContainerEffect` no longer strips blur/rim on panels (`short >= 72`) containing child glass
  controls; `EncoreGlassRim17` reserves borderless `.cover` mode strictly for full-window unrounded
  lock screens so floating sidebars/drawers/popovers keep frosted elevation and luminous borders;
  `UISheetPresentationController` and `UIPopoverPresentationController` receive a non-interactive
  luminous `EncoreSheetRim17` border so dark-mode sheets float clearly over pure `#000000` canvases.
- **Toolbar & subview safety**: `EncoreGlassRim17` attaches with `zPosition = -1` via `addSubview:`
  instead of shifting `contentView.subviews[0]`; `UIBarButtonItem.setSymbolImage:withContentTransition:`
  now forwards to `setImage:`; opt-in `/private/var/tmp/encore-dump-glass` dumps glass view trees.

### Real-device glass clipping & toolbar layout fixes in ios26.47

- **Clipped glass gradient fill** (`GlassSurface17.swift`, `GlassChrome17.m`, `UIKit26.swift`):
  wrapped the entire SwiftUI `EncoreGlassSurface` fill stack (material, wash, tint, and specular
  `LinearGradient`) in `.clipShape(shape)` so the gradient sheen never renders as a square on iOS 17.0,
  verified with outer-corner pixel assertions in `CheckLocal17`. In UIKit, `EncoreGlassRim17` and
  `UIVisualEffectView.cornerConfiguration` now enforce `masksToBounds` / `clipsToBounds` and inherit
  continuous capsule/panel radii when `UIGlassEffect` is used without an explicit `layer.cornerRadius`.
- **Prevent overlapping toolbar & glass container items** (`Modifiers.swift`, `LiquidGlass26.swift`):
  `LimitedAvailabilityToolbarContent` now lays out multi-child `ToolbarItemGroup` / `ToolbarItem`
  `TupleView`s in an `HStack(spacing: 12)` before erasing to `AnyView`; `GlassEffectContainer` wraps
  direct multi-child `TupleView`s in `HStack(spacing: spacing)` instead of collapsing them into an
  implicit `ZStack`; `ToolbarSpacer(.flexible)` uses `EncoreToolbarGap(fixed: false)` (`minLength: 8`)
  and `EncoreGlassModifier` stops leaking `encoreGlassID` into nested children.

### Full-stack UI wave 2 in ios26.46

- **EncoreLite.app control app UI & performance** (`tweak/app/EncoreLite.m`): cell reuse across all
  six table controllers, shared `NSCache` for app icons across Home/Newer/Versions, off-main-thread
  `.ips` crash report reading, cached section buckets and version counts per refresh tick, Home
  pull-to-refresh, Dynamic Type auto-sizing header, and busy-row activity spinners on export/clear.
- **Navigation bar subtitles** (`LiquidGlassUIKit26.m`, `GlassChrome17.m`, `LiquidGlass26.swift`):
  `UINavigationItem.subtitle` / `attributedSubtitle` and SwiftUI `.navigationSubtitle(...)` render a
  native two-line `EncoreNavTitleStack17` `titleView` (preserving custom app `titleView`s and restoring
  default titles when cleared).
- **Search bar collapse** (`SearchToolbar26.swift`): `.searchToolbarBehavior(.minimize)` now enables
  `navigationItem.hidesSearchBarWhenScrolling` on the enclosing view controller.
- **Fitted sheets** (`Transactions.swift`): `.presentationSizing(.fitted)` and `.fitted(horizontal:vertical:)`
  measure laid-out content height into iOS 17 `.presentationDetents([.height(...)])`.
- **SwiftUI modifier & subview fixes**: chained `.containerValue(...)` modifiers now merge traits instead
  of overwriting earlier keys (`SubviewCollections.swift`); `_TaskModifier2` / `_TaskValueModifier2`
  (`MobileModifiers.swift`) now execute real iOS 17 `Task` lifecycles (with `onAppear` / `onChange` /
  `onDisappear` cancellation) for iOS 18+/26+ deployment-target apps instead of being neutered to no-ops.

### iOS 17 baseline in ios26.40

The control app, tools and runtime target iOS 17.0. The build skips the older widget availability
adapter and iOS 16 touch overrides. It still backports APIs introduced after 17.0, including iOS 18
gesture handling. The historical EncoreApps16.dylib filename is part of the loader contract.
CI checks the runtime and each signed Mach-O slice in the final RootHide package against the 17.0
platform index. It rejects missing required imports and reports absent weak imports.
Weak links need separate checks before use.

The iOS 26 concentric shape fallback uses iOS 17's uneven rounded rectangle. It estimates a radius from
the proposed size when no parent contour is available. UIKit uses the parent layer and current insets,
with a shared radius across the selected corners. The radii are calculated when the configuration is set.

### Selected changes in ios26.39

The comparison uses upstream main at [299a9d6](https://github.com/px86-dev/Encore-Lite/commit/299a9d6605dbff9cf04c24a26c7b33092bcaa374).
The [0.6.0 version change](https://github.com/px86-dev/Encore-Lite/commit/eb50ef5) is on the merged PR branch.
Subsequent mainline commits set the version to 0.5.6 and then 0.5.7.

- Adapted the default glass shape sizing, safe area bar material, bottom accessory placement,
  customizable toolbar overload and button role labels from
  [Glass17.swift](https://github.com/px86-dev/Encore-Lite/blob/299a9d6605dbff9cf04c24a26c7b33092bcaa374/tweak/ios17/compat/Glass17.swift).
  The role markers assume iOS 17's one-byte layout. The default button initializer passes only known
  roles to iOS 17 and uses localized labels for Done, Close, Cancel and Delete.
- Flexible glass buttons expand within their available width. Icon width and spacing reach fallback labels.
  The list index, slider thumb and toolbar visibility modifiers keep the native iOS 17 appearance.
- The fork already has the widget polling and network changes, empty shader snapshot fallback,
  Metal library retargeting, version comparison and pending-update invalidation. Its iOS 17 runtime,
  package layout and update policy are retained. The iOS 16 SwiftUI availability changes do not apply.

Synced from upstream 0.5.0 through 0.5.6:

- The iOS 17 library additions of 0.5.0: SwiftData `ModelContainer.init(for:configurations:)`
  ([ModelContainer17.s](../tweak/ios17/compat/ModelContainer17.s)), `CameraCaptureIntent.AppContext` found in an app's own
  conformance ([AssociatedWitness17.c](../tweak/ios17/compat/AssociatedWitness17.c)), `LockedCameraCaptureManager`
  ([LockedCamera17.swift](../tweak/ios17/compat/LockedCamera17.swift)), `PurchaseIntent.offer`
  ([StoreKit17.swift](../tweak/ios17/compat/StoreKit17.swift)) and the variadic AppIntents resolver
  ([Resolvers17.s](../tweak/ios17/compat/Resolvers17.s)).
- ElleKit 1.2 repair ([shims/common/ElleKitRepair.h](../shims/common/ElleKitRepair.h), 0.5.5): two mistakes in ElleKit 1.2 can
  end an app as it opens. Libraries for apps replace, for ElleKit alone, `memcpy` and `thread_suspend` with bounded versions.
- `widget-memory` uses the upstream 0.5.6 performance fix (issue 136): it watches widget extensions and reads their memory
  limits twenty times a second, but lists processes only after a spawn, so a settled daemon uses about 0.1% of a processor
  instead of 7% or more. The 0.5.6 network-proxy configuration symbols for apps built for iOS 17+ are exported too
  ([shims/missing/uikit/ServiceClasses.m](../shims/missing/uikit/ServiceClasses.m), `build_compat.py`).
- The control app allows itself Wi-Fi and mobile data again after each registration (0.5.4), so an update of the package no
  longer leaves it without network; Export Logs reports the current state. App Store requests also replace the iOS version
  and build in their User-Agent whenever the reported version changes (0.5.1).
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
Glass button configurations keep the transition in their own copied effect. Replacing a visible
symbol uses a crossfade on the image layer unless motion is reduced. This fallback does not reproduce
individual symbol layers or playback options. Plain Swift configurations retain the system behavior. Continued background processing
still requires OS support: the exported classes let Pure Writer create and submit a request, but the
system cannot deliver a continued-processing task on iOS 17.

Not synced: the upstream combined installer/package layout and build without Xcode, iOS 16 composer sizing
(`RepresentableTracking`, which is not part of the library for iOS 17), the `swift_getWitnessTable` authentication hook
(`packs.cpp`, used only by the iOS 16 modern runtime build), the 0.5.3 state-folder/no-op run handling, and the 0.5.5
library-driven patch classification and "Patch Anyway" (they depend on the unified package and launcher changes).

## Liquid Glass on iOS 17.0

The iOS 17.0 runtime approximates explicit glass calls with native materials, a translucent wash, a gradient
rim and press highlights. SwiftUI supports the default capsule, custom shapes, configurable glass buttons,
prominent buttons and glass-only matched geometry. Inside a GlassEffectContainer, explicit unions sharing
a namespace and ID use the first member's material. Aligned shapes within the spacing threshold are bridged.
UIKit supports UIGlassEffect and the four glass button factories in both Swift and Objective-C.
Reduce Transparency uses a solid base. Reduce Motion suppresses the press spring and geometry transition.

**App locks and menus.** The fallback cannot infer authentication state. A glass view covering
the current window safe area gets a solid rectangular base, including the corners. An empty glass
container gets a shaped backing for menu legibility. Containers with child glass effects preserve
the space between controls. A glass control smaller than the safe area may remain translucent at
any size. It never changes the Face ID result. A missing, delayed, clipped or
faded overlay, or content drawn on top of it, can still expose information. Test launch, app switching,
cancel, failure and retry with non-sensitive data on the device before trusting a particular app lock.

This does not replace system bars or enable iOS 26 availability branches. There is no optical refraction,
continuous lens simulation or UIKit container morphing. UIKit container views retain their child effects.
CI compiles a real SDK client and verifies its glass imports against the library and iOS 17.0 exports.
It compares light and dark cover pixels over opposite backdrops and checks the menu interior and corners.
The toolbar samples are macOS renders. Check blur, touch handling inside scroll views, rotation, light/dark
appearance and both accessibility options on a device before relying on visual parity.

## Tested

The historical `ios26.37` build has been built and checked as a package by CI but has not yet been tested on a device.
Only iOS 17.0 is supported; the report below is for an earlier 17.0 build.

| System | Device | |
|---|---|---|
| iOS 17.0 | iPhone 12 mini, Dopamine | ChatGPT, Claude, Gemini, Google Meet, Life Time, Muse, Perplexity and Slack open |

That an app opens does not say that all of it works. Known problems: Airalo ends itself in its payment library, ChatGPT's widget exceeds
the memory limit, and features that need a whole framework of iOS 18, such as Vision's new requests, are not there.
Apps that require iOS 26 can be downloaded, decrypted and patched with the bundled hermes decryptor (below); no saved
credential is needed. Features that need iOS 26 frameworks which were not backported may still be missing.

## Changes since 0.4.15-ios17.0-ios26.36

- **Apps You Can Update finds updates that need iOS 26 or later again.** Since the update list is fetched as iOS 18.7,
  the App Store no longer names those updates. The list now reads every installed app from `installed-apps.plist`
  (written by `encore-patch`), asks Apple's public lookup service about them in batches, grouped by the storefront in
  each app's `iTunesMetadata.plist`, and lists a newer version whose minimum iOS is above 18.7. iOS 26 versions need a
  saved credential; apps that need no patch are checked too, while still staying out of the Apps lists.
- **Previous Versions records updates in the extended build again.** `noteVersions()` now runs in `encore-patch auto`
  as well as `requests`. The version replaced by an App Store update is written to `versions.plist` before the new one
  is patched; Previous Versions still only lists apps whose installed version needs a newer iOS than the phone.
- **The App Store compatibility switch is gone.** Smart per-app version reporting is always on: update lists as iOS
  18.7, downloads as 17.0/18.7/27.2.1 according to each app's minimum iOS (27.2.1 only when a credential is saved).
  The old `/private/var/tmp/encore-installer.off` file is ignored and removed at install. "Get Newer iOS Apps" no
  longer appears on the home tab. The credential manager and routing are unchanged.
- **More diagnostics.** Export Logs now also includes `versions.plist` and `installed-apps.plist` (app IDs, versions and
  storefront numbers; no credentials).

Released as [ios26.37](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.37)
(CI [`52452227513`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52452227513) passed; not yet tested on a device).

## Changes since 0.4.15-ios17.0-ios26.35

- **Apps that need no patch are no longer listed.** `report()` now omits apps that run as the App Store delivered them,
  including those whose `Info.plist` asks for a newer iOS but whose program does not (`fits`). `noteVersions()` also drops
  their old versions, so they no longer appear in Apps or Previous Versions after an update.
- **iOS 26+ compatibility is experimental; credentials remain.** The user-facing description now calls the feature
  "iOS 26+ compatibility (experimental)" and refers to the saved 16-byte credentials, without naming the underlying
  decryption implementation. The credential manager, saved credential list, Apple ID matching and App Store version
  routing are unchanged.

Released as [ios26.36](https://github.com/F0rTune233/Encore-Lite-iOS17/releases/tag/v0.4.15-ios17.0-ios26.36)
(CI [`52446272940`](https://github.com/F0rTune233/Encore-Lite-iOS17/actions/runs/52446272940) passed; not yet tested on a device).

## What differs from iOS 16

- **Updates adapt automatically in the extended build.** The iOS 26 extended package runs `encore-patch auto` when an app
  arrives or a request is made, so App Store installs and updates are patched without opening the control app, as in the
  package for iOS 18. The regular iOS 17 package keeps `encore-patch requests`, which only does what the control app asks
  for. There is no hook in SpringBoard or CommCenter.
- **App updates are installed and then adapted.** The App Store offers versions for iOS 18 and iOS 26+ (the extended build
  uses bundled hermes for 26+ and needs no saved credential) also for installed apps; the extended build lets those
  updates install and `encore-patch` adapts them afterwards, as the package for iOS 18 does. The standard iOS 17 build keeps
  its update hold and `/private/var/tmp/encore-update.<bundle id>`
  markers. `Apps You Can Update` checks every installed app with Apple's public lookup service (`itunes.apple.com/lookup`)
  and lists the versions that need more than the iOS 18.7 update-list baseline; the App Store's own update list cannot
  name those, because it is also fetched as iOS 18.7.
- **Previous versions are noted for apps that need patching.** `versions.plist`, in the state folder, has the version of
  each such app and the ones before, with the App Store's identifier of the version. In the extended build
  `encore-patch auto` records them as well; apps that run as the App Store delivered them are not listed and do not keep
  Previous Versions entries.
- **A library for iOS 17.0.** The package ships `EncoreApps16.dylib` built for iOS 17.0 (the name the shims look for). iOS 17
  already has much of what iOS 16 lacks, such as Observation and SwiftData, and a type that exists twice breaks apps, so the
  library never has a type its system has.
- **Swift's hook sections are renamed.** An app can bring its own conformance lookups in a section named after the Swift runtime,
  `__swift60_hooks` or later. iOS 17's runtime reads `__swift59_hooks`, so the patcher gives the section that name (Claude).
- **Names with a pack of conformances are rewritten.** iOS 17's Swift cannot read `HX` in a mangled type name.
  [PackNames17.cpp](../tweak/ios17/compat/PackNames17.cpp) finds where the list starts, and `compat.c` writes it the older way.
- **The list of apps is asked for again when the control app opens**, and `requests` waits up to 15 minutes for an app that is still arriving:
  launchd only tells of new folders, not of what lands in one later.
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
- decrypt.day downloads are no longer included; the local-decryption row and the Decrypt tab were removed in ios26.27, so
  saved credentials are managed from the gear for apps below iOS 26, and decryption happens automatically during Patch
  (bundled hermes for iOS 26+). Exporting an app as an IPA,
  TestFlight betas, and the App Store page without its "Requires iOS" banner are for iOS 16 only.

## Update list and previous versions

**Compatibility is always on.** There is no switch in the iOS 17 builds. The App Store update list is fetched as
iOS 18.7 / 22H20. In the extended build a single-app download is reported as iOS 17.0 / 21A329 (minimum at most 17.0),
iOS 18.7 / 22H20 (minimum up to 18.7), or iOS 27.2.1 / 24B156 (minimum 26 or later). No saved credential is needed for
the 26+ route: hermes is bundled. The standard iOS 17 build reports up to 18.7. In the extended build, App Store page
scripts and the App Store's own OS checks always see 27.2.1. An old `/private/var/tmp/encore-installer.off` file is
ignored and removed at install. The credential manager is unchanged and still serves apps below iOS 26.

The same per-app version is applied to `appstored`'s `PurchaseService` and StoreServices buy request, so the purchase,
the download and install validation agree (see [App Store purchase routing in ios26.55](#app-store-purchase-routing-in-ios2655)).

**Apps You Can Update** does not read the App Store update list. `encore-patch` writes every installed App Store app to
`installed-apps.plist` (bundle ID, name, installed version, minimum iOS, App Store item ID, storefront). The control app
groups them by storefront, asks Apple's public lookup service (`itunes.apple.com/lookup`) in batches of up to 50, and
lists an app only when the lookup version is newer than installed and its minimum iOS is above 18.7. Versions with a
minimum of 26 or later are offered too (no saved credential is needed); hermes decrypts them after installation. Apps
that need no patch are checked too, but remain out of the Apps lists. Normal updates (minimum 18.7 or lower) are handled
by the App Store's own update list; **Apps You Can Update** is for the versions that list cannot name. If no installed
app has such an update, the list is empty.

**Previous Versions.** `versions.plist` keeps each app's installed version and, for apps that need a later iOS than the
phone, the versions it replaced. In the extended build `encore-patch auto` calls `noteVersions()` on every pass; before
ios26.37 it did so only in `requests` mode, so the extended build recorded nothing. History before ios26.37 was not
recorded and cannot be reconstructed. Apps that run as the App Store delivered them are not listed and do not keep
Previous Versions entries.

**Export Logs** includes `versions.plist` and `installed-apps.plist` in addition to the existing state files. They
contain app IDs, versions and numeric storefronts, never credentials.

## iOS 26+ compatibility (experimental)

Decryption runs on the phone in `encore-patch`; no computer or external decryptor is involved. Which engine is used
follows the app's original minimum iOS:

- **Below iOS 26:** the native CommonCrypto offline decryptor (`fairplay_offline.mm`) uses the saved 16-byte credentials.
  It supports encrypted arm64 Mach-O slices in the layouts used by those apps and falls back to the original decrypt
  helper when a credential does not decode the app.
- **iOS 26 or 27:** these apps use v5 FairPlay and are decrypted by hermes through
  `usr/libexec/encore-lite/encore-decrypt`. The 16-byte credential route and the old helper are not tried, and no saved
  credential is needed. hermes is bundled in the package as `usr/libexec/encore-lite/hermes` (about 18.7 MB, SHA-256
  pinned at package build time); the wrapper does not download it. A signed-in App Store account is required. First use
  per account still needs network for hermes' Apple restore-image preparation and account cache: upstream reports about
  7 minutes for the first app and about 1 minute for later ones. This path is experimental: some apps, libraries or
  networks may still be unsupported. See
  [v5 FairPlay via hermes](#v5-fairplay-via-hermes-in-ios2664).

The 16-byte credential belongs to the Apple ID that bought the apps, and is used only for apps below iOS 26. The gear at
the top right of the home tab opens the credential manager. Add a credential by pasting its 32 hex characters (Base64 of
16 bytes is also accepted) or by choosing a `credential.bin` file; an optional label and Apple ID can be given to each.
The list lives in a private folder under `/private/var/tmp` (folder mode 0700, file mode 0600, owner `mobile`). On launch
a single old `credential.bin` left in the earlier locations is migrated into the list. An existing list, even an empty
one, hides those older copies, so deleting the last credential in the manager sticks. The full credential is never shown,
written to the logs or included in an exported log archive; only a short fingerprint is displayed.

For apps below iOS 26, when a credential is saved, `encore-patch` reads the Apple ID from the installed app's
`iTunesMetadata.plist` and tries the credentials that name it first, then every other one, each on a fresh copy. A cheap
main-SINF preflight skips the copy for a credential that cannot decode the license. If none opens the app, the original
decrypt helper is tried as before. Apps for iOS 26 or 27 use hermes instead and do not consult the saved credential list;
the installer and App Store routing no longer require a saved credential for them either.

The control app has no Decrypt tab (removed in ios26.27), and ios26.68 removed the old manual `decrypt-ipa`/`decrypt-app`
commands and the FairPlay IPA request endpoints. Decryption happens automatically during Patch (or the automatic
adaptation pass): install an iOS 26+ app from the App Store and let Encore Lite decrypt and adapt it.

For iOS 26+ apps installed from the App Store, hermes decrypts the installed copy and `encore-patch` then adapts it on
iOS 17. If hermes cannot run (no App Store account is signed in, the app was bought with another account, the network
or Apple's server fails, or a library layout is not recognised), the reason is written to `encore-patch.log`; there is
no fallback to the old 16-byte credential or helper for v5. The hermes account cache is kept under root's home; keep
network access for the first decryption of each account.

## Building it

The release build is defined in
[`.github/workflows/build-encore-lite17-ios26-roothide.yml`](../.github/workflows/build-encore-lite17-ios26-roothide.yml)
and runs on `macos-26-intel`. It restores the iOS 17.0 TBD cache, prepares `build/ios17/ref/17.0` and `build/ios17/sdk.txt`,
fetches the Swift sources, then builds the library and the package:

```sh
python3 tweak/ios17/build_compat.py 17.0 tweak/ios17/extra-wanted.txt --ios26
python3 tweak/ios17/package.py --roothide --release --ios26 17.0
```

For a clean local build on an Apple silicon Mac with Xcode, `ldid`, `ipsw`, Go 1.27 or newer (cgo is enabled) and Python 3
with NumPy, prepare the iOS 17.0 reference and Swift sources first:

```sh
ipsw extract --dyld --dyld-arch arm64e --remote <url of the iOS 17.0 IPSW> -o build/ios17-cache
python3 tweak/ios17/reference.py 17.0 <folder containing dyld_shared_cache_arm64e>
bash scripts/modern/swiftrt/fetch_sources.sh
```

Then run the two build commands above. `reference.py` writes `build/ios17/ref/17.0`; `build_compat.py` reads the SDK,
`build/ios17/sdk.txt` and `ref/17.0/have.txt`. Only iOS 17.0 is built; the package contains only
`usr/lib/encore-lite/17.0`.

`package.py --roothide --release --ios26 17.0` makes the RootHide package (`iphoneos-arm64e`) in
`build/ios17/dev.px86.encore-lite17_<version>_iphoneos-arm64e.deb`. The `ios26.N` suffix is set in
`tweak/ios17/package.py`; the base version is in `tweak/ios17/package/control`. On pushes to `main` that change build
inputs, the GitHub workflow builds both the standalone runtime and the `.deb`; documentation-only pushes are skipped.
The workflow does not rebuild or re-sign hermes: `package.py` verifies `third_party/hermes/hermes-arm64-3` against
`HERMES_SHA256` and copies the prebuilt binary into the package at `usr/libexec/encore-lite/hermes`. The Go-built
`encore-decrypt` wrapper is separate and is built by the same package step.

`build_compat.py` compiles the shims this repository has for iOS 16 together with [tweak/ios17/compat](../tweak/ios17/compat), and exports
what the SDK or iOS 18.6 has and the system lacks. `salvage.py` and `without_dups.py` leave out declarations the system has.

## Finding what is missing

```
encore-patch needs > needs.tsv                      on the phone: every name the installed apps for a newer iOS count on
python3 tweak/ios17/needs.py needs.tsv 17.0         those that neither the system nor the library has, most wanted first
python3 tweak/ios17/coverage.py 17.0                how much of shims/missing/wanted.txt is covered
```

The extended build produces a separate, short-lived platform index for local import checks. Each sorted
12-byte record is the first 12 bytes of SHA-256 of a UTF-8 iOS 17.0 export name, including its leading underscore.
Compare an app's imports with the index and the built library's exports. Unmatched names are candidates for
review. Weak imports, app frameworks and re-exports still need checking. A match cannot verify runtime behavior.
