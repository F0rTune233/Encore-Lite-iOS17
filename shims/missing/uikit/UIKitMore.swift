// More of UIKit's Swift-only API of iOS 17 and 18, written against the SDK's UIKit (UIKitSwift.swift is the part that cannot be).
import ImageIO
import UIKit

// MARK: Reading pictures

public struct UIImageReader {
    public struct Configuration: Equatable {
        public var prefersHighDynamicRange = false
        public var preparesImagesForDisplay = false
        public var preferredThumbnailSize: CGSize = .zero
        public var pixelsPerInch: Double = 0
        public init() {}
    }
    public static let `default` = UIImageReader(configuration: Configuration())
    public let configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }

    public func image(contentsOf fileURL: URL) -> UIImage? { (try? Data(contentsOf: fileURL, options: .mappedIfSafe)).flatMap(image(data:)) }
    public func image(data: Data) -> UIImage? {
        let size = configuration.preferredThumbnailSize
        var made: UIImage?
        if size.width > 0, size.height > 0, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height) * UIScreen.main.scale] as CFDictionary) {
            made = UIImage(cgImage: small, scale: UIScreen.main.scale, orientation: .up)
        } else {
            made = configuration.pixelsPerInch > 0 ? UIImage(data: data, scale: configuration.pixelsPerInch / 72) : UIImage(data: data)
        }
        return configuration.preparesImagesForDisplay ? made?.preparingForDisplay() ?? made : made
    }
    public func image(contentsOf fileURL: URL) async -> UIImage? { await Task.detached { self.image(contentsOf: fileURL) as UIImage? }.value }
    public func image(data: Data) async -> UIImage? { await Task.detached { self.image(data: data) as UIImage? }.value }
}

// MARK: List rows

extension UIListContentConfiguration {
    public static func header() -> UIListContentConfiguration { .groupedHeader() }
    public static func footer() -> UIListContentConfiguration { .groupedFooter() }
    #if ENCORE_IOS26
    public var alpha: CGFloat {
        get {
            EncoreReadList17(textProperties.color)?.opacity
                ?? EncoreReadList17(secondaryTextProperties.color)?.opacity ?? 1
        }
        set {
            guard newValue.isFinite else { return }
            let primary = EncoreListOpacity17(textProperties.color, newValue)
            let secondary = EncoreListOpacity17(secondaryTextProperties.color, newValue)
            textProperties.color = primary
            secondaryTextProperties.color = secondary
        }
    }
    #else
    /// iOS 16 draws rows opaque.
    public var alpha: CGFloat { get { 1 } set {} }
    #endif
}
extension UIListContentConfiguration.ImageProperties {
    #if ENCORE_IOS26
    public var strokeColor: UIColor? {
        get { EncoreReadList17(tintColor)?.lineColor }
        set {
            let style = EncoreReadList17(tintColor)
            tintColor = EncoreListStroke17(tintColor, style?.lineWidth ?? 0, newValue, style?.transformer)
        }
    }
    public var strokeColorTransformer: UIConfigurationColorTransformer? {
        get {
            guard let transform = EncoreReadList17(tintColor)?.transformer else { return nil }
            return UIConfigurationColorTransformer(transform)
        }
        set {
            let style = EncoreReadList17(tintColor)
            tintColor = EncoreListStroke17(tintColor, style?.lineWidth ?? 0, style?.lineColor, newValue?.transform)
        }
    }
    public func resolvedStrokeColor(for tintColor: UIColor) -> UIColor {
        let style = EncoreReadList17(self.tintColor)
        let base = style?.lineColor ?? tintColor
        return style?.transformer?(base) ?? base
    }
    public var strokeWidth: CGFloat {
        get { EncoreReadList17(tintColor)?.lineWidth ?? 0 }
        set {
            let style = EncoreReadList17(tintColor)
            tintColor = EncoreListStroke17(tintColor, newValue, style?.lineColor, style?.transformer)
        }
    }
    #else
    // Nothing on iOS 16 draws an outline around a row's picture.
    public var strokeColor: UIColor? { get { nil } set {} }
    public var strokeColorTransformer: UIConfigurationColorTransformer? { get { nil } set {} }
    public func resolvedStrokeColor(for tintColor: UIColor) -> UIColor { tintColor }
    public var strokeWidth: CGFloat { get { 0 } set {} }
    #endif
}

// MARK: Windows

public struct UISceneSessionActivationRequest: Hashable {
    public let role: UISceneSession.Role
    public let session: UISceneSession?
    public var userActivity: NSUserActivity?
    public var options: UIScene.ActivationRequestOptions?
    public init(role: UISceneSession.Role = .windowApplication, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        self.role = role
        session = nil
        self.userActivity = userActivity
        self.options = options
    }
    @MainActor public init(session: UISceneSession, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        role = session.role
        self.session = session
        self.userActivity = userActivity
        self.options = options
    }
}
extension UIApplication {
    @MainActor public func activateSceneSession(for request: UISceneSessionActivationRequest, errorHandler: ((any Error) -> Void)? = nil) {
        requestSceneSessionActivation(request.session, userActivity: request.userActivity, options: request.options, errorHandler: errorHandler)
    }
}
public protocol UIWindowScenePlacement: Hashable { func _makeBridgedPlacement() -> AnyObject? }
extension UIWindowScenePlacement { public func _makeBridgedPlacement() -> AnyObject? { nil } }
public struct UIWindowSceneStandardPlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowSceneProminentPlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowSceneReplacePlacement: UIWindowScenePlacement { public init() {} }
public struct UIWindowScenePushPlacement: UIWindowScenePlacement { public init() {} }
extension UIWindowScenePlacement where Self == UIWindowSceneStandardPlacement { public static func standard() -> Self { Self() } }
extension UIWindowScenePlacement where Self == UIWindowSceneProminentPlacement { public static func prominent() -> Self { Self() } }
private let placementKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
extension UIWindowScene.ActivationRequestOptions {
    @MainActor public var placement: (any UIWindowScenePlacement)? {
        get { objc_getAssociatedObject(self, placementKey) as? any UIWindowScenePlacement }
        set { objc_setAssociatedObject(self, placementKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

// MARK: Pictures as data

@_cdecl("UIImageHEICRepresentation") public func heic(_ image: UIImage) -> Unmanaged<NSData>? {
    guard let picture = image.cgImage ?? UIGraphicsImageRenderer(size: image.size).image(actions: { _ in image.draw(at: .zero) }).cgImage else { return nil }
    let data = NSMutableData()
    guard let target = CGImageDestinationCreateWithData(data, "public.heic" as CFString, 1, nil) else { return nil }
    let turned: [UIImage.Orientation: Int] = [.up: 1, .down: 3, .left: 8, .right: 6, .upMirrored: 2, .downMirrored: 4, .leftMirrored: 5, .rightMirrored: 7]
    CGImageDestinationAddImage(target, picture, [kCGImagePropertyOrientation: turned[image.imageOrientation] ?? 1] as CFDictionary)
    return CGImageDestinationFinalize(target) ? Unmanaged.passRetained(data).autorelease() : nil
}

// MARK: Traits

// UIKit has each of these once per kind of value; they all lead to the same storage (shims/trait-storage).
extension UITraitCollection {
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == CGFloat? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == CGFloat? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Double? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Double? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Int { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Int? { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Int? { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value == Bool { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value == Bool { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T._CustomRawValue == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: _UICustomRawRepresentableTraitDefinition>(_ trait: T.Type, value: T.Value) where T._CustomRawValue == Int { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == CGFloat { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == CGFloat { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == Double { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == Double { self.init(mutations: { $0[trait] = value }) }
    public func replacing<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) -> UITraitCollection where T.Value: RawRepresentable, T.Value.RawValue == Int { modifyingTraits { $0[trait] = value } }
    public convenience init<T: UITraitDefinition>(_ trait: T.Type, value: T.Value) where T.Value: RawRepresentable, T.Value.RawValue == Int { self.init(mutations: { $0[trait] = value }) }
}
extension UIPresentationController {
    @discardableResult @MainActor public func registerForTraitChanges(_ traits: [UITrait], action: Selector) -> any UITraitChangeRegistration {
        // It has the traits of the view it presents.
        presentedViewController.registerForTraitChanges(traits, target: self, action: action)
    }
}
extension UIWindowScene {
    @discardableResult @MainActor public func registerForTraitChanges(_ traits: [UITrait], action: Selector) -> any UITraitChangeRegistration {
        (windows.first ?? UIWindow(windowScene: self)).registerForTraitChanges(traits, target: self, action: action)
    }
}
#if !ENCORE_IOS26
extension UIMutableTraits { public var listEnvironment: UIListEnvironment { get { .unspecified } set {} } }
#endif

// MARK: Shadows of rows

/// Kept, not drawn: iOS 16's rows have none.
public struct UIShadowProperties: Hashable, @unchecked Sendable {
    public var color: UIColor = .clear
    public var opacity: CGFloat = 0
    public var radius: CGFloat = 0
    public var offset: CGSize = .zero
    public var path: UIBezierPath?
    public static func == (a: Self, b: Self) -> Bool { a.color == b.color && a.opacity == b.opacity && a.radius == b.radius && a.offset == b.offset && a.path == b.path }
    public func hash(into hasher: inout Hasher) { hasher.combine(color); hasher.combine(opacity); hasher.combine(radius); hasher.combine(offset.width); hasher.combine(offset.height); hasher.combine(path) }
}
private final class EncoreShadowBox {
    let value: EncoreUIKitMore::UIShadowProperties
    init(_ value: EncoreUIKitMore::UIShadowProperties) { self.value = value }
}

private final class EncoreShadowStorage: @unchecked Sendable {
    static let shared = EncoreShadowStorage()
    private let lock = NSLock()
    private let objectMap = NSMapTable<AnyObject, EncoreShadowBox>.weakToStrongObjects()
    private var fallbackMap: [Int: EncoreUIKitMore::UIShadowProperties] = [:]
    private var fallbackOrder: [Int] = []
    private let fallbackLimit = 256

    private func backingObject(for value: Any, depth: Int = 0) -> AnyObject? {
        for child in Mirror(reflecting: value).children {
            if type(of: child.value) is AnyClass {
                return child.value as AnyObject
            }
            if depth == 0, let nested = backingObject(for: child.value, depth: 1) {
                return nested
            }
        }
        return nil
    }

    func get(for config: UIBackgroundConfiguration) -> EncoreUIKitMore::UIShadowProperties {
        let backing = backingObject(for: config)
        lock.lock()
        defer { lock.unlock() }
        if let backing, let box = objectMap.object(forKey: backing) {
            return box.value
        }
        if backing == nil, let stored = fallbackMap[config.hashValue] {
            return stored
        }
        return .init()
    }

    func set(_ value: EncoreUIKitMore::UIShadowProperties, for config: UIBackgroundConfiguration) {
        let backing = backingObject(for: config)
        let isDefault = (value == .init())
        lock.lock()
        defer { lock.unlock() }
        if let backing {
            if isDefault {
                objectMap.removeObject(forKey: backing)
            } else {
                objectMap.setObject(EncoreShadowBox(value), forKey: backing)
            }
            return
        }
        let key = config.hashValue
        if isDefault {
            fallbackMap.removeValue(forKey: key)
            return
        }
        if fallbackMap[key] == nil {
            if fallbackOrder.count >= fallbackLimit {
                let dropCount = fallbackLimit / 2
                for oldKey in fallbackOrder.prefix(dropCount) {
                    fallbackMap.removeValue(forKey: oldKey)
                }
                fallbackOrder.removeFirst(dropCount)
            }
            fallbackOrder.append(key)
        }
        fallbackMap[key] = value
    }
}

extension UIBackgroundConfiguration {
    public var shadowProperties: EncoreUIKitMore::UIShadowProperties {
        get { EncoreShadowStorage.shared.get(for: self) }
        set {
            // Trigger copy-on-write on the underlying ObjC backing storage when shared.
            let radius = cornerRadius
            cornerRadius = radius
            EncoreShadowStorage.shared.set(newValue, for: self)
        }
    }
    // Align with shims/mobile/NewerInitializers.m (+listHeaderConfiguration/+listFooterConfiguration)
    // and UIListContentConfiguration.header()/footer() grouped defaults on iOS 17.
    public static func listHeader() -> UIBackgroundConfiguration { .listGroupedHeaderFooter() }
    public static func listFooter() -> UIBackgroundConfiguration { .listGroupedHeaderFooter() }
}
