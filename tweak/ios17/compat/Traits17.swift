// UITraitListEnvironment as Swift has it: a type of its own beside the class in Traits17.m. Without it iOS 17 reads through nothing when an app
// registers for changes of the trait (Microsoft Teams). Store explicit overrides using the native custom trait subscript. Module UIKit (module-abi-name).
import UIKit

public struct UITraitListEnvironment: UITraitDefinition {
    public static var defaultValue: UIListEnvironment { .unspecified }
    public static var name: String { "ListEnvironment" }
    public static var identifier: String { "UITraitListEnvironment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}

#if ENCORE_IOS26
extension UIMutableTraits {
    public var listEnvironment: UIListEnvironment {
        get { self[EncoreTraits17.UITraitListEnvironment.self] }
        set { self[EncoreTraits17.UITraitListEnvironment.self] = newValue }
    }

    public var headroomUsageLimit: UIHDRHeadroomUsageLimit {
        get { self[EncoreTraits17.UITraitHDRHeadroomUsageLimit.self] }
        set { self[EncoreTraits17.UITraitHDRHeadroomUsageLimit.self] = newValue }
    }

    public var resolvesNaturalAlignmentWithBaseWritingDirection: Bool {
        get { self[EncoreTraits17.UITraitResolvesNaturalAlignmentWithBaseWritingDirection.self] ?? false }
        set { self[EncoreTraits17.UITraitResolvesNaturalAlignmentWithBaseWritingDirection.self] = newValue }
    }

    public var splitViewControllerLayoutEnvironment: UISplitViewController.LayoutEnvironment {
        get { self[EncoreTraits17.UITraitSplitViewControllerLayoutEnvironment.self] }
        set { self[EncoreTraits17.UITraitSplitViewControllerLayoutEnvironment.self] = newValue }
    }

    public var tabAccessoryEnvironment: UITabAccessory.Environment {
        get { self[UIKit.UITraitTabAccessoryEnvironment.self] }
        set { self[UIKit.UITraitTabAccessoryEnvironment.self] = newValue }
    }
}

extension UITraitCollection {
    public var resolvesNaturalAlignmentWithBaseWritingDirection: Bool {
        self[EncoreTraits17.UITraitResolvesNaturalAlignmentWithBaseWritingDirection.self] ?? false
    }

    public convenience init(resolvesNaturalAlignmentWithBaseWritingDirection: Bool) {
        self.init(mutations: {
            $0[EncoreTraits17.UITraitResolvesNaturalAlignmentWithBaseWritingDirection.self] = resolvesNaturalAlignmentWithBaseWritingDirection
        })
    }
}
#endif

public struct UITraitResolvesNaturalAlignmentWithBaseWritingDirection: UITraitDefinition {
    public static var defaultValue: Bool? { nil }
    public static var name: String { "ResolvesNaturalAlignmentWithBaseWritingDirection" }
    public static var identifier: String { "UITraitResolvesNaturalAlignmentWithBaseWritingDirection" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitSystemPrefersReducedResourceUsage: UITraitDefinition {
    public static var defaultValue: Bool { false }
    public static var name: String { "SystemPrefersReducedResourceUsage" }
    public static var identifier: String { "UITraitSystemPrefersReducedResourceUsage" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { false }
}
public struct UITraitHDRHeadroomUsageLimit: UITraitDefinition {
    public static var defaultValue: UIHDRHeadroomUsageLimit { UIHDRHeadroomUsageLimit(rawValue: 0)! }
    public static var name: String { "HDRHeadroomUsageLimit" }
    public static var identifier: String { "UITraitHDRHeadroomUsageLimit" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
public struct UITraitSplitViewControllerLayoutEnvironment: UITraitDefinition {
    public static var defaultValue: UISplitViewController.LayoutEnvironment { UISplitViewController.LayoutEnvironment(rawValue: 0)! }
    public static var name: String { "SplitViewControllerLayoutEnvironment" }
    public static var identifier: String { "UITraitSplitViewControllerLayoutEnvironment" }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { true }
}
