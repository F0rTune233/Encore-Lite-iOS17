import SwiftUI
import UIKit

// Older navigation bars leave placement to .searchable, while .minimize
// maps cleanly to hidesSearchBarWhenScrolling on the enclosing view controller.
public struct SearchToolbarBehavior: Equatable, Sendable {
    fileprivate let collapsed: Bool
    public static var automatic: Self { Self(collapsed: false) }
    public static var minimize: Self { Self(collapsed: true) }
}

private final class EncoreSearchMinimizeView: UIView {
    var shouldMinimize = false
    private weak var changedItem: UINavigationItem?
    private var previous = false
    private func restore() {
        if let changedItem, changedItem.hidesSearchBarWhenScrolling {
            changedItem.hidesSearchBarWhenScrolling = previous
        }
        changedItem = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.apply() } }
        else { restore() }
    }

    func apply() {
        guard window != nil else { return }
        var responder: UIResponder? = next
        while let current = responder {
            if let vc = current as? UIViewController {
                let item = vc.navigationItem
                if changedItem !== item || !shouldMinimize { restore() }
                if shouldMinimize && changedItem == nil {
                    previous = item.hidesSearchBarWhenScrolling
                    changedItem = item
                    item.hidesSearchBarWhenScrolling = true
                }
                return
            }
            responder = current.next
        }
    }
}

private struct EncoreSearchMinimizeProbe: UIViewRepresentable {
    let collapsed: Bool
    nonisolated init(collapsed: Bool) { self.collapsed = collapsed }
    func makeUIView(context: Context) -> EncoreSearchMinimizeView {
        let view = EncoreSearchMinimizeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreSearchMinimizeView, context: Context) {
        view.shouldMinimize = collapsed
        DispatchQueue.main.async { view.apply() }
    }
}

extension View {
    public nonisolated func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View {
        background(EncoreSearchMinimizeProbe(collapsed: behavior.collapsed).allowsHitTesting(false))
    }
}

extension ToolbarDefaultItemKind {
    // iOS 17 only supplies the sidebar kind. Keep this ABI placeholder local.
    public static var search: Self { .sidebarToggle }
}

// Reuse the app's searchable controller, including its result updater and
// cancellation handling. Find it from the toolbar's own controller hierarchy.
private final class SearchShortcut17: UIButton {
    private func controller() -> UISearchController? {
        var responder: UIResponder? = next
        while let current = responder {
            if let vc = current as? UIViewController {
                if let search = vc.navigationItem.searchController { return search }
                let nav = (vc as? UINavigationController) ?? vc.navigationController
                if let search = nav?.topViewController?.navigationItem.searchController { return search }
            }
            responder = current.next
        }
        return nil
    }
    func refresh() {
        let search = controller()
        isEnabled = search != nil
        accessibilityLabel = search?.searchBar.searchTextField.accessibilityLabel ??
            search?.searchBar.placeholder ?? currentImage?.accessibilityLabel
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if isEnabled != (controller() != nil) { refresh() }
    }
    @objc func beginSearch() {
        guard let search = controller() else { refresh(); return }
        search.isActive = true
        DispatchQueue.main.async { [weak search] in
            if let search, search.isActive { search.searchBar.searchTextField.becomeFirstResponder() }
        }
    }
}

private struct ToolbarSearchShortcut17: UIViewRepresentable {
    func makeUIView(context: Context) -> SearchShortcut17 {
        let button = SearchShortcut17(type: .system)
        button.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        button.addTarget(button, action: #selector(SearchShortcut17.beginSearch), for: .touchUpInside)
        return button
    }
    func updateUIView(_ button: SearchShortcut17, context: Context) {
        DispatchQueue.main.async { [weak button] in button?.refresh() }
    }
}

public struct DefaultToolbarItem: ToolbarContent {
    private let placement: ToolbarItemPlacement

    public nonisolated init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) {
        self.placement = placement
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: placement) { ToolbarSearchShortcut17().frame(minWidth: 44, minHeight: 44) }
    }
}

public struct ToolbarItemAxisBehavior: Equatable, Sendable {
    private let vertical: Bool
    public static var horizontalOnly: Self { Self(vertical: false) }
    public static var verticalPreferred: Self { Self(vertical: true) }
}

public struct ToolbarItemVisibilityPriority: Equatable, Sendable {
    private let value: Int
    public static var high: Self { Self(value: 1) }
}

// Keep both protocol entry points. A customizable item must retain its
// identity and customizability even where the new layout hints are absent.
extension ToolbarContent {
    public nonisolated func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some ToolbarContent { self }
    public nonisolated func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent { self }
}

extension CustomizableToolbarContent {
    public nonisolated func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some CustomizableToolbarContent { self }
    public nonisolated func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some CustomizableToolbarContent { self }
}

// TupleContent is frozen with one tuple field. Use iOS 17's TupleView to
// keep all its siblings and avoid erasing view identity.
@frozen public struct TupleContent<each Content> {
    public var content: (repeat each Content)
    public init(_ content: (repeat each Content)) { self.content = content }
}

extension TupleContent: View where repeat each Content: View {
    public var body: TupleView<(repeat each Content)> { TupleView(content) }
}
