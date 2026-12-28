// Declaration-only copy of Swift 6.2's Span (swift-6.4.2 stdlib/public/core/Span/Span.swift) for iOS 17.
//
// iOS 17.0's libswiftCore has no Span, yet an app built with a newer SDK can import its nominal type
// descriptor ($ss4SpanVMn) and metadata accessor ($ss4SpanVMa).  Both are weak imports and arrive as NULL
// on iOS 17.  As with InlineArrayDecl.swift and the OutputSpan declaration at the end of UTF8SpanDecl.swift,
// compiling the declaration with -module-abi-name Swift makes the compiler emit Apple's exact symbols with
// an ABI-compatible generic struct metadata pattern.
//
// Layout and the methods used by UTF8SpanDecl.swift (init(), init(_unsafeStart:count:), and
// withUnsafeBufferPointer(_:)) are Apple's, without the SwiftCompatibilitySpan availability attributes.
// This file must be compiled in the same module as UTF8SpanDecl.swift: its UTF8Span.span property then
// uses this Span's value witnesses instead of importing them from an iOS 26 libswiftCore.
// Build registration: add this file to the rel_files tuple in ios26_runtime() in
// tweak/ios17/build_compat.py (the same swiftc call that compiles UTF8SpanDecl.swift).

@frozen
@safe
public struct Span<Element: ~Copyable>: ~Escapable, Copyable, BitwiseCopyable {
  /// The starting address of this `Span`.
  @usableFromInline
  internal let _pointer: UnsafeRawPointer?

  /// The number of elements in this `Span`.
  @usableFromInline
  internal let _count: Int

  /// Create an empty span.
  @_alwaysEmitIntoClient
  @inline(__always)
  @lifetime(immortal)
  public init() {
    unsafe _pointer = nil
    _count = 0
  }

  /// Unsafely create a `Span` over initialized memory.
  @unsafe
  @_alwaysEmitIntoClient
  @inline(__always)
  @lifetime(borrow pointer)
  internal init(
    _unchecked pointer: UnsafeRawPointer?,
    count: Int
  ) {
    unsafe _pointer = pointer
    _count = count
  }
}

extension Span: @unchecked Sendable where Element: Sendable & ~Copyable {}

extension Span where Element: ~Copyable {
  /// The number of elements in the span.
  @_alwaysEmitIntoClient
  public var count: Int { _count }

  /// A Boolean value indicating whether the span is empty.
  @_alwaysEmitIntoClient
  @_transparent
  public var isEmpty: Bool { _count == 0 }

  /// The representation for an index in `Span`.
  public typealias Index = Int

  /// The indices that are valid for subscripting the span, in ascending order.
  @_alwaysEmitIntoClient
  public var indices: Range<Index> { 0..<count }

  /// Constructs a new span over the items within the supplied range of indices.
  @_alwaysEmitIntoClient
  @lifetime(copy self)
  public func extracting(_ bounds: Range<Index>) -> Self {
    _precondition(
      UInt(bitPattern: bounds.lowerBound) <= UInt(bitPattern: _count) &&
      UInt(bitPattern: bounds.upperBound) <= UInt(bitPattern: _count),
      "Index range out of bounds"
    )
    return unsafe extracting(unchecked: bounds)
  }

  /// Constructs a new span over the supplied range without validating it.
  @unsafe
  @_alwaysEmitIntoClient
  @lifetime(copy self)
  public func extracting(unchecked bounds: Range<Index>) -> Self {
    let delta = bounds.lowerBound &* MemoryLayout<Element>.stride
    let newStart = unsafe _pointer?.advanced(by: delta)
    let newSpan = unsafe Span(_unchecked: newStart, count: bounds.count)
    // As a trivial value, 'newStart' does not formally depend on the lifetime of 'self'.
    return unsafe _overrideLifetime(newSpan, copying: self)
  }

  /// Unsafely create a `Span` over initialized memory.
  @_alwaysEmitIntoClient
  @lifetime(borrow buffer)
  @unsafe
  public init(
    _unsafeElements buffer: UnsafeBufferPointer<Element>
  ) {
    let baseAddress = unsafe UnsafeRawPointer(buffer.baseAddress)
    _precondition(
      ((Int(bitPattern: baseAddress) &
        (MemoryLayout<Element>.alignment &- 1)) == 0),
      "baseAddress must be properly aligned to access Element"
    )
    let span = unsafe Span(_unchecked: baseAddress, count: buffer.count)
    self = unsafe _overrideLifetime(span, borrowing: buffer)
  }

  /// Unsafely create a `Span` over initialized memory.
  @_alwaysEmitIntoClient
  @lifetime(borrow pointer)
  @unsafe
  public init(
    _unsafeStart pointer: UnsafePointer<Element>,
    count: Int
  ) {
    _precondition(count >= 0, "Count must not be negative")
    let buf = unsafe UnsafeBufferPointer(start: pointer, count: count)
    let span = unsafe Span(_unsafeElements: buf)
    self = unsafe _overrideLifetime(span, borrowing: pointer)
  }
}

// The public access hatch through which UTF8SpanDecl.swift reads the pointer and count without depending
// on Span's stdlib-internal stored properties.
extension Span where Element: ~Copyable {
  /// Calls a closure with a pointer to the viewed contiguous storage.
  @_alwaysEmitIntoClient
  @_transparent
  @safe
  public func withUnsafeBufferPointer<E: Error, Result: ~Copyable>(
    _ body: (_ buffer: UnsafeBufferPointer<Element>) throws(E) -> Result
  ) throws(E) -> Result {
    let bytes = unsafe UnsafeRawBufferPointer(
      start: _pointer, count: _count &* MemoryLayout<Element>.stride
    )
    return try unsafe bytes.withMemoryRebound(to: Element.self) {
      buffer throws(E) -> Result in
      try unsafe body(buffer)
    }
  }
}
