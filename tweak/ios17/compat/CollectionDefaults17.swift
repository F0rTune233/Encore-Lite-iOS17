import SwiftUI

// Clients use this witness while comparing successive preference values.
// Its result must follow the application's Equatable implementation.
extension PreferenceKey where Value: Equatable {
    @_silgen_name("$s7SwiftUI13PreferenceKeyPAASQ5ValueRpzrlE22_preferenceValuesEqualySbAE_AEtFZ")
    public static func encoreEqual17(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension PreferenceKey {
    @_silgen_name("$s7SwiftUI13PreferenceKeyPAAE22_preferenceValuesEqualySb5ValueQz_AFtFZ")
    public static func encoreEqualDefault17(_ lhs: Value, _ rhs: Value) -> Bool { false }
}

// Returning Optional<Int>.none prevents a zero stand-in from being misread as .some(0).
extension DynamicProperty {
    public static var encorePropertyStorageSize17: Int? {
        @_silgen_name("$s7SwiftUI15DynamicPropertyPAAE20_propertyStorageSizeSiSgvgZ")
        get { nil }
    }
}

extension ToolbarItemPlacement {
    public static var _title: Self { .principal }
    public static var largeTitle: Self { .principal }
    public static var subtitle: Self { .principal }
    public static var largeSubtitle: Self { .principal }
    public static var topBarPinnedTrailing: Self { .topBarTrailing }
}

extension View {
    // The opaque result type is needed even when the app never scrolls.
    // Let the 17.0 scroll container resolve nil margins and layout direction.
    // It has one margin per edge, shared across sections of the same list.
    nonisolated public func listSectionMargins(_ edges: Edge.Set = .all, _ length: CGFloat?) -> some View {
        contentMargins(edges, length, for: .scrollContent)
    }
}

// Compile this default against the SDK's resilient argument and result types.
// The other overlay provides their iOS 17 storage. A linker alias alone would
// leave witness callers importing properties(context:) from SwiftUI 18.4.
extension SwiftUI.ScrollTargetBehavior {
    @_silgen_name("$s7SwiftUI20ScrollTargetBehaviorPAAE10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tF")
    public func encoreScrollProperties17(
        context: SwiftUI.ScrollTargetBehaviorPropertiesContext
    ) -> SwiftUI.ScrollTargetBehaviorProperties {
        SwiftUI.ScrollTargetBehaviorProperties()
    }
}
