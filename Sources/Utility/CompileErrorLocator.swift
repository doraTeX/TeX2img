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
    /// an empty last line, as TeX reads them in the file Converter writes.
    static func lineRanges(of text: String) -> [NSRange] {
        let units = Array(text.utf16)
        var ranges: [NSRange] = []
        var start = 0
        var i = 0
        while i < units.count {
            let unit = units[i]
            if unit == 0x0A || unit == 0x0D {
                ranges.append(NSRange(location: start, length: i - start))
                if unit == 0x0D && i + 1 < units.count && units[i + 1] == 0x0A {
                    i += 1
                }
                start = i + 1
            }
            i += 1
        }
        ranges.append(NSRange(location: start, length: units.count - start))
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

    private static let lineErrorExpression = try! NSRegularExpression(pattern: "^l\\.([0-9]+)(?: (.*))?$")
    private static let fileLineErrorExpression = try! NSRegularExpression(pattern: "^.+:[0-9]+: ")

    /// The errors of the output with a line number, in order, each (line, text) once. An error begins with a line
    /// beginning with "!" or "file:line: " (-file-line-error); its first `l.N` line after that gives its place.
    static func errors(inOutput output: String) -> [OutputError] {
        var result: [OutputError] = []
        var inError = false
        for line in output.components(separatedBy: CharacterSet.newlines) {
            let whole = NSRange(location: 0, length: (line as NSString).length)
            if line.hasPrefix("!") || fileLineErrorExpression.firstMatch(in: line, range: whole) != nil {
                inError = true
                continue
            }
            guard inError, let match = lineErrorExpression.firstMatch(in: line, range: whole),
                  let number = Int((line as NSString).substring(with: match.range(at: 1))), number > 0 else { continue }
            inError = false
            let textRange = match.range(at: 2)
            var context = textRange.location == NSNotFound ? "" : (line as NSString).substring(with: textRange)
            if context.hasPrefix("...") {
                context = String(context.dropFirst(3).drop { $0 == "\u{FFFD}" })
            }
            let error = OutputError(line: number, context: context)
            if !result.contains(error) {
                result.append(error)
            }
        }
        return result
    }

    // MARK: - Checking the line

    /// The text as compared: ^^ notation read back, spaces and tabs removed.
    static func normalized(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var i = 0
        func isHex(_ scalar: Unicode.Scalar) -> Bool {
            ("0"..."9").contains(scalar) || ("a"..."f").contains(scalar)
        }
        while i < scalars.count {
            if scalars[i] == "^", i + 2 < scalars.count, scalars[i + 1] == "^" {
                if i + 3 < scalars.count, isHex(scalars[i + 2]), isHex(scalars[i + 3]),
                   let value = UInt32(String(String.UnicodeScalarView([scalars[i + 2], scalars[i + 3]])), radix: 16),
                   let scalar = Unicode.Scalar(value) {
                    output.append(scalar)
                    i += 4
                    continue
                }
                let code = scalars[i + 2].value
                if code < 128, let scalar = Unicode.Scalar(code < 64 ? code + 64 : code - 64) {
                    output.append(scalar)
                    i += 3
                    continue
                }
            }
            output.append(scalars[i])
            i += 1
        }
        return String(String.UnicodeScalarView(output.filter { $0 != " " && $0 != "\t" }))
    }

    /// Whether the text after `l.N` is in line N of one of the forms of the compiled file.
    static func contextMatches(_ context: String, line: Int, sources: [String]) -> Bool {
        let wanted = normalized(context)
        for source in sources {
            let lines = lines(of: source)
            guard line >= 1, line <= lines.count else { continue }
            if wanted.isEmpty || normalized(lines[line - 1]).contains(wanted) {
                return true
            }
        }
        return false
    }

    // MARK: - Places

    /// The place of line N of the compiled file, made of the preamble and the body as composedSource makes it.
    static func place(ofLine line: Int, preamble: String, body: String) -> (Field, Place)? {
        let p = lineRanges(of: preamble).count
        let b = lineRanges(of: body).count
        switch line {
        case 1...p:
            return (.preamble, .line(line))
        case p + 1:
            return (.preamble, .end)
        case (p + 2)...(p + b + 1):
            return (.body, .line(line - p - 1))
        case p + b + 2:
            return (.body, .end)
        default:
            return nil
        }
    }

    /// The places of the errors of the output that are in the compiled file. `sources` are the forms of the
    /// compiled file the error text is looked for in (with ¥ made \, and with \UTF / \CID if that is on).
    static func targets(inOutput output: String, preamble: String, body: String, sources: [String]) -> [Target] {
        errors(inOutput: output).compactMap { error in
            guard contextMatches(error.context, line: error.line, sources: sources),
                  let (field, place) = place(ofLine: error.line, preamble: preamble, body: body) else { return nil }
            return Target(field: field, place: place, context: error.context)
        }
    }

    // MARK: - Selection

    /// The range to select in the text of the field (TeXShop's toLine:andSubstring:): the text after `l.N` if it is
    /// in the line and at least 5 long; else 5 characters from where it is, if the line has them; else the whole line
    /// without its line ending. A line the text no longer has, and the end place, give the end of the text.
    static func selection(for target: Target, in text: String) -> NSRange {
        let length = (text as NSString).length
        guard case .line(let number) = target.place else {
            return NSRange(location: length, length: 0)
        }
        let ranges = lineRanges(of: text)
        guard number >= 1, number <= ranges.count else {
            return NSRange(location: length, length: 0)
        }
        let lineRange = ranges[number - 1]
        let searched = ((text as NSString).substring(with: lineRange) as String).replacingOccurrences(of: "\u{00A5}", with: "\\")
        let wanted = target.context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return lineRange }
        let found = (searched as NSString).range(of: wanted)
        guard found.location != NSNotFound else { return lineRange }
        let wantedLength = (wanted as NSString).length
        if wantedLength >= 5 {
            return NSRange(location: lineRange.location + found.location, length: wantedLength)
        }
        if lineRange.length - found.location >= 5 {
            return NSRange(location: lineRange.location + found.location, length: 5)
        }
        return lineRange
    }
}
