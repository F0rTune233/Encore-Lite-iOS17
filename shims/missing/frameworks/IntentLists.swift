// iOS 18.4 list data sources. Keep identifiers local and preserve weak ownership.
import AppIntents
import ObjectiveC
import UIKit

@MainActor public protocol UICollectionViewAppIntentsDataSource: AnyObject {
    @MainActor func collectionView(_ collectionView: UICollectionView, appEntityIdentifierForItemAt indexPath: IndexPath) -> EntityIdentifier?
}
extension UICollectionViewAppIntentsDataSource {
    @MainActor public func collectionView(_ collectionView: UICollectionView, appEntityIdentifierForItemAt indexPath: IndexPath) -> EntityIdentifier? { nil }
}
@MainActor public protocol UITableViewAppIntentsDataSource: AnyObject {
    @MainActor func tableView(_ tableView: UITableView, appEntityIdentifierForRowAt indexPath: IndexPath) -> EntityIdentifier?
}
extension UITableViewAppIntentsDataSource {
    @MainActor public func tableView(_ tableView: UITableView, appEntityIdentifierForRowAt indexPath: IndexPath) -> EntityIdentifier? { nil }
}

private final class WeakSource { weak var source: AnyObject?; init(_ source: AnyObject?) { self.source = source } }
@MainActor private var sourceKey: UInt8 = 0
@MainActor private var identifierKey: UInt8 = 0

extension UICollectionView {
    @MainActor @preconcurrency weak public var appIntentsDataSource: (any UICollectionViewAppIntentsDataSource)? {
        get { (objc_getAssociatedObject(self, &sourceKey) as? WeakSource)?.source as? any UICollectionViewAppIntentsDataSource }
        set { objc_setAssociatedObject(self, &sourceKey, newValue.map { WeakSource($0) }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
extension UITableView {
    @MainActor @preconcurrency weak public var appIntentsDataSource: (any UITableViewAppIntentsDataSource)? {
        get { (objc_getAssociatedObject(self, &sourceKey) as? WeakSource)?.source as? any UITableViewAppIntentsDataSource }
        set { objc_setAssociatedObject(self, &sourceKey, newValue.map { WeakSource($0) }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
extension UIView {
    @MainActor @preconcurrency public var appEntityIdentifier: EntityIdentifier? {
        get { objc_getAssociatedObject(self, &identifierKey) as? EntityIdentifier }
        set { objc_setAssociatedObject(self, &identifierKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

#if ENCORE_IOS26
// SwiftUI and UIKit must agree on the association key. Never attach a
// child's entity to an unrelated hosting controller or its siblings.
@_silgen_name("encoreSetViewEntity17")
@MainActor public func setViewEntity17(_ view: UIView, _ entity: EntityIdentifier?) {
    view.appEntityIdentifier = entity
}
#endif
