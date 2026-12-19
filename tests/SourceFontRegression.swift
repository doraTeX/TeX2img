import AppKit

// Checks the default source font (the monospaced system font, SF Mono), what stands in for it, the sizes kept, the
// saved fonts read back and the name Settings shows. No window is shown.

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if condition { print("PASS: \(message)") } else { print("FAIL: \(message)"); failures += 1 }
}

let system = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
let available = NSFontManager.shared.availableFonts

let font = SourceFont.defaultFont()
check(SourceFont.isSystemMonospaced(font) && font.fontName == system.fontName && font.pointSize == 13,
      "a new user's font is the monospaced system font at 13 points (\(font.fontName) \(font.pointSize))")
check(font.isFixedPitch, "the default font is fixed pitch")
check(SourceFont.displayName(font) == "SF Mono Regular", "Settings names the default font SF Mono Regular (\(SourceFont.displayName(font)))")
let bigger = SourceFont.defaultFont(size: 20)
check(SourceFont.isSystemMonospaced(bigger) && bigger.pointSize == 20, "the default font of a size keeps the size")

let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
view.font = font
check(view.font?.fontName == font.fontName, "a text view takes the default font")

check(SourceFont.size(.nan) == 13 && SourceFont.size(.infinity) == 13, "a size that is not finite is 13")
check(SourceFont.size(0.5) == 1 && SourceFont.size(1000) == 288 && SourceFont.size(14) == 14, "sizes are kept between 1 and 288")

let menlo = SourceFont.defaultFont(size: 15, systemFont: nil, available: available)
check(menlo.fontName == "Menlo-Regular" && menlo.pointSize == 15, "without the monospaced system font, Menlo stands in (\(menlo.fontName))")
let fixed = NSFont.userFixedPitchFont(ofSize: 15)!
let withoutMenlo = available.filter { $0 != "Menlo-Regular" }
let second = SourceFont.defaultFont(size: 15, systemFont: nil, available: withoutMenlo)
check(withoutMenlo.contains(fixed.fontName) ? second.fontName == fixed.fontName : second.fontName == NSFont.systemFont(ofSize: 15).fontName,
      "without Menlo, the user's fixed-pitch font stands in (\(second.fontName))")
let last = SourceFont.defaultFont(size: 15, systemFont: nil, available: [])
check(last.fontName == NSFont.systemFont(ofSize: 15).fontName && last.pointSize == 15, "with none of them, the system font stands in")

let helvetica = SourceFont.saved(name: "Helvetica", size: 14)
check(helvetica.fontName == "Helvetica" && helvetica.pointSize == 14, "a saved font stays")
check(SourceFont.displayName(helvetica) == helvetica.displayName, "Settings shows another font by its own name")
let osaka = SourceFont.saved(name: "Osaka-Mono", size: 16)
check(SourceFont.isSystemMonospaced(osaka) && osaka.pointSize == 16, "a saved Osaka-Mono, the old default, follows the new default at its size")
let missing = SourceFont.saved(name: "No Such Font 4f2a", size: 17)
check(SourceFont.isSystemMonospaced(missing) && missing.pointSize == 17, "a saved font that is not installed gives the default at its size")
let none = SourceFont.saved(name: nil, size: nil)
check(SourceFont.isSystemMonospaced(none) && none.pointSize == 13, "no saved font gives the default at 13 points")
let huge = SourceFont.saved(name: "Menlo-Regular", size: 1000)
check(huge.fontName == "Menlo-Regular" && huge.pointSize == 288, "a saved size is kept to 288")
let savedSystem = SourceFont.saved(name: font.fontName, size: 18)
check(SourceFont.isSystemMonospaced(savedSystem) && savedSystem.pointSize == 18, "a saved monospaced system font comes back by its name")

let semibold = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
check(SourceFont.isSystemMonospaced(semibold) && SourceFont.displayName(semibold).hasPrefix("SF Mono ") &&
      SourceFont.displayName(semibold) != "SF Mono Regular", "another weight is named SF Mono and its face (\(SourceFont.displayName(semibold)))")
check(!SourceFont.isSystemMonospaced(helvetica) && !SourceFont.isSystemMonospaced(menlo), "other fonts are not the monospaced system font")

// Restore Default is dimmed only for what it gives: SF Mono Regular at 13 points (TeXShop 6.01).
check(SourceFont.isDefault(font), "the default font at 13 points is the default")
check(!SourceFont.isDefault(bigger), "the default font at another size is not the default")
check(!SourceFont.isDefault(semibold), "another weight at 13 points is not the default")
check(!SourceFont.isDefault(SourceFont.saved(name: "Menlo-Regular", size: 13)), "another font at 13 points is not the default")
check(!SourceFont.isDefault(nil), "no font is not the default")

exit(failures == 0 ? 0 : 1)
