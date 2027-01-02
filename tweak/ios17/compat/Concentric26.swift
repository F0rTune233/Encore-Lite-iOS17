// iOS 26's .rect(corners:) and ConcentricRectangle are also used as
// generic glass shapes. Keep their concrete types and Shape witnesses.
// The 17.0 containerShape modifier supports insettable shapes. Only the
// newer concentric corner calculation needs a size-based approximation.
import SwiftUI

extension Edge {
    public enum Corner: Hashable, CaseIterable, Sendable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        public struct Set: OptionSet, Hashable, Sendable, CustomDebugStringConvertible {
            public let rawValue: Int8
            public init(rawValue: Int8) { self.rawValue = rawValue }
            public init(_ corner: Edge.EncoreCorners26::Corner) {
                switch corner {
                case .topLeading: self = .topLeading
                case .topTrailing: self = .topTrailing
                case .bottomLeading: self = .bottomLeading
                case .bottomTrailing: self = .bottomTrailing
                }
            }
            public static var topLeading: Self { Self(rawValue: 1 << 0) }
            public static var topTrailing: Self { Self(rawValue: 1 << 1) }
            public static var bottomLeading: Self { Self(rawValue: 1 << 2) }
            public static var bottomTrailing: Self { Self(rawValue: 1 << 3) }
            public static var top: Self { [.topLeading, .topTrailing] }
            public static var bottom: Self { [.bottomLeading, .bottomTrailing] }
            public static var leading: Self { [.topLeading, .bottomLeading] }
            public static var trailing: Self { [.topTrailing, .bottomTrailing] }
            public static var all: Self { [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing] }
            public static var none: Self { Self(rawValue: 0) }

            public func contains(_ corner: Edge.EncoreCorners26::Corner) -> Bool {
                contains(Self(corner))
            }

            public var debugDescription: String {
                var names: [String] = []
                if contains(.topLeading) { names.append("topLeading") }
                if contains(.topTrailing) { names.append("topTrailing") }
                if contains(.bottomLeading) { names.append("bottomLeading") }
                if contains(.bottomTrailing) { names.append("bottomTrailing") }
                return "[\(names.joined(separator: ", "))]"
            }
        }

        public struct Style: Hashable, Sendable, Animatable,
                             ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
            fileprivate var radius: CGFloat
            fileprivate let followsContainer: Bool

            private init(_ radius: CGFloat, dynamic: Bool) {
                self.radius = radius.isFinite ? max(0, radius) : 0
                self.followsContainer = dynamic
            }

            public init(integerLiteral value: Int) { self.init(CGFloat(value), dynamic: false) }
            public init(floatLiteral value: Float) { self.init(CGFloat(value), dynamic: false) }
            public static func fixed(_ radius: CGFloat) -> Self { Self(radius, dynamic: false) }
            public static var concentric: Self { Self(0, dynamic: true) }
            public static func concentric(minimum: Self? = nil) -> Self {
                Self(minimum?.radius ?? 0, dynamic: true)
            }
            public var animatableData: CGFloat {
                get { radius }
                set { radius = newValue }
            }
            fileprivate func resolve(limit: CGFloat) -> CGFloat {
                let fallback = followsContainer ? min(24, limit * 0.7) : 0
                return min(limit, max(fallback, radius))
            }
        }
    }
}

public struct ConcentricRectangle: Shape, Sendable {
    public typealias CornerStyle = Edge.EncoreCorners26::Corner.Style
    private let topLeading, topTrailing, bottomLeading, bottomTrailing: CornerStyle

    nonisolated public init() {
        self.init(corners: .concentric)
    }

    // With no parent contour each corner sees the same available radius.
    nonisolated public init(corners: CornerStyle, isUniform: Bool = false) {
        self.init(topLeadingCorner: corners, topTrailingCorner: corners,
                  bottomLeadingCorner: corners, bottomTrailingCorner: corners)
    }

    nonisolated public init(topLeadingCorner: CornerStyle = .concentric,
                            topTrailingCorner: CornerStyle = .concentric,
                            bottomLeadingCorner: CornerStyle = .concentric,
                            bottomTrailingCorner: CornerStyle = .concentric) {
        topLeading = topLeadingCorner
        topTrailing = topTrailingCorner
        bottomLeading = bottomLeadingCorner
        bottomTrailing = bottomTrailingCorner
    }

    nonisolated public init(uniformTopCorners: CornerStyle, uniformBottomCorners: CornerStyle) {
        self.init(topLeadingCorner: uniformTopCorners, topTrailingCorner: uniformTopCorners,
                  bottomLeadingCorner: uniformBottomCorners, bottomTrailingCorner: uniformBottomCorners)
    }
    nonisolated public init(uniformLeadingCorners: CornerStyle, uniformTrailingCorners: CornerStyle) {
        self.init(topLeadingCorner: uniformLeadingCorners, topTrailingCorner: uniformTrailingCorners,
                  bottomLeadingCorner: uniformLeadingCorners, bottomTrailingCorner: uniformTrailingCorners)
    }
    nonisolated public init(uniformTopCorners: CornerStyle, bottomLeadingCorner: CornerStyle = .concentric,
                            bottomTrailingCorner: CornerStyle = .concentric) {
        self.init(topLeadingCorner: uniformTopCorners, topTrailingCorner: uniformTopCorners,
                  bottomLeadingCorner: bottomLeadingCorner, bottomTrailingCorner: bottomTrailingCorner)
    }
    nonisolated public init(uniformBottomCorners: CornerStyle, topLeadingCorner: CornerStyle = .concentric,
                            topTrailingCorner: CornerStyle = .concentric) {
        self.init(topLeadingCorner: topLeadingCorner, topTrailingCorner: topTrailingCorner,
                  bottomLeadingCorner: uniformBottomCorners, bottomTrailingCorner: uniformBottomCorners)
    }
    nonisolated public init(uniformLeadingCorners: CornerStyle, topTrailingCorner: CornerStyle = .concentric,
                            bottomTrailingCorner: CornerStyle = .concentric) {
        self.init(topLeadingCorner: uniformLeadingCorners, topTrailingCorner: topTrailingCorner,
                  bottomLeadingCorner: uniformLeadingCorners, bottomTrailingCorner: bottomTrailingCorner)
    }
    nonisolated public init(uniformTrailingCorners: CornerStyle, topLeadingCorner: CornerStyle = .concentric,
                            bottomLeadingCorner: CornerStyle = .concentric) {
        self.init(topLeadingCorner: topLeadingCorner, topTrailingCorner: uniformTrailingCorners,
                  bottomLeadingCorner: bottomLeadingCorner, bottomTrailingCorner: uniformTrailingCorners)
    }

    nonisolated public func path(in rect: CGRect) -> Path {
        guard !rect.isEmpty, !rect.isInfinite else { return Path() }
        let limit = min(rect.width, rect.height) / 2
        return UnevenRoundedRectangle(
            topLeadingRadius: topLeading.resolve(limit: limit),
            bottomLeadingRadius: bottomLeading.resolve(limit: limit),
            bottomTrailingRadius: bottomTrailing.resolve(limit: limit),
            topTrailingRadius: topTrailing.resolve(limit: limit),
            style: .continuous
        ).path(in: rect)
    }
}

extension Shape where Self == ConcentricRectangle {
    public static func rect(corners: ConcentricRectangle.CornerStyle, isUniform: Bool = false) -> Self {
        Self(corners: corners, isUniform: isUniform)
    }

    public static func rect(
        topLeadingCorner: ConcentricRectangle.CornerStyle = .concentric,
        topTrailingCorner: ConcentricRectangle.CornerStyle = .concentric,
        bottomLeadingCorner: ConcentricRectangle.CornerStyle = .concentric,
        bottomTrailingCorner: ConcentricRectangle.CornerStyle = .concentric
    ) -> Self {
        Self(topLeadingCorner: topLeadingCorner, topTrailingCorner: topTrailingCorner,
             bottomLeadingCorner: bottomLeadingCorner, bottomTrailingCorner: bottomTrailingCorner)
    }

    public static func rect(
        uniformTopCorners: ConcentricRectangle.CornerStyle,
        uniformBottomCorners: ConcentricRectangle.CornerStyle
    ) -> Self {
        Self(uniformTopCorners: uniformTopCorners, uniformBottomCorners: uniformBottomCorners)
    }

    public static func rect(
        uniformLeadingCorners: ConcentricRectangle.CornerStyle,
        uniformTrailingCorners: ConcentricRectangle.CornerStyle
    ) -> Self {
        Self(uniformLeadingCorners: uniformLeadingCorners, uniformTrailingCorners: uniformTrailingCorners)
    }

    public static func rect(
        uniformTopCorners: ConcentricRectangle.CornerStyle,
        bottomLeadingCorner: ConcentricRectangle.CornerStyle = .concentric,
        bottomTrailingCorner: ConcentricRectangle.CornerStyle = .concentric
    ) -> Self {
        Self(uniformTopCorners: uniformTopCorners, bottomLeadingCorner: bottomLeadingCorner,
             bottomTrailingCorner: bottomTrailingCorner)
    }

    public static func rect(
        uniformBottomCorners: ConcentricRectangle.CornerStyle,
        topLeadingCorner: ConcentricRectangle.CornerStyle = .concentric,
        topTrailingCorner: ConcentricRectangle.CornerStyle = .concentric
    ) -> Self {
        Self(uniformBottomCorners: uniformBottomCorners, topLeadingCorner: topLeadingCorner,
             topTrailingCorner: topTrailingCorner)
    }

    public static func rect(
        uniformLeadingCorners: ConcentricRectangle.CornerStyle,
        topTrailingCorner: ConcentricRectangle.CornerStyle = .concentric,
        bottomTrailingCorner: ConcentricRectangle.CornerStyle = .concentric
    ) -> Self {
        Self(uniformLeadingCorners: uniformLeadingCorners, topTrailingCorner: topTrailingCorner,
             bottomTrailingCorner: bottomTrailingCorner)
    }

    public static func rect(
        uniformTrailingCorners: ConcentricRectangle.CornerStyle,
        topLeadingCorner: ConcentricRectangle.CornerStyle = .concentric,
        bottomLeadingCorner: ConcentricRectangle.CornerStyle = .concentric
    ) -> Self {
        Self(uniformTrailingCorners: uniformTrailingCorners, topLeadingCorner: topLeadingCorner,
             bottomLeadingCorner: bottomLeadingCorner)
    }
}

extension RectangleCornerRadii {
    public subscript(corner: Edge.EncoreCorners26::Corner) -> CGFloat {
        get {
            switch corner {
            case .topLeading: return topLeading
            case .topTrailing: return topTrailing
            case .bottomLeading: return bottomLeading
            case .bottomTrailing: return bottomTrailing
            }
        }
        set {
            switch corner {
            case .topLeading: topLeading = newValue
            case .topTrailing: topTrailing = newValue
            case .bottomLeading: bottomLeading = newValue
            case .bottomTrailing: bottomTrailing = newValue
            }
        }
    }
}

// iOS 26 inlines the modifier construction at the call site. Both the
// rounded shape and its modifier need concrete protocol conformances.
public protocol RoundedRectangularShape: InsettableShape {
    typealias Corners = EncoreCorners26::RoundedRectangularShapeCorners
    nonisolated func corners(in size: CGSize?) -> Corners?
}

public struct RoundedRectangularShapeCorners: Hashable, Sendable, Animatable {
    public typealias Style = Edge.EncoreCorners26::Corner.Style
    public var topLeading, bottomLeading, topTrailing, bottomTrailing: Style

    public init(topLeading: Style = 0, topTrailing: Style = 0,
                bottomLeading: Style = 0, bottomTrailing: Style = 0) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }
    public init(all: Style) {
        self.init(topLeading: all, topTrailing: all, bottomLeading: all, bottomTrailing: all)
    }
    public static func fixed(_ radius: CGFloat) -> Self { Self(all: .fixed(radius)) }
    public static var concentric: Self { Self(all: .concentric) }
    public static func concentric(minimum: Style? = nil) -> Self { Self(all: .concentric(minimum: minimum)) }
    public subscript(corner: Edge.EncoreCorners26::Corner) -> Style {
        switch corner {
        case .topLeading: return topLeading
        case .topTrailing: return topTrailing
        case .bottomLeading: return bottomLeading
        case .bottomTrailing: return bottomTrailing
        }
    }

    public struct AnimatableData: VectorArithmetic, Sendable {
        fileprivate var radii: SIMD4<Double>
        public static var zero: Self { Self(radii: .zero) }
        public static func + (lhs: Self, rhs: Self) -> Self { Self(radii: lhs.radii + rhs.radii) }
        public static func - (lhs: Self, rhs: Self) -> Self { Self(radii: lhs.radii - rhs.radii) }
        public mutating func scale(by rhs: Double) { radii *= rhs }
        public var magnitudeSquared: Double { (radii * radii).sum() }
    }

    public var animatableData: AnimatableData {
        get {
            AnimatableData(radii: SIMD4(Double(topLeading.radius), Double(topTrailing.radius),
                                       Double(bottomLeading.radius), Double(bottomTrailing.radius)))
        }
        set {
            let r = newValue.radii
            topLeading.animatableData = CGFloat(r[0])
            topTrailing.animatableData = CGFloat(r[1])
            bottomLeading.animatableData = CGFloat(r[2])
            bottomTrailing.animatableData = CGFloat(r[3])
        }
    }
}

private typealias ItemCorners17 = EncoreCorners26::RoundedRectangularShapeCorners
private func roundEnds17(_ size: CGSize?) -> ItemCorners17? {
    guard let size, size.width.isFinite, size.height.isFinite else { return nil }
    return .fixed(min(size.width, size.height) / 2)
}
extension Rectangle: EncoreCorners26::RoundedRectangularShape {
    nonisolated public func corners(in size: CGSize?) -> EncoreCorners26::RoundedRectangularShapeCorners? {
        .fixed(0)
    }
}
extension RoundedRectangle: EncoreCorners26::RoundedRectangularShape {
    nonisolated public func corners(in size: CGSize?) -> EncoreCorners26::RoundedRectangularShapeCorners? {
        let radius = min(cornerSize.width, cornerSize.height)
        guard let size else { return .fixed(radius) }
        return .fixed(min(radius, min(size.width, size.height) / 2))
    }
}
extension UnevenRoundedRectangle: EncoreCorners26::RoundedRectangularShape {
    nonisolated public func corners(in size: CGSize?) -> EncoreCorners26::RoundedRectangularShapeCorners? {
        .init(topLeading: .fixed(cornerRadii.topLeading), topTrailing: .fixed(cornerRadii.topTrailing),
              bottomLeading: .fixed(cornerRadii.bottomLeading), bottomTrailing: .fixed(cornerRadii.bottomTrailing))
    }
}
extension Circle: EncoreCorners26::RoundedRectangularShape {
    nonisolated public func corners(in size: CGSize?) -> EncoreCorners26::RoundedRectangularShapeCorners? {
        roundEnds17(size)
    }
}
extension Capsule: EncoreCorners26::RoundedRectangularShape {
    nonisolated public func corners(in size: CGSize?) -> EncoreCorners26::RoundedRectangularShapeCorners? {
        roundEnds17(size)
    }
}

// Project the stored native modifier through a key path. The graph keeps
// SwiftUI's normal container geometry for animated and nested content.
nonisolated public struct _ContainerRoundedRectangularShapeModifier<Shape: EncoreCorners26::RoundedRectangularShape>: ViewModifier {
    public typealias Body = Never
    private var native: _ContainerShapeModifier<Shape>
    public var shape: Shape {
        get { native.shape }
        set { native.shape = newValue }
    }
    public init(shape: Shape) { native = _ContainerShapeModifier(shape: shape) }

    public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                                 body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
        _ContainerShapeModifier<Shape>._makeView(modifier: modifier[\.native], inputs: inputs, body: body)
    }
    public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                     body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs {
        _ContainerShapeModifier<Shape>._makeViewList(modifier: modifier[\.native], inputs: inputs, body: body)
    }
}
