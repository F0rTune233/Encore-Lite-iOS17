#if ENCORE_MOBILE
import SwiftUI

// Apps built with a recent SDK compile both sides of availability checks into
// `View.task` and `View.tag`: the new modifier on the newest OS and the older
// one everywhere else. The running OS always takes the older branch, but the
// app still needs the new modifier *types* to build the metadata of the
// result (`_ConditionalContent<ModifiedContent<…, New>, ModifiedContent<…, Old>>`).
// A missing type yields NULL metadata and SwiftUI traps while instantiating it.
//
// These stand-ins keep the names, generic shape, layout and initializers the
// apps use and apply the equivalent iOS 16 modifier when asked to render.

#if ENCORE_TAG17
@_silgen_name("encoreWriteTag17")
@MainActor private func writeTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView
#endif

/// `_TagTraitWritingModifier` is frozen in the SDK, so its layout is fixed.
/// Calling `content.tag(tag)` from `-module-abi-name SwiftUI` collides with the
/// SDK's inlined `SwiftUICore._TagTraitWritingModifier.init`; keep the metadata
/// and frozen layout intact without self-colliding.
@frozen public struct _TagTraitWritingModifier<TagValue: Hashable>: ViewModifier {
    public let tag: TagValue
    public let includeOptional: Bool
    @inlinable public init(tag: TagValue, includeOptional: Bool) {
        self.tag = tag
        self.includeOptional = includeOptional
    }
    @MainActor public func body(content: Content) -> some View {
#if ENCORE_TAG17
        writeTag17(content, tag, includeOptional)
#else
        content
#endif
    }
}

#if ENCORE_IOS26
// Open the concrete tag type in the module which owns its frozen layout.
// Only the builder crosses the type-erasure boundary, never an initialized row.
private protocol DirectRowTag17 {
    static var tagTypes17: (Any.Type, Any.Type) { get }
    static func extract17<Base: View, Element>(_ base: Base.Type, _ element: Element,
                                               _ builder: Any) -> ((any Hashable), Bool)?
}
extension _TagTraitWritingModifier: DirectRowTag17 {
    fileprivate static var tagTypes17: (Any.Type, Any.Type) { (TagValue.self, TagValue?.self) }
    fileprivate static func extract17<Base: View, Element>(_ base: Base.Type, _ element: Element,
                                                           _ builder: Any) -> ((any Hashable), Bool)? {
        guard let build = builder as? (Element) -> ModifiedContent<Base, Self> else { return nil }
        let row = build(element)
        return (row.modifier.tag, row.modifier.includeOptional)
    }
}

@_silgen_name("encoreRowTagTypes17")
public func rowTagTypes17(_ type: Any.Type) -> (Any.Type, Any.Type)? {
    (type as? any DirectRowTag17.Type)?.tagTypes17
}

@_silgen_name("encoreReadRowTag17")
public func readRowTag17<Base: View, Element>(_ type: Any.Type, _ base: Base.Type,
                                              _ element: Element, _ builder: Any) -> ((any Hashable), Bool)? {
    (type as? any DirectRowTag17.Type)?.extract17(base, element, builder)
}
#endif

private final class EncoreTaskHolder {
    var task: Task<Void, Never>?
    func start(priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        task?.cancel()
        task = Task(priority: priority, operation: action)
    }
    func cancel() {
        task?.cancel()
        task = nil
    }
    deinit { task?.cancel() }
}

private struct EncoreTaskView<Content: View>: View {
    let content: Content
    let priority: TaskPriority
    let action: @Sendable () async -> Void
    @State private var holder = EncoreTaskHolder()

    var body: some View {
        content
            .onAppear { holder.start(priority: priority, action: action) }
            .onDisappear { holder.cancel() }
    }
}

private struct EncoreTaskValueView<Content: View, ID: Equatable>: View {
    let content: Content
    let id: ID
    let priority: TaskPriority
    let action: @Sendable () async -> Void
    @State private var holder = EncoreTaskHolder()

    var body: some View {
        content
            .onAppear { holder.start(priority: priority, action: action) }
            .onChange(of: id) { _ in holder.start(priority: priority, action: action) }
            .onDisappear { holder.cancel() }
    }
}

// Both task modifiers are resilient: clients reach them only through the
// initializer below and the type's metadata.
@available(iOS 18.0, *)
public struct _TaskModifier2: ViewModifier {
    let priority: TaskPriority
    let action: @Sendable () async -> Void

    nonisolated public init(name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        self.priority = priority
        nonisolated(unsafe) let run = action
        self.action = { await run() }
    }
    public func body(content: Content) -> some View {
        EncoreTaskView(content: content, priority: priority, action: action)
    }
}

@available(iOS 18.0, *)
public struct _TaskValueModifier2<ID: Equatable>: ViewModifier {
    let id: ID
    let priority: TaskPriority
    let action: @Sendable () async -> Void

    nonisolated public init(id: ID, name: String, executorPreference taskExecutor: (any TaskExecutor)?, priority: TaskPriority,
                action: sending @escaping @isolated(any) () async -> Void) {
        self.id = id
        self.priority = priority
        nonisolated(unsafe) let run = action
        self.action = { await run() }
    }
    public func body(content: Content) -> some View {
        EncoreTaskValueView(content: content, id: id, priority: priority, action: action)
    }
}
#endif
