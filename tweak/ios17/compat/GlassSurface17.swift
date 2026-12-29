import SwiftUI

// Shared with the UIKit rim. Only compact controls should sample text
// behind them. A panel needs a readable base even with .clear or a tint.
// A screen-sized cover must also fill the corners of a default capsule.
enum EncoreGlassBacking: Int32 {
    case control, panel, cover

    static func resolve(_ size: CGSize) -> Self {
        let short = min(size.width, size.height)
        let long = max(size.width, size.height)
        if !short.isFinite || !long.isFinite || short <= 0 { return .cover }
        if short >= 200 && long >= 320 { return .cover }
        if short >= 72 { return .panel }
        return .control
    }
}

@_cdecl("encoreGlassBacking17")
public func encoreGlassBacking17(_ width: Double, _ height: Double) -> Int32 {
    EncoreGlassBacking.resolve(CGSize(width: width, height: height)).rawValue
}

// Keep this separate from the animated highlights and matched geometry.
// The backing exists from the first layout until the app removes the effect.
struct EncoreGlassBase<S: Shape>: View {
    let shape: S
    var container = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let base = Color(white: scheme == .dark ? 0.16 : 0.96)
        GeometryReader { proxy in
            switch EncoreGlassBacking.resolve(proxy.size) {
            case .cover:
                base.ignoresSafeArea().transition(.identity)
            case .panel:
                shape.fill(base)
                    .shadow(color: .black.opacity(0.18), radius: 9, y: 4)
                    .transition(.identity)
            case .control:
                // A one-row menu may have no glass children of its own.
                if container {
                    shape.fill(.thinMaterial)
                }
            }
        }
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// The specular wash, inner crescent, caustic bounce and dual rim keep the
// contour legible over any backdrop. Only the decoration moves when pressed.
struct EncoreGlassSurface<S: Shape>: View {
    let shape: S
    let clear: Bool
    let tint: Color?
    let pressed: Bool
    let prominent: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated init(shape: S, clear: Bool, tint: Color?, pressed: Bool = false, prominent: Bool = false) {
        self.shape = shape
        self.clear = clear
        self.tint = tint
        self.pressed = pressed
        self.prominent = prominent
    }

    var body: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let base = Color(white: dark ? 0.16 : 0.96)
        let edge = dark ? Color.white : Color.black
        let material: Material = clear ? .ultraThin : .thin
        let glint = Color.white.opacity(pressed ? 0.96 : (dark ? 0.64 : 0.88))
        let caustic = Color.white.opacity(pressed ? 0.56 : (dark ? 0.28 : 0.48))
        let shade = edge.opacity(high ? 0.72 : (dark ? 0.24 : 0.20))
        ZStack {
            if opaque {
                shape.fill(base)
            } else {
                shape.fill(material)
                shape.fill(base.opacity(clear ? 0.035 : (high ? 0.42 : 0.14)))
            }
            if prominent {
                shape.fill(.tint.opacity(opaque ? 1 : 0.90))
            } else if let tint {
                shape.fill(tint.opacity(clear ? 0.15 : 0.25))
            }
            // Overhead specular sheen tapering into a subtle bottom caustic bounce.
            shape.fill(LinearGradient(
                stops: [
                    .init(color: .white.opacity(pressed ? 0.42 : (clear ? 0.14 : 0.24)), location: 0.0),
                    .init(color: .white.opacity(pressed ? 0.14 : (clear ? 0.02 : 0.05)), location: 0.36),
                    .init(color: .black.opacity(dark ? 0.10 : 0.04), location: 0.74),
                    .init(color: .white.opacity(pressed ? 0.22 : (dark ? 0.10 : 0.16)), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom))
            // Keep shadows off the material itself so it can sample the backdrop.
            shape.stroke(LinearGradient(
                colors: [glint, shade, caustic, shade],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: high ? 3 : 2)
                .clipShape(shape)
                .shadow(color: .black.opacity(dark ? 0.34 : 0.18), radius: 2.5, y: 1)
            shape.stroke(
                LinearGradient(
                    colors: [.white.opacity(pressed ? 0.65 : (dark ? 0.26 : 0.55)), .clear, caustic.opacity(0.65)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1.5)
                .clipShape(shape)
        }
        .scaleEffect(pressed && !reduceMotion ? 1.035 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.70), value: pressed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// Per-edge scroll edge effect state (0 = none/automatic, 1 = hard, 2 = soft).
// Kept in GlassSurface17.swift so macOS CheckLocal17 can verify rendered pixels.
struct EncoreScrollEdgeConfig: Equatable {
    var top: UInt8 = 0
    var bottom: UInt8 = 0
    var leading: UInt8 = 0
    var trailing: UInt8 = 0
    var hidden: Edge.Set = []

    func active(_ edge: Edge) -> UInt8 {
        if hidden.contains(Edge.Set(edge)) { return 0 }
        switch edge {
        case .top: return top
        case .bottom: return bottom
        case .leading: return leading
        case .trailing: return trailing
        }
    }

    mutating func set(_ kind: UInt8, for edges: Edge.Set) {
        if edges.contains(.top) { top = kind }
        if edges.contains(.bottom) { bottom = kind }
        if edges.contains(.leading) { leading = kind }
        if edges.contains(.trailing) { trailing = kind }
    }
}

enum EncoreScrollEdgeKey: EnvironmentKey {
    static let defaultValue = EncoreScrollEdgeConfig()
}

extension EnvironmentValues {
    var encoreScrollEdge: EncoreScrollEdgeConfig {
        get { self[EncoreScrollEdgeKey.self] }
        set { self[EncoreScrollEdgeKey.self] = newValue }
    }
}

struct EncoreScrollEdgeOverlay: View {
    let config: EncoreScrollEdgeConfig
    @Environment(\.colorScheme) private var scheme

    private func edgeBand(_ kind: UInt8, vertical: Bool, start: UnitPoint, end: UnitPoint) -> some View {
        let dark = scheme == .dark
        let base = Color(white: dark ? 0.08 : 0.98)
        let hairline = (dark ? Color.white : Color.black).opacity(dark ? 0.22 : 0.14)
        return Group {
            if kind == 2 {
                LinearGradient(
                    stops: [
                        .init(color: base.opacity(dark ? 0.78 : 0.84), location: 0.0),
                        .init(color: base.opacity(dark ? 0.34 : 0.38), location: 0.45),
                        .init(color: base.opacity(0.0), location: 1.0),
                    ],
                    startPoint: start, endPoint: end)
                    .frame(width: vertical ? nil : 14, height: vertical ? 20 : nil)
            } else if kind == 1 {
                ZStack(alignment: start == .top ? .top : (start == .bottom ? .bottom : (start == .leading ? .leading : .trailing))) {
                    LinearGradient(colors: [base.opacity(0.45), .clear], startPoint: start, endPoint: end)
                        .frame(width: vertical ? nil : 4, height: vertical ? 4 : nil)
                    Rectangle().fill(hairline)
                        .frame(width: vertical ? nil : 0.5, height: vertical ? 0.5 : nil)
                }
            }
        }
    }

    var body: some View {
        let topKind = config.active(.top)
        let bottomKind = config.active(.bottom)
        let leadingKind = config.active(.leading)
        let trailingKind = config.active(.trailing)
        ZStack {
            if topKind != 0 {
                VStack(spacing: 0) {
                    edgeBand(topKind, vertical: true, start: .top, end: .bottom)
                    Spacer(minLength: 0)
                }
            }
            if bottomKind != 0 {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    edgeBand(bottomKind, vertical: true, start: .bottom, end: .top)
                }
            }
            if leadingKind != 0 {
                HStack(spacing: 0) {
                    edgeBand(leadingKind, vertical: false, start: .leading, end: .trailing)
                    Spacer(minLength: 0)
                }
            }
            if trailingKind != 0 {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    edgeBand(trailingKind, vertical: false, start: .trailing, end: .leading)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct EncoreScrollEdgeStyleModifier: ViewModifier {
    let kind: UInt8
    let edges: Edge.Set
    @Environment(\.encoreScrollEdge) private var current

    func body(content: Content) -> some View {
        var next = current
        next.set(kind, for: edges)
        let active = next.active(.top) != 0 || next.active(.bottom) != 0
            || next.active(.leading) != 0 || next.active(.trailing) != 0
        return content
            .environment(\.encoreScrollEdge, next)
            .overlay {
                if active { EncoreScrollEdgeOverlay(config: next) }
            }
    }
}

struct EncoreScrollEdgeHideModifier: ViewModifier {
    let hidden: Bool
    let edges: Edge.Set
    @Environment(\.encoreScrollEdge) private var current

    func body(content: Content) -> some View {
        var next = current
        if hidden {
            next.hidden.formUnion(edges)
        } else {
            next.hidden.subtract(edges)
        }
        return content.environment(\.encoreScrollEdge, next)
    }
}

// EmptyView is removed by the toolbar builder. A clear, fixed-size view
// retains a real gap without adding a button or an accessibility target.
struct EncoreToolbarGap: View {
    let fixed: Bool
    var body: some View {
        Group {
            if fixed {
                Color.clear.frame(width: 10, height: 1).fixedSize()
            } else {
                Spacer(minLength: 8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
