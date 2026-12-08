import AppKit

// The selection of a text view that is not the one in use, in a theme whose kind (light or dark) is not the window's
// (TeXShop 9dbd7c70d, 573f47992, a50d7a2ea, 84d328c35, 273c6258a, dad0bc1f5). AppKit fills it with a gray of its own,
// light in a light window: the light text of a dark theme could not be read on it. The layout managers of the views
// drawn in a theme's colors (MyLayoutManager of the source and the preamble, ThemeLayoutManager of the output view) fill
// it with the gray of a window of the theme's kind, and draw the selected text as that window draws it. Text views in
// windows that are never shown are drawn into bitmaps. Run through tests/test_inactive_selection.py.

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition {
        failures += 1
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
    }
}

_ = NSApplication.shared

func srgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
func hex(_ color: NSColor?) -> String {
    guard let c = color?.usingColorSpace(.sRGB) else { return "-" }
    return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
}
func gray(_ name: NSAppearance.Name) -> String { hex(ThemeSystemColor.resolved(.unemphasizedSelectedContentBackgroundColor, in: NSAppearance(named: name))) }
func near(_ a: String, _ b: String) -> Bool {
    guard a.count == 6, b.count == 6 else { return false }
    let x = Int(a, radix: 16)!, y = Int(b, radix: 16)!
    return [16, 8, 0].allSatisfy { abs(((x >> $0) & 0xFF) - ((y >> $0) & 0xFF)) <= 3 }
}

struct Theme { let name: String; let text: Int; let syntax: Int; let background: Int; let selection: Int }
let darkTheme = Theme(name: "dark", text: 0xDDF1EE, syntax: 0xFFB86C, background: 0x1E2326, selection: 0x245188)
let lightTheme = Theme(name: "light", text: 0x173239, syntax: 0x8A1C1C, background: 0xFAF8F0, selection: 0xB3D7FF)

/// A text view with the layout manager of the source (MyLayoutManager, layout 0) or of the output view
/// (ThemeLayoutManager, layout 1), in a theme's colors: characters 0-1 in the text color, 3-4 in a syntax color, 2 and
/// 5 spaces; then a second line that is never selected.
func makeView(_ layout: Int, _ theme: Theme, systemSelection: Bool) -> NSTextView {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
    if layout == 0 {
        view.textContainer?.replaceLayoutManager(MyLayoutManager { nil })
    } else {
        view.textContainer?.replaceLayoutManager(ThemeLayoutManager())
    }
    view.isRichText = false
    view.drawsBackground = true
    view.backgroundColor = srgb(theme.background)
    view.font = NSFont(name: "Menlo", size: 24)
    view.string = "██ ██ \n██ "
    view.textColor = srgb(theme.text)
    if layout == 1 { (view.layoutManager as? ThemeLayoutManager)?.themeText = srgb(theme.text) }
    view.layoutManager?.addTemporaryAttribute(.foregroundColor, value: srgb(theme.syntax), forCharacterRange: NSRange(location: 3, length: 2))
    ThemeSystemColor.setSelectionColor(systemSelection ? .selectedTextBackgroundColor : srgb(theme.selection), of: view)
    return view
}

/// The pixel in the middle of a character.
func pixel(_ view: NSTextView, _ bitmap: NSBitmapImageRep, _ character: Int) -> String {
    let manager = view.layoutManager!
    let box = manager.boundingRect(forGlyphRange: manager.glyphRange(forCharacterRange: NSRange(location: character, length: 1), actualCharacterRange: nil),
                                   in: view.textContainer!)
    let origin = view.textContainerOrigin
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    var p = [Int](repeating: 0, count: 4)
    bitmap.getPixel(&p, atX: Int((origin.x + box.midX) * scale), y: Int((origin.y + box.midY) * scale))
    return String(format: "%02X%02X%02X", p[0], p[1], p[2])
}

/// The pixels of a view whose selection (characters 0 to 5) is not in use: in a window that is never shown nor key, the
/// view having its keyboard (`firstResponder`) or not.
func draw(_ layout: Int, _ theme: Theme, window name: NSAppearance.Name, systemSelection: Bool, firstResponder: Bool) -> [String: String] {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: name)
    let view = makeView(layout, theme, systemSelection: systemSelection)
    let other = NSTextView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
    content.addSubview(view)
    content.addSubview(other)
    window.contentView = content
    window.makeFirstResponder(firstResponder ? view : other)
    view.selectedRange = NSRange(location: 0, length: 6)
    var bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 160, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap = bitmap.retagging(with: .sRGB)!
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return ["text": pixel(view, bitmap, 0), "ground": pixel(view, bitmap, 2), "syntax": pixel(view, bitmap, 3), "otherGround": pixel(view, bitmap, 9), "otherText": pixel(view, bitmap, 7)]
}

let lightGray = gray(.aqua), darkGray = gray(.darkAqua)
check(lightGray != darkGray, "the two grays differ: \(lightGray) \(darkGray)")
let white = hex(ThemeSystemColor.resolved(.selectedTextColor, in: NSAppearance(named: .darkAqua)))

for layout in [0, 1] {
    let label = layout == 0 ? "source" : "output"
    for system in [true, false] {
        for first in [true, false] {
            let what = "\(label) \(system ? "system" : "own") selection, \(first ? "with" : "without") the keyboard"
            // A dark theme in a light window: the dark gray.
            var p = draw(layout, darkTheme, window: .aqua, systemSelection: system, firstResponder: first)
            check(near(p["ground"]!, darkGray), "\(what): a dark theme in a light window has the dark gray: \(p)")
            check(near(p["otherGround"]!, hex(srgb(darkTheme.background))), "\(what): the ground outside the selection: \(p)")
            check(near(p["otherText"]!, hex(srgb(darkTheme.text))), "\(what): the text outside the selection: \(p)")
            // Its selected text: white under the system's selection where the view has the keyboard; else its own colors.
            let selectedText = system && first
            check(near(p["text"]!, selectedText ? white : hex(srgb(darkTheme.text))), "\(what): the selected text: \(p)")
            check(near(p["syntax"]!, selectedText ? white : hex(srgb(darkTheme.syntax))), "\(what): the selected syntax color: \(p)")
            // A light theme in a dark window: the light gray, the text its own colors.
            p = draw(layout, lightTheme, window: .darkAqua, systemSelection: system, firstResponder: first)
            if system && first {
                // The system's selected text is white in a dark window: the window's own gray reads better.
                check(near(p["ground"]!, darkGray), "\(what): a light theme in a dark window with white selected text keeps the dark gray: \(p)")
            } else {
                check(near(p["ground"]!, lightGray), "\(what): a light theme in a dark window has the light gray: \(p)")
                check(near(p["text"]!, hex(srgb(lightTheme.text))), "\(what): the selected text of a light theme: \(p)")
            }
            // A theme of the window's kind: as AppKit draws it.
            p = draw(layout, darkTheme, window: .darkAqua, systemSelection: system, firstResponder: first)
            check(near(p["ground"]!, darkGray), "\(what): a dark theme in a dark window: \(p)")
            p = draw(layout, lightTheme, window: .aqua, systemSelection: system, firstResponder: first)
            check(near(p["ground"]!, lightGray), "\(what): a light theme in a light window: \(p)")
            check(near(p["text"]!, hex(srgb(lightTheme.text))), "\(what): the text of a light theme in a light window: \(p)")
        }
    }
}

// The fill in the other gray, and any other ground as it is.
do {
    let view = makeView(0, darkTheme, systemSelection: true)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    var filled: [String] = []
    let appearance = ThemeSystemColor.fillBackground(of: view, themeText: nil, color: .unemphasizedSelectedContentBackgroundColor) { filled.append(hex($0)) }
    check(appearance?.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua && filled == [darkGray], "the fill of the other gray: \(filled)")
    filled = []
    check(ThemeSystemColor.fillBackground(of: view, themeText: nil, color: .red) { filled.append(hex($0)) } == nil && filled == [hex(.red)],
          "another ground as it is: \(filled)")
    // The kind of the theme is told by the text color the theme gave, not by the view's.
    check(ThemeSystemColor.inactiveSelectionAppearance(of: view, themeText: srgb(0x101010)) == nil, "the kind told by the theme's text color")
}

// Glyphs drawn as one are never split between the parts of a drawing, and are selected where their first character
// is; only the selections near the glyphs drawn are turned into glyphs (TeXShop 273c6258a, dad0bc1f5).
final class CountingLayoutManager: NSLayoutManager {
    var conversions = 0
    override func glyphRange(forCharacterRange charRange: NSRange, actualCharacterRange actualCharRange: NSRangePointer?) -> NSRange {
        conversions += 1
        return super.glyphRange(forCharacterRange: charRange, actualCharacterRange: actualCharRange)
    }
}
func clusterView(_ text: String, font: NSFont?) -> NSTextView {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
    view.textContainer?.replaceLayoutManager(CountingLayoutManager())
    view.isRichText = false
    if let font { view.font = font }
    view.string = text
    view.layoutManager?.ensureLayout(for: view.textContainer!)
    return view
}
let clusterTexts: [(String, NSFont?)] = [("\\office", NSFont(name: "Hoefler Text", size: 36)), ("xe\u{301}y", NSFont(name: "Menlo", size: 24)),
                                         ("あか\u{3099}い", nil), ("x\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}y", nil), ("xक्षिय", nil)]
var clustersSeen = 0
for (text, font) in clusterTexts {
    let view = clusterView(text, font: font)
    let manager = view.layoutManager!
    let count = manager.numberOfGlyphs, length = (text as NSString).length
    // The first glyph of each cluster, and the first character of a glyph.
    func cluster(_ glyph: Int) -> (range: NSRange, character: Int) {
        var range = NSRange(location: glyph, length: 1)
        let character = manager.characterRange(forGlyphRange: range, actualGlyphRange: &range).location
        return (range, character)
    }
    if (0..<count).contains(where: { cluster($0).range.length > 1 }) { clustersSeen += 1 }
    for start in 0..<length {
        for size in 1...2 where start + size <= length {
            view.selectedRanges = [NSValue(range: NSRange(location: start, length: size))]
            // The text view keeps a selection whole characters (a character with its combining mark).
            let chosen = view.selectedRange()
            var parts: [(NSRange, Bool)] = []
            ThemeSystemColor.drawBySelection(manager, view: view, glyphs: NSRange(location: 0, length: count)) { parts.append(($0, $1)) }
            // In order, all the glyphs, never inside a cluster.
            var at = 0
            for (part, selected) in parts {
                check(part.location == at && part.length > 0, "\(text) [\(start), \(size)]: parts in order: \(parts)")
                at = NSMaxRange(part)
                let c = cluster(part.location)
                check(c.range.location == part.location, "\(text) [\(start), \(size)]: a part begins a cluster: \(parts)")
                // Selected where the first character of the cluster is.
                check(selected == NSLocationInRange(c.character, chosen),
                      "\(text) [\(start), \(size)]: a part is selected where its first character is: \(parts)")
            }
            check(at == count, "\(text) [\(start), \(size)]: every glyph drawn: \(parts)")
            // Each glyph drawn by itself is selected as in the whole.
            for glyph in 0..<count {
                var one: [(NSRange, Bool)] = []
                ThemeSystemColor.drawBySelection(manager, view: view, glyphs: NSRange(location: glyph, length: 1)) { one.append(($0, $1)) }
                let whole = parts.first { NSLocationInRange(glyph, $0.0) }?.1
                check(one.count == 1 && one[0].1 == whole, "\(text) [\(start), \(size)] glyph \(glyph): \(one) as \(String(describing: whole))")
            }
        }
    }
}
check(clustersSeen >= 3, "glyphs drawn as one are in the texts: \(clustersSeen)")
// With "a" selected on each of 2000 lines, drawing a line turns at most two selections into glyphs.
do {
    let text = String(repeating: "ab\n", count: 2000)
    let view = clusterView(text, font: NSFont(name: "Menlo", size: 12))
    view.selectedRanges = (0..<2000).map { NSValue(range: NSRange(location: $0 * 3, length: 1)) }
    let manager = view.layoutManager as! CountingLayoutManager
    for line in [0, 1000, 1999] {
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: line * 3, length: 3), actualCharacterRange: nil)
        manager.conversions = 0
        var parts: [(NSRange, Bool)] = []
        ThemeSystemColor.drawBySelection(manager, view: view, glyphs: glyphs) { parts.append(($0, $1)) }
        check(manager.conversions <= 2 && parts.count == 2 && parts[0].1 && !parts[1].1, "line \(line): \(manager.conversions) conversions, \(parts)")
    }
}

// Only the selected ranges about the line are read: the ranges are looked for by halves, and not all turned into ranges
// first (TeXShop's TSThemeDrawBySelection). The reads of the ranges of the values are counted.
do {
    let text = String(repeating: "ab\n", count: 2000)
    let view = clusterView(text, font: NSFont(name: "Menlo", size: 12))
    view.selectedRanges = (0..<2000).map { NSValue(range: NSRange(location: $0 * 3, length: 1)) }
    let manager = view.layoutManager!
    var reads = 0
    let value = view.selectedRanges[0]
    let valueClass: AnyClass = object_getClass(value)!
    let selector = #selector(getter: NSValue.rangeValue)
    let method = class_getInstanceMethod(valueClass, selector)!
    typealias RangeGetter = @convention(c) (AnyObject, Selector) -> NSRange
    let original = unsafeBitCast(method_getImplementation(method), to: RangeGetter.self)
    let counting: @convention(block) (AnyObject) -> NSRange = { object in
        reads += 1
        return original(object, selector)
    }
    let previous = class_replaceMethod(valueClass, selector, imp_implementationWithBlock(counting), method_getTypeEncoding(method))
    for line in [0, 1000, 1999] {
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: line * 3, length: 3), actualCharacterRange: nil)
        let ranges = view.selectedRanges
        reads = 0
        var parts: [(NSRange, Bool)] = []
        ThemeSystemColor.drawBySelection(manager, view: view, glyphs: glyphs) { parts.append(($0, $1)) }
        check(reads <= 2 * Int(log2(Double(ranges.count)).rounded(.up)) + 4 && parts.count == 2 && parts[0].1,
              "line \(line): \(reads) ranges read of \(ranges.count), \(parts)")
    }
    if let previous { class_replaceMethod(valueClass, selector, previous, method_getTypeEncoding(method)) }
}

if failures == 0 { print("PASS: the selection of a view not in use in a theme of the other kind") }
exit(failures == 0 ? 0 : 1)
