// Protocol requirements iOS 17.0's WidgetKit does not have, as absolute NULL: see shims/missing/runtime/Descriptors.s.
// method TimelineProvider.relevance() async -> WidgetRelevance<()>
.globl _$s9WidgetKit16TimelineProviderP9relevanceAA0A9RelevanceVyytGyYaFTq
_$s9WidgetKit16TimelineProviderP9relevanceAA0A9RelevanceVyytGyYaFTq = 0
// method AppIntentTimelineProvider.relevance() async -> WidgetRelevance<Intent>
.globl _$s9WidgetKit25AppIntentTimelineProviderP9relevanceAA0A9RelevanceVy0D0QzGyYaFTq
_$s9WidgetKit25AppIntentTimelineProviderP9relevanceAA0A9RelevanceVy0D0QzGyYaFTq = 0

// PhotosUI on 17.0 has didFinishPicking but no primary/secondary
// requirements. The resilient witness records MUST be skipped by dyld/Swift.
// These are NULL requirement markers, never callable implementations.
// The two default functions themselves are compiled in PickerActions17.swift.
.globl _$s8PhotosUI30PHPickerViewControllerDelegateP29pickerDidPerformPrimaryActionyySo0cdE0CFTq
_$s8PhotosUI30PHPickerViewControllerDelegateP29pickerDidPerformPrimaryActionyySo0cdE0CFTq = 0
.globl _$s8PhotosUI30PHPickerViewControllerDelegateP31pickerDidPerformSecondaryActionyySo0cdE0CFTq
_$s8PhotosUI30PHPickerViewControllerDelegateP31pickerDidPerformSecondaryActionyySo0cdE0CFTq = 0

// SwiftUI's ScrollTargetBehavior on 17.0 lacks _updateEnvironment(_:context:).
// The default witness is exported by WebCredentials17.m; the resilient witness
// record's requirement descriptor must be NULL so iOS 17.0's Swift runtime skips it.
.globl _$s7SwiftUI20ScrollTargetBehaviorP18_updateEnvironment_7contextyAA0G6ValuesVz_AA01_cdeG7ContextVtFTq
_$s7SwiftUI20ScrollTargetBehaviorP18_updateEnvironment_7contextyAA0G6ValuesVz_AA01_cdeG7ContextVtFTq = 0

// iOS 17.0 has the native TextRenderer.draw witness and the matching
// Text.Layout/GraphicsContext. Only these later witness slots are absent.
// Swift skips resilient entries with a NULL requirement descriptor. The
// callable default thunks live in TextLayout.swift, never at these addresses.
.globl _$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTq
_$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTq = 0
.globl _$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTq
_$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTq = 0

// SwiftUI's ScrollTargetBehavior on 17.0 lacks iOS 18.4's properties(context:).
// The default witness is compiled in CollectionDefaults17.swift; keep the requirement NULL.
.globl _$s7SwiftUI20ScrollTargetBehaviorP10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tFTq
_$s7SwiftUI20ScrollTargetBehaviorP10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tFTq = 0

// AppIntents on 17.0 has CameraCaptureIntent without AppContext (iOS 18.0;
// resolved from the concrete conformance by AssociatedWitness17.c) and
// AppIntent without supportedModes (iOS 26; default witness in Intents26.swift).
.globl _$s10AppContext0A7Intents19CameraCaptureIntentPTl
_$s10AppContext0A7Intents19CameraCaptureIntentPTl = 0
.globl _$s10AppIntents0A6IntentP14supportedModesAA0cE0VvgZTq
_$s10AppIntents0A6IntentP14supportedModesAA0cE0VvgZTq = 0

// Charts' AxisMark._collectAxisMark and stdlib FixedWidthInteger requirement
// descriptors are absent on iOS 17.0; resilient witness tables skip NULL entries.
.globl _$s6Charts8AxisMarkP08_collectbC0yAA01_bC14CollectOutputsVx_AA01_bcE6InputsVtFZTq
_$s6Charts8AxisMarkP08_collectbC0yAA01_bC14CollectOutputsVx_AA01_bcE6InputsVtFZTq = 0
.globl _$ss17FixedWidthIntegerP2amoiyxx_xtFZTq
_$ss17FixedWidthIntegerP2amoiyxx_xtFZTq = 0
