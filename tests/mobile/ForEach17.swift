import Foundation
#if canImport(SwiftUI)
import SwiftUI
#else
// Host model for the constrained iOS 17 constructors.
public protocol View {}
public struct EmptyView: View {}
public struct TupleView<T>: View {
    let value: T
    init(_ value: T) { self.value = value }
}
extension ForEach: View where Content: View {}
public struct Binding<T> { let value: T; static func constant(_ value: T) -> Self { Self(value: value) } }
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content> {
    public var data: Data
    public var content: (Data.Element) -> Content
    let id: KeyPath<Data.Element, ID>
    public init(_ data: Data, id: KeyPath<Data.Element, ID>, content: @escaping (Data.Element) -> Content) where Content: View {
        self.data = data
        self.id = id
        self.content = content
    }
}
public struct Section<Parent, Content, Footer> {
    let header: Parent
    let rows: Content
    let footer: Footer
    let expanded: Bool?
    init(content: () -> Content, header: () -> Parent, footer: () -> Footer) where Parent: View, Content: View, Footer: View {
        self.header = header()
        self.rows = content()
        self.footer = footer()
        expanded = nil
    }
    init(isExpanded: Binding<Bool>, content: () -> Content, header: () -> Parent) where Parent: View, Content: View, Footer == EmptyView {
        self.header = header()
        self.rows = content()
        self.footer = EmptyView()
        expanded = isExpanded.value
    }
}
#endif

private protocol SectionSource {}

private struct Item17: Identifiable {
    let id: Int
    let text: String
}
private final class Token17 {
    let payload: String
    init(_ payload: String) { self.payload = payload }
}
private struct Row17: View {
    let token: Token17
    let text: String
    let bounds: ClosedRange<Int>
    let items: [Item17]
    var body: EmptyView { EmptyView() }
}

@main struct CheckRows17 {
    @MainActor static func main() {
        var properties = ScrollTargetBehaviorProperties()
        precondition(!properties.limitsScrolls)
        let defaults = properties
        properties.limitsScrolls = true
        precondition(properties != defaults && defaults == ScrollTargetBehaviorProperties())
        var tags = ContainerValues()
        precondition(tags.tag(for: Int.self) == nil)
        tags.storeTag17(90, optional: false)
        precondition(tags.hasTag(90) && !tags.hasTag(9))
        guard case .none = tags.tag(for: Optional<Int>.self) else { fatalError("invented optional") }
        let copy = tags
        tags.storeTag17(12, optional: true)
        precondition(copy.hasTag(90) && tags.hasTag(12) && tags.hasTag(Optional.some(12)))
        tags.storeTag17(Optional<String>.none, optional: false)
        guard case .some(.none) = tags.tag(for: Optional<String>.self) else { fatalError("lost nil tag") }
        precondition(!tags.hasTag("12"))
        let items = [Item17(id: 29, text: "🌍"), Item17(id: 80, text: "测试")]
        var calls = 0
        let make: (Item17) -> Row17 = { item in
            calls += 1
            return Row17(token: Token17(item.text), text: item.text, bounds: item.id...(item.id + 10), items: items)
        }
        let rows = ForEach<[Item17], Int, Row17>.create(items, id: \.id, content: make)
        let implicitRows = ForEach<[Item17], Int, Row17>.create(items, content: make)
        let ranged = ForEach<Range<Int>, Int, Row17>.create(0..<items.count) { make(items[$0]) }
        let tabs = ForEach<[Item17], Int, Token17>.create(items, id: \.id) { Token17($0.text) }
        precondition(calls == 0)
        for _ in 0..<100 {
            let copy = rows
            let built = copy.data.map(copy.content)
            precondition(built[0].token.payload == "🌍" && built[1].bounds.lowerBound == 80)
            precondition(implicitRows.content(items[1]).items[0].id == 29)
            precondition(ranged.content(1).text == "测试")
            precondition(tabs.content(items[1]).payload == "测试")
        }
        precondition(calls == 400)
        let expanded = parts(rows, ContainerValues())
        precondition(expanded.count == 2 && calls == 400)
        guard let proxy = expanded[1].view as? DeferredRow17<Item17, Row17> else { fatalError("Eager leaf") }
        let retained = proxy.body
        precondition(retained.token.payload == "测试" && calls == 401)
        let pairs = ForEach<[Item17], Int, TupleView<(Row17, Row17)>>.create(items, id: \.id) {
            TupleView((make($0), make($0)))
        }
        precondition(parts(pairs, ContainerValues()).count == 4)
        let empty = ForEach<[Item17], Int, EmptyView>.create(items, id: \.id) { _ in EmptyView() }
        precondition(parts(empty, ContainerValues()).isEmpty)
        let row = make(items[0])
        let section = Section<Row17, Row17, EmptyView>.create(isExpanded: .constant(false), content: row, header: row, footer: EmptyView())
        #if !canImport(SwiftUI)
        precondition(section.expanded == false && section.rows.token === row.token)
        #else
        withExtendedLifetime(section) {}
        #endif
        print("Verified native row factories, retained fields, non-view content and collapsible sections")
    }
}
