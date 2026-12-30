// Use the installed CoreGlyphs catalogue. OS-specific names cannot be
// inferred by sorting a set of symbol aliases from an unrelated release.
import Foundation

private func symbolTable<T>(_ name: String, fallback: T) -> T {
    for path in ["/System/Library/CoreServices/CoreGlyphs.bundle",
                 "/System/Library/PrivateFrameworks/SFSymbols.framework"] {
        guard let resource = Bundle(path: path)?.url(forResource: name, withExtension: "plist"),
              let data = try? Data(contentsOf: resource, options: .mappedIfSafe),
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let table = value as? T else { continue }
        return table
    }
    return fallback
}

public let symbol_order: [String] = symbolTable("symbol_order", fallback: [])
public let private_symbol_order: [String] = symbolTable("private_symbol_order", fallback: [])
public let nofill_to_fill: [String: String] = symbolTable("nofill_to_fill", fallback: [:])
public let private_nofill_to_fill: [String: String] = symbolTable("private_nofill_to_fill", fallback: [:])
