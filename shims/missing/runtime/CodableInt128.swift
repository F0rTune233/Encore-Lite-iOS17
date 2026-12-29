// Int128 / UInt128 default implementations of the Codable container protocols (Swift 6.0,
// stdlib/public/core/Codable.swift). Compile with -module-abi-name Swift.
//
// The defaults throw, as Apple's do ("has not implemented support"). Apple throws typeMismatch(Int128.self) /
// invalidValue(value); both box the type or value as Any, which needs Int128 metadata that iOS 16's libswiftCore
// does not have, so the same DecodingError / EncodingError types are thrown with a String instead.
// decodeIfPresent / encodeIfPresent / encode(contentsOf:) keep Apple's behaviour for nil and empty input.

private func _decodingUnsupported(_ type: String, _ codingPath: [any CodingKey]) -> DecodingError {
  .dataCorrupted(.init(codingPath: codingPath, debugDescription: "Decoder has not implemented support for " + type))
}

private func _encodingUnsupported(_ type: String, _ codingPath: [any CodingKey]) -> EncodingError {
  .invalidValue(type, .init(codingPath: codingPath, debugDescription: "Encoder has not implemented support for " + type))
}

extension SingleValueDecodingContainer {
  public func decode(_ type: Int128.Type) throws -> Int128 { throw _decodingUnsupported("Int128", codingPath) }
  public func decode(_ type: UInt128.Type) throws -> UInt128 { throw _decodingUnsupported("UInt128", codingPath) }
}

extension SingleValueEncodingContainer {
  public mutating func encode(_ value: Int128) throws { throw _encodingUnsupported("Int128", codingPath) }
  public mutating func encode(_ value: UInt128) throws { throw _encodingUnsupported("UInt128", codingPath) }
}

#if ENCORE_IOS26
// Some encoders share a concrete implementation between single-value and
// unkeyed containers. Use the single-value witness for exactly representable
// values. Never truncate, stringify numbers or call the same overload again.
private func encoreWriteScalar<C: SingleValueEncodingContainer>(_ dest: inout C, _ number: Int64) throws {
  try dest.encode(number)
}
private func encoreWriteScalar<C: SingleValueEncodingContainer>(_ dest: inout C, _ number: UInt64) throws {
  try dest.encode(number)
}
extension SingleValueEncodingContainer where Self: UnkeyedEncodingContainer {
  @_silgen_name("$ss28SingleValueEncodingContainerPss07UnkeyedcD0RzrlE6encodeyys6Int128VKF")
  public mutating func encoreWriteSigned128(_ value: Int128) throws {
    guard let number = Int64(exactly: value) else {
      throw _encodingUnsupported("Int128", (self as any SingleValueEncodingContainer).codingPath)
    }
    try encoreWriteScalar(&self, number)
  }
  @_silgen_name("$ss28SingleValueEncodingContainerPss07UnkeyedcD0RzrlE6encodeyys7UInt128VKF")
  public mutating func encoreWriteUnsigned128(_ value: UInt128) throws {
    guard let number = UInt64(exactly: value) else {
      throw _encodingUnsupported("UInt128", (self as any SingleValueEncodingContainer).codingPath)
    }
    try encoreWriteScalar(&self, number)
  }
}
#endif

extension UnkeyedDecodingContainer {
  public mutating func decode(_ type: Int128.Type) throws -> Int128 {
    throw _decodingUnsupported("Int128", codingPath)
  }
  public mutating func decode(_ type: UInt128.Type) throws -> UInt128 {
    throw _decodingUnsupported("UInt128", codingPath)
  }
  public mutating func decodeIfPresent(_ type: Int128.Type) throws -> Int128? {
    guard try !isAtEnd && !decodeNil() else { return nil }
    throw _decodingUnsupported("Int128", codingPath)
  }
  public mutating func decodeIfPresent(_ type: UInt128.Type) throws -> UInt128? {
    guard try !isAtEnd && !decodeNil() else { return nil }
    throw _decodingUnsupported("UInt128", codingPath)
  }
}

extension UnkeyedEncodingContainer {
  public mutating func encode(_ value: Int128) throws { throw _encodingUnsupported("Int128", codingPath) }
  public mutating func encode(_ value: UInt128) throws { throw _encodingUnsupported("UInt128", codingPath) }
  public mutating func encode<T: Sequence>(contentsOf sequence: T) throws where T.Element == Int128 {
    for _ in sequence { throw _encodingUnsupported("Int128", codingPath) }
  }
  public mutating func encode<T: Sequence>(contentsOf sequence: T) throws where T.Element == UInt128 {
    for _ in sequence { throw _encodingUnsupported("UInt128", codingPath) }
  }
}

extension KeyedDecodingContainerProtocol {
  public func decode(_ type: Int128.Type, forKey key: Key) throws -> Int128 {
    throw _decodingUnsupported("Int128", codingPath + [key])
  }
  public func decode(_ type: UInt128.Type, forKey key: Key) throws -> UInt128 {
    throw _decodingUnsupported("UInt128", codingPath + [key])
  }
  public func decodeIfPresent(_ type: Int128.Type, forKey key: Key) throws -> Int128? {
    guard try contains(key) && !decodeNil(forKey: key) else { return nil }
    throw _decodingUnsupported("Int128", codingPath + [key])
  }
  public func decodeIfPresent(_ type: UInt128.Type, forKey key: Key) throws -> UInt128? {
    guard try contains(key) && !decodeNil(forKey: key) else { return nil }
    throw _decodingUnsupported("UInt128", codingPath + [key])
  }
}

extension KeyedEncodingContainerProtocol {
  public mutating func encode(_ value: Int128, forKey key: Key) throws {
    throw _encodingUnsupported("Int128", codingPath + [key])
  }
  public mutating func encode(_ value: UInt128, forKey key: Key) throws {
    throw _encodingUnsupported("UInt128", codingPath + [key])
  }
  public mutating func encodeIfPresent(_ value: Int128?, forKey key: Key) throws {
    if value != nil { throw _encodingUnsupported("Int128", codingPath + [key]) }
  }
  public mutating func encodeIfPresent(_ value: UInt128?, forKey key: Key) throws {
    if value != nil { throw _encodingUnsupported("UInt128", codingPath + [key]) }
  }
}
