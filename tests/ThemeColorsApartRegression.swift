import AppKit

// Runs the product's TeXTextView in a window that is never shown, with a stand-in for ControllerG, and checks that the
// coloring only gives temporary colors, never the view's own colors (giving the text color lays the whole text out
// again, which resized the view and asked for coloring again), and that the theme's colors are given when the theme,
// the appearance or the editability changes (as TeXShop). Run through tests/test_theme_colors_apart.py.

final class ControllerG: NSObject, DnDDelegate {
    var commandCompletionList: String?
    var sourceTextView: TeXTextView!
    let makeatletterEnabledCheckBox = NSSwitch()
    var profile: Profile = [:]
    var coloringProfileReads = 0
    func currentProfile() -> Profile {
        if sourceTextView?.coloring == true { coloringProfileReads += 1 }
        return profile
    }
    func showTabCharacterEnabled() -> Bool { false }
    func showNewLineCharacterEnabled() -> Bool { false }
    func showFullwidthSpaceCharacterEnabled() -> Bool { false }
    func showSpaceCharacterEnabled() -> Bool { false }
    func spaceCharacter() -> String { "␣" }
    func fullwidthSpaceCharacter() -> String { "□" }
    func returnCharacter() -> String { "↵" }
    func tabCharacter() -> String { "‣" }
    func invisibleColor() -> NSColor { .orange }
    // As the product's ControllerG.invisibleMarkers.
    func invisibleMarkers() -> InvisibleMarkers {
        InvisibleMarkers(tab: showTabCharacterEnabled() ? tabCharacter() : nil, newLine: showNewLineCharacterEnabled() ? returnCharacter() : nil,
                         fullwidthSpace: showFullwidthSpaceCharacterEnabled() ? fullwidthSpaceCharacter() : nil,
                         space: showSpaceCharacterEnabled() ? spaceCharacter() : nil, color: invisibleColor())
    }
    func themeColorsChanged() {
        sourceTextView.recolorForThemeChange()
    }
    // As the product's ControllerG.themeColorsMayHaveChanged (for the source only).
    func themeColorsMayHaveChanged() {
        if sourceTextView.themeChangedSinceApplied() { themeColorsChanged() }
    }
    @discardableResult func importSource(fromFilePathOrPDFDocument input: Any, skipConfirm: Bool) -> Bool { false }
    func textViewDroppedFile(_ file: Any) {}
}

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
ThemeLibrary.shared.prepare(defaults: MemoryDefaults())  // nothing in the standard user defaults
let controller = ControllerG()
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
let scroll = NSScrollView(frame: window.contentView!.bounds)
scroll.hasVerticalScroller = true
let textView = TeXTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
textView.minSize = NSSize(width: 0, height: 300)
textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
textView.isVerticallyResizable = true
textView.autoresizingMask = [.width]
textView.textContainer?.widthTracksTextView = true
scroll.documentView = textView
window.contentView = scroll
textView.controller = controller
controller.sourceTextView = textView
textView.awakeFromNib()
textView.layoutManager?.allowsNonContiguousLayout = true
check(window.isVisible == false, "the window stays hidden")


func spin(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
func same(_ a: NSColor?, _ b: NSColor?) -> Bool {
    guard let a = a?.usingColorSpace(.sRGB), let b = b?.usingColorSpace(.sRGB) else { return a == nil && b == nil }
    return abs(a.redComponent - b.redComponent) < 0.002 && abs(a.greenComponent - b.greenComponent) < 0.002
        && abs(a.blueComponent - b.blueComponent) < 0.002 && abs(a.alphaComponent - b.alphaComponent) < 0.002
}
func theme(_ role: ThemeRole) -> NSColor {
    ThemeLibrary.shared.color(role, lightTitle: controller.profile[LightThemeKey] as? String, darkTitle: controller.profile[DarkThemeKey] as? String,
                              dark: NSApp.isDarkMode)
}

NSApp.appearance = NSAppearance(named: .aqua)
controller.profile = [LightThemeKey: ThemeStore.defaultLightTitle, DarkThemeKey: ThemeStore.defaultDarkTitle]
check(!same(ThemeLibrary.shared.color(.text, lightTitle: ThemeStore.defaultLightTitle, darkTitle: nil, dark: false),
            ThemeLibrary.shared.color(.text, lightTitle: ThemeStore.defaultDarkTitle, darkTitle: nil, dark: false)),
      "the two themes have different text colors")

// Text edits of the storage (attribute changes included) while coloring.
var storageEdits = 0
NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: textView.textStorage, queue: nil) { _ in
    if textView.coloring { storageEdits += 1 }
}

func row(_ line: Int) -> String { "\\section{Line \(line)}\t全角Ａ１　$x_{\(line)}$ % コメント" }
textView.replaceEntireContents(with: (0..<1500).map(row).joined(separator: "\n"))
spin(0.8)
controller.themeColorsChanged()
check(same(textView.textColor, theme(.text)), "the theme's text color after the theme was given: \(String(describing: textView.textColor))")
check(same(textView.backgroundColor, theme(.background)), "the theme's background")
check(same(textView.insertionPointColor, theme(.cursor)), "the theme's cursor")

// Coloring, of the lines in view, of others scrolled into view and of the whole text, gives no color of the view.
textView.textColor = .systemPink
textView.backgroundColor = .systemTeal
textView.insertionPointColor = .systemBrown
storageEdits = 0
textView.colorizeText()
textView.scrollRangeToVisible((textView.string as NSString).range(of: row(900)))
spin(0.5)
textView.colorizeEntireText()
spin(0.3)
check(storageEdits == 0, "coloring edited the text storage \(storageEdits) times")
check(same(textView.textColor, .systemPink) && same(textView.backgroundColor, .systemTeal) && same(textView.insertionPointColor, .systemBrown),
      "coloring gave the view its colors")
let comment = (textView.string as NSString).range(of: "% コメント", options: [], range: (textView.string as NSString).range(of: row(900)))
check(same(textView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: comment.location, effectiveRange: nil) as? NSColor,
           theme(.comment)), "the line scrolled into view is colored")

// Another theme: the view's colors and the coloring follow it.
controller.profile[LightThemeKey] = ThemeStore.defaultDarkTitle
controller.themeColorsChanged()
check(same(textView.textColor, theme(.text)), "the new theme's text color")
check(same(textView.backgroundColor, theme(.background)), "the new theme's background")
check(same(textView.insertionPointColor, theme(.cursor)), "the new theme's cursor")
check(same(textView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor, theme(.command)),
      "the new theme's command color")

// The dark appearance: the dark theme's colors.
controller.profile[LightThemeKey] = ThemeStore.defaultLightTitle
controller.themeColorsChanged()
let lightText = textView.textColor
NSApp.appearance = NSAppearance(named: .darkAqua)
spin(0.3)
textView.viewDidChangeEffectiveAppearance()
check(NSApp.isDarkMode && same(textView.textColor, theme(.text)) && !same(textView.textColor, lightText), "the dark theme's text color in dark mode")
check(same(textView.backgroundColor, theme(.background)), "the dark theme's background in dark mode")
NSApp.appearance = NSAppearance(named: .aqua)
spin(0.3)
textView.viewDidChangeEffectiveAppearance()
check(same(textView.textColor, lightText), "the light theme's text color again")

// A source that cannot be edited (input from a file) has its text halfway to the background while it is colored,
// also after the theme changed, readable with a dark theme in a light appearance, and takes the theme's color again
// when it is enabled.
func luminance(_ color: NSColor) -> CGFloat {
    let c = color.usingColorSpace(.sRGB)!
    func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
}
// The text drawn over the background (a translucent text color shows the background through), resolved in the light
// appearance the app has here.
func contrast(_ text: NSColor, _ ground: NSColor) -> CGFloat {
    var resolved: (NSColor, NSColor)!
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
        resolved = (text.usingColorSpace(.sRGB)!, ground.usingColorSpace(.sRGB)!)
    }
    let (t, g) = resolved!
    let a = t.alphaComponent
    let drawn = NSColor(srgbRed: t.redComponent * a + g.redComponent * (1 - a), green: t.greenComponent * a + g.greenComponent * (1 - a),
                        blue: t.blueComponent * a + g.blueComponent * (1 - a), alpha: 1)
    let (x, y) = (luminance(drawn), luminance(g))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
func disabledText() -> NSColor { TeXTextView.disabledTextColor(theme(.text), on: theme(.background)) }
textView.setEnabled(false)
check(same(textView.textColor, disabledText()) && !same(textView.textColor, theme(.text)), "the disabled text color")
textView.colorizeText()
textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
spin(0.5)
controller.profile[LightThemeKey] = ThemeStore.defaultDarkTitle  // a dark theme in the light appearance
controller.themeColorsChanged()
check(!NSApp.isDarkMode && same(textView.textColor, disabledText()), "the disabled text color stays, in the new theme")
let shown = contrast(textView.textColor!, textView.backgroundColor)
check(shown >= 3, "disabled text readable on a dark theme in the light appearance: \(shown) to 1")
controller.profile[LightThemeKey] = ThemeStore.defaultLightTitle
controller.themeColorsChanged()
check(contrast(textView.textColor!, textView.backgroundColor) >= 3, "disabled text readable on the light theme")
textView.setEnabled(true)
check(same(textView.textColor, theme(.text)), "the theme's text color when enabled")

// A background flash under way is not ended by a change of the theme; its timer ends it, in the theme's background.
textView.backgroundFlashing = true
textView.backgroundColor = .systemRed
controller.themeColorsChanged()
check(same(textView.backgroundColor, .systemRed), "the flash stays")
textView.backgroundFlashing = false

// A theme in use changed or repaired in its file, or a fixed color that became the system's: the themes read again
// (Settings opened, TeX2img active again) give the editors the new colors; nothing changed gives nothing (12-10).
do {
    let probe = "Probe Theme"
    let base = ThemeLibrary.shared.store.read(title: ThemeStore.defaultLightTitle)!
    try! ThemeLibrary.shared.store.write(base, title: probe)
    ThemeLibrary.shared.invalidate()
    controller.profile[LightThemeKey] = probe
    controller.themeColorsChanged()
    check(!textView.themeChangedSinceApplied(), "nothing changed after the theme was given")
    var recolors = 0
    let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: textView.textStorage, queue: nil) { _ in recolors += 1 }
    ThemeLibrary.shared.invalidate()
    controller.themeColorsMayHaveChanged()
    check(recolors == 0, "themes read again with nothing changed gave the view its colors \(recolors) times")
    NotificationCenter.default.removeObserver(observer)

    // Changed in its file.
    var changed = base
    changed[ThemeRole.text.key] = [0.91, 0.12, 0.13, 1]
    try! ThemeLibrary.shared.store.write(changed, title: probe)
    ThemeLibrary.shared.invalidate()
    check(textView.themeChangedSinceApplied(), "a text color changed in the file is seen")
    controller.themeColorsMayHaveChanged()
    check(same(textView.textColor, NSColor(srgbRed: 0.91, green: 0.12, blue: 0.13, alpha: 1)), "the changed text color is given")

    // Damaged, then repaired: the default drawn meanwhile gives way to the repaired colors.
    let url = ThemeLibrary.shared.store.url(forTitle: probe)!
    try! Data("not a theme".utf8).write(to: url)
    ThemeLibrary.shared.invalidate()
    controller.themeColorsMayHaveChanged()
    let drawnWhileDamaged = textView.textColor
    try! ThemeLibrary.shared.store.write(changed, title: probe)
    ThemeLibrary.shared.invalidate()
    controller.themeColorsMayHaveChanged()
    check(same(textView.textColor, NSColor(srgbRed: 0.91, green: 0.12, blue: 0.13, alpha: 1)),
          "the repaired text color is given (was \(String(describing: drawnWhileDamaged)) while damaged)")

    // A fixed selection color of the system's value that becomes the system's selection.
    let system = NSColor.selectedTextBackgroundColor.usingColorSpace(.sRGB)!
    var fixed = changed
    fixed[ThemeRole.selection.key] = [Double(system.redComponent), Double(system.greenComponent), Double(system.blueComponent), 1]
    fixed[ThemeSystemColor.key(.selection)!] = false
    try! ThemeLibrary.shared.store.write(fixed, title: probe)
    ThemeLibrary.shared.invalidate()
    controller.themeColorsChanged()
    fixed[ThemeSystemColor.key(.selection)!] = true
    try! ThemeLibrary.shared.store.write(fixed, title: probe)
    ThemeLibrary.shared.invalidate()
    check(textView.themeChangedSinceApplied(), "a fixed selection color that became the system's is seen")
    controller.themeColorsMayHaveChanged()
    check(textView.selectedTextAttributes[.backgroundColor] as? NSColor === NSColor.selectedTextBackgroundColor
            || (textView.selectedTextAttributes[.backgroundColor] as? NSColor) == theme(.selection),
          "the system's selection is given: \(String(describing: textView.selectedTextAttributes[.backgroundColor]))")
    check(!textView.themeChangedSinceApplied(), "nothing changed after the system's selection was given")

    controller.profile[LightThemeKey] = ThemeStore.defaultLightTitle
    controller.themeColorsChanged()
}

// Text typed or replaced takes the theme's text color.
textView.replaceEntireContents(with: "plain words")
spin(0.7)
check(same(textView.textStorage?.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor, theme(.text)), "replaced text in the theme's color")
check(!window.isVisible, "the window stays hidden")
print("Theme colors apart regression tests passed")
