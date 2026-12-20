import CoreText
import Foundation

/// SF Mono in the Font panel (TeXShop 6.01). The default source font, the monospaced system font, is SF Mono, but the
/// Font panel does not list it (SourceFont), so once another font is chosen only Restore Default gives it back.
/// Terminal comes with SF Mono as ordinary fonts. When TeX2img starts, before anything reads the saved source font, it
/// registers those fonts for its own process only: the Font panel then lists SF Mono, and a source font saved from it
/// can be used at the next start. Nothing is copied or written, and the registration ends when TeX2img quits. Where the
/// fonts are is not documented, so this is checked on each update of macOS (tests/test_terminal_sf_mono.py); without
/// them nothing is registered, and a saved SF Mono of the panel gives the default font, as any font that cannot be used.
enum TerminalSFMono {
    /// The folder of the fonts of Terminal.
    static let fontsFolder = "/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts"

    /// The family of the fonts registered.
    static let family = "SF Mono"

    /// What `register` did.
    enum Registration {
        /// A font family named SF Mono can already be used (one the user installed).
        case alreadyAvailable
        /// The folder has no SF Mono fonts, or is missing.
        case noFonts
        /// The fonts were registered for this process.
        case registered
        /// No font could be registered.
        case failed
    }

    /// The SF Mono fonts in `folder`, by name: its files SF-Mono-*.otf. Terminal of macOS 26 and later also has the
    /// variable fonts of its own family SF Mono Terminal (SFMono-Terminal.ttf), which are not these.
    static func fontURLs(in folder: String) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.sorted()
            .filter { $0.hasPrefix("SF-Mono-") && ($0 as NSString).pathExtension.lowercased() == "otf" }
            .map { URL(fileURLWithPath: (folder as NSString).appendingPathComponent($0), isDirectory: false) }
    }

    /// Registers the SF Mono fonts of `folder` for this process only, unless `families` (the font families that can
    /// be used) already has SF Mono.
    static func register(from folder: String, families: [String]) -> Registration {
        if families.contains(family) { return .alreadyAvailable }
        let urls = fontURLs(in: folder)
        if urls.isEmpty { return .noFonts }
        // On macOS 14 to 27 the handler is called, with done, before the function returns; TeX2img does not depend on
        // what this returns. One error may stand for several files, which it lists.
        var failed = 0
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true) { errors, _ in
            for case let error as NSError in errors as NSArray {
                if let failedURLs = error.userInfo[kCTFontManagerErrorFontURLsKey as String] as? NSArray {
                    failed += max(failedURLs.count, 1)
                } else {
                    failed += 1
                }
            }
            return true
        }
        return failed < urls.count ? .registered : .failed
    }

    /// Registers the SF Mono fonts of Terminal for this process, unless SF Mono can already be used.
    @discardableResult
    static func register() -> Registration {
        let families = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
        return register(from: fontsFolder, families: families)
    }
}
