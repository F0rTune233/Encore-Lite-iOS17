import SwiftUI

#if ENCORE_IOS26
@_silgen_name("encoreContainerTag17")
@MainActor private func containerTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView
#endif

// Keep the SDK's inlined .tag implementation out of the SwiftUI ABI module
// declaring its own frozen _TagTraitWritingModifier. On 17 it writes the
// platform's TagValueTraitKey. Optional tags need a second trait on this OS.
@_silgen_name("encoreWriteTag17")
@MainActor public func writeTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView {
    #if ENCORE_IOS26
    let content = containerTag17(content, value, includeOptional)
    #endif
    if includeOptional {
        return AnyView(content.tag(value).tag(Optional.some(value)))
    }
    return AnyView(content.tag(value))
}
