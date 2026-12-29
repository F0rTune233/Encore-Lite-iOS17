// UIKit's badge value and accessors are absent on iOS 17. Standard items
// have no public backing view. Preserve their targets, menus and system art.
import ObjectiveC
import UIKit

private var badgeKey17: UInt8 = 0

@_silgen_name("encoreEnableBarBadge17")
private func encoreEnableBarBadge17()

@MainActor private final class EncoreBadgeState {
    let badge: UIBarButtonItem.EncoreBarBadge26::Badge
    weak var label: UILabel?
    init(_ badge: UIBarButtonItem.EncoreBarBadge26::Badge) { self.badge = badge }
}

extension UIBarButtonItem {
    public struct Badge: Equatable, Sendable {
        private enum Content: Equatable, Sendable {
            case count(Int), string(String), indicator
        }
        private let content: Content
        public var foregroundColor: UIColor?
        public var backgroundColor: UIColor?
        public var font: UIFont?

        private init(_ content: Content) { self.content = content }
        public static func count(_ count: Int) -> Self { Self(.count(count)) }
        public static func string(_ string: String) -> Self { Self(.string(string)) }
        public static func indicator() -> Self { Self(.indicator) }
        public var stringValue: String? {
            switch content {
            case .count(let n): return String(n)
            case .string(let s): return s
            case .indicator: return nil
            }
        }
    }

    @MainActor fileprivate func encoreAttachBadge(_ state: EncoreBadgeState, to view: UIView) {
        let value = state.badge
        let label = UILabel()
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.text = value.stringValue
        label.font = value.font ?? .boldSystemFont(ofSize: 11)
        label.textAlignment = .center
        label.textColor = value.foregroundColor ?? .white
        label.backgroundColor = value.backgroundColor ?? .systemRed
        label.adjustsFontSizeToFitWidth = true
        let height: CGFloat = label.text == nil ? 8 : max(16, ceil(label.font.lineHeight) + 2)
        let width = max(height, min(64, ceil(label.intrinsicContentSize.width) + 8))
        label.layer.cornerRadius = height / 2
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: view.topAnchor),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            label.heightAnchor.constraint(equalToConstant: height),
            label.widthAnchor.constraint(equalToConstant: width),
        ])
        state.label = label
    }

    @MainActor public var badge: UIBarButtonItem.EncoreBarBadge26::Badge? {
        get { (objc_getAssociatedObject(self, &badgeKey17) as? EncoreBadgeState)?.badge }
        set {
            let old = objc_getAssociatedObject(self, &badgeKey17) as? EncoreBadgeState
            old?.label?.removeFromSuperview()
            let state = newValue.map { EncoreBadgeState($0) }
            objc_setAssociatedObject(self, &badgeKey17, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            guard let state else { return }
            encoreEnableBarBadge17()
            guard let view = customView else { return }
            encoreAttachBadge(state, to: view)
        }
    }
}

@MainActor @_cdecl("encoreRefreshBarBadge17")
public func encoreRefreshBarBadge17(_ item: UIBarButtonItem) {
    guard let state = objc_getAssociatedObject(item, &badgeKey17) as? EncoreBadgeState else { return }
    state.label?.removeFromSuperview()
    state.label = nil
    guard let view = item.customView else { return }
    item.encoreAttachBadge(state, to: view)
}
