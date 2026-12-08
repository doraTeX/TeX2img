import AppKit

// The selection color of themes and the "Use system color" switches of the cursor and the selection (TeXShop 6.00):
// how a switch is read, the color drawn, the comparison of a copy with its bundled theme, and the bundled themes.
// Run through tests/test_theme_system_colors.py with the bundled themes' folder as the argument. No window is shown.

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; FileHandle.standardError.write("FAIL: \(message)\n".data(using: .utf8)!) }
}
func rgb(_ color: NSColor) -> [Int] {
    let c = color.usingColorSpace(.sRGB)!
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
}

let red: [Any] = [1, 0, 0, 1], green: [Any] = [0, 1, 0, 1]
let cursorKey = ThemeSystemColor.key(.cursor)!, selectionKey = ThemeSystemColor.key(.selection)!
check(cursorKey == "EditorInsertionPointUsesSystemColor" && selectionKey == "EditorSelectionUsesSystemColor", "switch keys as TeXShop")
check(ThemeRole.selection.key == "EditorSelection" && !ThemeRole.selection.usesOpacity, "selection key, opaque")

// A switch: its number; anything else, or nothing, reads as before the switches (theme cursor, system selection).
for (role, key, before) in [(ThemeRole.cursor, cursorKey, false), (.selection, selectionKey, true)] {
    check(ThemeSystemColor.uses(role, in: nil) == before && ThemeSystemColor.uses(role, in: [:]) == before, "\(key) missing")
    for value: Any in ["YES", [1], ["a": 1], Data()] { check(ThemeSystemColor.uses(role, in: [key: value]) == before, "\(key) not a number") }
    check(ThemeSystemColor.uses(role, in: [key: true]) && !ThemeSystemColor.uses(role, in: [key: false]), "\(key) bool")
    check(ThemeSystemColor.uses(role, in: [key: 1]) && !ThemeSystemColor.uses(role, in: [key: 0]), "\(key) integer")
}
check(!ThemeSystemColor.uses(.text, in: [cursorKey: true]), "other roles have no switch")

// The color drawn.
for dark in [false, true] {
    let theme: ThemeColors = ["EditorInsertionPoint": red, "EditorSelection": green]
    check(rgb(ThemePalette.drawnColor(.cursor, in: theme, dark: dark)) == [255, 0, 0], "theme cursor without the switch")
    check(ThemePalette.drawnColor(.selection, in: theme, dark: dark) === NSColor.selectedTextBackgroundColor, "system selection without the switch")
    var on = theme; on[cursorKey] = true; on[selectionKey] = true
    check(ThemePalette.drawnColor(.cursor, in: on, dark: dark) === ThemeSystemColor.systemColor(.cursor)!, "system cursor with the switch")
    var off = theme; off[cursorKey] = false; off[selectionKey] = false
    check(rgb(ThemePalette.drawnColor(.selection, in: off, dark: dark)) == [0, 255, 0], "theme selection with the switch off")
    check(rgb(ThemePalette.drawnColor(.selection, in: [selectionKey: false], dark: dark)) == (dark ? [0x3F, 0x63, 0x8B] : [0xB3, 0xD7, 0xFF]), "built-in selection")
    check(rgb(ThemePalette.drawnColor(.text, in: on, dark: dark)) == rgb(ThemePalette.color(.text, in: on, dark: dark)), "other roles drawn as before")
}

// A text view keeps its other selection attributes when the selection color is set, the system's included. Under the
// theme's own selection the text keeps the theme's colors (no selected text color); under the system's, the system's
// selected text color, as before (TeXShop 6.00).
let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
check(view.selectedTextAttributes[.foregroundColor] as? NSColor === NSColor.selectedTextColor, "a text view draws selected text in the system's color")
view.selectedTextAttributes = [.foregroundColor: NSColor.orange, .backgroundColor: NSColor.yellow, .underlineStyle: 1]
ThemeSystemColor.setSelectionColor(.green, of: view)
check(view.selectedTextAttributes[.backgroundColor] as? NSColor == .green, "theme selection set")
check(view.selectedTextAttributes[.foregroundColor] == nil, "the theme's colors on the theme's selection")
ThemeSystemColor.setSelectionColor(.selectedTextBackgroundColor, of: view)
check(view.selectedTextAttributes[.backgroundColor] as? NSColor === NSColor.selectedTextBackgroundColor, "system selection set again")
check(view.selectedTextAttributes[.foregroundColor] as? NSColor === NSColor.selectedTextColor, "the system's text color on the system's selection")
check(view.selectedTextAttributes[.underlineStyle] as? Int == 1, "other attributes kept")
// What the selection of a source is given: the theme's color while its switch is off, the system's while it is on.
let lightSelection = ThemePalette.drawnColor(.selection, in: [selectionKey: false, "EditorSelection": [0.92, 0.84, 0.31, 1]], dark: false)
ThemeSystemColor.setSelectionColor(lightSelection, of: view)
check(view.selectedTextAttributes[.foregroundColor] == nil && rgb(view.selectedTextAttributes[.backgroundColor] as! NSColor) == [235, 214, 79],
      "a theme's own selection keeps the text's colors")
ThemeSystemColor.setSelectionColor(ThemePalette.drawnColor(.selection, in: [selectionKey: true], dark: false), of: view)
check(view.selectedTextAttributes[.foregroundColor] as? NSColor === NSColor.selectedTextColor, "the system's selection with the system's text color")

// A copy of a bundled theme from before the switches is not "changed"; a changed switch or color is.
let bundled: ThemeColors = ["Title": "B", "EditorText": red, "EditorSelection": green, cursorKey: false, selectionKey: true]
let older: ThemeColors = ["Title": "B", "EditorText": red]
check(ThemePalette.sameSharedColors(older, bundled), "an earlier copy is the bundled theme")
check(!ThemePalette.sameSharedColors(["EditorText": red, selectionKey: false], bundled), "a switch turned off is a change")
check(!ThemePalette.sameSharedColors(["EditorText": green], bundled), "a color is a change")
check(!ThemePalette.sameUsedColors(["EditorText": red, selectionKey: false], ["EditorText": red]), "a TeXShop theme with another switch is importable")
// A color of earlier versions missing from the copy is still a change that can be restored.
check(!ThemePalette.sameSharedColors(["Title": "B"], bundled), "a missing text color is a change")
// TeXShop's bundled theme with the selection color and an earlier copy without it draw the same: not offered for import.
check(ThemePalette.sameUsedColors(older, bundled, bundled: bundled) && ThemePalette.sameUsedColors(bundled, older, bundled: bundled),
      "an earlier copy and the new bundled theme draw the same")
// An earlier copy, and a theme of the same name elsewhere (TeXShop's) with a selection color of its own: they differ,
// since turning the switch off gives the copy the bundled color.
var customRed = bundled; customRed["EditorSelection"] = red
check(!ThemePalette.sameUsedColors(customRed, older, bundled: bundled) && !ThemePalette.sameUsedColors(older, customRed, bundled: bundled),
      "an earlier copy and a theme with its own selection color differ")
// A theme without a cursor color, using the system's: turning the switch off gives it the default cursor color, not the
// bundled one, so a theme of the same name storing the bundled cursor color differs.
var withoutCursor = bundled; withoutCursor["EditorInsertionPoint"] = nil; withoutCursor[cursorKey] = true
var withCursor = bundled; withCursor["EditorInsertionPoint"] = green; withCursor[cursorKey] = true
var bundledWithCursor = bundled; bundledWithCursor["EditorInsertionPoint"] = green
check(!ThemePalette.sameUsedColors(withoutCursor, withCursor, bundled: bundledWithCursor), "a missing cursor color is not the bundled one")
// Without a bundled theme of the name (a theme of the user's own without the color), a stored color counts.
check(!ThemePalette.sameUsedColors(older, bundled), "a stored selection color counts for a theme without a bundled one")
check(!ThemePalette.sameUsedColors(older, ["EditorText": red, "EditorSelection": green, selectionKey: false]), "a selection drawn in the theme's color counts")
// Both using the system's color, with stored colors of their own that differ: they differ (the colors come back when the
// switch is turned off).
check(!ThemePalette.sameUsedColors(["EditorText": red, "EditorInsertionPoint": red, cursorKey: true],
                                   ["EditorText": red, "EditorInsertionPoint": green, cursorKey: true]), "stored cursor colors that differ count")
check(!ThemePalette.sameUsedColors(["EditorText": red, "EditorSelection": red, selectionKey: true],
                                   ["EditorText": red, "EditorSelection": green, selectionKey: true]), "stored selection colors that differ count")
check(!ThemePalette.sameUsedColors(["EditorText": red, "EditorSelection": red, selectionKey: false],
                                   ["EditorText": red, "EditorSelection": green, selectionKey: false]), "selection colors drawn differ")

// A dark theme that takes the system's selection is given the system's selection of a dark window in a light window,
// with white selected text as there; a light theme, a theme without a background, and a dark window keep the system's,
// and a theme with its switch off its own color (TeXShop fc5611fc2).
do {
    let darkGround: ThemeColors = ["EditorText": [0.87, 0.95, 0.93, 1], "EditorBackground": [0.12, 0.14, 0.15, 1], selectionKey: true]
    let lightGround: ThemeColors = ["EditorText": [0.1, 0.2, 0.2, 1], "EditorBackground": [0.98, 0.97, 0.94, 1], selectionKey: true]
    let darkSelection = ThemeSystemColor.darkSystemSelectionColor
    check(darkSelection != NSColor.selectedTextBackgroundColor && ThemeSystemColor.luminance(darkSelection) < 0.18, "the dark system selection: \(darkSelection)")
    check(ThemePalette.drawnColor(.selection, in: darkGround, dark: false) == darkSelection, "a dark theme in a light window")
    check(ThemePalette.drawnColor(.selection, in: darkGround, dark: true) == NSColor.selectedTextBackgroundColor, "a dark theme in a dark window")
    check(ThemePalette.drawnColor(.selection, in: lightGround, dark: false) == NSColor.selectedTextBackgroundColor, "a light theme in a light window")
    check(ThemePalette.drawnColor(.selection, in: lightGround, dark: true) == NSColor.selectedTextBackgroundColor, "a light theme in a dark window")
    var noGround = darkGround
    noGround["EditorBackground"] = nil
    check(ThemePalette.drawnColor(.selection, in: noGround, dark: false) == NSColor.selectedTextBackgroundColor, "a theme without a background")
    // Just under and at the lightness that tells a dark ground (0.18).
    var edge = darkGround
    edge["EditorBackground"] = [0.46, 0.46, 0.46, 1]
    check(ThemePalette.drawnColor(.selection, in: edge, dark: false) == darkSelection, "a ground of luminance \(ThemeSystemColor.luminance(ThemePalette.color(.background, in: edge, dark: false)))")
    edge["EditorBackground"] = [0.47, 0.47, 0.47, 1]
    check(ThemePalette.drawnColor(.selection, in: edge, dark: false) == NSColor.selectedTextBackgroundColor, "a ground of luminance 0.18 or more")
    var own = darkGround
    own[selectionKey] = false
    own["EditorSelection"] = [0.2, 0.3, 0.5, 1]
    check(hexOf(ThemePalette.drawnColor(.selection, in: own, dark: false)) == hexOf(NSColor(srgbRed: 0.2, green: 0.3, blue: 0.5, alpha: 1)), "the theme's own selection")
    let view = NSTextView(frame: .zero)
    ThemeSystemColor.setSelectionColor(darkSelection, of: view)
    let white = view.selectedTextAttributes[.foregroundColor] as? NSColor
    check(view.selectedTextAttributes[.backgroundColor] as? NSColor == darkSelection && white.map { ThemeSystemColor.luminance($0) > 0.9 } == true,
          "white selected text under the dark system selection: \(String(describing: white))")
    ThemeSystemColor.setSelectionColor(NSColor(srgbRed: 0.2, green: 0.3, blue: 0.5, alpha: 1), of: view)
    check(view.selectedTextAttributes[.foregroundColor] == nil, "the theme's own selection keeps the text colors")
}

func hexOf(_ color: NSColor) -> String {
    let c = color.usingColorSpace(.sRGB)!
    return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
}
// The bundled themes.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let chosen = ["LiteTheme": "B3D7FF", "GLG-Lite": "B3D7FF", "Manteuffel": "B3D7FF", "TransparentTheme": "B3D7FF", "SolarizedLite": "B3D7FF",
              "DarkTheme": "3F638B", "PreTeXt-Dark": "3F638B", "Dracula": "44475A", "SolarizedDark": "274642",
              "TeX2img Lite": "B3D7FF", "TeX2img Dark": "264F78"]
// The themes added in TeXShop 6.00 have a selection color of their own, with the switch for the system color off.
let own = ["Blueprint": "245188", "Chalkboard": "335843", "Chapter Head (Dark)": "004876", "Chapter Head (Light)": "91BCE2",
           "Galley Proof (Dark)": "274E7F", "Galley Proof (Light)": "D7C084", "Grove (Dark)": "5B362D", "Grove (Light)": "C2DF86",
           "Handbill (Dark)": "5B2F61", "Handbill (Light)": "F2B0DC", "Lagoon (Dark)": "144764", "Lagoon (Light)": "78D8CC",
           "Microscope (Dark)": "2A4060", "Microscope (Light)": "F1AD9D", "Prism (Dark)": "2B385A", "Prism (Light)": "C5C3FE",
           "Readout (Dark)": "1A4330", "Readout (Light)": "98BB7F", "Signpost (Dark)": "1A4E7E", "Signpost (Light)": "9CCAFF",
           "Thin Section (Dark)": "4C4D80", "Thin Section (Light)": "A5B2E1", "Tidepool (Dark)": "14584D", "Tidepool (Light)": "95DAB0",
           "Washi": "FFB8A2"]
let store = ThemeStore(directory: folder)
check(Set(store.titles()) == Set(chosen.keys).union(own.keys), "the bundled themes: \(store.titles())")
for (title, hex) in chosen.merging(own, uniquingKeysWith: { a, _ in a }) {
    guard let theme = store.read(title: title) else { check(false, "\(title) readable"); continue }
    check(theme[cursorKey] as? Bool == false && theme[selectionKey] as? Bool == (own[title] == nil), "\(title) switches")
    let c = ThemePalette.components(theme, key: "EditorSelection") ?? []
    check(c.count == 4 && c[3] == 1 && c.prefix(3).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined() == hex, "\(title) selection \(c)")
}
if failures == 0 { print("PASS: theme selection color and system color switches") }
exit(failures == 0 ? 0 : 1)
