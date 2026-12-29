// TransactionKey (iOS 17) and PresentationSizing (iOS 18).
import SwiftUI

// iOS 16's Transaction has no public storage for custom keys. Reading one gives its default: an animation setting an app
// passes along this way has no effect, everything else about the transaction works.
@available(iOS 17.0, *)
public protocol TransactionKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}
@available(iOS 17.0, *)
extension TransactionKey {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}
@available(iOS 17.0, *)
extension TransactionKey where Value: Equatable {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}
@available(iOS 17.0, *)
extension Transaction {
    @_silgen_name("$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluig")
    public func encoreValue<K: EncoreSwiftUIMissing::TransactionKey>(_ key: K.Type) -> K.Value { K.defaultValue }
    @_silgen_name("$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluis")
    public mutating func encoreSetValue<K: EncoreSwiftUIMissing::TransactionKey>(_ value: __owned K.Value, _ key: K.Type) {}
}

// iOS 16 decides the size of a sheet itself. The sizes are accepted and not used.
@available(iOS 17.0, *)
public struct PresentationSizingRoot {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
}
@available(iOS 17.0, *)
public struct PresentationSizingContext {}
@available(iOS 17.0, *)
public protocol PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize
}
@available(iOS 17.0, *)
public struct AutomaticPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
@available(iOS 17.0, *)
public struct FormPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
@available(iOS 17.0, *)
public struct PagePresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
@available(iOS 17.0, *)
public struct FittedPresentationSizing: PresentationSizing, Sendable {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
@available(iOS 17.0, *)
extension PresentationSizing where Self == FittedPresentationSizing { public static var fitted: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == AutomaticPresentationSizing { public static var automatic: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == FormPresentationSizing { public static var form: Self { Self() } }
@available(iOS 17.0, *)
extension PresentationSizing where Self == PagePresentationSizing { public static var page: Self { Self() } }
@available(iOS 17.0, *)
private protocol EncoreFittedSizingCheck {
    var encoreFitsVertically: Bool { get }
}

@available(iOS 17.0, *)
extension FittedPresentationSizing: EncoreFittedSizingCheck {
    var encoreFitsVertically: Bool { true }
}

@available(iOS 17.0, *)
private struct EncoreFittedPresentationSizing<Base: PresentationSizing>: PresentationSizing, EncoreFittedSizingCheck {
    let base: Base
    let horizontal: Bool
    let vertical: Bool
    var encoreFitsVertically: Bool { vertical }
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        base.proposedSize(for: root, context: context)
    }
}

@available(iOS 17.0, *)
private struct EncoreFittedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next.isFinite && next > value { value = next }
    }
}

@available(iOS 17.0, *)
private struct EncoreFittedSheetModifier: ViewModifier {
    let enabled: Bool
    @State private var measuredHeight: CGFloat = 0

    func body(content: Content) -> some View {
        if enabled {
            content
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: EncoreFittedHeightKey.self, value: proxy.size.height)
                    }
                )
                .onPreferenceChange(EncoreFittedHeightKey.self) { height in
                    if height.isFinite && height > 1 && abs(height - measuredHeight) > 0.5 {
                        measuredHeight = height
                    }
                }
                .presentationDetents(measuredHeight > 1 ? [.height(measuredHeight)] : [.medium])
        } else {
            content
        }
    }
}

@available(iOS 17.0, *)
extension PresentationSizing {
    public func fitted(horizontal: Bool, vertical: Bool) -> some PresentationSizing {
        EncoreFittedPresentationSizing(base: self, horizontal: horizontal, vertical: vertical)
    }
    public func sticky(horizontal: Bool = false, vertical: Bool = false) -> some PresentationSizing { self }
}
@available(iOS 17.0, *)
extension View {
    public func presentationSizing<S: PresentationSizing>(_ sizing: S) -> some View {
        let fits = (sizing as? EncoreFittedSizingCheck)?.encoreFitsVertically ?? false
        return modifier(EncoreFittedSheetModifier(enabled: fits))
    }
}

@available(iOS 17.0, *)
public struct PaletteControlGroupStyle: ControlGroupStyle {
    public init() {}
    public func makeBody(configuration: ControlGroupStyleConfiguration) -> some View { HStack { configuration.content } }
}
