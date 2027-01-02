// Shared by the SwiftUI presentation and its host-independent tests.
// Preserve the builder's group identity as StoreKit refreshes the catalog.
enum StoreCatalog17 {
    struct Key: Hashable, Identifiable {
        var value: AnyHashable
        var occurrence: Int
        var id: Key { self }
    }
    static func keys(_ values: [AnyHashable]) -> [Key] {
        var counts = [AnyHashable: Int]()
        return values.map { value in
            let count = counts[value, default: 0]
            counts[value] = count + 1
            return Key(value: value, occurrence: count)
        }
    }

    // Evaluate the application's grouping closure once per product. Labels,
    // details and filters must agree, even if the closure reads changing state.
    static func partition<Item, GroupID: Hashable>(
        _ items: [Item], by id: (Item) -> String, group: (Item) -> GroupID
    ) -> [(GroupID, Set<String>)] {
        var order: [GroupID] = []
        var members: [GroupID: Set<String>] = [:]
        for item in items {
            let value = group(item)
            if members[value] == nil { order.append(value) }
            members[value, default: []].insert(id(item))
        }
        return order.map { ($0, members[$0] ?? []) }
    }

    static func ordered<Item>(_ items: [Item], ids: [String], by key: (Item) -> String) -> [Item] {
        var catalog = Dictionary(items.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { catalog.removeValue(forKey: $0) }
    }
}

#if !ENCORE_STORE_PRESENTATION_TEST
// The builder iOS 18 added to SubscriptionStoreView: groups and sections of plans (module _StoreKit_SwiftUI).
#if ENCORE_STOREUI17
import _StoreKit_SwiftUI
#endif
import StoreKit
import SwiftUI

// StoreContent methods may be called off the main actor. Save their values,
// then build SwiftUI views on the main actor when the builder is evaluated.
// Apply native modifiers only to descendant StoreKit views. A subscription
// control outside marketingContent remains entirely owned by iOS 17.
struct StoreAppearance17 {
    typealias Wrapper = @MainActor (AnyView) -> AnyView
    var native: [Wrapper] = []
    var item: Wrapper?
    var panel: Wrapper?
    var description: Visibility?

    @MainActor func apply<V: View>(_ view: V) -> AnyView {
        let content = AnyView(view)
        return native.reduce(panel?(content) ?? content) { $1($0) }
    }
}
#if ENCORE_STOREUI17
private struct StyledStore17<Base: StoreContent>: StoreContent {
    nonisolated(unsafe) let base: Base
    nonisolated(unsafe) let update: (inout StoreAppearance17) -> Void
    nonisolated init(_ base: Base, update: @escaping (inout StoreAppearance17) -> Void) {
        self.base = base
        self.update = update
    }
    var body: Base { return base }
    var _encoreNodes: [StoreNode] {
        var nodes = base._encoreNodes
        let update = self.update
        for i in nodes.indices {
            for j in nodes[i].sections.indices { update(&nodes[i].sections[j].appearance) }
            let make = nodes[i].makeGroups
            nodes[i].makeGroups = { products in
                var groups = make(products)
                for j in groups.indices { update(&groups[j].appearance) }
                return groups
            }
        }
        return nodes
    }
}

private struct PlanCaptions17: View {
    let products: [Product]
    let appearance: StoreAppearance17
    let showNames: Bool
    var body: some View {
        if showNames || appearance.description == .visible || appearance.item != nil {
            ForEach(products, id: \.id) { product in
                let caption = AnyView(VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: product.displayName).font(.subheadline)
                    if appearance.description == .visible && !product.description.isEmpty {
                        Text(verbatim: product.description).font(.footnote).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading))
                appearance.item?(caption) ?? caption
            }
        }
    }
}
#endif

/// What the builder's pieces come down to.
public struct StoreNode {
    struct Section {
        var isIncluded: (Product) -> Bool
        var header: AnyView?
        var footer: AnyView?
        var appearance = StoreAppearance17()
    }
    struct Group {
        var isIncluded: (Product) -> Bool
        var label: AnyView
        var marketing: AnyView?
        var sections: [Section]
        var key: AnyHashable?
        var appearance = StoreAppearance17()
    }
    var sections: [Section] = []
    var makeGroups: ([Product]) -> [Group] = { _ in [] }
    func groups(_ products: [Product]) -> [Group] { makeGroups(products) }
    #if ENCORE_STOREUI17
    var groupStyle: SubscriptionOptionGroupStyleOutput?
    #endif
}

@MainActor @preconcurrency public protocol StoreContent {
    associatedtype Body: StoreContent
    @StoreContentBuilder var body: Body { get }
    associatedtype _IdentifiedView: View
    var _identifiedContent: IdentifiedStoreContent<_IdentifiedView> { get }
    var _encoreNodes: [StoreNode] { get }
}
public struct IdentifiedStoreContent<IdentifiedView: View> { let view: IdentifiedView }
extension StoreContent {
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { Body.self == Never.self ? [] : body._encoreNodes }
}
extension Never: StoreContent { public typealias Body = Never }
extension Optional: StoreContent where Wrapped: StoreContent {
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { self?._encoreNodes ?? [] }
}
extension _ConditionalContent: StoreContent where TrueContent: StoreContent, FalseContent: StoreContent {
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        for child in Mirror(reflecting: self).children.flatMap({ [$0.value] + Mirror(reflecting: $0.value).children.map(\.value) }) { if let content = child as? any StoreContent { return content._encoreNodes } }
        return []
    }
}
public struct TupleStoreContent<each Content: StoreContent>: StoreContent, Sendable {
    nonisolated(unsafe) let content: (repeat each Content)
    public var body: Never { return fatalError() }
    public var _identifiedContent: IdentifiedStoreContent<TupleView<(repeat (each Content)._IdentifiedView)>> {
        IdentifiedStoreContent(view: TupleView((repeat (each content)._identifiedContent.view)))
    }
    public typealias _IdentifiedView = TupleView<(repeat (each Content)._IdentifiedView)>
    public var _encoreNodes: [StoreNode] {
        var nodes: [StoreNode] = []
        repeat nodes += (each content)._encoreNodes
        return nodes
    }
}
struct AnyStoreContent: StoreContent {
    let nodes: [StoreNode]
    var body: Never { return fatalError() }
    var _encoreNodes: [StoreNode] { nodes }
}
@MainActor @resultBuilder public struct StoreContentBuilder {
    nonisolated public static func buildBlock<each Content: StoreContent>(_ content: repeat each Content) -> TupleStoreContent<repeat each Content> { TupleStoreContent(content: (repeat each content)) }
    nonisolated public static func buildExpression<Content: StoreContent>(_ content: Content) -> some StoreContent { content }
    nonisolated public static func buildIf<Content: StoreContent>(_ section: Content?) -> Content? { section }
    nonisolated public static func buildEither<TrueContent: StoreContent, FalseContent: StoreContent>(first: TrueContent) -> _ConditionalContent<TrueContent, FalseContent> { Choice.first(first) }
    nonisolated public static func buildEither<TrueContent: StoreContent, FalseContent: StoreContent>(second: FalseContent) -> _ConditionalContent<TrueContent, FalseContent> { Choice.second(second) }
    nonisolated public static func buildLimitedAvailability(_ content: any StoreContent) -> some StoreContent { MainActor.assumeIsolated { AnyStoreContent(nodes: content._encoreNodes) } }
}
/// ViewBuilder makes `_ConditionalContent` of views only; its layout is an enum of the two.
private enum Choice<First, Second> {
    case one(First), other(Second)
    static func first(_ value: First) -> _ConditionalContent<First, Second> { unsafeBitCast(Choice.one(value), to: _ConditionalContent<First, Second>.self) }
    static func second(_ value: Second) -> _ConditionalContent<First, Second> { unsafeBitCast(Choice.other(value), to: _ConditionalContent<First, Second>.self) }
}

public struct SubscriptionStoreContentView<Content: StoreContent>: View, Sendable {
    nonisolated(unsafe) let content: Content
    #if ENCORE_STOREUI17
    nonisolated(unsafe) var products: [Product]?
    nonisolated(unsafe) var productIDs: [Product.ID]?
    @State var loaded: [Product] = []
    @State var loadedFor: [Product.ID] = []

    private var available: [Product] {
        if let products {
            return StoreCatalog17.ordered(products.filter { $0.subscription != nil }, ids: products.map(\.id), by: \.id)
        }
        if let productIDs, productIDs == loadedFor { return loaded }
        return []
    }

    // Only supply descriptive content. The enclosing iOS 17
    // SubscriptionStoreView owns its product controls and price display.
    public var body: some View {
        let plans = available
        let groupOnly = products == nil && productIDs == nil
        return Group {
            // An explicit empty or stale catalog must not make every
            // eligibility predicate appear to match. groupID has no public
            // product feed on 17, so keep its static marketing only.
            if groupOnly || !plans.isEmpty {
                StoreDescriptions17(nodes: content._encoreNodes, products: plans)
            }
        }.task(id: productIDs) {
            guard let productIDs, !productIDs.isEmpty else { return }
            do {
                let fetched = try await Product.products(for: productIDs)
                try Task.checkCancellation()
                loaded = StoreCatalog17.ordered(fetched.filter { $0.subscription != nil }, ids: productIDs, by: \.id)
                loadedFor = productIDs
            } catch {
                if !Task.isCancelled { loaded = []; loadedFor = [] }
            }
        }
    }
    #else
    public var body: some View { AutomaticSubscriptionStoreMarketingContent() }
    #endif
}
#if ENCORE_STOREUI17
extension View {
    @usableFromInline nonisolated func _productDescription(_ visibility: Visibility) -> some View {
        productDescriptionHidden(visibility == .hidden)
    }
}

private struct StoreGroupKey17: EnvironmentKey {
    static let defaultValue = SubscriptionOptionGroupStyleOutput()
}
private extension EnvironmentValues {
    var encoreStoreGroupStyle17: SubscriptionOptionGroupStyleOutput {
        get { self[StoreGroupKey17.self] }
        set { self[StoreGroupKey17.self] = newValue }
    }
}

private struct StoreSections17: View {
    let sections: [StoreNode.Section]
    let products: [Product]

    var inherited: StoreAppearance17 = .init()
    var showNames = false

    var body: some View {
        ForEach(sections.indices, id: \.self) { index in
            let section = sections[index]
            let matching = products.filter(section.isIncluded)
            if products.isEmpty || !matching.isEmpty {
                section.appearance.apply(VStack(alignment: .leading, spacing: 6) {
                    section.header
                    PlanCaptions17(products: matching, appearance: captions(section), showNames: showNames || sections.count > 1)
                    section.footer
                })
            }
        }
    }

    private func captions(_ section: StoreNode.Section) -> StoreAppearance17 {
        var options = section.appearance
        options.description = options.description ?? inherited.description
        options.item = options.item ?? inherited.item
        return options
    }
}

// The native 17.0 subscription view controls the purchase options. Switch
// only the explanatory content and show the matching products by name.
@_silgen_name("encoreWriteTag17")
@MainActor private func storeTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView

private struct StoreGroups17: View {
    let groups: [StoreNode.Group]
    let products: [Product]
    let layout: SubscriptionOptionGroupStyleOutput.Layout
    @State private var selected: StoreCatalog17.Key?
    @State private var details: StoreCatalog17.Key?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var keys: [StoreCatalog17.Key] {
        StoreCatalog17.keys(groups.enumerated().map { index, group in
            if let key = group.key { return key }
            let ids = products.filter(group.isIncluded).map(\.id).sorted()
            return ids.isEmpty ? AnyHashable(index) : AnyHashable(ids)
        })
    }

    private func descriptions(_ group: StoreNode.Group) -> some View {
        let plans = products.filter(group.isIncluded)
        return group.appearance.apply(VStack(alignment: .leading, spacing: 8) {
            group.marketing
            if group.sections.isEmpty {
                PlanCaptions17(products: plans, appearance: group.appearance, showNames: groups.count > 1)
            } else {
                StoreSections17(sections: group.sections, products: plans, inherited: group.appearance, showNames: groups.count > 1)
            }
        })
    }

    private func picker(_ ids: [StoreCatalog17.Key], index: Int) -> some View {
        let selection = Binding(get: {
            if let selected, ids.contains(selected) { return selected }
            return ids[index]
        }, set: { selected = $0 })
        return Picker(selection: selection, content: {
            ForEach(ids.indices, id: \.self) { i in storeTag17(groups[i].label, ids[i], false) }
        }, label: { groups[index].label })
    }

    @ViewBuilder var body: some View {
        if let first = groups.first {
            let ids = keys
            let index = selected.flatMap { ids.firstIndex(of: $0) } ?? 0
            if groups.count == 1 {
                first.label.font(.headline)
                descriptions(first)
            } else if layout == .links {
                first.label.font(.headline)
                descriptions(first)
                ForEach(ids.dropFirst()) { key in
                    if let i = ids.firstIndex(of: key) {
                        Button { details = key } label: {
                            HStack {
                                groups[i].label
                                Spacer()
                                Image(systemName: "chevron.forward").accessibilityHidden(true)
                            }.contentShape(Rectangle())
                        }
                    }
                }
                .sheet(item: $details) { key in
                    if let i = ids.firstIndex(of: key) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                groups[i].label.font(.headline)
                                descriptions(groups[i])
                            }.frame(maxWidth: .infinity, alignment: .leading).padding()
                        }.presentationDragIndicator(.visible)
                    }
                }
                .onChange(of: ids) { _, updated in
                    if let shown = details, !updated.dropFirst().contains(shown) { details = nil }
                }
            } else {
                if typeSize.isAccessibilitySize {
                    picker(ids, index: index).pickerStyle(.menu)
                } else {
                    ViewThatFits(in: .horizontal) {
                        picker(ids, index: index).pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
                        picker(ids, index: index).pickerStyle(.menu)
                    }
                }
                descriptions(groups[index]).id(ids[index])
            }
        }
    }
}

private struct StoreDescriptions17: View {
    let nodes: [StoreNode]
    let products: [Product]
    @Environment(\.encoreStoreGroupStyle17) private var style

    private struct Block {
        var sections: [StoreNode.Section]
        var groups: [StoreNode.Group]
        var layout: SubscriptionOptionGroupStyleOutput.Layout
    }
    // Tuple builders create one node per sibling. Adjacent groups of the
    // same style belong to a single switcher. Sections keep their order.
    private var blocks: [Block] {
        var result = [Block]()
        for node in nodes {
            let layout = (node.groupStyle ?? style).layout
            let groups = node.groups(products).filter { group in
                products.isEmpty || products.contains(where: group.isIncluded)
            }
            if node.sections.isEmpty, let last = result.indices.last,
               !result[last].groups.isEmpty, result[last].layout == layout {
                result[last].groups.append(contentsOf: groups)
            } else if !groups.isEmpty || !node.sections.isEmpty {
                result.append(Block(sections: node.sections, groups: groups, layout: layout))
            }
        }
        return result
    }

    var body: some View {
        let content = blocks
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(content.indices, id: \.self) { index in
                let block = content[index]
                StoreSections17(sections: block.sections, products: products)
                StoreGroups17(groups: block.groups, products: products, layout: block.layout)
            }
        }
    }
}
extension SubscriptionStoreView {
    nonisolated public init<C: StoreContent>(groupID: String, visibleRelationships: Product.SubscriptionRelationship = .all, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        self.init(groupID: groupID, visibleRelationships: visibleRelationships, marketingContent: { SubscriptionStoreContentView(content: built) })
    }
    nonisolated public init<C: StoreContent>(subscriptions: some Collection<Product>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        let plans = Array(subscriptions)
        self.init(subscriptions: plans, marketingContent: { SubscriptionStoreContentView(content: built, products: plans) })
    }
    nonisolated public init<C: StoreContent>(productIDs: some Collection<Product.ID>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        let ids = Array(productIDs)
        self.init(productIDs: ids, marketingContent: { SubscriptionStoreContentView(content: built, productIDs: ids) })
    }
}
#else
extension SubscriptionStoreView {
    nonisolated private init<C: StoreContent>(_ plans: Plans, _ content: C) where Content == SubscriptionStoreContentView<C> {
        self.plans = plans
        marketing = SubscriptionStoreContentView(content: content)
        nodes = MainActor.assumeIsolated { content._encoreNodes }
    }
    nonisolated public init<C: StoreContent>(groupID: String, visibleRelationships: Product.SubscriptionRelationship = .all, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        self.init(.group(groupID, visibleRelationships), content())
    }
    nonisolated public init<C: StoreContent>(subscriptions: some Collection<Product>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> { self.init(.given(Array(subscriptions)), content()) }
    nonisolated public init<C: StoreContent>(productIDs: some Collection<Product.ID>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> { self.init(.ids(Array(productIDs)), content()) }
}
#endif

public struct SubscriptionOptionSection<Header: View, Content: StoreContent, Footer: View>: StoreContent, Sendable {
    nonisolated(unsafe) let section: StoreNode.Section
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { [StoreNode(sections: [section])] }
}
extension SubscriptionOptionSection where Content == Never {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder header: () -> Header = { EmptyView() }, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        section = .init(isIncluded: isIncluded, header: Header.self == EmptyView.self ? nil : AnyView(header()), footer: Footer.self == EmptyView.self ? nil : AnyView(footer()))
    }
}
extension SubscriptionOptionSection where Header == Text, Content == Never {
    public init(_ title: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool, @ViewBuilder footer: () -> Footer = { EmptyView() }) { self.init(isIncluded: isIncluded, header: { Text(title) }, footer: footer) }
    @_disfavoredOverload public init(_ title: some StringProtocol, isIncluded: @escaping (Product) -> Bool, @ViewBuilder footer: () -> Footer = { EmptyView() }) { self.init(isIncluded: isIncluded, header: { Text(title) }, footer: footer) }
}

public struct AutomaticSubscriptionOptionGroupLabel: View, Sendable {
    nonisolated(unsafe) var text = "Plans"
    public var body: some View { Text(text) }
}
public struct SubscriptionOptionGroup<Content: StoreContent, Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let isIncluded: ((Product) -> Bool)?, content: Content?, label: Label, marketing: MarketingContent?
    private init(isIncluded: ((Product) -> Bool)?, content: Content?, label: Label, marketing: MarketingContent?) {
        self.isIncluded = isIncluded; self.content = content; self.label = label; self.marketing = marketing
    }
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder label: () -> Label, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never {
        self.init(isIncluded: isIncluded, content: nil, label: label(), marketing: marketingContent())
    }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder label: () -> Label, @ViewBuilder marketingContent: () -> MarketingContent) {
        self.init(isIncluded: nil, content: content(), label: label(), marketing: marketingContent())
    }
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        let sections = content?._encoreNodes.flatMap(\.sections) ?? []
        let test = isIncluded ?? { product in sections.contains { $0.isIncluded(product) } }
        let renderedMarketing = MarketingContent.self == AutomaticSubscriptionStoreMarketingContent.self ? nil : marketing.map { AnyView($0) }
        let group = StoreNode.Group(isIncluded: test, label: AnyView(label), marketing: renderedMarketing, sections: sections)
        #if ENCORE_STOREUI17
        if Label.self == AutomaticSubscriptionOptionGroupLabel.self {
            return [StoreNode(makeGroups: { products in
                var result = group
                let names = products.filter(test).map(\.displayName).filter { !$0.isEmpty }
                if !names.isEmpty { result.label = AnyView(Text(verbatim: names.joined(separator: " · "))) }
                return [result]
            })]
        }
        #endif
        return [StoreNode(makeGroups: { _ in [group] })]
    }
}
extension SubscriptionOptionGroup where MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder label: () -> Label) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: label(), marketing: nil) }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder label: () -> Label) { self.init(isIncluded: nil, content: content(), label: label(), marketing: nil) }
}
extension SubscriptionOptionGroup where Label == AutomaticSubscriptionOptionGroupLabel {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { AutomaticSubscriptionOptionGroupLabel() }, marketingContent: marketingContent) }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { AutomaticSubscriptionOptionGroupLabel() }, marketingContent: marketingContent) }
}
extension SubscriptionOptionGroup where Label == AutomaticSubscriptionOptionGroupLabel, MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: AutomaticSubscriptionOptionGroupLabel(), marketing: nil) }
    public init(@StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: AutomaticSubscriptionOptionGroupLabel(), marketing: nil) }
}
extension SubscriptionOptionGroup where Label == Text {
    public init(_ label: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { Text(label) }, marketingContent: marketingContent) }
    @_disfavoredOverload public init(_ label: some StringProtocol, isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { Text(label) }, marketingContent: marketingContent) }
    public init(_ label: LocalizedStringKey, @StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { Text(label) }, marketingContent: marketingContent) }
    @_disfavoredOverload public init(_ label: some StringProtocol, @StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { Text(label) }, marketingContent: marketingContent) }
}
extension SubscriptionOptionGroup where Label == Text, MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(_ label: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: Text(label), marketing: nil) }
    @_disfavoredOverload public init(_ label: some StringProtocol, isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: Text(label), marketing: nil) }
    public init(_ label: LocalizedStringKey, @StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: Text(label), marketing: nil) }
    @_disfavoredOverload public init(_ label: some StringProtocol, @StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: Text(label), marketing: nil) }
}
public struct SubscriptionOptionGroupSet<GroupID: Hashable, Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let transform: (Product) -> GroupID, label: (GroupID) -> Label, marketing: ((GroupID) -> MarketingContent)?
    fileprivate init(groupedBy transform: @escaping (Product) -> GroupID, label: @escaping (GroupID) -> Label, optionalMarketing: ((GroupID) -> MarketingContent)?) {
        self.transform = transform; self.label = label; marketing = optionalMarketing
    }
    public init(idType: GroupID.Type = GroupID.self, groupedBy transform: @escaping (Product) -> GroupID, @ViewBuilder label: @escaping (GroupID) -> Label, @ViewBuilder marketingContent: @escaping (GroupID) -> MarketingContent) {
        self.init(groupedBy: transform, label: label, optionalMarketing: marketingContent)
    }
    public init(idType: GroupID.Type = GroupID.self, groupedBy transform: @escaping (Product) -> GroupID, @ViewBuilder label: @escaping (GroupID) -> Label) where MarketingContent == AutomaticSubscriptionStoreMarketingContent {
        self.init(groupedBy: transform, label: label, optionalMarketing: nil)
    }
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        let (transform, label, marketing) = (transform, label, marketing)
        return [StoreNode(makeGroups: { products in
            StoreCatalog17.partition(products, by: \.id, group: transform).map { id, members in
                let promotion = MarketingContent.self == AutomaticSubscriptionStoreMarketingContent.self
                    ? nil : marketing.map { AnyView($0(id)) }
                return StoreNode.Group(isIncluded: { members.contains($0.id) }, label: AnyView(label(id)),
                                       marketing: promotion, sections: [], key: AnyHashable(id))
            }
        })]
    }
}
public struct SubscriptionPeriodGroupSet<Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let label: (Product.SubscriptionPeriod?) -> Label, marketing: ((Product.SubscriptionPeriod?) -> MarketingContent)?
    public init(@ViewBuilder marketingContent: @escaping (Product.SubscriptionPeriod?) -> MarketingContent, @ViewBuilder label: @escaping (Product.SubscriptionPeriod?) -> Label) { self.label = label; marketing = marketingContent }
    public init(@ViewBuilder marketingContent: @escaping (Product.SubscriptionPeriod?) -> MarketingContent) where Label == AutomaticSubscriptionOptionGroupLabel { label = Self.automatic; marketing = marketingContent }
    public init() where Label == AutomaticSubscriptionOptionGroupLabel, MarketingContent == AutomaticSubscriptionStoreMarketingContent { label = Self.automatic; marketing = nil }
    private static func automatic(_ period: Product.SubscriptionPeriod?) -> AutomaticSubscriptionOptionGroupLabel {
        guard let period else { return AutomaticSubscriptionOptionGroupLabel() }
        #if ENCORE_STOREUI17
        var components = DateComponents()
        switch period.unit {
        case .day: components.day = period.value
        case .week: components.weekOfMonth = period.value
        case .month: components.month = period.value
        case .year: components.year = period.value
        @unknown default: break
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.calendar = .autoupdatingCurrent
        if let result = formatter.string(from: components), !result.isEmpty {
            return AutomaticSubscriptionOptionGroupLabel(text: result)
        }
        #endif
        let words: String
        switch (period.unit, period.value) { case (.day, 7), (.week, 1): words = "Weekly"; case (.month, 1): words = "Monthly"; case (.year, 1), (.month, 12): words = "Yearly"; case (.month, let n): words = "\(n) Months"; case (_, let n): words = "\(n) \(period.unit)" }
        return AutomaticSubscriptionOptionGroupLabel(text: words)
    }
    public var body: some StoreContent {
        SubscriptionOptionGroupSet(groupedBy: { $0.subscription?.subscriptionPeriod }, label: label, optionalMarketing: marketing)
    }
}

// MARK: Modifiers. They set the look for the whole paywall when put on the view; on a part of it iOS 16 draws the same for all.

public protocol SubscriptionOptionGroupStyle { func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) }
public struct SubscriptionOptionGroupStyleOutput {
    enum Layout { case automatic, tabs, links }
    var layout: Layout = .automatic
}
public struct AutomaticSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .automatic }
}
public struct TabsSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .tabs }
}
public struct LinksSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .links }
}
extension SubscriptionOptionGroupStyle where Self == AutomaticSubscriptionOptionGroupStyle { public static var automatic: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == TabsSubscriptionOptionGroupStyle { public static var tabs: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == LinksSubscriptionOptionGroupStyle { public static var links: Self { Self() } }
extension View {
    nonisolated public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some View {
        #if ENCORE_STOREUI17
        var output = SubscriptionOptionGroupStyleOutput()
        style._transformStyle(&output)
        return environment(\.encoreStoreGroupStyle17, output)
        #else
        self
        #endif
    }
}
extension StoreContent {
    #if !ENCORE_STOREUI17
    nonisolated private func same() -> some StoreContent { self }
    #endif
    public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some StoreContent {
        #if ENCORE_STOREUI17
        var output = SubscriptionOptionGroupStyleOutput()
        style._transformStyle(&output)
        var nodes = _encoreNodes
        for index in nodes.indices { nodes[index].groupStyle = output }
        return AnyStoreContent(nodes: nodes)
        #else
        same()
        #endif
    }
    #if ENCORE_STOREUI17
    nonisolated public func storeButton(_ visibility: Visibility, for buttonKinds: StoreButtonKind...) -> some StoreContent {
        StyledStore17(self) { appearance in
            for kind in buttonKinds {
                appearance.native.append { AnyView($0.storeButton(visibility, for: kind)) }
            }
        }
    }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent {
        StyledStore17(self) { appearance in
            appearance.native.append { AnyView($0.subscriptionStoreControlBackground(backgroundStyle)) }
            if appearance.panel == nil {
                appearance.panel = { AnyView($0.padding().background(backgroundStyle)) }
            }
        }
    }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: SubscriptionStoreControlBackground) -> some StoreContent {
        StyledStore17(self) { appearance in
            appearance.native.append { AnyView($0.subscriptionStoreControlBackground(backgroundStyle)) }
        }
    }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent {
        subscriptionStorePickerItemBackground(backgroundStyle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle, in shape: some Shape) -> some StoreContent {
        StyledStore17(self) { appearance in
            // 17 supports the fill on its picker, but only the explanatory
            // plan rows here can take an arbitrary caller-provided shape.
            appearance.native.append { AnyView($0.subscriptionStorePickerItemBackground(backgroundStyle)) }
            if appearance.item == nil {
                appearance.item = { AnyView($0.padding(12).background(backgroundStyle, in: shape)) }
            }
        }
    }
    nonisolated public func subscriptionStoreButtonLabel(_ label: SubscriptionStoreButtonLabel) -> some StoreContent {
        StyledStore17(self) { appearance in
            appearance.native.append { AnyView($0.subscriptionStoreButtonLabel(label)) }
        }
    }
    public func productDescription(_ visibility: Visibility) -> some StoreContent {
        StyledStore17(self) { appearance in
            if appearance.description == nil { appearance.description = visibility }
            appearance.native.append { AnyView($0.productDescriptionHidden(visibility == .hidden)) }
        }
    }
    #else
    nonisolated public func storeButton(_ visibility: Visibility, for buttonKinds: StoreButtonKind...) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreControlStyle<S: SubscriptionStoreControlStyle>(_ style: S, placement: S.Placement = .automatic) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: SubscriptionStoreControlBackground) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle, in shape: some Shape) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreButtonLabel(_ label: SubscriptionStoreButtonLabel) -> some StoreContent { same() }
    public func productDescription(_ visibility: Visibility) -> some StoreContent { same() }
    #endif
}
#endif
