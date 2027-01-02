import SwiftUI

// iOS 18's iteration over the subviews and sections of a view. iOS 16 hands out resolved subviews only inside a variadic view
// (GroupElementsOfContent in SubviewCollections.swift). ForEach(subviews:) needs them earlier, so there the view's structure is taken
// apart. Keep the view until after section grouping, as AnyView hides its header and footer.

private typealias Part = (view: any View, values: ContainerValues)

private protocol EncoreExpandable {
    static var needsStructure17: Bool { get }
    @MainActor static func projectRow17<Element>(_ element: Element, _ build: @escaping (Element) -> Self,
                                                 _ values: ContainerValues) -> [Part]
    @MainActor func encoreParts(_ values: ContainerValues) -> [Part]
}
extension EncoreExpandable {
    fileprivate static var needsStructure17: Bool { true }
    @MainActor fileprivate static func projectRow17<Element>(_ element: Element, _ build: @escaping (Element) -> Self,
                                                              _ values: ContainerValues) -> [Part] {
        build(element).encoreParts(values)
    }
}
private protocol EncoreValueWriter { func encoreWrite(_ values: inout ContainerValues) }

@MainActor private func parts(_ view: Any, _ values: ContainerValues) -> [Part] {
    if let group = view as? any EncoreExpandable { return group.encoreParts(values) }
    if view is EmptyView { return [] }
    guard let view = view as? any View else { return [] }
    return [(view, values)]
}
extension TupleView: EncoreExpandable {
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        let children = Mirror(reflecting: value)
        if children.displayStyle == .tuple { return children.children.flatMap { parts($0.value, values) } }
        return parts(value, values)
    }
}
// Evaluate leaf rows during SwiftUI's body pass, not while the parent is
// constructing its subview collection. Structural builders still have to
// expose their rows, section boundaries and container value writers.
private struct DeferredRow17<Element, Row: View>: View {
    let element: Element
    let builder: (Element) -> Row
    var body: Row { builder(element) }
}

// Open the source collection once. Casting a just-built row from Any to
// EncoreExpandable copies the entire opaque result with its value witnesses.
// In particular that can retain uninitialized fields of conditional content
// from a newer SDK. Dispatch structural rows through the generic constraint.
private protocol StructuralRows17 {
    @MainActor func projectRows17(_ values: ContainerValues) -> [Part]
}

private func needsProjection17<T>(_ type: T.Type) -> Bool {
    if T.self == EmptyView.self || T.self is any SectionSource.Type { return true }
    return (T.self as? any EncoreExpandable.Type)?.needsStructure17 ?? false
}

extension ForEach: StructuralRows17 where Content: View & EncoreExpandable {
    @MainActor fileprivate func projectRows17(_ values: ContainerValues) -> [Part] {
        let build = content
        var rows: [Part] = []
        rows.reserveCapacity(data.count)
        for element in data {
            rows.append(contentsOf: Content.projectRow17(element, build, values))
        }
        return rows
    }
}

extension ForEach: EncoreExpandable where Content: View {
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        if Content.self == EmptyView.self { return [] }
        if needsProjection17(Content.self), let structural = self as? any StructuralRows17 {
            return structural.projectRows17(values)
        }
        let build = content
        if Content.self is any SectionSource.Type {
            return data.map { (view: build($0), values: values) }
        }
        return data.map { element in
            (view: DeferredRow17(element: element, builder: build), values: values)
        }
    }
}
extension Group: EncoreExpandable where Content: View {
    fileprivate static var needsStructure17: Bool { needsProjection17(Content.self) }
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        guard let content = Mirror(reflecting: self).children.first?.value else { return [] }
        return parts(content, values)
    }
}
extension Optional: EncoreExpandable where Wrapped: View {
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        guard let self else { return [] }
        return parts(self, values)
    }
}
extension _ConditionalContent: EncoreExpandable where TrueContent: View, FalseContent: View {
    // A one-to-one conditional needs neither a Mirror nor an eager copy.
    // Leave active-branch selection and view identity to SwiftUI.
    fileprivate static var needsStructure17: Bool {
        needsProjection17(TrueContent.self) || needsProjection17(FalseContent.self)
    }
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        for storage in Mirror(reflecting: self).children {
            for branch in Mirror(reflecting: storage.value).children { return parts(branch.value, values) }
        }
        return []
    }
}
extension _ContainerValueWritingModifier: EncoreValueWriter {
    fileprivate func encoreWrite(_ values: inout ContainerValues) { values[keyPath: keyPath] = value }
}
extension ModifiedContent: EncoreExpandable where Content: View, Modifier: ViewModifier {
    private static var writesTag17: Bool {
        // Match only the outermost modifier type. Substring matching would falsely
        // capture container modifiers (overlay, background, sheet, contextMenu) whose
        // nested view hierarchy happens to contain `.tag(...)`, forcing eager copies
        // of large composite SwiftUI modifiers outside the view graph.
        let kind = String(reflecting: Modifier.self)
        guard let open = kind.firstIndex(of: "<") else { return false }
        let head = kind[..<open]
        if head == "_TagTraitWritingModifier" || head.hasSuffix("._TagTraitWritingModifier") {
            return true
        }
        guard head == "_TraitWritingModifier" || head.hasSuffix("._TraitWritingModifier") else {
            return false
        }
        let arg = kind[kind.index(after: open)...]
        let argHead = arg.firstIndex(of: "<").map { arg[..<$0] } ?? arg
        return argHead == "TagValueTraitKey" || argHead.hasSuffix(".TagValueTraitKey")
    }
    fileprivate static var needsStructure17: Bool { Modifier.self is any EncoreValueWriter.Type || writesTag17 }
    private static func updatedValues17(_ values: ContainerValues, modifier: Modifier) -> ContainerValues {
        var updated = values
        if let writer = modifier as? any EncoreValueWriter {
            writer.encoreWrite(&updated)
        } else if writesTag17 {
            let mirror = Mirror(reflecting: modifier)
            if let value = mirror.descendant("tag") as? any Hashable {
                updated.storeTag17(value, optional: mirror.descendant("includeOptional") as? Bool ?? false)
            } else if let value = mirror.descendant("value", "tagged") as? any Hashable {
                updated.storeTag17(value, optional: false)
            }
        }
        return updated
    }
    @MainActor fileprivate static func projectRow17<Element>(_ element: Element, _ build: @escaping (Element) -> Self,
                                                              _ values: ContainerValues) -> [Part] {
        if !writesTag17 && needsProjection17(Content.self) {
            return build(element).encoreParts(values)
        }
        // Extract only the trait. Keep the row in its original generic type
        // until SwiftUI renders it, including the original selection modifier.
        let projected = values.projecting17 {
            updatedValues17(values.resolved17(), modifier: build(element).modifier)
        }
        return [(DeferredRow17(element: element, builder: build), projected)]
    }
    @MainActor fileprivate func encoreParts(_ values: ContainerValues) -> [Part] {
        guard Self.needsStructure17 else { return [(self, values)] }
        let updated = Self.updatedValues17(values.resolved17(), modifier: modifier)
        if Self.writesTag17 { return [(self, updated)] }
        return parts(content, updated)
    }
}

@MainActor private func subviews(of view: some View) -> [Subview] {
    // A section's content has already been resolved. Wrapping it in a
    // single AnyView loses both the individual row IDs and their values.
    if let rows = view as? SubviewsCollection { return Array(rows) }
    if let rows = view as? SubviewsCollectionSlice { return Array(rows) }
    if let row = view as? Subview { return [row] }
    return subviews(parts(view, ContainerValues()))
}

@MainActor private func subviews(_ parts: [Part]) -> [Subview] {
    parts.enumerated().map { index, part in
        let view = part.view
        return Subview(index: index, content: AnyView(view), values: part.values)
    }
}

public struct ForEachSubviewCollection<Content: View>: RandomAccessCollection {
    let elements: [Subview]
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }
    public subscript(index: Int) -> Subview { elements[index] }
}

public struct SectionConfiguration: Identifiable {
    public struct ID: Hashable { let index: Int }
    public let id: ID
    public let header: SubviewsCollection
    public let content: SubviewsCollection
    public let footer: SubviewsCollection
    public let containerValues: ContainerValues
}

// Read the compatibility type directly. For the opaque system type, only
// split known fields. Preserve the whole view if the layout is unfamiliar.
private typealias Fields = (header: any View, rows: any View, footer: any View)
private protocol SectionSource {
    @MainActor var sectionFields: Fields? { get }
}

func isSectionResult(_ type: Any.Type) -> Bool { type is any SectionSource.Type }

extension Section: SectionSource where Parent: View, Content: View, Footer: View {
    fileprivate var sectionFields: Fields? {
        (header, isExpanded?.wrappedValue == false ? EmptyView() as any View : content, footer)
    }
}
extension SwiftUI.Section: SectionSource where Parent: View, Content: View, Footer: View {
    fileprivate var sectionFields: Fields? {
        let mirror = Mirror(reflecting: self)
        guard let header = mirror.descendant("header") as? Parent,
              let content = mirror.descendant("content") as? Content,
              let footer = mirror.descendant("footer") as? Footer else { return nil }
        let expanded = mirror.descendant("isExpanded") as? Binding<Bool>
        if expanded?.wrappedValue == false { return (header, EmptyView(), footer) }
        return (header, content, footer)
    }
}

@MainActor private func sections(_ elements: [Part]) -> [SectionConfiguration] {
    var result: [SectionConfiguration] = []
    var loose: [Part] = []
    func append(_ rows: [Part], header: [Part] = [], footer: [Part] = [], values: ContainerValues = ContainerValues()) {
        guard !rows.isEmpty || !header.isEmpty || !footer.isEmpty else { return }
        result.append(SectionConfiguration(id: .init(index: result.count), header: SubviewsCollection(subviews(header)),
                                           content: SubviewsCollection(subviews(rows)), footer: SubviewsCollection(subviews(footer)),
                                           containerValues: values))
    }
    for part in elements {
        guard let fields = (part.view as? any SectionSource)?.sectionFields else {
            loose.append(part)
            continue
        }
        append(loose)
        loose.removeAll(keepingCapacity: true)
        append(parts(fields.rows, ContainerValues()), header: parts(fields.header, ContainerValues()),
               footer: parts(fields.footer, ContainerValues()), values: part.values)
    }
    append(loose)
    return result
}

public struct SectionCollection: RandomAccessCollection {
    let elements: [SectionConfiguration]
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }
    public subscript(index: Int) -> SectionConfiguration { elements[index] }
}

public struct ForEachSectionCollection<Content: View>: RandomAccessCollection {
    let elements: [SectionConfiguration]
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }
    public subscript(index: Int) -> SectionConfiguration { elements[index] }
}

public struct GroupSectionsOfContent<Sections: View, Content: View>: View {
    let base: Sections
    let transform: (SectionCollection) -> Content
    public var body: some View {
        let elements = parts(base, ContainerValues())
        if elements.contains(where: { $0.view is any SectionSource }) {
            transform(SectionCollection(elements: sections(elements)))
        } else {
            // Keep SwiftUI's resolved children for custom containers.
            GroupElementsOfContent(base: base) { children in
                let group = SectionConfiguration(id: .init(index: 0), header: SubviewsCollection([]), content: children,
                                                 footer: SubviewsCollection([]), containerValues: ContainerValues())
                return transform(SectionCollection(elements: children.isEmpty ? [] : [group]))
            }
        }
    }
}

extension Group {
    public init<Base: View, Result: View>(sections view: Base, transform: @escaping (SectionCollection) -> Result)
        where Content == GroupSectionsOfContent<Base, Result> {
        self.init { GroupSectionsOfContent(base: view, transform: transform) }
    }
}
extension ForEach {
    public init<V: View>(subviews view: V, content: @escaping (Subview) -> Content)
        where Data == ForEachSubviewCollection<Content>, ID == Subview.ID, Content: View {
        self.init(ForEachSubviewCollection<Content>(elements: MainActor.assumeIsolated { subviews(of: view) }), id: \.id, content: content)
    }
    public init<V: View>(sections view: V, content: @escaping (SectionConfiguration) -> Content)
        where Data == ForEachSectionCollection<Content>, ID == SectionConfiguration.ID, Content: View {
        self = MainActor.assumeIsolated {
            let all: [SectionConfiguration]
            if let form = view as? FormStyleConfiguration.Content {
                // Form style content is opaque until SwiftUI resolves its list.
                // Keep the proxy alongside the single provisional section.
                let rows = SubviewsCollection(form: form)
                all = [SectionConfiguration(id: .init(index: 0), header: SubviewsCollection([]), content: rows,
                                            footer: SubviewsCollection([]), containerValues: ContainerValues())]
            } else {
                all = sections(parts(view, ContainerValues()))
            }
            return Self(ForEachSectionCollection<Content>(elements: all), id: \.id, content: content)
        }
    }
}
