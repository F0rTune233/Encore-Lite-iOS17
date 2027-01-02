// Graceful iOS 26 UIKit corner configuration fallbacks for iOS 17.0 (module-abi-name: UIKit).
// Maps UICornerRadius / UICornerConfiguration onto CALayer cornerRadius & maskedCorners.
import ObjectiveC
import UIKit

public struct UICornerRadius: Hashable, Sendable, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    fileprivate var value: Double
    fileprivate var isConcentric: Bool

    private init(_ value: Double, concentric: Bool = false) {
        self.value = value.isFinite ? max(0, value) : 0
        self.isConcentric = concentric
    }

    public static func fixed(_ radius: Double) -> UICornerRadius {
        UICornerRadius(radius)
    }

    public init(integerLiteral value: Int) { self.init(Double(value)) }
    public init(floatLiteral value: Double) { self.init(value) }

    public static func containerConcentric(minimum: CGFloat? = nil) -> Self {
        Self(Double(minimum ?? 0), concentric: true)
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

    public static func uniformEdges(topRadius: UICornerRadius, bottomRadius: UICornerRadius) -> Self {
        Self(topLeft: topRadius, topRight: topRadius, bottomLeft: bottomRadius, bottomRight: bottomRadius)
    }

    public static func uniformEdges(leftRadius: UICornerRadius, rightRadius: UICornerRadius) -> Self {
        Self(topLeft: leftRadius, topRight: rightRadius, bottomLeft: leftRadius, bottomRight: rightRadius)
    }

    public static func uniformTopRadius(_ radius: UICornerRadius, bottomLeftRadius: UICornerRadius? = nil,
                                        bottomRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: radius, topRight: radius, bottomLeft: bottomLeftRadius, bottomRight: bottomRightRadius)
    }

    public static func uniformBottomRadius(_ radius: UICornerRadius, topLeftRadius: UICornerRadius? = nil,
                                           topRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: topLeftRadius, topRight: topRightRadius, bottomLeft: radius, bottomRight: radius)
    }

    public static func uniformLeftRadius(_ radius: UICornerRadius, topRightRadius: UICornerRadius? = nil,
                                         bottomRightRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: radius, topRight: topRightRadius, bottomLeft: radius, bottomRight: bottomRightRadius)
    }

    public static func uniformRightRadius(_ radius: UICornerRadius, topLeftRadius: UICornerRadius? = nil,
                                          bottomLeftRadius: UICornerRadius? = nil) -> Self {
        Self(topLeft: topLeftRadius, topRight: radius, bottomLeft: bottomLeftRadius, bottomRight: radius)
    }
    fileprivate var hasConcentric: Bool {
        [topLeft, topRight, bottomLeft, bottomRight].contains { $0?.isConcentric == true }
    }
    fileprivate var needsDynamicLayout: Bool { isCapsule || hasConcentric }
}

private var cornerConfigKey: UInt8 = 0

@_silgen_name("encoreTrackCornerView17")
private func encoreTrackCornerView17(_ view: UnsafeRawPointer, _ dynamic: Bool)

@_silgen_name("encoreNudgeGlassRim17")
private func encoreNudgeGlassRim17(_ view: UnsafeRawPointer)

extension UIView {
    fileprivate func encoreApplyCornerConfiguration(_ newValue: UICornerConfiguration) {
        if layer.cornerCurve != .continuous { layer.cornerCurve = .continuous }
        if newValue.isCapsule {
            let half = min(bounds.width, bounds.height) * 0.5
            let raw = half > 0 ? half : 18.0
            let radius: CGFloat
            if let maxR = newValue.maxCapsuleRadius {
                radius = CGFloat(max(0, min(Double(raw), maxR)))
            } else {
                radius = raw
            }
            let all: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            var changed = false
            if layer.cornerRadius != radius { layer.cornerRadius = radius; changed = true }
            if layer.maskedCorners != all { layer.maskedCorners = all; changed = true }
            if self is UIVisualEffectView && radius > 0 && !clipsToBounds { clipsToBounds = true }
            if changed { encoreNudgeGlassRim17(Unmanaged.passUnretained(self).toOpaque()) }
            return
        }
        // CALayer supports a corner mask but only one radius. Walk up to 3
        // ancestors to skip transparent contentView wrappers and read the
        // real outer card radius for containerConcentric corners.
        var mask: CACornerMask = []
        var largest: CGFloat = 0
        var inherited: CGFloat = 0
        var ancestor: UIView? = superview
        var relFrame = frame
        var outerBounds = superview?.bounds ?? frame
        for _ in 0..<3 {
            guard let parent = ancestor else { break }
            if parent.layer.cornerRadius > 0 {
                inherited = parent.layer.cornerRadius
                outerBounds = parent.bounds
                relFrame = convert(bounds, to: parent)
                break
            }
            ancestor = parent.superview
        }
        let left = relFrame.minX - outerBounds.minX, right = outerBounds.maxX - relFrame.maxX
        let top = relFrame.minY - outerBounds.minY, bottom = outerBounds.maxY - relFrame.maxY
        func apply(_ corner: UICornerRadius?, _ bit: CACornerMask, _ inset: CGFloat) {
            guard let corner else { return }
            var radius = CGFloat(corner.value)
            if corner.isConcentric {
                radius = max(radius, inherited > 0 ? max(0, inherited - max(0, inset)) : 12)
            }
            if radius > 0 {
                mask.insert(bit)
                largest = max(largest, radius)
            }
        }
        apply(newValue.topLeft, .layerMinXMinYCorner, min(top, left))
        apply(newValue.topRight, .layerMaxXMinYCorner, min(top, right))
        apply(newValue.bottomLeft, .layerMinXMaxYCorner, min(bottom, left))
        apply(newValue.bottomRight, .layerMaxXMaxYCorner, min(bottom, right))
        var changed = false
        if layer.cornerRadius != largest { layer.cornerRadius = largest; changed = true }
        if layer.maskedCorners != mask { layer.maskedCorners = mask; changed = true }
        if self is UIVisualEffectView && largest > 0 && !clipsToBounds { clipsToBounds = true }
        if changed { encoreNudgeGlassRim17(Unmanaged.passUnretained(self).toOpaque()) }
    }

    public var cornerConfiguration: UICornerConfiguration {
        get {
            (objc_getAssociatedObject(self, &cornerConfigKey) as? UICornerConfiguration)
                ?? .corners(radius: .fixed(Double(layer.cornerRadius)))
        }
        set {
            objc_setAssociatedObject(self, &cornerConfigKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            encoreTrackCornerView17(Unmanaged.passUnretained(self).toOpaque(), newValue.needsDynamicLayout)
            encoreApplyCornerConfiguration(newValue)
        }
    }
}

@_cdecl("encoreReapplyCornerConfiguration17")
public func encoreReapplyCornerConfiguration17(_ view: UIView) {
    guard let config = objc_getAssociatedObject(view, &cornerConfigKey) as? UICornerConfiguration else { return }
    view.encoreApplyCornerConfiguration(config)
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

@_silgen_name("encoreButtonGlassEffect17")
private func encoreButtonGlassEffect17(_ clear: Bool, _ prominent: Bool) -> UnsafeMutableRawPointer

@_silgen_name("encoreCopyTransitionEffect17")
private func copyTransitionEffect(_ effect: UnsafeMutableRawPointer, _ transition: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
@_silgen_name("encoreCopyButtonTransition17")
private func copyButtonTransition(_ effect: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

// A glass configuration carries its transition in a copied background effect.
// Plain configurations keep the original system image replacement behavior.
extension UIButton.Configuration {
    // Construct glass button configurations through the public iOS 17 Swift
    // API backed by UIGlassEffect so UIButton's internal UIVisualEffectView
    // automatically receives EncoreGlassRim17's specular sheen and gradient rim.
    private static func encoreGlassConfiguration(
        _ base: UIButton.Configuration, clear: Bool, prominent: Bool
    ) -> UIButton.Configuration {
        var config = base
        config.cornerStyle = .capsule
        var background = config.background
        background.visualEffect = Unmanaged<UIVisualEffect>.fromOpaque(
            encoreButtonGlassEffect17(clear, prominent)
        ).takeRetainedValue()
        if !prominent {
            background.backgroundColor = .clear
        } else {
            background.backgroundColorTransformer = UIConfigurationColorTransformer { color in
                UIAccessibility.isReduceTransparencyEnabled ? color : color.withAlphaComponent(0.84)
            }
        }
        background.strokeWidth = 0
        background.strokeColor = nil
        config.background = background
        return config
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ")
    public static func encoreGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.gray(), clear: false, prominent: false)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ")
    public static func encoreProminentGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.filled(), clear: false, prominent: true)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ")
    public static func encoreClearGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.plain(), clear: true, prominent: false)
    }

    @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ")
    public static func encoreProminentClearGlass() -> UIButton.Configuration {
        encoreGlassConfiguration(.tinted(), clear: true, prominent: true)
    }

    // An extension in a separate module gets an extra module qualifier
    // for this nested UIKit type. Pin both accessors to the SDK spelling.
    public var encoreSymbolContentTransition: UISymbolContentTransition? {
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvg") get {
            guard let effect = background.visualEffect else { return nil }
            return withExtendedLifetime(effect) {
                guard let value = copyButtonTransition(Unmanaged.passUnretained(effect).toOpaque()) else { return nil }
                return Unmanaged<UISymbolContentTransition>.fromOpaque(value).takeRetainedValue()
            }
        }
        @_silgen_name("$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvs") set {
            var updated = background
            guard let effect = updated.visualEffect else { return }
            let result = withExtendedLifetime((effect, newValue)) {
                copyTransitionEffect(Unmanaged.passUnretained(effect).toOpaque(),
                                     newValue.map { Unmanaged.passUnretained($0).toOpaque() })
            }
            guard let result else { return }
            updated.visualEffect = Unmanaged<UIVisualEffect>.fromOpaque(result).takeRetainedValue()
            background = updated
        }
    }
}

// MARK: - UINavigationItem Swift AttributedString properties

private func encoreGetAttributedString(_ item: UINavigationItem, _ name: String) -> AttributedString? {
    let sel = NSSelectorFromString(name)
    guard item.responds(to: sel),
          let ns = item.perform(sel)?.takeUnretainedValue() as? NSAttributedString else {
        return nil
    }
    if let converted = try? AttributedString(ns, including: \.uiKit) {
        return converted
    }
    return AttributedString(ns)
}

private func encoreSetAttributedString(_ item: UINavigationItem, _ name: String, _ value: AttributedString?) {
    let ns = value.map { NSAttributedString($0) }
    let sel = NSSelectorFromString(name)
    guard let method = class_getInstanceMethod(type(of: item), sel) else { return }
    typealias Setter = @convention(c) (AnyObject, Selector, NSAttributedString?) -> Void
    unsafeBitCast(method_getImplementation(method), to: Setter.self)(item, sel, ns)
}

extension UINavigationItem {
    public var attributedTitle: AttributedString? {
        get { encoreGetAttributedString(self, "attributedTitle") }
        set {
            encoreSetAttributedString(self, "setAttributedTitle:", newValue)
            if let text = newValue.map({ String($0.characters) }) {
                title = text
            }
        }
    }

    public var attributedSubtitle: AttributedString? {
        get { encoreGetAttributedString(self, "attributedSubtitle") }
        set { encoreSetAttributedString(self, "setAttributedSubtitle:", newValue) }
    }

    public var largeAttributedSubtitle: AttributedString? {
        get { encoreGetAttributedString(self, "largeAttributedSubtitle") }
        set { encoreSetAttributedString(self, "setLargeAttributedSubtitle:", newValue) }
    }
}

// MARK: - UISlider.TrackConfiguration

private var sliderTrackConfigKey: UInt8 = 0

extension UISlider {
    public struct TrackConfiguration: Hashable, Sendable {
        public struct Tick: Hashable, @unchecked Sendable {
            public var position: Float
            public var title: String?
            public var image: UIImage?

            public init(position: Float, title: String? = nil, image: UIImage? = nil) {
                self.position = position
                self.title = title
                self.image = image
            }

            public static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.position == rhs.position && lhs.title == rhs.title && lhs.image == rhs.image
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(position)
                hasher.combine(title)
                hasher.combine(image)
            }
        }

        public var allowsTickValuesOnly: Bool
        public var neutralValue: Float
        public var enabledRange: ClosedRange<Float>
        public var ticks: [Tick]

        public init(
            allowsTickValuesOnly: Bool = false,
            neutralValue: Float = 0,
            enabledRange: ClosedRange<Float> = 0...1,
            ticks: [Tick]
        ) {
            self.allowsTickValuesOnly = allowsTickValuesOnly
            self.neutralValue = neutralValue
            self.enabledRange = enabledRange
            self.ticks = ticks
        }

        public init(
            allowsTickValuesOnly: Bool = false,
            neutralValue: Float = 0,
            enabledRange: ClosedRange<Float> = 0...1,
            numberOfTicks: Int
        ) {
            let generated: [Tick]
            if numberOfTicks <= 0 {
                generated = []
            } else if numberOfTicks == 1 {
                generated = [Tick(position: enabledRange.lowerBound)]
            } else {
                generated = (0..<numberOfTicks).map { idx in
                    Tick(position: Float(idx) / Float(numberOfTicks - 1))
                }
            }
            self.init(
                allowsTickValuesOnly: allowsTickValuesOnly,
                neutralValue: neutralValue,
                enabledRange: enabledRange,
                ticks: generated
            )
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.allowsTickValuesOnly == rhs.allowsTickValuesOnly &&
                lhs.neutralValue == rhs.neutralValue &&
                lhs.enabledRange == rhs.enabledRange &&
                lhs.ticks == rhs.ticks
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(allowsTickValuesOnly)
            hasher.combine(neutralValue)
            hasher.combine(enabledRange)
            hasher.combine(ticks)
        }
    }

    public var trackConfiguration: UISlider.EncoreUIKit26::TrackConfiguration? {
        get {
            objc_getAssociatedObject(self, &sliderTrackConfigKey) as? UISlider.EncoreUIKit26::TrackConfiguration
        }
        set {
            objc_setAssociatedObject(self, &sliderTrackConfigKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

// MARK: - UIView.Invalidations.Properties

extension UIView.Invalidations {
    public struct Properties: UIViewInvalidating {
        public init() {}

        public func invalidate(view: UIView) {
            let sel = NSSelectorFromString("setNeedsUpdateProperties")
            if let method = class_getInstanceMethod(type(of: view), sel) {
                typealias Invalidate = @convention(c) (AnyObject, Selector) -> Void
                unsafeBitCast(method_getImplementation(method), to: Invalidate.self)(view, sel)
            } else {
                view.setNeedsLayout()
            }
        }
    }
}

extension UIViewInvalidating where Self == UIView.Invalidations.EncoreUIKit26::Properties {
    public static var properties: UIView.Invalidations.EncoreUIKit26::Properties {
        .init()
    }
}

// MARK: - UIScene.DestructionCondition

private var sceneDestructionConditionsKey: UInt8 = 0

extension UIScene {
    public struct DestructionCondition: Hashable, CustomStringConvertible, Sendable {
        private let rawName: String

        fileprivate init(_ rawName: String) {
            self.rawName = rawName
        }

        public var description: String { rawName }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.rawName == rhs.rawName
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(rawName)
        }
    }

    public var destructionConditions: Set<UIScene.EncoreUIKit26::DestructionCondition> {
        get {
            (objc_getAssociatedObject(self, &sceneDestructionConditionsKey)
                as? Set<UIScene.EncoreUIKit26::DestructionCondition>) ?? []
        }
        set {
            objc_setAssociatedObject(self, &sceneDestructionConditionsKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

// MARK: - UIMainMenuSystem & UIMenuBuilder Swift overlays

extension UIMainMenuSystem {
    public func setBuildConfiguration(
        _ configuration: UIMainMenuSystem.Configuration,
        buildHandler: ((any UIMenuBuilder) -> Void)? = nil
    ) {
        let sel = NSSelectorFromString("setBuildConfiguration:buildHandler:")
        guard let method = class_getInstanceMethod(type(of: self), sel) else { return }
        typealias Block = @convention(block) (any UIMenuBuilder) -> Void
        typealias Impl = @convention(c) (AnyObject, Selector, UIMainMenuSystem.Configuration, Block?) -> Void
        let block: Block? = buildHandler.map { handler in { builder in handler(builder) } }
        unsafeBitCast(method_getImplementation(method), to: Impl.self)(self, sel, configuration, block)
    }
}

extension UIMenuBuilder {
    public func insertElements(_ elements: [UIMenuElement], beforeCommand action: Selector, propertyList: Any? = nil) {
        let obj: AnyObject = self
        let sel = NSSelectorFromString("insertElements:beforeCommandForAction:propertyList:")
        guard let method = class_getInstanceMethod(type(of: obj), sel) else { return }
        typealias Impl = @convention(c) (AnyObject, Selector, NSArray, Selector, AnyObject?) -> Void
        unsafeBitCast(method_getImplementation(method), to: Impl.self)(obj, sel, elements as NSArray, action, propertyList.map { $0 as AnyObject })
    }

    public func insertElements(_ elements: [UIMenuElement], afterCommand action: Selector, propertyList: Any? = nil) {
        let obj: AnyObject = self
        let sel = NSSelectorFromString("insertElements:afterCommandForAction:propertyList:")
        guard let method = class_getInstanceMethod(type(of: obj), sel) else { return }
        typealias Impl = @convention(c) (AnyObject, Selector, NSArray, Selector, AnyObject?) -> Void
        unsafeBitCast(method_getImplementation(method), to: Impl.self)(obj, sel, elements as NSArray, action, propertyList.map { $0 as AnyObject })
    }

    public func replace(command action: Selector, propertyList: Any? = nil, with elements: [UIMenuElement]) {
        let obj: AnyObject = self
        let sel = NSSelectorFromString("replaceCommandForAction:propertyList:withElements:")
        guard let method = class_getInstanceMethod(type(of: obj), sel) else { return }
        typealias Impl = @convention(c) (AnyObject, Selector, Selector, AnyObject?, NSArray) -> Void
        unsafeBitCast(method_getImplementation(method), to: Impl.self)(obj, sel, action, propertyList.map { $0 as AnyObject }, elements as NSArray)
    }

    public func remove(command action: Selector, propertyList: Any? = nil) {
        let obj: AnyObject = self
        let sel = NSSelectorFromString("removeCommandForAction:propertyList:")
        guard let method = class_getInstanceMethod(type(of: obj), sel) else { return }
        typealias Impl = @convention(c) (AnyObject, Selector, Selector, AnyObject?) -> Void
        unsafeBitCast(method_getImplementation(method), to: Impl.self)(obj, sel, action, propertyList.map { $0 as AnyObject })
    }
}

// MARK: - UIView.ReservedRegion & UITraitCollection vertical bar edge traits (iOS 26.x)

extension UIView {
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
        public let margins: UIEdgeInsets
        public let isActive: Bool

        public init(frame: CGRect = .zero, margins: UIEdgeInsets = .zero, isActive: Bool = false) {
            self.frame = frame
            self.margins = margins
            self.isActive = isActive
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(frame.origin.x)
            hasher.combine(frame.origin.y)
            hasher.combine(frame.size.width)
            hasher.combine(frame.size.height)
            hasher.combine(margins.top)
            hasher.combine(margins.left)
            hasher.combine(margins.bottom)
            hasher.combine(margins.right)
            hasher.combine(isActive)
        }
    }

    public func reservedRegions(
        kind: UIView.EncoreUIKit26::ReservedRegion.Kind,
        options: UIView.EncoreUIKit26::ReservedRegion.QueryOptions = []
    ) -> [UIView.EncoreUIKit26::ReservedRegion] {
        []
    }
}

extension UITraitCollection {
    public static var systemTraitsAffectingVerticalBarEdge: [any UITraitDefinition.Type] { [] }
}
