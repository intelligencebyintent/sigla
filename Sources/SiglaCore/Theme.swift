import AppKit

public struct SiglaTheme: @unchecked Sendable {
    public let isDark: Bool

    public let canvasBackground: NSColor
    public let chromeBackground: NSColor
    public let surfaceBackground: NSColor
    public let codeBackground: NSColor
    public let blockquoteBackground: NSColor
    public let tableHeaderBackground: NSColor
    public let tableStripeBackground: NSColor
    public let hairline: NSColor
    public let textPrimary: NSColor
    public let textSecondary: NSColor
    public let syntaxMarker: NSColor
    public let accent: NSColor
    public let link: NSColor

    // Syntax colors
    public let codeKeyword: NSColor
    public let codeString: NSColor
    public let codeComment: NSColor
    public let codeNumber: NSColor
    public let codeType: NSColor
    public let codeProperty: NSColor

    public static let light = SiglaTheme(
        isDark: false,
        canvasBackground: NSColor(hex: 0xFAF8F4),
        chromeBackground: NSColor(hex: 0xFAF8F4),
        surfaceBackground: NSColor(hex: 0xF1EDE4),
        codeBackground: NSColor(hex: 0xF2EEE6),
        blockquoteBackground: NSColor(hex: 0xF5F0E7),
        tableHeaderBackground: NSColor(hex: 0xEFEAE0),
        tableStripeBackground: NSColor(hex: 0xF6F3EC),
        hairline: NSColor(hex: 0xE0D9CC),
        textPrimary: NSColor(hex: 0x1E1C1A),
        textSecondary: NSColor(hex: 0x7A7368),
        syntaxMarker: NSColor(hex: 0xA89F91),
        accent: NSColor(hex: 0x9A6324),
        link: NSColor(hex: 0x1E5A8A),
        codeKeyword: NSColor(hex: 0x8A3B12),
        codeString: NSColor(hex: 0x2F6B43),
        codeComment: NSColor(hex: 0x8E877B),
        codeNumber: NSColor(hex: 0x6D4A91),
        codeType: NSColor(hex: 0x1F5A8A),
        codeProperty: NSColor(hex: 0x7A541C)
    )

    public static let dark = SiglaTheme(
        isDark: true,
        canvasBackground: NSColor(hex: 0x151517),
        chromeBackground: NSColor(hex: 0x151517),
        surfaceBackground: NSColor(hex: 0x1F1F23),
        codeBackground: NSColor(hex: 0x1D1D21),
        blockquoteBackground: NSColor(hex: 0x1C1B19),
        tableHeaderBackground: NSColor(hex: 0x232226),
        tableStripeBackground: NSColor(hex: 0x1A1A1E),
        hairline: NSColor(hex: 0x2E2C31),
        textPrimary: NSColor(hex: 0xECE9E2),
        textSecondary: NSColor(hex: 0x8E887E),
        syntaxMarker: NSColor(hex: 0x68635B),
        accent: NSColor(hex: 0xCE9553),
        link: NSColor(hex: 0x73ADE0),
        codeKeyword: NSColor(hex: 0xE09260),
        codeString: NSColor(hex: 0x84B98E),
        codeComment: NSColor(hex: 0x736E66),
        codeNumber: NSColor(hex: 0xB898DC),
        codeType: NSColor(hex: 0x78B0DE),
        codeProperty: NSColor(hex: 0xD4B076)
    )

    public static func current(for appearance: NSAppearance?) -> SiglaTheme {
        let match = appearance?.bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? .dark : .light
    }

    // MARK: - Typography

    public static func headingFont(level: Int) -> NSFont {
        let size: CGFloat
        switch level {
        case 1: size = 30
        case 2: size = 23
        case 3: size = 18.5
        case 4: size = 16
        case 5: size = 14.5
        default: size = 13.5
        }
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        if let descriptor = base.fontDescriptor.withDesign(.serif) {
            return NSFont(descriptor: descriptor, size: size) ?? base
        }
        return base
    }

    public static func bodyFont(size: CGFloat = 15.5, bold: Bool = false, italic: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold ? .semibold : .regular
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if italic {
            let desc = font.fontDescriptor.withSymbolicTraits(bold ? [.bold, .italic] : .italic)
            font = NSFont(descriptor: desc, size: size) ?? NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        return font
    }

    public static func quoteFont(size: CGFloat = 15.5, bold: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold ? .semibold : .regular
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let serifDesc = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let traits: NSFontDescriptor.SymbolicTraits = bold ? [.bold, .italic] : .italic
        let italicDesc = serifDesc.withSymbolicTraits(traits)
        return NSFont(descriptor: italicDesc, size: size) ?? bodyFont(size: size, bold: bold, italic: true)
    }

    public static func monoFont(size: CGFloat = 13.5, bold: Bool = false) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }
}

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
