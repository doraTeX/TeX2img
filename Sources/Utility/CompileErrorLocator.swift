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

    fileprivate static let lineErrorExpression = try! NSRegularExpression(pattern: "^l\\.([0-9]+)(?: (.*))?\\z", options: .dotMatchesLineSeparators)
    fileprivate static let fileLineErrorExpression = try! NSRegularExpression(pattern: "^.+:[0-9]+: ")

    /// The errors of the output, in order, each (line, text) once (OutputReader).
    static func errors(inOutput output: String) -> [OutputError] {
        var reader = OutputReader()
        reader.append(output)
        return reader.errorsSoFar()
    }

    /// Reads the output as it comes, so that what the output window drops from its beginning still counts.
    ///
    /// The place of an error is its first `l.N` line; the `l.N` of \show and the like (a block that begins with
    /// "> ") is not an error. An error is not in the compiled file when TeX had another file open on it: from each
    /// command ("$ " line, ControllerG.execCommand), the files TeX opens and closes are counted, and an `l.N` while
    /// two or more are open (the compiled file and one it read, such as a style file or a file of \input) is left
    /// out.
    ///
    /// A file is opened by "(" followed by a path ("/", "./", "../" or "~"), or by a double quotation mark and a
    /// path (LuaTeX); its name is passed over, so that the parentheses in it do not count. Other parentheses are
    /// paired in their line, and one left open at the end of the line is dropped; a ")" with no pair closes a file,
    /// and is ignored with no file open. So a parenthesis of the user's text can only make an error of another file
    /// be kept (and then checked by its text), not an error of the compiled file be left out (but for a "(" followed
    /// by a path, or a ")" in the line after an unclosed one of the user's text). TeX writes a file it opens on the
    /// same line as other output, the rest of a line of context included, so every line is counted, and a line that
    /// TeX broke at max_print_line is counted with the next.
    struct OutputReader {
        /// The most lines of a \show block (the meaning of a long macro).
        private static let maximumShowLines = 100
        /// A line this long (in UTF-8 bytes) was probably broken by TeX at max_print_line (79): ConsoleOutputDecoder
        /// moves a character that TeX broke (up to 3 bytes) to the next line.
        private static let brokenLineBytes = 76
        /// The longest name looked for as a file (PATH_MAX).
        private static let maximumNameLength = 1024

        private var result: [OutputError] = []
        private var openFiles = 0
        private var inShow = false
        private var showLines = 0
        /// The end of the output not yet read: a line without its line ending (and a CR that a LF may follow).
        private var pending = ""
        /// Lines TeX broke, to be counted with the next line, and where each of them ends in it (UTF-16).
        private var brokenLines = ""
        private var brokenLineEnds: [Int] = []
        /// TeX's working folder, for the names relative to it ("./child.tex").
        private let workingDirectory: String?
        private let fileExists: (String) -> Bool
        private var filesSeen: [String: Bool] = [:]

        /// A name without quotation marks is looked for as a file (TeX's output is read while TeX runs, and the
        /// files it opens are there): with `fileExists` left out, no name is.
        init(workingDirectory: String? = nil, fileExists: @escaping (String) -> Bool = { _ in false }) {
            self.workingDirectory = workingDirectory
            self.fileExists = fileExists
        }

        mutating func append(_ text: String) {
            pending += text
            var ranges = CompileErrorLocator.lineRanges(of: pending)
            var rest = ranges.removeLast()
            if pending.utf16.last == 0x0D, let last = ranges.popLast() {
                // A CR at the end: the LF that may come next ends the same line.
                rest = NSRange(location: last.location, length: (pending as NSString).length - last.location)
            }
            let string = pending as NSString
            for range in ranges {
                read(string.substring(with: range))
            }
            pending = string.substring(with: rest)
        }

        /// The errors so far, the line not yet ended included.
        func errorsSoFar() -> [OutputError] {
            var copy = self
            let last = copy.pending.hasSuffix("\r") ? String(copy.pending.dropLast()) : copy.pending
            copy.pending = ""
            if !last.isEmpty {
                copy.read(last)
            }
            return copy.result
        }

        private mutating func read(_ line: String) {
            let whole = NSRange(location: 0, length: (line as NSString).length)
            if line.hasPrefix("$ ") {
                openFiles = 0
                inShow = false
                brokenLines = ""
                brokenLineEnds = []
                filesSeen = [:]
                return
            }
            let lineError = CompileErrorLocator.lineErrorExpression.firstMatch(in: line, range: whole)
            let errorStart = line.hasPrefix("!") || CompileErrorLocator.fileLineErrorExpression.firstMatch(in: line, range: whole) != nil
            if (lineError != nil || errorStart || line.hasPrefix("> ")) && !brokenLines.isEmpty {
                // A diagnostic begins a line of its own: the line before was not broken.
                count(brokenLines, lineEnds: brokenLineEnds)
                brokenLines = ""
                brokenLineEnds = []
            }
            if let match = lineError, let number = Int((line as NSString).substring(with: match.range(at: 1))), number > 0 {
                if !inShow && openFiles < 2 {
                    let textRange = match.range(at: 2)
                    let context = textRange.location == NSNotFound ? "" : (line as NSString).substring(with: textRange)
                    let error = OutputError(line: number, context: CompileErrorLocator.trimmedContext(context))
                    if !result.contains(error) {
                        result.append(error)
                    }
                }
                inShow = false
            } else if errorStart {
                inShow = false
            } else if line.hasPrefix("> ") {
                inShow = true
                showLines = 0
            } else if inShow {
                showLines += 1
                if line.hasPrefix("<*>") || showLines > Self.maximumShowLines {
                    inShow = false
                }
            }
            if line.utf8.count >= Self.brokenLineBytes {
                brokenLines += line
                brokenLineEnds.append((brokenLineEnds.last ?? 0) + line.utf16.count)
                return
            }
            count(brokenLines + line, lineEnds: brokenLineEnds)
            brokenLines = ""
            brokenLineEnds = []
        }

        /// Counts the files opened and closed in a line, lines TeX broke joined (`lineEnds`: where each of them
        /// ends). A name may go on past the end of a line, but other parentheses are paired in their own line.
        private mutating func count(_ line: String, lineEnds: [Int]) {
            let units = Array(line.utf16)
            var otherOpen = 0
            var nextLineEnd = 0
            var i = 0
            while i < units.count {
                while nextLineEnd < lineEnds.count && lineEnds[nextLineEnd] <= i {
                    otherOpen = 0
                    nextLineEnd += 1
                }
                let unit = units[i]
                if unit == 0x28, i + 1 < units.count, units[i + 1] == 0x22, Self.beginsPath(units, at: i + 2) {
                    openFiles += 1
                    var k = i + 2
                    while k < units.count, units[k] != 0x22 { k += 1 }
                    i = k + 1
                    continue
                }
                if unit == 0x28, Self.beginsPath(units, at: i + 1) {
                    openFiles += 1
                    i = unquotedNameEnd(units, from: i + 1)
                    continue
                }
                if unit == 0x28 {
                    otherOpen += 1
                } else if unit == 0x29 {
                    if otherOpen > 0 {
                        otherOpen -= 1
                    } else if openFiles > 0 {
                        openFiles -= 1
                    }
                }
                i += 1
            }
        }

        /// Where a name without quotation marks ends. TeX writes names with a space without quotation marks too
        /// ("(./a b.tex"), and other output may follow a name after a space ("(./child.tex label)ok)" of \message):
        /// the name ends at the last space, tab, ")" or end of the line before which it is a file, a name ending
        /// with ")" aside (the ")" after a name closes the file). If it is none, at the first space or tab, or at
        /// the first ")" that a letter, digit, ".", "-" or "_" does not follow ("(./a)b.tex"). So the parentheses in
        /// a name do not count, and those that close files right after it ("(./size10.clo))", "(./x.tex)]",
        /// "(./x.tex [1]") do.
        private mutating func unquotedNameEnd(_ units: [UInt16], from start: Int) -> Int {
            func continuesName(_ k: Int) -> Bool {
                guard k < units.count, let scalar = Unicode.Scalar(units[k]) else { return false }
                return CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-" || scalar == "_"
            }
            func isEnd(_ k: Int) -> Bool {
                k == units.count || units[k] == 0x20 || units[k] == 0x09 || units[k] == 0x29
            }
            // A name is not longer than a path can be.
            let limit = min(units.count, start + Self.maximumNameLength)
            var ends: [Int] = []
            for k in start...limit where isEnd(k) {
                ends.append(k)
            }
            for end in ends.reversed() where end > start && units[end - 1] != 0x29
                && isFile(String(utf16CodeUnits: Array(units[start..<end]), count: end - start)) {
                return end
            }
            var k = start
            while k < units.count && !(isEnd(k) && (units[k] != 0x29 || !continuesName(k + 1))) {
                k += 1
            }
            return k
        }

        private mutating func isFile(_ name: String) -> Bool {
            let path: String
            if name.hasPrefix("/") {
                path = name
            } else if name.hasPrefix("~") {
                path = (name as NSString).expandingTildeInPath
            } else if let workingDirectory {
                path = ((workingDirectory as NSString).appendingPathComponent(name) as NSString).standardizingPath
            } else {
                return false
            }
            if let seen = filesSeen[path] { return seen }
            let exists = fileExists(path)
            filesSeen[path] = exists
            return exists
        }

        /// Whether a path begins there: "/", "./", "../" or "~".
        fileprivate static func beginsPath(_ units: [UInt16], at i: Int) -> Bool {
            func unit(_ k: Int) -> UInt16? { k < units.count ? units[k] : nil }
            let slash: UInt16 = 0x2F, dot: UInt16 = 0x2E, tilde: UInt16 = 0x7E
            switch unit(i) {
            case slash, tilde: return true
            case dot: return unit(i + 1) == slash || (unit(i + 1) == dot && unit(i + 2) == slash)
            default: return false
            }
        }
    }

    /// The text after `l.N`: a beginning cut by "..." (a long line) loses the "..." and a character it cut.
    fileprivate static func trimmedContext(_ context: String) -> String {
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
        targets(for: errors(inOutput: output), input: input)
    }

    static func targets(for errors: [OutputError], input: Input) -> [Target] {
        errors.compactMap { error in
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
