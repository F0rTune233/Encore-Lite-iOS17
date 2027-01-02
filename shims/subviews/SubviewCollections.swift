import SwiftUI

// SwiftUI on iOS 16 has no public subview collection. Represent the elements
// with type-erased views so both rendering and generic metadata are available.
public struct Subview: View, Identifiable {
    public struct ID: Hashable {
        let index: Int
        public static func == (lhs: ID, rhs: ID) -> Bool { lhs.index == rhs.index }
    }
    public let id: ID
    private let sourceValues: ContainerValues
    @MainActor public var containerValues: ContainerValues { sourceValues.resolved17() }
    private let content: AnyView

    init(index: Int, content: AnyView, values: ContainerValues) {
        sourceValues = values
        id = ID(index: index)
        self.content = content
    }

    // A second Group(subviews:) reads the trait from the rendered row.
    public var body: some View { content._trait(ElementTraits.self, sourceValues) }
}

public struct SubviewsCollection: View, RandomAccessCollection {
    public typealias SubSequence = SubviewsCollectionSlice
    private let elements: [Subview]
    fileprivate let form: FormStyleConfiguration.Content?

    init(_ elements: [Subview]) {
        self.elements = elements
        form = nil
    }
    init(form: FormStyleConfiguration.Content) {
        elements = [Subview(index: 0, content: AnyView(form), values: ContainerValues())]
        self.form = form
    }
    init(_ children: _VariadicView.Children) {
        form = nil
        elements = children.enumerated().map { Subview(index: $0.offset, content: AnyView($0.element), values: $0.element[ElementTraits.self]) }
    }

    nonisolated public var startIndex: Int { elements.startIndex }
    nonisolated public var endIndex: Int { elements.endIndex }
    nonisolated public subscript(index: Int) -> Subview { elements[index] }
    nonisolated public subscript(bounds: Range<Int>) -> SubviewsCollectionSlice {
        SubviewsCollectionSlice(elements: elements[bounds])
    }
    public var body: some View { ForEach(elements) { $0 } }
}

// Collection.dropFirst() and prefix() must yield this concrete view type;
// SwiftUI uses its metadata in generic settings rows.
public struct SubviewsCollectionSlice: View, RandomAccessCollection {
    public typealias SubSequence = SubviewsCollectionSlice
    fileprivate let elements: ArraySlice<Subview>
    nonisolated fileprivate init(elements: ArraySlice<Subview>) { self.elements = elements }
    nonisolated public var startIndex: Int { elements.startIndex }
    nonisolated public var endIndex: Int { elements.endIndex }
    nonisolated public subscript(index: Int) -> Subview { elements[index] }
    nonisolated public subscript(bounds: Range<Int>) -> Self { Self(elements: elements[bounds]) }
    public var body: some View { ForEach(elements) { $0 } }
}

private struct ElementsRoot<Result: View>: _VariadicView_MultiViewRoot {
    let transform: (SubviewsCollection) -> Result
    func body(children: _VariadicView.Children) -> some View {
        transform(SubviewsCollection(children))
    }
}

public struct GroupElementsOfContent<Base: View, Result: View>: View {
    let base: Base
    let transform: (SubviewsCollection) -> Result

    public var body: some View {
        // FormStyleConfiguration.Content is a proxy for the entire form.
        // On iOS 16, wrapping its resolved sections in a single Section
        // gives the list an empty data source. Keep the native sections.
        if let form = (base as? SubviewsCollection)?.form, isSectionResult(Result.self) {
            form
        } else {
            _VariadicView.Tree(ElementsRoot(transform: transform)) { base }
        }
    }
}

extension Group {
    @_silgen_name("$s7SwiftUI5GroupV8subviews9transformACyAA0C17ElementsOfContentVyqd__qd_0_GGqd___qd_0_AA18SubviewsCollectionVctcAHRszAA4ViewRd__AaLRd_0_r0_lufC")
    public init<Base: View, Result: View>(
        encoreSubviews base: Base, transform: @escaping (SubviewsCollection) -> Result
    ) where Content == GroupElementsOfContent<Base, Result> {
        self.init { GroupElementsOfContent(base: base, transform: transform) }
    }
}

public protocol ContainerValueKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

private enum RowTag17<T: Hashable> {}
@MainActor private final class RowValues17 {
    private var read: (() -> ContainerValues)?
    private var result: ContainerValues?
    init(_ read: @escaping () -> ContainerValues) { self.read = read }
    func resolved(or base: ContainerValues) -> ContainerValues {
        if let result { return result }
        guard let read else { return base }
        self.read = nil
        let values = read()
        result = values
        return values
    }
}

public struct ContainerValues {
    private var projected: RowValues17?
    // Retain the element and builder, never a type-erased live row. Most
    // containers do not query metadata. Only resolve it on explicit access.
    @MainActor func projecting17(_ read: @escaping () -> ContainerValues) -> ContainerValues {
        var result = self
        result.projected = RowValues17(read)
        return result
    }
    @MainActor func resolved17() -> ContainerValues {
        guard let projected else { return self }
        var value = projected.resolved(or: self)
        value.projected = nil
        for (key, stored) in storage where value.storage[key] == nil { value.storage[key] = stored }
        return value
    }
    // A tag can itself be Optional.none. Preserve the distinction between
    // an explicit nil tag and no tag of this type.
    public func tag<V: Hashable>(for type: V.Type) -> V? {
        guard let stored = storage[ObjectIdentifier(RowTag17<V>.self)] else { return nil }
        return stored as? V
    }
    public func hasTag<V: Hashable>(_ tag: V) -> Bool {
        guard let stored = self.tag(for: V.self) else { return false }
        return stored == tag
    }
    mutating func storeTag17<V: Hashable>(_ tag: V, optional: Bool) {
        storage[ObjectIdentifier(RowTag17<V>.self)] = tag as Any
        if optional {
            storage[ObjectIdentifier(RowTag17<V?>.self)] = Optional.some(tag) as Any
        }
    }

    private var storage = [ObjectIdentifier: Any]()
    public subscript<Key: ContainerValueKey>(key: Key.Type) -> Key.Value {
        get { storage[ObjectIdentifier(key)] as? Key.Value ?? Key.defaultValue }
        set { storage[ObjectIdentifier(key)] = newValue as Any }
    }
}

private struct ElementTraits: _ViewTraitKey {
    static var defaultValue: ContainerValues { ContainerValues() }
}

#if ENCORE_IOS26
private struct TagRoot17<Value: Hashable>: _VariadicView_MultiViewRoot {
    let tag: Value
    let optional: Bool
    private func tagged(_ child: _VariadicView.Children.Element) -> some View {
        var values = child[ElementTraits.self]
        values.storeTag17(tag, optional: optional)
        return child._trait(ElementTraits.self, values)
    }
    func body(children: _VariadicView.Children) -> some View {
        ForEach(children) { child in tagged(child) }
    }
}

@_silgen_name("encoreContainerTag17")
@MainActor public func containerTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView {
    AnyView(_VariadicView.Tree(TagRoot17(tag: value, optional: includeOptional)) { content })
}
#endif

private struct MergeContainerValueRoot<Value>: _VariadicView_MultiViewRoot {
    let keyPath: WritableKeyPath<ContainerValues, Value>
    let value: Value

    private func merged(_ child: _VariadicView.Children.Element) -> some View {
        var traits = child[ElementTraits.self]
        traits[keyPath: keyPath] = value
        return child._trait(ElementTraits.self, traits)
    }

    func body(children: _VariadicView.Children) -> some View {
        ForEach(children) { child in
            merged(child)
        }
    }
}

@frozen public struct _ContainerValueWritingModifier<Value>: ViewModifier {
    public var keyPath: WritableKeyPath<ContainerValues, Value>
    public var value: Value
    public func body(content: Content) -> some View {
        _VariadicView.Tree(MergeContainerValueRoot(keyPath: keyPath, value: value)) { content }
    }
}
