// Adapted from px86-dev/Encore-Lite at a2d1492. Compile alongside
// CoreTextAttributes.swift so the view modifier and attributed-run keys
// always use the same Codable storage and public CoreText metadata.
import Foundation

#if ENCORE_CORETEXT_ATTRS
// Standalone fallback definitions when compiled without CoreTextAttributes.swift.
extension AttributedString {
    public enum TextAlignment: CaseIterable, Codable, Hashable, Sendable {
        case left
        case center
        case right
    }
}

extension AttributeScopes.CoreTextAttributes {
    @frozen public enum TextAlignmentAttribute: CodableAttributedStringKey, Sendable {
        public typealias Value = AttributedString.TextAlignment
        public static let name: String = "CoreText.TextAlignment"
        public static let runBoundaries: AttributedString.AttributeRunBoundaries? = nil
    }
}
#else
// CoreTextAttributes.swift declares AttributedString.LineHeight,
// AttributedString.TextAlignment, LineHeightAttribute, and TextAlignmentAttribute
// in the same CoreText module. Add the iOS 26 protocol conformances here.
extension AttributeScopes.CoreTextAttributes.LineHeightAttribute: CodableAttributedStringKey, Sendable {}
extension AttributeScopes.CoreTextAttributes.TextAlignmentAttribute: Sendable {}
#endif

@_silgen_name("encore_line_height_rule")
public func encoreLineHeightRule(_ height: AttributedString.LineHeight, _ factor: inout CGFloat, _ points: inout CGFloat) {
    switch height.baselineInterval {
    case .variable: (factor, points) = (0, 0)
    case .multiple(let value): (factor, points) = (value, 0)
    case .leading(let value): (factor, points) = (1, value)
    case .exact(let value): (factor, points) = (0, value)
    }
}

@_silgen_name("encore_text_alignment_rule")
public func encoreTextAlignmentRule(_ alignment: AttributedString.TextAlignment) -> Int32 {
    switch alignment {
    case .left: return 0
    case .center: return 1
    case .right: return 2
    }
}
