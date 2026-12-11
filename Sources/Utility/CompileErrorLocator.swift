import Foundation

/// Finds the lines of TeX errors in the output of a compilation of the direct input, and the places in the preamble
/// and the body they correspond to (Go to Error, TeXShop's doError:). No AppKit: the tests compile this file alone.
enum CompileErrorLocator {
    /// An error of the output: the line number of `l.N` and the text after it (what TeX had read of the line).
    struct OutputError: Equatable {
        let line: Int
        let context: String
    }

    enum Field: Equatable {
        case preamble
        case body
    }

    /// Where to go: a line of a field (1-based), or the end of a field (the lines \begin{document} and
    /// \end{document}, which are in neither field).
    enum Place: Equatable {
        case line(Int)
        case end
    }

    struct Target: Equatable {
        let field: Field
        let place: Place
        let context: String
    }

    // MARK: - Lines as TeX reads them

    /// The ranges (UTF-16, without the line ending) of the lines of a text, ended by \n, \r or \r\n as TeX reads
    /// them; U+2028 and the like do not end a line. An empty text and a text ending with a line ending have
    /// an empty last line.
    static func lineRanges(of text: String) -> [NSRange] {
        var ranges: [NSRange] = []
        var start = 0
        var i = 0
        var pendingCR = false
        for unit in text.utf16 {
            if pendingCR {
                pendingCR = false
                if unit == 0x0A {
                    start = i + 1
                    i += 1
                    continue
                }
            }
            if unit == 0x0A || unit == 0x0D {
                ranges.append(NSRange(location: start, length: i - start))
                start = i + 1
                pendingCR = unit == 0x0D
            }
            i += 1
        }
        ranges.append(NSRange(location: start, length: i - start))
        return ranges
    }

    static func lines(of text: String) -> [String] {
        let string = text as NSString
        return lineRanges(of: text).map { string.substring(with: $0) }
    }

    /// The file Converter.compileAndConvert(withBody:) compiles.
    static func composedSource(preamble: String, body: String) -> String {
        String(format: "%@\n\\begin{document}\n%@\n\\end{document}", preamble, body)
    }

    // MARK: - Reading the output

    private static let lineErrorExpression = try! NSRegularExpression(pattern: "^l\\.([0-9]+)(?: (.*))?\\z", options: .dotMatchesLineSeparators)
    private static let fileLineErrorExpression = try! NSRegularExpression(pattern: "^.+:[0-9]+: ")
    /// Lines that TeX's line breaking at max_print_line (79) has probably continued on the next line.
    private static let wrappedLineBytes = 76
    /// The most lines of an error message and its context (LaTeX's messages are a few lines).
    private static let maximumBlockLines = 100

    private enum Block {
        case none
        case error
        case show
        case shortDisplay
    }

    /// The errors of the output in the compiled file, in order, each (line, text) once.
    ///
    /// The place of an error is its first `l.N` line; the `l.N` of \show and the like (a block that begins with
    /// "> ") is not an error. An error is in the compiled file when TeX had only that file open: the parentheses
    /// TeX prints when it opens and closes a file are counted from each command ("$ " line, ControllerG.execCommand),
    /// and an error at depth 1 is in the first file TeX opened. Parentheses of the user's text are not counted:
    /// those of error messages and their context (up to the `l.N` or `<*>` line and the line after it), of \show
    /// blocks, and of the line after an Overfull or Underfull box (its contents).
    static func errors(inOutput output: String) -> [OutputError] {
        var result: [OutputError] = []
        var depth = 0
        var block = Block.none
        var blockLines = 0
        var skipNext = false
        let text = output as NSString
        for range in lineRanges(of: output) {
            let line = text.substring(with: range)
            let whole = NSRange(location: 0, length: range.length)
            if line.hasPrefix("$ ") {
                depth = 0
                block = .none
                skipNext = false
                continue
            }
            if skipNext {
                skipNext = false
                if block == .shortDisplay {
                    skipNext = line.utf8.count >= wrappedLineBytes
                    if !skipNext { block = .none }
                }
                continue
            }
            if let match = lineErrorExpression.firstMatch(in: line, range: whole),
               let number = Int(text.substring(with: NSRange(location: range.location + match.range(at: 1).location,
                                                               length: match.range(at: 1).length))), number > 0 {
                if block != .show && depth == 1 {
                    let textRange = match.range(at: 2)
                    let context = textRange.location == NSNotFound ? "" : (line as NSString).substring(with: textRange)
                    let error = OutputError(line: number, context: trimmedContext(context))
                    if !result.contains(error) {
                        result.append(error)
                    }
                }
                block = .none
                skipNext = true
                continue
            }
            if line.hasPrefix("!") || fileLineErrorExpression.firstMatch(in: line, range: whole) != nil {
                block = .error
                blockLines = 0
                continue
            }
            if block == .error || block == .show {
                blockLines += 1
                if line.hasPrefix("<*>") {
                    block = .none
                    skipNext = true
                    continue
                }
                if blockLines <= maximumBlockLines { continue }
                block = .none
            }
            if line.hasPrefix("> ") {
                block = .show
                blockLines = 0
                continue
            }
            if line.hasPrefix("Overfull \\") || line.hasPrefix("Underfull \\") {
                block = .shortDisplay
                skipNext = true
                continue
            }
            for unit in line.utf16 {
                if unit == 0x28 {
                    depth += 1
                } else if unit == 0x29 {
                    depth = max(0, depth - 1)
                }
            }
        }
        return result
    }

    /// The text after `l.N`: a beginning cut by "..." (a long line) loses the "..." and a character it cut.
    private static func trimmedContext(_ context: String) -> String {
        guard context.hasPrefix("...") else { return context }
        return String(context.dropFirst(3).drop { $0 == "\u{FFFD}" })
    }

    // MARK: - Checking the line

    /// The text with TeX's ^^ notation read back: ^^ and two hexadecimal digits is a byte (bytes from 80 on in a row
    /// are read as UTF-8, else each as the character of that code), ^^ and a character below 128 is that character
    /// with 64 added or taken away.
    static func decodingCaretNotation(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var bytes: [UInt8] = []
        func flush() {
            guard !bytes.isEmpty else { return }
            if let decoded = String(bytes: bytes, encoding: .utf8) {
                output.append(contentsOf: decoded.unicodeScalars)
            } else {
                output.append(contentsOf: bytes.map { Unicode.Scalar($0) })
            }
            bytes = []
        }
        func hexValue(_ scalar: Unicode.Scalar) -> UInt8? {
            switch scalar {
            case "0"..."9": return UInt8(scalar.value - 48)
            case "a"..."f": return UInt8(scalar.value - 87)
            default: return nil
            }
        }
        var i = 0
        while i < scalars.count {
            if scalars[i] == "^", i + 2 < scalars.count, scalars[i + 1] == "^" {
                if i + 3 < scalars.count, let high = hexValue(scalars[i + 2]), let low = hexValue(scalars[i + 3]) {
                    let byte = high << 4 | low
                    if byte >= 0x80 {
                        bytes.append(byte)
                    } else {
                        flush()
                        output.append(Unicode.Scalar(byte))
                    }
                    i += 4
                    continue
                }
                let code = scalars[i + 2].value
                if code < 128 {
                    flush()
                    output.append(Unicode.Scalar(UInt8(code < 64 ? code + 64 : code - 64)))
                    i += 3
                    continue
                }
            }
            flush()
            output.append(scalars[i])
            i += 1
        }
        flush()
        return String(output)
    }

    /// The text as compared: spaces and tabs removed.
    static func withoutSpaces(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != " " && $0 != "\t" }))
    }

    // MARK: - The compiled input

    /// The preamble and the body of a generation, and the forms of the file compiled from them (with ¥ made \,
    /// and with \UTF / \CID if that is on), read once for all the errors.
    final class Input {
        let preamble: String
        let body: String
        private let comparedLines: [[String]]
        private let places: [(Field, Place)]

        init(preamble: String, body: String, sources: [String]) {
            self.preamble = preamble
            self.body = body
            comparedLines = sources.map { CompileErrorLocator.lines(of: $0).map(CompileErrorLocator.withoutSpaces) }

            // The lines of the composed file, as TeX reads them: a CR at the end of the preamble or the body and
            // the LF after it end one line.
            let composed = CompileErrorLocator.composedSource(preamble: preamble, body: body)
            let preambleLength = (preamble as NSString).length
            let bodyStart = preambleLength + ("\n\\begin{document}\n" as NSString).length
            let bodyLength = (body as NSString).length
            var places: [(Field, Place)] = []
            var preambleLine = 0
            var bodyLine = 0
            for range in CompileErrorLocator.lineRanges(of: composed) {
                let start = range.location
                if start <= preambleLength {
                    preambleLine += 1
                    places.append((.preamble, .line(preambleLine)))
                } else if start < bodyStart {
                    places.append((.preamble, .end))
                } else if start <= bodyStart + bodyLength {
                    bodyLine += 1
                    places.append((.body, .line(bodyLine)))
                } else {
                    places.append((.body, .end))
                }
            }
            self.places = places
        }

        /// The place of line N of the compiled file.
        func place(ofLine line: Int) -> (Field, Place)? {
            guard line >= 1, line <= places.count else { return nil }
            return places[line - 1]
        }

        /// Whether the text after `l.N` is in line N of one of the forms of the compiled file, spaces aside, as
        /// written or with ^^ notation read back. No text: the line number alone.
        func contextMatches(_ context: String, line: Int) -> Bool {
            let wanted = [CompileErrorLocator.withoutSpaces(context),
                          CompileErrorLocator.withoutSpaces(CompileErrorLocator.decodingCaretNotation(context))]
            for lines in comparedLines where line >= 1 && line <= lines.count {
                if wanted[0].isEmpty || wanted.contains(where: { lines[line - 1].contains($0) }) {
                    return true
                }
            }
            return false
        }
    }

    static func place(ofLine line: Int, preamble: String, body: String) -> (Field, Place)? {
        Input(preamble: preamble, body: body, sources: []).place(ofLine: line)
    }

    /// The places of the errors of the output that are in the compiled file.
    static func targets(inOutput output: String, input: Input) -> [Target] {
        errors(inOutput: output).compactMap { error in
            guard input.contextMatches(error.context, line: error.line),
                  let (field, place) = input.place(ofLine: error.line) else { return nil }
            return Target(field: field, place: place, context: error.context)
        }
    }

    // MARK: - Selection

    /// The range to select in the text of the field (TeXShop's toLine:andSubstring:): the text after `l.N` (as
    /// written, or with ^^ notation read back) if it is in the line and at least 5 long; else 5 characters from
    /// where it is, if the line has them; else the whole line without its line ending. A line the text no longer
    /// has, and the end place, give the end of the text. The range stays in the line.
    static func selection(for target: Target, in text: String) -> NSRange {
        let string = text as NSString
        guard case .line(let number) = target.place else {
            return NSRange(location: string.length, length: 0)
        }
        let ranges = lineRanges(of: text)
        guard number >= 1, number <= ranges.count else {
            return NSRange(location: string.length, length: 0)
        }
        let lineRange = ranges[number - 1]
        let searched = string.substring(with: lineRange).replacingOccurrences(of: "\u{00A5}", with: "\\", options: .literal) as NSString
        let trimmed = target.context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return lineRange }
        var found = NSRange(location: NSNotFound, length: 0)
        for wanted in [trimmed, decodingCaretNotation(trimmed)] {
            found = searched.range(of: wanted)
            if found.location != NSNotFound { break }
        }
        guard found.location != NSNotFound else { return lineRange }
        if found.length >= 5 {
            return NSRange(location: lineRange.location + found.location, length: found.length)
        }
        if lineRange.length - found.location >= 5 {
            let five = NSRange(location: lineRange.location + found.location, length: 5)
            let whole = string.rangeOfComposedCharacterSequences(for: five)
            return NSIntersectionRange(whole, lineRange)
        }
        return lineRange
    }
}
