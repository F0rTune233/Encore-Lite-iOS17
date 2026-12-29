// iOS 26 SwiftUI compatibility on iOS 17. The surface is drawn behind
// its content, preserving the specified shape, intrinsic size and hit area.
import SwiftUI

// Clients that omit "in:" still import this type and its Shape conformance.
public struct DefaultGlassEffectShape: Shape, Sendable {
    nonisolated public init() {}
    nonisolated public func path(in rect: CGRect) -> Path { Capsule().path(in: rect) }
}

public struct Glass: Equatable, Sendable {
    fileprivate var kind: UInt8
    fileprivate var color: Color? = nil
    fileprivate var interactiveFlag: Bool

    private init(_ kind: UInt8, interactive: Bool = false) {
        self.kind = kind
        self.interactiveFlag = interactive
    }

    public static var regular: Glass { Glass(0) }
    public static var clear: Glass { Glass(1) }
    public static var identity: Glass { Glass(2) }

    public func tint(_ color: Color?) -> Glass {
        var copy = self
        copy.color = color
        return copy
    }
    public func interactive(_ isEnabled: Bool = true) -> Glass {
        var copy = self
        copy.interactiveFlag = isEnabled
        return copy
    }
}

public struct GlassEffectTransition: Sendable {
    fileprivate var kind: UInt8
    fileprivate var properties: MatchedGeometryProperties = .frame
    fileprivate var anchor: UnitPoint = .center
    private init(_ kind: UInt8) { self.kind = kind }

    public static var matchedGeometry: GlassEffectTransition { GlassEffectTransition(0) }
    public static var materialize: GlassEffectTransition { GlassEffectTransition(1) }
    public static var identity: GlassEffectTransition { GlassEffectTransition(2) }

    public static func matchedGeometry(
        properties: MatchedGeometryProperties = .frame,
        anchor: UnitPoint = .center
    ) -> GlassEffectTransition {
        var transition = GlassEffectTransition(0)
        transition.properties = properties
        transition.anchor = anchor
        return transition
    }
}

private struct EncoreGlassID: Hashable {
    let value: AnyHashable
    let namespace: Namespace.ID
}

private enum GlassIDKey: EnvironmentKey { static let defaultValue: EncoreGlassID? = nil }
private enum GlassUnionKey: EnvironmentKey { static let defaultValue: EncoreGlassID? = nil }
private enum GlassTransitionKey: EnvironmentKey { static let defaultValue: GlassEffectTransition = .matchedGeometry }
private enum GlassContainerKey: EnvironmentKey { static let defaultValue = false }

private extension EnvironmentValues {
    var encoreGlassID: EncoreGlassID? {
        get { self[GlassIDKey.self] }
        set { self[GlassIDKey.self] = newValue }
    }
    var encoreGlassUnion: EncoreGlassID? {
        get { self[GlassUnionKey.self] }
        set { self[GlassUnionKey.self] = newValue }
    }
    var encoreGlassTransition: GlassEffectTransition {
        get { self[GlassTransitionKey.self] }
        set { self[GlassTransitionKey.self] = newValue }
    }
    var encoreGlassContainer: Bool {
        get { self[GlassContainerKey.self] }
        set { self[GlassContainerKey.self] = newValue }
    }
}

private struct EncoreGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let glass: Glass
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.encoreGlassID) private var id
    @Environment(\.encoreGlassUnion) private var union
    @Environment(\.encoreGlassTransition) private var transition
    @Environment(\.encoreGlassContainer) private var inContainer
    @GestureState private var pressing = false

    nonisolated init(shape: S, glass: Glass) {
        self.shape = shape
        self.glass = glass
    }

    // Only match the backdrop. Moving the label or the hit target would
    // interfere with the app's own layout and matched geometry effects.
    @ViewBuilder private var surface: some View {
        let plate = EncoreGlassSurface(shape: shape, clear: glass.kind == 1, tint: glass.color,
                                       pressed: pressing && enabled && glass.interactiveFlag)
        if reduceMotion || transition.kind == 2 {
            plate.transition(.identity)
        } else if transition.kind == 1 {
            plate.transition(.scale(scale: 0.84).combined(with: .opacity))
        } else if let id {
            plate.matchedGeometryEffect(id: id, in: id.namespace,
                                        properties: transition.properties, anchor: transition.anchor)
        } else {
            plate
        }
    }

    func body(content: Content) -> some View {
        let interactive = enabled && glass.interactiveFlag && glass.kind != 2
        content.background {
            if glass.kind != 2 {
                if inContainer, let union {
                    Color.clear.allowsHitTesting(false)
                        .anchorPreference(key: EncoreGlassMembers.self, value: .bounds) { bounds in
                            [EncoreGlassMember(id: union, bounds: bounds, shape: AnyShape(shape),
                                               glass: glass, pressed: interactive && pressing)]
                        }
                } else {
                    ZStack {
                        EncoreGlassBase(shape: shape)
                        surface
                    }
                }
            }
        }
        // Observe a press without taking over the control's tap or scroll.
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 60, maximumDistance: 16)
                .updating($pressing) { down, state, _ in state = down },
            including: interactive ? .all : .subviews)
    }
}

private struct EncoreGlassMember {
    let id: EncoreGlassID
    let bounds: Anchor<CGRect>
    let shape: AnyShape
    let glass: Glass
    let pressed: Bool
}

private struct EncoreGlassMembers: PreferenceKey {
    static let defaultValue: [EncoreGlassMember] = []
    static func reduce(value: inout [EncoreGlassMember], nextValue: () -> [EncoreGlassMember]) {
        value.append(contentsOf: nextValue())
    }
}

// Fold explicit unions into one material per namespace and ID. Fill only
// short gaps in aligned rows/columns, leaving empty space between distant
// controls untouched. Anchors track rotations and Dynamic Type without state.
private struct EncoreGlassGroup: Identifiable {
    let id: EncoreGlassID
    let frame: CGRect
    let path: Path
    let clear: Bool
    let tint: Color?
    let pressed: Bool

    static func resolve(_ members: [EncoreGlassMember], in proxy: GeometryProxy,
                        spacing: CGFloat) -> [Self] {
        var order = [EncoreGlassID]()
        var groups = [EncoreGlassID: [EncoreGlassMember]]()
        for member in members {
            if groups[member.id] == nil { order.append(member.id) }
            groups[member.id, default: []].append(member)
        }
        return order.compactMap { id in
            guard let group = groups[id], let first = group.first else { return nil }
            let rects = group.map { proxy[$0.bounds] }
            let frame = rects.reduce(CGRect.null) { $0.union($1) }
            guard !frame.isEmpty else { return nil }
            var path = Path()
            var previous = [CGRect]()
            for (member, rect) in zip(group, rects) where !rect.isEmpty {
                let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let element = member.shape.path(in: CGRect(origin: .zero, size: local.size))
                    .offsetBy(dx: local.minX, dy: local.minY)
                path = path.isEmpty ? element : path.union(element)
                for other in previous {
                    let pair = local.union(other)
                    let row = abs(local.midY - other.midY) < 1 && abs(local.height - other.height) < 1
                    let column = abs(local.midX - other.midX) < 1 && abs(local.width - other.width) < 1
                    if (row && pair.width - local.width - other.width <= spacing) ||
                        (column && pair.height - local.height - other.height <= spacing) {
                        path = path.union(Capsule().path(in: pair))
                    }
                }
                previous.append(local)
            }
            return Self(id: id, frame: frame, path: path, clear: first.glass.kind == 1,
                        tint: first.glass.color, pressed: group.contains { $0.pressed })
        }
    }
}

public struct GlassEffectContainer<Content: View>: View {
    private let content: Content
    private let spacing: CGFloat

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = max(0, spacing ?? 8)
        self.content = content()
    }

    public var body: some View {
        content
            .environment(\.encoreGlassContainer, true)
            .backgroundPreferenceValue(EncoreGlassMembers.self) { members in
                if !members.isEmpty {
                    GeometryReader { proxy in
                        ForEach(EncoreGlassGroup.resolve(members, in: proxy, spacing: spacing)) { group in
                            EncoreGlassSurface(shape: group.path, clear: group.clear, tint: group.tint,
                                               pressed: group.pressed)
                                .frame(width: group.frame.width, height: group.frame.height)
                                .position(x: group.frame.midX, y: group.frame.midY)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .transformPreference(EncoreGlassMembers.self) { $0.removeAll() }
            .background {
                EncoreGlassBase(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), container: true)
            }
    }
}

public struct GlassButtonStyle: PrimitiveButtonStyle {
    private let glass: Glass
    nonisolated public init() { glass = .regular }
    nonisolated public init(_ glass: Glass) { self.glass = glass }
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(EncoreGlassButton(glass: glass, prominent: false))
    }
}

public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(EncoreGlassButton(glass: .regular, prominent: true))
    }
}

private struct EncoreGlassButton: ButtonStyle {
    let glass: Glass
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let compact = size == .small || size == .mini
        let large = size == .large || size == .extraLarge
        configuration.label
            .padding(.horizontal, compact ? 10 : (large ? 20 : 14))
            .padding(.vertical, compact ? 4 : (large ? 12 : 7))
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .contentShape(Capsule())
            .background {
                if glass.kind != 2 {
                    EncoreGlassSurface(shape: Capsule(), clear: glass.kind == 1, tint: glass.color,
                                       pressed: enabled && configuration.isPressed, prominent: prominent)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.88 : 1) : 0.48)
    }
}

extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    public static var glass: GlassButtonStyle { GlassButtonStyle() }
    nonisolated public static func glass(_ glass: Glass) -> Self { GlassButtonStyle(glass) }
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
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View {
        modifier(EncoreGlassModifier(shape: shape, glass: glass))
    }
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape(), isEnabled: Bool) -> some View {
        modifier(EncoreGlassModifier(shape: shape, glass: isEnabled ? glass : .identity))
    }
    nonisolated public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View {
        environment(\.encoreGlassID, id.map { EncoreGlassID(value: AnyHashable($0), namespace: namespace) })
    }
    // The SDK's preconcurrency entry point mangles only the Hashable constraint.
    nonisolated public func glassEffectUnion(id: (some Hashable)?, namespace: Namespace.ID) -> some View {
        environment(\.encoreGlassUnion, id.map { EncoreGlassID(value: AnyHashable($0), namespace: namespace) })
    }
    nonisolated public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View {
        environment(\.encoreGlassTransition, transition)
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

public struct ToolbarSpacer: ToolbarContent, CustomizableToolbarContent {
    private var sizing: SpacerSizing
    private var placement: ToolbarItemPlacement

    nonisolated public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        self.sizing = sizing
        self.placement = placement
    }

    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        ToolbarItem(id: "encore.spacer.\(placement).\(sizing == .fixed ? "fixed" : "flexible")", placement: placement) {
            EncoreToolbarGap(fixed: sizing == .fixed)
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
