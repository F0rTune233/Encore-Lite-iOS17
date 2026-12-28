import SwiftUI

// Older navigation bars leave placement and collapsing to .searchable.
// Preserve the caller's view (including its search binding and focus).
// An actual "some View" is necessary: SwiftUI looks up the opaque result
// descriptor while resolving conditional content, even before display.
public struct SearchToolbarBehavior: Equatable, Sendable {
    private let collapsed: Bool
    public static var automatic: Self { Self(collapsed: false) }
    public static var minimize: Self { Self(collapsed: true) }
}

extension View {
    public nonisolated func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View {
        self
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
