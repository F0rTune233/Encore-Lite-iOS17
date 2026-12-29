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
