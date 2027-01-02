#!/usr/bin/env python3
"""Build EncoreApps17.dylib: what apps for iOS 18 need and iOS 17.0 lacks, and nothing iOS 17.0 has.

  build_compat.py VERSION [WANTED]        VERSION: 17.0, 17.1 ... as given to reference.py, which has to have read that system
                                          WANTED: names some app lacks, one per line, to report which of them are covered

A name is exported if the current SDK has it and iOS 17.0 has not (build/ios17/sdk.txt and ref/VERSION/have.txt), or if it is in FORCED. A source that
declares a type iOS 17.0 has would give that type twice: DEDUPED ones lose the declaration (without_dups.py), others stop the build.
"""
import hashlib, json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent.parent / 'scripts')]
import compat_symbols
from without_dups import without_dups
from salvage import salvage, type_names
from native17 import project, verify_native

ROOT = Path(__file__).resolve().parent.parent.parent
os.environ.setdefault('CLANG_MODULE_CACHE_PATH', str(ROOT / 'build/module-cache/ios17'))
IOS26 = '--ios26' in sys.argv
POS = [a for a in sys.argv[1:] if a != '--ios26']
VERSION = POS[0]
REF = ROOT / 'build/ios17/ref' / VERSION
SHIMS, OUT = ROOT / 'shims', REF / 'compat'
SWIFT_SOURCES = ROOT / 'build/modern/swiftrt/swift-6.4.2/stdlib/public/core'
SDK = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
TARGET = 'arm64-apple-ios17.0'
SWIFT = ['xcrun', 'swiftc', '-sdk', SDK, '-target', TARGET, '-O', '-wmo', '-enable-library-evolution', '-parse-as-library', '-suppress-warnings',
         '-Xfrontend', '-disable-availability-checking', '-Xfrontend', '-disable-autolink-frameworks', '-Xfrontend',
         '-disable-cross-import-overlays', *(['-D', 'ENCORE_IOS26'] if IOS26 else [])]
CLANG = ['clang', '-target', TARGET, '-isysroot', SDK, '-O2', '-w', '-DENCORE_SYSTEM=17', *(['-DENCORE_IOS26'] if IOS26 else [])]
# name, sources, ABI module name (None: the names are given in the source), more flags
MODULES = [
    ('EncoreConcurrency', ['subviews/Concurrency.swift'], None, []),
    ('EncoreAsyncDefault', ['mobile/AsyncIteratorNext.swift'], None, []),
    ('EncoreAsyncNext', ['missing/runtime/AsyncNext.swift'], None, []),
    ('EncoreContinuations', ['mobile/Continuations.swift'], None, []),
    ('EncoreCodable128', ['missing/runtime/CodableInt128.swift'], 'Swift', []),
    ('EncoreCurrency', ['missing/runtime/CurrencyNotation.swift'], None, []),
    ('EncoreTaskExecutors', ['missing/runtime/TaskExecutors.swift'], 'Swift', ['-Xfrontend', '-enable-builtin-module']),
    ('EncoreVDSP', ['missing/runtime/VDSPStatistics.swift'], None, []),
    ('MarketplaceKit', ['marketplace/AppDistributor.swift'], None, []),
    ('ContactProvider', ['contact-provider/Availability.swift', '../tweak/ios17/compat/Contacts17.swift'], None, []),
    ('ImagePlayground', ['image-playground/Availability.swift', 'image-playground/Controller.swift'], None, []),
    ('EncoreControls', ['controls/ControlCenter.swift'], 'WidgetKit', []),
    ('E17Controls', ['../tweak/ios17/compat/Controls17.swift', '../tweak/ios17/compat/Window17.swift'], 'SwiftUI', []),
    ('E17Scroll', ['../tweak/ios17/compat/Scroll17.swift'], None, []),
    ('E17DiscreteFormat', ['../tweak/ios17/compat/DiscreteFormat17.swift'], 'Foundation', []),
    ('EncoreNativeTag17', ['../tweak/ios17/compat/NativeTag17.swift'], None, []),
    ('EncoreMobileModifiers', ['subviews/MobileModifiers.swift'], 'SwiftUI', ['-DENCORE_MOBILE', '-DENCORE_TAG17']),
    ('EncoreWidgetKitMissing', ['missing/swiftui/Controls.swift', '../tweak/ios17/compat/Widgets17.swift'], 'WidgetKit', []),
    ('EncoreWidgetsMore', ['widgets/Widgets.swift'], 'WidgetKit', []),
    ('EncorePasskeys', ['missing/frameworks/Passkeys.swift'], 'AuthenticationServices', []),
    ('EncoreIntents', ['mobile/StoreKitTransactions.swift'], None, []),
    ('EncoreSidebar17', ['../tweak/ios17/compat/Sidebar17.swift'], 'UIKit', []),
    ('EncoreTraits17', ['../tweak/ios17/compat/Traits17.swift'], 'UIKit', []),
    ('EncoreStoreAdditions', ['missing/uikit/StoreKitAdditions.swift'], None, []),
    ('EncoreLockedCamera', ['missing/frameworks/LockedCamera.swift'], 'LockedCameraCapture', []),
    ('EncoreGameControllerEvents', ['missing/frameworks/GameControllerEvents.swift'], '_GameController_SwiftUI', []),
    ('EncoreAlarmKit', ['missing/frameworks/AlarmKit.swift'], 'AlarmKit', []),
    ('EncoreIntentLists', ['missing/frameworks/IntentLists.swift'], '_AppIntents_UIKit', []),
    ('EncoreStringSpan', ['missing/runtime/StringSpan.swift'], None, []),
    ('EncoreParameterDefaults', ['intents/ParameterDefaults.swift'], None, []),
    ('EncoreParameters', ['intents/Parameters.swift'], None, []),
    ('EncoreIntentFiles', ['intents/Files.swift'], None, []),
    ('EncoreIntentDisplay', ['intents/Display.swift'], None, []),
    ('EncoreShortcuts', ['intents/Shortcuts.swift'], None, []),
    ('EncoreAppIntentsAdditions', ['missing/frameworks/AppIntents.swift'], 'AppIntents', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreAppShortcuts', ['missing/frameworks/AppShortcuts.swift'], 'AppIntents', []),
    ('EncoreCameraCapture', ['missing/frameworks/CameraCapture.swift'], '_AVKit_SwiftUI', []),
    ('EncoreExportStates', ['missing/frameworks/ExportStates.swift'], 'AVFoundation', []),
    ('EncoreTranslationSeam', ['missing/frameworks/Translation.swift'], 'Translation', []),
    ('EncoreFoundationMore', ['missing/frameworks/FoundationMore.swift'], 'Foundation', []),
    ('EncoreAccessibility', ['missing/small/Accessibility.swift'], 'Accessibility', []),
    ('EncoreAccessibilityMore', ['mobile/Accessibility.swift'], None, []),
    ('EncoreDirections', ['missing/small/Directions.swift'], 'SwiftUI', []),
    ('EncoreToolPicker', ['missing/small/ToolPicker.swift'], 'PencilKit', []),
    ('EncoreIntentControls', ['missing/swiftui/IntentControls.swift'], '_AppIntents_SwiftUI', []),
    ('EncoreUIKitMore', ['missing/uikit/UIKitMore.swift'], 'UIKit', ['-enable-experimental-feature', 'ModuleSelector', *(['-import-objc-header', str(SHIMS / 'mobile/UIKitList17.h')] if IOS26 else [])]),
    ('EncoreUIKitOverlay', ['missing/uikit/UIKitOverlay.swift'], None, []),
    ('EncorePassKit', ['missing/uikit/PassKitAdditions.swift'], 'PassKit', ['-import-objc-header', str(SHIMS / 'missing/uikit/PassKitSeam.h')]),
    ('CoreGraphics', ['missing/runtime/CGSizeHashable.swift'], None, ['-Xfrontend', '-import-underlying-module']),
    ('Synchronization', ['synchronization/Atomic.swift', 'synchronization/Mutex.swift', 'synchronization/Representations.swift', 'synchronization/MoreRepresentations.swift',
                         'missing/runtime/AtomicInt.swift'], None, [f for n in ('StaticExclusiveOnly', 'RawLayout', 'BuiltinModule') for f in ('-enable-experimental-feature', n)]),
    ('EncoreTaskGroups', ['mobile/TaskGroups.swift'], None, ['-DENCORE_MOBILE']),
    ('EncoreTaskLocals', ['mobile/TaskLocals.swift'], None, []),
    ('EncoreSymbolImages', ['mobile/SymbolImages.swift'], None, []),
    ('EncoreExecutorDefaults', ['missing/runtime/ExecutorDefaults.swift'], 'Swift', []),
    ('EncoreStartOnMainActor', ['missing/runtime/StartOnMainActor.swift'], 'Swift', ['-Xfrontend', '-enable-builtin-module']),
    ('EncoreExternalPurchase17', ['../tweak/ios17/compat/ExternalPurchase17.swift'], 'StoreKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreMapKit26', ['../tweak/ios17/compat/MapKit26.swift'], 'MapKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreMapKitUI17', ['../tweak/ios17/compat/MapKitUI17.swift'], '_MapKit_SwiftUI', []),
    ('EncoreActivityKit', ['mobile/ActivityKitBackport.swift'], None, ['-DENCORE_MOBILE']),
    ('EncoreContactAccess', ['missing/swiftui/ported/ContactAccess.swift'], 'ContactsUI', []),
    ('EncoreLockFlags', ['missing/runtime/LockFlags.swift'], 'os', []),
    ('EncoreTranslationTask', ['missing/swiftui/ported/TranslationTask.swift'], '_Translation_SwiftUI', []),
    ('EncoreVision', ['missing/frameworks/Vision.swift'], 'Vision', ['-import-objc-header', str(SHIMS / 'missing/frameworks/VisionBridge.h')]),
    ('EncoreNfc17', ['../tweak/ios17/compat/Nfc17.swift'], 'CoreNFC', []),
    ('EncoreNfcScene17', ['../tweak/ios17/compat/NfcScene17.swift'], '_CoreNFC_UIKit', []),
    ('Encore17', ['../tweak/ios17/compat/Encore17.swift'], None, []),
]
# Source -> the types in it that iOS 17.0 has.
DEDUPED = {
    'missing/frameworks/Passkeys.swift': ('ASAuthorizationPublicKeyCredentialLargeBlobAssertionInput', 'ASAuthorizationPublicKeyCredentialLargeBlobRegistrationInput'),
    'missing/frameworks/AppIntents.swift': ('AppIntentsPackage', 'IntentProjection'),
    'missing/frameworks/AppShortcuts.swift': ('AppShortcutOptionsCollection', 'AppShortcutParameterPresentation', 'AppShortcutOptionsCollectionProtocol',
                                              'AppShortcutParameterPresentationSummary', 'AppShortcutOptionsCollectionSpecification', 'AppShortcutParameterPresentationSummaryString',
                                              'AppShortcutOptionsCollectionSpecificationBuilder', 'IntentWidgetFamily', 'IntentCollectionSize', 'ProgressReportingIntent'),
    'missing/frameworks/FoundationMore.swift': ('TermOfAddress', 'InflectionConcept'),
    'missing/uikit/UIKitMore.swift': ('UIImageReader', 'UIWindowScenePlacement', 'UIWindowSceneStandardPlacement', 'UISceneSessionActivationRequest', 'UIWindowSceneProminentPlacement'),
}
# iOS 17.0 makes a picture of a resource itself, whose name and bundle are its own business. Pattern -> replacement; each has to be found.
EDITS = {
    # Share layout geometry with the modern UIKit overlay. The SDK also
    # declares this nested type, so disambiguate ours in extensions.
    'modern/swift/UIKit/Gaps_Layout.swift': [
        (r'import Foundation', 'import Foundation\nimport UIKit'),
        (r'AdaptivityAxis: Equatable', 'AdaptivityAxis: Hashable'),
        (r'extension UIView\.LayoutRegion\.AdaptivityAxis: Hashable \{\}', ''),
        (r'-> LayoutRegion \{', '-> Self {'),
        (r'LayoutRegion\(kind:', 'Self(kind:'),
        (r'\(a: LayoutRegion, b: LayoutRegion\)', '(a: Self, b: Self)'),
        (r'UIView\.LayoutRegion\b', 'UIView.EncoreUIKit26::LayoutRegion'),
        (r'controlsKey\(\)', 'UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))'),
    ],
    'missing/swiftui/Mesh.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved')],
    'missing/swiftui/SmallValues.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved')],
    # Nor has it CustomHoverEffect: nothing here hovers.
    'missing/swiftui/Rest.swift': [(r'(?m)^extension View \{ public func defaultHoverEffect.*$', ''), (r'Image\(name, bundle: bundle\)', 'Image(self)')],
    'missing/swiftui/MoreAPI.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved'), (r'Image\(name, bundle: bundle\)', 'Image(self)')],
    'missing/swiftui/SmallTypes.swift': [(r'Image\(name\(of: resource\), bundle: bundle\(of: resource\)\)', 'Image(resource)'), (r'(?m)^private func (?:name|bundle)\(of resource: ImageResource\).*$', '')],
    'missing/swiftui/Later.swift': [(r'(?m)^    @_disfavoredOverload public init<RowValue: Identifiable>\(wrappedValue.*\n.*\n    \}$', '')],
    'missing/storeui/StoreKitMore.swift': [(r'@_silgen_name\("encore_make_period"\)\nprivate func makePeriod\(.*',
        '''@_silgen_name("encore_period_from_string") private func period(_ text: String) throws -> Product.SubscriptionPeriod
private func makePeriod(_ unit: Product.SubscriptionPeriod.Unit, _ value: Int) -> Product.SubscriptionPeriod {
    try! period("P\\(value)" + (unit == .day ? "D" : unit == .week ? "W" : unit == .month ? "M" : "Y"))
}''')],
    # ScrollGeometry itself is in EncoreViews.
    'missing/swiftui/Scrolling.swift': [(r'(?m)^@_silgen_name\("\$s7SwiftUI14ScrollGeometryV13contentOffset(?:.*\n)+?\}\n', '')],
}
# Groups that mix what this system has with what it lacks: salvage.py takes out what does not fit. In this order: a name an earlier one
# gives is left out of the later ones.
def folder(name, *without): return [str(p.relative_to(SHIMS)) for p in sorted((SHIMS / name).glob('*.swift')) if p.stem not in without]
# What only makes iOS 16 behave like 17 is not among them (observation in windows and representables, scroll targets).
SALVAGED = [
    ('EncoreSwiftUIMissing', folder('missing/swiftui', 'Animators', 'AnimatorModifiers', 'Keyframes', 'Shaders', 'ShaderEffects', 'Controls', 'IntentControls', 'Styles', 'MapKitContent', 'StoreKitSubscriptions'), 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreViews', folder('subviews', 'MobileButton', 'Symbols', 'Section', 'ScrollTransitions', 'MobileWidgetBackground', 'Concurrency', 'MobileModifiers', 'RepresentableTracking', 'ScrollTargets', 'MobileWindow', 'Window'), 'SwiftUI', ['-DENCORE_MOBILE']),
    ('CoreLocationSeam', ['location/LocationSessions.swift'], 'CoreLocation', ['-import-objc-header', str(SHIMS / 'location/LocationSessions.h')]),
    ('EncoreChartsMissing', ['missing/frameworks/Charts.swift', 'missing/frameworks/ChartsPlots.swift', 'missing/frameworks/ChartsSampling17.swift'], 'Charts', []),
    ('EncoreStoreUI', ['../tweak/ios17/compat/StoreControls17.swift'], '_StoreKit_SwiftUI', []),
    ('EncoreStoreKitMore', ['missing/storeui/StoreKitMore.swift'], 'StoreKit', []),
    # MapContent and scrollable Charts are native in 17.0. Both old adapters target 16 only.
    ('EncoreTextDirection', ['../tweak/ios17/compat/TextDirection17.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreSymbols17', ['../tweak/ios17/compat/Symbols17.swift', '../tweak/ios17/compat/SymbolCurve17.swift', *(['../tweak/ios17/compat/SymbolMotion17.swift'] if IOS26 else [])], 'Symbols', []),
    ('EncoreMore17', ['../tweak/ios17/compat/More17.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreWidgets17', ['../tweak/ios17/compat/MoreWidgets17.swift'], 'WidgetKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreStdlib17', ['missing/runtime/StdlibInternals.swift'], 'Swift', []),
    *(('Encore' + n, ['../tweak/ios17/compat/%s.swift' % n], abi, []) for n, abi in (('StoreKit17', 'StoreKit'), ('Intents17', 'AppIntents'), ('CoreML17', 'CoreML'), ('Vision17', 'Vision'),
      ('Extensions17', 'ExtensionFoundation'), ('Health17', 'HealthKit'), ('Authentication17', 'LocalAuthentication'), ('Location17', 'CoreLocation'))),
    ('EncoreFinance17', ['../tweak/ios17/compat/Finance17.swift'], 'FinanceKit', []),
    ('EncoreSmall17', ['../tweak/ios17/compat/Small17.swift'], None, []),
    ('EncoreRecurrence', ['missing/frameworks/Recurrence.swift'], 'Foundation', []),
    ('EncoreFoundationText', ['missing/frameworks/FoundationText.swift'], 'Foundation', []),
    ('EncorePredicate', ['../tweak/ios17/compat/Predicate17.swift'], 'Foundation', []),
    ('EncoreNewer', ['newer/Functions.swift'], None, []),
    ('EncoreData', ['../tweak/ios17/compat/SwiftData17.swift'], 'SwiftData', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreTips', ['../tweak/ios17/compat/Tips17.swift'], 'TipKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreSpeech', ['missing/frameworks/Speech26.swift'], 'Speech', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreIntents26', ['missing/frameworks/Intents26.swift'], 'AppIntents', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreInt128', folder('missing/runtime/Int128'), 'Swift', ['-Onone', '-enable-builtin-module'] + [a for v in ('6.0', '6.2', '6.4') for a in ('-Xfrontend', '-define-availability', '-Xfrontend', 'SwiftStdlib %s:iOS 17.0' % v)]),
    ('EncoreWebSignIn', ['../tweak/ios17/compat/WebSignIn17.swift'], '_AuthenticationServices_SwiftUI', []),
    ('EncoreConcurrencyMore', ['missing/runtime/ConcurrencyMore.swift', 'missing/runtime/JobPriority.swift'], 'Swift', ['-Xfrontend', '-enable-builtin-module']),
    ('EncoreIntentMore', folder('intents', *(['Spotlight'] if IOS26 else [])), 'AppIntents', []),
    ('EncoreFoundationSeam', folder('modern/swift/Foundation', 'AttributedStringRuns'), 'Foundation', []),
    ('UIKitSeam', ['missing/uikit/UIKitSwift.swift'], 'UIKit', ['-import-objc-header', str(SHIMS / 'missing/uikit/UIKitSeam.h'), '-I', str(OUT)]),
    # UIContentUnavailableConfiguration and iOS 17 symbol effects are provided by UIKit.
    ('PhotosSeam', ['missing/uikit/PhotosAdditions.swift'], 'Photos', ['-import-objc-header', str(SHIMS / 'missing/uikit/PhotosSeam.h')]),
    *(('Encore' + n, ['missing/small/%s.swift' % n], abi, []) for n, abi in (('Dispatch', 'Dispatch'), ('CoreML', 'CoreML'), ('VisionKit', 'VisionKit'),
      ('CoreTransferable', 'CoreTransferable'), ('Codable', 'Swift'), ('WebKitProxies', 'WebKit'), ('PassKitLater', 'PassKit'), ('FileTypes', 'UniformTypeIdentifiers'),
      ('ShazamKit', 'ShazamKit'), ('Contacts', 'Contacts'))),
]
# Use the iOS 17 hosting view and control recognizers. HostHitTest and
# ControlTaps install iOS 16-only overrides. Keep GesturePriority for iOS 18.
CSOURCES = ['mobile/LocalAuthPolicy.m', 'mobile/SymbolNames.m', 'mobile/ImageAsset.m', 'mobile/NewerInitializers.m', 'mobile/ExecutorCheck.c',
            'mobile/TaskLocalValues.c', 'mobile/BNNSGraph.c', 'mobile/MetalVersions.m', 'mobile/RetargetMetallib.cpp', 'mobile/SystemGesture.c', 'missing/swiftui/Popover.c', 'missing/swiftui/Popover.s', '../tweak/ios17/compat/Period17.c', '../tweak/ios17/compat/SwiftDataSystem.c', 'mobile/NewerSystem.c', 'mobile/ActivityKitRequest.s', 'missing/runtime/TaskEntries.c', 'missing/runtime/DeinitOnExecutor.c', 'missing/runtime/StartOnMainActor.c', '../tweak/ios17/compat/Glyph17.m', '../tweak/ios17/compat/WebCredentials17.m',
            'missing/small/ToolPicker.m', 'mobile/AsyncIteratorThunk.s', 'mobile/AsyncIteratorThunkSize.c', '../tweak/ios17/compat/AssociatedWitness17.c', 'mobile/NewerConstants.m', 'mobile/NewerFunctions.m',
            'mobile/MissingFunctions.c', 'mobile/MissingFunctionThunks.s', 'mobile/MissingData.c', 'mobile/MissingClasses.m', 'missing/frameworks/Smaller.c',
            'missing/runtime/Descriptors.s', 'runtime/compat.c', 'missing/uikit/UIKitClasses.m', 'missing/uikit/ServiceClasses.m', 'missing/uikit/AVClasses.m',
            'mobile/HealthTypes.m', 'missing/frameworks/VisionBridge.m', 'missing/runtime/ExecutorWitness.c', 'mobile/OSVersion.m', 'mobile/UIKitSelectors.m', 'mobile/AppSelectorGaps.m', '../tweak/ios17/compat/WebCallback.m', '../tweak/ios17/compat/Resolvers17.s', '../tweak/ios17/compat/StaticArrays17.c', '../tweak/ios17/compat/Descriptors17.s', '../tweak/ios17/compat/ModelContainer17.s', '../tweak/ios17/compat/Finance17.c', '../tweak/ios17/compat/Encore17.c']
# Standalone UI fixes from px86-dev/Encore-Lite 0.5.5. Both languages
# expose the list trait, so applications can register for either form.
CSOURCES.extend(['../tweak/ios17/compat/Traits17.m', '../tweak/ios17/compat/SearchTab17.m',
                 '../tweak/ios17/compat/TabGroup17.m', 'missing/swiftui/UIKitGaps.m',
                 '../tweak/ios17/compat/TextAttachment17.c', '../tweak/ios17/compat/MapKit26.m',
                 'missing/frameworks/GameControllerInteraction.m',
                 'missing/runtime/StringSpan.c', 'mobile/KernelGuards.c',
                 'runtime/CrashNote.c', 'mobile/ExceptionNote.m'])
# Linked whatever is wanted: they work by themselves.
ALWAYS = ['TypeNames17', '../tweak/ios17/compat/Traits17.m', '../tweak/ios17/compat/TextAttachment17.c', '../tweak/ios17/compat/MapKit26.m', 'missing/swiftui/UIKitGaps.m', '../tweak/ios17/compat/SwiftDataSystem.c', 'mobile/MissingFunctions.c', 'mobile/MissingData.c', 'mobile/MissingClasses.m', 'runtime/compat.c', '../tweak/ios17/compat/AssociatedWitness17.c', 'mobile/AsyncIteratorThunk.s',
          'mobile/AsyncIteratorThunkSize.c', 'mobile/MissingFunctionThunks.s', 'mobile/UIKitSelectors.m', 'mobile/AppSelectorGaps.m', 'mobile/OSVersion.m',
          '../tweak/ios17/compat/WebCallback.m', 'mobile/LocalAuthPolicy.m', 'mobile/SystemGesture.c',
          'mobile/SymbolNames.m', 'mobile/ImageAsset.m', 'mobile/NewerInitializers.m', 'mobile/MetalVersions.m',
          'mobile/HealthTypes.m', 'mobile/KernelGuards.c',
          'runtime/CrashNote.c', 'mobile/ExceptionNote.m', 'missing/runtime/StringSpan.c',
          '../tweak/ios17/compat/Period17.c',
          '../tweak/ios17/compat/Encore17.c']
# Exported although iOS 17.0 has them (the reasons are in docs/REWRITE-IOS16.md), and the stand-ins the patcher names.
FORCED = ['_swift_getAssociatedTypeWitness', '_swift_getAssociatedConformanceWitness', '_swift_getTypeByMangledNameInContext',
          '_swift_getTypeByMangledNameInContextInMetadataState', '_$sSa10FoundationE19_bridgeToObjectiveCSo7NSArrayCyF']
# iOS 17.0's SwiftUI has a type of its own called Tab.
FORCED += [l.split()[0] for l in (SHIMS / 'mobile/forced.txt').read_text().splitlines() if l.startswith('_$s7SwiftUI3TabV')]
# SwiftData takes the entries of #Index and #Unique for properties (compat/SwiftData17.swift).
FORCED += ['_$s9SwiftData6SchemaC16PropertyMetadataV4name7keypath12defaultValue8metadataAESS_s10AnyKeyPathCypSgAA0cD0_pSgtcfC']
# Bank data, which FinanceKit has since iOS 17.4 (compat/Finance17.c).
FORCED += ['_$s10FinanceKit0A5StoreC15isDataAvailableySbAC0E4TypeOFZ']
# Swift 6.2 Task.immediate / TaskGroup.addImmediateTask call this entry point, which iOS 17.0 lacks
# (shims/mobile/ExecutorCheck.c provides an enqueue fallback).
FORCED += ['_swift_task_immediate']
# SerialExecutor.isIsolatingCurrentContext (ExecutorDefaults.swift + Descriptors.s); Antigravity
# imports both strongly. These two objects are built for every iOS 17 package.
FORCED += ['_$sScf25isIsolatingCurrentContextSbSgyFTq', '_$sScfsE25isIsolatingCurrentContextSbSgyF']
# What our own function replaces although the system has one, which it calls itself (scripts/compat_symbols.py, shims/mobile/SystemGesture.c).
REPLACED = {
    **{'_$s7SwiftUI4ViewPAAE25encoreHighPriorityGesture_9includingQrqd___AA0G4MaskVtAA0G0Rd__lF' + end:
       '_$s7SwiftUI4ViewPAAE19highPriorityGesture_9includingQrqd___AA0F4MaskVtAA0F0Rd__lF' + end for end in ('', 'QOMQ')},
    # iOS 17.0-17.3's SwiftUI.Spring.update omits the initial value when writing `value` back.
    '_$s7SwiftUI6SpringVAAE12encoreUpdate5value8velocity6target9deltaTimeyxz_xzxSdtAA16VectorArithmeticRzlF':
        '_$s7SwiftUI6SpringV6update5value8velocity6target9deltaTimeyxz_xzxSdtAA16VectorArithmeticRzlF',
    # iOS 17.0 continuous PhaseAnimator (without a trigger) can spin forever in SwiftUI's Update.dispatchActions.
    '_$s7SwiftUI13PhaseAnimatorVAAE12encoreSteady7content9animationACyxq_Gqd___q_xcAA9AnimationVSgxctc7ElementQyd__RszSTRd__lufC':
        '_$s7SwiftUI13PhaseAnimatorV_7content9animationACyxq_Gqd___q_xcAA9AnimationVSgxctc7ElementQyd__RszSTRd__lufC',
}
# The same for functions of the runtime and SwiftUI that have Apple's name in our sources, and those the patcher renames calls to.
OWN = ['_swift_task_isCurrentExecutor', '_swift_task_localValuePush', '_swift_task_localValuePop',
       '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yKXESSSutKlF', '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yYaKXESSSutYaKlF',
       '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yYaKXESSSutYaKlFTu',
       '_$s7SwiftUI5LabelVA2A4TextVRszAA5ImageVRs_rlE_06systemE0ACyAeGGAA18LocalizedStringKeyV_SStcfC',
       '_$s7SwiftUI5LabelVA2A4TextVRszAA5ImageVRs_rlE_06systemE0ACyAeGGqd___SStcSyRd__lufC', '_$encoreImageSystemName', '_$encoreImageSystemVariable']
# iOS 17.2 and later end an app whose crash reporter asks for its exceptions the usual way.
if tuple(map(int, VERSION.split('.'))) >= (17, 2):
    CSOURCES.append('../tweak/ios17/compat/ExceptionPorts17.c')
    ALWAYS.append('../tweak/ios17/compat/ExceptionPorts17.c')
    OWN += ['_%s_%s_exception_ports' % (who, what) for who in ('task', 'thread') for what in ('set', 'swap')]
STANDINS = ['_encore_async_stub', '_encore_async_fp_stub']

IOS26_FORCE_LOAD_MARKERS = (
    '__swift_FORCE_LOAD_$_swift_Builtin_float',
    '__swift_FORCE_LOAD_$_swift_DarwinFoundation1',
    '__swift_FORCE_LOAD_$_swift_DarwinFoundation2',
    '__swift_FORCE_LOAD_$_swiftsys_time',
    '__swift_FORCE_LOAD_$_swift_math',
    '__swift_FORCE_LOAD_$_swift_time',
    '__swift_FORCE_LOAD_$_swift_unistd',
    '__swift_FORCE_LOAD_$_swiftCompatibilitySpan',
)
IOS26_STANDALONE_MODULES = (
    'CommunicationsUI', 'CoreText', 'DataDetection', 'FoundationModels',
    'GenerativeModels', 'GeoServices', 'IntelligenceFlow', 'IntelligenceFlowProto',
    'IntelligencePlatform', 'JetEngine', 'MusicKit', 'PhotosIntelligence',
    'SFSymbols', 'XPC',
)
IOS26_ABI_SEAMS = {'AVFoundation': 'AVFoundation', 'os': 'os', 'Metal': 'Metal'}
UTF8SPAN_INTERNAL = (
    '18_unsafeBaseAddress', '14_countAndFlags', '9_asciiBit',
    '7_nfcBit', '10_countMask', '10_flagsMask',
)
# The theme screen uses the function and its opaque result descriptor. The
# salvage pass can drop them silently if a newer SDK changes the overloads.
TIP_POPOVER = ('_$s7SwiftUI4ViewP6TipKitE07popoverD0_11isPresented16attachmentAnchor9arrowEdge6action'
               'QrAD0D0_pSg_AA7BindingVySbGSgAA017PopoverAttachmentJ0OAA0L0OSgyAD4TipsO6ActionVctF')
SUBTITLE = '_$s7SwiftUI4ViewPAAE18navigationSubtitleyQrAA4TextVF'
# Xcode's resilient Swift enum emits the case descriptors. Older assembly
# constants would define each name a second time at link time.
CAMERA_CASES = {'_$s19LockedCameraCapture0abC7ManagerC20SessionContentUpdateO' + name for name in (
    '7initialyAESay10Foundation3URLVG_tcAEmFWC', '5addedyAE10Foundation3URLV_tcAEmFWC',
    '7removedyAE10Foundation3URLV_tcAEmFWC')}
GLYPH_SCOPE17 = '_$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV'
GLYPH_KEY17 = GLYPH_SCOPE17 + '018AdaptiveImageGlyphB0O'
GLYPH_ACCESS17 = GLYPH_SCOPE17 + '18adaptiveImageGlyphAF08AdaptivehiB0O'
ENTITY_VIEW17 = '_$s7SwiftUI4ViewP012_AppIntents_aB0E19appEntityIdentifieryQr0dE00gH0VSgF'
ROUNDED_MODIFIER17 = '_$s7SwiftUI41_ContainerRoundedRectangularShapeModifierV'
REQUIRED_UI = {
    GLYPH_KEY17 + 'AA19AttributedStringKeyADMc', GLYPH_KEY17 + 'Mn', GLYPH_KEY17 + 'N',
    GLYPH_ACCESS17 + 'vg', GLYPH_ACCESS17 + 'vpMV',
    ENTITY_VIEW17, ENTITY_VIEW17 + 'QOMQ',
    ROUNDED_MODIFIER17 + '5shapeACyxGx_tcfC', ROUNDED_MODIFIER17 + 'Mn',
    ROUNDED_MODIFIER17 + 'yxGAA04ViewG0AAMc',
    '_$s7SwiftUI16RoundedRectangleVAA0C16RectangularShapeAAMc',
    '_$s6Vision14NormalizedRectV17verticallyFlippedACyF',
    '_$s6Vision15NormalizedPointV010normalizedC0ACSo7CGPointV_tcfC',
    '_$s6Vision15NormalizedPointV17verticallyFlippedACyF',
    '_$s6Vision15NormalizedPointV4zeroACvgZ',
    # Require the actual result type, member functions and error case together.
    '_$s6Vision0A5ErrorO16requestCancelledyACSScACmFWC',
    '_$s6Vision0A5ErrorOMa',
    '_$s6Vision19ImageRequestHandlerCMa',
    '_$s6Vision19ImageRequestHandlerC_11orientationACSo7CIImageC_So26CGImagePropertyOrientationVSgtcfC',
    '_$s6Vision22PixelBufferObservationVMa',
    '_$s6Vision22PixelBufferObservationVMn',
    '_$s6Vision23InstanceMaskObservationV014generateScaledC03for17scaledToImageFromSo11CVBufferRefa10Foundation8IndexSetV_AA0J14RequestHandlerCtKF',
    '_$s6Vision23InstanceMaskObservationV12allInstances10Foundation8IndexSetVvg',
    '_$s6Vision23InstanceMaskObservationV15instanceAtPointy10Foundation8IndexSetVAA010NormalizedG0VF',
    '_$s6Vision23InstanceMaskObservationVMa',
    '_$s6Vision23InstanceMaskObservationVMn',
    *CAMERA_CASES,
    '_$s7SwiftUI4ViewP07_AVKit_aB0E20onCameraCaptureEvent9isEnabled13primaryAction09secondaryL0QrSb_ySo09AVCaptureH0CcyAJctF',
    '_$s7SwiftUI4ViewP07_AVKit_aB0E20onCameraCaptureEvent9isEnabled13primaryAction09secondaryL0QrSb_ySo09AVCaptureH0CcyAJctFQOMQ',
    '_$s7SwiftUI4ViewP07_AVKit_aB0E20onCameraCaptureEvent9isEnabled6actionQrSb_ySo09AVCaptureH0CctF',
    '_$s7SwiftUI4ViewP07_AVKit_aB0E20onCameraCaptureEvent9isEnabled6actionQrSb_ySo09AVCaptureH0CctFQOMQ',
    '_$s7SwiftUI7ForEachVAASnySiGRszSiRs_rlE6create_7contentACyADSiq0_GAD_q0_SictFZ',
    '_$s7SwiftUI7SectionV6create10isExpanded7content6header6footerACyxq_q0_GAA7BindingVySbGSg_q_xq0_tFZ',
    '_OBJC_CLASS_$_AVCaptureEventInteraction',
    '_OBJC_METACLASS_$_AVCaptureEventInteraction',
    # Generic result placeholders corrupt parent view storage. Verify the
    # row factories and the opaque type as well as the modifier function.
    '_$s7SwiftUI7ForEachVAA7Element_2IDQZRs_s12IdentifiableADRpzrlE6create_7contentACyxq_q0_Gx_q0_AHctFZ',
    '_$s7SwiftUI7ForEachVAAE6create_2id7contentACyxq_q0_Gx_s7KeyPathCy7ElementQzq_Gq0_AKctFZ',
    '_$s7SwiftUI7ForEachV8subviews7contentACyAA0cD17SubviewCollectionVyq0_GAA0G0V2IDVq0_Gqd___q0_AJctcAHRszALRs_AA4ViewR0_AaNRd__lufC',
    '_$s7SwiftUI13PreferenceKeyPAASQ5ValueRpzrlE22_preferenceValuesEqualySbAE_AEtFZ',
    '_$s7SwiftUI13PreferenceKeyPAAE22_preferenceValuesEqualySb5ValueQz_AFtFZ',
    '_$s7SwiftUI15DynamicPropertyPAAE20_propertyStorageSizeSiSgvgZ',
    '_$s7SwiftUI17EnvironmentValuesVAAE19toolbarVerticalEdgeAA010HorizontalG0OSgvg',
    '_$s8StoreKit14AppTransactionV03appD2IDSSvg',
    '_$s8StoreKit11TransactionV12priceStorageSo9NSDecimalaSgvg',
    '_$s8StoreKit11TransactionV15currencyStorage10Foundation6LocaleV8CurrencyVSgvg',
    '_$s8StoreKit11TransactionV15billingPlanTypeAA7ProductV16SubscriptionInfoV07BillingeF0VSgvg',
    '_$s8StoreKit0aB5ErrorO11unsupportedyA2CmFWC',
    '_AXAssistiveAccessEnabled',
    '_OBJC_CLASS_$_UIMenuDisplayPreferences',
    '_$s10Foundation4DateV2leoiySbAC_ACtFZ',
    '_$s10Foundation4DateV2geoiySbAC_ACtFZ',
    '_$sSo28CSSearchableItemAttributeSetC10AppIntentsE09associateE6Entity_8priorityyx_SitAC07IndexedH0RzlF',
    '_$s7SwiftUI15ContainerValuesV3tag3forxSgxm_tSHRzlF',
    '_$s7SwiftUI20ToolbarItemPlacementV6_titleACvgZ',
    '_$s7SwiftUI4ViewPAAE18listSectionMarginsyQrAA4EdgeO3SetV_12CoreGraphics7CGFloatVSgtF',
    '_$s7SwiftUI4ViewPAAE18listSectionMarginsyQrAA4EdgeO3SetV_12CoreGraphics7CGFloatVSgtFQOMQ',
    # Post-17 native bridges, including opaque SwiftUI result descriptors.
    '_$s7SwiftUI4ViewP016_GameController_aB0E07handlesdE6Events8matching11withOptionsQrSo14GCUIEventTypesV_AD0de13EventHandlingJ0VSgtF',
    '_$s7SwiftUI4ViewP016_GameController_aB0E07handlesdE6Events8matching11withOptionsQrSo14GCUIEventTypesV_AD0de13EventHandlingJ0VSgtFQOMQ',
    '_$s7SwiftUI4ViewP016_GameController_aB0E07handlesdE6Events8matchingQrSo14GCUIEventTypesV_tF',
    '_$s7SwiftUI4ViewP016_GameController_aB0E07handlesdE6Events8matchingQrSo14GCUIEventTypesV_tFQOMQ',
    '_$s7SwiftUI4ViewP07_Photosb1_aB0E06postToD16SharedAlbumSheet11isPresented5items12photoLibrary07defaultH10Identifier10completionQrAA7BindingVySbG_Say0dB014PHPickerResultVGSo07PHPhotoN0CSSSgys0T0Oyyts5Error_pGcSgtF',
    '_$s7SwiftUI4ViewP07_Photosb1_aB0E06postToD16SharedAlbumSheet11isPresented5items12photoLibrary07defaultH10Identifier10completionQrAA7BindingVySbG_Say0dB014PHPickerResultVGSo07PHPhotoN0CSSSgys0T0Oyyts5Error_pGcSgtFQOMQ',
    '_$s7SwiftUI4ViewP07_Photosb1_aB0E06postToD16SharedAlbumSheet11isPresented5items12photoLibrary07defaultH10Identifier10completionQrAA7BindingVySbG_SayAD0D10PickerItemVGSo07PHPhotoN0CSSSgys6ResultOyyts5Error_pGcSgtF',
    '_$s7SwiftUI4ViewP07_Photosb1_aB0E06postToD16SharedAlbumSheet11isPresented5items12photoLibrary07defaultH10Identifier10completionQrAA7BindingVySbG_SayAD0D10PickerItemVGSo07PHPhotoN0CSSSgys6ResultOyyts5Error_pGcSgtFQOMQ',
    '_$s8AlarmKit0A7ManagerC0A13ConfigurationV5alarm8schedule10attributes10stopIntent09secondaryI05soundAEy_xGAA0A0V8ScheduleOSg_AA0A10AttributesVyxG10AppIntents012LiveActivityI0_pSgAW0qB005AlertD0V0R5SoundVtFZ',
    '_$s8AlarmKit0A7ManagerC0A13ConfigurationV5timer8duration10attributes10stopIntent09secondaryI05soundAEy_xGSd_AA0A10AttributesVyxG10AppIntents012LiveActivityI0_pSgAR0pB005AlertD0V0Q5SoundVtFZ',
    '_$s8AlarmKit0A7ManagerC12alarmUpdatesQrvgTj',
    '_$s8AlarmKit0A7ManagerC20authorizationUpdatesQrvgTj',
    '_$s8AlarmKit0A7ManagerC8schedule2id13configurationAA0A0V10Foundation4UUIDV_AC0A13ConfigurationVy_xGtYaKAA0A8MetadataRzlFTj',
    '_OBJC_CLASS_$_UIZoomTransitionSourceViewProviderContext',
    '_OBJC_METACLASS_$_UIZoomTransitionSourceViewProviderContext',
    '_$sSo26UIViewControllerTransitionC5UIKitE4zoom7options18sourceViewProviderABXDSo06UIZoomC7OptionsCSg_So0A0CSgSo0jc6SourcehI7ContextCctFZ',
    '_$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTq',
    '_$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTq',
    '_$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTj',
    '_$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTj',
    '_$s7SwiftUI4TextV6LayoutV14DrawingOptionsV8rawValueAGs6UInt32V_tcfC',
    '_$s7SwiftUI4ViewPAAE16writingDirection8strategyQrAA4TextVAAE07WritingE8StrategyV_tF',
    '_$s7SwiftUI4ViewPAAE22multilineTextAlignment8strategyQrAA0E0VAAE0F8StrategyV_tF',
    '_$sSo20CTAdaptiveImageGlyphC8CoreTextE09_adaptivebC014convertingFromAB10Foundation16AttributedStringVACE08AdaptivebC0V_tFZ',
    '_OBJC_CLASS_$_UIBackgroundExtensionView',
    '_OBJC_METACLASS_$_UIBackgroundExtensionView',
    '_$s7SwiftUI4ViewPAAE25backgroundExtensionEffect9isEnabledQrSb_tF',
    '_$s7SwiftUI4ViewPAAE25backgroundExtensionEffect9isEnabledQrSb_tFQOMQ',
    '_$s9WidgetKit0A6CenterC19invalidateRelevance6ofKindySS_tF',
    '_$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvs',
    '_$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvg',
    # A missing adaptor silently loses the dynamic tab content path.
    '_$s7SwiftUI22_TabContentBodyAdaptorV4body0E0_15_IdentifiedViewQZvg',
    '_$s7SwiftUI22_TabContentBodyAdaptorVMn',
    '_$s7SwiftUI22_TabContentBodyAdaptorVMa',
    '_$s7SwiftUI22_TabContentBodyAdaptorVyxGAA4ViewAAMc',
    '_$s7SwiftUI22_TabContentBodyAdaptorVyxGAA4ViewAAWP',
    # Keep login, selection, tag, navigation and typed action labels through salvage.
    '_$s31_AuthenticationServices_SwiftUI03WebA7SessionV12authenticate5using8callback016preferredBrowserF022additionalHeaderFields10Foundation3URLVAK_So05ASWebaF8CallbackCAC0kF0VSgSDyS2SGtYaKF',
    '_$s31_AuthenticationServices_SwiftUI03WebA7SessionV12authenticate5using8callback016preferredBrowserF022additionalHeaderFields10Foundation3URLVAK_So05ASWebaF8CallbackCAC0kF0VSgSDyS2SGtYaKFTu',
    '_$s7SwiftUI10TextEditorV4text9selectionAcA7BindingVySSG_AGyAA0C9SelectionVSgGtcfC',
    '_$s7SwiftUI20NavigationTransitionPA2A04ZoomcD0VRszrlE4zoom8sourceID2inAEqd___AA9NamespaceV0H0VtSHRd__lFZ',
    '_$s7SwiftUI24_TagTraitWritingModifierVMa',
    '_$s7SwiftUI24_TagTraitWritingModifierVMn',
    '_$s7SwiftUI4ViewPAAE20navigationTransitionyQrqd__AA010NavigationE0Rd__lF',
    '_$s7SwiftUI4ViewPAAE20navigationTransitionyQrqd__AA010NavigationE0Rd__lFQOMQ',
    '_$s7SwiftUI9TextFieldV4text9selection6prompt4axis5labelACyxGAA7BindingVySSG_AKyAA0C9SelectionVSgGAA0C0VSgAA4AxisOSgxyXEtcfC',
    '_$s7SwiftUI9TextFieldVA2A0C0VRszrlE_4text9selection6prompt4axisACyAEGAA18LocalizedStringKeyV_AA7BindingVySSGANyAA0C9SelectionVSgGAESgAA4AxisOSgtcfC',
    '_$s7SwiftUI9TextFieldVA2A0C0VRszrlE_4text9selection6prompt4axisACyAEGqd___AA7BindingVySSGALyAA0C9SelectionVSgGAESgAA4AxisOSgtcSyRd__lufC',
    '_$s9WidgetKit07ControlA6ButtonV6action5label0E5LabelACyxq_q0_Gq0__xycq_Sbctc10AppIntents0H6IntentR0_rlufC',
    '_$s9WidgetKit07ControlA6ButtonV6action5labelACyxAA0caD18DefaultActionLabelVq0_Gq0__xyctcAGRs_10AppIntents0J6IntentR0_rlufC',
    '_$s9WidgetKit07ControlA6ButtonV6action5labelACyxAA0caD18DefaultActionLabelVq0_Gq0__xyctcAGRs_10AppIntents10OpenIntentR0_rlufC',
    '_$s9WidgetKit07ControlA6ButtonVAA7SwiftUI4TextVRszrlE_6action0H5LabelACyAFq_q0_GAD18LocalizedStringKeyV_q0_q_Sbctc10AppIntents0M6IntentR0_rlufC',
    '_$s9WidgetKit07ControlA6ButtonVAA7SwiftUI4TextVRszrlE_6action0H5LabelACyAFq_q0_Gqd___q0_q_Sbctc10AppIntents0J6IntentR0_SyRd__lufC',
SUBTITLE, SUBTITLE + 'QOMQ', TIP_POPOVER, TIP_POPOVER + 'QOMQ', '_$s7SwiftUI23_GeometryActionModifierVMn',
                   '_$s7SwiftUI23_GeometryActionModifierVyxGAA04ViewE0AAMc',
                   '_$s7SwiftUI14_TaskModifier2VMn', '_$s7SwiftUI19_TaskValueModifier2VMn',
                   '_$s7SwiftUI24_TagTraitWritingModifierVMn'}
TIP_CONTROLLER_17 = '_$s6TipKit0A23UIPopoverViewControllerC_10sourceItem13actionHandlerACx_So0c12Presentatione6SourceG0_pyAA4TipsO6ActionVctcAA0A0RzlufC'
GLASS_EFFECT = '_$s7SwiftUI4ViewPAAE11glassEffect_2inQrAA5GlassV_qd__tAA5ShapeRd__lF'
GLASS_MODIFIERS = {
    GLASS_EFFECT,
    '_$s7SwiftUI4ViewPAAE13glassEffectID_2inQrqd__Sg_AA9NamespaceV0F0VtSHRd__s8SendableRd__lF',
    '_$s7SwiftUI4ViewPAAE16glassEffectUnion2id9namespaceQrqd__Sg_AA9NamespaceV2IDVtSHRd__lF',
    '_$s7SwiftUI4ViewPAAE21glassEffectTransitionyQrAA05GlasseF0VF',
}
BAR_MODIFIERS = {
    '_$s7SwiftUI26CustomizableToolbarContentPAAE26sharedBackgroundVisibilityyQrAA0H0OF',
    '_$s7SwiftUI4ViewPAAE12buttonSizingyQrAA06ButtonE0VF',
    '_$s7SwiftUI4ViewPAAE03tabC15BottomAccessory7contentQrqd__yXE_tAaBRd__lF',
    '_$s7SwiftUI4ViewPAAE03tabC15BottomAccessory9isEnabled7contentQrSb_qd__yXEtAaBRd__lF',
    '_$s7SwiftUI4ViewPAAE21scrollEdgeEffectStyle_3forQrAA06ScrollefG0VSg_AA0E0O3SetVtF',
    '_$s7SwiftUI4ViewPAAE22scrollEdgeEffectHidden_3forQrSb_AA0E0O3SetVtF',
    '_$s7SwiftUI4ViewPAAE22tabBarMinimizeBehavioryQrAA03TabefG0VF',
    '_$s7SwiftUI4ViewPAAE26listSectionIndexVisibilityyQrAA0G0OF',
    '_$s7SwiftUI4ViewPAAE21sliderThumbVisibilityyQrAA0F0OF',
}
for modifier in GLASS_MODIFIERS | BAR_MODIFIERS:
    REQUIRED_UI.update({modifier, modifier + 'QOMQ'})
REQUIRED_UI.update({
    '_$s7SwiftUI6ButtonVA2A07DefaultC5LabelVRszrlE4role6actionACyAEGAA0C4RoleV_yyctcfC',
    '_$s7SwiftUI10ButtonRoleV5closeACvgZ', '_$s7SwiftUI10ButtonRoleV7confirmACvgZ',
    '_$s7SwiftUI31TabViewBottomAccessoryPlacementOMn',
    '_$s7SwiftUI12ButtonSizingVMn',
    '_$s7SwiftUI23DefaultGlassEffectShapeVACycfC',
    '_$s7SwiftUI23DefaultGlassEffectShapeVMa',
    '_$s7SwiftUI23DefaultGlassEffectShapeVMn',
    '_$s7SwiftUI16GlassButtonStyleVyAcA0C0VcfC',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A05GlassdE0VRszrlE5glassAEvgZ',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A014GlassProminentdE0VRszrlE05glassG0AEvgZ',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A05GlassdE0VRszrlE5glassyAeA0F0VFZ',
    '_$s7SwiftUI5GlassV5clearACvgZ', '_$s7SwiftUI5GlassV7regularACvgZ',
    '_$s7SwiftUI5GlassV4tintyAcA5ColorVSgF', '_$s7SwiftUI5GlassV11interactiveyACSbF',
    '_OBJC_CLASS_$_UIGlassEffect', '_OBJC_METACLASS_$_UIGlassEffect',
    '_OBJC_CLASS_$_UIGlassContainerEffect', '_OBJC_METACLASS_$_UIGlassContainerEffect',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ',
})
# Swift's opaque type lookup follows the descriptor independently of the
# modifier call. Checking the function alone would miss a null reference.
SEARCH_MODIFIERS = {
    '_$s7SwiftUI4ViewPAAE21searchToolbarBehavioryQrAA06SearcheF0VF',
    '_$s7SwiftUI14ToolbarContentPAAE12axisBehavioryQrAA0c8ItemAxisF0VF',
    '_$s7SwiftUI14ToolbarContentPAAE18visibilityPriorityyQrAA0c14ItemVisibilityF0VF',
    '_$s7SwiftUI26CustomizableToolbarContentPAAE12axisBehavioryQrAA0d8ItemAxisG0VF',
    '_$s7SwiftUI26CustomizableToolbarContentPAAE18visibilityPriorityyQrAA0d14ItemVisibilityG0VF',
}
# Defining LineHeight twice silently drops the existing attributed-run
# key during salvage, even when View.lineHeight itself links successfully.
LINE_KEY = '_$s10Foundation15AttributeScopesO8CoreTextE0dE10AttributesV010LineHeightB0O'
REQUIRED_UI.update(LINE_KEY + suffix for suffix in (
    '13runBoundariesAA16AttributedStringV0b3RunJ0OSgvgZ',
    '13runBoundariesAA16AttributedStringV0b3RunJ0OSgvpZMV',
    '4nameSSvgZ', '4nameSSvpZMV', 'AA19AttributedStringKeyADMc', 'Ma', 'Mn', 'N'))
REQUIRED_UI.update(SEARCH_MODIFIERS | {s + 'QOMQ' for s in SEARCH_MODIFIERS})
REQUIRED_UI.update({
    '_$s7SwiftUI21SearchToolbarBehaviorV4hash4intoys6HasherVz_tF',
    '_$s7SwiftUI21SearchToolbarBehaviorV9hashValueSivg',
    '_$s7SwiftUI21SearchToolbarBehaviorV8minimizeACvgZ',
    '_$s7SwiftUI21SearchToolbarBehaviorV9automaticACvgZ',
    '_$s7SwiftUI21SearchToolbarBehaviorVMa',
    '_$s7SwiftUI22ToolbarDefaultItemKindV6searchACvgZ',
    '_$s7SwiftUI18DefaultToolbarItemV4kind9placementAcA0dcE4KindV_AA0dE9PlacementVtcfC',
    '_$s7SwiftUI18DefaultToolbarItemVAA0D7ContentAAMc',
    '_$s7SwiftUI18DefaultToolbarItemVMa', '_$s7SwiftUI18DefaultToolbarItemVMn',
    '_$s7SwiftUI13ToolbarSpacerVAA012CustomizableC7ContentAAWP',
    '_$s7SwiftUI12TupleContentVMa', '_$s7SwiftUI12TupleContentVMn',
    '_$s7SwiftUI12TupleContentVyxxQp_QPGAA4ViewAARvzAaERzlMc',
    '_$s7SwiftUI13ToolbarSpacerV_9placementAcA0D6SizingV_AA0C13ItemPlacementVtcfC',
    '_$s7SwiftUI12SpacerSizingV5fixedACvgZ',
    '_$s6TipKit0A0PAAE16resetEligibilityyyYaF',
    '_$s6TipKit0A0PAAE16resetEligibilityyyYaFTu',
    '_$s6TipKit0A23UIPopoverViewControllerC_10sourceItem13actionHandlerAcA0A0_p_So0c12Presentatione6SourceG0_pyAA4TipsO6ActionVctcfC',
    '_OBJC_CLASS_$_UISymbolContentTransition', '_OBJC_METACLASS_$_UISymbolContentTransition',
    '_$sSo25UISymbolContentTransitionC5UIKitE_7optionsAB7Symbols0bC12SymbolEffect_AE0gH0p_AE0gH7OptionsVtcfC',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvg',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvs',
    '_OBJC_CLASS_$_UITraitListEnvironment', '_OBJC_CLASS_$_UISearchTab',
    '_$s5UIKit22UITraitListEnvironmentVMn',
    '_$s7SwiftUI28ContainerBackgroundPlacementV19navigationSplitViewACvgZ',
    '_$s7Symbols19SymbolEffectOptionsV6repeatyA2C14RepeatBehaviorVFZ',
    '_$sSo10UITextViewC5UIKitE14selectedRangesSaySo8_NSRangeVGvg',
    '_$sSo10UITextViewC5UIKitE14selectedRangesSaySo8_NSRangeVGvs',
    '_$sSo6UIViewC5UIKitE10edgeInsets3forSo06UIEdgeD0VAbCE12LayoutRegionV_tF',
    '_$sSo6UIViewC5UIKitE12LayoutRegionVMa',
    '_$sSo6UIViewC5UIKitE12LayoutRegionV3bar6onEdge6extentAESo06UIRectG0V_12CoreGraphics7CGFloatVtFZ',
})
REQUIRED_UI.update({
    '_$sSo20AVMutableCompositionC12AVFoundationE15insertTimeRange_2of2at9isolationySo06CMTimeF0a_So7AVAssetCSo0J0aScA_pSgYitYaKF',
    '_$sSo20AVMutableCompositionC12AVFoundationE15insertTimeRange_2of2at9isolationySo06CMTimeF0a_So7AVAssetCSo0J0aScA_pSgYitYaKFTu',
    '_$s8PhotosUI30PHPickerViewControllerDelegatePAAE29pickerDidPerformPrimaryActionyySo0cdE0CF',
    '_$s8PhotosUI30PHPickerViewControllerDelegatePAAE31pickerDidPerformSecondaryActionyySo0cdE0CF',
    '_$s8PhotosUI30PHPickerViewControllerDelegateP29pickerDidPerformPrimaryActionyySo0cdE0CFTq',
    '_$s8PhotosUI30PHPickerViewControllerDelegateP31pickerDidPerformSecondaryActionyySo0cdE0CFTq',
})
IOS26_EXTRA_WANTED = [
    *sorted(REQUIRED_UI),
    '_$ss28SingleValueEncodingContainerPss07UnkeyedcD0RzrlE6encodeyys6Int128VKF',
    '_$ss28SingleValueEncodingContainerPss07UnkeyedcD0RzrlE6encodeyys7UInt128VKF',
    *IOS26_FORCE_LOAD_MARKERS,
    '_swift_getFixedArrayTypeMetadata',
    # The newer compiler can emit this as a weak import even when the SDK
    # omits it from its stubs. TaskEntries forwards to iOS 17 cancellation.
    '_swift_task_isCancelledWithFlags',
    '_OBJC_CLASS_$_UIScrollEdgeEffect', '_OBJC_METACLASS_$_UIScrollEdgeEffect',
    '_OBJC_CLASS_$_UIScrollEdgeEffectStyle', '_OBJC_METACLASS_$_UIScrollEdgeEffectStyle',
    '_OBJC_CLASS_$_UIScrollEdgeElementContainerInteraction', '_OBJC_METACLASS_$_UIScrollEdgeElementContainerInteraction',
    '_OBJC_CLASS_$_UITabAccessory', '_OBJC_METACLASS_$_UITabAccessory',
    # Framework additions the known Antigravity and Pure Writer builds import strongly.
    '_$s8StoreKit19InvalidRequestErrorVMn',
    '_$s8StoreKit19InvalidRequestErrorV4codes5Int64Vvg',
    '_$s8StoreKit19InvalidRequestErrorV7messageSSvg',
    '_$sSo8NSBundleC10FoundationE11__dsoHandleABSgSV_tcfC',
    '_WKWebsiteDataTypeScreenTime',
    '_os_security_config_get',
    '_OBJC_CLASS_$_BGContinuedProcessingTask',
    '_OBJC_METACLASS_$_BGContinuedProcessingTask',
    '_OBJC_CLASS_$_BGContinuedProcessingTaskRequest',
    '_OBJC_METACLASS_$_BGContinuedProcessingTaskRequest',
    # Swift 6.2 stdlib conformances Antigravity imports strongly (compat/Swift26.swift, compat/Enumerated26.swift).
    '_$sScs12ContinuationVyxq__GSQsMc',
    '_$ss18EnumeratedSequenceVyxGSlsSlRzrlMc',
    # Network proxy configuration for apps built for iOS 17+ (shims/missing/uikit/ServiceClasses.m, upstream 0.5.6).
    '_nw_proxy_config_create_socksv5', '_nw_proxy_config_set_failover_allowed',
    '_nw_proxy_config_get_failover_allowed', '_nw_proxy_config_set_username_and_password',
    # compat/TextAttachment17.c: its constructor installs +[NSAttributedString attributedStringWithAttachment:attributes:].
    '_encore_install_text_attachment',
    # String.utf8.span / Substring.utf8.span (iOS 26), NWPath.linkQuality (iOS 26), GCEventInteraction (iOS 18).
    '_$sSS8UTF8ViewV4spans4SpanVys5UInt8VGvg',
    '_$sSs8UTF8ViewV4spans4SpanVys5UInt8VGvg',
    '_$s7Network6NWPathV11linkQualityAC04LinkD0Ovg',
    '_OBJC_CLASS_$_GCEventInteraction', '_OBJC_METACLASS_$_GCEventInteraction',
    # Swift 6 Task.startOnMainActor, ScrollTargetBehavior.properties (18.4), Metal 18, UIKit 26, MapKit 18/26, StoreKit 26.5, Foundation 26 constants.
    '_$sScTss5NeverORs_rlE16startOnMainActor8priority_ScTyxABGScPSg_xyYaYbScMYccntFZ',
    '_$sScTss5Error_pRs_rlE16startOnMainActor8priority_ScTyxsAA_pGScPSg_xyYaYbKScMYccntFZ',
    '_$s7SwiftUI20ScrollTargetBehaviorPAAE10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tF',
    '_OBJC_CLASS_$_MTLResidencySetDescriptor', '_OBJC_METACLASS_$_MTLResidencySetDescriptor',
    '_OBJC_CLASS_$_MTLLogStateDescriptor', '_OBJC_METACLASS_$_MTLLogStateDescriptor',
    '_OBJC_CLASS_$_UIColorEffect', '_OBJC_METACLASS_$_UIColorEffect',
    '_OBJC_CLASS_$_UIMainMenuSystem', '_OBJC_METACLASS_$_UIMainMenuSystem',
    '_OBJC_CLASS_$_UIMainMenuSystemConfiguration', '_OBJC_METACLASS_$_UIMainMenuSystemConfiguration',
    '_OBJC_CLASS_$_UIMenuSystemFindElementGroupConfiguration', '_OBJC_METACLASS_$_UIMenuSystemFindElementGroupConfiguration',
    '_OBJC_CLASS_$_UIContextMenuSystem', '_OBJC_METACLASS_$_UIContextMenuSystem',
    '_OBJC_CLASS_$_UISceneWindowingControlStyle', '_OBJC_METACLASS_$_UISceneWindowingControlStyle',
    '_OBJC_CLASS_$_UIDeferredMenuElementProvider', '_OBJC_METACLASS_$_UIDeferredMenuElementProvider',
    '_OBJC_CLASS_$_MKAddress', '_OBJC_METACLASS_$_MKAddress',
    '_OBJC_CLASS_$_MKAddressRepresentations', '_OBJC_METACLASS_$_MKAddressRepresentations',
    '_OBJC_CLASS_$_MKGeocodingRequest', '_OBJC_METACLASS_$_MKGeocodingRequest',
    '_OBJC_CLASS_$_MKReverseGeocodingRequest', '_OBJC_METACLASS_$_MKReverseGeocodingRequest',
    '_OBJC_CLASS_$_MKMapItemIdentifier', '_OBJC_METACLASS_$_MKMapItemIdentifier',
    '_OBJC_CLASS_$_MKMapItemRequest', '_OBJC_METACLASS_$_MKMapItemRequest',
    '_OBJC_CLASS_$_MKMapItemDetailViewController', '_OBJC_METACLASS_$_MKMapItemDetailViewController',
    '_$s8StoreKit7ProductV13PurchaseErrorO41paymentMethodBindingConfigurationRequiredyA2EmFWC',
    '_$s8StoreKit0aB5ErrorO11unsupportedyA2CmFWC',
    '_$s8StoreKit14AppTransactionV03appD2IDSSvg',
    '_$s8StoreKit11TransactionV12priceStorageSo9NSDecimalaSgvg',
    '_$s8StoreKit11TransactionV15currencyStorage10Foundation6LocaleV8CurrencyVSgvg',
    '_$s8StoreKit11TransactionV15billingPlanTypeAA7ProductV16SubscriptionInfoV07BillingeF0VSgvg',
    '_$s8StoreKit7ProductV14PurchaseOptionV28introductoryOfferEligibility10compactJWSAESS_tFZ',
    '_AXAssistiveAccessEnabled',
    '_OBJC_CLASS_$_UIMenuDisplayPreferences', '_OBJC_METACLASS_$_UIMenuDisplayPreferences',
    '_$s10Foundation4DateV2leoiySbAC_ACtFZ', '_$s10Foundation4DateV2geoiySbAC_ACtFZ',
    '_$sScT16escalatePriority2toyScP_tF', '_$sSct16escalatePriority2toyScP_tF',
    '_$s7SwiftUI15DynamicPropertyPAAE20_propertyStorageSizeSiSgvgZ',
    '_$s7SwiftUI13PreferenceKeyPAAE22_preferenceValuesEqualySb5ValueQz_AFtFZ',
    '_$s7SwiftUI17EnvironmentValuesVAAE19toolbarVerticalEdgeAA010HorizontalG0OSgvg',
    '_$s7SwiftUI17EnvironmentValuesV9WidgetKitE29isDynamicIslandLimitedInWidthSbvg',
    '_$s7SwiftUI20ToolbarItemPlacementV20topBarPinnedTrailingACvgZ',
    '_$s7SwiftUI29ToolbarItemVisibilityPriorityV9automaticACvgZ',
    '_$s7SwiftUI29ToolbarItemVisibilityPriorityV10higherThanA2C_tcfC',
    '_$s7SwiftUI27ToolbarMinimizationBehaviorVMa', '_$s7SwiftUI27ToolbarMinimizationBehaviorVMn',
    '_$s7SwiftUI27ToolbarMinimizationBehaviorV5neverACvgZ',
    '_$s7SwiftUI27ToolbarMinimizationBehaviorV9automaticACvgZ',
    '_$s7SwiftUI4ViewPAAE27toolbarMinimizationBehavior_3forQrAA07ToolbareF0V_AA0H9PlacementVdtF',
    '_$s7SwiftUI4ViewPAAE27toolbarMinimizationBehavior_3forQrAA07ToolbareF0V_AA0H9PlacementVdtFQOMQ',
    '_$s7SwiftUI23ToolbarVerticalBehaviorVMa', '_$s7SwiftUI23ToolbarVerticalBehaviorVMn',
    '_$s7SwiftUI23ToolbarVerticalBehaviorV8disabledACvgZ',
    '_$s7SwiftUI23ToolbarVerticalBehaviorV9automaticACvgZ',
    '_$s7SwiftUI4ViewPAAE23toolbarVerticalBehavioryQrAA07ToolbareF0VF',
    '_$s7SwiftUI4ViewPAAE23toolbarVerticalBehavioryQrAA07ToolbareF0VFQOMQ',
    '_$s7SwiftUI4ViewPAAE21swipeActionsContainerQryF',
    '_$s7SwiftUI4ViewPAAE21swipeActionsContainerQryFQOMQ',
    '_$s7SwiftUI4ViewPAAE21containerCornerOffset_9sizeToFitQrAA4EdgeO3SetV_SbtF',
    '_$s7SwiftUI4ViewPAAE21containerCornerOffset_9sizeToFitQrAA4EdgeO3SetV_SbtFQOMQ',
    '_$s7SwiftUI14ReservedRegionVMa', '_$s7SwiftUI14ReservedRegionVMn',
    '_$s7SwiftUI14ReservedRegionV4KindVMa', '_$s7SwiftUI14ReservedRegionV4KindV8divisionAEvgZ',
    '_$s7SwiftUI14ReservedRegionV4KindV9occlusionAEvgZ',
    '_$s7SwiftUI14ReservedRegionV12QueryOptionsVMa',
    '_$s7SwiftUI14ReservedRegionV12QueryOptionsV8rawValueAESi_tcfC',
    '_$s7SwiftUI14ReservedRegionV12QueryOptionsV15includeInactiveAEvgZ',
    '_$s7SwiftUI14ReservedRegionV5frameSo6CGRectVvg',
    '_$s7SwiftUI14ReservedRegionV8isActiveSbvg',
    '_$s7SwiftUI13GeometryProxyV15reservedRegions4kind7options23layoutDirectionBehaviorSayAA14ReservedRegionVGAI4KindV_AI12QueryOptionsVAA06LayoutjK0OtF',
    '_$sSo6UIViewC5UIKitE14ReservedRegionVMa', '_$sSo6UIViewC5UIKitE14ReservedRegionVMn',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV4KindVMa',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV4KindV8divisionAGvgZ',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV4KindV9occlusionAGvgZ',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV12QueryOptionsVMa',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV12QueryOptionsV15includeInactiveAGvgZ',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV5frameSo6CGRectVvg',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV7marginsSo12UIEdgeInsetsVvg',
    '_$sSo6UIViewC5UIKitE14ReservedRegionV8isActiveSbvg',
    '_$sSo6UIViewC5UIKitE15reservedRegions4kind7optionsSayAbCE14ReservedRegionVGAH4KindV_AH12QueryOptionsVtF',
    '_$sSo17UITraitCollectionC5UIKitE36systemTraitsAffectingVerticalBarEdgeSayAC0A10Definition_pXpGvgZ',
    '_$sSo28CSSearchableItemAttributeSetC10AppIntentsE09associateE6Entity_8priorityyx_SitAC07IndexedH0RzlF',
    '_$s10AppIntents22ConfirmationConditionsVMa', '_$s10AppIntents22ConfirmationConditionsVMn',
    '_$s10AppIntents22ConfirmationConditionsVs10SetAlgebraAAMc',
    '_UIActionNewFromPasteboard', '_UIMenuFindPanel', '_UIMenuNewItem',
    '_UIDocumentDidMoveToWritableLocationNotification', '_UIDocumentDidMoveToWritableLocationOldURLKey',
    '_UIWindowSceneSessionRoleAssistiveAccessApplication',
    '_NSURLUbiquitousItemIsSyncPausedKey', '_NSURLUbiquitousItemSupportedSyncControlsKey',
    '_NSCalendarIdentifierBangla', '_NSCalendarIdentifierDangi', '_NSCalendarIdentifierGujarati',
    '_NSCalendarIdentifierKannada', '_NSCalendarIdentifierMalayalam', '_NSCalendarIdentifierMarathi',
    '_NSCalendarIdentifierOdia', '_NSCalendarIdentifierTamil', '_NSCalendarIdentifierTelugu',
    '_NSCalendarIdentifierVietnamese', '_NSCalendarIdentifierVikram',
]

if IOS26:
    OWN.extend('_$encore' + owner + family + '17'
               for owner in ('Image', 'Bar')
               for family in ('Clear', 'AddDiscrete', 'AddIndefinite', 'AddDiscreteIndefinite',
                              'RemoveDiscrete', 'RemoveIndefinite', 'RemoveDiscreteIndefinite'))
    # Keep SDK-typed protocol defaults separate from the local storage types.
    # The implementation is compiled in EncoreCollectionDefaults17.
    EDITS['missing/swiftui/Scrolling.swift'].append((
        re.escape('@available(iOS 18.4, *)\nextension ScrollTargetBehavior { public func properties(context: PropertiesContext) -> Properties { Properties() } }'),
        ''))
    # 17.0 owns ScrollTarget but lacks the SDK's Equatable conformance
    # and hashValue. Don't let its Hashable witness reference either one.
    EDITS['missing/swiftui/MoreAPI.swift'].append((
        r'extension EncoreSwiftUIMissing::ScrollTarget: Hashable \{',
        '''extension EncoreSwiftUIMissing::ScrollTarget: Equatable, Hashable {
    public var hashValue: Int {
        var hasher = Hasher()
        for number in [rect.minX, rect.minY, rect.width, rect.height] { hasher.combine(number) }
        hasher.combine(anchor)
        return hasher.finalize()
    }'''))
    # 17 ships a different (pre-public) analyzer with a few identically
    # named actor operations. Route only public SpeechModule clients as a
    # family (rewrite.cpp). AnalyzerInput and AnalysisContext stay native.
    CSOURCES.append('../tweak/ios17/compat/SpeechContext17.s')
    speech_context = re.findall(r'(?m)^\.globl (\S+)$', (HERE / 'compat/SpeechContext17.s').read_text())
    if len(set(speech_context)) != 9:
        sys.exit('Incomplete AnalysisContext accessor set')
    REQUIRED_UI.update(speech_context)
    analyzer = '_$s6Speech0A8AnalyzerC'
    FORCED.extend(analyzer + suffix for suffix in (
        'Mn', 'Ma', 'N', '14cancelAnalysis6beforeySo6CMTimea_tF', '13volatileRangeSo06CMTimeD0aSgvg'))
    FORCED.extend(analyzer + name + suffix for name in (
        '34finalizeAndFinishThroughEndOfInputyyYaKF', '8finalize7throughySo6CMTimeaSg_tYaKF',
        '10setContextyyAA08AnalysisD0CYaKF', '7contextAA15AnalysisContextCvg') for suffix in ('', 'Tu'))
    REQUIRED_UI.update((analyzer + '7modules7optionsACSayAA0A6Module_pG_AC7OptionsVSgtcfC',
                        analyzer + '5start13inputSequenceyx_tYaKs8SendableRzSciRzAA0B5InputV7ElementRtzlF',
                        analyzer + '18cancelAndFinishNowyyYaFTu',
                        '_$s6Speech13AnalyzerInputV6bufferACSo16AVAudioPCMBufferC_tcfC',
                        '_CGImageCalculateContentHeadroom'))
    # Older SQLite lacks octet_length. Route open_v2 to a per-connection
    # adapter rather than a process-global SQLite auto-extension.
    FORCED.extend(['_sqlite3_open', '_sqlite3_open16', '_sqlite3_open_v2'])
    # 17.0 exports an early IndexedEntity protocol without hideInSpotlight.
    # Use one descriptor family for client conformances and the new calls.
    # Mixing requirement offsets from different descriptors risks a bad
    # witness and could also bypass the caller's search-visibility decision.
    FORCED.extend('_$s10AppIntents13IndexedEntity' + suffix for suffix in (
        'Mp', 'TL', 'PAA0aD0Tb',
        'P12attributeSetSo025CSSearchableItemAttributeF0CvgTq',
        'P12attributeSetSo025CSSearchableItemAttributeF0CvgTj',
    ))
    # Compile these as complete modules. Dropping an initializer during
    # salvage could leave only its class in the final package.
    MODULES.extend([
        ('EncoreEntityIndex17', ['intents/Spotlight.swift'], 'AppIntents', []),
        ('EncoreText26', ['../tweak/ios17/compat/Text26.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
        ('EncoreSearchToolbar26', ['../tweak/ios17/compat/SearchToolbar26.swift'], 'SwiftUI', []),
        ('EncoreGlyphScope17', ['../tweak/ios17/compat/GlyphScope17.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
        ('EncoreCorners26', ['../tweak/ios17/compat/Concentric26.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
        ('EncoreSwiftUI26', ['../tweak/ios17/compat/SwiftUI26.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
        ('EncoreSliderTicks26', ['../tweak/ios17/compat/SliderTicks26.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
        ('EncoreBarBadge26', ['../tweak/ios17/compat/BarBadge26.swift'], 'UIKit', []),
        ('EncoreTabTrait26', ['../tweak/ios17/compat/TabTrait26.swift'], 'UIKit', []),
        ('EncoreCollectionDefaults17', ['../tweak/ios17/compat/CollectionDefaults17.swift'], 'SwiftUI', []),
        ('EncorePhotoSharing17', ['../tweak/ios17/compat/SharedAlbums17.swift'], '_PhotosUI_SwiftUI', []),
        ('EncorePickerActions17', ['../tweak/ios17/compat/PickerActions17.swift'], 'PhotosUI', []),
        ('EncoreGlassAccessories', ['../tweak/ios17/compat/GlassGeometry17.swift',
                                '../tweak/ios17/compat/PropertyUpdates17.swift',
                                '../tweak/ios17/compat/GlassAccessories17.swift'], None, []),
        ('EncoreTipPopover26', ['../tweak/ios17/compat/TipPopover26.swift'], 'TipKit', []),
        ('EncoreSymbolTransition26', ['../tweak/ios17/compat/SymbolTransition26.swift'], 'UIKit',
         ['-import-objc-header', str(HERE / 'compat/SymbolTransition26.h')]),
        ('EncoreInvalidRequest17', ['../tweak/ios17/compat/StoreKitInvalidRequest17.swift'], 'StoreKit', []),
        ('EncoreBundleDsoHandle17', ['../tweak/ios17/compat/BundleDsoHandle17.swift'], 'Foundation', []),
        ('EncoreObservations', ['../tweak/ios17/compat/Observations17.swift'], 'Observation', []),
        # AsyncThrowingStream.Continuation: Equatable (Swift 6.2; the rest of Swift26.swift is in ExecutorDefaults.swift).
        ('EncoreSwift26', ['../tweak/ios17/compat/Swift26.swift'], 'Swift', []),
        ('EncoreNetwork26', ['../tweak/ios17/compat/Network26.swift'], 'Network', ['-enable-experimental-feature', 'ModuleSelector']),
    ])
    # Swift 6.2 Span and Observation.Observations metadata/functions, which iOS 17.0 lacks. Antigravity
    # imports all of them strongly; keep them fail-fast instead of relying on an SDK TBD listing them.
    FORCED += ['_$ss4SpanVMa', '_$ss4SpanVMn',
               '_$s11Observation12ObservationsVMn',
               '_$s11Observation12ObservationsV17makeAsyncIteratorAC0E0Vyxq__GyF',
               '_$s11Observation12ObservationsV8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKF',
               '_$s11Observation12ObservationsV8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKFTu',
               '_$s11Observation12ObservationsV8IteratorVMn',
               '_$s11Observation12ObservationsVyACyxq_GxyYbq_YKYAccfC']
    CSOURCES.append('../tweak/ios17/compat/SymbolTransition26.m')
    MODULES.append(('EncoreLocalChecks17', ['../tweak/ios17/compat/LocalChecks17.swift',
                                             '../tweak/ios17/compat/DatabaseChecks17.swift',
                                             '../tweak/ios17/compat/CheckPanel17.swift'], None,
                    ['-import-objc-header', str(HERE / 'compat/ContainerAccess17.h')]))
    SALVAGED.append(('EncoreGlass26', ['../tweak/ios17/compat/LiquidGlass26.swift',
                                      '../tweak/ios17/compat/GlassSurface17.swift'], 'SwiftUI', []))
    SALVAGED.append(('EncoreUIKit26', ['../tweak/ios17/compat/UIKit26.swift', 'modern/swift/UIKit/Gaps_Layout.swift'], 'UIKit', ['-enable-experimental-feature', 'ModuleSelector']))
    for mod in IOS26_STANDALONE_MODULES:
        files = folder('modern/swift/' + mod)
        if mod == 'CoreText':
            files.append('../tweak/ios17/compat/LineHeight26.swift')
        if files:
            SALVAGED.append((mod, files, mod, []))
    for mod, abi in IOS26_ABI_SEAMS.items():
        files = folder('modern/swift/' + mod)
        if files:
            SALVAGED.append(('Encore' + mod + 'Seam26', files, abi, []))
    for csrc in ('../tweak/ios17/compat/SQLiteOctets17.c', '../tweak/ios17/compat/ContainerAccess17.c',
                 '../tweak/ios17/compat/PropertyUpdates17.m', '../tweak/ios17/compat/GlassChrome17.m', '../tweak/ios17/compat/CheckWindow17.m',
                 'mobile/SymbolTransforms.m', '../tweak/ios17/compat/LiquidGlassUIKit26.m', 'modern/uikit/Controls_Glass.m', 'modern/uikit/Controls_Selectors.m',
                 '../tweak/ios17/compat/FrameworkSymbols26.m', '../tweak/ios17/compat/BackgroundContinued26.m',
                 '../tweak/ios17/compat/UIKitControls26.m'):
        CSOURCES.append(csrc)
        ALWAYS.append(csrc)


def ios26_runtime(run, objects):
    """Compile Swift 6.2/6.4 runtime backports (FixedArray, layout-string CVW, InlineArray, UTF8Span, OutputSpan, force-load markers)."""
    proto = ROOT / 'scripts/modern/swiftrt/proto'
    rt = ROOT / 'build/modern/swiftrt/swift-6.4.2'
    core = rt / 'stdlib/public/core'
    config = rt / 'include/swift/Runtime/Config.h'
    cfg_text = config.read_text()
    upstream = '#define SWIFT_REFCOUNT_CC SWIFT_CC_PreserveMost\n#define SWIFT_REFCOUNT_CC_PRESERVEMOST 1\n'
    if upstream in cfg_text:
        config.write_text(cfg_text.replace(upstream, '#define SWIFT_REFCOUNT_CC\n'))

    prefix_c = [f'-ffile-prefix-map={ROOT}/=', f'-ffile-prefix-map={OUT}/=']
    # 1. runtime.c
    rt_o = OUT / 'swiftrt26_runtime.o'
    name, code, err = run('swiftrt26_runtime', [*CLANG, '-DNDEBUG', *prefix_c, '-c', proto / 'runtime.c', '-o', rt_o])
    if code: return name, code, err
    objects['swiftrt26_runtime'] = rt_o

    # 2. BytecodeLayouts.cpp, cvw.cpp, reflection.cpp
    inc = ['-I', proto / 'gen', '-I', rt / 'include', '-I', rt / 'stdlib/public/SwiftShims',
           '-I', rt / 'stdlib/public/runtime', '-I', rt / 'stdlib/include']
    defs = ['-DSWIFT_RUNTIME_STDLIB_INTERNAL', '-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntimeCore',
            '-D__SWIFT_CURRENT_DYLIB=swiftCore', '-DNDEBUG']
    cxx = ['clang++', '-std=c++17', '-O2', '-w', '-fno-exceptions', '-fno-rtti', '-target', TARGET, '-isysroot', SDK,
           *inc, *defs, *prefix_c, '-fvisibility=hidden', '-c']
    for src, key in ((rt / 'stdlib/public/runtime/BytecodeLayouts.cpp', 'swiftrt26_bytecode'),
                     (proto / 'cvw.cpp', 'swiftrt26_cvw'),
                     (proto / 'reflection.cpp', 'swiftrt26_reflection')):
        obj = OUT / (key + '.o')
        name, code, err = run(key, [*cxx, src, '-o', obj])
        if code: return name, code, err
        objects[key] = obj

    # 3. Force-load markers
    ms = OUT / 'swiftrt26_markers.s'
    ms.write_text('.data\n.p2align 3\n' + ''.join(f'.globl {m}\n{m}:\n    .quad 0\n' for m in IOS26_FORCE_LOAD_MARKERS))
    mo = OUT / 'swiftrt26_markers.o'
    name, code, err = run('swiftrt26_markers', [*CLANG, '-c', ms, '-o', mo])
    if code: return name, code, err
    objects['swiftrt26_markers'] = mo

    # 4. Swift 6.2/6.4 stdlib types (copied to relative paths so #file never leaks /Users/)
    src_dir = OUT / 'swiftrt26_src'
    src_dir.mkdir(exist_ok=True)
    rel_files = []
    for src in (core / 'UTF8SpanIterators.swift', core / 'UTF8SpanFundamentals.swift',
                SHIMS / 'missing/runtime/SpanDecl.swift',
                proto / 'InlineArrayDecl.swift', proto / 'UTF8SpanDecl.swift',
                proto / 'UTF8SpanHelpers.swift', proto / 'UTF8SpanStdlib.swift',
                proto / 'StdlibInternals.swift', proto / 'Misc.swift', proto / 'TaskExecutorDecl.swift'):
        dst = src_dir / src.name
        dst.write_bytes(src.read_bytes())
        rel_files.append(Path('swiftrt26_src') / src.name)
    avail = [f for v in ('6.0', '6.1', '6.2', '6.3', '6.4') for f in ('-Xfrontend', '-define-availability', '-Xfrontend', f'SwiftStdlib {v}:iOS 17.0')]
    so = OUT / 'swiftrt26_swift.o'
    name, code, err = run('swiftrt26_swift', [
        'xcrun', 'swiftc', '-target', 'arm64-apple-ios26.0', '-sdk', SDK,
        '-parse-as-library', '-module-name', 'EncoreSwiftRT26', '-module-abi-name', 'Swift',
        '-O', '-wmo', '-enable-library-evolution', '-enable-builtin-module', '-suppress-warnings',
        '-Xfrontend', '-disable-availability-checking',
        '-file-prefix-map', f'{ROOT}=encore', '-file-prefix-map', f'{OUT}=work',
        '-enable-experimental-feature', 'AddressableTypes',
        '-enable-experimental-feature', 'LifetimeDependence',
        *avail, '-emit-object', *rel_files, '-o', so,
    ])
    if code: return name, code, err
    objects['swiftrt26_swift'] = so
    return 'swiftrt26', 0, ''


def defined_names(path):        # also those that only are another name of something the system has ("I")
    lines = [l.split() for l in subprocess.check_output(['nm', '-g', path], text=True).splitlines()]
    return [w[2] if len(w[0]) == 16 else w[1] for w in lines if len(w) > 1 and w[0] != 'U' and (len(w[0]) == 16 or w[0] == 'I')]


def with_demangler(run, objects, name, sources, exported, more=()):         # sources of ours with a private copy of Swift's demangler
    swift, proto, out, parts = SWIFT_SOURCES.parents[2], ROOT / 'scripts/modern/swiftrt/proto', OUT / (name + '.o'), []
    cxx = ['clang++', '-std=c++17', '-O2', '-w', '-fno-exceptions', '-fno-rtti', '-target', TARGET, '-isysroot', SDK, '-DNDEBUG', '-fvisibility=hidden',
           '-fvisibility-inlines-hidden', '-ffile-prefix-map=%s/=' % ROOT, '-DSWIFT_INLINE_NAMESPACE=__encore', '-DSWIFT_RUNTIME_STDLIB_INTERNAL',
           '-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntimeCore', '-D__SWIFT_CURRENT_DYLIB=swiftCore', *more, '-iquote', proto, '-I', proto / 'gen',
           *(a for f in ('include', 'stdlib/public/SwiftShims', 'stdlib/public/runtime', 'stdlib/include') for a in ('-I', swift / f)), '-c']
    for source in [*sources, *(swift / 'stdlib/public/LLVMSupport' / (n + '.cpp') for n in ('SmallVector', 'ErrorHandling')),
                   *(swift / 'lib/Demangling' / (n + '.cpp') for n in ('Demangler', 'ManglingUtils', 'Punycode', 'Remangler', 'OldRemangler', 'NodeDumper',
                                                                       'NodePrinter', 'DemanglingErrorHandling', 'CrashReporter'))]:
        parts.append(OUT / ('%s_%s.part' % (name, source.stem)))
        _, code, error = run(name, [*cxx, source, '-o', parts[-1]])
        if code: return name, code, error
    objects[name] = out
    return run(name, ['ld', '-r', '-arch', 'arm64', '-exported_symbol', exported, *parts, '-o', out])


def _strip_post17_swiftinterface(text, module_name='_StoreKit_SwiftUI'):
    post17 = re.compile(r'\biOS(?:\s+|\s*,\s*introduced:\s*)(?:1[89]|[2-9]\d)\b')
    decl_kw = re.compile(r'\b(?:public|internal|open|private|fileprivate|extension|struct|class|enum|protocol|typealias|associatedtype|func|var|let|init|subscript|static|override|convenience|required|actor)\b')
    type_decl = re.compile(r'\b(?:struct|class|enum|protocol|actor|typealias)\s+([A-Za-z_]\w*)')

    def consume_decl(lines, start):
        brace = paren = 0
        k = start
        n = len(lines)
        while k < n:
            for ch in lines[k]:
                if ch == '{': brace += 1
                elif ch == '}': brace -= 1
                elif ch == '(': paren += 1
                elif ch == ')': paren -= 1
            k += 1
            if brace <= 0 and paren <= 0:
                break
        return k

    # Pass 1: strip all @available(iOS 18+/26+) declarations and record removed top-level type names.
    lines = text.splitlines(keepends=True)
    out, removed, i, n = [], set(), 0, len(lines)
    while i < n:
        stripped = lines[i].lstrip()
        if stripped.startswith('@') and not stripped.startswith('@_exported'):
            indent = len(lines[i]) - len(stripped)
            j = i
            has_post17 = False
            while j < n:
                s = lines[j].lstrip()
                if s.startswith('@') and (len(lines[j]) - len(s)) == indent:
                    if s.startswith('@available(') and post17.search(s):
                        has_post17 = True
                    if decl_kw.search(s):
                        break
                    j += 1
                else:
                    break
            if has_post17 and j < n:
                k = consume_decl(lines, j)
                if indent == 0:
                    m = type_decl.search(lines[j])
                    if m:
                        removed.add(m.group(1))
                i = k
                continue
        out.append(lines[i])
        i += 1

    if not removed:
        return ''.join(out)

    # Pass 2: strip top-level extensions targeting (or constraining on) any removed type,
    # e.g. unannotated `extension _StoreKit_SwiftUI.StoreContent { }` or
    # `@available(*, unavailable) extension _StoreKit_SwiftUI.<Removed> : Swift.Sendable {}`.
    mod_ref = re.compile(r'\b' + re.escape(module_name) + r'(?:\.|::)(?:' + '|'.join(sorted(removed)) + r')\b')
    bare_ext = re.compile(r'^\s*(?:(?:public|internal|private|fileprivate)\s+)?extension\s+(?:' + '|'.join(sorted(removed)) + r')\b')
    lines, out, i, n = out, [], 0, len(out)
    while i < n:
        j = i
        while j < n and lines[j].startswith('@') and not lines[j].startswith('@_exported') and not decl_kw.search(lines[j]):
            j += 1
        if j < n and re.match(r'^(?:(?:public|internal|private|fileprivate)\s+)?extension\b', lines[j]):
            k = consume_decl(lines, j)
            head_end = j
            while head_end < k and '{' not in lines[head_end]:
                head_end += 1
            header = ''.join(lines[j:min(head_end + 1, k)])
            if mod_ref.search(header) or bare_ext.search(header):
                i = k
                continue
            out.extend(lines[i:k])
            i = k
            continue
        out.append(lines[i])
        i += 1
    return ''.join(out)


def store_content(run, objects):      # missing/storeui/StoreContent.swift
    # The iOS 26 SDK's _StoreKit_SwiftUI already declares iOS 18 StoreContent, SubscriptionOptionGroup,
    # and Never/Optional/_ConditionalContent conformances. Strip all iOS 18+ declarations from a private
    # copy of its interface so StoreContent.swift compiles cleanly against native iOS 17.0
    # SubscriptionStoreView and button/marketing types without colliding or importing iOS 18 symbols.
    plain = REF.parent / 'storekit-plain'
    candidates = [
        (True, Path(SDK) / 'System/Library/Frameworks/_StoreKit_SwiftUI.framework/Modules/_StoreKit_SwiftUI.swiftmodule'),
        (False, Path(SDK) / 'usr/lib/swift/_StoreKit_SwiftUI.swiftmodule'),
    ]
    found = None
    for is_fw, moddir in candidates:
        for name in ('arm64-apple-ios.swiftinterface', 'arm64e-apple-ios.swiftinterface'):
            p = moddir / name
            if p.exists():
                found = (is_fw, p)
                break
        if found: break
    if not found: return 'EncoreStoreContent17', 1, 'error: no _StoreKit_SwiftUI interface for iOS in the SDK'
    is_fw, source = found
    if is_fw:
        home = plain / '_StoreKit_SwiftUI.framework/Modules/_StoreKit_SwiftUI.swiftmodule'
        search_flag = ['-F', plain]
    else:
        home = plain / '_StoreKit_SwiftUI.swiftmodule'
        search_flag = ['-I', plain]
    home.mkdir(parents=True, exist_ok=True)
    text = _strip_post17_swiftinterface(source.read_text())
    # The 26 SDK no longer declares this 17.0 View modifier. Restore just
    # the declaration on the private overlay, not a replacement function.
    # native17 verifies both the entry point and its opaque descriptor.
    if not re.search(r'\bfunc\s+productDescriptionHidden\s*\(', text):
        text += """
import SwiftUI
extension SwiftUI.View {
  nonisolated public func productDescriptionHidden(_ hidden: Swift.Bool) -> some SwiftUI.View
}
"""
    dst = home / source.name
    if not dst.exists() or dst.read_text() != text: dst.write_text(text)
    objects['EncoreStoreContent17'] = OUT / 'EncoreStoreContent17.o'
    return run('EncoreStoreContent17', [*SWIFT, *search_flag, '-module-cache-path', plain / 'cache',
                                        '-DENCORE_STOREUI17', '-module-name', 'EncoreStoreContent17',
                                        '-Xfrontend', '-module-abi-name', '-Xfrontend', '_StoreKit_SwiftUI',
                                        '-emit-object', SHIMS / 'missing/storeui/StoreContent.swift',
                                        '-o', objects['EncoreStoreContent17']])


def enumerated(run, objects):         # compat/Enumerated26.swift
    # The SDK's Swift module has these conformances itself, which leaves no room for another: they are
    # taken out of a copy of its interface. Swift 6.4 writes Swift::EnumeratedSequence there, older ones
    # Swift.EnumeratedSequence.
    plain = REF.parent / 'swift-plain'; home = plain / 'Swift.swiftmodule'; home.mkdir(parents=True, exist_ok=True)
    sources = [Path(SDK) / 'usr/lib/swift/Swift.swiftmodule' / name for name in ('arm64-apple-ios.swiftinterface', 'arm64e-apple-ios.swiftinterface')]
    source = next((p for p in sources if p.exists()), None)
    if not source: return 'Enumerated26', 1, 'error: no Swift interface for iOS in the SDK'
    text, times = re.subn(r'(?m)^extension Swift(?:\.|::)EnumeratedSequence(?: : Swift(?:\.|::)(?:Bidirectional|RandomAccess)?Collection|\.(?:Swift::)?Index)\b[^\n]*\{(?:\n(?!\}).*)*\n\}$', '', source.read_text())
    if times < 4: return 'Enumerated26', 1, 'error: the SDK has no enumerated collections'
    if not (home / source.name).exists() or (home / source.name).read_text() != text: (home / source.name).write_text(text)
    objects['Enumerated26'] = OUT / 'Enumerated26.o'
    return run('Enumerated26', [*SWIFT, '-I', plain, '-module-cache-path', plain / 'cache', '-Xfrontend', '-disable-implicit-concurrency-module-import',
                                '-Xfrontend', '-disable-implicit-string-processing-module-import', '-module-name', 'EncoreEnumerated', '-Xfrontend', '-module-abi-name',
                                '-Xfrontend', 'Swift', '-emit-object', HERE / 'compat/Enumerated26.swift', '-o', objects['Enumerated26']])


def main():
    if not SWIFT_SOURCES.exists(): sys.exit('no sources of Swift: run scripts/modern/swiftrt/fetch_sources.sh')
    wanted = {l.strip() for l in open(POS[1]) if l.strip()} if len(POS) > 1 else set()
    if IOS26:
        wanted.update(IOS26_EXTRA_WANTED)
    have17, sdk = (set(p.read_text().split('\n')) for p in (REF / 'have.txt', ROOT / 'build/ios17/sdk.txt'))
    # What real apps name, and what iOS 18.6 has: the SDK's stubs leave many names out.
    wanted |= {l.split()[0] for l in (SHIMS / 'missing/wanted.txt').read_text().splitlines() if l.strip()}
    newer = REF.parent / '18.6/have.txt'
    exists18 = set(newer.read_text().split('\n')) if newer.exists() else set()
    def source(s):
        if s not in DEDUPED and s not in EDITS: return SHIMS / s
        module, home = next((n.split('@')[0], a) for n, ss, a, _ in MODULES + SALVAGED if s in ss)
        path = OUT / ('deduped_' + s.replace('/', '_')); text = without_dups((SHIMS / s).read_text(), module, home, DEDUPED.get(s, ()))
        for pattern, replacement in EDITS.get(s, ()):
            text, times = re.subn(pattern, replacement, text)
            if not times: sys.exit('%s: nothing to replace: %s' % (s, pattern))
        path.write_text(text); return path
    OUT.mkdir(parents=True, exist_ok=True)
    def own_names(text):            # a class this system has too gets a name of its own here: of two with one name, chance decides
        return re.sub(r'(?m)^( *(?:@objc|RUNTIME)\()(\w+)\)', lambda m: '%sEncoreOwn_%s)' % (m[1], m[2]) if '_OBJC_CLASS_$_' + m[2] in have17 else m[0], text)
    def objc(s):
        text = (SHIMS / s).read_text(); cut = own_names(text)
        if cut == text: return [SHIMS / s]
        path = OUT / ('trimmed_' + s.replace('/', '_')); path.write_text(cut)
        return ['-iquote', (SHIMS / s).parent, path]
    def run(name, args):
        r = subprocess.run([str(a) for a in args], cwd=OUT, capture_output=True, text=True)
        return name, r.returncode, r.stderr
    if IOS26:
        from build_symbol_fallbacks import build_for_ios17
        if build_for_ios17(OUT / 'SymbolFallbacks17.inc'):
            CLANG.extend(['-iquote', str(OUT), '-DENCORE_GLYPHS_17'])
    jobs, objects = [], {}
    with ThreadPoolExecutor(6) as pool:
        for name, sources, abi, more in MODULES:
            objects[name] = OUT / (name.replace('@', '_') + '.o')
            flags = SWIFT
            if name == 'EncoreNativeTag17':
                # The SDK inlines both .tag branches. Preserve its runtime availability check.
                flags = SWIFT.copy()
                idx = flags.index('-disable-availability-checking')
                del flags[idx - 1:idx + 1]
            jobs.append(pool.submit(run, name, flags + more + ['-module-name', name.split('@')[0]] + (['-Xfrontend', '-module-abi-name', '-Xfrontend', abi] if abi else [])
                                    + ['-emit-object', *[source(s) for s in sources], '-o', objects[name]]))
        for s in CSOURCES:
            objects[s] = OUT / (Path(s).stem + Path(s).suffix.replace('.', '_') + '.o')
            jobs.append(pool.submit(run, s, CLANG + (['-fobjc-arc'] if s.endswith('.m') else ['-std=c++17', '-fvisibility=hidden', '-fvisibility-inlines-hidden'] if s.endswith('.cpp') else []) + ['-c', *(objc(s) if s.endswith('.m') else [SHIMS / s]), '-o', objects[s]]))
        # RangeSet (iOS 18): Swift's own sources with one change, as in scripts/build_missing.py.
        ranges = [OUT / (n + '.swift') for n in ('RangeSet', 'RangeSetRanges', 'DiscontiguousSlice')]
        for path in ranges:
            text = (SWIFT_SOURCES / path.name).read_text()
            path.write_text(text.replace('subranges.ranges.enumerated().reversed()', 'Array(subranges.ranges.enumerated()).reversed()'))
        objects['RangeSet'] = OUT / 'RangeSet.o'
        jobs.append(pool.submit(run, 'RangeSet', ['xcrun', 'swiftc', '-target', 'arm64-apple-ios26.0', '-sdk', SDK, '-enable-upcoming-feature', 'ConciseMagicFile', '-parse-as-library', '-module-name', 'EncoreRangeSet', '-module-abi-name', 'Swift',
            '-O', '-wmo', '-enable-library-evolution', '-enable-builtin-module', '-suppress-warnings', '-Xfrontend', '-disable-availability-checking',
            *(f for v in ('5.9', '6.0', '6.1', '6.2') for f in ('-Xfrontend', '-define-availability', '-Xfrontend', 'SwiftStdlib %s:iOS 17.0' % v)),
            '-emit-object', ROOT / 'scripts/modern/swiftrt/proto/StdlibInternals.swift', *ranges, SHIMS / 'missing/runtime/RangeSetOperations.swift', '-o', objects['RangeSet']]))
        jobs.append(pool.submit(with_demangler, run, objects, 'PackNames17', [HERE / 'compat/PackNames17.cpp'], '_encore_pack_conformances'))
        proto = ROOT / 'scripts/modern/swiftrt/proto'
        jobs.append(pool.submit(with_demangler, run, objects, 'TypeNames17', [HERE / 'compat/TypeNames17.cpp', proto / 'lookup.cpp', proto / 'conformances.cpp'],
                                '_encore_resolve_type_name', ['-DENCORE_SYSTEM_17']))
        jobs.append(pool.submit(store_content, run, objects))
        if IOS26:
            jobs.append(pool.submit(ios26_runtime, run, objects))
            jobs.append(pool.submit(enumerated, run, objects))
        failed = [(n, e) for n, c, e in (j.result() for j in jobs) if c]
    required_failures = []
    for name, error in failed:
        if name in ('TypeNames17', 'E17Scroll', 'EncoreContactAccess', 'EncoreTranslationTask', 'EncoreTranslationSeam', 'EncoreLockFlags', 'EncoreEntityIndex17', '../tweak/ios17/compat/Glyph17.m', 'mobile/NewerInitializers.m', 'EncoreUIKitMore', 'EncoreTraits17', 'EncoreSidebar17', '../tweak/ios17/compat/TabGroup17.m', 'missing/uikit/UIKitClasses.m', 'EncoreStoreContent17', 'EncoreNativeTag17', 'EncoreMobileModifiers', 'EncoreWidgetKitMissing', 'PackNames17', 'runtime/compat.c', 'EncoreText26', 'mobile/UIKitSelectors.m', 'EncorePickerActions17', 'EncorePhotoSharing17', 'EncoreCollectionDefaults17', 'EncoreCameraCapture', 'EncoreGlyphScope17', 'EncoreIntentControls', 'EncoreIntentLists', 'EncoreSearchToolbar26', 'EncoreCorners26', 'EncoreBarBadge26', 'EncoreTabTrait26', 'EncoreGlassAccessories',
                    '../tweak/ios17/compat/SQLiteOctets17.c',
                    'EncoreLocalChecks17', '../tweak/ios17/compat/ContainerAccess17.c', '../tweak/ios17/compat/CheckWindow17.m',
                    '../tweak/ios17/compat/PropertyUpdates17.m', '../tweak/ios17/compat/GlassChrome17.m', '../tweak/ios17/compat/LiquidGlassUIKit26.m',
                    'modern/uikit/Controls_Glass.m', 'EncoreTipPopover26', 'EncoreSymbolTransition26', '../tweak/ios17/compat/SymbolTransition26.m',
                    'EncoreInvalidRequest17', 'EncoreBundleDsoHandle17', '../tweak/ios17/compat/FrameworkSymbols26.m',
                    '../tweak/ios17/compat/BackgroundContinued26.m', 'EncoreObservations', 'swiftrt26_swift',
                    'EncoreSwift26', 'Enumerated26', '../tweak/ios17/compat/TextAttachment17.c',
                    'EncoreGameControllerEvents', 'EncoreAlarmKit', 'EncoreIntentLists', 'EncoreStringSpan',
                    'EncoreNetwork26', 'EncoreLockedCamera', 'mobile/KernelGuards.c', '../tweak/ios17/compat/SpeechContext17.s',
                    'runtime/CrashNote.c', 'mobile/ExceptionNote.m',
                    'missing/frameworks/GameControllerInteraction.m',
                    'EncoreStartOnMainActor', 'EncoreVision', 'missing/frameworks/VisionBridge.m',
                    'EncoreExternalPurchase17', 'EncoreMapKit26', 'EncoreMapKitUI17', '../tweak/ios17/compat/MapKit26.m',
                    '../tweak/ios17/compat/UIKitControls26.m', 'EncoreSwiftUI26', 'EncoreSliderTicks26',
                    'mobile/MetalVersions.m', 'mobile/HealthTypes.m', 'mobile/MissingClasses.m', 'missing/runtime/TaskEntries.c'):
            required_failures.append(name + ' compilation failed\n' + error[-6500:])
        print('NOT COMPILED', name, '|', '\n   '.join([l.rsplit('/', 1)[-1] for l in error.splitlines() if 'error:' in l and l[:1] != ' '][:14])[:1800])
        objects.pop(name, None)
    if required_failures:
        sys.exit('\n'.join(required_failures))
    if IOS26:
        # Hide duplicate definitions in swiftrt26_* objects (e.g. TaskEntries.c / RangeSet / StdlibInternals already provide some).
        rt_keys = [k for k in list(objects) if k.startswith('swiftrt26_')]
        taken = {s for k, p in objects.items() if k not in rt_keys for s in defined_names(p)}
        for k in rt_keys:
            syms = set(defined_names(objects[k]))
            dups = sorted(syms & taken)
            if dups:
                hide_file = OUT / (k + '.hide')
                hide_file.write_text('\n'.join(dups) + '\n')
                uniq = OUT / (k + '.unique.o')
                _, c2, e2 = run(k + '_dedup', ['ld', '-r', '-arch', 'arm64', '-unexported_symbols_list', hide_file, objects[k], '-o', uniq])
                if c2: sys.exit(e2)
                objects[k] = uniq
                print(f'  {k}: hid {len(dups)} duplicate symbols')
            taken |= syms - set(dups)
            # Export all swift_cvw_* / runtime C entry points from swiftrt26 objects automatically.
            for s in syms - set(dups):
                if s.startswith(('_swift_cvw_', '_swift_getFixedArray', '__swift_FORCE_LOAD_$_')):
                    wanted.add(s)

    defined = {s for p in objects.values() for s in defined_names(p)}
    system = have17 - set(FORCED)
    verify_native(have17)
    if IOS26:
        for accessor in speech_context:
            if accessor in have17 or accessor + 'Tj' not in have17:
                sys.exit('Unexpected iOS 17.0 Speech accessor ABI: ' + accessor)
    system_types = type_names(system)

    def rescue(name, sources, abi, more, defined):
        out, work = OUT / (name + '.o'), OUT / name
        work.mkdir(exist_ok=True)
        command = SWIFT + more + ['-module-name', name, '-Xfrontend', '-module-abi-name', '-Xfrontend', abi, '-emit-object']
        texts = {Path(s).stem: own_names(project(s, source(s).read_text())) for s in sources}
        # Cross-import overlays are disabled. Explicitly import the native 17.0 types.
        # The native StoreKit controls and our post-17 StoreContent builder are compiled separately.
        if abi in ('SwiftData', 'TipKit'): texts = {n: t if 'import %s\n' % abi in t else 'import %s\n%s' % (abi, t) for n, t in texts.items()}
        key = hashlib.sha256(json.dumps([texts, [str(c) for c in command], (HERE / 'salvage.py').read_text(), VERSION, len(have17), FORCED, sorted(defined)]).encode()).hexdigest()
        if not (out.exists() and (work / 'key').exists() and (work / 'key').read_text() == key):
            def compile_(texts):
                for f in work.glob('*.swift'): f.unlink()
                files = []
                for n, text in texts.items(): files.append(work / (n + '.swift')); files[-1].write_text(text)
                _, code, error = run(name, command + [*files, '-o', out])
                if not code: return []
                found = [(m[1], int(m[2]), m[3]) for m in re.finditer(r'^\S*?(\w+)\.swift:(\d+):\d+: error: (.*)$', error, re.M)]
                # some errors have no position of their own: the note under them has it
                found += [(m[2], int(m[3]), m[1]) for m in re.finditer(r'^<unknown>:0: error: (.*)\n\S*?(\w+)\.swift:(\d+):\d+: note:', error, re.M)]
                if not found: raise SystemExit(error[-1500:])
                return found
            try: _, log = salvage(texts, name, abi, system | defined, system_types | type_names(defined), compile_)
            except SystemExit as e: print('NOT SALVAGED', name, str(e)[-1500:]); return name, None, set(), 0, 0
            (work / 'log').write_text('\n'.join(log) + '\n'); (work / 'key').write_text(key)
        problems = [line for line in (work / 'log').read_text().splitlines()
                    if line and not line.endswith(' | in the system')]
        if problems:
            print(name, len(problems), 'compiler omissions:', '\n'.join(problems)[:4000])
        new = set(defined_names(out))
        return name, out, new, len((new & sdk) - have17 - defined), len((work / 'log').read_text().strip().splitlines())

    def chain(groups):              # of one module of the system, one after another; the others at the same time
        seen, results = set(defined), []
        for g in groups: results.append(rescue(*g, seen)); seen |= results[-1][2]
        return results
    chains = [[g for g in SALVAGED if g[2] == abi] for abi in dict.fromkeys(g[2] for g in SALVAGED)]
    with ThreadPoolExecutor(4) as pool:
        for results in pool.map(chain, chains):
            for name, out, _, count, left_out in results:
                if not out: continue
                objects[name] = out
                print('salvaged', name, count, 'names;', left_out, 'declarations left out')
    if IOS26:
        # Only native/previously supplied symbols may be removed. A failed
        # rescue used to have no log at all and could look like zero errors.
        errors = []
        for name, *_ in SALVAGED:
            if name not in objects:
                errors.append(name + ': no compiled object')
                continue
            for line in (OUT / name / 'log').read_text().splitlines():
                if line.strip() and not line.endswith(' | in the system'):
                    errors.append(name + ': ' + line)
        if errors:
            sys.exit('Unresolved overlay diagnostics (' + str(len(errors)) + '):\n' + '\n'.join(errors[:40]))
        print('All', len(SALVAGED), 'overlay groups compiled without compiler omissions')
    views = OUT / 'EncoreViews_own.o'; views.write_bytes(objects['EncoreViews'].read_bytes()); objects['EncoreViews'] = views      # the other is kept for next time
    compat_symbols.keep_system_names(views)
    aliases = dict(reversed(l.split()) for l in (SHIMS / 'mobile/aliases.txt').read_text().splitlines() if l.strip())      # source -> name
    # Our type for a variadic one of iOS 18, under its names (compat/Resolvers17.s has the function that goes with it).
    ours, theirs = '_$s10AppIntents27EncoreResolverSpecificationV', '_$s10AppIntents28ResolverSpecificationBuilderO0D0V'
    aliases.update({ours + 'Ma': theirs + 'Ma', ours + 'Mn': theirs + 'Mn', ours + 'AA0dE0AAMc': theirs + 'yx_qd__qd_0_qd_0_Qp_QPGAA0cD0AAMc'})
    # A function that returns `some` has a descriptor, which @_silgen_name does not rename: it is told by the function's own name.
    opaque, mapped = {}, {}         # the second: functions named in a comment, as the compiler takes them for the SDK's
    for s in (s for _, ss, _, _ in MODULES + SALVAGED for s in ss):
        for given, own in re.findall(r'@_silgen_name\("([^"]+)"\)\s+(?:@\S+\s+)*public (?:nonisolated )?func (\w+)', (SHIMS / s).read_text()):
            opaque['%d%s' % (len(own), own)] = '_' + given + 'QOMQ'
        for given, own in re.findall(r'// mapped_name\("([^"]+)"\)\s+public nonisolated func (\w+)', (SHIMS / s).read_text()):
            mapped['%d%s' % (len(own), own)] = '_' + given
    provided, alias, twice, clash = {}, {}, [], []
    for name, path in objects.items():
        for line in subprocess.check_output(['nm', '-mU', path], text=True).splitlines():
            if ' external ' not in line: continue
            s = line.split()[-1]
            if s.endswith(('Mn', 'Mp')) and s in have17 and s not in FORCED: twice.append((name, s))
            if s in provided: clash.append((s, provided[s], name))
            if ' private external ' in line: continue
            provided.setdefault(s, name)
            if s.endswith(('QOMQ', 'lF', 'tF')) and s not in sdk:
                given = [v for k, v in opaque.items() if k in s and s.endswith('QOMQ')] + [v + 'QOMQ' * s.endswith('QOMQ') for k, v in mapped.items() if k in s]
                if len(given) == 1 and given[0] in sdk and given[0] not in have17: provided.setdefault(given[0], name); alias[s] = given[0]
            # The scope already belongs to SwiftUI. An out-of-module
            # extension has an extra module substitution in the object file.
            # Bind only this exact key and its scope accessor to SDK names.
            if name == 'EncoreGlyphScope17' and s.startswith(GLYPH_SCOPE17):
                tail = s[len(GLYPH_SCOPE17):]
                if tail.startswith('ADE018AdaptiveImageGlyphB0O'):
                    aliases[s] = GLYPH_SCOPE17 + tail[3:]
                elif tail.startswith('ADE18adaptiveImageGlyph') and s.endswith(('vg', 'vpMV')):
                    aliases[s] = GLYPH_ACCESS17 + ('vg' if s.endswith('vg') else 'vpMV')
            if s in aliases: provided.setdefault(aliases[s], name); alias[s] = aliases[s]
    for name, path in objects.items():
        for s in defined_names(path): provided.setdefault(s, name) if s.endswith('QOMQ') else None      # the aliases
    classes = [(n, s) for s, n in provided.items() if s.startswith('_OBJC_CLASS_$_') and s in have17]
    twice += classes
    for name, s in twice: print('TYPE TWICE', name, s)
    for s, one, two in clash:
        if s in sdk and s not in have17: print('DEFINED TWICE', s, one, two)
    # The same thing under another spelling. A module that stands for the system's has its name in ours; Swift has short forms for its own
    # types (Sch: TaskExecutor), which only the real module gets; and a property whose accessors have given names has a name of its own,
    # so its descriptor has that too. What is told by the demangled text is found by it.
    readable = lambda names: dict(zip(names, subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(names), capture_output=True, text=True).stdout.split('\n')))
    unknown = [s for s in provided if s.startswith('_$s') and s not in sdk and s not in alias]
    lacking = [s for s in (sdk | wanted | set(FORCED)) if s.startswith('_$s') and s not in system and s not in provided]
    homes = {n.split('@')[0]: abi for n, _, abi, _ in MODULES + SALVAGED if abi}
    homes.update(EncoreIntents='AppIntents', EncoreIntentFiles='AppIntents', EncoreIntentDisplay='AppIntents', EncoreParameters='AppIntents', EncoreShortcuts='AppIntents')
    rename = re.compile(r'\b(%s)\b' % '|'.join(sorted(homes, key=len, reverse=True)))
    renamed = {}
    for s in (s for _, ss, _, _ in MODULES + SALVAGED for s in ss):
        for own, given in re.findall(r'public (?:static )?var (\w+)[^{\n]*\{\s*(?:nonisolated\s*)?@_silgen_name\("\$s([^"]+)v[gs]"\)', (SHIMS / s).read_text()):
            renamed[own] = '_$s' + given + 'vpMV'
    # An addition to a type of the module it is in: the system's own is part of the type, or of an extension, as it likes.
    same = lambda text: re.sub(r'\(extension in (\w+)\):(?=\1\.)', '', re.sub(r'\(extension in (\w+)\):(?=\(extension in \1\):)', '', text))
    plain = {}
    for s, text in readable(unknown).items():
        if s.endswith('vpMV'):
            m = re.search(r'\.(\w+) : ', text)
            if m and m[1] in renamed and renamed[m[1]] in sdk and renamed[m[1]] not in provided and renamed[m[1]] not in have17:
                alias[s] = renamed[m[1]]; provided.setdefault(renamed[m[1]], provided[s]); continue
        plain.setdefault(same(rename.sub(lambda m: homes[m[1]], text)), s)
    spelled = 0
    for s, text in readable(lacking).items():
        text = same(text)
        # Of a class there are two: fC, which makes the object, and fc, which gets it. An extension's fC reads like the class's fc.
        if text not in plain: text = text.replace('.__allocating_init(', '.init(', 1)
        if s in provided or text not in plain or plain[text] in alias or s[-2:] == 'fc' != plain[text][-2:]: continue
        alias[plain[text]] = s; provided[s] = provided[plain[text]]; spelled += 1
    print('told by their text', spelled)
    # Apps call the methods of a class through dispatch thunks. A method added to a class the system has is an extension's, which has none, but
    # takes the same arguments: the thunk's name is one more name of the method. (A protocol's thunk is not: it takes a witness table.)
    source_of = {b: a for a, b in alias.items()}
    thunks, calls = {}, {}
    for s in sdk | wanted | exists18:
        method = s[:-4] + 'Tu' if s.endswith('TjTu') else s[:-2] if s.endswith('Tj') else None
        if not method or s in have17 or s in provided or not s.startswith('_$s'): continue
        if any(s[i] == 'C' and s[:i + 1] + 'Mn' in have17 for i in range(4, len(s) - 2)): calls[s] = method
    text_of = readable(sorted(set(calls.values())))
    for s, method in calls.items():
        ours = source_of.get(method, method) if method in provided else plain.get(same(text_of[method]))
        if ours: thunks[s] = ours
    for s, method in thunks.items(): provided[s] = provided[method]
    print('dispatch thunks', len(thunks))
    # A witness table that apps name directly: the compiler makes no symbol for one of another module's protocol, so it is filled at load.
    tables = [s for s in sorted(sdk | wanted) if s.startswith('_$s') and s.endswith('WP') and s not in have17 and s not in provided and s[:-2] + 'Mc' in provided]
    if tables:
        (OUT / 'tables.c').write_text('#define ENCORE_TABLES(X) %s\n#include "%s"\n' % (' '.join('X(t%d, "%s", "%s")' % (i, n, n[:-2] + 'Mc') for i, n in enumerate(tables)),
                                      SHIMS / 'missing/swiftui/WitnessTableList.c'))
        _, code, error = run('tables', CLANG + ['-c', OUT / 'tables.c', '-o', OUT / 'tables.o'])
        if code: sys.exit(error)
        objects['tables'] = OUT / 'tables.o'
        for s in tables: provided[s] = 'tables'
    print('witness tables filled at load', len(tables))
    alias.update(REPLACED)
    if IOS26:
        wanted.update(s for s in provided if s.startswith(('_$s7SwiftUI23ToolbarItemAxisBehaviorV',
            '_$s7SwiftUI29ToolbarItemVisibilityPriorityV', '_$s7SwiftUI17EnvironmentValuesV19toolbarVerticalEdge',
            '_$s7SwiftUI17EnvironmentValuesVAAE19toolbarVerticalEdge')))
    have = sorted(s for s in provided if (s in wanted or s in sdk or s in exists18) and s not in have17
                  and not (IOS26 and any(x in s for x in UTF8SPAN_INTERNAL)))
    # A salvaged group that gives nothing the system lacks is not linked.
    idle = {g[0] for g in SALVAGED} - {provided[s] for s in have}
    if IOS26:
        # SymbolNames.m calls the catalog lookup inside this library. It
        # has no public SDK names and was previously dropped as unused.
        idle.difference_update(('SFSymbols', 'CoreText', 'EncoreSymbols17', 'EncoreMore17'))
    use = set(objects) - idle
    print('not needed:', ' '.join(sorted(n for n in idle if n in objects)))
    (OUT / 'exports').write_text('\n'.join(have + [s for s in [*FORCED, *REPLACED.values(), *OWN, *STANDINS] if s not in have]) + '\n')
    (OUT / 'aliases').write_text(''.join('%s %s\n' % (a, b) for a, b in [*alias.items(), *((m, s) for s, m in thunks.items())] if b in have or b in REPLACED.values() or b in FORCED))
    frameworks = 'CoreLocation Foundation Combine UIKit CoreGraphics StoreKit AppIntents WidgetKit SwiftUI HealthKit AuthenticationServices Contacts CryptoKit AVFoundation CoreMedia ImageIO IOSurface VideoToolbox Metal QuartzCore Charts Translation AVKit Accessibility PencilKit PassKit Symbols Accelerate ExtensionFoundation CoreSpotlight Network Security _AppIntents_SwiftUI _AVKit_SwiftUI _AuthenticationServices_SwiftUI _MapKit_SwiftUI _StoreKit_SwiftUI MapKit VisionKit Vision CoreML LocalAuthentication UniformTypeIdentifiers CoreTransferable WebKit ShazamKit Photos JavaScriptCore SwiftData CoreData TipKit CoreText ActivityKit Intents MediaPlayer AudioToolbox CoreAudio CoreVideo QuickLook PhotosUI ContactsUI EventKit UserNotifications BackgroundTasks CoreBluetooth SpriteKit SceneKit ARKit RealityKit _PhotosUI_SwiftUI GameKit GameController NaturalLanguage Speech CloudKit CoreMotion CoreImage AVFAudio MusicKit DataDetection'.split()
    speech_link = []
    if IOS26:
        # The iOS 26 SDK removed the dispatch thunks when AnalysisContext
        # became final. Link Speech against the actual 17.0 exports from the
        # same cache as have17. Never allow undefined symbols globally.
        speech_tbd = REF / 'tbds/Speech.tbd'
        if not speech_tbd.exists():
            speech_tbd = ROOT / 'build/ios17_tbds/Speech.tbd'
        speech_text = speech_tbd.read_text()
        if '/System/Library/Frameworks/Speech.framework/Speech' not in speech_text or any(
                entry + 'Tj' not in speech_text for entry in speech_context):
            sys.exit('Speech.tbd does not expose the iOS 17.0 AnalysisContext dispatch thunks')
        frameworks.remove('Speech')
        speech_link = ['-Xlinker', '-weak_library', '-Xlinker', speech_tbd]
    link = ['xcrun', 'swiftc', '-sdk', SDK, '-target', TARGET, '-emit-library', '-o', OUT / 'EncoreApps17.dylib', *[objects[n] for n in sorted(use)],
            '-Xlinker', '-install_name', '-Xlinker', '/usr/lib/EncoreApps16.dylib', '-Xlinker', '-exported_symbols_list', '-Xlinker', OUT / 'exports', '-Xlinker', '-alias_list', '-Xlinker', OUT / 'aliases',
            '-Xlinker', '-dead_strip', '-Xlinker', '-dead_strip_dylibs', '-lc++', '-licucore', *speech_link, *(f for n in frameworks for f in ('-Xlinker', '-weak_framework', '-Xlinker', n))]
    if IOS26:
        link.extend(['-lsqlite3', '-framework', 'CoreTelephony', '-framework', 'OSLog'])
    _, code, error = run('link', link)
    print('linked' if not code else 'LINK FAILED\n' + error[-6000:], len(have), 'names from', len(use), 'sources')
    if not code:            # a hidden one is not exported although it is asked for, and an app would get NULL
        real = set(defined_names(OUT / 'EncoreApps17.dylib'))
        hidden = [n for n in [*have, *FORCED, *REPLACED.values(), *OWN, *STANDINS] if n not in real]
        for n in hidden: print('HIDDEN', n)
        code = bool(hidden)
        if IOS26:
            # Verify the fallback actually calls an overload present on the
            # target system. An SDK-only overload would fail at presentation.
            imports = subprocess.check_output(['nm', '-u', OUT / 'EncoreApps17.dylib'], text=True, timeout=60).split()
            scroll_default = '_$s7SwiftUI20ScrollTargetBehaviorPAAE10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tF'
            if scroll_default not in real or scroll_default in imports:
                sys.exit('ScrollTargetBehavior.properties must resolve directly inside the compatibility library')
            native_tips = {s for s in imports if 'P6TipKitE07popover' in s}
            print('Native TipKit fallback:', sorted(native_tips))
            if not native_tips or native_tips - have17:
                sys.exit('Missing iOS 17 TipKit fallback')
            if TIP_CONTROLLER_17 not in imports or TIP_CONTROLLER_17 not in have17:
                sys.exit('The TipKit controller must use the native generic iOS 17 initializer')
            if '_swift_task_isCancelledWithFlags' not in real | have17:
                sys.exit('Missing task cancellation fallback')
            if not {'_sqlite3_open', '_sqlite3_open16', '_sqlite3_open_v2'} <= real or '_sqlite3_create_function_v2' not in imports:
                sys.exit('SQLite connection fallback not linked')
            for required_call in (
                '_$s7SwiftUI4ViewP010_StoreKit_aB0E24productDescriptionHiddenyQrSbF',
                '_$s7SwiftUI4ViewPAAE21springLoadingBehavioryQrAA06SpringeF0VF',
            ):
                if required_call not in imports:
                    sys.exit('Missing native 17.0 modifier call: ' + required_call)
            for must in (
                # Later property descriptors can still be missing when the getter is native.
                '_$s5UIKit26UIListContentConfigurationV5alpha12CoreGraphics7CGFloatVvg',
                '_$s5UIKit26UIListContentConfigurationV5alpha12CoreGraphics7CGFloatVvs',
                '_$s5UIKit26UIListContentConfigurationV15ImagePropertiesV11strokeWidth12CoreGraphics7CGFloatVvs',
                '_$s5UIKit26UIListContentConfigurationV15ImagePropertiesV19resolvedStrokeColor3forSo7UIColorCAI_tF',
                '_$s5UIKit15UIMutableTraitsPAAE15listEnvironmentSo06UIListE0Vvg',
                '_$s7SwiftUI20TabViewCustomizationV2eeoiySbAC_ACtFZ',
                '_$s7SwiftUI17ButtonBorderShapeV6circleACvpZMV',
                '_$s7SwiftUI17EnvironmentValuesVAAE28verticalScrollBounceBehaviorAA0fgH0Vvg',
                '_$s7SwiftUI17EnvironmentValuesVAAE28verticalScrollBounceBehaviorAA0fgH0Vvs',
                '_$s7SwiftUI17EnvironmentValuesVAAE30horizontalScrollBounceBehaviorAA0fgH0Vvg',
                '_$s7SwiftUI17EnvironmentValuesVAAE30horizontalScrollBounceBehaviorAA0fgH0Vvs',
                '_$s7SwiftUI22ContentUnavailableViewVA2A06SearchdC0V5LabelVRszAE11DescriptionVRs_AE7ActionsVRs0_rlE6searchACyAgiKGvpZMV',
                '_$s7SwiftUI4ViewP010_StoreKit_aB0E19_productDescriptionyQrAA10VisibilityOF',
                '_$s7SwiftUI4ViewP010_StoreKit_aB0E19_productDescriptionyQrAA10VisibilityOFQOMQ',
                '_$s7SwiftUI10TabContentPAAE14sectionActions7contentQrqd__yXE_tAA4ViewRd__lF',
                '_$s7SwiftUI18PresentationSizingPAAE6sticky10horizontal8verticalQrSb_SbtF',
                '_$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE10backgroundyQrAA5ColorVF',
                '_$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE10backgroundyQrqd__AA10ShapeStyleRd__lF',
                '_$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE6shadow5color6radius1x1yQrAA5ColorV_12CoreGraphics7CGFloatVA2MtF',
                '_$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE9clipShapeyQrAA16RoundedRectangleVF',
                '_$s7SwiftUI36MatchedTransitionSourceConfigurationPAAE9clipShapeyQrqd__AA0H0Rd__lF',
                '_$s7SwiftUI4ViewPAAE14contentToolbar3for0D0QrAA07ContentE9PlacementV_qd__yXEtAA0eG0Rd__lF',
                '_$s7SwiftUI4ViewPAAE14contentToolbar3for0D0QrAA07ContentE9PlacementV_qd__yXEtAaBRd__lF',
                '_$s7SwiftUI5ImageV9WidgetKitE27widgetAccentedRenderingModeyQrAD0dghI0VSgF',
                '_$s7SwiftUI6ShaderV7compile2asyAC9UsageTypeV_tYaKF',
                '_$s7SwiftUI20TabViewCustomizationV6encode2toys7Encoder_p_tKF',
                '_OBJC_CLASS_$_UITabGroup', '_OBJC_CLASS_$_UITabBarControllerSidebar',
                '_OBJC_CLASS_$_AVCaptureEventInteraction',
                '_$sSo17CSSearchableIndexC10AppIntentsE05indexC8Entities_8priorityySayxG_SitYaKAC13IndexedEntityRzlF',
                '_$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities6ofTypeyxm_tYaKAC13IndexedEntityRzlF',
                '_$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities12identifiedBy6ofTypeySay2IDQzG_xmtYaKAC13IndexedEntityRzlF',
                '_$s10AppIntents13IndexedEntityP15hideInSpotlightSbvgTq',
                '_$s10AppIntents13IndexedEntityP15hideInSpotlightSbvgTj',
                '_$s10AppIntents13IndexedEntityPAAE15hideInSpotlightSbvg',
            ):
                if must not in real and must not in have17:
                    sys.exit('Missing backported symbol: ' + must)
            ranges = {'_CADynamicRange' + mode for mode in ('Automatic', 'Standard', 'ConstrainedHigh', 'High')}
            missing = (REQUIRED_UI | ranges | {'_$s7SwiftUI4FontV6scaled2byAC12CoreGraphics7CGFloatV_tF'}) - have17 - real
            print('UI symbols supplied by the OS:', sorted(REQUIRED_UI & have17))
            if missing:
                sys.exit('Missing UI symbols: ' + ', '.join(sorted(missing)))
            # Verify the SDK's actual spellings, including generic witnesses and
            # opaque descriptors. The client is never linked into the library.
            client = OUT / 'GlassClient26.o'
            subprocess.run(['xcrun', 'swiftc', '-sdk', SDK, '-target', 'arm64-apple-ios26.0',
                            '-parse-as-library', '-emit-object', ROOT / 'tests/mobile/GlassClient26.swift',
                            '-o', client], check=True)
            names = subprocess.check_output(['nm', '-u', client], text=True).split()
            features = ('uibackgroundextensionview', 'glass', 'symbolcontenttransition', 'scrolledgeelementcontainerinteraction', 'buttonsizing', 'buttonrole', 'defaultc5label', 'bottomaccessory',
                        'labelreservediconwidth', 'labelicontotitlespacing', 'safeareabar',
                        'concentric', 'roundedrectangularshape', '4edgeo6corner', 'uicorner', 'cornerconfiguration',
                        'uitabaccessory', 'uitraittabaccessoryenvironment', 'uibarbuttonitemc5uikite5badge',
                        'scrolledgeeffect', 'tabbarminimize', 'listsectionindex', 'sliderthumb',
                        'toolbarspacer', 'spacersizing', 'searchtoolbar', 'defaulttoolbaritem',
                        'sharedbackgroundvisibility', 'axisbehavior', 'visibilitypriority',
                        'backgroundextensioneffect', 'navigationsubtitle', 'drawon', 'drawoff',
                        'lineheight', 'fontv6scaled', 'fontv7resolve', 'fontv8resolved')
            glass = {n for n in names if n.startswith(('_$s', '_OBJC_')) and any(f in n.lower() for f in features)}
            print('iOS 26 SDK glass and bar imports:', len(glass))
            if GLASS_EFFECT not in glass or glass - real - have17:
                sys.exit('Check iOS 26 glass imports: ' + ', '.join(sorted(glass - real - have17)))
            if 'mobile/SymbolTransforms.m' not in use or 'mobile/OSVersion.m' not in use:
                sys.exit('Missing SVG or native version compatibility code')
    # iOS 18 split these off libswiftDarwin, which iOS 17.0 has whole.
    darwin = REF / 'tbds/libswiftDarwin.dylib.tbd'
    split = set()
    for leaf in ('libswift_errno', 'libswift_stdio', 'libswift_signal'):
        name, code2, error = run(leaf, ['clang', '-target', TARGET, '-isysroot', SDK, '-dynamiclib', '-nostdlib', '-x', 'c', '/dev/null', '-x', 'none', '-o', OUT / (leaf + '.dylib'),
                                       '-install_name', '/usr/lib/swift/%s.dylib' % leaf, '-Wl,-reexport_library,%s' % darwin, '-lSystem'])
        if code2: print('LINK FAILED', leaf, error[-600:]); code = code or code2
    whole = set(re.findall(r"_\$s[\w$]+", darwin.read_text()))
    for n in (1, 2, 3):
        split |= whole & {'_' + x.lstrip('_') for x in re.findall(r"_\$s[\w$]+", (Path(SDK) / ('usr/lib/swift/libswift_DarwinFoundation%d.tbd' % n)).read_text())}
    data = OUT / 'data'; data.mkdir(exist_ok=True)
    (data / 'split-overlays.txt').write_text('\n'.join(sorted(split)) + '\n')
    (data / 'forced.txt').write_text('\n'.join([*FORCED, *REPLACED.values(), *OWN]) + '\n')
    (data / 'catalog.tsv').write_text('')
    print('split overlay names', len(split))
    print('of the wanted', len(wanted), 'missing still', len(wanted - set(have)))
    (OUT / 'left').write_text('\n'.join(sorted(wanted - set(have))) + '\n')
    return code or bool(twice)


sys.exit(main())
