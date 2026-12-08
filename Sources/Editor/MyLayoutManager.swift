import Cocoa

/// Control characters other than tab, line feed and carriage return take no space and would be invisible;
/// they are drawn as U+FFFD whether or not invisible characters are shown (TeXShop's TSInvisibleCharacters).
enum InvisibleCharacters {
    static let controlCharacterMarker = "\u{FFFD}"

    static func isShownControlCharacter(_ character: unichar) -> Bool {
        character <= 0x08 || (character >= 0x0B && character <= 0x1F && character != 0x0D)
    }
}

/// The marks a layout manager draws for invisible characters: the marker of each kind, nil for a kind not shown, and
/// the color of the marks.
struct InvisibleMarkers {
    var tab: String?
    var newLine: String?
    var fullwidthSpace: String?
    var space: String?
    var color: NSColor
}

/// A layout manager of a view drawn in a theme's colors: the selection of the view, when it is not the view in use, is
/// drawn as a window of the theme's kind draws it, in its gray and with its selected text color (TeXShop 6.00's
/// TSThemeFillBackground): a dark theme in Light Mode or a light theme in Dark Mode can then be read there. The source,
/// the preamble, the sample of a theme in Settings (MyLayoutManager) and the output view have it.
class ThemeLayoutManager: NSLayoutManager {
    /// The text color the theme gave the view, which tells the kind of the theme; nil: the view's text color.
    var themeText: NSColor?
    /// In the drawing under way: the appearance as which the selection of the view, not in use, is drawn, or nil; and the
    /// color the selected glyphs drawn now are given there, or nil.
    private var inactiveSelectionAppearance: NSAppearance?
    private var inactiveSelectionTextColor: NSColor?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        inactiveSelectionAppearance = nil
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor) {
        let appearance = ThemeSystemColor.fillBackground(of: firstTextView, themeText: themeText, color: color) { ground in
            super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: ground)
        }
        if let appearance { inactiveSelectionAppearance = appearance }
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        let view = firstTextView
        guard let selectedText = ThemeSystemColor.inactiveSelectedTextColor(of: view, appearance: inactiveSelectionAppearance) else {
            drawGlyphsAndMarks(forGlyphRange: glyphsToShow, at: origin)
            return
        }
        ThemeSystemColor.drawBySelection(self, view: view, glyphs: glyphsToShow) { part, selected in
            inactiveSelectionTextColor = selected ? selectedText : nil
            drawGlyphsAndMarks(forGlyphRange: part, at: origin)
        }
        inactiveSelectionTextColor = nil
    }

    /// Draws the glyphs, and what a subclass draws with them.
    func drawGlyphsAndMarks(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
    }

    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int, font: NSFont,
                               textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any] = [:], in context: CGContext) {
        if let color = inactiveSelectionTextColor { context.setFillColor(color.cgColor) }
        super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
    }
}

class MyLayoutManager: ThemeLayoutManager {
    /// The marks to draw, asked for once per drawing pass: those of the source, or the tab's alone in the sample of a
    /// theme in Settings. Nil draws no marks, those of control characters included.
    private let markers: () -> InvisibleMarkers?

    required init?(coder: NSCoder) {
        markers = { nil }
        super.init(coder: coder)
        self.typesetter = MyATSTypesetter()
    }

    init(markers: @escaping () -> InvisibleMarkers?) {
        self.markers = markers
        super.init()
        self.typesetter = MyATSTypesetter()
    }

    private struct MarkerKey: Hashable {
        let marker: String
        let font: NSFont
    }

    private struct LineKey: Hashable {
        let font: NSFont
        let style: NSParagraphStyle
    }

    private struct DrawingCache {
        var markers: [MarkerKey: NSTextStorage] = [:]
        var depths: [LineKey: CGFloat] = [:]
    }

    /// How far the bottom of a line in the font and paragraph style at characterIndex is below its baseline. An empty
    /// line has its baseline this far above its bottom, but TextKit puts its line break at the bottom of the line.
    private func depthBelowBaselineOfEmptyLine(atCharacterIndex characterIndex: Int, cache: inout DrawingCache) -> CGFloat {
        guard let textStorage else { return 0 }
        let font = textStorage.attribute(.font, at: characterIndex, effectiveRange: nil) as? NSFont
            ?? NSFont.userFixedPitchFont(ofSize: 12) ?? NSFont.systemFont(ofSize: 12)
        let style = textStorage.attribute(.paragraphStyle, at: characterIndex, effectiveRange: nil) as? NSParagraphStyle
            ?? NSParagraphStyle.default
        let key = LineKey(font: font, style: style)
        if let depth = cache.depths[key] { return depth }
        // A space is in every font, so the line keeps the height of an empty line in this font. It is measured from
        // the bottom, which the space before a paragraph does not move.
        let storage = NSTextStorage(string: " \n", attributes: [.font: font, .paragraphStyle: style])
        let layout = NSLayoutManager()
        layout.usesFontLeading = usesFontLeading
        layout.typesetterBehavior = typesetterBehavior
        let container = NSTextContainer(containerSize: NSSize(width: 10000, height: 10000))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let depth = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height - layout.location(forGlyphAt: 0).y
        cache.depths[key] = depth
        return depth
    }

    /// Whether the line fragment has nothing but the end of the line, such as an LF or a CR LF.
    private func isEmptyLineFragment(glyphs lineGlyphs: NSRange) -> Bool {
        guard let textStorage else { return false }
        let characters = characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)
        let string = textStorage.string as NSString
        guard characters.length > 0, NSMaxRange(characters) <= string.length else { return false }
        return string.substring(with: characters).unicodeScalars.allSatisfy { CharacterSet.newlines.contains($0) }
    }

    /// Draws a marker so that its baseline matches the baseline of the text it stands for.
    /// Markers are laid out by their own layout manager, so the result does not depend on fixed offsets
    /// that changed between macOS versions (TeXShop's TSLayoutManager).
    private func drawMarker(_ marker: String, atGlyphIndex glyphIndex: Int, containerOrigin: NSPoint,
                            attributes: [NSAttributedString.Key: Any], cache: inout DrawingCache) {
        guard !marker.isEmpty, let font = attributes[.font] as? NSFont else { return }
        let key = MarkerKey(marker: marker, font: font)
        // The text storage owns its layout manager, so the cache keeps the storage.
        let storage: NSTextStorage
        if let cached = cache.markers[key] {
            storage = cached
        } else {
            storage = NSTextStorage(string: marker, attributes: attributes)
            let layout = NSLayoutManager()
            let container = NSTextContainer(containerSize: NSSize(width: 10000, height: 10000))
            container.lineFragmentPadding = 0
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            layout.ensureLayout(for: container)
            cache.markers[key] = storage
        }
        guard let markerLayout = storage.layoutManagers.first, markerLayout.numberOfGlyphs > 0 else { return }
        var textBaseline = location(forGlyphAt: glyphIndex)
        var lineGlyphs = NSRange()
        let textLine = lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineGlyphs)
        // On an empty line, the location of the line break is the bottom of the line (line spacing included),
        // not the baseline; the mark there sat lower than on lines with text.
        if isEmptyLineFragment(glyphs: lineGlyphs) {
            textBaseline.y = textLine.height
                - depthBelowBaselineOfEmptyLine(atCharacterIndex: characterIndexForGlyph(at: glyphIndex), cache: &cache)
        }
        let markerBaseline = markerLayout.location(forGlyphAt: 0)
        let markerLine = markerLayout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let origin = NSPoint(x: containerOrigin.x + textLine.origin.x + textBaseline.x - markerLine.origin.x - markerBaseline.x,
                             y: containerOrigin.y + textLine.origin.y + textBaseline.y - markerLine.origin.y - markerBaseline.y)
        markerLayout.drawGlyphs(forGlyphRange: NSRange(location: 0, length: markerLayout.numberOfGlyphs), at: origin)
    }

    override func drawGlyphsAndMarks(forGlyphRange inGlyphRange: NSRange, at inContainerOrigin: NSPoint) {
        // Read the settings once per drawing pass, not once per glyph.
        guard let markers = markers(), let textStorage else {
            super.drawGlyphsAndMarks(forGlyphRange: inGlyphRange, at: inContainerOrigin)
            return
        }
        let color = markers.color
        let string = textStorage.string as NSString
        var cache = DrawingCache()

        for glyphIndex in inGlyphRange.location..<NSMaxRange(inGlyphRange) {
            let characterIndex = characterIndexForGlyph(at: glyphIndex)
            guard characterIndex < string.length else { continue }
            let character = string.character(at: characterIndex)
            let marker: String?
            switch character {
            case 0x09 where markers.tab != nil: marker = markers.tab
            case 0x0A where markers.newLine != nil: marker = markers.newLine
            case 0x3000 where markers.fullwidthSpace != nil: marker = markers.fullwidthSpace
            case 0x20 where markers.space != nil: marker = markers.space
            default: marker = InvisibleCharacters.isShownControlCharacter(character) ? InvisibleCharacters.controlCharacterMarker : nil
            }
            guard let marker else { continue }
            // Follow inline font changes.
            let font = textStorage.attribute(.font, at: characterIndex, effectiveRange: nil) as? NSFont
                ?? NSFont.userFixedPitchFont(ofSize: 12) ?? NSFont.systemFont(ofSize: 12)
            drawMarker(marker, atGlyphIndex: glyphIndex, containerOrigin: inContainerOrigin,
                       attributes: [.font: font, .foregroundColor: color], cache: &cache)
        }
        super.drawGlyphsAndMarks(forGlyphRange: inGlyphRange, at: inContainerOrigin)
    }
}
