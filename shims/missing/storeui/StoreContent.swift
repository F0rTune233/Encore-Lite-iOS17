// The builder iOS 18 added to SubscriptionStoreView: groups and sections of plans (module _StoreKit_SwiftUI).
#if ENCORE_STOREUI17
import _StoreKit_SwiftUI
#endif
import StoreKit
import SwiftUI

/// What the builder's pieces come down to.
public struct StoreNode {
    struct Section { var isIncluded: (Product) -> Bool; var header: AnyView?; var footer: AnyView? }
    struct Group { var isIncluded: (Product) -> Bool; var label: AnyView; var marketing: AnyView?; var sections: [Section] }
    var sections: [Section] = []
    var makeGroups: ([Product]) -> [Group] = { _ in [] }
    func groups(_ products: [Product]) -> [Group] { makeGroups(products) }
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
    nonisolated(unsafe) var products: [Product] = []
    nonisolated(unsafe) var productIDs: [Product.ID] = []
    @State var loaded: [Product] = []

    // Only supply descriptive content. The enclosing iOS 17
    // SubscriptionStoreView owns its product controls and price display.
    public var body: some View {
        let available = products.isEmpty ? loaded.filter { productIDs.contains($0.id) } : products
        return StoreDescriptions17(nodes: content._encoreNodes, products: available)
            .task(id: productIDs) {
                guard !productIDs.isEmpty else { return }
                do {
                    let fetched = try await Product.products(for: productIDs)
                    try Task.checkCancellation()
                    loaded = productIDs.compactMap { key in fetched.first { $0.id == key } }
                } catch {
                    if !Task.isCancelled { loaded = [] }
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

private struct StoreDescriptions17: View {
    let nodes: [StoreNode]
    let products: [Product]

    private func sections(_ sections: [StoreNode.Section], products: [Product]) -> some View {
        ForEach(sections.indices, id: \.self) { index in
            let section = sections[index]
            if products.isEmpty || products.contains(where: section.isIncluded) {
                section.header
                section.footer
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(nodes.indices, id: \.self) { index in
                let node = nodes[index]
                let groups = node.groups(products)
                sections(node.sections, products: products)
                ForEach(groups.indices, id: \.self) { i in
                    let group = groups[i]
                    let matches = products.filter(group.isIncluded)
                    if products.isEmpty || !matches.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            group.label.font(.headline)
                            group.marketing
                            sections(group.sections, products: matches)
                        }
                    }
                }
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
            var ids: [GroupID] = []
            for id in products.map(transform) where !ids.contains(id) { ids.append(id) }
            return ids.map { id in .init(isIncluded: { transform($0) == id }, label: AnyView(label(id)), marketing: MarketingContent.self == AutomaticSubscriptionStoreMarketingContent.self ? nil : marketing.map { AnyView($0(id)) }, sections: []) }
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
public struct SubscriptionOptionGroupStyleOutput {}
public struct AutomaticSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle { public init() {}; public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) {} }
public struct TabsSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle { public init() {}; public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) {} }
public struct LinksSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle { public init() {}; public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) {} }
extension SubscriptionOptionGroupStyle where Self == AutomaticSubscriptionOptionGroupStyle { public static var automatic: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == TabsSubscriptionOptionGroupStyle { public static var tabs: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == LinksSubscriptionOptionGroupStyle { public static var links: Self { Self() } }
extension View { nonisolated public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some View { self } }
extension StoreContent {
    nonisolated private func same() -> some StoreContent { self }
    public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some StoreContent { same() }
    nonisolated public func storeButton(_ visibility: Visibility, for buttonKinds: StoreButtonKind...) -> some StoreContent { same() }
    #if !ENCORE_STOREUI17
    nonisolated public func subscriptionStoreControlStyle<S: SubscriptionStoreControlStyle>(_ style: S, placement: S.Placement = .automatic) -> some StoreContent { same() }
    #endif
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: SubscriptionStoreControlBackground) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle, in shape: some Shape) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreButtonLabel(_ label: SubscriptionStoreButtonLabel) -> some StoreContent { same() }
    public func productDescription(_ visibility: Visibility) -> some StoreContent { same() }
}
