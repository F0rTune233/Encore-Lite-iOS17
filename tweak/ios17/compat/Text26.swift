// Adapted from px86-dev/Encore-Lite at a2d1492 for the iOS 17.0 library.
// Fonts and text of iOS 26. Module SwiftUI (module-abi-name). A stand-in that returns zero is a font without anything in it here, and SwiftUI ends
// as soon as it compares that with another one (Hermes Agent).
import CoreText
import SwiftUI
import UIKit

// MARK: - Fonts

extension Font {
    // Present in the iOS 17.0 SwiftUI export index.
    @_silgen_name("$s7SwiftUI4FontV08platformC02inSo9CTFontRefaAC7ContextV_tF")
    func encorePlatformFont(in context: Font.Context) -> CTFont

    // SwiftUI has no font that is a part of another one before iOS 26, so this is one of the size it has right now: it follows a new text size
    // when the view is made again.
    @_silgen_name("$s7SwiftUI4FontV6scaled2byAC12CoreGraphics7CGFloatV_tF")
    public func encoreScaled(by factor: CGFloat) -> Font {
        guard factor != 1, factor > 0, factor.isFinite else { return self }
        var values = EnvironmentValues()
        let traits = UITraitCollection.current
        if let size = ContentSizeCategory(traits.preferredContentSizeCategory) { values.sizeCategory = size }
        if traits.legibilityWeight == .bold { values.legibilityWeight = .bold }
        let font = encorePlatformFont(in: values.fontResolutionContext)
        let size = CTFontGetSize(font) * factor
        guard size.isFinite && size > 0 else { return self }
        return Font(CTFontCreateCopyWithAttributes(font, size, nil, nil))
    }

    public struct Resolved: Hashable, @unchecked Sendable {
        public let ctFont: CTFont
        init(_ font: CTFont) { ctFont = font }

        private var traits: CTFontSymbolicTraits { CTFontGetSymbolicTraits(ctFont) }
        private func trait(_ key: CFString) -> CGFloat { ((CTFontCopyTraits(ctFont) as NSDictionary)[key as String] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0 }
        private func hasFeature(_ type: Int, _ selector: Int) -> Bool {
            let settings = CTFontCopyFeatureSettings(ctFont) as? [[String: Any]] ?? []
            return settings.contains { $0[kCTFontFeatureTypeIdentifierKey as String] as? Int == type && $0[kCTFontFeatureSelectorIdentifierKey as String] as? Int == selector }
        }
        public var isBold: Bool { traits.contains(.traitBold) }
        public var isItalic: Bool { traits.contains(.traitItalic) }
        public var isMonospaced: Bool { traits.contains(.traitMonoSpace) }
        public var pointSize: CGFloat { CTFontGetSize(ctFont) }
        public var weight: Font.Weight {
            let known: [(CGFloat, Font.Weight)] = [(-0.8, .ultraLight), (-0.6, .thin), (-0.4, .light), (0, .regular), (0.23, .medium), (0.3, .semibold), (0.4, .bold), (0.56, .heavy), (0.62, .black)]
            let value = trait(kCTFontWeightTrait)
            return known.min { abs($0.0 - value) < abs($1.0 - value) }!.1
        }
        public var width: Font.Width { Font.Width(trait(kCTFontWidthTrait)) }
        public var leading: Font.Leading {
            let bits = traits.rawValue          // kCTFontTraitTightLeading, kCTFontTraitLooseLeading
            return bits & 1 << 15 != 0 ? .tight : bits & 1 << 16 != 0 ? .loose : .standard
        }
        public var isLowercaseSmallCaps: Bool { hasFeature(kLowerCaseType, kLowerCaseSmallCapsSelector) }
        public var isUppercaseSmallCaps: Bool { hasFeature(kUpperCaseType, kUpperCaseSmallCapsSelector) }
        public var isSmallCaps: Bool { isLowercaseSmallCaps && isUppercaseSmallCaps }

        public static func == (a: Self, b: Self) -> Bool { CFEqual(a.ctFont, b.ctFont) }
        public func hash(into hasher: inout Hasher) { hasher.combine(CFHash(ctFont)) }
    }
    public func resolve(in context: Font.Context) -> Font.EncoreText26::Resolved { Font.EncoreText26::Resolved(encorePlatformFont(in: context)) }

    public static var `default`: Font { .body }

    public func bold(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::bold() : self }
    public func italic(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::italic() : self }
    public func monospaced(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::monospaced() : self }
    public func smallCaps(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::smallCaps() : self }
    public func lowercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::lowercaseSmallCaps() : self }
    public func uppercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? self.SwiftUI::uppercaseSmallCaps() : self }

    public func pointSize(_ size: CGFloat) -> Font {
        guard size.isFinite && size > 0 else { return self }
        var values = EnvironmentValues()
        let traits = UITraitCollection.current
        if let category = ContentSizeCategory(traits.preferredContentSizeCategory) { values.sizeCategory = category }
        if traits.legibilityWeight == .bold { values.legibilityWeight = .bold }
        let font = encorePlatformFont(in: values.fontResolutionContext)
        return Font(CTFontCreateCopyWithAttributes(font, size, nil, nil))
    }
}

// MARK: - Height of lines

@_silgen_name("encore_line_height_rule")
private func lineHeightRule(_ height: AttributedString.LineHeight, _ factor: inout CGFloat, _ points: inout CGFloat)

// The font a view was given before this: the environment that gets here does not have it yet.
private func givenFont(_ view: Any, _ depth: Int = 0) -> Font? {
    guard depth < 12 else { return nil }
    let parts = Mirror(reflecting: view).children
    if view is Text {
        for case let modifier in Mirror(reflecting: parts.first { $0.label == "modifiers" }?.value ?? []).children.reversed() {
            if let part = Mirror(reflecting: modifier.value).children.first, part.label == "font" { return part.value as? Font }
        }
        return nil
    }
    if let modifier = parts.first(where: { $0.label == "modifier" })?.value as? _EnvironmentKeyWritingModifier<Font?> { return modifier.value }
    return parts.first { $0.label == "content" }.flatMap { givenFont($0.value, depth + 1) }
}

// What the lines have more than their font goes between them, and lines that are to be closer are drawn so. The first line stays as high as it is.
private struct LineHeightLook: ViewModifier {
    let factor: CGFloat, points: CGFloat, font: Font?
    @Environment(\.self) private var values
    func body(content: Content) -> some View {
        let font = (font ?? values.font ?? .body).encorePlatformFont(in: values.fontResolutionContext)
        let own = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let wanted = CTFontGetSize(font) * factor + points
        let applies = wanted.isFinite && wanted > 0 && own.isFinite && own > 0
        return content
            .environment(\.lineSpacing, applies ? max(0, wanted - own) : values.lineSpacing)
            .environment(\._lineHeightMultiple, applies && wanted < own ? wanted / own : values._lineHeightMultiple)
    }
}

extension View {
    nonisolated public func lineHeight(_ lineHeight: AttributedString.LineHeight?) -> some View {
        var factor: CGFloat = 0, points: CGFloat = 0
        if let lineHeight { lineHeightRule(lineHeight, &factor, &points) }
        return modifier(LineHeightLook(factor: factor, points: points, font: lineHeight == nil ? nil : givenFont(self)))
    }
}

// MARK: - Fields

extension TextField where Label == Text {
    @_disfavoredOverload nonisolated public init(_ titleResource: LocalizedStringResource, text: Binding<String>) {
        self.init(text: text, prompt: nil) { Text(titleResource) }
    }
}
