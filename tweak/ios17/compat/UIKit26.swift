// Graceful iOS 26 UIKit corner configuration fallbacks for iOS 17.0 (module-abi-name: UIKit).
// Maps UICornerRadius / UICornerConfiguration onto CALayer cornerRadius & maskedCorners.
import ObjectiveC
import UIKit

public struct UICornerRadius: Hashable, Sendable {
    fileprivate var value: Double
    fileprivate var isConcentric: Bool

    private init(_ value: Double, concentric: Bool = false) {
        self.value = value
        self.isConcentric = concentric
    }

    public static func fixed(_ radius: Double) -> UICornerRadius {
        UICornerRadius(radius)
    }

    public static func containerConcentric(minimum: Double? = nil) -> UICornerRadius {
        UICornerRadius(minimum ?? 12.0, concentric: true)
    }

    public static var containerConcentric: UICornerRadius {
        UICornerRadius(12.0, concentric: true)
    }
}

public struct UICornerConfiguration: Hashable, Sendable {
    fileprivate var topLeft: UICornerRadius?
    fileprivate var topRight: UICornerRadius?
    fileprivate var bottomLeft: UICornerRadius?
    fileprivate var bottomRight: UICornerRadius?
    fileprivate var isCapsule: Bool
    fileprivate var maxCapsuleRadius: Double?

    private init(
        topLeft: UICornerRadius? = nil,
        topRight: UICornerRadius? = nil,
        bottomLeft: UICornerRadius? = nil,
        bottomRight: UICornerRadius? = nil,
        isCapsule: Bool = false,
        maxCapsuleRadius: Double? = nil
    ) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
        self.isCapsule = isCapsule
        self.maxCapsuleRadius = maxCapsuleRadius
    }

    public static func corners(radius: UICornerRadius) -> UICornerConfiguration {
        UICornerConfiguration(topLeft: radius, topRight: radius, bottomLeft: radius, bottomRight: radius)
    }

    public static func corners(
        topLeftRadius: UICornerRadius? = nil,
        topRightRadius: UICornerRadius? = nil,
        bottomLeftRadius: UICornerRadius? = nil,
        bottomRightRadius: UICornerRadius? = nil
    ) -> UICornerConfiguration {
        UICornerConfiguration(
            topLeft: topLeftRadius,
            topRight: topRightRadius,
            bottomLeft: bottomLeftRadius,
            bottomRight: bottomRightRadius
        )
    }

    public static func uniformCorners(radius: UICornerRadius) -> UICornerConfiguration {
        corners(radius: radius)
    }

    public static func capsule(maximumRadius: Double? = nil) -> UICornerConfiguration {
        UICornerConfiguration(isCapsule: true, maxCapsuleRadius: maximumRadius)
    }

    public static func uniformTopRadius(_ topRadius: UICornerRadius?, bottomRadius: UICornerRadius?) -> UICornerConfiguration {
        UICornerConfiguration(topLeft: topRadius, topRight: topRadius, bottomLeft: bottomRadius, bottomRight: bottomRadius)
    }

    public static func uniformLeftRadius(_ leftRadius: UICornerRadius?, rightRadius: UICornerRadius?) -> UICornerConfiguration {
        UICornerConfiguration(topLeft: leftRadius, topRight: rightRadius, bottomLeft: leftRadius, bottomRight: rightRadius)
    }
}

private var cornerConfigKey: UInt8 = 0

extension UIView {
    public var cornerConfiguration: UICornerConfiguration {
        get {
            (objc_getAssociatedObject(self, &cornerConfigKey) as? UICornerConfiguration)
                ?? .corners(radius: .fixed(Double(layer.cornerRadius)))
        }
        set {
            objc_setAssociatedObject(self, &cornerConfigKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            layer.cornerCurve = .continuous
            if newValue.isCapsule {
                let half = min(bounds.width, bounds.height) * 0.5
                let r = half > 0 ? half : 18.0
                if let maxR = newValue.maxCapsuleRadius {
                    layer.cornerRadius = CGFloat(min(Double(r), maxR))
                } else {
                    layer.cornerRadius = r
                }
                layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                return
            }
            var mask: CACornerMask = []
            var maxVal: Double = 0
            if let tl = newValue.topLeft, tl.value > 0 { mask.insert(.layerMinXMinYCorner); maxVal = max(maxVal, tl.value) }
            if let tr = newValue.topRight, tr.value > 0 { mask.insert(.layerMaxXMinYCorner); maxVal = max(maxVal, tr.value) }
            if let bl = newValue.bottomLeft, bl.value > 0 { mask.insert(.layerMinXMaxYCorner); maxVal = max(maxVal, bl.value) }
            if let br = newValue.bottomRight, br.value > 0 { mask.insert(.layerMaxXMaxYCorner); maxVal = max(maxVal, br.value) }
            layer.cornerRadius = CGFloat(maxVal)
            if !mask.isEmpty {
                layer.maskedCorners = mask
            }
        }
    }
}

// Older text views expose a single UTF-16 selection. Avoid applying stale
// ranges past the end of the document after an edit.
extension UITextView {
    public var selectedRanges: [NSRange] {
        get {
            let current = selectedRange
            return current.location == NSNotFound ? [] : [current]
        }
        set {
            guard let first = newValue.first, first.location != NSNotFound else {
                if selectedTextRange != nil { selectedTextRange = nil }
                return
            }
            let count = textStorage.length
            let start = min(max(0, first.location), count)
            let next = NSRange(location: start, length: min(max(0, first.length), count - start))
            // A redundant assignment can re-enter the editor's selection delegate
            // while it is handing off to a different document.
            if selectedRange != next { selectedRange = next }
        }
    }
}

// UIButton.Configuration is a value type without storage for this field
// on iOS 17. Keep its image, title and actions intact. UIKit changes the
// image immediately, so there is no pending animation to report.
extension UIButton.Configuration {
    // An extension in a separate module gets an extra module qualifier
    // for this nested UIKit type. Pin both accessors to the SDK spelling.
    public var encoreSymbolContentTransition: UISymbolContentTransition? {
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvg") get { nil }
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvs") set {}
    }
}
