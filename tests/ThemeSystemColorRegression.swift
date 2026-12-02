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

// The bundled themes.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let chosen = ["LiteTheme": "B3D7FF", "GLG-Lite": "B3D7FF", "Manteuffel": "B3D7FF", "TransparentTheme": "B3D7FF", "SolarizedLite": "B3D7FF",
              "DarkTheme": "3F638B", "PreTeXt-Dark": "3F638B", "Dracula": "44475A", "SolarizedDark": "274642",
              "TeX2img Lite": "B3D7FF", "TeX2img Dark": "264F78"]
// The themes based on those of CotEditor (TeXShop 6.00) keep CotEditor's switches: (the cursor uses the system color, the
// selection uses the system color, the selection color). A selection color kept only for the switch turned off is
// TeXShop's for the appearance where CotEditor's could not be read under the text; a selection of the theme's own is
// made lighter or darker where the syntax colors could not be read on it.
let cotEditor: [String: (Bool, Bool, String)] = [
    "Anura": (true, true, "A7CAFF"), "Anura (Dark)": (true, true, "3F638B"), "Classic": (true, true, "A7CAFF"),
    "Classic (Dark)": (true, true, "3F638B"), "Dendrobates": (true, true, "A7CAFF"), "Dendrobates (Dark)": (true, true, "314F78"),
    "Kawazu": (true, false, "DDE6D9"), "Lakritz": (true, false, "393823"), "Mono": (false, true, "A7CAFF"),
    "Note": (false, false, "EBD74E"), "Printen": (false, false, "453D2D"), "Pulse": (false, false, "324A59"),
    "Resinifictrix": (false, false, "C5D3D9"), "Resinifictrix (Dark)": (false, false, "3B4347"),
]
let store = ThemeStore(directory: folder)
check(Set(store.titles()) == Set(chosen.keys).union(cotEditor.keys) && store.titles().count == 25, "the bundled themes: \(store.titles())")
var expected: [String: (Bool, Bool, String)] = cotEditor
for (title, hex) in chosen { expected[title] = (false, true, hex) }
for (title, (cursor, selection, hex)) in expected {
    guard let theme = store.read(title: title) else { check(false, "\(title) readable"); continue }
    check(theme[cursorKey] as? Bool == cursor && theme[selectionKey] as? Bool == selection, "\(title) switches")
    let c = ThemePalette.components(theme, key: "EditorSelection") ?? []
    check(c.count == 4 && c[3] == 1 && c.prefix(3).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined() == hex, "\(title) selection \(c)")
    // Readable whether the switches are on or off: the text on the selection of the theme, the cursor of the theme on the
    // background (TeX2img Dark and the themes from before the switches use the system's selection: the text on theirs is
    // checked as before).
    let text = ThemePalette.color(.text, in: theme, dark: false), background = ThemePalette.color(.background, in: theme, dark: false)
    let selected = ThemePalette.color(.selection, in: theme, dark: false), cursorColor = ThemePalette.color(.cursor, in: theme, dark: false)
    if cotEditor[title] != nil {
        check(ThemePairs.contrast(text, selected) >= 3, "\(title): the text on its selection \(ThemePairs.contrast(text, selected))")
        check(ThemePairs.contrast(cursorColor, background) >= 4.5, "\(title): its cursor on the background \(ThemePairs.contrast(cursorColor, background))")
        // The theme's own file names what it is based on and where its license is.
        let head = (try? String(contentsOf: store.url(forTitle: title)!, encoding: .utf8))?.prefix(600) ?? ""
        check(head.contains("Based on the theme \"\(title)\" of CotEditor by 1024jp") && head.contains("Apache License")
              && head.contains("Licenses/CotEditor Themes.txt in TeX2img"), "\(title) says what it is based on")
        check(theme["Title"] as? String == title, "\(title): Title is the file name")
    }
}
if failures == 0 { print("PASS: theme selection color and system color switches") }
exit(failures == 0 ? 0 : 1)
