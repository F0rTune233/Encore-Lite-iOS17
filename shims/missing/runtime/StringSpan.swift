// StringSpan.c supplies the Swift calling convention. The caller borrows the
// original UTF8View for the span's lifetime. Inline bytes must refer to that
// storage, never a copy materialized inside withContiguousStorageIfAvailable.
import Foundation
#if canImport(ObjectiveC)
import ObjectiveC
private var utf8OwnerKey: UInt8 = 0
#endif

private typealias Bytes = (UnsafeRawPointer, Int)

private func inlineLength(_ place: UnsafeRawPointer) -> Int? {
    let flags = place.load(fromByteOffset: 8, as: UInt64.self) >> 56
    return flags & 0x20 == 0 ? nil : Int(flags & 15)
}

// NSString-backed views can be indexed in UTF-16 units. Materialize their
// actual UTF-8 bytes once and tie the buffer to the immutable backing object.
// Use NSData so even a short transcoded value has a stable address.
private func converted(_ text: String) -> NSData {
    #if canImport(ObjectiveC)
    let owner = text as NSString
    objc_sync_enter(owner)
    defer { objc_sync_exit(owner) }
    if let cached = objc_getAssociatedObject(owner, &utf8OwnerKey) as? NSData { return cached }
    let data = NSData(data: Data(text.utf8))
    objc_setAssociatedObject(owner, &utf8OwnerKey, data, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return data
    #else
    return NSData(data: Data(text.utf8))
    #endif
}

private func contiguous(_ text: String) -> Bytes? {
    text.utf8.withContiguousStorageIfAvailable { buffer -> Bytes? in
        guard let address = buffer.baseAddress else { return nil }
        return (UnsafeRawPointer(address), buffer.count)
    } ?? nil
}

@_silgen_name("encore_string_bytes")
public func encoreStringBytes(_ place: UnsafeRawPointer) -> (UnsafeRawPointer, Int) {
    if let length = inlineLength(place) { return (place, length) }
    let text = place.load(as: String.self)
    if let bytes = contiguous(text) { return bytes }
    let data = converted(text)
    return (data.bytes, data.length)
}

@_silgen_name("encore_substring_bytes")
public func encoreSubstringBytes(_ place: UnsafeRawPointer) -> (UnsafeRawPointer, Int) {
    let base = place + 16
    let slice = place.load(as: Substring.UTF8View.self)
    let text = base.load(as: String.self)
    let bytes: Bytes
    if let length = inlineLength(base) {
        bytes = (base, length)
    } else if let storage = contiguous(text) {
        bytes = storage
    } else {
        let storage = converted(text)
        bytes = (storage.bytes, storage.length)
    }
    // The boundary may lie inside a multibyte scalar. Use the UTF8View's
    // indices directly instead of constructing a (possibly repaired) String.
    let from = text.utf8.distance(from: text.utf8.startIndex, to: slice.startIndex)
    let count = slice.count
    guard from >= 0, from <= bytes.1, count >= 0, count <= bytes.1 - from else { return (base, 0) }
    return (bytes.0 + from, count)
}
