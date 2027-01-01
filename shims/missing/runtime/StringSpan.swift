// The bytes of a string where they lie, for `String.utf8.span` and `Substring.utf8.span` (iOS 26). StringSpan.c has Apple's names for it.
// A string's bytes are in the string itself when there are up to 15 of them, so it is about the place of the string, not its value.
import Foundation

private final class Kept { let text: String; init(_ text: String) { self.text = text } }

private func bytes(of text: String) -> (UnsafeRawPointer, Int) {
    if let found = text.utf8.withContiguousStorageIfAvailable({ (UnsafeRawPointer($0.baseAddress!), $0.count) }) { return found }        // and whoever asks holds the text
    var copy = text                 // one of Objective-C's: iOS 26 keeps the converted text with it, here it lives until the pool is emptied
    copy.makeContiguousUTF8()
    if copy.utf8.count < 16 { copy.reserveCapacity(32) }                    // on the heap, whose bytes stay where they are
    let kept = Unmanaged.passRetained(Kept(copy)).autorelease().takeUnretainedValue()
    return kept.text.utf8.withContiguousStorageIfAvailable { (UnsafeRawPointer($0.baseAddress!), $0.count) }!
}
private func isSmall(_ text: UnsafeRawPointer) -> Bool { text.load(fromByteOffset: 8, as: UInt64.self) >> 61 & 1 == 1 }

@_silgen_name("encore_string_bytes")
public func encoreStringBytes(_ place: UnsafeRawPointer) -> (UnsafeRawPointer, Int) {
    if isSmall(place) { return (place, Int(place.load(fromByteOffset: 8, as: UInt64.self) >> 56 & 15)) }
    return bytes(of: place.load(as: String.self))
}
// Where it starts and ends in the whole string, then that.
@_silgen_name("encore_substring_bytes")
public func encoreSubstringBytes(_ place: UnsafeRawPointer) -> (UnsafeRawPointer, Int) {
    let from = Int(place.load(as: UInt64.self) >> 16), to = Int(place.load(fromByteOffset: 8, as: UInt64.self) >> 16)
    if isSmall(place + 16) { return (place + 16 + from, to - from) }
    let whole = (place + 16).load(as: String.self)
    if let found = whole.utf8.withContiguousStorageIfAvailable({ (UnsafeRawPointer($0.baseAddress! + from), to - from) }) { return found }
    return bytes(of: String(place.load(as: Substring.self)))
}
