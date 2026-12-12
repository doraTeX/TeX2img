import CoreFoundation
import Foundation

extension String {
    var deletingLastPathComponent: String {
        (self as NSString).deletingLastPathComponent
    }

    var lastPathComponent: String {
        (self as NSString).lastPathComponent
    }

    var pathExtension: String {
        (self as NSString).pathExtension
    }

    var deletingPathExtension: String {
        (self as NSString).deletingPathExtension
    }

    var standardizingPath: String {
        (self as NSString).standardizingPath
    }

    var expandingTildeInPath: String {
        (self as NSString).expandingTildeInPath
    }

    /// The program of a command line as the shell reads its first word: up to the matching quote when the command
    /// begins with " or ' (inside double quotes, a backslash before \\, ", $ or ` is taken away, as the shell does), and
    /// otherwise up to the first space or tab. A quote that is not closed gives no program (an empty string).
    var programPath: String {
        splitCommand().program
    }

    var programName: String {
        programPath.lastPathComponent
    }

    /// What follows the program (programPath) in a command line, without the one space or tab that separates them.
    var argumentsString: String {
        splitCommand().arguments
    }

    private func splitCommand() -> (program: String, arguments: String) {
        let scalars = Array(unicodeScalars)
        func rest(from index: Int) -> String {
            var start = index
            if start < scalars.count, scalars[start] == " " || scalars[start] == "\t" { start += 1 }
            var result = ""
            result.unicodeScalars.append(contentsOf: scalars[min(start, scalars.count)...])
            return result
        }
        guard let first = scalars.first, first == "\"" || first == "'" else {
            let end = scalars.firstIndex { $0 == " " || $0 == "\t" } ?? scalars.count
            var program = ""
            program.unicodeScalars.append(contentsOf: scalars[..<end])
            return (program, rest(from: end))
        }
        var program = ""
        var index = 1
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == first {
                return (program, rest(from: index + 1))
            }
            if first == "\"", scalar == "\\", index + 1 < scalars.count, "\\\"$`".unicodeScalars.contains(scalars[index + 1]) {
                program.unicodeScalars.append(scalars[index + 1])
                index += 2
                continue
            }
            program.unicodeScalars.append(scalar)
            index += 1
        }
        return ("", "")
    }

    /// The path as one word of a command line: in double quotes when it has a character that the shell would read
    /// otherwise (a space, a quote, $ and the like); characters outside ASCII are taken as they are.
    func quotingCommandPathIfNeeded() -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._+-@%,:=")
        let needsQuotes = unicodeScalars.contains { $0.isASCII && !plain.contains($0) }
        return needsQuotes ? quotingWithDoubleQuotations() : self
    }

    func appendingPathComponent(_ component: String) -> String {
        (self as NSString).appendingPathComponent(component)
    }

    func appendingPathExtension(_ extension: String) -> String? {
        (self as NSString).appendingPathExtension(`extension`)
    }

    func appendingStringSeparatedBySpace(_ string: String) -> String {
        if string.isEmpty { return self }
        return "\(self) \(string)"
    }

    /// One shell word with exactly this text, in double quotes: \\, ", $ and ` are escaped, the characters that
    /// keep a meaning there.
    func quotingWithDoubleQuotations() -> String {
        "\"\(escapingForShellDoubleQuotes())\""
    }

    /// The text for the inside of a double-quoted shell word.
    func escapingForShellDoubleQuotes() -> String {
        var result = ""
        for scalar in unicodeScalars {
            if scalar == "\\" || scalar == "\"" || scalar == "$" || scalar == "`" { result += "\\" }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// One shell word with exactly this text: in single quotes, with each single quote written as '\''.
    /// Literal: a quote that a combining mark follows is replaced too.
    func quotingForShell() -> String {
        "'" + replacingOccurrences(of: "'", with: "'\\''", options: .literal) + "'"
    }

    /// An AppleScript string literal with exactly this text.
    func quotingForAppleScript() -> String {
        "\"" + replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "\"", with: "\\\"", options: .literal) + "\""
    }

    /// An AppleScript that runs a command with administrator privileges. Every argument stays one word,
    /// whatever spaces or quotes it has.
    static func administratorShellAppleScript(command: String, directory: String, arguments: [String]) -> String {
        let shellScript = "cd \(directory.quotingForShell()) && " + ([command] + arguments).map { $0.quotingForShell() }.joined(separator: " ")
        return "do shell script \(shellScript.quotingForAppleScript()) with administrator privileges"
    }

    func pathStringByAppendingPageNumber(_ page: UInt) -> String {
        if page == 1 { return self }
        let basename = lastPathComponent.deletingPathExtension
        let ext = pathExtension
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        return deletingLastPathComponent.appendingPathComponent("\(basename)-\(page)\(suffix)")
    }

    func replacingPathExtension(_ extension: String) -> String {
        // deletingPathExtension は親フォルダも保持するため、再連結しない。
        (deletingPathExtension as NSString).appendingPathExtension(`extension`) ?? deletingPathExtension
    }

    func replacingYenWithBackslash() -> String {
        replacingOccurrences(of: "\u{00A5}", with: "\\", options: .literal)
    }

    func deletingLastReturnCharacters() -> String {
        (self as NSString).stringByDeletingLastReturnCharacters()
    }

    // MARK: - NSRange helpers (NSTextView / NSRegularExpression interop)

    var nsLength: Int {
        (self as NSString).length
    }

    var length: Int {
        nsLength
    }

    func substring(with range: NSRange) -> String {
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              range.location <= nsLength,
              range.length <= nsLength - range.location else { return "" }
        return (self as NSString).substring(with: range)
    }

    func substring(from offset: Int) -> String {
        guard offset >= 0, offset <= nsLength else { return "" }
        return (self as NSString).substring(from: offset)
    }

    func substring(to offset: Int) -> String {
        guard offset >= 0, offset <= nsLength else { return "" }
        return (self as NSString).substring(to: offset)
    }

    func getLineStart(
        _ start: UnsafeMutablePointer<Int>?,
        end: UnsafeMutablePointer<Int>?,
        contentsEnd: UnsafeMutablePointer<Int>?,
        for range: NSRange
    ) {
        let location = min(max(range.location, 0), nsLength)
        let length = min(max(range.length, 0), nsLength - location)
        (self as NSString).getLineStart(start, end: end, contentsEnd: contentsEnd,
                                        for: NSRange(location: location, length: length))
    }

    func rangeOfCharacter(
        from searchSet: CharacterSet,
        options: NSString.CompareOptions = [],
        range searchRange: NSRange
    ) -> NSRange {
        guard searchRange.location != NSNotFound,
              searchRange.location >= 0,
              searchRange.length >= 0,
              searchRange.location <= nsLength,
              searchRange.length <= nsLength - searchRange.location else {
            return NSRange(location: NSNotFound, length: 0)
        }
        return (self as NSString).rangeOfCharacter(from: searchSet, options: options, range: searchRange)
    }

    func range(of searchString: String, options: NSString.CompareOptions = [], range searchRange: NSRange? = nil) -> NSRange {
        if let searchRange {
            guard searchRange.location != NSNotFound,
                  searchRange.location >= 0,
                  searchRange.length >= 0,
                  searchRange.location <= nsLength,
                  searchRange.length <= nsLength - searchRange.location else {
                return NSRange(location: NSNotFound, length: 0)
            }
            return (self as NSString).range(of: searchString, options: options, range: searchRange)
        }
        return (self as NSString).range(of: searchString, options: options)
    }

    func character(at index: Int) -> unichar {
        guard index >= 0, index < nsLength else { return 0 }
        return (self as NSString).character(at: index)
    }

    func lineRange(for range: NSRange) -> NSRange {
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              range.location <= nsLength,
              range.length <= nsLength - range.location else {
            return NSRange(location: min(max(range.location, 0), nsLength), length: 0)
        }
        return (self as NSString).lineRange(for: range)
    }

    func replacingCharacters(in range: NSRange, with replacement: String) -> String {
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              range.location <= nsLength,
              range.length <= nsLength - range.location else { return self }
        return (self as NSString).replacingCharacters(in: range, with: replacement)
    }

    func canBeConverted(to encoding: UInt) -> Bool {
        (self as NSString).canBeConverted(to: encoding)
    }

    // MARK: - UUID / encoding detection

    static func uuidString() -> String {
        UUID().uuidString
    }

}
