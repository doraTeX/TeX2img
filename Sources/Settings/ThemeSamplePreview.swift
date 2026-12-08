import AppKit

/// How the source shows text, which Settings gives the sample of a theme: the source font, at its own size (the size
/// changes how a theme looks), how the source reads commands and the marker of tabs. The sample shows every highlight
/// the theme has a color for, whatever the settings of the editor.
struct ThemeSampleSettings {
    var font: NSFont
    /// \makeatletter: @ is a letter of the names of commands.
    var atIsLetter: Bool
    /// The marker of tabs of the kind chosen in Settings › Editor, which the sample shows whether invisible characters
    /// are shown or not.
    var tabMarker: String
}

/// Settings › Themes: a look at a theme without choosing it for a mode, as TeXShop 6.00 has it (TSSettingsThemePreview).
/// A popover beside the theme's row shows a short LaTeX source as the source of TeX2img shows it with the theme: the text,
/// background and selection colors, the syntax colors, the fullwidth characters the theme has a color for, the braces
/// matched at the insertion point with what they enclose and the marker of a tab, whatever the settings, in the source
/// font up to a size. The preview reads no settings and no theme files: it is given the theme's colors and how the
/// source shows them.
final class ThemeSamplePreview: NSObject, NSPopoverDelegate {
    /// The source shown, the same for every theme and in every language (TeXShop's).
    static let sampleText = """
        % A comment
        \\documentclass[11pt]{article}
        \\ExplSyntaxOn \\tl_new:N \\l_my_tl \\ExplSyntaxOff
        \\begin{document}
        \\section{Theme colors}
        Math $(a + b)^2$ and fullwidth \u{FF21}\u{FF22}\u{FF23}.
        The current line, \\emph{enclosed in braces}.
        The selection and the SyncTeX target.
        \tIndex\\index{entry}, footnote\\footnote{Text.}
        \\end{document}
        """
    // What each highlight is on says what it is. TeX2img has neither the highlight of the line with the insertion point
    // nor SyncTeX: the words that name them are plain text.
    /// The insertion point stands after the brace that closes the argument of \emph: the brace, the one it matches and
    /// what they enclose are shown as the source shows them when the insertion point moves past a brace.
    static var sampleEnclosedRange: NSRange { (sampleText as NSString).range(of: "{enclosed in braces}") }
    /// The word shown as selected.
    static var sampleSelectedRange: NSRange { (sampleText as NSString).range(of: "selection") }
    /// The tab shown with its marker.
    static var sampleTabRange: NSRange { (sampleText as NSString).range(of: "\t") }
    /// The largest size of the sample's font: a larger source font is shown at this size, at which the sample still reads
    /// as a whole.
    static let largestFontSize: CGFloat = 24
    /// The space between the sample and the edges of the popover.
    private static let inset = NSSize(width: 12, height: 10)

    /// Whether a theme is shown as a dark window shows it: its background is dark. A color the theme lacks is then the
    /// built-in one of the dark mode.
    static func isDark(_ colors: ThemeColors) -> Bool {
        ThemePairs.luminance(ThemePalette.color(.background, in: colors, dark: false)) < 0.18
    }

    /// A view of the sample in a theme's colors, as large as the sample with its margins: it does not scroll, and its
    /// text cannot be edited or selected. The view has the light or dark appearance of the theme's background.
    static func sampleView(colors: ThemeColors, settings: ThemeSampleSettings) -> NSTextView {
        let source = settings.font
        let font = source.pointSize > largestFontSize ? NSFont(descriptor: source.fontDescriptor, size: largestFontSize) ?? source : source
        let dark = isDark(colors)
        func drawn(_ role: ThemeRole) -> NSColor { ThemePalette.drawnColor(role, in: colors, dark: dark) }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let text = sampleText as NSString
        // TextKit 1, as the source: syntax coloring is temporary attributes of the layout manager. The lines are not
        // wrapped, and the view is as large as they are.
        let storage = NSTextStorage(string: sampleText, attributes: [.font: font, .foregroundColor: drawn(.text)])
        // The source's layout manager, which draws the marker of the tab of the kind Settings chooses in the theme's
        // color for invisible characters, whatever the settings for showing them, and no other marks.
        let tabMarker = settings.tabMarker, invisible = drawn(.invisible)
        let layout = MyLayoutManager { InvisibleMarkers(tab: tabMarker, color: invisible) }
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        let size = NSSize(width: ceil(used.maxX + container.lineFragmentPadding) + 2 * inset.width, height: ceil(used.maxY) + 2 * inset.height)

        let view = NSTextView(frame: NSRect(origin: .zero, size: size), textContainer: container)
        view.isEditable = false
        view.isSelectable = false
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.textContainerInset = inset
        view.drawsBackground = true
        view.backgroundColor = drawn(.background)
        view.appearance = appearance

        // The colors of commands, comments, braces and dollar signs, and of fullwidth letters and symbols when the theme
        // has a color for them, as the source colors them.
        let fullwidth = ThemeLibrary.fullwidthAttributes(of: colors)
        SourceSyntax.scan(text, from: 0, to: text.length, fullwidth: fullwidth != nil, atIsLetter: settings.atIsLetter) { kind, range in
            switch kind {
            case .fullwidth: if let fullwidth { layout.addTemporaryAttributes(fullwidth, forCharacterRange: range) }
            case .marker: layout.addTemporaryAttribute(.foregroundColor, value: drawn(.marker), forCharacterRange: range)
            case .comment: layout.addTemporaryAttribute(.foregroundColor, value: drawn(.comment), forCharacterRange: range)
            case .command: layout.addTemporaryAttribute(.foregroundColor, value: drawn(.command), forCharacterRange: range)
            }
        }
        // The braces matched at the insertion point and what they enclose, braces included, as the source shows them
        // (TeXTextView.textViewDidChangeSelection).
        let enclosed = sampleEnclosedRange
        if enclosed.location != NSNotFound, enclosed.length >= 2 {
            layout.addTemporaryAttribute(.backgroundColor, value: drawn(.enclosedContent), forCharacterRange: enclosed)
            for brace in [NSRange(location: enclosed.location, length: 1), NSRange(location: NSMaxRange(enclosed) - 1, length: 1)] {
                layout.addTemporaryAttribute(.foregroundColor, value: drawn(.highlightedBrace), forCharacterRange: brace)
            }
        }
        // The selected word: the selection color as a background of the text, since a selection itself is drawn gray in a
        // view that does not have the keyboard. Under the system's color the text has the system's selected text color.
        let selected = sampleSelectedRange
        if selected.location != NSNotFound {
            ThemeSystemColor.setSelectionColor(drawn(.selection), of: view)
            var selection: [NSAttributedString.Key: Any] = [:]
            for key in [NSAttributedString.Key.backgroundColor, .foregroundColor] {
                if let value = view.selectedTextAttributes[key] { selection[key] = value }
            }
            layout.addTemporaryAttributes(selection, forCharacterRange: selected)
        }
        return view
    }

    /// The visible frame of the screen of a window, where the popover beside a row of it is shown; nil when there is no
    /// screen (the sample is then shown as large as it is).
    var visibleScreenFrame: (NSWindow) -> NSRect? = { ($0.screen ?? NSScreen.main)?.visibleFrame }

    /// The theme whose sample is shown; nil while none is.
    private(set) var shownTitle: String?
    /// The popover of the sample shown, and the view of the sample in it; nil while none is.
    private(set) var popover: NSPopover?
    private(set) var shownSample: NSTextView?
    /// The theme whose sample a press of the mouse button closed, and the number that press shares with its release.
    private var pressClosedTitle: String?
    private var pressEventNumber = 0

    /// The room the popover leaves around itself: its arrow and edges, and a little of the screen beyond them.
    private static let screenMargin: CGFloat = 32

    /// The room for the sample beside `anchor` (in screen coordinates) on a screen whose visible frame is `visible`: the
    /// wider side of the anchor, and the height of the screen, less the margin of the popover. Never less than a little.
    static func room(besideRect anchor: NSRect, inScreenFrame visible: NSRect) -> NSSize {
        let width = max(visible.maxX - anchor.maxX, anchor.minX - visible.minX) - screenMargin
        return NSSize(width: max(width, 160), height: max(visible.height - screenMargin, 120))
    }

    /// The size of the popover for a sample of `size` in `room`, and whether it scrolls across and down: as large as the
    /// sample, or as the room where the sample is larger, with the scrollers it then needs.
    static func popoverSize(forSample size: NSSize, room: NSSize, scrollerStyle: NSScroller.Style) -> (size: NSSize, across: Bool, down: Bool) {
        var across = size.width > room.width, down = size.height > room.height
        let shown = NSSize(width: min(size.width, room.width), height: min(size.height, room.height))
        var popover = shown
        // Twice: a scroller that makes the popover too large for its room makes the other direction scroll, which may
        // need the room of its own scroller.
        for _ in 0..<2 where across || down {
            let frame = NSScrollView.frameSize(forContentSize: shown, horizontalScrollerClass: across ? NSScroller.self : nil,
                                               verticalScrollerClass: down ? NSScroller.self : nil, borderType: .noBorder,
                                               controlSize: .regular, scrollerStyle: scrollerStyle)
            across = across || frame.width > room.width
            down = down || frame.height > room.height
            popover = NSSize(width: min(frame.width, room.width), height: min(frame.height, room.height))
        }
        return (popover, across, down)
    }

    /// Shows the sample of the theme `title` at the trailing side of `rect` in `view`, in place of the sample shown, if
    /// any, in the same popover. The sample is made anew from `colors` each time it is asked for. A view that is in no
    /// window shows nothing. A sample larger than the room on the screen (a large source font) scrolls in the popover.
    func show(title: String, colors: ThemeColors, settings: ThemeSampleSettings, relativeTo rect: NSRect, of view: NSView) {
        guard view.window != nil else {
            close()
            return
        }
        pressClosedTitle = nil
        let popover = self.popover ?? NSPopover()
        let sample = Self.sampleView(colors: colors, settings: settings)
        let full = sample.frame.size
        var room = full
        if let window = view.window, let visible = visibleScreenFrame(window) {
            let anchor = window.convertToScreen(view.convert(rect, to: nil))
            room = Self.room(besideRect: anchor, inScreenFrame: visible)
        }
        let scrollerStyle = NSScroller.preferredScrollerStyle
        let (size, across, down) = Self.popoverSize(forSample: full, room: room, scrollerStyle: scrollerStyle)
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        if !across && !down {
            content.addSubview(sample)
        } else {
            let scroll = NSScrollView(frame: content.bounds)
            scroll.drawsBackground = false
            scroll.scrollerStyle = scrollerStyle
            scroll.hasHorizontalScroller = across
            scroll.hasVerticalScroller = down
            scroll.autohidesScrollers = false
            scroll.documentView = sample
            content.addSubview(scroll)
        }
        let controller = NSViewController()
        controller.view = content
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = sample.appearance
        popover.contentViewController = controller
        popover.contentSize = size
        shownSample = sample
        self.popover = popover
        shownTitle = title
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
    }

    /// Moves the sample shown, as it is, to the trailing side of `rect` in `view`: the row it stands beside has moved.
    /// Nothing happens while no sample is shown.
    func move(relativeTo rect: NSRect, of view: NSView) {
        guard let popover, shownTitle != nil, view.window != nil else { return }
        // Shown again, a popover that is shown moves to the rect given and keeps its content.
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
    }

    func close() {
        let popover = self.popover
        forgetSample()
        popover?.close()
    }

    private func forgetSample() {
        popover = nil
        shownTitle = nil
        shownSample = nil
    }

    /// The popover closes by itself at a click outside it, at Escape while it has the keyboard, and when the application
    /// or the window is left.
    func popoverWillClose(_ notification: Notification) {
        guard let popover, notification.object as? NSPopover === popover else { return }
        if let event = NSApp.currentEvent, event.type == .leftMouseDown {
            pressClosedTitle = shownTitle
            pressEventNumber = event.eventNumber
        }
        forgetSample()
    }

    /// Whether the sample of `title` was closed by the press of the mouse button that `event` (the press or its release)
    /// belongs to: a press outside the popover closes it before the click reaches what was pressed.
    func closed(title: String, atPressOf event: NSEvent?) -> Bool {
        guard let closed = pressClosedTitle, let event, event.type == .leftMouseDown || event.type == .leftMouseUp else { return false }
        return event.eventNumber == pressEventNumber && closed == title
    }
}
