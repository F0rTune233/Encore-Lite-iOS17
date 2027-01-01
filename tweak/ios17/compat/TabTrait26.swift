// UIKit 17 propagates custom traits through the view hierarchy. Keep the
// override on our shelf so a detached accessory inherits its next parent's
// traits. The SDK enum supplies the raw values and is imported from ObjC.
import UIKit

public struct UITraitTabAccessoryEnvironment: UITraitDefinition {
    public static var name: String { "TabAccessoryEnvironment" }
    public static var identifier: String { "UITraitTabAccessoryEnvironment" }
    public static var defaultValue: UITabAccessory.Environment { .none }
}

@_cdecl("encoreTabEnvironment17")
public func encoreTabEnvironment17(_ traits: UITraitCollection) -> Int {
    Int(traits[UITraitTabAccessoryEnvironment.self].rawValue)
}

@MainActor @_cdecl("encoreMarkTabShelf17")
public func encoreMarkTabShelf17(_ shelf: UIView) {
    shelf.traitOverrides[UITraitTabAccessoryEnvironment.self] = .regular
}
