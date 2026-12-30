// Adapted from px86-dev/Encore-Lite at a2d1492. Compile alongside
// CoreTextAttributes.swift so the view modifier and attributed-run key
// always use the same Codable storage and public LineHeight metadata.
import Foundation

@_silgen_name("encore_line_height_rule")
public func encoreLineHeightRule(_ height: AttributedString.LineHeight, _ factor: inout CGFloat, _ points: inout CGFloat) {
    switch height.baselineInterval {
    case .variable: (factor, points) = (0, 0)
    case .multiple(let value): (factor, points) = (value, 0)
    case .leading(let value): (factor, points) = (1, value)
    case .exact(let value): (factor, points) = (0, value)
    }
}
