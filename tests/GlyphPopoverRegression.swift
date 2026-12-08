import AppKit

// Builds Character Info (MyGlyphPopoverController) off screen and checks what it shows, as TeXShop 6.00's
// Tests/GlyphPopover.m does: the name (corrected names, control characters, private use and unassigned code points)
// and the table of one character from ICU; variation sequences and emoji modifiers; the code points of a character
// made of several, which open and close one by one, scroll, and stop after 64 with the number of the others; which
// texts can be copied; glyphs whole in their box, at 9 points at least, long sequences by how they begin; the numbers
// and first 64 code points of several characters with the plural forms of the language; label colors, whole text and
// the size of the popover. No window is shown. Run through tests/test_glyph_popover.py.
// Usage: glyph-popover OUTPUT-DIRECTORY LANGUAGE [--images]

var failures = 0
func check(_ condition: Bool, _ message: @autoclosure () -> String) {
    if !condition {
        print("FAIL: \(message())")
        failures += 1
    }
}

func all<T>(_ type: T.Type, in view: NSView) -> [T] {
    ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
}

func view(_ identifier: String, in root: NSView) -> NSView? {
    all(NSView.self, in: root).first { $0.identifier?.rawValue == identifier }
}

func text(_ identifier: String, in root: NSView) -> String? {
    switch view(identifier, in: root) {
    case let field as NSTextField: return field.stringValue
    case let textView as NSTextView: return textView.string
    default: return nil
    }
}

func expect(_ root: NSView, _ place: String, _ identifier: String, _ expected: String?) {
    let shown = text(identifier, in: root)
    check(shown == expected, "\(place): \(identifier) is \"\(shown ?? "(none)")\", not \"\(expected ?? "(none)")\"")
}

/// The fields whose text can be selected and copied, and those that cannot (headings; a block name that switches on a click).
func expectSelectable(_ root: NSView, _ place: String, _ identifier: String, _ selectable: Bool) {
    guard let found = view(identifier, in: root) else { return }
    let field = found as? NSTextField
    check(field?.isSelectable == selectable, "\(place): \(identifier) is \(field?.isSelectable == true ? "" : "not ")selectable")
}

/// A selectable field really gives its whole text to the field editor, as a click and Command-A would, in a window that
/// is never shown.
func expectCopies(_ root: NSView, _ place: String, _ identifier: String) {
    guard let field = view(identifier, in: root) as? NSTextField else { return }
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let superview = root.superview, frame = root.frame, autoresizing = root.autoresizingMask
    window.contentView = root
    field.selectText(nil)
    let editor = window.fieldEditor(false, for: field)
    let selected = editor.flatMap { window.firstResponder === $0 ? ($0.string as NSString).substring(with: $0.selectedRange) : nil }
    check(selected == field.stringValue, "\(place): \(identifier) cannot be selected and copied (selected \"\(selected ?? "(nothing)")\")")
    window.makeFirstResponder(nil)
    window.contentView = nil
    // The window gave the view its own size: the popover's comes back.
    root.autoresizingMask = autoresizing
    root.frame = frame
    superview?.addSubview(root)
}

func localized(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// Every label shows its whole text and stays inside the popover; the popover has the size of its contents, which
/// are inset by 15 points; every text is in a label color.
func checkLayout(_ controller: MyGlyphPopoverController, _ place: String) {
    let root = controller.view
    root.layoutSubtreeIfNeeded()
    for label in all(NSTextField.self, in: root) where !label.isHiddenOrHasHiddenAncestor {
        guard let cell = label.cell else { continue }
        // What is shown of it: a row of a list that scrolls may be out of sight.
        var frame = label.convert(label.bounds, to: root)
        if let scroll = label.enclosingScrollView {
            frame = frame.intersection(scroll.convert(scroll.bounds, to: root))
            if frame.isEmpty { continue }
        }
        check(root.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(place): “\(label.stringValue)” stays inside \(frame) \(root.bounds)")
        if cell.wraps {
            let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: .greatestFiniteMagnitude)).height
            check(label.frame.height >= needed - 1, "\(place): “\(label.stringValue)” is \(label.frame.height) high for \(needed)")
        } else {
            check(label.frame.width >= cell.cellSize.width - 1, "\(place): “\(label.stringValue)” is \(label.frame.width) wide for \(cell.cellSize.width)")
        }
        check(label.textColor == .labelColor || label.textColor == .secondaryLabelColor,
              "\(place): \(label.identifier?.rawValue ?? "?") is not in a label color")
    }
    let fitting = root.fittingSize
    check(abs(root.frame.width - ceil(fitting.width)) <= 0.5 && abs(root.frame.height - ceil(fitting.height)) <= 0.5
          && controller.preferredContentSize == root.frame.size,
          "\(place): the popover is \(root.frame.size) (preferred \(controller.preferredContentSize)), not its contents' \(fitting)")
    if let contents = root.subviews.first {
        check(contents.frame.minX >= 14.5 && contents.frame.minY >= 14.5 && contents.frame.maxX <= root.bounds.width - 14.5
              && contents.frame.maxY <= root.bounds.height - 14.5, "\(place): the contents \(contents.frame) are not inset in \(root.bounds)")
    }
}

/// Every glyph keeps a margin free of ink on all sides: nothing of it is cut off by its box. Every glyph shows
/// something: what has no ink of its own is drawn as a dotted square, and what would be too small to read is drawn
/// shorter. Drawn at 1 and 2 pixels a point, as on a screen of each kind.
func checkGlyphMargins(_ root: NSView, _ place: String) {
    for glyph in all(CharacterGlyphView.self, in: root) {
        for scale in 1...2 {
            let size = glyph.bounds.size
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * CGFloat(scale))),
                                             pixelsHigh: Int(ceil(size.height * CGFloat(scale))), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { continue }
            rep.size = size
            glyph.cacheDisplay(in: glyph.bounds, to: rep)
            let w = rep.pixelsWide, h = rep.pixelsHigh, ring = scale
            var inked = 0, inside = 0, left = w, right = -1, top = h, bottom = -1
            for y in 0..<h {
                for x in 0..<w {
                    var pixel = [Int](repeating: 0, count: 4)
                    rep.getPixel(&pixel, atX: x, y: y)
                    guard pixel[3] > 40 else { continue }
                    if x < ring || y < ring || x >= w - ring || y >= h - ring { inked += 1 } else { inside += 1 }
                    left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
                }
            }
            let at = "\(place): \(glyph.identifier?.rawValue ?? "?") at \(scale)x"
            check(inked == 0, "\(at) draws \(inked) pixels on the edge of its box \(size): it is cut off")
            check(inside >= 20 * scale && right - left + 1 >= 3 * scale && bottom - top + 1 >= 3 * scale,
                  "\(at) draws \(inside) pixels in \(max(0, right - left + 1)) x \(max(0, bottom - top + 1)): \"\(glyph.glyph.string)\" is not seen")
        }
    }
}

/// The height of the list of the code points of one character, as tall as its rows, whether it scrolls or not.
func listHeight(_ root: NSView) -> CGFloat {
    view("scalars", in: root)?.frame.height ?? 0
}

/// The list of code points keeps to 260 points and scrolls beyond them; its last row can be scrolled to.
func checkListScrolls(_ root: NSView, _ place: String) {
    guard let scroll = view("scalarsScroll", in: root) as? NSScrollView else { return }
    let list = listHeight(root)
    check(scroll.frame.height <= 260.5 && (list > 260.5) == scroll.hasVerticalScroller && scroll.frame.height + 0.5 >= min(list, 260),
          "\(place): the list of code points is \(list) high in \(scroll.frame.height), \(scroll.hasVerticalScroller ? "" : "not ")scrolling")
    guard let document = scroll.documentView, let rows = view("scalars", in: root) as? NSStackView,
          let last = rows.arrangedSubviews.last else { return }
    document.scroll(NSPoint(x: 0, y: document.bounds.height))
    let lastRect = scroll.contentView.convert(last.bounds, from: last)
    check(scroll.contentView.bounds.insetBy(dx: 0, dy: -0.5).contains(lastRect),
          "\(place): the last code point \(lastRect) cannot be scrolled to in \(scroll.contentView.bounds)")
    document.scroll(.zero)
}

/// The lines of the code points of several characters break only before a code point (or the ellipsis after them).
func checkLineBreaks(_ root: NSView, _ place: String) {
    guard let textView = view("codePoints", in: root) as? NSTextView, let layoutManager = textView.layoutManager,
          let container = textView.textContainer else { return }
    layoutManager.ensureLayout(for: container)
    var g = 0
    while g < layoutManager.numberOfGlyphs {
        var line = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: g, effectiveRange: &line)
        let chars = layoutManager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
        let lineText = (textView.string as NSString).substring(with: chars)
        check((lineText.hasPrefix("U+") || lineText.hasPrefix("\u{2026}"))
              && lineText.components(separatedBy: "(").count == lineText.components(separatedBy: ")").count,
              "\(place): a line of code points starts \"\(lineText.prefix(12))\"")
        g = NSMaxRange(line)
    }
}

/// The click that switches a block name between its translation and the name of Unicode.
func blockClick(_ field: NSTextField) -> NSClickGestureRecognizer? {
    field.gestureRecognizers.lazy.compactMap { $0 as? NSClickGestureRecognizer }.first { $0.action == NSSelectorFromString("toggleBlockName:") }
}

/// The table starts below the name, at its leading edge.
func checkTableEdge(_ root: NSView, _ place: String) {
    guard let name = view("name", in: root) else { return }
    let headings = ["codePoint", "block", "category", "version"].compactMap { view("\($0).label", in: root) }
        .map { root.convert($0.bounds, from: $0).minX }.min() ?? .greatestFiniteMagnitude
    let nameX = root.convert(name.bounds, from: name).minX
    check(abs(headings - nameX) <= 1, "\(place): the table starts at \(headings), the name at \(nameX)")
}

func render(_ controller: MyGlyphPopoverController, dark: Bool, to url: URL) {
    let root = controller.view
    root.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    root.layoutSubtreeIfNeeded()
    guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds), let appearance = root.appearance else { return }
    appearance.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1) : NSColor(srgbRed: 0.965, green: 0.965, blue: 0.97, alpha: 1)).setFill()
        root.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        root.cacheDisplay(in: root.bounds, to: rep)
    }
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let language = CommandLine.arguments[2]
let images = CommandLine.arguments.contains("--images")
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

/// Checked in light and dark appearance, and drawn when `image` is given.
func checkEverything(_ controller: MyGlyphPopoverController, _ place: String, image: String? = nil) {
    for dark in [false, true] {
        let root = controller.view
        root.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        root.layoutSubtreeIfNeeded()
        checkLayout(controller, place + (dark ? " (dark)" : ""))
        checkGlyphMargins(root, place + (dark ? " (dark)" : ""))
        if images, let image {
            render(controller, dark: dark, to: output.appendingPathComponent("\(language)-\(image)-\(dark ? "dark" : "light").png"))
        }
    }
}

func info(_ string: String) -> MyGlyphPopoverController {
    guard let controller = MyGlyphPopoverController(character: string) else {
        print("FAIL: no popover for \(string.unicodeScalars.map { String(format: "U+%04X", $0.value) })")
        exit(1)
    }
    _ = controller.view
    return controller
}

// Block names: English names of Blocks.txt from ICU, keys that spell out the Character Viewer's abbreviations, the
// names of a table of the Character Viewer's format, and the English names without a table.
check(UnicodeBlocks.name(of: 0x61) == "Basic Latin" && UnicodeBlocks.name(of: 0xE9) == "Latin-1 Supplement", "block names")
check(UnicodeBlocks.name(of: 0x1F427) == "Miscellaneous Symbols and Pictographs" && UnicodeBlocks.name(of: 0x110000) == nil, "block of an emoji, none beyond Unicode")
check(UnicodeBlocks.key("CJK Unified Ideographs Ext. J") == UnicodeBlocks.key("CJK Unified Ideographs Extension J"), "Ext. is Extension")
check(UnicodeBlocks.key("Arabic Math Alphabetic Symbols") == UnicodeBlocks.key("Arabic Mathematical Alphabetic Symbols"), "Math is Mathematical")
check(UnicodeBlocks.key("N'Ko") == "nko", "letters and digits only")
let table = output.appendingPathComponent("blocks-\(language).plist")
try? PropertyListSerialization.data(fromPropertyList: ["ja": ["Basic Latin": "基本ラテン文字", "Miscellaneous Symbols and Pictographs": "その他の記号と絵文字", "Hiragana": "ひらがな",
                                                              "CJK Unified Ideographs Ext. B": "CJK統合漢字拡張B"],
                                                       "en": [:] as [String: String]],
                                    format: .xml, options: 0).write(to: table)
check(UnicodeBlocks.translations(path: table.path, language: "ja")[UnicodeBlocks.key("Basic Latin")] == "基本ラテン文字", "a table of the Character Viewer's format")
check(UnicodeBlocks.translations(path: "/nonexistent", language: "ja").isEmpty, "a missing table")
UnicodeBlocks.tablePath = output.appendingPathComponent("missing.plist").path
UnicodeBlocks.tableLanguage = language
check(UnicodeBlocks.localizedName("Cuneiform") == "Cuneiform", "without a table the English name: \(UnicodeBlocks.localizedName("Cuneiform"))")
UnicodeBlocks.tablePath = table.path
let japanese = language == "ja"
func block(_ english: String) -> String {
    guard japanese else { return english }
    return ["Basic Latin": "基本ラテン文字", "Miscellaneous Symbols and Pictographs": "その他の記号と絵文字", "Hiragana": "ひらがな", "CJK Unified Ideographs Extension B": "CJK統合漢字拡張B"][english] ?? english
}

// One code point: the name and the whole table.
let unknown = localized("Unknown"), noBlock = localized("No Block")
let singles: [(name: String, text: String, title: String?, codePoint: String, block: String?, category: String, version: String?)] = [
    ("latin", "a", "LATIN SMALL LETTER A", "U+0061", "Basic Latin", "Lowercase Letter (Ll)", "Unicode 1.1"),
    ("kana", "\u{3046}", "HIRAGANA LETTER U", "U+3046", "Hiragana", "Other Letter (Lo)", "Unicode 1.1"),
    ("kanji", "蛙", "CJK UNIFIED IDEOGRAPH-86D9", "U+86D9", "CJK Unified Ideographs", "Other Letter (Lo)", "Unicode 1.1"),
    ("emoji", "\u{1F427}", "PENGUIN", "U+1F427 (U+D83D U+DC27)", "Miscellaneous Symbols and Pictographs", "Other Symbol (So)", "Unicode 6.0"),
    ("surrogate", "\u{20BB7}", "CJK UNIFIED IDEOGRAPH-20BB7", "U+20BB7 (U+D842 U+DFB7)", "CJK Unified Ideographs Extension B", "Other Letter (Lo)", "Unicode 3.1"),
    ("control", "\t", "HORIZONTAL TABULATION", "U+0009", "Basic Latin", "Control (Cc)", "Unicode 1.1"),
    ("space", " ", "SPACE", "U+0020", "Basic Latin", "Space Separator (Zs)", "Unicode 1.1"),
    ("private", "\u{E000}", nil, "U+E000", "Private Use Area", "Private Use (Co)", "Unicode 1.1"),
    ("unassigned", "\u{0378}", nil, "U+0378", "Greek and Coptic", "Unassigned (Cn)", nil),
    ("noblock", "\u{2FE0}", nil, "U+2FE0", nil, "Unassigned (Cn)", nil),
    ("corrected", "\u{FE18}", "PRESENTATION FORM FOR VERTICAL RIGHT WHITE LENTICULAR BRACKET", "U+FE18", "Vertical Forms", "Close Punctuation (Pe)", "Unicode 4.1"),
    ("longname", "\u{FBF9}", "ARABIC LIGATURE UIGHUR KIRGHIZ YEH WITH HAMZA ABOVE WITH ALEF MAKSURA ISOLATED FORM", "U+FBF9", "Arabic Presentation Forms-A", "Other Letter (Lo)", "Unicode 1.1"),
    ("deprecated", "\u{2329}", "LEFT-POINTING ANGLE BRACKET", "U+2329", "Miscellaneous Technical", "Open Punctuation (Ps)", "Unicode 1.1"),
]
for single in singles {
    let place = "\(language) \(single.name)"
    let controller = info(single.text)
    let root = controller.view
    expect(root, place, "name", single.title ?? unknown)
    expect(root, place, "codePoint", single.codePoint)
    expect(root, place, "block", single.block.map(block) ?? noBlock)
    expect(root, place, "category", single.category)
    expect(root, place, "version", single.version)
    expect(root, place, "codePoint.label", localized("Code Point:"))
    check(view("scalars", in: root) == nil, "\(place): lists code points for a single one")
    for key in ["name", "codePoint", "category", "version"] {
        expectSelectable(root, place, key, true)
        expectSelectable(root, place, key + ".label", false)
    }
    check((view("deprecated", in: root) != nil) == (single.name == "deprecated"), "\(place): the deprecated badge")
    let name = view("name", in: root) as? NSTextField
    check((name?.textColor == .secondaryLabelColor) == (single.title == nil), "\(place): the color of the name")
    let weight = (name?.font?.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat ?? 0
    check((weight > NSFont.Weight.semibold.rawValue - 0.01) == (single.title != nil), "\(place): the weight of the name")
    // Control characters and SPACE are drawn by their pictures, code points no font draws (unassigned ones) as a dotted
    // square, both in the secondary color.
    let glyph = view("glyph", in: root) as? CharacterGlyphView
    let pictured = single.name == "control" || single.name == "space"
    let undrawn = single.name == "unassigned" || single.name == "noblock"
    let drawn = single.name == "control" ? "␉" : single.name == "space" ? "␠" : undrawn ? "\u{2B1A}" : single.text
    let color = glyph.flatMap { $0.glyph.length > 0 ? $0.glyph.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor : nil }
    check(glyph?.glyph.string == drawn && (color == .secondaryLabelColor) == (pictured || undrawn), "\(place): the glyph is \"\(glyph?.glyph.string ?? "-")\"")
    // A long name wraps instead of widening the popover: the largest glyph box, the gap, the column and the insets.
    let widest: CGFloat = 168 + 14 + 320 + 2 * 15 + 1
    check(root.frame.width <= widest, "\(place): the popover is \(root.frame.width) wide")
    if single.name == "longname", let name { check(name.frame.height >= 2 * (name.font?.pointSize ?? 14), "\(place): the long name does not wrap") }
    let image = ["latin", "emoji", "control", "deprecated", "longname"].contains(single.name) ? "single-\(single.name)" : nil
    checkEverything(controller, place, image: image)
    checkTableEdge(root, place)
    // A click on a translated block name shows the name of Unicode, and another the translation again.
    let translated = single.block.map { block($0) != $0 } ?? false
    expectSelectable(root, place, "block", !translated)
    if let field = view("block", in: root) as? NSTextField, let englishBlock = single.block, block(englishBlock) != englishBlock {
        check(field.toolTip == englishBlock, "\(place): the tool tip names the block as Unicode does")
        if let click = blockClick(field) {
            controller.toggleBlockName(click)
            expect(root, place + " clicked", "block", englishBlock)
            checkLayout(controller, place + " with the block name of Unicode")
            controller.toggleBlockName(click)
            expect(root, place + " clicked twice", "block", block(englishBlock))
        } else {
            check(false, "\(place): the translated block name has no click")
        }
    } else {
        check((view("block", in: root) as? NSTextField).flatMap(blockClick) == nil, "\(place): an untranslated block name toggles")
    }
}

// Control characters: C0 and DELETE named after their pictures, other controls by ICU's label.
for (c, name) in [(0x00, "NULL"), (0x1B, "ESCAPE"), (0x7F, "DELETE"), (0x85, "<control-0085>"), (0x08, "BACKSPACE"), (0x9F, "<control-009F>")] {
    let place = "\(language) control U+\(String(format: "%04X", c))"
    let root = info(String(Character(Unicode.Scalar(UInt32(c))!))).view
    expect(root, place, "name", name)
    expect(root, place, "category", "Control (Cc)")
}

// One character of several code points. A variation sequence or an emoji modifier keeps the table of its base,
// with what the second code point does; others list their code points.
func consisting(_ n: Int) -> String {
    String(format: localized("A character consisting of %1$@ code points"), SelectionCounting.formattedNumber(n), Int32(n))
}
let multiples: [(name: String, text: String, title: String, codePoint: String?, rows: [String])] = [
    ("variation", "葛\u{E0100}", "CJK UNIFIED IDEOGRAPH-845B (\(localized("Variant")))", "U+845B",
     ["U+845B|CJK UNIFIED IDEOGRAPH-845B", "U+E0100|(U+DB40 U+DD00)|VARIATION SELECTOR-17"]),
    ("emojistyle", "\u{263A}\u{FE0F}", "WHITE SMILING FACE (\(localized("Emoji Style")))", "U+263A", ["U+263A|WHITE SMILING FACE", "U+FE0F|VARIATION SELECTOR-16"]),
    ("textstyle", "\u{270C}\u{FE0E}", "VICTORY HAND (\(localized("Text Style")))", "U+270C", ["U+270C|VICTORY HAND", "U+FE0E|VARIATION SELECTOR-15"]),
    ("skintone", "\u{1F44D}\u{1F3FD}", "THUMBS UP SIGN (\(String(format: localized("Fitzpatrick Type %@"), "4")))", "U+1F44D (U+D83D U+DC4D)",
     ["U+1F44D|(U+D83D U+DC4D)|THUMBS UP SIGN", "U+1F3FD|(U+D83C U+DFFD)|EMOJI MODIFIER FITZPATRICK TYPE-4"]),
    ("combining", "e\u{0301}", consisting(2), nil, ["U+0065|LATIN SMALL LETTER E", "U+0301|COMBINING ACUTE ACCENT"]),
    // The same skin tone after a letter, which takes none: a character of two code points, not a letter with a tone.
    ("toneafterletter", "A\u{1F3FD}", consisting(2), nil, ["U+0041|LATIN CAPITAL LETTER A", "U+1F3FD|(U+D83C U+DFFD)|EMOJI MODIFIER FITZPATRICK TYPE-4"]),
    ("zwj", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", consisting(5), nil,
     ["U+1F468|(U+D83D U+DC68)|MAN", "U+200D|ZERO WIDTH JOINER", "U+1F469|(U+D83D U+DC69)|WOMAN", "U+200D|ZERO WIDTH JOINER",
      "U+1F467|(U+D83D U+DC67)|GIRL"]),
    ("family", "\u{1F9D1}\u{200D}\u{1F9D1}\u{200D}\u{1F9D2}\u{200D}\u{1F9D2}", consisting(7), nil,
     ["U+1F9D1|(U+D83E U+DDD1)|ADULT", "U+200D|ZERO WIDTH JOINER", "U+1F9D1|(U+D83E U+DDD1)|ADULT", "U+200D|ZERO WIDTH JOINER",
      "U+1F9D2|(U+D83E U+DDD2)|CHILD", "U+200D|ZERO WIDTH JOINER", "U+1F9D2|(U+D83E U+DDD2)|CHILD"]),
    ("flag", "\u{1F1EF}\u{1F1F5}", consisting(2), nil,
     ["U+1F1EF|(U+D83C U+DDEF)|REGIONAL INDICATOR SYMBOL LETTER J", "U+1F1F5|(U+D83C U+DDF5)|REGIONAL INDICATOR SYMBOL LETTER P"]),
    ("crlf", "\r\n", consisting(2), nil, ["U+000D|CARRIAGE RETURN", "U+000A|LINE FEED"]),
]
for multiple in multiples {
    let place = "\(language) \(multiple.name)"
    let controller = info(multiple.text)
    let root = controller.view
    expect(root, place, "name", multiple.title)
    // A character of several code points says so in a gray label, not as a name; a named one stands alone.
    if let name = view("name", in: root) {
        check((name.superview?.identifier?.rawValue == "name.tag") == (multiple.codePoint == nil), "\(place): the name is in the gray label wrongly")
    }
    expect(root, place, "codePoint", multiple.codePoint)
    check(multiple.codePoint != nil || view("block", in: root) == nil, "\(place): a table for a character of several code points")
    for (r, row) in multiple.rows.enumerated() {
        let parts = row.components(separatedBy: "|")
        expect(root, place, "scalar.\(r).codePoint", parts[0])
        expect(root, place, "scalar.\(r).surrogates", parts.count == 3 ? parts[1] : nil)
        expect(root, place, "scalar.\(r).name", parts.last)
        for key in ["name", "codePoint", "surrogates"] { expectSelectable(root, place, "scalar.\(r).\(key)", true) }
        if r == 1 && parts.count == 3 { expectCopies(root, place, "scalar.\(r).surrogates") }
        check(view("scalar.\(r).detail", in: root) == nil, "\(place): code point \(r) is open before it is clicked")
    }
    check(view("scalar.\(multiple.rows.count).codePoint", in: root) == nil, "\(place): lists too many code points")
    checkEverything(controller, place, image: ["variation", "combining", "family"].contains(multiple.name) ? "single-\(multiple.name)" : nil)
    if multiple.codePoint != nil { checkTableEdge(root, place) }
    // Opened, each code point shows its glyph, block and category, and the list grows to show them (the popover too, up
    // to the height from which the list scrolls); each closes by itself.
    let closedHeight = root.frame.height, closedList = listHeight(root)
    func disclosure(_ r: Int) -> NSButton? { view("scalar.\(r).disclosure", in: root) as? NSButton }
    for r in multiple.rows.indices {
        disclosure(r)?.state = .on
        if let button = disclosure(r) { controller.toggleCodePoint(button) }
    }
    check(listHeight(root) >= closedList + 20 * CGFloat(multiple.rows.count) && root.frame.height >= closedHeight + 20,
          "\(place): the popover does not grow when the code points are opened")
    checkListScrolls(root, place)
    check(view("scalar.0.category", in: root) != nil && view("scalar.0.version", in: root) == nil, "\(place): an opened code point shows its category, not its version")
    checkEverything(controller, place + " opened")
    // A block name switched to the name of Unicode stays switched when its code point is closed and opened again, and
    // the tooltip always tells the other name.
    func rowClick() -> (NSTextField, NSClickGestureRecognizer)? {
        guard let field = view("scalar.0.block", in: root) as? NSTextField, let click = blockClick(field) else { return nil }
        return (field, click)
    }
    if let (field, click) = rowClick() {
        let translated = field.stringValue, unicode = field.toolTip ?? ""
        check(!unicode.isEmpty && unicode != translated, "\(place): the tooltip of a translated block name is not the other name")
        controller.toggleBlockName(click)
        check(field.stringValue == unicode && field.toolTip == translated,
              "\(place): a clicked block name is \"\(field.stringValue)\" with the tooltip \"\(field.toolTip ?? "")\"")
        for state in [NSControl.StateValue.off, .on] {
            disclosure(0)?.state = state
            if let button = disclosure(0) { controller.toggleCodePoint(button) }
        }
        if let (field, click) = rowClick() {
            check(field.stringValue == unicode && field.toolTip == translated,
                  "\(place): after closing and opening the code point the block name is \"\(field.stringValue)\" with the tooltip \"\(field.toolTip ?? "")\"")
            controller.toggleBlockName(click)
            check(field.stringValue == translated && field.toolTip == unicode, "\(place): a block name clicked twice is not translated again")
        } else {
            check(false, "\(place): the reopened code point has no block name to click")
        }
    } else {
        check(!(japanese && ["combining", "crlf", "toneafterletter"].contains(multiple.name)), "\(place): the block name of an opened code point does not switch")
    }
    let openList = listHeight(root)
    let closed = multiple.rows.count > 3 ? 3 : multiple.rows.count - 1
    disclosure(closed)?.state = .off
    if let button = disclosure(closed) { controller.toggleCodePoint(button) }
    for r in multiple.rows.indices {
        let open = r != closed
        check((view("scalar.\(r).detail", in: root) != nil) == open && (disclosure(r)?.state == .on) == open,
              "\(place): code point \(r) is \(open ? "closed" : "open") after closing only code point \(closed)")
    }
    check(listHeight(root) < openList - 10 && listHeight(root) > closedList + 10,
          "\(place): with one code point closed the list is \(listHeight(root)) high (closed \(closedList), open \(openList))")
    checkEverything(controller, place + " one closed", image: multiple.name == "combining" || multiple.name == "family" ? "single-\(multiple.name)-mixed" : nil)
    for r in multiple.rows.indices {
        disclosure(r)?.state = .off
        if let button = disclosure(r) { controller.toggleCodePoint(button) }
    }
    check(abs(root.frame.height - closedHeight) <= 0.5, "\(place): the popover does not shrink when the code points are closed")
}

// Glyphs of every shape stay whole in their box (checkGlyphMargins), also opened: stacked combining marks above and
// below, a Tibetan stack, a wide ligature, a sign whose ink goes past its advance, a tall cuneiform sign, spaces and a
// joiner, and sequences too long to be drawn readably whole.
func repeated(_ first: String, _ unit: String, _ count: Int) -> String { first + String(repeating: unit, count: count) }
let signs = String(repeating: "\u{093E}", count: 40)
let shapes: [(name: String, text: String)] = [
    ("stacked", "a\u{301}\u{302}\u{303}\u{304}\u{306}\u{307}\u{308}\u{30A}\u{316}\u{317}\u{318}\u{319}\u{31C}\u{31D}"),
    ("tibetan", "\u{F67}\u{F90}\u{FB5}\u{FA8}\u{FB3}\u{FBA}\u{FBC}\u{FBB}\u{F82}"), ("wide", "\u{FDFA}"), ("overhang", "\u{A9C5}"),
    ("cuneiform", "\u{12031}"), ("emspace", "\u{2003}"), ("zwj", "\u{200D}"), ("mark", "\u{0301}"),
    ("cats", repeated("\u{1F431}", "\u{200D}\u{1F431}", 199)), ("cats400", repeated("\u{1F431}", "\u{200D}\u{1F431}", 399)),
    ("cats800", repeated("\u{1F431}", "\u{200D}\u{1F431}", 799)),
    // Copyright and 11 hearts fit the box at 9 points (151 points wide) and are drawn whole, 12 cats do not (156 points wide).
    ("hearts", repeated("\u{00A9}", "\u{200D}\u{2764}", 11)), ("cats12", repeated("\u{1F431}", "\u{200D}\u{1F431}", 11)),
    // A thumb with 800 or 100 skin tones before the first joiner: too long a beginning, a shorter one is shown.
    ("tones800", repeated("\u{1F44D}", "\u{1F3FD}", 800) + "\u{200D}\u{1F431}"),
    ("tones100", repeated("\u{1F44D}", "\u{1F3FD}", 100) + "\u{200D}\u{1F431}"),
    // 40 vowel signs AA of Devanagari, which begin with a mark: the first of them stays, after a dotted circle.
    ("signs", signs),
    // A first code point with what says how it is drawn, before 40 vowel signs: it is kept whole.
    ("keycap", "1\u{FE0F}\u{20E3}" + signs), ("emojiheart", "\u{2764}\u{FE0F}" + signs), ("kudzu", "\u{845B}\u{E0100}" + signs),
    ("womantone", "\u{1F469}\u{1F3FD}" + signs),
    ("england", "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}" + signs),
    // A joiner, SPACE and the symbol for space typed as such, before 40 vowel signs: drawn as each would be by itself, a
    // dotted square and the symbol for space in the secondary color, the symbol typed in the color of text.
    ("zwjsigns", "\u{200D}" + signs), ("spacesigns", " " + signs), ("symbolsigns", "\u{2420}" + signs),
    // A woman with a skin tone before the first joiner: she keeps it.
    ("toned", repeated("\u{1F469}\u{1F3FD}", "\u{200D}\u{1F431}", 16)),
    // The same with a circle and slash over her: all that comes before the first joiner is kept, which only a literal
    // search finds.
    ("prohibited", repeated("\u{1F469}\u{1F3FD}\u{20E0}", "\u{200D}\u{1F431}", 16)),
    ("marks", repeated("a", "\u{0301}", 59)),
]
let beginnings: [String: String] = [
    "toned": "\u{1F469}\u{1F3FD}\u{2026}", "prohibited": "\u{1F469}\u{1F3FD}\u{20E0}\u{2026}", "signs": "\u{25CC}\u{093E}\u{2026}",
    "keycap": "1\u{FE0F}\u{20E3}\u{2026}", "emojiheart": "\u{2764}\u{FE0F}\u{2026}", "kudzu": "\u{845B}\u{E0100}\u{2026}",
    "womantone": "\u{1F469}\u{1F3FD}\u{2026}", "england": "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}\u{2026}",
    "zwjsigns": "\u{2B1A}\u{2026}", "spacesigns": "\u{2420}\u{2026}", "symbolsigns": "\u{2420}\u{2026}",
    "cats": "\u{1F431}\u{2026}", "cats400": "\u{1F431}\u{2026}", "cats800": "\u{1F431}\u{2026}",
]
let colors: [String: NSColor] = ["zwjsigns": .secondaryLabelColor, "spacesigns": .secondaryLabelColor, "symbolsigns": .labelColor]
for shape in shapes {
    let place = "\(language) shape \(shape.name)"
    let controller = info(shape.text)
    let root = controller.view
    guard let glyph = view("glyph", in: root) as? CharacterGlyphView else { check(false, "\(place): no glyph"); continue }
    let drawn = glyph.glyph.string
    let shown = "\"\(drawn.prefix(8))\" (\(drawn.unicodeScalars.prefix(16).map { String(format: "U+%04X", $0.value) }.joined(separator: " ")))"
    // What has no ink of its own (a joiner, a space other than SPACE) is drawn as a dotted square.
    check(["emspace", "zwj"].contains(shape.name) == (drawn == "\u{2B1A}"), "\(place): the glyph is \(shown)")
    if shape.name == "mark" { check(drawn == "◌\u{0301}", "\(place): a lone mark is drawn on a dotted circle") }
    // A sequence too long to be drawn readably whole shows how it begins, with an ellipsis.
    if shape.name.hasPrefix("tones") {
        check(drawn.hasPrefix("\u{1F44D}") && drawn.hasSuffix("\u{2026}") && (drawn as NSString).length < 12, "\(place): the glyph is \(shown)")
    } else if let beginning = beginnings[shape.name] {
        check(drawn == beginning, "\(place): the glyph is \(shown)")
    } else {
        check(drawn.hasSuffix("\u{2026}") == (shape.name == "cats12"), "\(place): the glyph is \(shown)")
    }
    if let expected = colors[shape.name] {
        let color = glyph.glyph.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        check(color == expected, "\(place): the glyph is drawn in \(color.map { "\($0)" } ?? "-")")
    }
    // Nothing is drawn under the readable size (9 points), and a glyph larger than the largest box (168 points) is drawn
    // smaller in it.
    let pointSize = (glyph.glyph.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
    check(pointSize >= 9 - 0.001, "\(place): the glyph is drawn at \(pointSize) points")
    check(glyph.frame.width <= 168 && glyph.frame.height <= 168, "\(place): the glyph box is \(glyph.frame.size)")
    checkEverything(controller, place, image: ["stacked", "wide", "cats", "signs", "toned"].contains(shape.name) ? "shape-\(shape.name)" : nil)
    // Opened, when the list is short enough to check one by one.
    var r = 0
    while r < 20, let disclosure = view("scalar.\(r).disclosure", in: root) as? NSButton {
        disclosure.state = .on
        controller.toggleCodePoint(disclosure)
        r += 1
    }
    if r > 0 && view("scalar.20.disclosure", in: root) == nil { checkEverything(controller, place + " opened") }
}

// A glyph too large for the largest box even at the readable size (9 points) is drawn at that size, cut off by its box,
// and the box keeps within the largest also where the size, rounded up, would come out larger: boxes from 15 to 18
// points, by quarters, as small as that only to reach those glyphs. Nothing is drawn outside the box, which is checked
// in a larger view around it.
if language == "en" {
    let tooLarge = ["W", "\u{1F431}", "\u{FDFA}", "\u{12031}", "\u{A9C5}", repeated("\u{1F431}", "\u{200D}\u{1F431}", 799)]
    for maximum in stride(from: CGFloat(15), through: 18, by: 0.25) {
        for text in tooLarge {
            let box = CharacterGlyphView(character: text as NSString, pointSize: 54, minimumBox: 10, maximumBox: maximum)
            let size = box.intrinsicContentSize
            let pointSize = (box.glyph.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
            let what = "\(language): the box of \(String(format: "U+%04X", text.unicodeScalars.first!.value)) where at most \(maximum) points"
            check(size.width <= maximum && size.height <= maximum, "\(what) is \(size)")
            check(pointSize >= 9 - 0.001, "\(what) has its glyph at \(pointSize) points")
            let around = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
            box.translatesAutoresizingMaskIntoConstraints = true
            box.frame = NSRect(x: 20, y: 20, width: size.width, height: size.height)
            around.addSubview(box)
            guard let rep = around.bitmapImageRepForCachingDisplay(in: around.bounds) else { continue }
            around.cacheDisplay(in: around.bounds, to: rep)
            let ratio = CGFloat(rep.pixelsWide) / around.bounds.width
            var outside = 0
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    var pixel = [Int](repeating: 0, count: 4)
                    rep.getPixel(&pixel, atX: x, y: y)
                    // The bitmap starts at the top; the frame at the bottom.
                    let point = NSPoint(x: (CGFloat(x) + 0.5) / ratio, y: around.bounds.height - (CGFloat(y) + 0.5) / ratio)
                    if pixel[3] > 40 && !box.frame.insetBy(dx: -1, dy: -1).contains(point) { outside += 1 }
                }
            }
            check(outside == 0, "\(what) draws \(outside) pixels outside it")
        }
    }
}

// A long combining sequence is one character: its number of code points is written with the grouping of the locale.
let longCombining = info("a" + String(repeating: "\u{0301}", count: 1233))
expect(longCombining.view, "\(language) long combining sequence", "name", consisting(1234))
// A long character keeps the popover to the screen, closed and opened: its list scrolls to its last row.
let sixty = info("a" + String(repeating: "\u{0301}", count: 59))
for opened in [false, true] {
    let root = sixty.view
    if opened {
        for r in 0..<60 {
            guard let disclosure = view("scalar.\(r).disclosure", in: root) as? NSButton else { continue }
            disclosure.state = .on
            sixty.toggleCodePoint(disclosure)
        }
    }
    let place = "\(language) a with 59 accents\(opened ? " opened" : "")"
    check(root.frame.height <= 500, "\(place): the popover is \(root.frame.height) high")
    check((view("scalarsScroll", in: root) as? NSScrollView)?.hasVerticalScroller == true, "\(place): the code points do not scroll")
    checkListScrolls(root, place)
    checkLayout(sixty, place)
}
// Its list stops after 64 code points with the number of the others, which can be copied; at 65 code points that is 1,
// at 64 there is no such row.
func more(_ n: Int) -> String {
    String(format: localized("… and %1$@ more code points"), SelectionCounting.formattedNumber(n), Int32(n))
}
check(view("scalar.63.codePoint", in: longCombining.view) != nil && view("scalar.64.codePoint", in: longCombining.view) == nil,
      "\(language): the long combining sequence does not list 64 code points")
expect(longCombining.view, "\(language) long combining sequence", "scalars.more", more(1234 - 64))
expectSelectable(longCombining.view, "\(language) long combining sequence", "scalars.more", true)
check(more(1234 - 64) == (japanese ? "…ほか\(SelectionCounting.formattedNumber(1170))個の符号位置"
                                   : "… and \(SelectionCounting.formattedNumber(1170)) more code points")
      && more(1) == (japanese ? "…ほか1個の符号位置" : "… and 1 more code point"), "the row of more code points: \(more(1170)), \(more(1))")
for count in [64, 65] {
    let limit = info("a" + String(repeating: "\u{0301}", count: count - 1))
    expect(limit.view, "\(language) a character of \(count) code points", "scalars.more", count == 65 ? more(1) : nil)
}

// Several characters: the numbers of SelectionCounting with the plural forms of the language, and the code points.
func countsLine(_ c: Int, _ w: Int, _ l: Int) -> String {
    countsText(MyGlyphPopoverController.Counts(characters: c, words: w, lines: l))
}
let plurals = japanese ? ["1文字，1単語，1行", "2文字，1単語，3行", "2個の符号位置からなる文字"]
                       : ["1 character, 1 word, 1 line", "2 characters, 1 word, 3 lines", "A character consisting of 2 code points"]
check([countsLine(1, 1, 1), countsLine(2, 1, 3), consistingText(2)] == plurals,
      "the plural forms: \([countsLine(1, 1, 1), countsLine(2, 1, 3), consistingText(2)])")
check(countsLine(1234, 0, 1).hasPrefix(SelectionCounting.formattedNumber(1234)), "the numbers are grouped: \(countsLine(1234, 0, 1))")
let mixed = "Hi \u{1F427} there\r\nsecond e\u{0301} line" as NSString
check(SelectionCounting.characters(mixed, NSRange(location: 0, length: mixed.length)) == 24, "characters: CR LF and e+accent count once")
check(SelectionCounting.words(mixed, NSRange(location: 0, length: mixed.length)) == 6, "words: an emoji is a word")
check(SelectionCounting.selectedLines(mixed, [NSRange(location: 0, length: mixed.length)]) == 2, "lines")

// The lines of the selection are numbered from its first character (TeXShop 5bbf37cc4). They are those of the lines
// numbered from the start of the text, for random texts of line ends and letters and random, overlapping ranges.
/// The line (from 1) of a location, read from the start of the text: CR LF ends one line, a location between them is
/// on the line of the CR.
func wholeTextLine(_ text: NSString, _ location: Int) -> Int {
    var line = 1, index = 0
    while index < location {
        let c = text.character(at: index)
        if c == 0x0D, index + 1 < text.length, text.character(at: index + 1) == 0x0A {
            if index + 1 < location { line += 1 }
            index += 2
            continue
        }
        if [0x0A, 0x0D, 0x85, 0x2028, 0x2029].contains(c) { line += 1 }
        index += 1
    }
    return line
}
func wholeTextLines(_ text: NSString, _ ranges: [NSRange]) -> Int {
    var lines = IndexSet()
    for range in ranges where range.length > 0 && range.location < text.length {
        lines.insert(integersIn: wholeTextLine(text, range.location)...wholeTextLine(text, min(NSMaxRange(range), text.length) - 1))
    }
    return lines.count
}
var generator = SystemRandomNumberGenerator()
let pieces = ["a", "\r", "\n", "\r\n", "\u{2028}", "\u{85}", "e\u{301}", "\u{1F431}", " "]
for _ in 0..<3000 {
    let text = (0...Int.random(in: 0..<14, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined() as NSString
    let ranges = (0...Int.random(in: 0..<3, using: &generator)).map { _ -> NSRange in
        let location = Int.random(in: 0...text.length, using: &generator)
        return NSRange(location: location, length: Int.random(in: 0...(text.length - location), using: &generator))
    }
    let nearby = SelectionCounting.selectedLines(text, ranges), whole = wholeTextLines(text, ranges)
    if nearby != whole {
        let escaped = (text as String).unicodeScalars.map { $0.value < 0x80 && $0.value >= 0x20 ? String($0) : String(format: "\\u{%X}", $0.value) }.joined()
        check(false, "the lines of \(ranges) in \"\(escaped)\" are \(nearby), not \(whole)")
        break
    }
}
// Only the text from the first range to the end of the last is read: one character at the end of a long text of many
// lines, and two ranges near its end, read nothing before the character before the first range.
final class ReadTrackingString: NSString {
    private var units: [unichar] = []
    private(set) var lowestRead = Int.max
    override init() { super.init() }
    required init?(coder: NSCoder) { nil }
    required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType) { nil }
    static func tracking(_ string: String) -> ReadTrackingString {
        let tracked = ReadTrackingString()
        tracked.units = Array(string.utf16)
        return tracked
    }
    override var length: Int { units.count }
    override func character(at index: Int) -> unichar {
        lowestRead = min(lowestRead, index)
        return units[index]
    }
    override func getCharacters(_ buffer: UnsafeMutablePointer<unichar>, range: NSRange) {
        lowestRead = min(lowestRead, range.location)
        for offset in 0..<range.length { buffer[offset] = units[range.location + offset] }
    }
}
let manyLines = String(repeating: "line\r\n", count: 50000) + "end\u{2028}x"
for (name, ranges) in [("one character at the end", [NSRange(location: (manyLines as NSString).length - 1, length: 1)]),
                       ("two ranges near the end", [NSRange(location: (manyLines as NSString).length - 1, length: 1),
                                                    NSRange(location: (manyLines as NSString).length - 20, length: 3)])] {
    let tracked = ReadTrackingString.tracking(manyLines)
    let lines = SelectionCounting.selectedLines(tracked, ranges)
    let first = ranges.map(\.location).min()!
    check(lines == wholeTextLines(manyLines as NSString, ranges), "\(name): \(lines) lines")
    check(tracked.lowestRead >= first - 1, "\(name): the lines read the text from \(tracked.lowestRead), before \(first - 1)")
}
let ranges = [NSRange(location: 0, length: 2), NSRange(location: 13, length: 6)]
if let several = MyGlyphPopoverController(text: mixed as String, ranges: ranges) {
    let root = several.view
    check(several.counts == .init(characters: 8, words: 2, lines: 2), "several ranges: \(several.counts)")
    expect(root, "\(language) several ranges", "counts", countsLine(8, 2, 2))
    expect(root, "\(language) several ranges", "codePoints", "U+0048  U+0069  U+0073  U+0065  U+0063  U+006F  U+006E  U+0064")
    checkEverything(several, "\(language) several ranges")
} else {
    check(false, "no popover for several ranges")
}
let severalCases: [(name: String, text: String, counts: String, codePoints: String)] = [
    ("kana", "\u{3046}\u{3046}\u{3046}", countsLine(3, 1, 1), "U+3046  U+3046  U+3046"),
    ("mixed", "TeX \u{1F427}\n葛\u{E0100}", countsLine(7, 3, 2), "U+0054  U+0065  U+0058  U+0020  U+1F427 (U+D83D U+DC27)  U+000A  U+845B  U+E0100 (U+DB40 U+DD00)"),
    ("crlf", "a\r\nb", countsLine(3, 2, 2), "U+0061  U+000D  U+000A  U+0062"),
]
for item in severalCases {
    let controller = info(item.text)
    expect(controller.view, "\(language) several \(item.name)", "counts", item.counts)
    expect(controller.view, "\(language) several \(item.name)", "codePoints", item.codePoints)
    checkLineBreaks(controller.view, "\(language) several \(item.name)")
    checkEverything(controller, "\(language) several \(item.name)", image: item.name == "mixed" ? "several-mixed" : nil)
}
// Several characters list their first 64 code points, then an ellipsis when there are more: at 64 and 65 code points,
// with characters outside the BMP, over separate ranges, and in a long selection.
func listOf(_ item: String, _ count: Int, _ more: Bool) -> String {
    (Array(repeating: item, count: count) + (more ? ["\u{2026}"] : [])).joined(separator: "  ")
}
let cuneiform = "\u{12345}", cuneiformItem = "U+12345 (U+D808 U+DF45)"
for (name, text, item, more) in [("64 letters", String(repeating: "b", count: 64), "U+0062", false),
                                 ("65 letters", String(repeating: "b", count: 65), "U+0062", true),
                                 ("64 supplementary", String(repeating: cuneiform, count: 64), cuneiformItem, false),
                                 ("65 supplementary", String(repeating: cuneiform, count: 65), cuneiformItem, true),
                                 ("200000 letters", String(repeating: "\u{3044}", count: 200000), "U+3044", true)] {
    let place = "\(language) \(name)"
    let controller = info(text)
    expect(controller.view, place, "codePoints", listOf(item, 64, more))
    let scroll = view("codePointsScroll", in: controller.view) as? NSScrollView
    check((scroll?.frame.height ?? 0) <= 220.5, "\(place): the code points are \(scroll?.frame.height ?? 0) high")
    // 64 code points outside the BMP take more lines than the list's height: it scrolls.
    if item == cuneiformItem { check(scroll?.hasVerticalScroller == true, "\(place): the code points do not scroll") }
    checkLineBreaks(controller.view, place)
    checkLayout(controller, place)
}
// Separate ranges: 40 + 25 code points list 64 and an ellipsis, in the order of the ranges; 40 + 24 list all.
let apart = String(repeating: "c", count: 40) + "\n" + String(repeating: "x", count: 10) + "\n" + String(repeating: cuneiform, count: 25)
let apartLength = (apart as NSString).length
for (count, more) in [(25, true), (24, false)] {
    let second = NSRange(location: apartLength - 2 * 25, length: 2 * count)
    let controller = MyGlyphPopoverController(text: apart, ranges: [NSRange(location: 0, length: 40), second])
    expect(controller?.view ?? NSView(), "\(language) 40 + \(count) apart", "codePoints",
           listOf("U+0063", 40, false) + "  " + listOf(cuneiformItem, 24, more))
}
// A long list scrolls, and its lines break only before a code point.
let long = info(String(repeating: "\u{1F427}\u{12345}", count: 32))
if let scroll = view("codePointsScroll", in: long.view) as? NSScrollView {
    check(scroll.hasVerticalScroller && scroll.frame.height <= 220.5, "a long list scrolls (\(scroll.frame.height))")
    checkLineBreaks(long.view, "\(language) long list")
    checkLayout(long, "\(language) long list")
} else {
    check(false, "the long list has no scroll view")
}
// A lone surrogate is shown as its code point, without a crash.
let lone = NSString(characters: [0xD800, 0x61], length: 2) as String
for range in [NSRange(location: 0, length: 1), NSRange(location: 0, length: 2)] {
    let controller = MyGlyphPopoverController(text: lone, ranges: [range])
    check(controller != nil && controller!.view.frame.width > 0, "a lone surrogate in \(range)")
    if range.length == 1, let controller { expect(controller.view, "lone surrogate", "codePoint", "U+D800") }
}
check(MyGlyphPopoverController(text: "abc", ranges: [NSRange(location: 1, length: 0)]) == nil, "no character, no popover")
check(MyGlyphPopoverController(text: "abc", ranges: [NSRange(location: 5, length: 2)]) == nil, "a range outside the text")
check(MyGlyphPopoverController(character: "") == nil, "an empty string makes no popover")

try? FileManager.default.removeItem(at: table)
if failures > 0 {
    print("FAIL: \(failures) Character Info checks (\(language))")
    exit(1)
}
print("PASS: Character Info checks (\(language))")
