import Foundation
#if canImport(SwiftUI)
import SwiftUI
#else
// Host model for the constrained iOS 17 constructors.
public protocol View {}
public struct EmptyView: View {}
public protocol ViewModifier {}
public protocol _ViewTraitKey { associatedtype Value }
public struct _TraitWritingModifier<Trait: _ViewTraitKey>: ViewModifier {
    let value: Trait.Value
}
public struct Group<Content: View>: View { let content: Content }
extension Optional: View where Wrapped: View {}
public struct _ConditionalContent<TrueContent: View, FalseContent: View>: View {
    let value: TrueContent
}
public struct ModifiedContent<Content: View, Modifier: ViewModifier>: View {
    let content: Content
    let modifier: Modifier
}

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
private struct TextKey17: ContainerValueKey { static let defaultValue = "fallback" }
private struct Number17: ContainerValueKey { static let defaultValue = -1 }
private extension ContainerValues {
    var number17: Int {
        get { self[Number17.self] }
        set { self[Number17.self] = newValue }
    }
}
private struct _ContainerValueWritingModifier<Value>: ViewModifier {
    let keyPath: WritableKeyPath<ContainerValues, Value>
    let value: Value
    #if canImport(SwiftUI)
    func body(content: Content) -> some View { content }
    #endif
}

private struct _TagTraitWritingModifier<TagValue: Hashable>: ViewModifier {
    let tag: TagValue
    let includeOptional: Bool
    #if canImport(SwiftUI)
    func body(content: Content) -> some View { content }
    #endif
}

private enum TestTraitValue17<T> { case tagged(T), untagged }
private struct TagValueTraitKey<T: Hashable>: _ViewTraitKey {
    typealias Value = TestTraitValue17<T>
    static var defaultValue: TestTraitValue17<T> { .untagged }
}
private struct NonTagTrait17: _ViewTraitKey {
    typealias Value = Int
    static var defaultValue: Int { 0 }
}
private struct _OverlayLikeWrapperModifier<Nested>: ViewModifier {
    let nested: Nested
    #if canImport(SwiftUI)
    func body(content: Content) -> some View { content }
    #endif
}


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
        typealias Marked = ModifiedContent<Row17, _ContainerValueWritingModifier<Int>>
        let marked = ForEach<[Item17], Int, Marked>.create(items, id: \.id) { item in
            let writer = _ContainerValueWritingModifier(keyPath: \.number17, value: item.id)
            return ModifiedContent(content: make(item), modifier: writer)
        }
        let before = calls
        let projected = parts(marked, ContainerValues())
        precondition(calls == before && projected.count == 2)
        let snapshot = projected[1].values
        precondition(snapshot.tag(for: Int.self) == nil && calls == before)
        precondition(snapshot[TextKey17.self] == "fallback" && calls == before)
        var changed = snapshot
        changed.number17 = 409
        precondition(changed.number17 == 409 && calls == before)
        precondition(snapshot.number17 == 80)
        precondition(projected[1].values.number17 == 80 && calls == before + 1)
        precondition(projected[0].values.number17 == 29 && calls == before + 2)
        // A composite modifier whose generic argument contains a nested tag modifier
        // must NOT trigger writesTag17 or eager modifier extraction.
        typealias NestedTag = _TagTraitWritingModifier<Int>
        typealias WrappedOverlay = ModifiedContent<Row17, _OverlayLikeWrapperModifier<NestedTag>>
        let wrapped = ForEach<[Item17], Int, WrappedOverlay>.create(items, id: \.id) { item in
            ModifiedContent(
                content: make(item),
                modifier: _OverlayLikeWrapperModifier(nested: _TagTraitWritingModifier(tag: item.id, includeOptional: false))
            )
        }
        let beforeWrapped = calls
        let deferredWrapped = parts(wrapped, ContainerValues())
        precondition(deferredWrapped.count == 2 && calls == beforeWrapped)
        precondition(deferredWrapped[0].values.tag(for: Int.self) == nil && calls == beforeWrapped)
        // A direct tag modifier MUST still extract its tag lazily on demand.
        typealias DirectTagged = ModifiedContent<Row17, NestedTag>
        let directTagged = ForEach<[Item17], Int, DirectTagged>.create(items, id: \.id) { item in
            ModifiedContent(content: make(item), modifier: _TagTraitWritingModifier(tag: item.id, includeOptional: true))
        }
        let beforeDirect = calls
        let projectedDirect = parts(directTagged, ContainerValues())
        precondition(projectedDirect.count == 2 && calls == beforeDirect)
        precondition(projectedDirect[1].values.number17 == -1 && calls == beforeDirect)
        precondition(projectedDirect[1].values.tag(for: String.self) == nil && calls == beforeDirect)
        precondition(projectedDirect[1].values.hasTag(80) && calls == beforeDirect + 1)
        precondition(projectedDirect[1].values.hasTag(Optional.some(80)) && calls == beforeDirect + 1)
        typealias NativeTagged = ModifiedContent<Row17, _TraitWritingModifier<TagValueTraitKey<Int>>>
        let legacy = ForEach<[Item17], Int, NativeTagged>.create(items, id: \.id) { item in
            ModifiedContent(content: make(item), modifier: .init(value: .tagged(item.id + 6)))
        }
        let legacyRows = parts(legacy, tags)
        let beforeLegacy = calls
        precondition(legacyRows[0].values.number17 == -1 && calls == beforeLegacy)
        precondition(legacyRows[0].values.hasTag(35) && calls == beforeLegacy + 1)
        precondition(legacyRows[0].values.hasTag(Optional.some(12)))
        typealias OtherTrait = ModifiedContent<Row17, _TraitWritingModifier<NonTagTrait17>>
        let untagged = ForEach<[Item17], Int, OtherTrait>.create(items, id: \.id) { item in
            ModifiedContent(content: make(item), modifier: .init(value: item.id))
        }
        let otherRows = parts(untagged, tags)
        precondition(otherRows[0].values.hasTag(12) && calls == beforeLegacy + 1)
        #if canImport(SwiftUI)
        var renders = 0
        typealias Choice = _ConditionalContent<Color, Color>
        let conditional = ForEach<[Item17], Int, Choice>.create(items, id: \.id) { item in
            renders += 1
            if item.id == 29 { return ViewBuilder.buildEither(first: Color.red) }
            return ViewBuilder.buildEither(second: Color.blue)
        }
        let choices = parts(conditional, ContainerValues())
        precondition(choices.count == 2 && renders == 0)
        let first = choices[0].view
        let second = choices[1].view
        let stack = VStack(spacing: 0) {
            AnyView(first).frame(width: 13, height: 11)
            AnyView(second).frame(width: 13, height: 19)
        }
        let pixels = ImageRenderer(content: stack).cgImage
        precondition(pixels?.height == 30 && renders >= 2)
        #endif
        let optional = ForEach<[Item17], Int, Row17?>.create(items, id: \.id) { $0.id == 29 ? nil : make($0) }
        precondition(parts(optional, ContainerValues()).count == 1)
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
