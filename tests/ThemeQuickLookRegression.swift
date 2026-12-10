import AppKit
import ObjectiveC

// Settings › Themes: the Quick Look of a theme (ThemeSettingsController.swift, ThemeSamplePreview.swift), as TeXShop 6.00
// has it. The list stands in a window that is never put on screen, the popover is never shown (NSPopover's own method
// that shows it is replaced by one that notes what was asked), and the themes are in a folder of this run.
// Run through tests/test_theme_quick_look.py.

setvbuf(stdout, nil, _IONBF, 0)
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

var failures = 0
/// What the test sets up itself: when it fails, the test stops with status 3, which tells a harness that cannot run from
/// a product that fails its checks.
func setup(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if !condition {
        print("SETUP FAILED line \(line): \(message())")
        exit(3)
    }
}
func check(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if !condition {
        failures += 1
        print("FAIL line \(line): \(message())")
    }
}

// What NSPopover was last asked to show: how many times, beside which rect of which view, on which edge.
var presented = 0
var presentedRect = NSRect.zero
var presentedView: NSView?
var presentedEdge: UInt = 99
var presentedPopover: NSPopover?
let showSelector = #selector(NSPopover.show(relativeTo:of:preferredEdge:))
// Each request to show, as it comes (set where the test can check it); whether the popover last asked to show was told
// to close since, or closed by itself.
var onShow: ((NSPopover, NSRect, NSView) -> Void)?
var closedSinceShown = true
let noteShow: @convention(block) (NSPopover, NSRect, NSView, UInt) -> Void = { popover, rect, view, edge in
    presented += 1
    presentedPopover = popover
    closedSinceShown = false
    onShow?(popover, rect, view)
    presentedRect = rect
    presentedView = view
    presentedEdge = edge
}
method_setImplementation(class_getInstanceMethod(NSPopover.self, showSelector)!, imp_implementationWithBlock(noteShow))
// NSPopover.close does what it does, and is noted for the popover last asked to show.
let closeMethod = class_getInstanceMethod(NSPopover.self, #selector(NSPopover.close))!
typealias CloseFunction = @convention(c) (NSPopover, Selector) -> Void
let originalClose = unsafeBitCast(method_getImplementation(closeMethod), to: CloseFunction.self)
let noteClose: @convention(block) (NSPopover) -> Void = { popover in
    if popover === presentedPopover { closedSinceShown = true }
    originalClose(popover, #selector(NSPopover.close))
}
method_setImplementation(closeMethod, imp_implementationWithBlock(noteClose))
// The scrollers the system prefers, as the test sets them (a mouse plugged in or not).
var scrollerStyle = NSScroller.Style.overlay
let preferredStyle: @convention(block) (AnyClass) -> Int = { _ in scrollerStyle.rawValue }
method_setImplementation(class_getClassMethod(NSScroller.self, #selector(getter: NSScroller.preferredScrollerStyle))!, imp_implementationWithBlock(preferredStyle))

func same(_ a: NSColor?, _ b: NSColor?, _ tolerance: CGFloat = 0.002) -> Bool {
    guard let x = a?.usingColorSpace(.sRGB), let y = b?.usingColorSpace(.sRGB) else { return false }
    return abs(x.redComponent - y.redComponent) <= tolerance && abs(x.greenComponent - y.greenComponent) <= tolerance
        && abs(x.blueComponent - y.blueComponent) <= tolerance && abs(x.alphaComponent - y.alphaComponent) <= tolerance
}

let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
// SCRATCH WIDTH HEIGHT legacy|overlay: the same test on a screen of that size with scrollers of that style, whatever the
// Mac running the test has: on a narrow screen the sample scrolls in its popover.
let pinnedScreen: (frame: NSRect, style: NSScroller.Style)? = {
    let arguments = CommandLine.arguments
    // Without a screen, the arguments after the scratch folder are the defaults (-AppleLanguages ...), if any.
    guard arguments.count > 2, arguments[2] != "-AppleLanguages" else { return nil }
    guard arguments.count > 4, let width = Int(arguments[2]), let height = Int(arguments[3]), width > 0, height > 0,
          ["legacy", "overlay"].contains(arguments[4]) else {
        setup(false, "a screen is WIDTH HEIGHT legacy|overlay: \(arguments.dropFirst(2))")
        return nil
    }
    return (NSRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)), arguments[4] == "legacy" ? .legacy : .overlay)
}()
if let pinnedScreen {
    scrollerStyle = pinnedScreen.style
    setup(NSScroller.preferredScrollerStyle == pinnedScreen.style, "the scrollers are pinned")
}
let bundled = ThemeStore(directory: ThemeStore.bundledDirectory!)

// MARK: The sample

let sample = ThemeSamplePreview.sampleText as NSString
func at(_ part: String, offset: Int = 0) -> Int {
    let found = sample.range(of: part).location
    return found == NSNotFound ? NSNotFound : found + offset
}
// The colors at a character of the sample; none at a place outside it (a part the sample lacks), which the checks then
// note as failed instead of stopping the test.
func foreground(_ view: NSTextView, _ index: Int) -> NSColor? {
    guard index >= 0, index < (view.string as NSString).length else { return nil }
    return view.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
        ?? view.textStorage?.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
}
func background(_ view: NSTextView, _ index: Int) -> NSColor? {
    guard index >= 0, index < (view.string as NSString).length else { return nil }
    return view.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
}
let font17 = NSFont.userFixedPitchFont(ofSize: 17) ?? NSFont.monospacedSystemFont(ofSize: 17, weight: .regular)
var settings = ThemeSampleSettings(font: font17, atIsLetter: false, tabMarker: "‣")

check(sample.hasPrefix("% A comment\n\\documentclass[11pt]{article}\n\\ExplSyntaxOn \\tl_new:N \\l_my_tl \\ExplSyntaxOff\n")
      && sample.hasSuffix("\n\tIndex\\index{entry}, footnote\\footnote{Text.}\n\\end{document}")
      && sample.contains("\nMath $(a + b)^2$ and fullwidth \u{FF21}\u{FF22}\u{FF23}.\nThe current line, \\emph{enclosed in braces}.\nThe selection and the SyncTeX target.\n")
      && sample.components(separatedBy: "\n").count == 10, "the sample is TeXShop's")
// The fullwidth letters of the sample have the foreground and the background the theme gives such characters, whatever
// the settings; a theme without them shows them as text. The plain plus is text.
func checkFullwidth(_ view: NSTextView, _ theme: ThemeColors, _ dark: Bool, _ when: String, line: Int = #line) {
    let letters = at("\u{FF21}\u{FF22}\u{FF23}"), ascii = at("a + b", offset: 2)
    guard letters != NSNotFound, ascii < sample.length else {
        check(false, "\(when): the sample has the fullwidth letters and a plain plus", line: line)
        return
    }
    let attributes = ThemeLibrary.fullwidthAttributes(of: theme)
    let expected = attributes?[.foregroundColor] as? NSColor ?? ThemePalette.drawnColor(.text, in: theme, dark: dark)
    let ground = attributes?[.backgroundColor] as? NSColor
    for letter in letters..<letters + 3 {
        check(same(foreground(view, letter), expected), "\(when): the fullwidth letter \(letter - letters + 1) in its color: \(String(describing: foreground(view, letter)))", line: line)
        check(ground == nil ? background(view, letter) == nil : same(background(view, letter), ground),
              "\(when): the fullwidth letter \(letter - letters + 1) on its background: \(String(describing: background(view, letter)))", line: line)
    }
    check(same(foreground(view, ascii), ThemePalette.drawnColor(.text, in: theme, dark: dark)) && background(view, ascii) == nil,
          "\(when): the plain plus is text", line: line)
}
// The rect of the tab of the sample in the view, and a picture of the view (pixels as many as the screen's).
func tabRect(_ view: NSTextView) -> NSRect {
    guard let layout = view.layoutManager, let container = view.textContainer, ThemeSamplePreview.sampleTabRange.location != NSNotFound else { return .zero }
    let glyphs = layout.glyphRange(forCharacterRange: ThemeSamplePreview.sampleTabRange, actualCharacterRange: nil)
    return layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
}
func picture(_ view: NSView) -> NSBitmapImageRep {
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return bitmap
}
func pixel(_ bitmap: NSBitmapImageRep, _ view: NSView, x: Int, y: Int) -> NSColor? {
    bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
}
// The pixels of a picture of the view in a rect of the view.
func pixels(in rect: NSRect, of bitmap: NSBitmapImageRep, _ view: NSView) -> [(x: Int, y: Int)] {
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    let xs = max(0, Int(floor(rect.minX * scale)))..<min(bitmap.pixelsWide, Int(ceil(rect.maxX * scale)))
    let ys = max(0, Int(floor(rect.minY * scale)))..<min(bitmap.pixelsHigh, Int(ceil(rect.maxY * scale)))
    guard !xs.isEmpty, !ys.isEmpty else { return [] }
    return ys.flatMap { y in xs.map { (x: $0, y: y) } }
}
// The tab has the marker of the kind Settings chooses in the theme's color for invisible characters, whatever the settings
// for showing them, drawn by the source's layout manager.
func checkTabMarker(_ view: NSTextView, _ theme: ThemeColors, _ dark: Bool, _ when: String, line: Int = #line) {
    let color = ThemePalette.drawnColor(.invisible, in: theme, dark: dark).usingColorSpace(.sRGB)!
    check(view.layoutManager is MyLayoutManager, "\(when): the source's layout manager: \(String(describing: view.layoutManager))", line: line)
    let tab = ThemeSamplePreview.sampleTabRange
    check(tab.length == 1 && sample.substring(with: tab) == "\t" && background(view, tab.location) == nil, "\(when): the tab of the sample", line: line)
    let rect = tabRect(view)
    check(rect.width > 4, "\(when): the tab takes room: \(rect)", line: line)
    let bitmap = picture(view)
    let nearest = pixels(in: rect, of: bitmap, view).compactMap { pixel(bitmap, view, x: $0.x, y: $0.y) }.map {
        max(abs($0.redComponent - color.redComponent), abs($0.greenComponent - color.greenComponent), abs($0.blueComponent - color.blueComponent))
    }.min() ?? 1
    check(nearest < 0.08, "\(when): the marker of the tab is drawn in \(color) (nearest \(nearest))", line: line)
}
for title in ["SolarizedDark", "LiteTheme", "PreTeXt-Dark", ThemeStore.defaultLightTitle, ThemeStore.defaultDarkTitle] {
    let theme = bundled.read(title: title)!
    let dark = ThemePairs.luminance(ThemePalette.color(.background, in: theme, dark: false)) < 0.18
    func drawn(_ role: ThemeRole) -> NSColor { ThemePalette.drawnColor(role, in: theme, dark: dark) }
    let view = ThemeSamplePreview.sampleView(colors: theme, settings: settings)
    check(view.string == ThemeSamplePreview.sampleText, "\(title): the text")
    check(view.font?.fontName == font17.fontName && view.font?.pointSize == 17, "\(title): the source font at its own size")
    check(!view.isEditable && !view.isSelectable, "\(title): the sample cannot be edited or selected")
    check(view.appearance?.bestMatch(from: [.aqua, .darkAqua]) == (dark ? .darkAqua : .aqua), "\(title): the appearance of its background")
    check(same(view.backgroundColor, drawn(.background)) && view.drawsBackground, "\(title): the background")
    check(same(foreground(view, at("The current line")), drawn(.text)) && same(foreground(view, at("SyncTeX target")), drawn(.text))
          && background(view, at("The current line")) == nil && background(view, at("SyncTeX target")) == nil,
          "\(title): the text color, also of the words for the current line and SyncTeX, which TeX2img does not highlight")
    check(same(foreground(view, at("\\documentclass", offset: 3)), drawn(.command)), "\(title): a command")
    check(same(foreground(view, at("\\footnote", offset: 5)), drawn(.command)), "\(title): another command")
    check(same(foreground(view, at("\\tl_new", offset: 2)), drawn(.command)), "\(title): a command of expl3 as far as a letter goes")
    check(same(foreground(view, at("% A comment", offset: 4)), drawn(.comment)), "\(title): a comment")
    check(same(foreground(view, at("{article}")), drawn(.marker)) && same(foreground(view, at("$(a")), drawn(.marker)),
          "\(title): braces and dollar signs")
    check(same(foreground(view, at("article")), drawn(.text)), "\(title): an argument has the text color")
    // The braces matched at the insertion point (after the argument of \emph) and what they enclose.
    let enclosed = ThemeSamplePreview.sampleEnclosedRange
    check(enclosed == sample.range(of: "{enclosed in braces}"), "\(title): the braces of the argument of \\emph")
    check(same(foreground(view, enclosed.location), drawn(.highlightedBrace)) && same(foreground(view, NSMaxRange(enclosed) - 1), drawn(.highlightedBrace)),
          "\(title): the matched braces")
    check(same(background(view, enclosed.location + 1), drawn(.enclosedContent)) && same(background(view, enclosed.location), drawn(.enclosedContent))
          && background(view, NSMaxRange(enclosed)) == nil && background(view, enclosed.location - 1) == nil, "\(title): what they enclose, braces included")
    check(same(foreground(view, at("{entry}")), drawn(.marker)) && same(foreground(view, at("{Theme")), drawn(.marker)), "\(title): other braces are not matched")
    checkFullwidth(view, theme, dark, title)
    checkTabMarker(view, theme, dark, title)
    // The selected word.
    let selected = ThemeSamplePreview.sampleSelectedRange
    check(selected == sample.range(of: "selection") && same(background(view, selected.location), view.selectedTextAttributes[.backgroundColor] as? NSColor),
          "\(title): the selected word")
    if !ThemeSystemColor.uses(.selection, in: theme) {
        check(same(background(view, selected.location), drawn(.selection)), "\(title): the selection color")
    }
    // The view is as large as the text with its margins.
    let used = view.layoutManager!.usedRect(for: view.textContainer!)
    check(view.frame.width >= used.width + 24 && view.frame.height >= used.height + 20 && view.frame.height < used.height + 22, "\(title): the size")
}
// A theme with a foreground only, a background only, both and neither for fullwidth characters: the sample shows the
// plus as the theme has it.
do {
    let foregroundKey = ThemeRole.fullwidthSymbol.key, backgroundKey = ThemeRole.fullwidthBackground.key
    let red: ThemeColors = [foregroundKey: [0.9, 0.1, 0.1, 1]], blue: ThemeColors = [backgroundKey: [0.1, 0.2, 0.9, 0.5]]
    for (name, colors) in [("a foreground", red), ("a background", blue), ("both", red.merging(blue) { $1 }), ("neither", [:])] {
        for title in ["LiteTheme", "SolarizedDark"] {
            var theme = bundled.read(title: title)!
            theme[foregroundKey] = nil
            theme[backgroundKey] = nil
            theme.merge(colors) { $1 }
            let dark = ThemeSamplePreview.isDark(theme)
            setup((ThemeLibrary.fullwidthAttributes(of: theme) == nil) == (name == "neither"), "\(title) with \(name) for fullwidth characters")
            checkFullwidth(ThemeSamplePreview.sampleView(colors: theme, settings: settings), theme, dark, "\(title) with \(name) for fullwidth characters")
        }
    }
}
// The source font up to the largest size of the sample: a larger one is shown at it, in the same typeface.
do {
    check(ThemeSamplePreview.largestFontSize == 24, "the largest size of the sample's font: \(ThemeSamplePreview.largestFontSize)")
    let theme = bundled.read(title: "SolarizedDark")!
    for (size, shown) in [(8, 8), (12, 12), (17, 17), (24, 24), (24.5, 24), (36, 24), (96, 24)] as [(CGFloat, CGFloat)] {
        for font in [NSFont.userFixedPitchFont(ofSize: size), NSFont(name: "Times-Roman", size: size)].compactMap({ $0 }) {
            var sized = settings
            sized.font = font
            let view = ThemeSamplePreview.sampleView(colors: theme, settings: sized)
            check(view.font?.fontName == font.fontName && view.font?.pointSize == shown,
                  "\(font.fontName) at \(size) points is shown at \(shown): \(String(describing: view.font))")
        }
    }
}
// A theme that lacks colors is shown with those of a light or a dark window, as its background is light or dark.
do {
    let darkOnly: ThemeColors = ["EditorBackground": [0.1, 0.1, 0.1, 1]]
    var view = ThemeSamplePreview.sampleView(colors: darkOnly, settings: settings)
    check(view.appearance?.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
          && same(foreground(view, at("\\documentclass", offset: 2)), ThemePalette.color(.command, in: darkOnly, dark: true))
          && same(foreground(view, at("The current")), ThemePalette.color(.text, in: darkOnly, dark: true)), "a dark theme without colors")
    checkTabMarker(view, darkOnly, true, "a dark theme without colors")
    let lightOnly: ThemeColors = ["EditorBackground": [0.95, 0.95, 0.9, 1]]
    view = ThemeSamplePreview.sampleView(colors: lightOnly, settings: settings)
    check(view.appearance?.bestMatch(from: [.aqua, .darkAqua]) == .aqua
          && same(foreground(view, at("\\documentclass", offset: 2)), ThemePalette.color(.command, in: lightOnly, dark: false)), "a light theme without colors")
    // The fullwidth letters are the only fullwidth characters of the sample, and the tab its only invisible character
    // but the line ends.
    let letters = at("\u{FF21}\u{FF22}\u{FF23}")
    check(letters != NSNotFound && (0..<sample.length).filter { ThemeLibrary.isHighlightedFullwidthCharacter(sample.character(at: $0)) } == [letters, letters + 1, letters + 2],
          "the fullwidth letters are the only fullwidth characters")
    check((0..<sample.length).filter { [0x09, 0x3000].contains(sample.character(at: $0)) } == [ThemeSamplePreview.sampleTabRange.location],
          "the tab is the only tab or fullwidth space")
}
// The marker of the tab: of the kind Settings chooses, in the theme's color for invisible characters, and no other
// marks (spaces, line ends).
do {
    var theme = bundled.read(title: "LiteTheme")!
    let key = ThemeRole.invisible.key
    var drawnKinds: [[String]] = []
    for kind in ["‣", "▹", "⇥", "¬"] {
        var kindSettings = settings
        kindSettings.tabMarker = kind
        theme[key] = [0.9, 0.1, 0.1, 1]
        let red = ThemeSamplePreview.sampleView(colors: theme, settings: kindSettings)
        checkTabMarker(red, theme, false, "the tab marker \(kind) in red")
        theme[key] = [0.1, 0.2, 0.9, 1]
        let blue = ThemeSamplePreview.sampleView(colors: theme, settings: kindSettings)
        checkTabMarker(blue, theme, false, "the tab marker \(kind) in blue")
        // Another color for invisible characters changes nothing but the tab.
        let redPicture = picture(red), bluePicture = picture(blue)
        let inside = Set(pixels(in: tabRect(red).insetBy(dx: -1, dy: -1), of: redPicture, red).map { "\($0.x) \($0.y)" })
        var differ = 0, differOutside = 0
        for point in pixels(in: red.bounds, of: redPicture, red) where pixel(redPicture, red, x: point.x, y: point.y) != pixel(bluePicture, blue, x: point.x, y: point.y) {
            differ += 1
            if !inside.contains("\(point.x) \(point.y)") { differOutside += 1 }
        }
        check(differ > 0 && differOutside == 0, "the tab marker \(kind): no other marker (\(differ) pixels differ, \(differOutside) outside the tab)")
        drawnKinds.append(pixels(in: tabRect(red), of: redPicture, red).map { "\(pixel(redPicture, red, x: $0.x, y: $0.y).map { "\($0)" } ?? "")" })
    }
    check(Set(drawnKinds.map { $0.joined(separator: ",") }).count == 4, "each kind of the tab marker is drawn as itself")
}

// MARK: The room on the screen

// A sample larger than the room beside its row scrolls in the popover, across, down or both, with the scrollers it then
// needs; one that fits is shown as it is.
do {
    let room = NSSize(width: 800, height: 600)
    for style in [NSScroller.Style.legacy, .overlay] {
        var fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 500, height: 300), room: room, scrollerStyle: style)
        check(fit.size == NSSize(width: 500, height: 300) && !fit.across && !fit.down, "a sample that fits (\(style))")
        fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 2000, height: 300), room: room, scrollerStyle: style)
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: style)
        check(fit.across && !fit.down && fit.size.width == 800 && fit.size.height == 300 + (style == .legacy ? scroller : 0),
              "a wide sample scrolls across (\(style)): \(fit)")
        fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 2000, height: 2000), room: room, scrollerStyle: style)
        check(fit.across && fit.down && fit.size == room, "a large sample scrolls both ways (\(style)): \(fit)")
        fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 795, height: 2000), room: room, scrollerStyle: style)
        check(fit.down && fit.across == (style == .legacy) && fit.size.width <= 800, "a vertical scroller may need room across (\(style)): \(fit)")
    }
    // A legacy horizontal scroller with room below makes the popover higher by it; without the room, the sample scrolls
    // down too (as TeXShop 6.00 tests it). An overlay one takes no room.
    let bar = NSScrollView.frameSize(forContentSize: NSSize(width: 438, height: 188), horizontalScrollerClass: NSScroller.self,
                                     verticalScrollerClass: nil, borderType: .noBorder, controlSize: .regular, scrollerStyle: .legacy)
    var fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 508, height: 188), room: NSSize(width: 438, height: 700), scrollerStyle: .legacy)
    check(fit.across && !fit.down && bar.height > 188 && fit.size == NSSize(width: 438, height: bar.height), "a legacy scroller with room below: \(fit)")
    fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 508, height: 188), room: NSSize(width: 438, height: 700), scrollerStyle: .overlay)
    check(fit.across && !fit.down && fit.size == NSSize(width: 438, height: 188), "an overlay scroller takes no room: \(fit)")
    fit = ThemeSamplePreview.popoverSize(forSample: NSSize(width: 508, height: 188), room: NSSize(width: 438, height: 190), scrollerStyle: .legacy)
    check(fit.across && fit.down && fit.size == NSSize(width: 438, height: 190), "without room for the scroller below, the sample scrolls down too: \(fit)")
    let beside = ThemeSamplePreview.room(besideRect: NSRect(x: 400, y: 300, width: 300, height: 24), inScreenFrame: NSRect(x: 0, y: 0, width: 1280, height: 800))
    check(beside == NSSize(width: 1280 - 700 - 32, height: 800 - 32), "the room beside a row: \(beside)")
    let left = ThemeSamplePreview.room(besideRect: NSRect(x: 1000, y: 300, width: 200, height: 24), inScreenFrame: NSRect(x: 0, y: 0, width: 1280, height: 800))
    check(left.width == 1000 - 32, "the wider side: \(left)")
}

// MARK: The list

/// A view that notes the keys left to it by the list.
final class KeyCatcher: NSView {
    var keys: [String] = []
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { keys.append(event.characters ?? "") }
    override var isFlipped: Bool { true }
}

let folder = scratch.appendingPathComponent("Themes", isDirectory: true)
try? FileManager.default.removeItem(at: folder)
let store = ThemeStore(directory: folder)
// A folder that does not exist yet is given the bundled themes.
store.installBundledThemes(from: ThemeStore.bundledDirectory)
setup(store.titles().contains("SolarizedDark") && store.titles().count >= 8, "the bundled themes: \(store.titles())")
for index in 1...6 { try! store.write(bundled.read(title: "SolarizedLite")!, title: "Extra \(index)") }
let library = ThemeLibrary(store: store)
let themes = ThemeSettingsController(library: library)
var messages: [String] = []
themes.presentMessage = { messages.append($0) }
themes.settingsShown = { true }
themes.sampleSettings = { settings }
// The screen of the run, given to the sample each time it asks: on a pinned screen, noted as it is given.
var screensGiven: [NSRect] = []
let screenOfRun: (NSWindow) -> NSRect? = { window in
    guard let pinnedScreen else { return (window.screen ?? NSScreen.main)?.visibleFrame }
    screensGiven.append(pinnedScreen.frame)
    return pinnedScreen.frame
}
themes.preview.visibleScreenFrame = screenOfRun
// On a pinned screen, each popover asked to show in the list (out of the part on large fonts, which changes the screen)
// fits the room beside its row on that screen, with the scrollers of the run.
var pinnedRegion = pinnedScreen != nil
var pinnedShows = 0
// A new sample asks for the screen before it is shown; one moved with its row is shown as it was made.
var sampleAtLastShow: NSTextView?
var screensAtLastShow = 0
onShow = { popover, rect, view in
    guard pinnedRegion, let pinnedScreen, let window = view.window else { return }
    pinnedShows += 1
    if themes.preview.shownSample !== sampleAtLastShow {
        check(screensGiven.count > screensAtLastShow && screensGiven.last == pinnedScreen.frame,
              "a new sample was made for the pinned screen: \(screensGiven.count - screensAtLastShow) given, \(String(describing: screensGiven.last))")
        sampleAtLastShow = themes.preview.shownSample
    }
    screensAtLastShow = screensGiven.count
    // The size the sample of that theme, made apart, takes beside the row on the pinned screen: the popover moved with its
    // row keeps the size it was given there.
    let room = ThemeSamplePreview.room(besideRect: window.convertToScreen(view.convert(rect, to: nil)), inScreenFrame: pinnedScreen.frame)
    let full = ThemeSamplePreview.sampleView(colors: themes.preview.shownTitle.flatMap { store.read(title: $0) } ?? [:], settings: settings).frame.size
    let expected = ThemeSamplePreview.popoverSize(forSample: full, room: room, scrollerStyle: pinnedScreen.style)
    check(popover.contentSize == expected.size && NSScroller.preferredScrollerStyle == pinnedScreen.style,
          "a popover asked to show has the size of the pinned screen: \(popover.contentSize) for \(expected.size) of \(full) in \(room)")
}

// The list in a pane that scrolls, in a window that is never put on screen.
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 300), styleMask: [.titled, .closable, .miniaturizable],
                      backing: .buffered, defer: false)
window.isReleasedWhenClosed = false
let outer = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 300))
outer.hasVerticalScroller = true
let pane = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 440, height: 900))
outer.documentView = pane
window.contentView = outer
themes.window = window
let listView = themes.listView!
pane.addSubview(listView)
NSLayoutConstraint.activate([
    listView.topAnchor.constraint(equalTo: pane.topAnchor, constant: 100),
    listView.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 20),
    listView.widthAnchor.constraint(equalToConstant: 400),
])
themes.prepareForDisplay(dark: false)
window.layoutIfNeeded()
let table = themes.themeTable
let clip = table.enclosingScrollView!.contentView

func eye(_ title: String) -> NSButton? {
    guard let row = themes.listTitles.firstIndex(of: title),
          let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) else { return nil }
    return cell.subviews.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "settings.theme-list.quicklook." + title }
}
func key(_ characters: String, code: UInt16, repeat isARepeat: Bool = false, flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                     windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                     isARepeat: isARepeat, keyCode: code)!
}
/// Makes a press or a release of the mouse button the application's current event, without sending it anywhere.
func mouse(_ type: NSEvent.EventType, _ number: Int) {
    let event = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: 0, context: nil, eventNumber: number, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
    NSApp.postEvent(event, atStart: true)
    let current = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date(timeIntervalSinceNow: 5), inMode: .default, dequeue: true)
    setup(current != nil && NSApp.currentEvent === current && current?.eventNumber == number, "the harness makes a mouse event current")
}
func popoverClosedItself() {
    // As the popover tells its delegate.
    let popover = themes.preview.popover
    if popover === presentedPopover { closedSinceShown = true }
    popover?.delegate?.popoverWillClose?(Notification(name: NSPopover.willCloseNotification, object: popover))
}
func space(repeat isARepeat: Bool = false) { table.keyDown(with: key(" ", code: 49, repeat: isARepeat)) }
func escape() { table.keyDown(with: key("\u{1b}", code: 53)) }
func arrow(down: Bool) {
    let c = String(Character(UnicodeScalar(down ? NSDownArrowFunctionKey : NSUpArrowFunctionKey)!))
    table.keyDown(with: key(c, code: down ? 125 : 126, flags: [.numericPad, .function]))
}
func select(_ title: String) {
    table.selectRowIndexes(IndexSet(integer: themes.listTitles.firstIndex(of: title)!), byExtendingSelection: false)
}
func rowRect(_ title: String) -> NSRect {
    let row = themes.listTitles.firstIndex(of: title)!
    var inset: CGFloat = 0
    if #available(macOS 11.0, *), table.effectiveStyle == .inset { inset = 10 }
    return table.rect(ofRow: row).insetBy(dx: inset, dy: 0).intersection(table.visibleRect)
}
var scrolledSamples = 0
// The screen and the scrollers of the samples shown in the list, as the sample saw them.
var scrollerStylesSeen = Set<Int>()
func checkShown(_ title: String, _ when: String, line: Int = #line) {
    check(themes.preview.shownTitle == title && themes.preview.popover != nil && themes.preview.shownSample != nil, "\(when): the sample of \(title) is shown (\(String(describing: themes.preview.shownTitle)))", line: line)
    check(presentedView === table && presentedEdge == NSRectEdge.maxX.rawValue && presentedRect == rowRect(title),
          "\(when): beside the row of \(title) (\(presentedRect) / \(rowRect(title)))", line: line)
    // The sample fills the popover, or, larger than the room beside its row, it scrolls in a scroll view that fills it.
    let content = themes.preview.popover?.contentViewController?.view
    let shown = themes.preview.shownSample
    let scroll = content?.subviews.first as? NSScrollView
    scroll?.tile()
    let clip = scroll?.contentView.bounds.size ?? .zero
    if let content, let shown {
        let holder: NSView = scroll ?? shown
        let scrolls = scroll.map { $0.documentView === shown && shown.frame.width >= clip.width - 1 && shown.frame.height >= clip.height - 1
            && (shown.frame.width > clip.width || shown.frame.height > clip.height) }
        check(content.subviews.count == 1 && holder.frame == content.bounds && (scrolls ?? (shown.superview === content))
              && themes.preview.popover?.contentSize == content.bounds.size,
              "\(when): the popover holds the sample at its size, or scrolling where it is larger: \(shown.frame.size) in \(content.bounds.size) (\(clip) in view)", line: line)
        // The size and the scrollers the room beside the row on the screen asks for: the sample scrolls in the directions
        // it is larger than its room, with those scrollers only, and shows whole in the others.
        // The size of the sample made apart from the one shown, with the same font: the one shown is whole.
        let full = ThemeSamplePreview.sampleView(colors: store.read(title: title) ?? [:], settings: settings).frame.size
        check(shown.frame.size == full, "\(when): the sample shown is whole: \(shown.frame.size) of \(full)", line: line)
        // On a pinned screen, the one the sample was given (read here without asking the sample's source again).
        let screen = pinnedScreen.map { _ in screensGiven.last } ?? themes.preview.visibleScreenFrame(window)
        if let pinnedScreen {
            check(screen == pinnedScreen.frame && NSScroller.preferredScrollerStyle == pinnedScreen.style,
                  "\(when): the sample sees the pinned screen: \(String(describing: screen))", line: line)
        }
        let anchor = window.convertToScreen(table.convert(rowRect(title), to: nil))
        let room = screen.map { ThemeSamplePreview.room(besideRect: anchor, inScreenFrame: $0) } ?? full
        let expected = ThemeSamplePreview.popoverSize(forSample: full, room: room, scrollerStyle: NSScroller.preferredScrollerStyle)
        check(content.bounds.size == expected.size && expected.size.width <= room.width && expected.size.height <= room.height
              && (scroll != nil) == (expected.across || expected.down),
              "\(when): the popover fits the room beside the row: \(content.bounds.size) of \(full) in \(room)", line: line)
        if let scroll {
            check(scroll.hasHorizontalScroller == expected.across && scroll.hasVerticalScroller == expected.down && !scroll.drawsBackground
                  && scroll.scrollerStyle == NSScroller.preferredScrollerStyle
                  && (expected.across ? clip.width < full.width : clip.width >= full.width)
                  && (expected.down ? clip.height < full.height : clip.height >= full.height),
                  "\(when): the scrollers of the directions the sample is larger, and whole in the others: \(clip) of \(full)", line: line)
            scrolledSamples += 1
            scrollerStylesSeen.insert(scroll.scrollerStyle.rawValue)
        } else {
            check(full.width <= room.width && full.height <= room.height, "\(when): a sample shown as it is fits its room: \(full) in \(room)", line: line)
        }
    } else {
        check(false, "\(when): a popover with a sample", line: line)
    }
    // A click elsewhere closes the popover, and its closing is told to the sample.
    let dark = ThemeSamplePreview.isDark(store.read(title: title) ?? [:])
    check(presentedPopover?.appearance?.bestMatch(from: [.aqua, .darkAqua]) == (dark ? .darkAqua : .aqua),
          "\(when): the popover has the light or dark appearance of \(title): \(String(describing: presentedPopover?.appearance?.name))", line: line)
    check(themes.preview.popover.map { $0.behavior == .transient && $0.delegate === themes.preview && $0 === presentedPopover } == true,
          "\(when): the popover asked to show is the one that holds the sample, closes at a click elsewhere and tells the sample", line: line)
    let shownText = themes.preview.shownSample?.backgroundColor
    check(same(shownText, ThemePalette.drawnColor(.background, in: store.read(title: title), dark: ThemeSamplePreview.isDark(store.read(title: title) ?? [:]))),
          "\(when): in the colors of \(title)", line: line)
}
func checkClosed(_ when: String, line: Int = #line) {
    check(themes.preview.shownTitle == nil && themes.preview.popover == nil, "\(when): no sample", line: line)
    check(closedSinceShown, "\(when): the popover last shown was told to close, or closed by itself", line: line)
}

// Each row has an eye at its end; without what Settings gives the sample, none.
check(!themes.listTitles.isEmpty && themes.listTitles.allSatisfy { eye($0) != nil }, "every row has an eye")
check(eye("SolarizedDark").map { $0.refusesFirstResponder && $0.toolTip == NSLocalizedString("Quick Look", comment: "") } == true,
      "the eye leaves the keyboard to the table")
do {
    let without = ThemeSettingsController(library: library)
    without.prepareForDisplay(dark: false)
    let row = without.listTitles.firstIndex(of: "SolarizedDark")!
    let cell = without.themeTable.view(atColumn: 0, row: row, makeIfNecessary: true)
    check(cell?.subviews.contains { $0.identifier?.rawValue.hasPrefix("settings.theme-list.quicklook.") == true } == false, "no eye without a style")
}

// The eye of a row selects it and shows its sample beside it; a second click closes it. Another view has the keyboard, as
// the sidebar of Settings has it after a click on the pane: each click on an eye gives it to the list, so that the arrow
// keys then choose themes.
select("LiteTheme")
let elsewhere = NSTextView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
window.contentView?.addSubview(elsewhere)
setup(window.makeFirstResponder(elsewhere) && window.firstResponder === elsewhere, "another view has the keyboard")
var before = presented
eye("SolarizedDark")!.performClick(nil)
check(themes.editingTitle == "SolarizedDark" && themes.themeTable.selectedRow == themes.listTitles.firstIndex(of: "SolarizedDark"), "the eye selects its row")
checkShown("SolarizedDark", "the eye")
check(presented == before + 1, "one popover asked for")
check(window.firstResponder === table, "the click on the eye gives the list the keyboard: \(String(describing: window.firstResponder))")
setup(window.makeFirstResponder(elsewhere), "another view has the keyboard again")
eye("SolarizedDark")!.performClick(nil)
checkClosed("the eye again")
check(window.firstResponder === table, "the click that closes the sample gives the list the keyboard: \(String(describing: window.firstResponder))")
// The eye of another row while a sample is shown shows that one instead.
eye("SolarizedDark")!.performClick(nil)
eye("DarkTheme")!.performClick(nil)
checkShown("DarkTheme", "the eye of another row")
check(themes.editingTitle == "DarkTheme", "the theme edited follows")
// A press outside the popover closes it before the click reaches what was pressed: a click on the eye of the theme shown
// leaves it closed, and the next click shows it. The press that closed the sample of one theme does not keep the eye of
// another from showing its own.
mouse(.leftMouseDown, 41)
popoverClosedItself()
checkClosed("the popover closed by itself")
before = presented
mouse(.leftMouseUp, 41)
setup(window.makeFirstResponder(elsewhere), "another view has the keyboard before the click whose press closed the popover")
eye("DarkTheme")!.performClick(nil)
checkClosed("the click whose press closed the popover")
check(presented == before, "that click asks for nothing")
check(window.firstResponder === table, "that click gives the list the keyboard: \(String(describing: window.firstResponder))")
elsewhere.removeFromSuperview()
mouse(.leftMouseDown, 42)
mouse(.leftMouseUp, 42)
eye("DarkTheme")!.performClick(nil)
checkShown("DarkTheme", "the next click")
mouse(.leftMouseDown, 43)
popoverClosedItself()
mouse(.leftMouseUp, 43)
eye("SolarizedDark")!.performClick(nil)
checkShown("SolarizedDark", "a click on another eye whose press closed the popover")
themes.preview.popoverWillClose(Notification(name: NSPopover.willCloseNotification, object: NSPopover()))
checkShown("SolarizedDark", "another popover closed")
eye("DarkTheme")!.performClick(nil)
checkShown("DarkTheme", "the eye of DarkTheme again")

// The Space bar shows the sample of the selected theme or closes it; held down it does so once. Escape closes it.
escape()
checkClosed("Escape")
select("Manteuffel")
space()
checkShown("Manteuffel", "the Space bar")
space(repeat: true)
checkShown("Manteuffel", "the Space bar held down")
space()
checkClosed("the Space bar again")
check(pane.keys.isEmpty, "the Space bar and Escape stay in the list: \(pane.keys)")
// Escape with no sample shown goes on as before (to the window).
escape()
checkClosed("Escape with no sample")
check(pane.keys == ["\u{1b}"], "Escape with no sample goes on: \(pane.keys)")
pane.keys = []
space()
// The arrow keys move the selection, and the sample follows.
arrow(down: true)
let next = themes.listTitles[themes.listTitles.firstIndex(of: "Manteuffel")! + 1]
checkShown(next, "the down arrow")
check(themes.editingTitle == next, "the theme edited follows the arrow")
arrow(down: false)
checkShown("Manteuffel", "the up arrow")
// A selection made otherwise is followed too.
select("GLG-Lite")
checkShown("GLG-Lite", "a selection")
// Without a sample shown, the selection opens none.
escape()
select("Dracula")
checkClosed("a selection without a sample")

// A space typed in a name that selects its row is part of the name: the sample does not open.
select("Dracula")
for character in ["T", "e", "X", "2", "i", "m", "g", " "] {
    table.keyDown(with: key(character, code: character == " " ? 49 : 0))
}
checkClosed("a space in a name typed")
check(!pane.keys.contains(" "), "the keys of a name stay in the list: \(pane.keys)")
check(themes.listTitles[table.selectedRow].hasPrefix("TeX2img"), "the name typed selected its row: \(themes.listTitles[table.selectedRow])")
// AppKit ends a name typed 0.625 seconds after its last key (TeXShop waits 2.5 seconds too).
RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.5))
space()
checkShown(themes.listTitles[table.selectedRow], "the Space bar after the name has ended")
escape()

// The sample closes when TeX2img is left, when its window closes or is minimized, when the list is read again, when
// the colors of its theme change, and when a name is edited.
func open(_ title: String) {
    themes.preview.close()
    select(title)
    space()
}
open("SolarizedLite")
NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
checkClosed("TeX2img left")
open("SolarizedLite")
let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true)
NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: other)
NotificationCenter.default.post(name: NSWindow.willMiniaturizeNotification, object: other)
checkShown("SolarizedLite", "another window closed or minimized")
NotificationCenter.default.post(name: NSWindow.willMiniaturizeNotification, object: window)
checkClosed("the window minimized")
open("SolarizedLite")
NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
checkClosed("the window closed")
open("SolarizedLite")
themes.reloadThemeMenus()
checkClosed("the list read again")
open("Extra 1")
themes.renameTheme(nil)
check((window.firstResponder as? NSTextView)?.isFieldEditor == true, "the name of Extra 1 is edited")
checkClosed("a name edited")
window.makeFirstResponder(table)

// The eye of a theme being renamed: the name is taken first, and the sample is that of the new name.
select("Extra 2")
themes.renameTheme(nil)
if let editor = window.firstResponder as? NSTextView {
    editor.string = "Extra Renamed"
    eye("Extra 2")!.performClick(nil)
    check(themes.listTitles.contains("Extra Renamed") && !themes.listTitles.contains("Extra 2"), "the name was taken")
    check(window.firstResponder === table, "the list has the keyboard again after the name was taken: \(String(describing: window.firstResponder))")
    checkShown("Extra Renamed", "the eye of the theme being renamed")
} else {
    check(false, "the name of Extra 2 is edited")
}
themes.preview.close()
window.makeFirstResponder(table)
// The eye of another row while a name is edited: the name is taken, and the sample is that of the other row.
select("Extra Renamed")
themes.renameTheme(nil)
if let editor = window.firstResponder as? NSTextView {
    editor.string = "Extra Renamed Again"
    eye("Extra 3")!.performClick(nil)
    check(themes.listTitles.contains("Extra Renamed Again") && !themes.listTitles.contains("Extra Renamed"), "the name was taken before the other eye")
    check(themes.listTitles[table.selectedRow] == "Extra 3" && window.firstResponder === table, "the eye of another row selects it and the list has the keyboard")
    checkShown("Extra 3", "the eye of another row while a name was edited")
} else {
    check(false, "the name of Extra Renamed is edited")
}
themes.preview.close()
window.makeFirstResponder(table)
// A name that cannot be taken (another theme has it): the eye does no more than tell why.
select("Extra 1")
themes.renameTheme(nil)
if let editor = window.firstResponder as? NSTextView {
    editor.string = "Extra 3"
    messages = []
    before = presented
    eye("Extra 1")!.performClick(nil)
    check(themes.listTitles.contains("Extra 1") && messages.count == 1 && presented == before && themes.preview.shownTitle == nil,
          "the eye of a theme whose new name is taken: \(messages)")
} else {
    check(false, "the name of Extra 1 is edited again")
}
window.makeFirstResponder(table)

// A theme whose file was renamed elsewhere (in case only too, or its extension) or cannot be read or has a color that
// is not one shows none, and a click on its eye changes nothing. The list lists ".plist" only.
func writePlist(_ colors: [String: Any], _ name: String) {
    try! PropertyListSerialization.data(fromPropertyList: colors, format: .xml, options: 0).write(to: folder.appendingPathComponent(name))
}
writePlist(["Title": "Extra Damaged", "EditorBackground": "damaged", "EditorText": [0.1, 0.1, 0.1]], "Extra Damaged.plist")
writePlist(["Title": "Extra Partial", "EditorBackground": [0.9, 0.85, 0.7]], "Extra Partial.plist")
// As TeXShop: a theme of a title only, or of a title and the switches, shows the built-in colors; a file of other
// settings, a color of another kind among good ones, or a color of five values shows none.
writePlist(["Title": "Extra Title Only"], "Extra Title Only.plist")
writePlist(["Title": "Extra Switches", "EditorSelectionUsesSystemColor": true], "Extra Switches.plist")
writePlist(["Title": "Extra Margins", "PageMargins": [10, 20, 30, 40]], "Extra Margins.plist")
writePlist(["Title": "Extra Footnote", "EditorText": [0.1, 0.1, 0.1, 1], "FootnoteColor": "broken"], "Extra Footnote.plist")
writePlist(["Title": "Extra Five", "EditorText": [0.2, 0.3, 0.4, 1, "bad"]], "Extra Five.plist")
writePlist(["Title": 42], "Extra Number Title.plist")
writePlist(["Title": "Extra Private", "EditorText": [0.1, 0.1, 0.1, 1], "PrivateInk": [0, "oops", 0, 1]], "Extra Private.plist")
writePlist(["Title": "Extra Unknown Only", "PrivateInk": [0, 0.5, 0, 1]], "Extra Unknown Only.plist")
// As TeXShop and as TeX2img reads colors: five numbers (the first four are read), a switch-like number, and another
// array of numbers beside a color.
writePlist(["Title": "Extra Five Numbers", "EditorText": [0.1, 0.2, 0.3, 1, 9]], "Extra Five Numbers.plist")
writePlist(["Title": "Extra Boolean", "EditorText": [true, 0, 0, 1]], "Extra Boolean.plist")
writePlist(["Title": "Extra Unknown", "EditorText": [0.1, 0.1, 0.1, 1], "PrivateInk": [0, 0.5, 0, 1]], "Extra Unknown.plist")
// A value past the four read may be any number; one of the four read must be finite.
writePlist(["Title": "Extra Fifth NaN", "EditorText": [0.1, 0.2, 0.3, 1, Double.nan]], "Extra Fifth NaN.plist")
writePlist(["Title": "Extra Alpha NaN", "EditorText": [0.1, 0.2, 0.3, Double.nan]], "Extra Alpha NaN.plist")
// SyntaxMarker of earlier themes colors the braces where SyntaxMarkerCurly is missing: a NaN in it shows none, and a
// good one colors the braces of the sample.
writePlist(["Title": "Extra Marker NaN", "EditorText": [0.1, 0.2, 0.3, 1], "SyntaxMarker": [0, Double.nan, 0, 1]], "Extra Marker NaN.plist")
writePlist(["Title": "Extra Marker", "EditorText": [0.1, 0.2, 0.3, 1], "SyntaxMarker": [0, 0.5, 0, 1]], "Extra Marker.plist")
// Where SyntaxMarkerCurly is there, SyntaxMarker is not drawn: a NaN in it does no harm, and the braces have the color
// of SyntaxMarkerCurly. A NaN in SyntaxMarkerCurly itself shows none.
writePlist(["Title": "Extra Curly", "EditorText": [0.1, 0.2, 0.3, 1], "SyntaxMarkerCurly": [0.7, 0.15, 0.3, 1],
            "SyntaxMarker": [0, Double.nan, 0, 1]], "Extra Curly.plist")
// The cursor and the selection are drawn in the system's colors while their switches are on (the selection's is on
// where the theme has none): a NaN in a color not drawn does no harm. A NaN in a color drawn shows none.
writePlist(["Title": "Extra System Selection", "EditorText": [0.1, 0.2, 0.3, 1], "EditorSelectionUsesSystemColor": true,
            "EditorSelection": [0, Double.nan, 0, 1]], "Extra System Selection.plist")
writePlist(["Title": "Extra Default Selection", "EditorText": [0.1, 0.2, 0.3, 1], "EditorSelection": [0, Double.nan, 0, 1]],
           "Extra Default Selection.plist")
writePlist(["Title": "Extra Own Selection NaN", "EditorText": [0.1, 0.2, 0.3, 1], "EditorSelectionUsesSystemColor": false,
            "EditorSelection": [0, Double.nan, 0, 1]], "Extra Own Selection NaN.plist")
writePlist(["Title": "Extra System Cursor", "EditorText": [0.1, 0.2, 0.3, 1], "EditorInsertionPointUsesSystemColor": true,
            "EditorInsertionPoint": [0, Double.nan, 0, 1]], "Extra System Cursor.plist")
writePlist(["Title": "Extra Own Cursor NaN", "EditorText": [0.1, 0.2, 0.3, 1], "EditorInsertionPoint": [0, Double.nan, 0, 1]],
           "Extra Own Cursor NaN.plist")
// Under the system's color the theme's own must still be a color: three numbers or more.
let brokenColors: [(String, Any)] = [("Short", [0, 1]), ("Text", [0, 0, 0, 1, "x"] as [Any]), ("String", "color")]
for (name, value) in brokenColors {
    writePlist(["Title": "Extra System Selection \(name)", "EditorText": [0.1, 0.2, 0.3, 1], "EditorSelectionUsesSystemColor": true,
                "EditorSelection": value], "Extra System Selection \(name).plist")
    writePlist(["Title": "Extra System Cursor \(name)", "EditorText": [0.1, 0.2, 0.3, 1], "EditorInsertionPointUsesSystemColor": true,
                "EditorInsertionPoint": value], "Extra System Cursor \(name).plist")
}
writePlist(["Title": "Extra Curly NaN", "EditorText": [0.1, 0.2, 0.3, 1], "SyntaxMarkerCurly": [0, Double.nan, 0, 1],
            "SyntaxMarker": [0, 0.5, 0, 1]], "Extra Curly NaN.plist")
// A color TeX2img does not draw is only numbers, as in TeXShop: a NaN there does no harm.
writePlist(["Title": "Extra Private NaN", "EditorText": [0.1, 0.2, 0.3, 1], "PrivateInk": [0, Double.nan, 0, 1],
            "FootnoteColor": [0, Double.nan, 0, 1]], "Extra Private NaN.plist")
themes.reloadThemeMenus()
select("Extra 3")
try! FileManager.default.moveItem(at: folder.appendingPathComponent("Extra 4.plist"), to: folder.appendingPathComponent("Extra Elsewhere.plist"))
try! FileManager.default.moveItem(at: folder.appendingPathComponent("Extra 5.plist"), to: folder.appendingPathComponent("extra 5.plist"))
try! Data("not a theme".utf8).write(to: folder.appendingPathComponent("Extra 6.plist"))
setup(rename(folder.appendingPathComponent("Extra 1.plist").path, folder.appendingPathComponent("Extra 1.PLIST").path) == 0, "Extra 1 gets .PLIST")
before = presented
let rejected = ["Extra 4", "Extra 5", "Extra 6", "Extra Damaged", "Extra 1", "Extra Margins", "Extra Footnote", "Extra Five",
              "Extra Number Title", "Extra Private", "Extra Unknown Only", "Extra Alpha NaN", "Extra Marker NaN", "Extra Curly NaN", "Extra Own Selection NaN", "Extra Own Cursor NaN"]
    + brokenColors.flatMap { ["Extra System Selection \($0.0)", "Extra System Cursor \($0.0)"] }
// Each from the same start: no sample, Extra 3 selected, and the count of samples asked for taken just before.
rejected.forEach { title in
    themes.preview.close()
    select("Extra 3")
    let start = presented
    eye(title)!.performClick(nil)
    check(themes.listTitles[table.selectedRow] == "Extra 3" && themes.preview.shownTitle == nil && presented == start, "the eye of \(title) changes nothing")
}
// The Space bar on such a row shows none either.
rejected.forEach { title in
    themes.preview.close()
    select(title)
    let start = presented
    space()
    check(themes.listTitles[table.selectedRow] == title && themes.preview.shownTitle == nil && presented == start, "the Space bar on \(title) shows nothing")
}
select("Extra 3")
setup(rename(folder.appendingPathComponent("Extra 1.PLIST").path, folder.appendingPathComponent("Extra 1.plist").path) == 0, "Extra 1 gets .plist again")
// A theme that has some colors only, in three numbers, is shown with the others of its light or dark background.
for title in ["Extra Partial", "Extra Title Only", "Extra Switches", "Extra Five Numbers", "Extra Boolean", "Extra Unknown", "Extra Fifth NaN", "Extra Private NaN", "Extra Marker", "Extra Curly",
              "Extra System Selection", "Extra Default Selection", "Extra System Cursor"] {
    eye(title)!.performClick(nil)
    checkShown(title, "a theme with some colors only, or none")
    if title == "Extra Marker", let shown = themes.preview.shownSample {
        check(same(foreground(shown, at("{article}")), NSColor(srgbRed: 0, green: 0.5, blue: 0, alpha: 1)), "the braces in the color of SyntaxMarker")
    }
    if title.hasSuffix(" Selection"), let shown = themes.preview.shownSample {
        check(same(background(shown, at("selection")), NSColor.selectedTextBackgroundColor), "\(title): the selection in the system's color")
    }
    if title == "Extra Curly", let shown = themes.preview.shownSample {
        check(same(foreground(shown, at("{article}")), NSColor(srgbRed: 0.7, green: 0.15, blue: 0.3, alpha: 1)), "the braces in the color of SyntaxMarkerCurly")
    }
    themes.preview.close()
}
// A sample shown follows the arrow onto such a theme only by closing.
select("Extra 6")
select("Extra 3")
space()
checkShown("Extra 3", "Extra 3")
arrow(down: true)
check(themes.listTitles[table.selectedRow] == "Extra 4", "the arrow selects Extra 4")
checkClosed("the arrow onto a theme renamed elsewhere in case only")
themes.reloadThemeMenus()

// A sample shows what the theme's file holds when it is opened.
do {
    var colors = store.read(title: "Extra 1")!
    colors["EditorBackground"] = [0.5, 0.25, 0.75, 1]
    try! store.write(colors, title: "Extra 1")
    open("Extra 1")
    check(same(themes.preview.shownSample?.backgroundColor, NSColor(srgbRed: 0.5, green: 0.25, blue: 0.75, alpha: 1)), "the colors the file has now")
}

// When the list scrolls, the sample moves with its row as it is, and closes when the row has left the view.
themes.preview.close()
clip.scroll(to: .zero)
table.enclosingScrollView!.reflectScrolledClipView(clip)
let first = themes.listTitles[1]
open(first)
checkShown(first, "the second row")
let sampleBefore = themes.preview.shownSample
before = presented
clip.scroll(to: NSPoint(x: 0, y: 10))
table.enclosingScrollView!.reflectScrolledClipView(clip)
check(themes.preview.shownTitle == first && themes.preview.shownSample === sampleBefore && presented == before + 1
      && presentedRect == rowRect(first), "the sample moves with its row as it is")
clip.scroll(to: NSPoint(x: 0, y: 200))
table.enclosingScrollView!.reflectScrolledClipView(clip)
checkClosed("the row left the view")
// The pane around the list scrolls: the same.
clip.scroll(to: .zero)
table.enclosingScrollView!.reflectScrolledClipView(clip)
open(first)
before = presented
outer.contentView.scroll(to: NSPoint(x: 0, y: 40))
outer.reflectScrolledClipView(outer.contentView)
check(themes.preview.shownTitle == first && presented == before + 1 && presentedRect == rowRect(first), "the sample moves when the pane scrolls")
outer.contentView.scroll(to: NSPoint(x: 0, y: 600))
outer.reflectScrolledClipView(outer.contentView)
check(rowRect(first).isEmpty, "the row is out of the pane")
checkClosed("the pane scrolled the row away")
outer.contentView.scroll(to: .zero)
outer.reflectScrolledClipView(outer.contentView)
// A key that selects a row out of view brings it into view for the sample.
themes.preview.close()
select(themes.listTitles[0])
space()
let last = themes.listTitles[themes.listTitles.count - 1]
table.keyDown(with: key(String(Character(UnicodeScalar(NSEndFunctionKey)!)), code: 119, flags: [.function]))
check(themes.preview.shownTitle == nil || !rowRect(themes.preview.shownTitle!).isEmpty, "End: a sample is beside a row in view")
select(last)
check(themes.preview.shownTitle == nil || themes.preview.shownTitle == last, "the selection of the last row")

// A key that scrolls the list and leaves the selection where it is (End) moves the sample with its row while the row
// stays in view, and closes it when the row leaves the view (Home). The list stands 60 points above its end, so that
// a row is in view before and after End.
themes.preview.close()
do {
    let listScroll = table.enclosingScrollView!
    let listClip = listScroll.contentView
    let end = table.bounds.height - listClip.bounds.height
    listClip.scroll(to: NSPoint(x: 0, y: end - 60))
    listScroll.reflectScrolledClipView(listClip)
    let staying = table.row(at: NSPoint(x: table.bounds.midX, y: end + 40))
    setup(staying >= 0 && end > 100 && table.visibleRect.contains(table.rect(ofRow: staying)),
          "a row in view now and at the end of the list: \(staying), \(end), \(table.visibleRect)")
    let title = themes.listTitles[staying]
    select(title)
    space()
    checkShown(title, "before End")
    check(listClip.bounds.origin.y == end - 60, "the row was in view: the list has not scrolled for its sample")
    let beforeEnd = themes.preview.shownSample
    let shownBefore = presented
    table.keyDown(with: key(String(Character(UnicodeScalar(NSEndFunctionKey)!)), code: 119, flags: [.function]))
    check(listClip.bounds.origin.y == end && table.selectedRow == staying && abs(rowRect(title).height - table.rect(ofRow: staying).height) < 0.5,
          "End scrolls the list, keeps the selection and leaves its row in view: \(listClip.bounds.origin) \(rowRect(title))")
    checkShown(title, "after End")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
    checkShown(title, "a moment after End")
    check(themes.preview.shownSample === beforeEnd && presented > shownBefore, "End moved the sample as it is")
    table.keyDown(with: key(String(Character(UnicodeScalar(NSHomeFunctionKey)!)), code: 115, flags: [.function]))
    check(listClip.bounds.origin.y == 0 && table.selectedRow == staying && rowRect(title).isEmpty,
          "Home scrolls the list to its top and keeps the selection out of view: \(listClip.bounds.origin)")
    checkClosed("after Home")
}

// The sample the list shows has the braces matched and what they enclose, and the fullwidth plus, in the theme's colors.
do {
    let theme = store.read(title: "SolarizedDark")!
    let dark = ThemeSamplePreview.isDark(theme)
    let enclosed = ThemeSamplePreview.sampleEnclosedRange
    let highlighted = ThemePalette.drawnColor(.highlightedBrace, in: theme, dark: dark), plain = ThemePalette.drawnColor(.marker, in: theme, dark: dark)
    setup(!same(highlighted, plain), "SolarizedDark tells matched braces from others")
    open("SolarizedDark")
    checkShown("SolarizedDark", "the braces of the list's sample")
    if let shown = themes.preview.shownSample {
        check(same(foreground(shown, enclosed.location), highlighted) && same(foreground(shown, NSMaxRange(enclosed) - 1), highlighted),
              "the list's sample: the matched braces")
        check(same(background(shown, enclosed.location + 1), ThemePalette.drawnColor(.enclosedContent, in: theme, dark: dark)),
              "the list's sample: what they enclose")
        checkFullwidth(shown, theme, dark, "the list's sample")
    }
    themes.preview.close()
}

// The pane around the list hides the first rows and part of the next: the Space bar and the up arrow bring each row
// wholly into view in the pane, and the sample follows.
themes.preview.close()
clip.scroll(to: .zero)
table.enclosingScrollView!.reflectScrolledClipView(clip)
let rowHeight = table.rect(ofRow: 3).height
func cutPane(_ row: Int, _ cut: CGFloat) {
    let rect = pane.convert(table.rect(ofRow: row), from: table)
    outer.contentView.scroll(to: NSPoint(x: 0, y: rect.minY + cut))
    outer.reflectScrolledClipView(outer.contentView)
}
cutPane(3, 10)
setup(abs(rowRect(themes.listTitles[3]).height - (rowHeight - 10)) < 0.5 && rowRect(themes.listTitles[2]).isEmpty,
      "the pane hides rows 0 to 2 and part of row 3: \(rowRect(themes.listTitles[3]))")
select(themes.listTitles[3])
var paneBefore = outer.contentView.bounds.origin.y
space()
checkShown(themes.listTitles[3], "the Space bar on the row the pane hides in part")
check(abs(rowRect(themes.listTitles[3]).height - rowHeight) < 0.5 && abs(paneBefore - outer.contentView.bounds.origin.y - 10) < 0.5,
      "the Space bar brings the row into view: the pane scrolled \(paneBefore - outer.contentView.bounds.origin.y)")
for row in [2, 1, 0] {
    paneBefore = outer.contentView.bounds.origin.y
    arrow(down: false)
    check(table.selectedRow == row && abs(rowRect(themes.listTitles[row]).height - rowHeight) < 0.5,
          "the up arrow selects row \(row) and brings it into view: \(rowRect(themes.listTitles[row]))")
    check(paneBefore - outer.contentView.bounds.origin.y > 0.5, "the pane scrolled for row \(row)")
    checkShown(themes.listTitles[row], "the up arrow to row \(row)")
}
themes.preview.close()

// Without a sample, the pane hides the first rows of the list and part of the next: an up arrow held down brings each
// row it selects into view in the pane too, at once, and shows no sample (TeXShop 2653392bb). NSTableView's own
// scrollRowToVisible, which scrolls with an animation, is counted while the keys are held: the list never uses it
// (TeXShop d9e3d7c0f).
var systemRowScrolls = 0
let systemScroll = class_getInstanceMethod(NSTableView.self, #selector(NSTableView.scrollRowToVisible(_:)))!
let systemScrollIMP = method_getImplementation(systemScroll)
typealias ScrollRow = @convention(c) (NSTableView, Selector, Int) -> Void
let countedScroll: @convention(block) (NSTableView, Int) -> Void = { table, row in
    systemRowScrolls += 1
    unsafeBitCast(systemScrollIMP, to: ScrollRow.self)(table, #selector(NSTableView.scrollRowToVisible(_:)), row)
}
check(class_getMethodImplementation(ThemeListTable.self, #selector(NSTableView.scrollRowToVisible(_:)))
      != class_getMethodImplementation(NSTableView.self, #selector(NSTableView.scrollRowToVisible(_:))),
      "the theme list scrolls to a row at once, without the system's scroll animation")
method_setImplementation(systemScroll, imp_implementationWithBlock(countedScroll))
clip.scroll(to: .zero)
table.enclosingScrollView!.reflectScrolledClipView(clip)
cutPane(3, 10)
select(themes.listTitles[3])
check(themes.preview.shownTitle == nil && rowRect(themes.listTitles[2]).isEmpty, "rows 0 to 2 are hidden by the pane, with no sample")
func heldArrow(down: Bool) {
    let c = String(Character(UnicodeScalar(down ? NSDownArrowFunctionKey : NSUpArrowFunctionKey)!))
    table.keyDown(with: key(c, code: down ? 125 : 126, repeat: true, flags: [.numericPad, .function]))
}
for row in [2, 1, 0] {
    heldArrow(down: false)
    check(table.selectedRow == row && abs(rowRect(themes.listTitles[row]).height - rowHeight) < 0.5,
          "the up arrow held without a sample: row \(row) selected and in view in the pane at once: \(rowRect(themes.listTitles[row]))")
    checkClosed("after the up arrow held to row \(row) without a sample")
}
// A key that leaves the selection where it is (the up arrow on row 0) does not scroll the pane, even where the pane
// hides part of the row.
cutPane(0, 10)
let paneAtTop = outer.contentView.bounds.origin
heldArrow(down: false)
check(table.selectedRow == 0 && outer.contentView.bounds.origin == paneAtTop, "the up arrow on row 0 leaves the pane where it is")
outer.contentView.scroll(to: .zero)
outer.reflectScrolledClipView(outer.contentView)
// An arrow key held down through the whole list: the selected row is in sight in the list after every repeat, before
// the run loop runs again. The list is made shorter than its rows for this.
let listFrame = table.enclosingScrollView!.frame
table.enclosingScrollView!.setFrameSize(NSSize(width: listFrame.width, height: rowHeight * 3.5))
check(table.visibleRect.height < table.bounds.height - rowHeight, "the list is longer than its view")
for row in 1..<themes.listTitles.count {
    heldArrow(down: true)
    check(table.selectedRow == row && table.visibleRect.insetBy(dx: 0, dy: -0.5).contains(table.rect(ofRow: row)),
          "the down arrow held: row \(row) selected and in sight at once: \(table.rect(ofRow: row)) in \(table.visibleRect)")
}
for row in stride(from: themes.listTitles.count - 2, through: 0, by: -1) {
    heldArrow(down: false)
    check(table.selectedRow == row && table.visibleRect.insetBy(dx: 0, dy: -0.5).contains(table.rect(ofRow: row)),
          "the up arrow held: row \(row) selected and in sight at once: \(table.rect(ofRow: row)) in \(table.visibleRect)")
}
method_setImplementation(systemScroll, systemScrollIMP)
check(systemRowScrolls == 0, "the held arrow keys never scrolled with NSTableView's own animated scroll (\(systemRowScrolls) times)")
checkClosed("after arrow keys held with nothing shown")
table.enclosingScrollView!.setFrameSize(listFrame.size)
clip.scroll(to: .zero)
table.enclosingScrollView!.reflectScrolledClipView(clip)

// A large source font, shown at the largest size of the sample: the sample scrolls in a popover that fits the screen
// beside its row, on the wider side of the row (a screen of 1100 × 320 points, then 1100 × 800, whatever the Mac running
// the test has, or none).
do {
    pinnedRegion = false
    var pinned = NSRect(x: 0, y: 0, width: 1100, height: 320)
    themes.preview.visibleScreenFrame = { _ in pinned }
    settings.font = NSFont.userFixedPitchFont(ofSize: 96) ?? NSFont.monospacedSystemFont(ofSize: 96, weight: .regular)
    for x in [CGFloat(0), 600] {
        window.setFrameOrigin(NSPoint(x: x, y: 100))
        open("SolarizedDark")
        let popover = themes.preview.popover
        let scroll = popover?.contentViewController?.view.subviews.first as? NSScrollView
        let sampleSize = themes.preview.shownSample?.frame.size ?? .zero
        // The room on the wider side of the row on the screen, from where the row is.
        let anchor = window.convertToScreen(table.convert(rowRect("SolarizedDark"), to: nil))
        let room = max(pinned.maxX - anchor.maxX, anchor.minX - pinned.minX) - 32
        check(sampleSize.width > room && sampleSize.height > 320 - 32 && themes.preview.shownSample?.font?.pointSize == 24
              && themes.preview.shownSample?.font?.fontName == settings.font.fontName,
              "a sample at 96 points is shown at 24, larger than the room beside its row: \(sampleSize) in \(room)")
        check(scroll != nil && scroll?.documentView === themes.preview.shownSample && scroll?.hasHorizontalScroller == true
              && scroll?.hasVerticalScroller == true, "it scrolls both ways (window at \(x))")
        check(sampleSize == ThemeSamplePreview.sampleView(colors: store.read(title: "SolarizedDark")!, settings: settings).frame.size,
              "the sample that scrolls is whole (window at \(x)): \(sampleSize)")
        check(popover.map { abs($0.contentSize.width - room) < 0.5 && abs($0.contentSize.height - (320 - 32)) < 0.5 } == true,
              "the popover fills the room beside its row (window at \(x)): \(String(describing: popover?.contentSize)) in \(room)")
    }
    window.setFrameOrigin(.zero)
    // A sample that scrolls across only, with overlay scrollers: as high as the sample. The scrollers change (a mouse is
    // plugged in): the sample closes, and opened again has legacy scrollers, which take room of their own.
    pinned = NSRect(x: 0, y: 0, width: 1100, height: 800)
    settings.font = NSFont.userFixedPitchFont(ofSize: 36) ?? NSFont.monospacedSystemFont(ofSize: 36, weight: .regular)
    func scrollView() -> NSScrollView? { themes.preview.popover?.contentViewController?.view.subviews.first as? NSScrollView }
    scrollerStyle = .overlay
    open("SolarizedDark")
    let height36 = themes.preview.shownSample?.frame.height ?? 0
    check(themes.preview.shownSample?.frame.size == ThemeSamplePreview.sampleView(colors: store.read(title: "SolarizedDark")!, settings: settings).frame.size,
          "the sample that scrolls across is whole")
    scrollView()?.tile()
    check(scrollView()?.contentSize.height == height36, "with overlay scrollers the sample is seen whole down: \(String(describing: scrollView()?.contentSize))")
    check(height36 > 0 && height36 < 800 - 32 && scrollView()?.scrollerStyle == .overlay && scrollView()?.hasHorizontalScroller == true
          && scrollView()?.hasVerticalScroller == false && themes.preview.popover?.contentSize.height == height36,
          "36 points with overlay scrollers: \(String(describing: themes.preview.popover?.contentSize)) for \(height36)")
    check(themes.preview.shownSample?.font?.pointSize == 24, "36 points are shown at 24")
    scrollerStyle = .legacy
    NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    checkClosed("the scrollers changed")
    open("SolarizedDark")
    let legacy = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    scrollView()?.tile()
    check(scrollView()?.contentSize.height == themes.preview.shownSample?.frame.height,
          "with legacy scrollers the sample is seen whole down: \(String(describing: scrollView()?.contentSize))")
    check(scrollView()?.scrollerStyle == .legacy && scrollView()?.hasHorizontalScroller == true && scrollView()?.hasVerticalScroller == false
          && themes.preview.popover?.contentSize.height == height36 + legacy,
          "36 points with legacy scrollers: \(String(describing: themes.preview.popover?.contentSize))")
    scrollerStyle = .overlay
    themes.preview.close()
    settings.font = font17
    before = presented
    open("SolarizedDark")
    if let popover = themes.preview.popover, let sample = themes.preview.shownSample {
        check(presented == before + 1 && themes.preview.shownTitle == "SolarizedDark" && sample.superview === popover.contentViewController?.view
              && popover.contentSize == sample.frame.size, "a sample that fits does not scroll")
    } else {
        check(false, "a sample at 17 points is shown")
    }
    // Without a screen, the sample is as large as it is.
    themes.preview.visibleScreenFrame = { _ in nil }
    settings.font = NSFont.userFixedPitchFont(ofSize: 96) ?? NSFont.monospacedSystemFont(ofSize: 96, weight: .regular)
    before = presented
    open("SolarizedDark")
    if let popover = themes.preview.popover, let sample = themes.preview.shownSample {
        check(presented == before + 1 && themes.preview.shownTitle == "SolarizedDark" && sample.font?.pointSize == 24
              && sample.superview === popover.contentViewController?.view && popover.contentSize == sample.frame.size,
              "no screen: the sample as large as it is")
    } else {
        check(false, "no screen: a sample is shown")
    }
    settings.font = font17
    themes.preview.close()
    themes.preview.visibleScreenFrame = screenOfRun
    scrollerStyle = pinnedScreen?.style ?? .overlay
    pinnedRegion = pinnedScreen != nil
}

// The sample closes when the list leaves its window. Shown before, it is that of the screen and the scrollers of the run
// again, after the part that changed them.
open("SolarizedDark")
checkShown("SolarizedDark", "after the screens and the scrollers changed for the large fonts")
listView.removeFromSuperview()
checkClosed("the list left the window")

// On a narrow screen the samples shown scrolled in their popovers.
if let pinnedScreen {
    check(scrolledSamples > 0, "on a screen of \(pinnedScreen.frame.size) some samples shown scroll")
    print("samples shown that scrolled on a screen of \(Int(pinnedScreen.frame.width)) x \(Int(pinnedScreen.frame.height)): \(scrolledSamples); popovers asked to show there: \(pinnedShows)")
    // What the samples saw, for the runner to compare with the screen it asked for.
    let style = scrollerStylesSeen.count == 1 ? (scrollerStylesSeen.first == NSScroller.Style.legacy.rawValue ? "legacy" : "overlay") : "mixed"
    // The screens given to the samples, all the same, and the scrollers they had.
    let screenSeen = Set(screensGiven.map { "\($0)" }).count == 1 ? screensGiven.first : nil
    print("SCREEN SEEN \(Int(screenSeen?.width ?? 0)) \(Int(screenSeen?.height ?? 0)) \(style)")
}

// A theme in use changed in its file while Settings was closed (another copy of TeX2img, an editor): opening Settings
// reads it again and tells the editors, which give their text color only then (12-10).
do {
    var told = 0
    themes.colorsChanged = { told += 1 }
    themes.prepareForDisplay(dark: false)
    check(told == 0, "Settings opened with no theme changed told the editors \(told) times")
    let title = themes.lightTitle
    var colors = store.read(title: title) ?? [:]
    colors[ThemeRole.text.key] = [0.91, 0.12, 0.13, 1]
    try! store.write(colors, title: title)
    themes.prepareForDisplay(dark: false)
    check(told == 1, "the text color of \(title) changed in its file told the editors \(told) times")
    check(same(library.color(.text, lightTitle: themes.lightTitle, darkTitle: themes.darkTitle, dark: false), NSColor(srgbRed: 0.91, green: 0.12, blue: 0.13, alpha: 1)),
          "the new text color is drawn")
    themes.prepareForDisplay(dark: true)
    check(told == 1, "Settings opened again told the editors \(told) times")
    themes.colorsChanged = nil
}

print(failures == 0 ? "PASS: theme quick look" : "FAIL: \(failures) check(s)")
exit(failures == 0 ? 0 : 1)
