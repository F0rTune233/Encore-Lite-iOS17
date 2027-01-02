// iOS 26 SwiftUI additions for iOS 17.0. Module SwiftUI (module-abi-name).
// Compiled with -enable-experimental-feature ModuleSelector.
import CoreGraphics
import Foundation
import ObjectiveC
import SwiftUI

// MARK: - Toolbar Transitions

extension ToolbarContent {
    nonisolated public func matchedTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some ToolbarContent {
        self
    }
}

extension CustomizableToolbarContent {
    nonisolated public func matchedTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some CustomizableToolbarContent {
        self
    }
}

// MARK: - List, Section & Search Modifiers

extension View {
    nonisolated public func listRowInsets(_ edges: Edge.Set = .all, _ length: CGFloat?) -> some View {
        let insets: EdgeInsets? = length.map { value in
            EdgeInsets(
                top: edges.contains(.top) ? value : 0,
                leading: edges.contains(.leading) ? value : 0,
                bottom: edges.contains(.bottom) ? value : 0,
                trailing: edges.contains(.trailing) ? value : 0
            )
        }
        return self.SwiftUI::listRowInsets(insets)
    }

    nonisolated public func sectionIndexLabel(_ label: Text?) -> some View {
        self
    }

    @_disfavoredOverload
    nonisolated public func sectionIndexLabel<S: StringProtocol>(_ label: S?) -> some View {
        self
    }

    nonisolated public func searchSelection(_ selection: Binding<TextSelection?>) -> some View {
        self
    }
}

// MARK: - Symbol Rendering Modes

public struct SymbolColorRenderingMode: Equatable, Sendable {
    fileprivate let raw: UInt8
    public static var flat: Self { Self(raw: 0) }
    public static var gradient: Self { Self(raw: 1) }
}

public struct SymbolVariableValueMode: Equatable, Sendable {
    fileprivate let raw: UInt8
    public static var color: Self { Self(raw: 0) }
    public static var draw: Self { Self(raw: 1) }
}

private enum EncoreSymbolColorRenderingModeKey: EnvironmentKey {
    static let defaultValue: EncoreSwiftUI26::SymbolColorRenderingMode? = nil
}

private enum EncoreSymbolVariableValueModeKey: EnvironmentKey {
    static let defaultValue: EncoreSwiftUI26::SymbolVariableValueMode? = nil
}

private extension EnvironmentValues {
    var encoreSymbolColorRenderingMode: EncoreSwiftUI26::SymbolColorRenderingMode? {
        get { self[EncoreSymbolColorRenderingModeKey.self] }
        set { self[EncoreSymbolColorRenderingModeKey.self] = newValue }
    }
    var encoreSymbolVariableValueMode: EncoreSwiftUI26::SymbolVariableValueMode? {
        get { self[EncoreSymbolVariableValueModeKey.self] }
        set { self[EncoreSymbolVariableValueModeKey.self] = newValue }
    }
}

extension EnvironmentValues {
    public var symbolColorRenderingMode: EncoreSwiftUI26::SymbolColorRenderingMode? {
        get { self[EncoreSymbolColorRenderingModeKey.self] }
        set { self[EncoreSymbolColorRenderingModeKey.self] = newValue }
    }

    public var symbolVariableValueMode: EncoreSwiftUI26::SymbolVariableValueMode? {
        get { self[EncoreSymbolVariableValueModeKey.self] }
        set { self[EncoreSymbolVariableValueModeKey.self] = newValue }
    }
}

extension View {
    nonisolated public func symbolColorRenderingMode(_ mode: EncoreSwiftUI26::SymbolColorRenderingMode?) -> some View {
        environment(\.encoreSymbolColorRenderingMode, mode)
    }

    nonisolated public func symbolVariableValueMode(_ mode: EncoreSwiftUI26::SymbolVariableValueMode?) -> some View {
        environment(\.encoreSymbolVariableValueMode, mode)
    }
}

extension Image {
    nonisolated public func symbolColorRenderingMode(_ mode: EncoreSwiftUI26::SymbolColorRenderingMode?) -> Image {
        self
    }

    nonisolated public func symbolVariableValueMode(_ mode: EncoreSwiftUI26::SymbolVariableValueMode?) -> Image {
        self
    }
}

// MARK: - OpenURLAction

extension OpenURLAction {
    @MainActor @preconcurrency public func callAsFunction(_ url: URL, prefersInApp: Bool) {
        self.SwiftUI::callAsFunction(url)
    }
}

extension OpenURLAction.Result {
    public static func systemAction(_ url: URL? = nil, prefersInApp: Bool) -> OpenURLAction.Result {
        url.map { .systemAction($0) } ?? .systemAction
    }
}

extension View {
    nonisolated public func onOpenURL(prefersInApp: Bool) -> some View {
        self
    }
}

// MARK: - SensoryFeedback

extension SensoryFeedback {
    public struct PressFeedback: Hashable, Sendable {
        fileprivate let raw: UInt8
        public static var button: Self { Self(raw: 0) }
        public static var buttonIconOnly: Self { Self(raw: 1) }
        public static var slider: Self { Self(raw: 2) }
        public static var toggle: Self { Self(raw: 3) }
        public static var tab: Self { Self(raw: 4) }
    }

    public struct ReleaseFeedback: Hashable, Sendable {
        fileprivate let raw: UInt8
        public static var slider: Self { Self(raw: 0) }
    }

    public struct SelectionFeedback: Hashable, Sendable {
        fileprivate let raw: UInt8
        public static var maximum: Self { Self(raw: 0) }
        public static var minimum: Self { Self(raw: 1) }
        public static var on: Self { Self(raw: 2) }
        public static var off: Self { Self(raw: 3) }
    }

    public static func press(_ feedback: SensoryFeedback.EncoreSwiftUI26::PressFeedback) -> SensoryFeedback {
        switch feedback.raw {
        case 2, 3: return .impact(weight: .medium)
        default: return .impact(weight: .light)
        }
    }

    public static func release(_ feedback: SensoryFeedback.EncoreSwiftUI26::ReleaseFeedback) -> SensoryFeedback {
        .impact(weight: .light, intensity: 0.6)
    }

    public static func selection(_ feedback: SensoryFeedback.EncoreSwiftUI26::SelectionFeedback) -> SensoryFeedback {
        .selection
    }
}

// MARK: - Color HDR

extension Color {
    @frozen public struct ResolvedHDR: Hashable, Sendable, Codable, CustomStringConvertible, ShapeStyle {
        public typealias Resolved = Never

        @usableFromInline internal var base: Color.Resolved
        @usableFromInline internal var _headroom: Float

        public var headroom: Float? {
            get { _headroom.isNaN ? nil : _headroom }
            set { _headroom = newValue ?? .nan }
        }

        public init(_ color: Color.Resolved, headroom: Float? = nil) {
            self.base = color
            self._headroom = headroom ?? .nan
        }

        public var red: Float {
            get { base.red }
            set { base.red = newValue }
        }
        public var green: Float {
            get { base.green }
            set { base.green = newValue }
        }
        public var blue: Float {
            get { base.blue }
            set { base.blue = newValue }
        }
        public var linearRed: Float {
            get { base.linearRed }
            set { base.linearRed = newValue }
        }
        public var linearGreen: Float {
            get { base.linearGreen }
            set { base.linearGreen = newValue }
        }
        public var linearBlue: Float {
            get { base.linearBlue }
            set { base.linearBlue = newValue }
        }
        public var opacity: Float {
            get { base.opacity }
            set { base.opacity = newValue }
        }

        public var description: String { base.description }

        private enum CodingKeys: String, CodingKey {
            case linearRed, linearGreen, linearBlue, opacity, headroom
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(base.linearRed, forKey: .linearRed)
            try container.encode(base.linearGreen, forKey: .linearGreen)
            try container.encode(base.linearBlue, forKey: .linearBlue)
            try container.encode(base.opacity, forKey: .opacity)
            try container.encodeIfPresent(headroom, forKey: .headroom)
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let r = try container.decode(Float.self, forKey: .linearRed)
            let g = try container.decode(Float.self, forKey: .linearGreen)
            let b = try container.decode(Float.self, forKey: .linearBlue)
            let a = try container.decode(Float.self, forKey: .opacity)
            self.base = Color.Resolved(colorSpace: .sRGBLinear, red: r, green: g, blue: b, opacity: a)
            self._headroom = (try container.decodeIfPresent(Float.self, forKey: .headroom)) ?? .nan
        }

        public func _apply(to shape: inout _ShapeStyle_Shape) {
            AnyShapeStyle(SwiftUI::Color(base))._apply(to: &shape)
        }

        public static func _apply(to type: inout _ShapeStyle_ShapeType) {
            AnyShapeStyle._apply(to: &type)
        }
    }

    public init(_ color: Color.EncoreSwiftUI26::ResolvedHDR) {
        self.init(color.base)
    }

    public init<T: Hashable & ShapeStyle>(_ style: T) where T.Resolved == Color.EncoreSwiftUI26::ResolvedHDR {
        self.init(style.resolve(in: EnvironmentValues()).base)
    }

    public func exposureAdjust(_ stops: Double) -> Color {
        self
    }

    public func headroom(_ headroom: Double?) -> Color {
        self
    }

    public func resolveHDR(in environment: EnvironmentValues) -> Color.EncoreSwiftUI26::ResolvedHDR {
        Color.EncoreSwiftUI26::ResolvedHDR(self.resolve(in: environment), headroom: nil)
    }
}

// MARK: - Controls, Resize, Environment & Formatting Controls

public struct FindContext {
    public var isPresented: Binding<Bool>?
    public var supportsReplace: Bool

    init(isPresented: Binding<Bool>? = nil, supportsReplace: Bool = false) {
        self.isPresented = isPresented
        self.supportsReplace = supportsReplace
    }
}

public struct TextInputFormattingControlPlacement: Sendable {
    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static var contextMenu: Self { Self(rawValue: 1 << 0) }
        public static var inputAssistant: Self { Self(rawValue: 1 << 1) }
        public static var all: Self { [.contextMenu, .inputAssistant] }
        public static var `default`: Self { [.contextMenu, .inputAssistant] }
    }
}

extension EnvironmentValues {
    public var supportsRemoteScenes: Bool { false }
    public var accessibilityReduceHighlightingEffects: Bool { false }
    public var findContext: EncoreSwiftUI26::FindContext? { nil }
}

extension View {
    nonisolated public func onInteractiveResizeChange(_ action: @escaping (_ isResizing: Bool) -> Void) -> some View {
        self
    }

    nonisolated public func controlSize<R: RangeExpression>(_ range: R) -> some View where R.Bound == ControlSize {
        self
    }

    nonisolated public func textInputFormattingControlVisibility(
        _ visibility: Visibility,
        for placements: EncoreSwiftUI26::TextInputFormattingControlPlacement.Set
    ) -> some View {
        self
    }
}

// MARK: - ImageRenderer Dynamic Range

private var encoreImageRendererDynamicRangeKey: UInt8 = 0

private final class EncoreDynamicRangeBox {
    var value: Image.DynamicRange?
    init(_ value: Image.DynamicRange?) { self.value = value }
}

extension ImageRenderer {
    @MainActor public var allowedDynamicRange: Image.DynamicRange? {
        get { (objc_getAssociatedObject(self, &encoreImageRendererDynamicRangeKey) as? EncoreDynamicRangeBox)?.value }
        set {
            objc_setAssociatedObject(
                self,
                &encoreImageRendererDynamicRangeKey,
                EncoreDynamicRangeBox(newValue),
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }
}

// MARK: - Accessibility & LabeledContent

extension AccessibilityCustomContentKey {
    public init(_ label: LocalizedStringResource) {
        self.init(LocalizedStringKey(String(localized: label)))
    }
}

extension View {
    nonisolated public func accessibilityScrollStatus(
        _ status: LocalizedStringResource,
        isEnabled: Bool = true
    ) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAddTraits([])
    }

    nonisolated public func accessibilityScrollStatus(
        _ status: LocalizedStringKey,
        isEnabled: Bool = true
    ) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAddTraits([])
    }

    nonisolated public func accessibilityScrollStatus(
        _ status: Text,
        isEnabled: Bool = true
    ) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAddTraits([])
    }

    @_disfavoredOverload
    nonisolated public func accessibilityScrollStatus<S: StringProtocol>(
        _ status: S,
        isEnabled: Bool = true
    ) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAddTraits([])
    }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    nonisolated public func accessibilityScrollStatus(
        _ status: LocalizedStringResource,
        isEnabled: Bool = true
    ) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        self
    }

    nonisolated public func accessibilityScrollStatus(
        _ status: LocalizedStringKey,
        isEnabled: Bool = true
    ) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        self
    }

    nonisolated public func accessibilityScrollStatus(
        _ status: Text,
        isEnabled: Bool = true
    ) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        self
    }

    @_disfavoredOverload
    nonisolated public func accessibilityScrollStatus<S: StringProtocol>(
        _ status: S,
        isEnabled: Bool = true
    ) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        self
    }
}

extension LabeledContent where Label == Text, Content: View {
    nonisolated public init(_ titleResource: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.init(content: content, label: { Text(titleResource) })
    }
}

extension LabeledContent where Label == Text, Content == Text {
    nonisolated public init<S: StringProtocol>(_ titleResource: LocalizedStringResource, value: S) {
        self.init(content: { Text(value) }, label: { Text(titleResource) })
    }

    nonisolated public init<F: FormatStyle>(
        _ titleResource: LocalizedStringResource,
        value: F.FormatInput,
        format: F
    ) where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(content: { Text(format.format(value)) }, label: { Text(titleResource) })
    }
}

// MARK: - iOS 26.x Toolbar Minimization, Vertical Behavior, Swipe Actions & Reserved Regions

public struct ToolbarMinimizationBehavior: Hashable, Sendable {
    fileprivate let raw: UInt8
    public static var automatic: Self { Self(raw: 0) }
    public static var never: Self { Self(raw: 1) }
    public static var onScrollDown: Self { Self(raw: 2) }
    public static var onScrollUp: Self { Self(raw: 3) }
}

public struct ToolbarVerticalBehavior: Hashable, Sendable {
    fileprivate let raw: UInt8
    public static var automatic: Self { Self(raw: 0) }
    public static var disabled: Self { Self(raw: 1) }
}

public struct ReservedRegion: Equatable, Hashable, Sendable {
    public struct Kind: Hashable, Sendable {
        fileprivate let raw: UInt8
        public static var division: Self { Self(raw: 0) }
        public static var occlusion: Self { Self(raw: 1) }
    }

    public struct QueryOptions: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static var includeInactive: Self { Self(rawValue: 1 << 0) }
    }

    public let frame: CGRect
    public let isActive: Bool

    public init(frame: CGRect = .zero, isActive: Bool = false) {
        self.frame = frame
        self.isActive = isActive
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(frame.origin.x)
        hasher.combine(frame.origin.y)
        hasher.combine(frame.size.width)
        hasher.combine(frame.size.height)
        hasher.combine(isActive)
    }
}

extension GeometryProxy {
    public func reservedRegions(
        kind: EncoreSwiftUI26::ReservedRegion.Kind,
        options: EncoreSwiftUI26::ReservedRegion.QueryOptions = [],
        layoutDirectionBehavior: LayoutDirectionBehavior = .mirrors
    ) -> [EncoreSwiftUI26::ReservedRegion] {
        []
    }
}

extension View {
    nonisolated public func containerCornerOffset(_ edges: Edge.Set, sizeToFit: Bool = false) -> some View {
        self
    }

    nonisolated public func swipeActionsContainer() -> some View {
        self
    }

    nonisolated public func toolbarMinimizationBehavior(
        _ behavior: EncoreSwiftUI26::ToolbarMinimizationBehavior,
        for bars: ToolbarPlacement...
    ) -> some View {
        self
    }

    nonisolated public func toolbarVerticalBehavior(
        _ behavior: EncoreSwiftUI26::ToolbarVerticalBehavior
    ) -> some View {
        self
    }
}
