/*
 ==============================================================================
 MyGlyphPopoverController
 Created on 2015-08-10 by Yusuke Terada
 ------------------------------------------------------------------------------

 This program is free software; you can redistribute it and/or modify it under
 the terms of the GNU General Public License as published by the Free Software
 Foundation; either version 2 of the License, or (at your option) any later
 version.

 This program is distributed in the hope that it will be useful, but WITHOUT
 ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
 FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

 You should have received a copy of the GNU General Public License along with
 this program; if not, write to the Free Software Foundation, Inc., 59 Temple
 Place - Suite 330, Boston, MA  02111-1307, USA.

 ==============================================================================
 */
// Character Info. The first version of this popover (2014) was based on CEGlyphPopoverController
// by 1024jp (GPL-2.0-or-later). The file was written anew for TeXShop 6.00 in 2026 and ported to TeX2img.

// The popover of Character Info: what Unicode says about the selected character, or the numbers and code points
// of a longer selection.
//
// One character (a grapheme cluster) is shown as a card: its glyph large on the left; on the right its Unicode name
// and a table of its code point, block, general category and the Unicode version that added it. Everything comes
// from ICU; block names come in the language of the interface from UnicodeBlocks, and a click on a translated
// block name shows the name of Unicode and back.
//
// A character of several code points also lists them, each with a disclosure button that shows its own glyph,
// block and category. A base character with a variation selector or an emoji modifier is described as the base
// character, its name followed by the style.
//
// Several characters show their numbers of characters, words and lines (SelectionCounting) and their first 64 code
// points, followed by an ellipsis when there are more.
//
// The view is built in code with stack views and sizes itself to its contents; text is in the system label colors,
// so it reads well in light and dark appearance.
//
// Port of TeXShop's Sources/Panels/TSGlyphPopoverController.m and TSUnicodeBlockNames.m (TeXShop commit 31b79244f).
// Each function, constant and view keeps the name of its counterpart there without the "TS"/"TSInfo" prefix
// (TSCharacterName → characterName, TSInfoColumnWidth → Info.columnWidth, -tableOfCodePoint:… → tableOfCodePoint).
// TeX2img has no status bar: the counts come from SelectionCounting below instead of TSStatusBarCounting.

import AppKit
import CoreText
import Foundation

// MARK: - Layout

private enum Info {
    /// The room between the edge of the popover and its contents.
    static let inset: CGFloat = 15
    /// The widest the column of text beside the glyph grows; longer names and block names wrap inside it.
    static let columnWidth: CGFloat = 320
    /// Between the glyph and the column, between the parts of the column, and inside a table.
    static let glyphGap: CGFloat = 14
    static let partGap: CGFloat = 8
    static let tableRowGap: CGFloat = 3
    static let tableColumnGap: CGFloat = 7
    static let listGap: CGFloat = 5
    /// The glyph of the character: its point size, the smallest and largest box it is drawn in, the room kept
    /// around its ink. A glyph too large for the largest box is drawn smaller, down to the readable size.
    static let glyphPointSize: CGFloat = 54
    static let glyphBoxMinimum: CGFloat = 72
    static let glyphBoxMaximum: CGFloat = 168
    static let glyphPadding: CGFloat = 7
    /// The smallest point size a glyph is drawn in; a longer sequence shows how it begins.
    static let glyphReadableSize: CGFloat = 9
    /// The glyph of one code point in the list of a character made of several.
    static let smallGlyphPointSize: CGFloat = 22
    static let smallGlyphBoxMinimum: CGFloat = 40
    static let smallGlyphBoxMaximum: CGFloat = 64
    /// Text sizes.
    static let nameSize: CGFloat = 14
    static let countsSize: CGFloat = 13
    /// The list of the code points of one character: the height from which it scrolls.
    static let codePointRowsMaximumHeight: CGFloat = 260
    /// The list of code points of several characters: its width, and the height from which it scrolls.
    static let codePointsWidth: CGFloat = 340
    static let codePointsMaximumHeight: CGFloat = 220
    /// Code points listed, for several characters and for one character made of several; an ellipsis follows when
    /// there are more, for one character with their number. The list is kept short so that it is made at once.
    static let codePointsShown = 64
    /// The frame of the "deprecated" badge.
    static let badgeRadius: CGFloat = 4
    static let badgeHorizontalPadding: CGFloat = 5
    static let badgeVerticalPadding: CGFloat = 1
    /// The gray label that stands in place of the name of a character made of several code points, and its size of text.
    static let tagRadius: CGFloat = 6
    static let tagHorizontalPadding: CGFloat = 8
    static let tagVerticalPadding: CGFloat = 3
    static let tagTextSize: CGFloat = 13

    static var tableFont: NSFont { .systemFont(ofSize: NSFont.smallSystemFontSize) }
    static var codeFont: NSFont { .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular) }
}

// MARK: - What Unicode says about a code point

/// The code points of a string; an unpaired surrogate stands for itself.
private func codePoints(_ string: NSString) -> [UInt32] {
    var codePoints: [UInt32] = []
    let length = string.length
    var i = 0
    while i < length {
        let unit = string.character(at: i)
        var c = UInt32(unit)
        var units = 1
        if UTF16.isLeadSurrogate(unit), i + 1 < length {
            let low = string.character(at: i + 1)
            if UTF16.isTrailSurrogate(low) {
                c = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                units = 2
            }
        }
        codePoints.append(c)
        i += units
    }
    return codePoints
}

/// The first `limit` code points of the ranges of `text`, read in order; `more` tells whether others follow. Only what
/// is listed is read, however long the selection is. A surrogate pair is read within one range.
private func firstCodePoints(_ text: NSString, _ ranges: [NSRange], limit: Int) -> (codePoints: [UInt32], more: Bool) {
    var codePoints: [UInt32] = []
    for range in ranges {
        let end = min(NSMaxRange(range), text.length)
        var i = range.location
        while i < end {
            if codePoints.count == limit { return (codePoints, true) }
            let unit = text.character(at: i)
            var c = UInt32(unit)
            var units = 1
            if UTF16.isLeadSurrogate(unit), i + 1 < end {
                let low = text.character(at: i + 1)
                if UTF16.isTrailSurrogate(low) {
                    c = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                    units = 2
                }
            }
            codePoints.append(c)
            i += units
        }
    }
    return (codePoints, false)
}

/// The string of one code point; empty for a surrogate on its own.
private func string(ofCodePoint c: UInt32) -> String {
    Unicode.Scalar(c).map { String(Character($0)) } ?? ""
}

private func codePointText(_ c: UInt32) -> String {
    String(format: "U+%04X", c)
}

/// "(U+D83D U+DE00)" for a code point outside the Basic Multilingual Plane, nil inside it.
private func surrogatesText(_ c: UInt32) -> String? {
    guard c > 0xFFFF else { return nil }
    let offset = c - 0x10000
    return String(format: "(U+%04X U+%04X)", 0xD800 + (offset >> 10), 0xDC00 + (offset & 0x3FF))
}

/// The symbol of the Control Pictures block that stands for a C0 control character or DELETE, or 0.
private func controlPicture(_ c: UInt32) -> UInt32 {
    if c < 0x20 { return 0x2400 + c }
    if c == 0x7F { return 0x2421 }
    return 0
}

/// The general category of a code point (a UCharCategory value).
private func generalCategory(_ c: UInt32) -> Int32 {
    Int32(u_charType(UChar32(bitPattern: c)))
}

private func icuName(_ c: UInt32, _ choice: UCharNameChoice) -> String? {
    var buffer = [CChar](repeating: 0, count: 256)
    var error = U_ZERO_ERROR
    let length = u_charName(UChar32(bitPattern: c), choice, &buffer, Int32(buffer.count), &error)
    guard error.rawValue <= U_ZERO_ERROR.rawValue, length > 0 else { return nil }
    return String(decoding: buffer[0..<Int(length)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

/// The name of a code point. A corrected name (NameAliases.txt) wins over the original one. Control characters have
/// no name in Unicode: a C0 control or DELETE is named after its symbol in the Control Pictures block ("SYMBOL FOR
/// LINE FEED" gives "LINE FEED"), any other control by the label ICU gives it ("<control-0085>"). Nil for code points
/// that have no name at all (private use, unassigned).
private func characterName(_ c: UInt32) -> String? {
    if let name = icuName(c, U_CHAR_NAME_ALIAS) ?? icuName(c, U_UNICODE_CHAR_NAME) { return name }
    let picture = controlPicture(c)
    let pictureName = picture != 0 ? icuName(picture, U_UNICODE_CHAR_NAME) : nil
    if let pictureName, pictureName.hasPrefix("SYMBOL FOR ") { return String(pictureName.dropFirst("SYMBOL FOR ".count)) }
    if generalCategory(c) == Int32(U_CONTROL_CHAR.rawValue) { return icuName(c, U_EXTENDED_CHAR_NAME) }
    return nil
}

/// "Lowercase Letter (Ll)": the long and short names of the general category, as ICU spells them.
private func categoryText(_ c: UInt32) -> String {
    let category = generalCategory(c)
    let longName = u_getPropertyValueName(UCHAR_GENERAL_CATEGORY, category, U_LONG_PROPERTY_NAME).map { String(cString: $0) } ?? ""
    let shortName = u_getPropertyValueName(UCHAR_GENERAL_CATEGORY, category, U_SHORT_PROPERTY_NAME).map { String(cString: $0) } ?? "?"
    return "\(longName.replacingOccurrences(of: "_", with: " ")) (\(shortName))"
}

/// "Unicode 6.1": the version that added the code point; nil for an unassigned one.
private func versionText(_ c: UInt32) -> String? {
    var age: UVersionInfo = (0, 0, 0, 0)
    u_charAge(UChar32(bitPattern: c), &age)
    guard age.0 != 0 || age.1 != 0 else { return nil }
    var version = [CChar](repeating: 0, count: Int(U_MAX_VERSION_STRING_LENGTH))
    withUnsafePointer(to: &age) { pointer in
        pointer.withMemoryRebound(to: UInt8.self, capacity: 4) { u_versionToString($0, &version) }
    }
    return "Unicode \(String(cString: version))"
}

private func hasBinaryProperty(_ c: UInt32, _ property: UProperty) -> Bool {
    u_hasBinaryProperty(UChar32(bitPattern: c), property) != 0
}

/// Emoji properties the ICU headers of TeX2img (ICU 55) do not name yet; the system's ICU knows them.
private let emojiPresentationProperty = UProperty(rawValue: 58)
private let emojiModifierProperty = UProperty(rawValue: 59)
private let emojiModifierBaseProperty = UProperty(rawValue: 60)
private let regionalIndicatorProperty = UProperty(rawValue: 62)
private let extendedPictographicProperty = UProperty(rawValue: 64)

/// What the second code point of a pair does to the first (`base`): the style a variation selector asks for, or the
/// skin tone of an emoji modifier after an emoji that takes one; nil for anything else.
private func modifierDescription(_ base: UInt32, _ c: UInt32) -> String? {
    if hasBinaryProperty(c, UCHAR_VARIATION_SELECTOR) {
        if c == 0xFE0E { return NSLocalizedString("Text Style", comment: "Character Info: what the variation selector U+FE0E asks for") }
        if c == 0xFE0F { return NSLocalizedString("Emoji Style", comment: "Character Info: what the variation selector U+FE0F asks for") }
        return NSLocalizedString("Variant", comment: "Character Info: what any other variation selector asks for")
    }
    if hasBinaryProperty(c, emojiModifierProperty) && hasBinaryProperty(base, emojiModifierBaseProperty) {
        // The skin tone by the type of the Fitzpatrick scale the modifier is named after ("TYPE-1-2" to "TYPE-6").
        let type = c == 0x1F3FB ? "1\u{2013}2" : String(c - 0x1F3FB + 2)
        return String(format: NSLocalizedString("Fitzpatrick Type %@", comment: "Character Info: the skin tone an emoji modifier gives, by its type of the Fitzpatrick scale"), type)
    }
    return nil
}

/// The text drawn for a character: control characters and SPACE by their symbols in Control Pictures (`pictured` is
/// then true), a combining mark on its own on a dotted circle, anything else as it is.
private func drawnText(_ character: NSString) -> (text: String, pictured: Bool) {
    let codePoints = codePoints(character)
    var drawn = ""
    var every = true
    for c in codePoints {
        let picture = c == 0x20 ? 0x2420 : controlPicture(c)
        drawn += string(ofCodePoint: picture != 0 ? picture : c)
        if picture == 0 { every = false }
    }
    if !every, let first = codePoints.first {
        let category = generalCategory(first)
        if [U_NON_SPACING_MARK, U_ENCLOSING_MARK, U_COMBINING_SPACING_MARK].contains(where: { Int32($0.rawValue) == category }) {
            drawn = "◌" + drawn
        }
    }
    return (drawn, !codePoints.isEmpty && every)
}

// MARK: - Plural forms

/// The locale whose plural rules the counts follow: the language of the interface. The numbers themselves are
/// written as SelectionCounting.formattedNumber writes them.
private func countsLocale() -> Locale {
    var language = Bundle.main.preferredLocalizations.first ?? ""
    if language.isEmpty || language == "Base" { language = "en" }
    return Locale(identifier: language)
}

func countsText(_ counts: MyGlyphPopoverController.Counts) -> String {
    let countsFormat = NSLocalizedString("%1$@ characters, %2$@ words, %3$@ lines", comment: "Character Info: the numbers of several characters")
    return String(format: countsFormat, locale: countsLocale(),
                  SelectionCounting.formattedNumber(counts.characters), SelectionCounting.formattedNumber(counts.words),
                  SelectionCounting.formattedNumber(counts.lines),
                  Int32(clamping: counts.characters), Int32(clamping: counts.words), Int32(clamping: counts.lines))
}

func consistingText(_ count: Int) -> String {
    let consistingFormat = NSLocalizedString("A character consisting of %1$@ code points",
                                             comment: "Character Info: the name line of a character made of several code points")
    return String(format: consistingFormat, locale: countsLocale(), SelectionCounting.formattedNumber(count), Int32(clamping: count))
}

/// The last row of the code points of one character listed in part: how many more there are.
func moreCodePointsText(_ count: Int) -> String {
    let moreFormat = NSLocalizedString("… and %1$@ more code points",
                                       comment: "Character Info: the last row of the code points of a long character, listed in part")
    return String(format: moreFormat, locale: countsLocale(), SelectionCounting.formattedNumber(count), Int32(clamping: count))
}

// MARK: - Counting

/// Characters, words and lines of a selection, counted as TeXShop 6.00's status bar counts them (TSStatusBarCounting).
enum SelectionCounting {
    /// User-perceived characters (CR LF is one).
    static func characters(_ text: NSString, _ range: NSRange) -> Int {
        guard range.length > 0 else { return 0 }
        return (text.substring(with: range) as String).count
    }

    /// Marks and selectors that belong to the character before them, and do not make a word of their own.
    private static func isAttached(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.value >= 0xAD else { return false }
        let properties = scalar.properties
        return properties.isVariationSelector || properties.isGraphemeExtend || properties.isDefaultIgnorableCodePoint
            || properties.generalCategory == .format
    }

    /// An emoji: a presentation emoji or flag, or an emoji drawn as one by a selector, a skin tone or a keycap.
    private static func isEmoji(_ character: Character) -> Bool {
        let scalars = Array(character.unicodeScalars)
        guard let first = scalars.first else { return false }
        let rest = scalars.dropFirst()
        if rest.contains(where: { $0.value == 0xFE0E }) { return false }
        if first.properties.isEmojiPresentation || (0x1F1E6...0x1F1FF).contains(first.value) { return true }
        return first.properties.isEmoji
            && rest.contains { $0.value == 0xFE0F || $0.value == 0x20E3 || $0.properties.isEmojiModifier }
    }

    /// Words as the system finds them, without words made only of marks, and the emoji between them.
    static func words(_ text: NSString, _ range: NSRange) -> Int {
        guard range.length > 0 else { return 0 }
        var count = 0
        var gap = range.location
        func countEmoji(upTo end: Int) {
            guard end > gap else { return }
            count += (text.substring(with: NSRange(location: gap, length: end - gap)) as String).filter(isEmoji).count
        }
        text.enumerateSubstrings(in: range, options: [.byWords, .localized]) { word, wordRange, _, _ in
            countEmoji(upTo: wordRange.location)
            gap = max(gap, NSMaxRange(wordRange))
            if let word, !word.unicodeScalars.allSatisfy(isAttached) { count += 1 }
        }
        countEmoji(upTo: NSMaxRange(range))
        return count
    }

    private static func isLineEnd(_ c: unichar) -> Bool {
        c == 0x0A || c == 0x0D || c == 0x85 || c == 0x2028 || c == 0x2029
    }

    /// How many lines further `to` is than `from` (from <= to), reading only the characters between them. CR LF ends
    /// one line, and a location between them is on the line of the CR: a CR before `from` whose LF is at `from` ends
    /// its line once `to` is past the LF.
    static func linesBetween(_ text: NSString, from: Int, to: Int) -> Int {
        guard to > from else { return 0 }
        var previous: unichar = from > 0 ? text.character(at: from - 1) : 0
        var ends = previous == 0x0D && text.character(at: from) == 0x0A ? 1 : 0
        for index in from..<to {
            let c = text.character(at: index)
            if c == 0x0A && previous == 0x0D {
                // CR LF was counted at its CR.
            } else if c == 0x0D {
                // A CR whose LF is at or after `to` does not end the line yet.
                let followedByLF = index + 1 < text.length && text.character(at: index + 1) == 0x0A
                if !followedByLF || index + 1 < to { ends += 1 }
            } else if isLineEnd(c) {
                ends += 1
            }
            previous = c
        }
        return ends
    }

    /// The number of lines that hold characters of the non-empty ranges, each line counted once. The lines are
    /// numbered from the first selected character, so that only the text from the first range to the end of the last is
    /// read: one character at the end of a long text does not count the text from its start (TeXShop 5bbf37cc4).
    static func selectedLines(_ text: NSString, _ ranges: [NSRange]) -> Int {
        let sorted = ranges.compactMap { range -> NSRange? in
            guard range.length > 0, range.location < text.length else { return nil }
            return NSRange(location: range.location, length: min(NSMaxRange(range), text.length) - range.location)
        }.sorted { $0.location < $1.location }
        guard let firstRange = sorted.first else { return 0 }
        var lines = IndexSet()
        // The line of `point`, counted from the line of the first selected character.
        var point = firstRange.location
        var line = 0
        for range in sorted {
            let first = range.location
            let last = NSMaxRange(range) - 1
            // Ranges may overlap: never step back.
            let firstLine: Int
            if first >= point {
                firstLine = line + linesBetween(text, from: point, to: first)
                point = first
                line = firstLine
            } else {
                firstLine = line - linesBetween(text, from: first, to: point)
            }
            let lastLine = firstLine + linesBetween(text, from: first, to: last)
            if last > point {
                point = last
                line = lastLine
            }
            lines.insert(integersIn: firstLine...lastLine)
        }
        return lines.count
    }

    private static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = .autoupdatingCurrent
        return formatter
    }()

    /// A count with the grouping of the current locale ("1,234"), as TeXShop's status bar writes it.
    static func formattedNumber(_ value: Int) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

// MARK: - Unicode blocks

/// The names of the Unicode blocks: the English name of Blocks.txt from ICU, and the name the Character Viewer of
/// macOS gives it in the language of the interface.
enum UnicodeBlocks {
    /// The names of Blocks.txt of the Unicode Character Database (Unicode 17.0), the English names of the blocks.
    /// ICU names a block by its property value alias ("Latin_1_Supplement"), which matches one of these when
    /// spaces, hyphens, underscores and case are ignored.
    static let names: [String] = [
        "Adlam", "Aegean Numbers", "Ahom", "Alchemical Symbols", "Alphabetic Presentation Forms",
        "Anatolian Hieroglyphs", "Ancient Greek Musical Notation", "Ancient Greek Numbers", "Ancient Symbols",
        "Arabic", "Arabic Extended-A", "Arabic Extended-B", "Arabic Extended-C",
        "Arabic Mathematical Alphabetic Symbols", "Arabic Presentation Forms-A", "Arabic Presentation Forms-B",
        "Arabic Supplement", "Armenian", "Arrows", "Avestan", "Balinese", "Bamum", "Bamum Supplement", "Basic Latin",
        "Bassa Vah", "Batak", "Bengali", "Beria Erfe", "Bhaiksuki", "Block Elements", "Bopomofo", "Bopomofo Extended",
        "Box Drawing", "Brahmi", "Braille Patterns", "Buginese", "Buhid", "Byzantine Musical Symbols", "Carian",
        "Caucasian Albanian", "Chakma", "Cham", "Cherokee", "Cherokee Supplement", "Chess Symbols", "Chorasmian",
        "CJK Compatibility", "CJK Compatibility Forms", "CJK Compatibility Ideographs",
        "CJK Compatibility Ideographs Supplement", "CJK Radicals Supplement", "CJK Strokes",
        "CJK Symbols and Punctuation", "CJK Unified Ideographs", "CJK Unified Ideographs Extension A",
        "CJK Unified Ideographs Extension B", "CJK Unified Ideographs Extension C",
        "CJK Unified Ideographs Extension D", "CJK Unified Ideographs Extension E",
        "CJK Unified Ideographs Extension F", "CJK Unified Ideographs Extension G",
        "CJK Unified Ideographs Extension H", "CJK Unified Ideographs Extension I",
        "CJK Unified Ideographs Extension J", "Combining Diacritical Marks", "Combining Diacritical Marks Extended",
        "Combining Diacritical Marks for Symbols", "Combining Diacritical Marks Supplement", "Combining Half Marks",
        "Common Indic Number Forms", "Control Pictures", "Coptic", "Coptic Epact Numbers", "Counting Rod Numerals",
        "Cuneiform", "Cuneiform Numbers and Punctuation", "Currency Symbols", "Cypriot Syllabary", "Cypro-Minoan",
        "Cyrillic", "Cyrillic Extended-A", "Cyrillic Extended-B", "Cyrillic Extended-C", "Cyrillic Extended-D",
        "Cyrillic Supplement", "Deseret", "Devanagari", "Devanagari Extended", "Devanagari Extended-A", "Dingbats",
        "Dives Akuru", "Dogra", "Domino Tiles", "Duployan", "Early Dynastic Cuneiform",
        "Egyptian Hieroglyph Format Controls", "Egyptian Hieroglyphs", "Egyptian Hieroglyphs Extended-A", "Elbasan",
        "Elymaic", "Emoticons", "Enclosed Alphanumeric Supplement", "Enclosed Alphanumerics",
        "Enclosed CJK Letters and Months", "Enclosed Ideographic Supplement", "Ethiopic", "Ethiopic Extended",
        "Ethiopic Extended-A", "Ethiopic Extended-B", "Ethiopic Supplement", "Garay", "General Punctuation",
        "Geometric Shapes", "Geometric Shapes Extended", "Georgian", "Georgian Extended", "Georgian Supplement",
        "Glagolitic", "Glagolitic Supplement", "Gothic", "Grantha", "Greek and Coptic", "Greek Extended", "Gujarati",
        "Gunjala Gondi", "Gurmukhi", "Gurung Khema", "Halfwidth and Fullwidth Forms", "Hangul Compatibility Jamo",
        "Hangul Jamo", "Hangul Jamo Extended-A", "Hangul Jamo Extended-B", "Hangul Syllables", "Hanifi Rohingya",
        "Hanunoo", "Hatran", "Hebrew", "High Private Use Surrogates", "High Surrogates", "Hiragana",
        "Ideographic Description Characters", "Ideographic Symbols and Punctuation", "Imperial Aramaic",
        "Indic Siyaq Numbers", "Inscriptional Pahlavi", "Inscriptional Parthian", "IPA Extensions", "Javanese",
        "Kaithi", "Kaktovik Numerals", "Kana Extended-A", "Kana Extended-B", "Kana Supplement", "Kanbun",
        "Kangxi Radicals", "Kannada", "Katakana", "Katakana Phonetic Extensions", "Kawi", "Kayah Li", "Kharoshthi",
        "Khitan Small Script", "Khmer", "Khmer Symbols", "Khojki", "Khudawadi", "Kirat Rai", "Lao",
        "Latin Extended Additional", "Latin Extended-A", "Latin Extended-B", "Latin Extended-C", "Latin Extended-D",
        "Latin Extended-E", "Latin Extended-F", "Latin Extended-G", "Latin-1 Supplement", "Lepcha",
        "Letterlike Symbols", "Limbu", "Linear A", "Linear B Ideograms", "Linear B Syllabary", "Lisu",
        "Lisu Supplement", "Low Surrogates", "Lycian", "Lydian", "Mahajani", "Mahjong Tiles", "Makasar", "Malayalam",
        "Mandaic", "Manichaean", "Marchen", "Masaram Gondi", "Mathematical Alphanumeric Symbols",
        "Mathematical Operators", "Mayan Numerals", "Medefaidrin", "Meetei Mayek", "Meetei Mayek Extensions",
        "Mende Kikakui", "Meroitic Cursive", "Meroitic Hieroglyphs", "Miao", "Miscellaneous Mathematical Symbols-A",
        "Miscellaneous Mathematical Symbols-B", "Miscellaneous Symbols", "Miscellaneous Symbols and Arrows",
        "Miscellaneous Symbols and Pictographs", "Miscellaneous Symbols Supplement", "Miscellaneous Technical",
        "Modi", "Modifier Tone Letters", "Mongolian", "Mongolian Supplement", "Mro", "Multani", "Musical Symbols",
        "Myanmar", "Myanmar Extended-A", "Myanmar Extended-B", "Myanmar Extended-C", "Nabataean", "Nag Mundari",
        "Nandinagari", "New Tai Lue", "Newa", "NKo", "Number Forms", "Nushu", "Nyiakeng Puachue Hmong", "Ogham",
        "Ol Chiki", "Ol Onal", "Old Hungarian", "Old Italic", "Old North Arabian", "Old Permic", "Old Persian",
        "Old Sogdian", "Old South Arabian", "Old Turkic", "Old Uyghur", "Optical Character Recognition", "Oriya",
        "Ornamental Dingbats", "Osage", "Osmanya", "Ottoman Siyaq Numbers", "Pahawh Hmong", "Palmyrene",
        "Pau Cin Hau", "Phags-pa", "Phaistos Disc", "Phoenician", "Phonetic Extensions",
        "Phonetic Extensions Supplement", "Playing Cards", "Private Use Area", "Psalter Pahlavi", "Rejang",
        "Rumi Numeral Symbols", "Runic", "Samaritan", "Saurashtra", "Sharada", "Sharada Supplement", "Shavian",
        "Shorthand Format Controls", "Siddham", "Sidetic", "Sinhala", "Sinhala Archaic Numbers",
        "Small Form Variants", "Small Kana Extension", "Sogdian", "Sora Sompeng", "Soyombo",
        "Spacing Modifier Letters", "Specials", "Sundanese", "Sundanese Supplement", "Sunuwar",
        "Superscripts and Subscripts", "Supplemental Arrows-A", "Supplemental Arrows-B", "Supplemental Arrows-C",
        "Supplemental Mathematical Operators", "Supplemental Punctuation", "Supplemental Symbols and Pictographs",
        "Supplementary Private Use Area-A", "Supplementary Private Use Area-B", "Sutton SignWriting", "Syloti Nagri",
        "Symbols and Pictographs Extended-A", "Symbols for Legacy Computing",
        "Symbols for Legacy Computing Supplement", "Syriac", "Syriac Supplement", "Tagalog", "Tagbanwa", "Tags",
        "Tai Le", "Tai Tham", "Tai Viet", "Tai Xuan Jing Symbols", "Tai Yo", "Takri", "Tamil", "Tamil Supplement",
        "Tangsa", "Tangut", "Tangut Components", "Tangut Components Supplement", "Tangut Supplement", "Telugu",
        "Thaana", "Thai", "Tibetan", "Tifinagh", "Tirhuta", "Todhri", "Tolong Siki", "Toto",
        "Transport and Map Symbols", "Tulu-Tigalari", "Ugaritic", "Unified Canadian Aboriginal Syllabics",
        "Unified Canadian Aboriginal Syllabics Extended", "Unified Canadian Aboriginal Syllabics Extended-A", "Vai",
        "Variation Selectors", "Variation Selectors Supplement", "Vedic Extensions", "Vertical Forms", "Vithkuqi",
        "Wancho", "Warang Citi", "Yezidi", "Yi Radicals", "Yi Syllables", "Yijing Hexagram Symbols",
        "Zanabazar Square", "Znamenny Musical Notation",
    ]

    private static let characterViewerTable = "/System/Library/Input Methods/CharacterPalette.app/Contents/Resources/UnicodeBlocks_Title.loctable"

    private static func looseName(_ name: String) -> String {
        String(name.filter { $0 != " " && $0 != "_" && $0 != "-" }).lowercased()
    }

    private static let namesByLooseName: [String: String] = {
        var byLooseName: [String: String] = [:]
        for name in names { byLooseName[looseName(name)] = name }
        return byLooseName
    }()

    /// The name in Blocks.txt of the Unicode block of a code point, such as "Latin-1 Supplement", or nil outside
    /// every block. The block comes from ICU.
    static func name(of codePoint: UInt32) -> String? {
        guard codePoint <= 0x10FFFF else { return nil }
        let block = ublock_getCode(UChar32(bitPattern: codePoint))
        guard block != UBLOCK_NO_BLOCK, block != UBLOCK_INVALID_CODE,
              let alias = u_getPropertyValueName(UCHAR_BLOCK, Int32(block.rawValue), U_LONG_PROPERTY_NAME) else { return nil }
        let icuName = String(cString: alias)
        // A block newer than the list keeps ICU's name, with spaces.
        return namesByLooseName[looseName(icuName)] ?? icuName.replacingOccurrences(of: "_", with: " ")
    }

    /// The key under which the Character Viewer's table holds a block name: letters and digits in lower case, with its
    /// abbreviations spelled out ("CJK Unified Ideographs Ext. J", "Arabic Math Alphabetic Symbols",
    /// "CJK Compatibility Ideographs Supp.", "Ideographic Desc. Characters"); "N'Ko" is "nko".
    static func key(_ name: String) -> String {
        var spelled = name.lowercased()
        for (short, full) in [(#"\bext\."#, "extension"), (#"\bsupp\."#, "supplement"), (#"\bdesc\."#, "description"), (#"\bmath\b"#, "mathematical")] {
            spelled = spelled.replacingOccurrences(of: short, with: full, options: .regularExpression)
        }
        return String(String.UnicodeScalarView(spelled.unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }))
    }

    /// The language of the Character Viewer's table for a language of the interface: pt is Brazilian Portuguese.
    private static func tableLanguage(for language: String) -> String {
        let languages = ["Base": "en", "en": "en", "pt": "pt_BR", "pt-BR": "pt_BR", "pt_BR": "pt_BR", "pt-PT": "pt_PT", "pt_PT": "pt_PT",
                         "zh_CN": "zh_CN", "zh-Hans": "zh_CN", "zh-CN": "zh_CN"]
        return languages[language] ?? language.replacingOccurrences(of: "-", with: "_")
    }

    /// The names of a language in a table of the Character Viewer's format ({language: {block name: name}}), by key;
    /// empty for a missing or unreadable file or language.
    static func translations(path: String, language: String) -> [String: String] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
              let table = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let names = table[tableLanguage(for: language)] as? [String: Any] else { return [:] }
        var translations: [String: String] = [:]
        for (name, value) in names {
            if let value = value as? String, !value.isEmpty { translations[key(name)] = value }
        }
        return translations
    }

    /// For tests: the table and the language to read instead of the Character Viewer's and the interface's (nil for those).
    static var tablePath: String? { didSet { cachedTranslations = nil } }
    static var tableLanguage: String? { didSet { cachedTranslations = nil } }
    private static var cachedTranslations: [String: String]?

    /// The name of a block (as `name(of:)` gives it) in the language of the interface, as the Character Viewer of
    /// macOS names it (its table, read once), or the name itself where the table, the language or the block is missing.
    static func localizedName(_ block: String) -> String {
        if cachedTranslations == nil {
            cachedTranslations = translations(path: tablePath ?? characterViewerTable,
                                              language: tableLanguage ?? Bundle.main.preferredLocalizations.first ?? "en")
        }
        return cachedTranslations?[key(block)] ?? block
    }
}

// MARK: - Views

/// The rectangle a line covers from its origin on the baseline: its advance, ascent and descent, and the bounds of
/// the paths of its glyphs, which reach beyond them for stacked marks; `inked` tells whether any glyph has a path.
private func lineCoverage(_ string: NSAttributedString) -> (rect: CGRect, inked: Bool) {
    let line = CTLineCreateWithAttributedString(string)
    let typographic = CTLineGetBoundsWithOptions(line, [])
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let inked = !(ink.isNull || ink.isEmpty)
    return (inked ? typographic.union(ink) : typographic, inked)
}

/// Whether a text draws nothing at all: a joiner, a selector or a space on its own, or a code point no font has a glyph
/// for. Emoji are drawn from bitmaps, which have no paths: they count as drawn.
private func drawsNothing(_ string: NSAttributedString) -> Bool {
    if lineCoverage(string).inked { return false }
    return !codePoints(string.string as NSString).contains {
        hasBinaryProperty($0, extendedPictographicProperty) || hasBinaryProperty($0, emojiPresentationProperty)
            || hasBinaryProperty($0, regionalIndicatorProperty) || hasBinaryProperty($0, emojiModifierProperty)
    }
}

private func glyphString(_ text: String, pointSize: CGFloat, color: NSColor) -> NSAttributedString {
    NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: pointSize), .foregroundColor: color])
}

/// The glyph made smaller until what it covers fits the room, down to the smallest point size. Fonts do not always
/// scale in proportion (fallback fonts, hinting): the size is measured again at each step, and at the smallest itself
/// before it is given up; `fits` tells whether it fits.
private func fittedGlyph(_ glyph: NSAttributedString, room: CGFloat, smallest: CGFloat) -> (glyph: NSAttributedString, covered: CGRect, fits: Bool) {
    var glyph = glyph
    var pointSize = (glyph.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? smallest
    let color = glyph.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor ?? .labelColor
    var covered = lineCoverage(glyph).rect
    var round = 0
    while round < 8 && pointSize > smallest && max(covered.width, covered.height) > room {
        let largest = max(covered.width, covered.height)
        pointSize = max(smallest, pointSize * room / largest * (round > 0 ? 0.95 : 1))
        glyph = glyphString(glyph.string, pointSize: pointSize, color: color)
        covered = lineCoverage(glyph).rect
        round += 1
    }
    return (glyph, covered, max(covered.width, covered.height) <= room)
}

/// Whether a code point after a base says how the base is drawn: a variation selector, the keycap, an emoji modifier,
/// a tag.
private func stylesBase(_ c: UInt32) -> Bool {
    (0xFE00...0xFE0F).contains(c) || (0xE0100...0xE01EF).contains(c) || c == 0x20E3
        || (0x1F3FB...0x1F3FF).contains(c) || (0xE0020...0xE007F).contains(c)
}

/// How a sequence too long to be drawn readably begins, from the longest to the shortest: what comes before its first
/// joiner, its first grapheme, its first code point with those that say how it is drawn, its first code point. They
/// are parts of the character as selected; each is made ready to be drawn (a dotted circle before a mark, pictures for
/// controls) and given an ellipsis after.
private func beginningTexts(_ text: NSString) -> [NSString] {
    var beginnings: [NSString] = []
    // Literally: a search by characters finds no joiner inside a sequence of emoji.
    let joiner = text.range(of: "\u{200D}", options: .literal)
    let firstCodePoint = text.length > 1 && UTF16.isLeadSurrogate(text.character(at: 0)) ? 2 : min(1, text.length)
    // Foundation takes a base followed by many marks for one grapheme: the selectors, keycap, modifiers or tags after
    // the first code point are kept with it by themselves.
    var styled = firstCodePoint
    while styled < text.length {
        var c = UInt32(text.character(at: styled))
        var length = 1
        if UTF16.isLeadSurrogate(UInt16(c)), styled + 1 < text.length {
            let low = text.character(at: styled + 1)
            c = 0x10000 + ((c - 0xD800) << 10) + (UInt32(low) &- 0xDC00)
            length = 2
        }
        if !stylesBase(c) { break }
        styled += length
    }
    let ends = [joiner.location != NSNotFound ? joiner.location : 0,
                text.length > 0 ? NSMaxRange(text.rangeOfComposedCharacterSequence(at: 0)) : 0, styled, firstCodePoint]
    for end in ends where end > 0 && end < text.length {
        let beginning = NSString(string: text.substring(to: end))
        if !beginnings.contains(where: { $0.isEqual(to: beginning as String) }) { beginnings.append(beginning) }
    }
    return beginnings
}

/// What is drawn for a character or a part of it, and in which color, with an ellipsis after a part: the glyph, a dotted
/// circle before a mark, pictures for controls and SPACE (lighter, as they stand for something invisible), a dotted
/// square for what has no ink of its own.
private func shownGlyph(_ part: NSString, pointSize: CGFloat, beginning: Bool) -> NSAttributedString {
    let drawn = drawnText(part)
    var text = drawn.text
    var color: NSColor = drawn.pictured ? .secondaryLabelColor : .labelColor
    if text.isEmpty || drawsNothing(glyphString(text, pointSize: pointSize, color: color)) {
        text = "\u{2B1A}"
        color = .secondaryLabelColor
    }
    return glyphString(beginning ? text + "\u{2026}" : text, pointSize: pointSize, color: color)
}

/// A glyph drawn in the middle of a box that holds all of its ink and its line height: spaces, stacked combining
/// marks and tall glyphs keep a margin on every side. A glyph larger than the largest box is drawn smaller, and a
/// sequence still too large at 9 points shows how it begins.
final class CharacterGlyphView: NSView {
    /// What is drawn, with its font and color.
    let glyph: NSAttributedString
    private let covered: CGRect
    private let boxSize: NSSize

    init(character: NSString, pointSize: CGFloat, minimumBox minimum: CGFloat, maximumBox maximum: CGFloat) {
        let room = maximum - 2 * Info.glyphPadding
        let smallest = min(Info.glyphReadableSize, pointSize)
        var fitted = fittedGlyph(shownGlyph(character, pointSize: pointSize, beginning: false), room: room, smallest: smallest)
        // A sequence that does not fit even at the readable size (a long one of joined emoji) shows how it begins
        // instead, as long a beginning as fits; the list beside it has its first code points. What does not fit at the
        // readable size even so is drawn at that size, cut off by the box.
        if !fitted.fits {
            // Each beginning is drawn as it would be by itself, in its own color.
            for beginning in beginningTexts(character) {
                fitted = fittedGlyph(shownGlyph(beginning, pointSize: pointSize, beginning: true), room: room, smallest: smallest)
                if fitted.fits { break }
            }
        }
        glyph = fitted.glyph
        covered = fitted.covered
        // Rounded up, a size can come out a point larger than the room: the box stays within the largest.
        boxSize = NSSize(width: min(maximum, max(minimum, ceil(covered.width) + 2 * Info.glyphPadding)),
                         height: min(maximum, max(minimum, ceil(covered.height) + 2 * Info.glyphPadding)))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            setContentHuggingPriority(.required, for: orientation)
            setContentCompressionResistancePriority(.required, for: orientation)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(character as String)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var intrinsicContentSize: NSSize {
        boxSize
    }

    override func draw(_ dirtyRect: NSRect) {
        guard glyph.length > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let drawn = NSMutableAttributedString(attributedString: glyph)
        // The color is set on the context below, resolved in the appearance of the view.
        drawn.addAttribute(NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String), value: true,
                           range: NSRange(location: 0, length: drawn.length))
        let line = CTLineCreateWithAttributedString(drawn)
        context.saveGState()
        let color = glyph.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor ?? .labelColor
        color.setFill()
        context.textMatrix = .identity
        // The middle of what the line covers on the middle of the view; what is larger is cut off by the view.
        context.clip(to: bounds)
        context.translateBy(x: bounds.midX.rounded(), y: bounds.midY.rounded())
        context.textPosition = CGPoint(x: -covered.midX, y: -covered.midY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

/// The document of a scroll view that starts at the top.
private final class InfoFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A rounded frame around a short word.
private final class InfoBadge: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Info.badgeRadius, yRadius: Info.badgeRadius)
        frame.lineWidth = 1
        NSColor.secondaryLabelColor.setStroke()
        frame.stroke()
    }
}

/// A gray rounded label: says what a character is where it has no name, so that it is not read as a name.
private final class InfoTag: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Info.tagRadius, yRadius: Info.tagRadius).fill()
    }
}

/// Lets the text of a label be selected and copied: names, code points and values, not headings.
@discardableResult
private func infoCopyable(_ field: NSTextField) -> NSTextField {
    field.isSelectable = true
    return field
}

private func infoLabel(_ text: String, font: NSFont, color: NSColor, identifier: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = font
    field.textColor = color
    field.identifier = NSUserInterfaceItemIdentifier(identifier)
    field.translatesAutoresizingMaskIntoConstraints = false
    // Never squeezed: the popover grows to show the whole text.
    for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
        field.setContentCompressionResistancePriority(.required, for: orientation)
    }
    return field
}

/// Sets the text of a label; when it is wider than `width`, the label wraps at that width instead.
private func setInfoText(_ field: NSTextField, _ text: String, width: CGFloat) {
    field.stringValue = text
    field.usesSingleLineMode = true
    field.cell?.wraps = false
    field.lineBreakMode = .byClipping
    field.preferredMaxLayoutWidth = 0
    let natural = ceil(field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude,
                                                               height: CGFloat.greatestFiniteMagnitude)).width ?? 0)
    let wraps = natural > width
    field.maximumNumberOfLines = 1
    if wraps {
        field.maximumNumberOfLines = 0
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.lineBreakMode = .byWordWrapping
        field.preferredMaxLayoutWidth = width
    }
    field.invalidateIntrinsicContentSize()
}

private func infoStack(_ orientation: NSUserInterfaceLayoutOrientation, _ alignment: NSLayoutConstraint.Attribute,
                       _ spacing: CGFloat, _ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = orientation
    stack.alignment = alignment
    stack.spacing = spacing
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
}

// MARK: - Controller

final class MyGlyphPopoverController: NSViewController, NSLayoutManagerDelegate {
    /// The numbers of characters, words and lines of the selection.
    struct Counts: Equatable {
        var characters: Int
        var words: Int
        var lines: Int
    }

    /// The numbers of the selection (SelectionCounting).
    let counts: Counts
    /// The character shown on its own, or nil for several characters.
    private let character: NSString?
    /// The text and its selected ranges (non-empty, inside the text).
    private let text: NSString
    private let ranges: [NSRange]
    /// The code points of a character made of several, the open ones, and the view of each in the list.
    private var listedCodePoints: [UInt32] = []
    private var openCodePoints = IndexSet()
    private var codePointRows: [NSStackView] = []
    /// For every translated block name shown, by identifier: the names it switches between (translation, Unicode),
    /// and the width at which it wraps.
    private var blockNames: [String: (translation: String, unicode: String)] = [:]
    private var blockWidths: [String: CGFloat] = [:]
    /// The block names switched to the name of Unicode; they stay so while the popover lasts, also when a code point
    /// is closed and opened again.
    private var unicodeBlockNames: Set<String> = []
    /// Where each code point starts in the list of several characters: lines break only there.
    private var codePointStarts = IndexSet()
    private weak var popover: NSPopover?
    /// The list of the code points of one character, the view that scrolls it, and the size given to that view.
    private var codePointList: NSStackView?
    private var codePointScroll: NSScrollView?
    private var codePointScrollWidth: NSLayoutConstraint?
    private var codePointScrollHeight: NSLayoutConstraint?

    /// Character Info for the characters of `ranges` in `text` (the selected ranges of a text view), with the code
    /// points of every range; nil when the ranges hold no character.
    init?(text: String, ranges: [NSRange]) {
        let text = text as NSString
        var selected: [NSRange] = []
        for var range in ranges {
            if range.location >= text.length || range.length == 0 { continue }
            range.length = min(range.length, text.length - range.location)
            selected.append(range)
        }
        guard !selected.isEmpty else { return nil }
        let counts = Counts(characters: selected.reduce(0) { $0 + SelectionCounting.characters(text, $1) },
                            words: selected.reduce(0) { $0 + SelectionCounting.words(text, $1) },
                            lines: SelectionCounting.selectedLines(text, selected))
        guard counts.characters > 0 else { return nil }
        self.counts = counts
        self.text = text
        self.ranges = selected
        if counts.characters == 1 {
            // UTF-16 as it is: a surrogate on its own stays one.
            let character = NSMutableString()
            for range in selected {
                var units = [unichar](repeating: 0, count: range.length)
                text.getCharacters(&units, range: range)
                CFStringAppendCharacters(character as CFMutableString, units, range.length)
            }
            self.character = NSString(string: character)
        } else {
            character = nil
        }
        super.init(nibName: nil, bundle: nil)
    }

    /// Character Info for the characters of `range` in `text`.
    convenience init?(text: String, range: NSRange) {
        self.init(text: text, ranges: [range])
    }

    /// Character Info for the whole string.
    convenience init?(character: String) {
        self.init(text: character, ranges: [NSRange(location: 0, length: (character as NSString).length)])
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() {
        let root = NSView(frame: .zero)
        let contents = character.map { characterContents($0) } ?? severalContents()
        root.addSubview(contents)
        NSLayoutConstraint.activate([
            contents.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Info.inset),
            contents.topAnchor.constraint(equalTo: root.topAnchor, constant: Info.inset),
            root.trailingAnchor.constraint(greaterThanOrEqualTo: contents.trailingAnchor, constant: Info.inset),
            root.bottomAnchor.constraint(greaterThanOrEqualTo: contents.bottomAnchor, constant: Info.inset),
        ])
        view = root
        fitToContents()
    }

    /// Gives the view, and the popover, the size of what it shows.
    private func fitToContents() {
        // Measured on the contents: the view itself holds the preferred content size given before (as constraints
        // of NSViewController), which would keep it from shrinking.
        guard let contents = view.subviews.first else { return }
        let fitting = contents.fittingSize
        let size = NSSize(width: ceil(fitting.width + 2 * Info.inset), height: ceil(fitting.height + 2 * Info.inset))
        view.setFrameSize(size)
        view.layoutSubtreeIfNeeded()
        preferredContentSize = size
        popover?.contentSize = size
    }

    func showPopover(relativeTo positioningRect: NSRect, of parentView: NSView) {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = self
        popover.contentSize = view.frame.size
        self.popover = popover
        // Below the selection, whichever way the view counts its coordinates.
        popover.show(relativeTo: positioningRect, of: parentView, preferredEdge: parentView.isFlipped ? .maxY : .minY)
    }

    // MARK: One character

    private func characterContents(_ character: NSString) -> NSView {
        let codePoints = codePoints(character)
        let base = codePoints.first ?? 0
        let modifier = codePoints.count == 2 ? modifierDescription(codePoints[0], codePoints[1]) : nil
        // One code point, or a base with a style: described by the table of the base.
        let described = codePoints.count == 1 || modifier != nil

        let name = infoCopyable(infoLabel("", font: .systemFont(ofSize: Info.nameSize), color: .labelColor, identifier: "name"))
        let nameText: String
        if described {
            if let unicodeName = characterName(base) {
                nameText = modifier.map { "\(unicodeName) (\($0))" } ?? unicodeName
                name.font = .systemFont(ofSize: Info.nameSize, weight: .bold)
            } else {
                nameText = NSLocalizedString("Unknown", comment: "Character Info: the name of a code point without one")
                name.textColor = .secondaryLabelColor
            }
        } else {
            nameText = consistingText(codePoints.count)
            name.font = .systemFont(ofSize: Info.tagTextSize)
            name.textColor = .secondaryLabelColor
        }
        setInfoText(name, nameText, width: described ? Info.columnWidth : Info.columnWidth - 2 * Info.tagHorizontalPadding)

        var parts: [NSView] = [described ? name : tag(around: name)]
        if described && hasBinaryProperty(base, UCHAR_DEPRECATED) { parts.append(deprecatedBadge()) }
        if described { parts.append(tableOfCodePoint(base, prefix: "", width: Info.columnWidth, includingVersion: true)) }
        if codePoints.count > 1 { parts.append(listOfCodePoints(codePoints)) }
        let column = infoStack(.vertical, .leading, Info.partGap, parts)

        let glyph = CharacterGlyphView(character: character, pointSize: Info.glyphPointSize,
                                       minimumBox: Info.glyphBoxMinimum, maximumBox: Info.glyphBoxMaximum)
        glyph.identifier = NSUserInterfaceItemIdentifier("glyph")
        return infoStack(.horizontal, .top, Info.glyphGap, [glyph, column])
    }

    /// The gray label around the text of a character made of several code points, in place of a name.
    private func tag(around text: NSTextField) -> NSView {
        let tag = InfoTag(frame: .zero)
        tag.translatesAutoresizingMaskIntoConstraints = false
        tag.identifier = NSUserInterfaceItemIdentifier("name.tag")
        tag.addSubview(text)
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: tag.leadingAnchor, constant: Info.tagHorizontalPadding),
            tag.trailingAnchor.constraint(equalTo: text.trailingAnchor, constant: Info.tagHorizontalPadding),
            text.topAnchor.constraint(equalTo: tag.topAnchor, constant: Info.tagVerticalPadding),
            tag.bottomAnchor.constraint(equalTo: text.bottomAnchor, constant: Info.tagVerticalPadding),
        ])
        return tag
    }

    private func deprecatedBadge() -> NSView {
        let word = infoLabel(NSLocalizedString("deprecated", comment: "Character Info: the mark of a deprecated code point"),
                             font: .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium), color: .secondaryLabelColor,
                             identifier: "deprecated.text")
        let badge = InfoBadge(frame: .zero)
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.identifier = NSUserInterfaceItemIdentifier("deprecated")
        badge.addSubview(word)
        NSLayoutConstraint.activate([
            word.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: Info.badgeHorizontalPadding),
            badge.trailingAnchor.constraint(equalTo: word.trailingAnchor, constant: Info.badgeHorizontalPadding),
            word.topAnchor.constraint(equalTo: badge.topAnchor, constant: Info.badgeVerticalPadding),
            badge.bottomAnchor.constraint(equalTo: word.bottomAnchor, constant: Info.badgeVerticalPadding),
        ])
        return badge
    }

    /// The table of a code point: code point (with its surrogates), block, category and, if asked, version. The views
    /// are named by `prefix` and the key ("block", "block.label" for its heading).
    private func tableOfCodePoint(_ c: UInt32, prefix: String, width: CGFloat, includingVersion: Bool) -> NSGridView {
        var codePoint = codePointText(c)
        if let surrogates = surrogatesText(c) { codePoint = "\(codePoint) \(surrogates)" }
        let englishBlock = UnicodeBlocks.name(of: c)
        let block = englishBlock.map { UnicodeBlocks.localizedName($0) }
            ?? NSLocalizedString("No Block", comment: "Character Info: the block of a code point outside every block")
        let version = includingVersion ? versionText(c) : nil

        var rows: [(key: String, heading: String, value: String)] = []
        if includingVersion { rows.append(("codePoint", NSLocalizedString("Code Point:", comment: "Character Info: heading"), codePoint)) }
        rows.append(("block", NSLocalizedString("Block:", comment: "Character Info: heading"), block))
        rows.append(("category", NSLocalizedString("Category:", comment: "Character Info: heading"), categoryText(c)))
        if let version { rows.append(("version", NSLocalizedString("Version:", comment: "Character Info: heading"), version)) }

        var headings: [NSTextField] = []
        var headingWidth: CGFloat = 0
        for row in rows {
            let heading = infoLabel(row.heading, font: Info.tableFont, color: .secondaryLabelColor, identifier: "\(prefix)\(row.key).label")
            headingWidth = max(headingWidth, ceil(heading.intrinsicContentSize.width))
            headings.append(heading)
        }
        let valueWidth = max(80, width - headingWidth - Info.tableColumnGap)
        var cells: [[NSView]] = []
        for (index, row) in rows.enumerated() {
            let font = row.key == "codePoint" ? Info.codeFont : Info.tableFont
            let identifier = prefix + row.key
            let value = infoLabel("", font: font, color: .labelColor, identifier: identifier)
            setInfoText(value, row.value, width: valueWidth)
            if row.key == "block", let englishBlock, block != englishBlock {
                blockNames[identifier] = (block, englishBlock)
                blockWidths[identifier] = valueWidth
                let unicode = unicodeBlockNames.contains(identifier)
                if unicode { setInfoText(value, englishBlock, width: valueWidth) }
                // The tooltip tells the other name, the one a click shows.
                value.toolTip = unicode ? block : englishBlock
                value.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleBlockName(_:))))
            } else {
                // A block name that switches on a click is not selected by it.
                infoCopyable(value)
            }
            cells.append([headings[index], value])
        }
        let table = NSGridView(views: cells)
        table.translatesAutoresizingMaskIntoConstraints = false
        table.rowSpacing = Info.tableRowGap
        table.columnSpacing = Info.tableColumnGap
        table.rowAlignment = .firstBaseline
        table.column(at: 0).xPlacement = .trailing
        table.column(at: 1).xPlacement = .leading
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            table.setContentHuggingPriority(.defaultHigh, for: orientation)
        }
        return table
    }

    /// A click on a translated block name shows the name of Unicode, and the next one the translation again.
    @objc func toggleBlockName(_ sender: NSClickGestureRecognizer) {
        guard let field = sender.view as? NSTextField, let identifier = field.identifier?.rawValue,
              let names = blockNames[identifier], let width = blockWidths[identifier] else { return }
        let unicode = !unicodeBlockNames.contains(identifier)
        if unicode {
            unicodeBlockNames.insert(identifier)
        } else {
            unicodeBlockNames.remove(identifier)
        }
        setInfoText(field, unicode ? names.unicode : names.translation, width: width)
        field.toolTip = unicode ? names.translation : names.unicode
        fitCodePointList()
        fitToContents()
    }

    // MARK: Code points of one character

    private func listOfCodePoints(_ allCodePoints: [UInt32]) -> NSView {
        let total = allCodePoints.count
        let cut = total > Info.codePointsShown
        let codePoints = cut ? Array(allCodePoints.prefix(Info.codePointsShown)) : allCodePoints
        listedCodePoints = codePoints
        codePointRows.removeAll()
        for (index, c) in codePoints.enumerated() {
            let prefix = "scalar.\(index)."
            let disclosure = NSButton(title: "", target: self, action: #selector(toggleCodePoint(_:)))
            disclosure.bezelStyle = .disclosure
            disclosure.setButtonType(.pushOnPushOff)
            disclosure.title = ""
            disclosure.tag = index
            disclosure.state = .off
            disclosure.identifier = NSUserInterfaceItemIdentifier(prefix + "disclosure")
            disclosure.translatesAutoresizingMaskIntoConstraints = false

            var line: [NSView] = [disclosure, infoCopyable(infoLabel(codePointText(c), font: Info.codeFont, color: .labelColor,
                                                                     identifier: prefix + "codePoint"))]
            if let surrogates = surrogatesText(c) {
                line.append(infoCopyable(infoLabel(surrogates, font: Info.codeFont, color: .secondaryLabelColor, identifier: prefix + "surrogates")))
            }
            var used: CGFloat = 0
            for view in line { used += ceil(view.fittingSize.width) + Info.listGap }
            let nameText = characterName(c)
            let name = infoCopyable(infoLabel("", font: Info.tableFont, color: nameText != nil ? .labelColor : .secondaryLabelColor,
                                              identifier: prefix + "name"))
            setInfoText(name, nameText ?? NSLocalizedString("Unknown", comment: "Character Info: the name of a code point without one"),
                        width: max(120, Info.columnWidth - used))
            line.append(name)

            let lineStack = infoStack(.horizontal, .firstBaseline, Info.listGap, line)
            let row = infoStack(.vertical, .leading, Info.listGap, [lineStack])
            row.identifier = NSUserInterfaceItemIdentifier(prefix + "row")
            codePointRows.append(row)
        }
        var rows: [NSView] = codePointRows
        if cut {
            rows.append(infoCopyable(infoLabel(moreCodePointsText(total - Info.codePointsShown), font: Info.tableFont,
                                               color: .secondaryLabelColor, identifier: "scalars.more")))
        }
        let list = infoStack(.vertical, .leading, Info.listGap, rows)
        list.identifier = NSUserInterfaceItemIdentifier("scalars")

        // The list scrolls when it is taller than its room, so that the popover keeps to the screen.
        let document = InfoFlippedView(frame: .zero)
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(list)
        let scroll = NSScrollView(frame: .zero)
        scroll.identifier = NSUserInterfaceItemIdentifier("scalarsScroll")
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.documentView = document
        let clip = scroll.contentView
        let width = scroll.widthAnchor.constraint(equalToConstant: 0)
        let height = scroll.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            list.topAnchor.constraint(equalTo: document.topAnchor),
            document.trailingAnchor.constraint(equalTo: list.trailingAnchor),
            document.bottomAnchor.constraint(equalTo: list.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            width, height,
        ])
        codePointScrollWidth = width
        codePointScrollHeight = height
        codePointList = list
        codePointScroll = scroll
        fitCodePointList()
        return scroll
    }

    /// Gives the list of code points the size of its rows, up to its largest height.
    private func fitCodePointList() {
        guard let list = codePointList, let scroll = codePointScroll else { return }
        let size = list.fittingSize
        let scrolls = size.height > Info.codePointRowsMaximumHeight
        scroll.hasVerticalScroller = scrolls
        let scroller = scrolls && NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        codePointScrollWidth?.constant = ceil(size.width) + scroller
        codePointScrollHeight?.constant = min(ceil(size.height), Info.codePointRowsMaximumHeight)
    }

    /// A disclosure button opens or closes the details of its code point; the others stay as they are.
    @objc func toggleCodePoint(_ sender: NSButton) {
        let index = sender.tag
        guard index >= 0, index < codePointRows.count else { return }
        if sender.state == .on {
            openCodePoints.insert(index)
        } else {
            openCodePoints.remove(index)
        }
        showOpenCodePoints()
        fitCodePointList()
        fitToContents()
        // The row just opened or closed stays in sight.
        let row = codePointRows[index]
        row.scrollToVisible(row.bounds)
    }

    /// Shows the details of the open code points, and only of them.
    private func showOpenCodePoints() {
        for (index, row) in codePointRows.enumerated() {
            let prefix = "scalar.\(index)."
            let open = openCodePoints.contains(index)
            guard let line = row.arrangedSubviews.first as? NSStackView else { continue }
            for case let button as NSButton in line.arrangedSubviews {
                button.state = open ? .on : .off
            }
            let detail = row.arrangedSubviews.count > 1 ? row.arrangedSubviews[1] : nil
            if open, detail == nil {
                // Under the code point: indented by the disclosure button and the gap after it.
                let indent = ceil(line.arrangedSubviews.first?.fittingSize.width ?? 0) + Info.listGap
                row.addArrangedSubview(detailOfCodePoint(listedCodePoints[index], prefix: prefix, indent: indent))
            } else if !open, let detail {
                row.removeArrangedSubview(detail)
                detail.removeFromSuperview()
            }
        }
    }

    /// The glyph, block and category of one code point, under its code point.
    private func detailOfCodePoint(_ c: UInt32, prefix: String, indent: CGFloat) -> NSView {
        let glyph = CharacterGlyphView(character: string(ofCodePoint: c) as NSString, pointSize: Info.smallGlyphPointSize,
                                       minimumBox: Info.smallGlyphBoxMinimum, maximumBox: Info.smallGlyphBoxMaximum)
        glyph.identifier = NSUserInterfaceItemIdentifier(prefix + "glyph")
        let tableWidth = Info.columnWidth - indent - glyph.intrinsicContentSize.width - Info.partGap
        let table = tableOfCodePoint(c, prefix: prefix, width: max(160, tableWidth), includingVersion: false)
        let detail = infoStack(.horizontal, .centerY, Info.partGap, [glyph, table])
        detail.edgeInsets = NSEdgeInsets(top: 0, left: indent, bottom: 0, right: 0)
        detail.identifier = NSUserInterfaceItemIdentifier(prefix + "detail")
        return detail
    }

    // MARK: Several characters

    private func severalContents() -> NSView {
        let countsLabel = infoCopyable(infoLabel("", font: .systemFont(ofSize: Info.countsSize, weight: .semibold), color: .labelColor,
                                                 identifier: "counts"))
        setInfoText(countsLabel, countsText(counts), width: Info.codePointsWidth)

        // The code points, two spaces apart; a line breaks only before a code point.
        let list = NSMutableString()
        codePointStarts.removeAll()
        let (listed, more) = firstCodePoints(text, ranges, limit: Info.codePointsShown)
        for c in listed {
            if list.length > 0 { list.append("  ") }
            codePointStarts.insert(list.length)
            list.append(codePointText(c))
            if let surrogates = surrogatesText(c) { list.append(" \(surrogates)") }
        }
        if more {
            list.append("  ")
            codePointStarts.insert(list.length)
            list.append("\u{2026}")
        }

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: Info.codePointsWidth, height: Info.codePointsMaximumHeight))
        scroll.identifier = NSUserInterfaceItemIdentifier("codePointsScroll")
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        // TextKit 1, for the layout manager's say in where lines break.
        let storage = NSTextStorage(string: list as String, attributes: [.font: Info.codeFont, .foregroundColor: NSColor.labelColor])
        let layoutManager = NSLayoutManager()
        layoutManager.delegate = self
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: Info.codePointsWidth, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: Info.codePointsWidth, height: 10), textContainer: container)
        textView.identifier = NSUserInterfaceItemIdentifier("codePoints")
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = .width
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        // Laid out at the width it gets: the whole width, or what a scroller leaves when the list has to scroll.
        var height = heightOfTextView(textView, container: container, width: Info.codePointsWidth)
        if height > Info.codePointsMaximumHeight {
            scroll.hasVerticalScroller = true
            let content = NSScrollView.contentSize(forFrameSize: NSSize(width: Info.codePointsWidth, height: Info.codePointsMaximumHeight),
                                                   horizontalScrollerClass: nil, verticalScrollerClass: NSScroller.self,
                                                   borderType: .noBorder, controlSize: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
            height = heightOfTextView(textView, container: container, width: content.width)
        }
        scroll.documentView = textView
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: Info.codePointsWidth),
            scroll.heightAnchor.constraint(equalToConstant: min(height, Info.codePointsMaximumHeight)),
        ])
        return infoStack(.vertical, .leading, Info.partGap, [countsLabel, scroll])
    }

    private func heightOfTextView(_ textView: NSTextView, container: NSTextContainer, width: CGFloat) -> CGFloat {
        textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
        container.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        guard let layoutManager = container.layoutManager else { return 0 }
        layoutManager.ensureLayout(for: container)
        let height = ceil(layoutManager.usedRect(for: container).height)
        textView.setFrameSize(NSSize(width: width, height: height))
        return height
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt charIndex: Int) -> Bool {
        codePointStarts.contains(charIndex)
    }
}
