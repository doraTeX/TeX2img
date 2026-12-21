import Foundation

/// The compiler and the DVI driver that the first lines of a source ask for (issue #99):
///
///     % LaTeX compiler: lualatex
///     % DVI driver: dvips
///     % !TEX program = lualatex       (also "% !TEX TS-program = …" and "%!TEX …")
///     % !TEX parameter = -shell-escape (also "% !TEX TS-parameter = …")
///
/// After the name of a compiler, and on the parameter line, the only argument taken is -shell-escape (or
/// --shell-escape): it turns shell escape on. Other arguments are ignored and told; a directive never adds anything
/// else to the command (see DirectedProgramResolver).
///
/// Only the lines that begin a source with "%" are read: an empty line, or a line that does not begin with "%", ends
/// them. A line of those that matches none of the forms (a comment in Japanese, say) is passed over. The keys and the
/// names are compared without regard to case, and only the names below are taken. The lines are read as ASCII bytes,
/// after a UTF-8 byte order mark, so that a source in Shift_JIS, EUC-JP, ISO-2022-JP or UTF-8 is read alike.
struct CompileDirectives: Equatable {
    static let compilerNames = ["latex", "pdflatex", "platex", "uplatex", "lualatex", "xelatex"]
    static let driverNames = ["dvipdfmx", "dvips"]

    /// The arguments that a directive may give the compiler.
    static let shellEscapeArguments: Set<String> = ["-shell-escape", "--shell-escape"]

    /// The engines that take -kanji (pTeX and upTeX).
    static let kanjiEngineNames: Set<String> = ["platex", "uplatex"]

    enum Kind: Equatable {
        case compiler
        case driver
    }

    struct Ignored: Equatable {
        let line: String
        let name: String
        let kind: Kind
    }

    /// The compiler that the first valid "% LaTeX compiler:" line names, or else the first valid "% !TEX program" one.
    var compiler: String?
    /// The DVI driver that the first valid "% DVI driver:" line names.
    var driver: String?
    /// Whether the compiler is run with -shell-escape: the line of the compiler that is taken, or a parameter line,
    /// has -shell-escape.
    var shellEscape = false
    /// The lines whose name is not one that TeX2img takes, in order.
    var ignored: [Ignored] = []
    /// The arguments ignored on the lines of the compiler and the parameter lines (all but -shell-escape), a line
    /// each, in order.
    var ignoredArguments: [IgnoredArgument] = []

    struct IgnoredArgument: Equatable {
        let line: String
        let arguments: [String]
    }

    var isEmpty: Bool { compiler == nil && driver == nil && !shellEscape }

    private static let latexCompilerLine = try! NSRegularExpression(
        pattern: #"^%[ \t]*LaTeX[ \t]+compiler[ \t]*:[ \t]*(.*?)[ \t]*$"#, options: .caseInsensitive)
    private static let dviDriverLine = try! NSRegularExpression(
        pattern: #"^%[ \t]*DVI[ \t]+driver[ \t]*:[ \t]*(.*?)[ \t]*$"#, options: .caseInsensitive)
    private static let texProgramLine = try! NSRegularExpression(
        pattern: #"^%[ \t]*!TEX[ \t]+(?:TS-)?program[ \t]*=[ \t]*(.*?)[ \t]*$"#, options: .caseInsensitive)
    private static let texParameterLine = try! NSRegularExpression(
        pattern: #"^%[ \t]*!TEX[ \t]+(?:TS-)?parameter[ \t]*=[ \t]*(.*?)[ \t]*$"#, options: .caseInsensitive)

    /// The directives at the beginning of a file; none when it cannot be read.
    static func read(fileAtPath path: String) -> CompileDirectives {
        guard let data = FileManager.default.contents(atPath: path) else { return CompileDirectives() }
        return parse(data)
    }

    static func parse(_ data: Data) -> CompileDirectives {
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }

        var texProgram: (name: String, shellEscape: Bool)?
        var compilerShellEscape = false
        var parameterShellEscape = false
        var result = CompileDirectives()
        var index = 0
        while index < bytes.count {
            // A line ends at CR, LF or CRLF.
            var end = index
            while end < bytes.count, bytes[end] != 0x0A, bytes[end] != 0x0D { end += 1 }
            let line = bytes[index..<end]
            index = end
            if index < bytes.count {
                let wasCR = bytes[index] == 0x0D
                index += 1
                if wasCR, index < bytes.count, bytes[index] == 0x0A { index += 1 }
            }
            guard line.first == 0x25 else { break } // "%": an empty line or another line ends the reading
            // A line with a byte outside ASCII matches none of the forms.
            guard line.allSatisfy({ $0 < 0x80 }), let text = String(bytes: line, encoding: .ascii) else { continue }

            if let value = value(of: latexCompilerLine, in: text) {
                let (name, arguments) = split(value)
                if compilerNames.contains(name.lowercased()) {
                    let shellEscape = result.takeArguments(arguments, of: text)
                    if result.compiler == nil {
                        result.compiler = name.lowercased()
                        compilerShellEscape = shellEscape
                    }
                } else {
                    result.ignored.append(Ignored(line: text, name: value, kind: .compiler))
                }
            } else if let value = value(of: texProgramLine, in: text) {
                let (name, arguments) = split(value)
                if compilerNames.contains(name.lowercased()) {
                    let shellEscape = result.takeArguments(arguments, of: text)
                    if texProgram == nil { texProgram = (name.lowercased(), shellEscape) }
                } else {
                    result.ignored.append(Ignored(line: text, name: value, kind: .compiler))
                }
            } else if let value = value(of: texParameterLine, in: text) {
                if result.takeArguments(words(of: value), of: text) { parameterShellEscape = true }
            } else if let name = value(of: dviDriverLine, in: text) {
                if driverNames.contains(name.lowercased()) {
                    if result.driver == nil { result.driver = name.lowercased() }
                } else {
                    result.ignored.append(Ignored(line: text, name: name, kind: .driver))
                }
            }
        }
        // "% LaTeX compiler:" comes before "% !TEX program": -shell-escape counts on the line that is taken.
        if result.compiler == nil, let texProgram {
            result.compiler = texProgram.name
            compilerShellEscape = texProgram.shellEscape
        }
        result.shellEscape = compilerShellEscape || parameterShellEscape
        return result
    }

    /// The words of a value, separated by spaces and tabs.
    private static func words(of value: String) -> [String] {
        value.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }

    /// The name of the program and the arguments after it.
    private static func split(_ value: String) -> (name: String, arguments: [String]) {
        let words = words(of: value)
        return (words.first ?? "", Array(words.dropFirst()))
    }

    /// Whether the arguments of a line have -shell-escape; the others are told as ignored, once for the line.
    private mutating func takeArguments(_ arguments: [String], of line: String) -> Bool {
        let others = arguments.filter { !Self.shellEscapeArguments.contains($0) }
        if !others.isEmpty {
            ignoredArguments.append(IgnoredArgument(line: line, arguments: others))
        }
        return others.count < arguments.count
    }

    private static func value(of regex: NSRegularExpression, in text: String) -> String? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

extension CompileDirectives {
    /// The source that the app compiles from its preamble and body, as Converter.compileAndConvert(withBody:) makes it.
    static func composedSource(preamble: String, body: String) -> String {
        String(format: "%@\n\\begin{document}\n%@\n\\end{document}", preamble, body)
    }

    /// The directives of the source that the app makes from a preamble and a body, read as the converter reads them.
    static func parse(preamble: String, body: String) -> CompileDirectives {
        parse(Data(composedSource(preamble: preamble, body: body).replacingYenWithBackslash().utf8))
    }
}

/// Finding the program that a directive names (issue #99). The program is looked for only in the folder of the program
/// that the settings run (the link's folder, not its target's) and in /Library/TeX/texbin, never on PATH or in a
/// relative folder, and one found there inside the folder of the source, the working folder or TeX2img's temporary
/// folder is never taken. The program of the settings itself, when the directive names it, is taken wherever it is,
/// as the settings run it.
enum DirectedProgramResolver {
    static let texBin = "/Library/TeX/texbin"

    enum Resolution: Equatable {
        /// The program to run, by the path found (a link keeps its name: TeX reads its format from it).
        case found(String)
        /// Not found, or found only where it cannot be trusted; the reasons are for the message.
        case notFound(reasons: [Reason])
    }

    /// Why the program was not taken. `description` is the English of the command-line tool; the app shows
    /// `localizedDescription` (its error panel is in the user's language).
    enum Reason: Equatable, CustomStringConvertible {
        /// A folder to search is inside a folder whose programs are never run.
        case folderInside(folder: String, excluded: String)
        /// The file of that name is not a regular executable file.
        case notExecutable(path: String)
        /// The file is a link to a file inside a folder whose programs are never run.
        case leadsInside(path: String, real: String, excluded: String)
        /// No file of that name in the folders searched.
        case notIn(name: String, folders: [String])

        var description: String {
            switch self {
            case .folderInside(let folder, let excluded): return "\(folder) is in \(excluded)"
            case .notExecutable(let path): return "\(path) is not an executable file"
            case .leadsInside(let path, let real, let excluded): return "\(path) leads to \(real), which is in \(excluded)"
            case .notIn(let name, let folders): return "\(name) is not in \(folders.joined(separator: " or "))"
            }
        }

        var localizedDescription: String {
            switch self {
            case .folderInside(let folder, let excluded):
                return String(format: NSLocalizedString("directiveReasonFolderInside", comment: ""), folder, excluded)
            case .notExecutable(let path):
                return String(format: NSLocalizedString("directiveReasonNotExecutable", comment: ""), path)
            case .leadsInside(let path, let real, let excluded):
                return String(format: NSLocalizedString("directiveReasonLeadsInside", comment: ""), path, real, excluded)
            case .notIn(let name, let folders):
                let separator = NSLocalizedString("directiveReasonFolderSeparator", comment: "")
                return String(format: NSLocalizedString("directiveReasonNotIn", comment: ""), name, folders.joined(separator: separator))
            }
        }
    }

    /// The path that a path names with its symbolic links resolved (realpath), or nil when it does not exist.
    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Whether a path is a folder or inside it; both are real paths.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        let folder = folder.hasSuffix("/") && folder.count > 1 ? String(folder.dropLast()) : folder
        return path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    /// - Parameters:
    ///   - name: the name in the directive (one of CompileDirectives' names).
    ///   - settingProgram: the program that the settings run, as `programPath` reads it from the command (an absolute
    ///     path; anything else gives no folder of its own).
    ///   - excludedFolders: the folders whose programs are never run (the folder of the source, the working folder and
    ///     TeX2img's temporary folder).
    static func resolve(name: String, settingProgram: String, excludedFolders: [String],
                        texBin: String = DirectedProgramResolver.texBin, fileManager: FileManager = .default) -> Resolution {
        // The program of the settings, when the directive names it, is run without the arguments of the settings:
        // a directive takes the place of the whole command (as %#! does). It is trusted as the settings are.
        if settingProgram.hasPrefix("/"), settingProgram.lastPathComponent.lowercased() == name.lowercased(),
           isRegularExecutable(settingProgram, fileManager: fileManager) {
            return .found(settingProgram)
        }
        let excluded = excludedFolders.compactMap { $0.isEmpty ? nil : (realPath($0) ?? $0) }

        var folders = [String]()
        // The folder of the program that the settings run, when that is an executable file that exists.
        if settingProgram.hasPrefix("/"), isRegularExecutable(settingProgram, fileManager: fileManager) {
            folders.append(settingProgram.deletingLastPathComponent)
        }
        if !folders.contains(texBin) { folders.append(texBin) }

        var reasons = [Reason]()
        for folder in folders {
            guard let realFolder = realPath(folder) else { continue }
            if let inside = excluded.first(where: { isInside(realFolder, $0) }) {
                reasons.append(.folderInside(folder: folder, excluded: inside))
                continue
            }
            let path = folder.appendingPathComponent(name)
            // The first folder with an executable file of that name.
            guard fileManager.isExecutableFile(atPath: path) else { continue }
            guard let real = realPath(path), isRegularExecutable(real, fileManager: fileManager) else {
                reasons.append(.notExecutable(path: path))
                continue
            }
            if let inside = excluded.first(where: { isInside(real, $0) }) {
                reasons.append(.leadsInside(path: path, real: real, excluded: inside))
                continue
            }
            return .found(path)
        }
        if reasons.isEmpty {
            reasons.append(.notIn(name: name, folders: folders))
        }
        return .notFound(reasons: reasons)
    }

    static func isRegularExecutable(_ path: String, fileManager: FileManager = .default) -> Bool {
        var directory: ObjCBool = false
        guard let real = realPath(path), fileManager.fileExists(atPath: real, isDirectory: &directory), !directory.boolValue else {
            return false
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: real),
              attributes[.type] as? FileAttributeType == .typeRegular else { return false }
        return fileManager.isExecutableFile(atPath: real)
    }
}

extension Utility {
    /// The environment that `env -0` writes: NAME=VALUE entries, each ended by a NUL byte.
    static func environment(fromNullSeparated data: Data) -> [String: String] {
        var environment = [String: String]()
        for entry in data.split(separator: 0) {
            guard let text = String(data: Data(entry), encoding: .utf8) ?? String(data: Data(entry), encoding: .isoLatin1),
                  let equals = text.firstIndex(of: "=") else { continue }
            environment[String(text[..<equals])] = String(text[text.index(after: equals)...])
        }
        return environment
    }
}

/// The profile keys with which the command-line tool tells the converter where it took the compiler and the DVI
/// driver from (a CommandSource's raw value). The app does not set them.
let LatexSourceKey = "LatexSource"
let DviDriverSourceKey = "DviDriverSource"
/// The profile key with which the app tells the converter the folders of the sources it opened (an array of paths):
/// a directive never runs a program in them.
let ImportedSourceFoldersKey = "ImportedSourceFolders"

/// Where the command-line tool took a program from, in the order in which they win (C2-3).
enum CommandSource: String {
    /// --latex (--compiler) or --dvidriver (--dviware, --dvipdfmx).
    case option
    /// A directive at the beginning of the source.
    case directive
    /// TEX2IMG_LATEX or TEX2IMG_DVIDRIVER.
    case environment
    /// The fixed default: pdflatex, dvipdfmx.
    case fixedDefault = "default"

    static let latexEnvironmentVariable = "TEX2IMG_LATEX"
    static let dviDriverEnvironmentVariable = "TEX2IMG_DVIDRIVER"

    func description(for kind: CompileDirectives.Kind) -> String {
        switch self {
        case .option: return kind == .compiler ? "--latex" : "--dvidriver"
        case .directive: return "a directive in the source"
        case .environment: return "$" + (kind == .compiler ? Self.latexEnvironmentVariable : Self.dviDriverEnvironmentVariable)
        case .fixedDefault: return "the default"
        }
    }
}
