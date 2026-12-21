import AppKit
import Foundation
import Quartz

private let importExtensions = ["eps", "pdf", "svg", "svgz", "jpg", "png", "gif", "tiff", "bmp", "tex"]
private let legacyFilenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
/// The old name of plain text, under which AppKit asks a text view to paste it.
private let legacyStringType = NSPasteboard.PasteboardType("NSStringPboardType")

/// The image types that TeXShop inserts with \includegraphics when they are dropped; Illustrator files (.ai) too, as
/// dvipdfmx and XeTeX include them like PDF (TeXShop 6.01).
private let dropGraphicsExtensions = ["pdf", "ai", "png", "jpeg", "jpg", "tiff", "tif", "eps", "ps"]

/// A dropped file, or the original of a Finder alias, as in TeXShop (the alias itself when it cannot be resolved).
/// Symbolic links are kept.
func resolvedDropPath(_ file: String) -> String {
    let url = URL(fileURLWithPath: file)
    guard (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true,
          (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
          let original = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) else { return file }
    return original.path
}

/// The TeX code that TeXShop inserts for dropped files (without TeXShop's empty [] after \includegraphics), one line
/// each, but always with absolute paths: TeX2img
/// typesets in a temporary folder (issue #92).
func droppedFilesInsertionText(_ files: [String]) -> String {
    files.map { path -> String in
        let ext = (path as NSString).pathExtension.lowercased()
        let base = (path as NSString).deletingPathExtension
        switch ext {
        case "cls": return "\\documentclass{\(base)}\n"
        case "sty": return "\\usepackage{\(base)}\n"
        case "bib": return "\\bibliography{\(base)}\n"
        case "bst": return "\\bibliographystyle{\(base)}\n"
        case _ where dropGraphicsExtensions.contains(ext): return "\\includegraphics{\(path)}\n"
        default: return "\\input{\(path)}\n"
        }
    }.joined()
}

private func localizedString(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

class TeXTextView: NSTextView {
    @IBOutlet weak var controller: ControllerG!

    weak var dropDelegate: DnDDelegate?

    var autoCompleting = false
    var contentHighlighting = false
    /// The enclosed contents being highlighted: the coloring gives the highlight again over the fullwidth characters
    /// inside, whatever colored the text again (an edit, a resize, a scroll, a change of settings or of theme).
    var highlightedContentRange: NSRange?
    var braceHighlighting = false
    /// Set when coloring was skipped because text is being composed with an input method.
    var coloringWaitsForMarkedText = false
    /// A coloring of the whole text was asked for while text was composed.
    var coloringWaitsForEntireText = false
    /// Coloring is going on: laying out the lines it colors can resize the view, which asks for coloring again.
    var coloring = false
    /// Coloring asked for while coloring: nil for none, the visible lines, or the whole text.
    var coloringAskedWhileColoring: NSRange??
    var highlightBracesColorDict: [NSAttributedString.Key: Any]?
    var lastCursorLocation: UInt = 0
    var lastStringLength: UInt = 0
    var autocompletionDictionary: [String: String]?
    var dragging = false
    var currentDragOperation: NSDragOperation = []
    /// The braces being highlighted, kept so that the coloring that follows an edit does not remove the highlight.
    var highlightedBraceRanges: [NSRange] = []
    /// A brace highlight that was to be removed while text was composed (marked text): the coloring after the composed
    /// text is committed or cancelled removes it instead of giving it again.
    var braceHighlightResetPending = false
    /// The background flash for a brace without a partner: the coloring that follows the edit keeps it, and only the
    /// timer of the latest flash ends it.
    var backgroundFlashing = false
    /// The theme's colors as applyThemeColors last read them; a later reading of the themes recolors when they differ.
    var appliedThemeColors: [NSObject]?
    var backgroundFlashGeneration = 0
    /// TeX2img itself is replacing the text (an import, a restored source), which it may do while the source is
    /// read-only ("input from a file").
    var replacingEntireContents = false

    // Command completion state (converted from static variables in the original implementation)
    var wasCompleted = false
    var latexSpecial = false
    var originalString: String?
    var currentString: String?
    var replaceLocation = NSNotFound
    var completionListLocation: UInt = 0
    var textLocation = NSNotFound
    private var notificationObservers = [NSObjectProtocol]()

    func refreshSelectionHighlighting() {
        textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: self))
    }

    override func awakeFromNib() {
        let autoCompletionPath = "~/Library/TeXShop/Keyboard/autocompletion.plist".expandingTildeInPath
        if FileManager.default.fileExists(atPath: autoCompletionPath) {
            // An entry that is not a string pair is skipped; the others still work.
            if let dict = NSDictionary(contentsOfFile: autoCompletionPath) {
                var completions = [String: String]()
                for (key, value) in dict {
                    if let key = key as? String, let value = value as? String { completions[key] = value }
                }
                autocompletionDictionary = completions
            }
        } else {
            autocompletionDictionary = nil
        }

        lastCursorLocation = 0
        lastStringLength = 0
        autoCompleting = false
        contentHighlighting = false
        braceHighlighting = false
        dropDelegate = controller
        dragging = false
        currentDragOperation = []

        let layoutManager = MyLayoutManager { [weak self] in self?.controller?.invisibleMarkers() }
        // ControllerG may have set this on the layout manager that is replaced here (the order of awakeFromNib is
        // not fixed): long sources are laid out only where needed (TeXShop 5.60).
        layoutManager.allowsNonContiguousLayout = self.layoutManager?.allowsNonContiguousLayout ?? false
        textContainer?.replaceLayoutManager(layoutManager)
        // Color the lines that scrolling or resizing brings into view.
        if let clipView = enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(visibleAreaChanged(_:)), name: NSView.boundsDidChangeNotification, object: clipView)
        }
        postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(visibleAreaChanged(_:)), name: NSView.frameDidChangeNotification, object: self)

        isContinuousSpellCheckingEnabled = false
        smartInsertDeleteEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextReplacementEnabled = false

        registerForDraggedTypes([legacyFilenamesType, .pdf])

        notificationObservers.append(NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification,
            object: self,
            queue: .main
        ) { [weak self] notification in
            self?.textViewDidChangeSelection(notification)
        })

        if let undoManager = undoManager {
            notificationObservers.append(NotificationCenter.default.addObserver(
                forName: .NSUndoManagerDidUndoChange,
                object: undoManager,
                queue: .main
            ) { [weak self] _ in
                self?.colorizeAfterUndoAndRedo()
            })
            notificationObservers.append(NotificationCenter.default.addObserver(
                forName: .NSUndoManagerDidRedoChange,
                object: undoManager,
                queue: .main
            ) { [weak self] _ in
                self?.colorizeAfterUndoAndRedo()
            })
        }

        // The menu of this view: menu is NSTextView.defaultMenu, which every text view (the output window, the
        // fields of the settings) shares, and each source view added another separator to it.
        guard let menu = menu?.copy() as? NSMenu else { return }
        self.menu = menu

        let index = menu.items.firstIndex { $0.title.isEmpty } ?? menu.items.count
        addUnicodeNormalizationMenu(to: menu, at: index)
        addCharacterInfoMenu(to: menu, at: index)
        addCharacterTypeConversionMenu(to: menu, at: index)
        menu.insertItem(.separator(), at: index)
    }

    private func addUnicodeNormalizationMenu(to menu: NSMenu, at index: Int) {
        guard menu.indexOfItem(withTitle: localizedString("Unicode Normalization")) == -1 else { return }

        let submenu = NSMenu()
        submenu.autoenablesItems = true

        let items: [(Int, String)] = [
            (Int(NFC_Tag), "NFC"),
            (Int(Modified_NFC_Tag), "Modified NFC"),
            (Int(NFD_Tag), "NFD"),
            (Int(Modified_NFD_Tag), "Modified NFD"),
            (Int(NFKC_Tag), "NFKC"),
            (Int(NFKD_Tag), "NFKD"),
            (Int(NFKC_CF_Tag), "NFKC Casefold"),
        ]

        for (tag, title) in items {
            let menuItem = NSMenuItem(title: title, action: #selector(normalizeSelectedString(_:)), keyEquivalent: "")
            menuItem.tag = tag
            submenu.addItem(menuItem)
        }

        let itemWithSubmenu = NSMenuItem(title: localizedString("Unicode Normalization"), action: nil, keyEquivalent: "")
        itemWithSubmenu.submenu = submenu
        menu.insertItem(itemWithSubmenu, at: index)
    }

    private func addCharacterInfoMenu(to menu: NSMenu, at index: Int) {
        guard menu.indexOfItem(withTitle: localizedString("Character Info")) == -1 else { return }
        menu.insertItem(
            withTitle: localizedString("Character Info"),
            action: #selector(showCharacterInfo(_:)),
            keyEquivalent: "",
            at: index
        )
    }

    private func addCharacterTypeConversionMenu(to menu: NSMenu, at index: Int) {
        guard menu.indexOfItem(withTitle: localizedString("Character Type Conversion")) == -1 else { return }

        let submenu = NSMenu()
        submenu.autoenablesItems = true

        let items: [(Int, String)] = [
            (Int(HiraganaToKatakana_Tag), localizedString("Hiragana to Katakana")),
            (Int(KatakanaToHiragana_Tag), localizedString("Katakana to Hiragana")),
            (Int(FullwidthDigitsToHalfwidthDigits_Tag), localizedString("Fullwidth Digits to Halfwidth Digits")),
            (Int(HalfwidthDigitsToFullwidthDigits_Tag), localizedString("Halfwidth Digits to Fullwidth Digits")),
            (Int(FullwidthAlphabetsToHalfwidthAlphabets_Tag), localizedString("Fullwidth Alphabets to Halfwidth Alphabets")),
            (Int(HalfwidthAlphabetsToFullwidthAlphabets_Tag), localizedString("Halfwidth Alphabets to Fullwidth Alphabets")),
            (Int(UnicodeCharactersToAJMacros_Tag), localizedString("Unicode Characters to AJ Macros")),
            (Int(AJMacrosToUnicodeCharacters_Tag), localizedString("AJ Macros to Unicode Characters")),
            (Int(UnicodeCharactersToUTF_Tag), localizedString("Unicode Characters to UTF")),
            (Int(UTFToUnicodeCharacters_Tag), localizedString("UTF to Unicode Characters")),
            (Int(FullwidthQuotesToHalfwidthQuotes_Tag), localizedString("Fullwidth Quotes to Halfwidth Quotes")),
        ]

        for (idx, pair) in items.enumerated() {
            let menuItem = NSMenuItem(title: pair.1, action: #selector(convertCharacterType(_:)), keyEquivalent: "")
            menuItem.tag = pair.0
            submenu.addItem(menuItem)
            if idx % 2 == 1 {
                submenu.addItem(.separator())
            }
        }

        let itemWithSubmenu = NSMenuItem(title: localizedString("Character Type Conversion"), action: nil, keyEquivalent: "")
        itemWithSubmenu.submenu = submenu
        menu.insertItem(itemWithSubmenu, at: index)
    }

    override func viewDidChangeEffectiveAppearance() {
        applyThemeColors()
        colorizeText()
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(showCharacterInfo(_:)) {
            return selectedRange.length > 0
        }
        if menuItem.action == #selector(exchangePaste(_:)) {
            return isEditable && NSPasteboard.general.canReadObject(forClasses: [NSString.self], options: nil)
        }
        return super.validateMenuItem(menuItem)
    }

    func isValidTeXCommandChar(_ c: unichar) -> Bool {
        SourceSyntax.isCommandCharacter(c, atIsLetter: controller?.makeatletterEnabledCheckBox.state == .on)
    }

    /// Replaces the selection with the text on the clipboard and puts the replaced text on the clipboard,
    /// so that two pieces of text can be swapped. With nothing selected this is an ordinary paste (TeXShop 5.60).
    @IBAction func exchangePaste(_ sender: Any?) {
        let general = NSPasteboard.general
        var replaced: String?
        if selectedRange.length > 0, general.canReadObject(forClasses: [NSString.self], options: nil) {
            let selection = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
            if writeSelection(to: selection, types: [.string]) { replaced = selection.string(forType: .string) }
            selection.releaseGlobally()
        }
        paste(sender)
        if let replaced {
            general.clearContents()
            general.setString(replaced, forType: .string)
        }
    }

    override func copy(_ sender: Any?) {
        let profile = controller.currentProfile()
        let copyAsRichText = profile.boolForKey(RichTextKey)

        guard copyAsRichText else {
            super.copy(sender)
            return
        }

        let foregroundColor = UtilityG.foregroundColor(inProfile: profile)
        let backgroundColor = UtilityG.backgroundColor(inProfile: profile)

        let destStr = NSMutableAttributedString()
        let selectedRange = self.selectedRange
        // Only the visible lines are colored; color the copied ones first.
        colorizeText(range: selectedRange)
        guard let textStorage else { return }
        destStr.setAttributedString(textStorage.attributedSubstring(from: selectedRange))
        let entireDestLength = destStr.length

        let entireSrcRange = NSRange(location: 0, length: textStorage.length)
        var srcLocation = selectedRange.location
        var destLocation = 0

        while destLocation < entireDestLength {
            var srcRange = NSRange()
            var fgColor = layoutManager?.temporaryAttribute(
                .foregroundColor,
                atCharacterIndex: srcLocation,
                longestEffectiveRange: &srcRange,
                in: entireSrcRange
            ) as? NSColor

            srcRange = NSRange(
                location: srcLocation,
                length: srcRange.length - (srcLocation - srcRange.location)
            )

            if fgColor == nil { fgColor = foregroundColor }

            let attr: [NSAttributedString.Key: Any] = [
                .foregroundColor: fgColor ?? foregroundColor,
                .backgroundColor: backgroundColor,
            ]

            let length = srcRange.length
            let destRange = NSRange(
                location: destLocation,
                length: min(length, entireDestLength - destLocation)
            )
            destStr.addAttributes(attr, range: destRange)
            srcLocation += length
            destLocation += length
        }

        let rtfData = destStr.rtf(
            from: NSRange(location: 0, length: destStr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )

        let pboard = NSPasteboard.general
        pboard.declareTypes([.rtf], owner: nil)
        pboard.clearContents()
        pboard.setData(rtfData, forType: .rtf)
    }

    override func changeFont(_ sender: Any?) {
        super.changeFont(sender)
        fixupTabs()
    }

    func fixupTabs() {
        let currentProfile = controller.currentProfile()

        var paragraphStyle = defaultParagraphStyle?.mutableCopy() as? NSMutableParagraphStyle
        if paragraphStyle == nil {
            paragraphStyle = NSParagraphStyle.default.mutableCopy() as? NSMutableParagraphStyle
        }

        guard let paragraphStyle, let font else { return }

        // The width of the space character; glyph number 32 is another glyph in most proportional fonts.
        let charWidth = (" " as NSString).size(withAttributes: [.font: font]).width
        paragraphStyle.defaultTabInterval = charWidth * CGFloat(validTabWidth(currentProfile.integerForKey(TabWidthKey)))
        paragraphStyle.tabStops = []

        defaultParagraphStyle = paragraphStyle

        var typingAttributes = self.typingAttributes
        typingAttributes[.paragraphStyle] = paragraphStyle
        typingAttributes[.font] = font
        self.typingAttributes = typingAttributes

        let rangeOfChange = NSRange(location: 0, length: string.nsLength)
        _ = shouldChangeText(in: rangeOfChange, replacementString: nil)
        textStorage?.setAttributes(typingAttributes, range: rangeOfChange)
        didChangeText()
    }

    func refreshWordWrap() {
        let currentProfile = controller.currentProfile()
        let wrap = currentProfile.boolForKey(WrapLineKey)

        if wrap {
            enclosingScrollView?.hasHorizontalScroller = false
            isHorizontallyResizable = false
            autoresizingMask = [.width]
            textContainer?.widthTracksTextView = true
            if let contentSize = enclosingScrollView?.contentSize {
                setFrameSize(contentSize)
            }
        } else {
            let maximumSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            enclosingScrollView?.contentView.autoresizesSubviews = true
            enclosingScrollView?.hasHorizontalScroller = true
            textContainer?.containerSize = maximumSize
            textContainer?.widthTracksTextView = false
            maxSize = maximumSize
            isHorizontallyResizable = true
        }
    }

    private func colorizeAfterUndoAndRedo() {
        colorizeText()
    }

    func registerUndo(with oldString: String, location oldLocation: UInt, length newLength: UInt, key: String) {
        guard let undoManager = undoManager else { return }
        let dictionary: [String: Any] = [
            "oldString": oldString,
            "oldLocation": oldLocation,
            "oldLength": newLength,
            "undoKey": key,
        ]
        undoManager.registerUndo(withTarget: self) { target in
            target.undoSpecial(dictionary)
        }
        undoManager.setActionName(key)
    }

    private func undoSpecial(_ theDictionary: [String: Any]) {
        guard let oldLocation = theDictionary["oldLocation"] as? UInt,
              let oldLength = theDictionary["oldLength"] as? UInt,
              let newString = theDictionary["oldString"] as? String,
              let undoKey = theDictionary["undoKey"] as? String else { return }

        let undoRange = NSRange(location: Int(oldLocation), length: Int(oldLength))
        if undoRange.location + undoRange.length > string.nsLength { return }

        let oldString = string.substring(with: undoRange)
        replaceCharacters(in: undoRange, with: newString)
        registerUndo(with: oldString, location: UInt(undoRange.location), length: UInt(newString.nsLength), key: undoKey)
        resetBackgroundColor(nil)
    }

    private func insertSpecialNonStandard(_ theString: String, undoKey key: String) {
        var stringBuf = theString
        let oldRange = selectedRange
        let oldString = string.substring(with: oldRange)

        stringBuf = stringBuf.replacingOccurrences(of: "#SEL#", with: oldString)
        // #PASTE# stands for the text on the clipboard, or nothing (TeXShop 5.60), with LF line endings as a paste.
        let clipboard = NSMutableString(string: NSPasteboard.general.string(forType: .string) ?? "").replaceLineEndingsWithLF()
        stringBuf = stringBuf.replacingOccurrences(of: "#PASTE#", with: clipboard as String)

        var searchRange = stringBuf.range(of: "#INS#", options: .literal)
        if searchRange.location != NSNotFound {
            stringBuf = stringBuf.replacingCharacters(in: searchRange, with: "")
        }

        let newString = stringBuf
        replaceCharacters(in: oldRange, with: newString)
        registerUndo(with: oldString, location: UInt(oldRange.location), length: UInt(newString.nsLength), key: key)

        colorizeText()

        if searchRange.location != NSNotFound {
            searchRange.location += oldRange.location
            searchRange.length = 0
            selectedRange = searchRange
        }
    }

    /// The text as it was confirmed when the input method's current conversion began; what the settings save while
    /// text is marked (read only while hasMarkedText()).
    private(set) var textBeforeConversion = ""

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if !hasMarkedText() { textBeforeConversion = self.string }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard let theString = string as? String else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        let currentProfile = controller.currentProfile()
        let texChar: unichar = 0x5c

        if theString == "¥", currentProfile.boolForKey(ConvertYenMarkKey) {
            super.insertText("\\", replacementRange: replacementRange)
        } else if theString.nsLength == 1, // one UTF-16 unit, as in Objective-C: not an emoji
                  currentProfile.boolForKey(AutoCompleteKey),
                  let autocompletionDictionary,
                  let firstChar = theString.utf16.first {
            if firstChar >= 128
                || selectedRange.location == 0
                || self.string.character(at: selectedRange.location - 1) != texChar {
                if let completionString = autocompletionDictionary[theString] {
                    autoCompleting = true
                    insertSpecialNonStandard(completionString, undoKey: localizedString("Auto Completion"))
                    autoCompleting = false
                    return
                }
            }
            super.insertText(string, replacementRange: replacementRange)
        } else {
            super.insertText(string, replacementRange: replacementRange)
        }
        colorizeText()
    }

    func insertText(withIndicator aString: Any) {
        insertText(aString, replacementRange: selectedRange)

        guard let theString = aString as? String else { return }
        let length = theString.utf16.count
        showFindIndicator(for: NSRange(location: selectedRange.location - length, length: length))
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let currentProfile = controller.currentProfile()

        // Pasted text gets LF line endings, as a file that is opened (TeXShop 6.00), and with the setting backslashes
        // for yen signs. Text that needs neither is pasted by AppKit. AppKit asks for plain text under its old name
        // NSStringPboardType, not under .string (public.utf8-plain-text): both are plain text.
        if type == .string || type == legacyStringType, let pasteboardString = pboard.string(forType: .string) {
            let convertYen = currentProfile.boolForKey(ConvertYenMarkKey)
            let string = NSMutableString(string: pasteboardString)
            if convertYen { _ = string.replaceYenWithBackSlash() }
            string.replaceLineEndingsWithLF()
            guard convertYen || string as String != pasteboardString else { return super.readSelection(from: pboard, type: type) }

            let selectedRange = self.selectedRange
            if shouldChangeText(in: selectedRange, replacementString: string as String) {
                replaceCharacters(in: selectedRange, with: string as String)
                didChangeText()
            }
            colorizeText()
            return true
        }

        if type == .pdf, self === controller.sourceTextView {
            guard let data = pboard.data(forType: .pdf),
                  let doc = PDFDocument(data: data) else { return false }
            return controller.importSource(fromFilePathOrPDFDocument: doc, skipConfirm: false)
        }

        return super.readSelection(from: pboard, type: type)
    }

    func setEnabled(_ enabled: Bool) {
        isSelectable = enabled
        isEditable = enabled

        applyThemeColors()
        if enabled {
            colorizeText()
        }
    }

    @IBAction func doCommentOrIndent(_ sender: NSMenuItem) {
        let text = string
        let oldRange = selectedRange

        var blockStart: Int = 0
        var blockEnd: Int = 0
        text.getLineStart(&blockStart, end: &blockEnd, contentsEnd: nil, for: oldRange)

        var modifyRange = NSRange(location: blockStart, length: blockEnd - blockStart)
        let oldString = string.substring(with: modifyRange)

        var lineStart = blockStart
        var firstLine = true
        var fixRangeStart = false
        var increment = 0
        var theCommand: String?

        let aProfile = controller.currentProfile()
        let useTabForIndent = aProfile.boolForKey(TabIndentKey)
        let tabWidth = validTabWidth(aProfile.integerForKey(TabWidthKey))

        repeat {
            // Swift の String は値型なので、前の行を編集した後に取り直す。
            let text = string
            modifyRange = NSRange(location: lineStart, length: 0)
            var lineEnd = 0
            var lineContentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &lineContentsEnd, for: modifyRange)

            switch sender.tag {
            case Int(CommentOutTag):
                replaceCharacters(in: modifyRange, with: "%")
                blockEnd += 1
                lineEnd += 1
                increment += 1
                theCommand = localizedString("CommentOut")

            case Int(UncommentTag):
                var theChar: unichar = 0
                if lineStart < lineContentsEnd {
                    theChar = text.character(at: lineStart)
                } else if firstLine {
                    fixRangeStart = true
                    break
                } else {
                    break
                }

                if theChar == "%".utf16.first! {
                    modifyRange.length = 1
                    replaceCharacters(in: modifyRange, with: "")
                    blockEnd -= 1
                    lineEnd -= 1
                    increment -= 1
                    if oldRange.location == blockStart && firstLine {
                        fixRangeStart = true
                    }
                    theCommand = localizedString("Uncomment")
                } else if firstLine {
                    fixRangeStart = true
                }

            case Int(ShiftRightTag):
                if useTabForIndent {
                    replaceCharacters(in: modifyRange, with: "\t")
                    blockEnd += 1
                    lineEnd += 1
                    increment += 1
                } else {
                    replaceCharacters(in: modifyRange, with: String(repeating: " ", count: tabWidth))
                    blockEnd += tabWidth
                    lineEnd += tabWidth
                    increment += tabWidth
                }
                theCommand = localizedString("Indent")

            case Int(ShiftLeftTag):
                var theChar: unichar = 0
                if lineStart < lineContentsEnd {
                    theChar = text.character(at: lineStart)
                } else if firstLine {
                    fixRangeStart = true
                    break
                } else {
                    break
                }

                if !useTabForIndent, theChar == " ".utf16.first! {
                    modifyRange = NSRange(location: lineStart, length: 1)
                    replaceCharacters(in: modifyRange, with: "")
                    blockEnd -= 1
                    lineEnd -= 1
                    increment -= 1

                    var i = 1
                    var nextChar = text.character(at: lineStart + 1)
                    while lineStart + i < lineContentsEnd, i < tabWidth, nextChar == " ".utf16.first! {
                        modifyRange = NSRange(location: lineStart, length: 1)
                        replaceCharacters(in: modifyRange, with: "")
                        blockEnd -= 1
                        lineEnd -= 1
                        increment -= 1
                        i += 1
                        if lineStart + i < text.length {
                            nextChar = text.character(at: lineStart + i)
                        }
                    }
                    if oldRange.location == blockStart && firstLine {
                        fixRangeStart = true
                    }
                    theCommand = localizedString("Unindent")
                } else if useTabForIndent, theChar == "\t".utf16.first! {
                    modifyRange.length = 1
                    replaceCharacters(in: modifyRange, with: "")
                    blockEnd -= 1
                    lineEnd -= 1
                    increment -= 1
                    if oldRange.location == blockStart && firstLine {
                        fixRangeStart = true
                    }
                    theCommand = localizedString("Unindent")
                } else if firstLine {
                    fixRangeStart = true
                }

            default:
                break
            }

            lineStart = lineEnd
            firstLine = false
        } while lineStart < blockEnd

        guard let theCommand else { return }

        modifyRange = NSRange(location: blockStart, length: blockEnd - blockStart)
        selectedRange = modifyRange

        registerUndo(with: oldString, location: UInt(modifyRange.location), length: UInt(modifyRange.length), key: theCommand)

        var rangeIncrement = increment + (increment > 0 ? -1 : 1)
        var updatedOldRange = oldRange

        if fixRangeStart {
            rangeIncrement -= 1
        } else {
            updatedOldRange.location += increment > 0 ? 1 : -1
        }

        if !(updatedOldRange.length == 0 && rangeIncrement < 0) {
            updatedOldRange.length += rangeIncrement
        }

        selectedRange = updatedOldRange

        let updatedText = self.string
        updatedText.getLineStart(&blockStart, end: &blockEnd, contentsEnd: nil, for: selectedRange)
        modifyRange = NSRange(location: blockStart, length: blockEnd - blockStart)
        selectedRange = modifyRange

        colorizeText()
    }

    @objc func visibleAreaChanged(_ notification: Notification) {
        colorizeText()
    }

    func replaceEntireContents(with contents: String) {
        // Also into a view that the user cannot edit for a while (the preamble at the first launch's search).
        let wasEditable = isEditable
        isEditable = true
        replacingEntireContents = true
        insertText(contents, replacementRange: NSRange(location: 0, length: string.nsLength))
        replacingEntireContents = false
        isEditable = wasEditable
        selectedRange = NSRange(location: 0, length: 0)
        scrollRangeToVisible(NSRange(location: 0, length: 0))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.colorizeText()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.colorizeText()
        }
    }

    @IBAction func closeCurrentEnvironment(_ sender: Any?) {
        autoCompleting = true

        let oldRange = selectedRange
        let regex = try? NSRegularExpression(pattern: #"\\(begin|end)\{(.*?)\}"#, options: [])
        let target = string.substring(to: oldRange.location)
        let matches = regex?.matches(in: target, options: [], range: NSRange(location: 0, length: target.nsLength)) ?? []

        var newString: String?
        var environmentStack = [String: Int]()

        for match in matches.reversed() {
            let range1 = match.range(at: 1)
            let range2 = match.range(at: 2)

            let prefix = range1.location == NSNotFound ? "" : target.substring(with: range1)
            let environment = range2.location == NSNotFound ? "" : target.substring(with: range2)
            let increment = prefix == "end" ? 1 : -1

            if let count = environmentStack[environment] {
                if increment == 1 {
                    environmentStack[environment] = count + 1
                } else if count > 0 {
                    environmentStack[environment] = count - 1
                } else {
                    newString = environment
                    break
                }
            } else if increment == 1 {
                environmentStack[environment] = 1
            } else {
                newString = environment
                break
            }
        }

        if let newString {
            let insertion = "\\end{\(newString)}"
            if shouldChangeText(in: oldRange, replacementString: insertion) {
                replaceCharacters(in: oldRange, with: insertion)
                didChangeText()
                undoManager?.setActionName(localizedString("Close Current Environment"))
            }
        } else {
            NSSound.beep()
        }

        autoCompleting = false
    }

    @IBAction func showCharacterInfo(_ sender: Any?) {
        // Every selected range counts, as in TeXShop 6.00; the popover points at the first one that holds text.
        let ranges = selectedRanges.map(\.rangeValue)
        guard let selectedRange = ranges.first(where: { $0.length > 0 }),
              let popoverController = MyGlyphPopoverController(text: string, ranges: ranges) else {
            NSSound.beep()
            return
        }

        guard let layoutManager, let textContainer else { return }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: selectedRange, actualCharacterRange: nil)
        var selectedRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let containerOrigin = textContainerOrigin
        selectedRect.origin.x += containerOrigin.x
        selectedRect.origin.y += containerOrigin.y - 6.0
        selectedRect = convertToLayer(selectedRect)

        popoverController.showPopover(relativeTo: selectedRect, of: self)
        showFindIndicator(for: selectedRange)
    }

    /// Replaces the text in range with its converted form as one undoable edit (TeXShop's replaceRange:usingConversion:).
    private func replace(_ range: NSRange, using conversion: (String) -> String, actionName: String) {
        var range = range
        let oldString = string.substring(with: range)
        let newString = conversion(oldString)
        if newString != oldString, shouldChangeText(in: range, replacementString: newString) {
            replaceCharacters(in: range, with: newString)
            didChangeText()
            undoManager?.setActionName(actionName)
            range.length = newString.nsLength
        }
        selectedRange = range
    }

    /// Converts the selection; with nothing selected, the whole document after the user agrees.
    private func convertSelection(using conversion: (String) -> String, actionName: String) -> Bool {
        let range = selectedRange
        if range.length > 0 {
            replace(range, using: conversion, actionName: actionName)
            return true
        }
        guard string.nsLength > 0 else {
            NSSound.beep()
            return false
        }
        guard UtilityG.runConfirmPanel(message: localizedString("Do you apply it to the entire document?")), isEditable else { return false }
        replace(NSRange(location: 0, length: string.nsLength), using: conversion, actionName: actionName)
        return true
    }

    @IBAction func convertCharacterType(_ sender: NSMenuItem) {
        let conversion: (String) -> String
        switch sender.tag {
        case Int(HiraganaToKatakana_Tag): conversion = { $0.stringByReplacingHiraganaWithKatakana() }
        case Int(KatakanaToHiragana_Tag): conversion = { $0.stringByReplacingKatakanaWithHiragana() }
        case Int(FullwidthDigitsToHalfwidthDigits_Tag): conversion = { $0.stringByReplacingFullwidthDigitsWithHalfwidthDigits() }
        case Int(HalfwidthDigitsToFullwidthDigits_Tag): conversion = { $0.stringByReplacingHalfwidthDigitsWithFullwidthDigits() }
        case Int(FullwidthAlphabetsToHalfwidthAlphabets_Tag): conversion = { $0.stringByReplacingFullwidthAlphabetsWithHalfwidthAlphabets() }
        case Int(HalfwidthAlphabetsToFullwidthAlphabets_Tag): conversion = { $0.stringByReplacingHalfwidthAlphabetsWithFullwidthAlphabets() }
        case Int(UnicodeCharactersToAJMacros_Tag): conversion = { $0.stringByReplacingUnicodeCharactersWithAjMacros() }
        case Int(AJMacrosToUnicodeCharacters_Tag): conversion = { $0.stringByReplacingAjMacrosWithUnicodeCharacters() }
        case Int(UnicodeCharactersToUTF_Tag): conversion = { $0.stringByReplacingUnicodeCharactersWithUTF() }
        case Int(UTFToUnicodeCharacters_Tag): conversion = { $0.stringByReplacingUTFWithUnicodeCharacters() }
        case Int(FullwidthQuotesToHalfwidthQuotes_Tag): conversion = { $0.stringByReplacingFullwidthQuotesWithHalfwidthQuotes() }
        default:
            NSSound.beep()
            return
        }
        _ = convertSelection(using: conversion, actionName: sender.title)
    }

    @IBAction func normalizeSelectedString(_ sender: NSMenuItem) {
        let conversion: (String) -> String
        switch sender.tag {
        case Int(NFC_Tag): conversion = { $0.precomposedStringWithCanonicalMapping }
        case Int(Modified_NFC_Tag): conversion = { $0.normalizedStringWithModifiedNFC() }
        case Int(NFD_Tag): conversion = { $0.decomposedStringWithCanonicalMapping }
        case Int(Modified_NFD_Tag): conversion = { $0.normalizedStringWithModifiedNFD() }
        case Int(NFKC_Tag): conversion = { $0.precomposedStringWithCompatibilityMapping }
        case Int(NFKD_Tag): conversion = { $0.decomposedStringWithCompatibilityMapping }
        case Int(NFKC_CF_Tag): conversion = { $0.normalizedStringWithNFKC_CF() }
        default:
            NSSound.beep()
            return
        }
        // The result looks the same as before, so show what the selection now contains.
        if convertSelection(using: conversion, actionName: sender.title) { showCharacterInfo(nil) }
    }

    @IBAction func insertNewpage(_ sender: NSMenuItem) {
        let textToInsert = "\\newpage\n\n"
        let actionName = localizedString("Insert Newpage")
        let currentRange = selectedRange
        let oldString = string.substring(with: currentRange)

        replaceCharacters(in: currentRange, with: textToInsert)
        registerUndo(with: oldString, location: UInt(currentRange.location), length: UInt(textToInsert.nsLength), key: actionName)
        colorizeText()
    }

    override func insertNewline(_ sender: Any?) {
        let autoIndent = controller.currentProfile().boolForKey(AutoIndentKey)

        if autoIndent {
            let indentString = indentStringForCurrentLocation()
            super.insertNewline(sender)
            insertText(indentString, replacementRange: selectedRange)
        } else {
            super.insertNewline(sender)
        }
    }

    func indentStringForCurrentLocation() -> String {
        let selectedRange = self.selectedRange
        let stringToCurrentLocation = "\n" + string.substring(to: selectedRange.location)
        let regex = try? NSRegularExpression(pattern: "\\n([ \t]*)[^\\n]*$", options: [])
        let match = regex?.firstMatch(in: stringToCurrentLocation, options: [], range: NSRange(location: 0, length: stringToCurrentLocation.nsLength))
        guard let match else { return "" }
        return stringToCurrentLocation.substring(with: match.range(at: 1))
    }

    override func selectionRange(
        forProposedRange proposedSelRange: NSRange,
        granularity: NSSelectionGranularity
    ) -> NSRange {
        let textString = string

        var replacementRange = super.selectionRange(forProposedRange: proposedSelRange, granularity: granularity)
        let makeatletterEnabled = controller?.currentProfile().boolForKey(MakeatletterEnabledKey) ?? true
        let backslash: unichar = 0x5c

        if granularity == .selectByWord {
            if replacementRange.location < textString.length {
                let c = textString.character(at: replacementRange.location)
                if c != "{".utf16.first! && c != "(".utf16.first! && c != "[".utf16.first!
                    && c != "<".utf16.first! && c != " ".utf16.first! {
                    var flag = false
                    repeat {
                        if replacementRange.location >= 1 {
                            let prev = textString.character(at: replacementRange.location - 1)
                            if (prev >= 65 && prev <= 90) || (prev >= 97 && prev <= 122)
                                || (prev == "@".utf16.first! && makeatletterEnabled) {
                                replacementRange.location -= 1
                                replacementRange.length += 1
                                flag = true
                            } else {
                                flag = false
                            }
                        } else {
                            flag = false
                        }
                    } while flag

                    repeat {
                        if replacementRange.location + replacementRange.length < textString.length {
                            let next = textString.character(at: replacementRange.location + replacementRange.length)
                            if (next >= 65 && next <= 90) || (next >= 97 && next <= 122)
                                || (next == "@".utf16.first! && makeatletterEnabled) {
                                replacementRange.length += 1
                                flag = true
                            } else {
                                flag = false
                            }
                        } else {
                            flag = false
                        }
                    } while flag
                }
            }

            if replacementRange.location >= 1,
               textString.character(at: replacementRange.location - 1) == backslash {
                replacementRange.location -= 1
                replacementRange.length += 1
                return replacementRange
            }
        }

        if proposedSelRange.length != 0 || granularity != .selectByWord {
            return replacementRange
        }

        let length = textString.length
        var i = proposedSelRange.location
        guard i < length else { return replacementRange }

        var uchar = textString.character(at: i)

        if uchar == "}".utf16.first! || uchar == ")".utf16.first!
            || uchar == "]".utf16.first! || uchar == ">".utf16.first! {
            let j = i
            let rightpar = uchar
            let leftpar: unichar
            switch rightpar {
            case "}".utf16.first!: leftpar = "{".utf16.first!
            case ")".utf16.first!: leftpar = "(".utf16.first!
            case ">".utf16.first!: leftpar = "<".utf16.first!
            default: leftpar = "[".utf16.first!
            }

            var nestingLevel = 1
            var done = false
            while i > 0 && !done {
                i -= 1
                uchar = textString.character(at: i)
                if uchar == rightpar {
                    nestingLevel += 1
                } else if uchar == leftpar {
                    nestingLevel -= 1
                }
                if nestingLevel == 0 {
                    done = true
                    replacementRange = NSRange(location: i, length: j - i + 1)
                }
            }
        } else if uchar == "{".utf16.first! || uchar == "(".utf16.first!
            || uchar == "[".utf16.first! || uchar == "<".utf16.first! {
            let j = i
            let leftpar = uchar
            let rightpar: unichar
            switch leftpar {
            case "{".utf16.first!: rightpar = "}".utf16.first!
            case "(".utf16.first!: rightpar = ")".utf16.first!
            case "<".utf16.first!: rightpar = ">".utf16.first!
            default: rightpar = "]".utf16.first!
            }

            var nestingLevel = 1
            var done = false
            while i < length - 1 && !done {
                i += 1
                uchar = textString.character(at: i)
                if uchar == leftpar {
                    nestingLevel += 1
                } else if uchar == rightpar {
                    nestingLevel -= 1
                }
                if nestingLevel == 0 {
                    done = true
                    replacementRange = NSRange(location: j, length: i - j + 1)
                }
            }
        }

        return replacementRange
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        var types = super.readablePasteboardTypes
        types.append(.pdf)
        return types
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        if dragging {
            NSColor.selectedControlColor.set()
            let path = NSBezierPath(rect: dirtyRect)
            path.lineWidth = 2.0
            path.stroke()
        }
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        true
    }

    private func filelist(in info: any NSDraggingInfo) -> [String] {
        info.draggingPasteboard.propertyList(forType: legacyFilenamesType) as? [String] ?? []
    }

    /// Whether the Option key is down: files dropped with it are inserted as TeX code (issue #92).
    var optionKeyIsDown: Bool {
        NSEvent.modifierFlags.contains(.option)
    }

    /// The files of a drag that are inserted as TeX code: the Option key is down, this view can be edited, and every
    /// dragged item is a file (not a folder) that exists. nil when the drag is not such an insertion (issue #92).
    private func filesToInsert(_ info: any NSDraggingInfo) -> [String]? {
        guard optionKeyIsDown, isEditable else { return nil }
        let files = filelist(in: info).map(resolvedDropPath)
        guard !files.isEmpty,
              files.allSatisfy({ FileManager.default.fileExists(atPath: $0) && !FileManager.default.isDirectory(atPath: $0) })
        else { return nil }
        return files
    }

    /// What a drop would do without the Option key: restore the source from a PDF of TeX2img, or read one file
    /// (only in the source view). Decided once, when the drag enters.
    private var importDragOperation: NSDragOperation = []

    private func importOperation(for sender: any NSDraggingInfo) -> NSDragOperation {
        guard self === controller.sourceTextView else { return [] }

        let pboard = sender.draggingPasteboard

        if pboard.types?.contains(.pdf) == true {
            guard let data = pboard.data(forType: .pdf),
                  let doc = PDFDocument(data: data),
                  let page = doc.page(at: 0) else { return [] }

            for annotation in page.annotations where Utility.isTeX2imgAnnotation(annotation) {
                return .copy
            }
            return []
        }

        let draggedFiles = filelist(in: sender)
        guard draggedFiles.count == 1 else { return [] }

        let draggedFilePath = draggedFiles[0]
        let fileURL = URL(fileURLWithPath: draggedFilePath)
        guard FileManager.default.fileExists(atPath: draggedFilePath) else { return [] }
        guard !FileManager.default.isDirectory(atPath: draggedFilePath) else { return [] }

        // An extension in capitals (IMAGE.PNG, FIG.PDF) is read too, as the Open panel of File › Import… reads it.
        let ext = fileURL.pathExtension
        guard importExtensions.contains(ext.lowercased()) else { return [] }

        return .copy
    }

    /// The operation of the drag as it is now: an insertion while the Option key is down (the insertion point follows
    /// the mouse, as in TeXShop), otherwise what was decided when the drag entered.
    private func updateDragOperation(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation: NSDragOperation
        if filesToInsert(sender) != nil {
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            if selectedRange != NSRange(location: index, length: 0) {
                setSelectedRange(NSRange(location: index, length: 0))
            }
            operation = .copy
        } else {
            operation = importDragOperation
        }
        if draggingState != !operation.isEmpty {
            draggingState = !operation.isEmpty
        }
        return operation
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        importDragOperation = importOperation(for: sender)
        return updateDragOperation(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        draggingState = false
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        updateDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if let files = filesToInsert(sender) {
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            insertDroppedFiles(files, at: index)
            return true
        }
        // A drop that is no longer an insertion (the Option key released, or a file gone) reads only what a drop
        // without the Option key would read.
        guard !importOperation(for: sender).isEmpty else {
            draggingState = false
            return false
        }

        let pboard = sender.draggingPasteboard

        if pboard.types?.contains(.pdf) == true {
            guard let data = pboard.data(forType: .pdf),
                  let doc = PDFDocument(data: data) else { return false }
            dropDelegate?.textViewDroppedFile(doc)
        } else {
            guard let file = filelist(in: sender).first else { return false }
            dropDelegate?.textViewDroppedFile(file)
        }
        return true
    }

    /// Inserts the TeX code for dropped files at a character index, as one change that one Undo takes back, and puts
    /// the insertion point after it (issue #92).
    func insertDroppedFiles(_ files: [String], at index: Int) {
        let text = droppedFilesInsertionText(files)
        let range = NSRange(location: min(max(index, 0), string.nsLength), length: 0)
        window?.makeFirstResponder(self)
        breakUndoCoalescing()
        if shouldChangeText(in: range, replacementString: text) {
            replaceCharacters(in: range, with: text)
            didChangeText()
            setSelectedRange(NSRange(location: range.location + text.nsLength, length: 0))
        }
        colorizeText()
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        draggingState = false
    }

    var draggingState: Bool {
        get { dragging }
        set { setDraggingState(newValue) }
    }

    deinit {
        notificationObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func setDraggingState(_ draggingState: Bool) {
        if draggingState {
            dragging = true
            currentDragOperation = .copy
        } else {
            dragging = false
            currentDragOperation = []
        }
        needsDisplay = true
    }
}
