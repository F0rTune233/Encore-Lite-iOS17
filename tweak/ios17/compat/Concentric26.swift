// iOS 26's .rect(corners:) and ConcentricRectangle are also used as
// generic glass shapes. Keep their concrete types and Shape witnesses.
// iOS 17 has no container shape environment. Estimate the concentric
// radius from the proposed size and honor the caller's explicit minimum.
import SwiftUI

extension Edge {
    public enum Corner: Hashable, CaseIterable, Sendable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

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
}
