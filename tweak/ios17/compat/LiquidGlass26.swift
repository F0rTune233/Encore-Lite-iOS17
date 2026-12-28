// Graceful iOS 26 Liquid Glass fallbacks for iOS 17.0 (module-abi-name: SwiftUI).
// Real glass refraction requires iOS 26 backboardd (CASDFLayer), so these types and
// modifiers satisfy iOS 26 SwiftUI linkage and degrade cleanly to standard iOS 17 views
// and bordered button styles without crashing or breaking layout.
import SwiftUI

public struct Glass: Equatable, Sendable {
    private var kind: UInt8
    private var interactiveFlag: Bool

    private init(_ kind: UInt8, interactive: Bool = false) {
        self.kind = kind
        self.interactiveFlag = interactive
    }

    public static var regular: Glass { Glass(0) }
    public static var clear: Glass { Glass(1) }
    public static var identity: Glass { Glass(2) }

    public func tint(_ color: Color?) -> Glass { self }
    public func interactive(_ isEnabled: Bool = true) -> Glass {
        var copy = self
        copy.interactiveFlag = isEnabled
        return copy
    }
}

public struct GlassEffectTransition: Sendable {
    private var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var matchedGeometry: GlassEffectTransition { GlassEffectTransition(0) }
    public static var materialize: GlassEffectTransition { GlassEffectTransition(1) }
    public static var identity: GlassEffectTransition { GlassEffectTransition(2) }

    public static func matchedGeometry(
        properties: MatchedGeometryProperties = .frame,
        anchor: UnitPoint = .center
    ) -> GlassEffectTransition {
        GlassEffectTransition(0)
    }
}

public struct GlassEffectContainer<Content: View>: View {
    private let content: Content

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
    }
}

public struct GlassButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.bordered)
    }
}

public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.borderedProminent)
    }
}

extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    public static var glass: GlassButtonStyle { GlassButtonStyle() }
}

extension PrimitiveButtonStyle where Self == GlassProminentButtonStyle {
    public static var glassProminent: GlassProminentButtonStyle { GlassProminentButtonStyle() }
}

public struct TabBarMinimizeBehavior: Hashable, Sendable {
    private var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var automatic: TabBarMinimizeBehavior { TabBarMinimizeBehavior(0) }
    public static var never: TabBarMinimizeBehavior { TabBarMinimizeBehavior(1) }
    public static var onScrollDown: TabBarMinimizeBehavior { TabBarMinimizeBehavior(2) }
    public static var onScrollUp: TabBarMinimizeBehavior { TabBarMinimizeBehavior(3) }
}

public struct ScrollEdgeEffectStyle: Hashable, Sendable {
    private var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var automatic: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(0) }
    public static var hard: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(1) }
    public static var soft: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(2) }
}

extension View {
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = Capsule()) -> some View {
        self
    }
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = Capsule(), isEnabled: Bool) -> some View {
        self
    }
    nonisolated public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View {
        self
    }
    nonisolated public func glassEffectUnion(id: (some Hashable & Sendable)?, namespace: Namespace.ID) -> some View {
        self
    }
    nonisolated public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View {
        self
    }
    nonisolated public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View {
        self
    }
    // Keep controls reachable on iOS 17 even without the collapsing tab bar.
    nonisolated public func tabViewBottomAccessory<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0, content: content)
    }
    nonisolated public func tabViewBottomAccessory<Content: View>(
        isEnabled: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            if isEnabled { content() }
        }
    }
    nonisolated public func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View {
        self
    }
    nonisolated public func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        self
    }
    nonisolated public func backgroundExtensionEffect() -> some View {
        self
    }
    nonisolated public func backgroundExtensionEffect(isEnabled: Bool) -> some View {
        self
    }
    nonisolated public func safeAreaBar<Content: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }
    nonisolated public func safeAreaBar<Content: View>(
        edge: HorizontalEdge,
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }
    nonisolated public func navigationSubtitle(_ subtitle: Text) -> some View {
        self
    }
    nonisolated public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View {
        self
    }
    nonisolated public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View {
        self
    }
}

public struct SpacerSizing: Equatable, Hashable, Sendable {
    private var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var fixed: SpacerSizing { SpacerSizing(0) }
    public static var flexible: SpacerSizing { SpacerSizing(1) }
}

public struct ToolbarSpacer: ToolbarContent {
    private var sizing: SpacerSizing
    private var placement: ToolbarItemPlacement

    nonisolated public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        self.sizing = sizing
        self.placement = placement
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            EmptyView()
        }
    }
}

extension ToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
        self
    }
}

extension ButtonRole {
    public static var close: ButtonRole { .cancel }
    public static var confirm: ButtonRole { .cancel }
}

public struct DefaultButtonLabel: View {
    private var role: ButtonRole
    fileprivate init(role: ButtonRole) { self.role = role }

    public var body: some View {
        Image(systemName: role == .destructive ? "trash" : "xmark")
    }
}

extension Button where Label == DefaultButtonLabel {
    public init(role: ButtonRole, action: @escaping () -> Void) {
        self.init(role: role, action: action, label: { DefaultButtonLabel(role: role) })
    }
}
