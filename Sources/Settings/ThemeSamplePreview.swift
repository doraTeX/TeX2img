import AppKit

/// How the source shows text with a theme, which Settings gives the sample of a theme: the source font, at its own size
/// (the size changes how a theme looks), and the settings of the editor that change what is colored.
struct ThemeSampleSettings {
    var font: NSFont
    /// Fullwidth letters, digits and symbols are highlighted (Settings › Editor).
    var highlightsFullwidth: Bool
    /// \makeatletter: @ is a letter of the names of commands.
    var atIsLetter: Bool
    /// The source colors the brace the insertion point moves past and the one it matches, and with it what they
    /// enclose (Settings › Editor).
    var matchedBraces: Bool
    var enclosedContent: Bool
}

/// Settings › Themes: a look at a theme without choosing it for a mode, as TeXShop 6.00 has it (TSSettingsThemePreview).
/// A popover beside the theme's row shows a short LaTeX source as the source of TeX2img shows it with the theme: the text,
/// background and selection colors, the syntax colors and the braces matched at the insertion point with what they
/// enclose, in the source font. The preview reads no settings and no theme files: it is given the theme's colors and how
/// the source shows them.
final class ThemeSamplePreview: NSObject, NSPopoverDelegate {
    /// The source shown, the same for every theme and in every language (TeXShop's).
    static let sampleText = """
        % The quadratic formula
        \\documentclass[11pt]{article}
        \\usepackage{amsmath}
        \\begin{document}
        \\section{Roots}\\label{sec:roots}
        The roots of $ax^2 + bx + c = 0$ are
        \\begin{equation}
          x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}.
        \\end{equation}
        They are real when $b^2 \\geq 4ac$.\\footnote{See \\cite{textbook}.}
        The formula\\index{quadratic formula} is well known. % a comment
        \\end{document}
        """
    /// The insertion point stands after the brace that closes the argument of \sqrt: the brace, the one it matches and
    /// what they enclose are shown as the source shows them when the insertion point moves past a brace.
    static var sampleEnclosedRange: NSRange { (sampleText as NSString).range(of: "{b^2 - 4ac}") }
    /// The word shown as selected.
    static var sampleSelectedRange: NSRange { (sampleText as NSString).range(of: "real") }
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
        let dark = isDark(colors)
        func drawn(_ role: ThemeRole) -> NSColor { ThemePalette.drawnColor(role, in: colors, dark: dark) }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let text = sampleText as NSString
        // TextKit 1, as the source: syntax coloring is temporary attributes of the layout manager. The lines are not
        // wrapped, and the view is as large as they are.
        let storage = NSTextStorage(string: sampleText, attributes: [.font: settings.font, .foregroundColor: drawn(.text)])
        let layout = NSLayoutManager()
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

        // The colors of commands, comments, braces and dollar signs, and of fullwidth letters and symbols when they are
        // highlighted, as the source colors them.
        let fullwidth = settings.highlightsFullwidth ? ThemeLibrary.fullwidthAttributes(of: colors) : nil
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
        if settings.matchedBraces, enclosed.location != NSNotFound, enclosed.length >= 2 {
            if settings.enclosedContent {
                layout.addTemporaryAttribute(.backgroundColor, value: drawn(.enclosedContent), forCharacterRange: enclosed)
            }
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

    /// The theme whose sample is shown; nil while none is.
    private(set) var shownTitle: String?
    /// The popover of the sample shown, and the view of the sample in it; nil while none is.
    private(set) var popover: NSPopover?
    private(set) var shownSample: NSTextView?
    /// The theme whose sample a press of the mouse button closed, and the number that press shares with its release.
    private var pressClosedTitle: String?
    private var pressEventNumber = 0

    /// Shows the sample of the theme `title` at the trailing side of `rect` in `view`, in place of the sample shown, if
    /// any, in the same popover. The sample is made anew from `colors` each time it is asked for. A view that is in no
    /// window shows nothing.
    func show(title: String, colors: ThemeColors, settings: ThemeSampleSettings, relativeTo rect: NSRect, of view: NSView) {
        guard view.window != nil else {
            close()
            return
        }
        pressClosedTitle = nil
        let popover = self.popover ?? NSPopover()
        let sample = Self.sampleView(colors: colors, settings: settings)
        let content = NSView(frame: sample.frame)
        content.addSubview(sample)
        let controller = NSViewController()
        controller.view = content
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = sample.appearance
        popover.contentViewController = controller
        popover.contentSize = sample.frame.size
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
