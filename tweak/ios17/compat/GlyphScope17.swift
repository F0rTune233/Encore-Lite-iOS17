import Foundation
import CoreText
import SwiftUI

// Use the existing SwiftUI attribute scope. The glyph itself uses the same
// CoreText value and Codable representation as the iOS 17 text bridge.
extension AttributeScopes.SwiftUIAttributes {
    @frozen public enum AdaptiveImageGlyphAttribute: CodableAttributedStringKey, Sendable {
        case key
        public typealias Value = AttributedString.AdaptiveImageGlyph
        public static let name = "CTAdaptiveImageGlyph"
        nonisolated(unsafe) public static var inheritedByAddedText = false
        public static var runBoundaries: AttributedString.AttributeRunBoundaries? { .character("\u{FFFC}") }
    }

    public var adaptiveImageGlyph: AttributeScopes.SwiftUIAttributes.EncoreGlyphScope17::AdaptiveImageGlyphAttribute {
        .key
    }
}
