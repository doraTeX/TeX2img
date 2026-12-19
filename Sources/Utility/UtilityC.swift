import Foundation

class UtilityC: NSObject {
    private static let whichPath = "/usr/bin/which"
    private static let resourcesDir = "TeX2img.app/Contents/Resources"

    private static func guiPaths() -> [String] {
        let home = NSHomeDirectory()
        return [
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Applications"),
            home,
            "/Applications",
            "/Applications/TeXLive",
        ]
    }

    private static func additionalSearchPath() -> String {
        var results = [String]()
        for guiPath in guiPaths() {
            let mupdfPath = guiPath.appendingPathComponent(resourcesDir.appendingPathComponent("mupdf"))
            let pdftopsPath = guiPath.appendingPathComponent(resourcesDir.appendingPathComponent("pdftops"))
            results.append(mupdfPath)
            results.append(pdftopsPath)
        }
        return results.joined(separator: ":")
    }

    private static func processEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let additional = additionalSearchPath()
        let currentPath = environment["PATH"] ?? ""
        environment["PATH"] = "\(additional):\(currentPath)"
        return environment
    }

    static func printStdErr(_ message: String) {
        guard let data = message.data(using: .utf8) else { return }
        FileHandle.standardError.write(data)
    }

    static func suggestLatexOption() {
        printStdErr("If you want to use another LaTeX compiler, specify it with the --latex option, the environment variable TEX2IMG_LATEX or a directive at the beginning of the source (see tex2img --help).\n")
    }

    static func checkWhich(_ cmdName: String) -> Bool {
        return getPath(cmdName) != nil
    }

    /// The folder of this executable, with symbolic links resolved. Not from argv[0]: when the shell finds
    /// tex2img on PATH, argv[0] is only the typed name, and it would be read from the current folder.
    private static let executableDirectory: String? = {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN)) // PROC_PIDPATHINFO_MAXSIZE
        guard proc_pidpath(getpid(), &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().deletingLastPathComponent().path
    }()

    static func bundledToolPath(_ toolName: String, in subdirectory: String) -> String? {
        guard let executableDirectory else { return nil }
        let candidates = [
            executableDirectory.appendingPathComponent(subdirectory).appendingPathComponent(toolName),
            executableDirectory.appendingPathComponent("../Resources/\(subdirectory)/\(toolName)"),
            executableDirectory.appendingPathComponent("../../Resources/\(subdirectory)/\(toolName)"),
            executableDirectory.appendingPathComponent("TeX2img.app/Contents/Resources/\(subdirectory)/\(toolName)"),
        ]

        for candidate in candidates {
            let standardized = candidate.standardizingPath
            if FileManager.default.isExecutableFile(atPath: standardized) {
                return standardized
            }
        }
        return nil
    }

    static func mudrawPath() -> String? {
        return getPath("mudraw")
    }

    /// - Parameter directory: the folder from which a relative folder of PATH is read (by default the current one).
    static func getPath(_ cmdName: String, atDirectory directory: String? = nil) -> String? {
        // 別の場所に残る旧TeX2imgのライブラリを使わないよう、実行中の配布物を優先する。
        // 絶対パス等を明示された場合はこの分岐に入らず、指定を尊重する。
        let bundled: String?
        switch cmdName {
        case "mudraw":
            bundled = bundledToolPath("mudraw", in: "mupdf")
        case "pdftops", "xpdf-pdftops":
            bundled = bundledToolPath("pdftops", in: "pdftops")
        case "epstopdf":
            bundled = bundledToolPath("epstopdf", in: "")
        default:
            bundled = nil
        }
        if let bundled = bundled { return bundled }

        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: whichPath)
        task.arguments = [cmdName]
        if let directory { task.currentDirectoryURL = URL(fileURLWithPath: directory) }
        task.environment = processEnvironment()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        // Only the line feed that which ends its line with is taken away: spaces and line breaks at either end belong to
        // the names of the folder and the program.
        var output = pipe.stringValue.unicodeScalars
        if output.last == "\n" { output.removeLast() }
        return output.isEmpty ? nil : absoluteProgramPath(String(output), from: directory ?? FileManager.default.currentDirectoryPath)
    }

    /// A program found in a relative folder of PATH, as a full path from `directory` (the folder it was looked for
    /// from), so that it is run from another folder too: the folder resolved as the system does, links and ".." in the
    /// order they come, and the name that was looked for after it, so that a program started by its name (a link to
    /// another TeX program) keeps it. When the folder cannot be resolved, or the path would be too long to start the
    /// program by, the folder is kept as it was given, after `directory` (TeXShop 6.01); so too when the folder resolved
    /// has a colon that the one given has not, as its folder is put in the PATH of the commands, which a colon would
    /// split. A full path is kept as it is.
    static func absoluteProgramPath(_ found: String, from directory: String) -> String {
        guard !found.hasPrefix("/") else { return found }
        let name = (found as NSString).lastPathComponent
        let folder = (directory as NSString).appendingPathComponent((found as NSString).deletingLastPathComponent)
        let given = (folder as NSString).appendingPathComponent(name)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(FileManager.default.fileSystemRepresentation(withPath: folder), &buffer) != nil else { return given }
        let resolvedFolder = String(cString: buffer)
        if resolvedFolder.utf8.contains(0x3A) && !folder.utf8.contains(0x3A) { return given }
        let resolved = (resolvedFolder as NSString).appendingPathComponent(name)
        // Measured as the system takes it (decomposed), as TeXShop does.
        return strlen(FileManager.default.fileSystemRepresentation(withPath: resolved)) < Int(PATH_MAX) ? resolved : given
    }
}