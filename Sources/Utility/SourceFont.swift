import AppKit

/// The font of the source, the preamble and the output (TeXShop 6.01). New users get the monospaced system font (SF Mono).
/// AppKit gives it by a public method, but it is not among the fonts of the Font panel and its names begin with a dot.
enum SourceFont {
    /// The size of a new user's font.
    static let defaultSize: CGFloat = 13

    /// A size of the source font: 13 for one that is not finite, otherwise kept between 1 and 288 (the largest size the
    /// Font panel lists).
    static func size(_ size: CGFloat) -> CGFloat {
        guard size.isFinite else { return defaultSize }
        return min(max(size, 1), 288)
    }

    /// Whether `font` is the monospaced system font, in any weight, slant or size. The family is compared with the one
    /// AppKit gives now, so no name of it is written here.
    static func isSystemMonospaced(_ font: NSFont?) -> Bool {
        guard let font = present(font), let family = present(.monospacedSystemFont(ofSize: 12, weight: .regular))?.familyName,
              !family.isEmpty else { return false }
        return font.familyName == family
    }

    /// The default font of `size`, from `systemFont` (the monospaced system font, or nil where there is none); failing
    /// that the first of Menlo and the user's fixed-pitch font that is among `available` (the names of the fonts of the
    /// Font panel); failing both, the system font.
    static func defaultFont(size: CGFloat, systemFont: NSFont?, available: [String]) -> NSFont {
        let size = Self.size(size)
        // Looked up by name: the object monospacedSystemFont returns is not safe to hand to NSTextView.setFont: later.
        if let system = present(systemFont), let stable = present(NSFont(name: system.fontName, size: size)) {
            return stable
        }
        if let menlo = present(NSFont(name: "Menlo-Regular", size: size)), available.contains(menlo.fontName) {
            return menlo
        }
        if let fixed = present(.userFixedPitchFont(ofSize: size)), available.contains(fixed.fontName) {
            return fixed
        }
        return .systemFont(ofSize: size)
    }

    /// The default font of `size`.
    static func defaultFont(size: CGFloat = defaultSize) -> NSFont {
        let size = Self.size(size)
        return defaultFont(size: size, systemFont: .monospacedSystemFont(ofSize: size, weight: .regular),
                           available: NSFontManager.shared.availableFonts)
    }

    /// Whether `font` is already what Restore Default gives: the default font at the default size (TeXShop 6.01).
    static func isDefault(_ font: NSFont?) -> Bool {
        guard let font = present(font) else { return false }
        let standard = defaultFont()
        return font.fontName == standard.fontName && font.pointSize == standard.pointSize
    }

    /// The font that a saved name and size give: the saved face when there is one, at a size kept between 1 and 288;
    /// otherwise the default font at that size. A saved Osaka-Mono is the old built-in default, so it follows the new one.
    static func saved(name: String?, size: CGFloat?) -> NSFont {
        let size = Self.size(size ?? defaultSize)
        if let name, name != "Osaka-Mono", let font = present(NSFont(name: name, size: size)) {
            return font
        }
        return defaultFont(size: size)
    }

    /// The name of `font` in Settings: "SF Mono" and its face for the monospaced system font, whose own display name
    /// begins with a dot (and says Light for every weight); the display name of any other font.
    static func displayName(_ font: NSFont) -> String {
        guard isSystemMonospaced(font) else { return font.displayName ?? font.fontName }
        if let face = font.fontDescriptor.object(forKey: .face) as? String, !face.isEmpty {
            return "SF Mono \(face)"
        }
        return "SF Mono"
    }

    /// NSFont is a class, so a value typed as non-optional can still be a null pointer. setFont: raises on that.
    /// Not inlined: the compiler would otherwise delete the check because the static type is non-optional.
    @inline(never)
    @_optimize(none)
    static func present(_ font: NSFont?) -> NSFont? { font }
}
