import Foundation

/// The parts of a source that syntax coloring colors, as the source and the sample of a theme in Settings color them
/// (TeXTextView.colorizeText, ThemeSamplePreview): fullwidth letters, digits and symbols when they are highlighted, the
/// braces and dollar signs, comments to the end of their line, and commands, which begin with a backslash or a yen sign.
enum SourceSyntax {
    enum Kind {
        case fullwidth, marker, comment, command
    }

    /// A letter of the name of a command: A–Z, a–z, and @ when \makeatletter is on in Settings.
    static func isCommandCharacter(_ c: unichar, atIsLetter: Bool) -> Bool {
        if c >= 65 && c <= 90 { return true }
        if c >= 97 && c <= 122 { return true }
        return c == 64 && atIsLetter
    }

    /// Calls `found` for each part of `text` from `start` to `end` (whole lines) that is colored, in order.
    static func scan(_ text: NSString, from start: Int, to end: Int, fullwidth: Bool, atIsLetter: Bool,
                     _ found: (Kind, NSRange) -> Void) {
        var location = start
        while location < end {
            let character = text.character(at: location)
            if fullwidth, ThemeLibrary.isHighlightedFullwidthCharacter(character) {
                // Fullwidth letters, digits and symbols are easily mistaken for ASCII (TeXShop 5.60).
                found(.fullwidth, NSRange(location: location, length: 1))
                location += 1
            } else if character == 0x7B || character == 0x7D || character == 0x24 {
                found(.marker, NSRange(location: location, length: 1))
                location += 1
            } else if character == 0x25 {
                var lineEnd = 0
                text.getLineStart(nil, end: nil, contentsEnd: &lineEnd, for: NSRange(location: location, length: 1))
                found(.comment, NSRange(location: location, length: lineEnd - location))
                location = lineEnd
            } else if character == 0x5C || character == 0x00A5 {
                let begin = location
                location += 1
                if location < end, !isCommandCharacter(text.character(at: location), atIsLetter: atIsLetter) {
                    location += 1
                } else {
                    while location < end, isCommandCharacter(text.character(at: location), atIsLetter: atIsLetter) {
                        location += 1
                    }
                }
                found(.command, NSRange(location: begin, length: location - begin))
            } else {
                location += 1
            }
        }
    }
}
