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
    private var didOverride = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.apply() } }
    }

    func apply() {
        guard window != nil else { return }
        var responder: UIResponder? = next
        while let current = responder {
            if let vc = current as? UIViewController {
                if shouldMinimize {
                    vc.navigationItem.hidesSearchBarWhenScrolling = true
                    didOverride = true
                } else if didOverride {
                    vc.navigationItem.hidesSearchBarWhenScrolling = false
                    didOverride = false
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
    // iOS 17 only supplies the sidebar kind. The placeholder item below
    // never forwards the surrogate to the system or removes a button.
    public static var search: Self { .sidebarToggle }
}

public struct DefaultToolbarItem: ToolbarContent {
    private let placement: ToolbarItemPlacement

    public nonisolated init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) {
        self.placement = placement
    }

    public var body: some ToolbarContent {
        // On iOS 17 the system already places the field for .searchable.
        ToolbarItem(placement: placement) { EmptyView() }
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
