import AppKit
import Foundation

extension NSAttributedString.Key {
    /// Marks the characters that have the fullwidth background of the theme, so that it can be removed without
    /// removing another background of the same color (the highlight of enclosed contents, say).
    static let fullwidthBackgroundMark = NSAttributedString.Key("TeX2imgFullwidthBackground")
}

extension TeXTextView {
    /// The characters of the lines shown in the view; the text outside is laid out and colored when it is scrolled into view.
    var visibleCharacterRange: NSRange {
        let length = (string as NSString).length
        guard let layoutManager, let textContainer, window != nil, !visibleRect.isEmpty else { return NSRange(location: 0, length: 0) }
        var rect = visibleRect
        rect.origin.x -= textContainerOrigin.x
        rect.origin.y -= textContainerOrigin.y
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return NSIntersectionRange(characters, NSRange(location: 0, length: length))
    }

    /// Colors the given characters, or the visible ones, line by line (TeXShop colors the visible area only).
    /// Text being composed with an input method (marked text) is not colored: every keystroke can resize the
    /// view, and coloring then would recolor the visible text each time and color the composed text itself.
    /// Coloring waits, and colorAfterMarkedTextEnds colors the visible text once the composed text is
    /// committed or removed (TeXShop 5.60). A request for given characters (the whole text, after the switch of
    /// fullwidth letters or the theme changed) colors the whole text then: the text may have moved meanwhile.
    func colorizeText(range requested: NSRange? = nil) {
        // Not inside itself: the layout of the lines being colored can resize the view, whose notification asks for
        // coloring again, and so on, without end in a long source. What was asked meanwhile is colored afterwards.
        if coloring {
            if requested != nil || coloringAskedWhileColoring == nil {
                coloringAskedWhileColoring = .some(requested.map { _ in NSRange(location: 0, length: (string as NSString).length) })
            }
            return
        }
        coloring = true
        colorizeTextNow(range: requested)
        coloring = false
        if let asked = coloringAskedWhileColoring {
            coloringAskedWhileColoring = nil
            DispatchQueue.main.async { [weak self] in
                // The whole text when that was asked (the text may have changed since), otherwise the lines then in view.
                self?.colorizeText(range: asked.map { _ in NSRange(location: 0, length: (self?.string as NSString?)?.length ?? 0) })
            }
        }
    }

    private func colorizeTextNow(range requested: NSRange?) {
        if waitsForMarkedText() {
            if requested != nil { coloringWaitsForEntireText = true }
            return
        }
        guard let controller else { return }
        let profile = controller.currentProfile()

        let commandColorAttribute: [NSAttributedString.Key: Any] = [
            .foregroundColor: UtilityG.commandColor(inProfile: profile),
        ]
        let commentColorAttribute: [NSAttributedString.Key: Any] = [
            .foregroundColor: UtilityG.commentColor(inProfile: profile),
        ]
        let braceColorAttribute: [NSAttributedString.Key: Any] = [
            .foregroundColor: UtilityG.braceColor(inProfile: profile),
        ]
        let fullwidthAttributes = UtilityG.fullwidthAttributes(inProfile: profile)

        guard let layoutManager else { return }
        let textString = string as NSString
        let length = textString.length
        let range = NSIntersectionRange(requested ?? visibleCharacterRange, NSRange(location: 0, length: length))
        guard length > 0, range.location < length else { return }

        var aLineStart: Int = 0
        var aLineEnd: Int = 0
        textString.getLineStart(&aLineStart, end: &aLineEnd, contentsEnd: nil, for: range)

        let colorRange = NSRange(location: aLineStart, length: aLineEnd - aLineStart)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: colorRange)
        // The background of fullwidth letters goes with their color: a character that is now in a comment (a deleted
        // line end joined it to one) has none. Other backgrounds, such as that of enclosed contents, stay.
        removeFullwidthBackground(in: colorRange)

        // The parts colored are those of the sample of a theme in Settings too (SourceSyntax).
        let atIsLetter = controller.makeatletterEnabledCheckBox.state == .on
        SourceSyntax.scan(textString, from: aLineStart, to: aLineEnd, fullwidth: fullwidthAttributes != nil, atIsLetter: atIsLetter) { kind, range in
            switch kind {
            case .fullwidth:
                guard let fullwidthAttributes else { return }
                layoutManager.addTemporaryAttributes(fullwidthAttributes, forCharacterRange: range)
                if fullwidthAttributes[.backgroundColor] != nil {
                    layoutManager.addTemporaryAttribute(.fullwidthBackgroundMark, value: true, forCharacterRange: range)
                }
            case .marker: layoutManager.addTemporaryAttributes(braceColorAttribute, forCharacterRange: range)
            case .comment: layoutManager.addTemporaryAttributes(commentColorAttribute, forCharacterRange: range)
            case .command: layoutManager.addTemporaryAttributes(commandColorAttribute, forCharacterRange: range)
            }
        }

        // The brace highlight is given when the selection changes, which NSTextView reports before the didChangeText
        // of the edit; the coloring after an edit gives it again, so that a typed brace stays highlighted. One that was
        // to be removed while text was composed is removed now.
        if braceHighlightResetPending {
            braceHighlightResetPending = false
            braceHighlighting = false
            highlightedBraceRanges = []
        }
        if braceHighlighting {
            // The color of the current theme and appearance, also when they changed while the braces are highlighted.
            let highlight: [NSAttributedString.Key: Any] = [.foregroundColor: UtilityG.highlightedBraceColor(inProfile: profile)]
            for braceRange in highlightedBraceRanges where NSMaxRange(braceRange) <= length {
                layoutManager.addTemporaryAttributes(highlight, forCharacterRange: braceRange)
            }
        }
        // The fullwidth characters inside highlighted enclosed contents were just given their own background; the
        // highlight is the background there while it lasts.
        if contentHighlighting, let contentRange = highlightedContentRange, NSMaxRange(contentRange) <= length {
            applyContentHighlight(contentRange, profile: profile)
        }
    }

    /// Colors every line, also those out of view (the switch of fullwidth letters and symbols changed).
    func colorizeEntireText() {
        colorizeText(range: NSRange(location: 0, length: (string as NSString).length))
    }

    /// After the theme or one of its colors changed: every line is colored in the new colors, and the highlights of
    /// the braces and of the enclosed contents stay, drawn in the new colors.
    func recolorForThemeChange() {
        applyThemeColors()
        colorizeEntireText()
    }

    /// Gives the view the text, background, cursor and selection colors of the theme for the current appearance; a
    /// source that cannot be edited (input from a file) has its text halfway to the background, readable on a dark
    /// theme in a light appearance too (the system's disabled text color is drawn for the appearance, not the theme). Called when the theme, its colors,
    /// the appearance or the profile changes, and when the source is enabled or disabled, not by the coloring: giving
    /// the view its text color lays the whole text out again, which resizes the view and asks for coloring again
    /// (TeXShop sets these colors only when the theme or a setting changes, too).
    func applyThemeColors() {
        guard let controller else { return }
        let profile = controller.currentProfile()
        appliedThemeColors = themeColors(inProfile: profile)
        let foreground = UtilityG.foregroundColor(inProfile: profile)
        let background = UtilityG.backgroundColor(inProfile: profile)
        textColor = isEditable ? foreground : Self.disabledTextColor(foreground, on: background)
        // A background flash under way (a brace without a partner was typed) ends with its own timer, in the new color.
        if !backgroundFlashing {
            backgroundColor = background
        }
        insertionPointColor = UtilityG.cursorColor(inProfile: profile)
        ThemeSystemColor.setSelectionColor(UtilityG.selectionColor(inProfile: profile), of: self)
    }

    /// Every color of the themes of both appearances that the view or its coloring draws, as read now: a system color is
    /// not equal to a fixed color of the same value.
    private func themeColors(inProfile profile: Profile) -> [NSObject] {
        let light = profile.stringForKey(LightThemeKey), dark = profile.stringForKey(DarkThemeKey)
        return [false, true].flatMap { isDark -> [NSObject] in
            var colors: [NSObject] = ThemeRole.allCases.map { ThemeLibrary.shared.color($0, lightTitle: light, darkTitle: dark, dark: isDark) }
            colors.append((ThemeLibrary.shared.fullwidthAttributes(lightTitle: light, darkTitle: dark, dark: isDark) ?? [:]) as NSDictionary)
            return colors
        }
    }

    /// True when the theme's colors are not those applyThemeColors gave last.
    func themeChangedSinceApplied() -> Bool {
        guard let controller else { return false }
        return appliedThemeColors != themeColors(inProfile: controller.currentProfile())
    }

    /// The text color of a source that cannot be edited: halfway from the theme's text color to its background.
    static func disabledTextColor(_ foreground: NSColor, on background: NSColor) -> NSColor {
        guard let text = foreground.usingColorSpace(.sRGB), let ground = background.usingColorSpace(.sRGB)?.withAlphaComponent(1),
              let blended = text.blended(withFraction: 0.5, of: ground) else { return .disabledControlTextColor }
        return blended
    }

    /// Removes the fullwidth backgrounds that the coloring gave (marked with fullwidthBackgroundMark); other
    /// backgrounds stay, whatever their colors.
    private func removeFullwidthBackground(in range: NSRange) {
        guard let layoutManager else { return }
        var location = range.location
        while location < NSMaxRange(range) {
            var effective = NSRange(location: 0, length: 0)
            let mark = layoutManager.temporaryAttribute(.fullwidthBackgroundMark, atCharacterIndex: location, longestEffectiveRange: &effective, in: range)
            let end = max(NSMaxRange(effective), location + 1)
            if mark != nil {
                let marked = NSRange(location: location, length: end - location)
                layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: marked)
                layoutManager.removeTemporaryAttribute(.fullwidthBackgroundMark, forCharacterRange: marked)
            }
            location = end
        }
    }

    func resetBackgroundColor(_ sender: Any?) {
        layoutManager?.removeTemporaryAttribute(
            .backgroundColor,
            forCharacterRange: NSRange(location: 0, length: textStorage?.length ?? 0)
        )
        layoutManager?.removeTemporaryAttribute(.fullwidthBackgroundMark, forCharacterRange: NSRange(location: 0, length: textStorage?.length ?? 0))
        contentHighlighting = false
        highlightedContentRange = nil
        // The background of fullwidth letters and symbols belongs to the theme, not to a highlight. It is given where
        // colorizeText gives it: not in comments, nor as the character of a command.
        guard let controller, let layoutManager, let text = textStorage?.string as NSString?,
              let background = UtilityG.fullwidthAttributes(inProfile: controller.currentProfile())?[.backgroundColor] else { return }
        var location = 0
        while location < text.length {
            let character = text.character(at: location)
            if ThemeLibrary.isHighlightedFullwidthCharacter(character) {
                layoutManager.addTemporaryAttributes([.backgroundColor: background, .fullwidthBackgroundMark: true],
                                                     forCharacterRange: NSRange(location: location, length: 1))
                location += 1
            } else if character == "%".utf16.first! {
                var end = 0
                text.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 1))
                location = max(end, location + 1)
            } else if character == "\\".utf16.first! || character == 0x00a5 {
                location += 1
                if location < text.length, !isValidTeXCommandChar(text.character(at: location)) {
                    location += 1
                } else {
                    while location < text.length, isValidTeXCommandChar(text.character(at: location)) { location += 1 }
                }
            } else {
                location += 1
            }
        }
    }

    /// True while text is being composed; the coloring asked for is then done by colorAfterMarkedTextEnds.
    func waitsForMarkedText() -> Bool {
        guard hasMarkedText() else { return false }
        coloringWaitsForMarkedText = true
        return true
    }

    /// Called when the selection changes, as it does whenever composed text changes, is committed or is
    /// removed. It looks again once AppKit has finished with the keystroke.
    func colorAfterMarkedTextEnds() {
        guard coloringWaitsForMarkedText else { return }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(colorWaitingForMarkedText), object: nil)
        perform(#selector(colorWaitingForMarkedText), with: nil, afterDelay: 0)
    }

    @objc private func colorWaitingForMarkedText() {
        guard coloringWaitsForMarkedText, !hasMarkedText() else { return }
        coloringWaitsForMarkedText = false
        if coloringWaitsForEntireText {
            coloringWaitsForEntireText = false
            colorizeEntireText()
        } else {
            colorizeText()
        }
    }

    private func resetHighlight(_ sender: Any?) {
        // While text is composed, the brace highlight stays and nothing is colored. The change of the
        // selection that commits or removes the composed text colors the visible text again.
        if waitsForMarkedText() {
            braceHighlightResetPending = true
            return
        }
        braceHighlightResetPending = false
        highlightedBraceRanges = []
        colorizeText()
        braceHighlighting = false
    }

    private func showIndicator(_ range: NSRange) {
        showFindIndicator(for: range)
    }

    private func resetBackgroundColorOfTextView(_ sender: Any?) {
        backgroundColor = UtilityG.backgroundColor(inProfile: controller.currentProfile())
    }

    private func highlightContent(_ range: NSRange) {
        contentHighlighting = true
        highlightedContentRange = range
        applyContentHighlight(range, profile: controller.currentProfile())
    }

    private func applyContentHighlight(_ range: NSRange, profile: Profile) {
        layoutManager?.addTemporaryAttributes(
            [.backgroundColor: UtilityG.enclosedContentBackgroundColor(inProfile: profile)],
            forCharacterRange: range
        )
        // The background there is now the highlight's, also on fullwidth characters.
        layoutManager?.removeTemporaryAttribute(.fullwidthBackgroundMark, forCharacterRange: range)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        colorAfterMarkedTextEnds()
        guard let layoutManager else { return }
        let profile = controller.currentProfile()

        if contentHighlighting {
            DispatchQueue.main.async { [weak self] in
                self?.resetBackgroundColor(nil)
            }
        }

        let highlightPattern = SOLID

        if highlightPattern == SOLID || braceHighlighting {
            resetHighlight(nil)
        }

        let highlightAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: UtilityG.highlightedBraceColor(inProfile: profile)]
        highlightBracesColorDict = highlightAttributes
        let braceCharList: [unichar] = [0x0028, 0x0029, 0x005B, 0x005D, 0x007B, 0x007D, 0x003C, 0x003E]

        guard let theString = textStorage?.string as NSString? else { return }
        let theStringLength = theString.length
        guard theStringLength > 0 else { return }

        // No brace is highlighted while text is composed with an input method. The place before the composed text is
        // kept as the last one, so that a committed brace is highlighted as a typed one (the cursor moved by one).
        if hasMarkedText() {
            let marked = markedRange()
            lastCursorLocation = UInt(max(marked.location, 0))
            lastStringLength = UInt(max(theStringLength - marked.length, 0))
            return
        }

        let theSelectedRange = selectedRange
        let theLocation = theSelectedRange.location
        let theDifference = theLocation - Int(lastCursorLocation)
        lastCursorLocation = UInt(theLocation)

        if theStringLength - Int(lastStringLength) == -1 {
            lastStringLength = UInt(theStringLength)
            return
        }
        lastStringLength = UInt(theStringLength)

        if theDifference != 1 && theDifference != -1 { return }

        var checkLocation = theLocation
        if theDifference == 1 {
            checkLocation -= 1
        }

        if checkLocation == theStringLength { return }
        let originalLocation = checkLocation

        let checkBrace = profile.boolForKey(CheckBraceKey)
        let checkBracket = profile.boolForKey(CheckBracketKey)
        let checkSquareBracket = profile.boolForKey(CheckSquareBracketKey)
        let checkParen = profile.boolForKey(CheckParenKey)

        let theUnichar = theString.character(at: checkLocation)
        let previousChar: unichar = checkLocation > 0 ? theString.character(at: checkLocation - 1) : 0
        let notCS = previousChar != "\\".utf16.first! && previousChar != 0x00a5

        let theBraceChar: unichar
        let inc: Int
        let theCurChar = theUnichar

        switch theUnichar {
        case ")".utf16.first! where checkParen && notCS:
            theBraceChar = braceCharList[0]
            inc = -1
        case "(".utf16.first! where checkParen && notCS:
            theBraceChar = braceCharList[1]
            inc = 1
        case "]".utf16.first! where checkSquareBracket && notCS:
            theBraceChar = braceCharList[2]
            inc = -1
        case "[".utf16.first! where checkSquareBracket && notCS:
            theBraceChar = braceCharList[3]
            inc = 1
        case "}".utf16.first! where checkBrace && notCS:
            theBraceChar = braceCharList[4]
            inc = -1
        case "{".utf16.first! where checkBrace && notCS:
            theBraceChar = braceCharList[5]
            inc = 1
        case ">".utf16.first! where checkBracket && notCS:
            theBraceChar = braceCharList[6]
            inc = -1
        case "<".utf16.first! where checkBracket && notCS:
            theBraceChar = braceCharList[7]
            inc = 1
        default:
            return
        }

        var location = checkLocation
        var skipMatchingBrace = 0

        while true {
            location += inc
            guard location >= 0 && location < theStringLength else { break }
            // A far or missing partner does not stall cursor movement in long sources (TeXShop 5.60).
            if abs(location - checkLocation) > 2_000_000 { return }
            let uchar = theString.character(at: location)
            let prev = location > 0 ? theString.character(at: location - 1) : 0
            let notControlSequence = prev != "\\".utf16.first! && prev != 0x00a5

            if uchar == theBraceChar && notControlSequence {
                if skipMatchingBrace == 0 {
                    if highlightPattern != NOHIGHLIGHT {
                        braceHighlighting = true
                        braceHighlightResetPending = false
                        highlightedBraceRanges = [NSRange(location: location, length: 1), NSRange(location: originalLocation, length: 1)]
                        layoutManager.addTemporaryAttributes(
                            highlightAttributes,
                            forCharacterRange: NSRange(location: location, length: 1)
                        )
                        layoutManager.addTemporaryAttributes(
                            highlightAttributes,
                            forCharacterRange: NSRange(location: originalLocation, length: 1)
                        )
                        display()
                    }

                    if profile.boolForKey(HighlightContentKey) {
                        let contentRange = NSRange(
                            location: min(originalLocation, location),
                            length: abs(originalLocation - location) + 1
                        )
                        DispatchQueue.main.async { [weak self] in
                            self?.highlightContent(contentRange)
                        }
                    }

                    if !autoCompleting, profile.boolForKey(FlashInMovingKey) {
                        DispatchQueue.main.async { [weak self] in
                            self?.showIndicator(NSRange(location: location, length: 1))
                        }
                    }

                    if highlightPattern == FLASH {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
                            self?.resetHighlight(nil)
                        }
                    }
                    return
                }
                skipMatchingBrace += inc
            } else if uchar == theCurChar && notControlSequence {
                skipMatchingBrace -= inc
            }
        }

        if profile.boolForKey(BeepKey) {
            NSSound.beep()
        }
        if profile.boolForKey(FlashBackgroundKey) {
            backgroundFlashGeneration += 1
            let generation = backgroundFlashGeneration
            backgroundFlashing = true
            backgroundColor = UtilityG.flashingBackgroundColor(inProfile: profile)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                // A later flash keeps its own 0.2 s.
                guard let self, generation == self.backgroundFlashGeneration else { return }
                self.backgroundFlashing = false
                self.resetBackgroundColorOfTextView(nil)
            }
        }
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        // A read-only source (input from a file) is not changed by the color palette, conversions and so on.
        guard super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) || replacingEntireContents else {
            return false
        }

        guard let replacementString, replacementString.nsLength == 1 else { return true }

        guard let rightpar = replacementString.utf16.first else { return true }
        let profile = controller.currentProfile()
        let highlightPattern = SOLID
        let checkBrace = profile.boolForKey(CheckBraceKey)
        let checkBracket = profile.boolForKey(CheckBracketKey)
        let checkSquareBracket = profile.boolForKey(CheckSquareBracketKey)
        let checkParen = profile.boolForKey(CheckParenKey)

        guard highlightPattern != NOHIGHLIGHT else { return true }

        let isClosingBrace = (rightpar == "}".utf16.first! && checkBrace)
            || (rightpar == ")".utf16.first! && checkParen)
            || (rightpar == ">".utf16.first! && checkBracket)
            || (rightpar == "]".utf16.first! && checkSquareBracket)
        guard isClosingBrace else { return true }

        let leftpar: unichar
        switch rightpar {
        case "}".utf16.first!: leftpar = "{".utf16.first!
        case ")".utf16.first!: leftpar = "(".utf16.first!
        case ">".utf16.first!: leftpar = "<".utf16.first!
        default: leftpar = "[".utf16.first!
        }

        let textString = string
        var i = affectedCharRange.location
        var j = 1
        var count = 1

        let prevAtStart: unichar = i > 0 ? textString.character(at: i - 1) : 0
        guard prevAtStart != "\\".utf16.first! && prevAtStart != 0x00a5 else { return true }

        while i > 0 && j < 5000 {
            i -= 1
            j += 1
            let uchar = textString.character(at: i)
            let prev = i > 0 ? textString.character(at: i - 1) : 0
            let notCS = prev != "\\".utf16.first! && prev != 0x00a5
            if uchar == rightpar && notCS {
                count += 1
            } else if uchar == leftpar && notCS {
                count -= 1
            }
            if count == 0 {
                let matchRange = NSRange(location: i, length: 1)
                DispatchQueue.main.async { [weak self] in
                    self?.showIndicator(matchRange)
                }
                break
            }
        }

        return true
    }
}
