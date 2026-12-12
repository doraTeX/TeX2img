import Foundation
import Darwin

// Mirrors TeXShop's TSEnginePathDiscovery, adapted to individual TeX2img commands.
enum EnginePathDiscovery {
    struct Candidate {
        let path: String
        let version: String
        let year: Int
        /// The release as the banner names it ("TeX Live 2027/dev", "Web2C 2026"), and whether it is a development build
        /// (TeXShop 6.00).
        var release: String = ""
        var dev: Bool = false
        /// What the first launch found out about this path (the files of the template it lacks), shown after it.
        var note: String = ""
        var label: String {
            let name = release.isEmpty ? (year > 0 ? "TeX Live \(year)" : "") : release
            let description = [name, version].filter { !$0.isEmpty }.joined(separator: " ")
            // Why a path did not pass comes before the path: a pop-up cuts a long title at its end.
            return "\(description.isEmpty ? "?" : description)" + (note.isEmpty ? "" : " — \(note)") + " — \(path)"
        }
    }

    /// The line of --version output that is the program's banner: its own name (a TeX engine, dvips or dvipdfmx, as they
    /// call themselves) followed by its version number, as "e-upTeX 3.14…", "This is LuaHBTeX, Version 1.18.0…" or "This is dvipdfmx Version 2024…". Other
    /// lines (a wrapper's own words, warnings, copyright) are never read for a version or a release, even when they name
    /// TeX Live. Only output without such a line is read from its first line that is not empty (TeXShop 6.00).
    static func bannerLine(in output: String) -> String {
        let lines = output.components(separatedBy: .newlines)
        // The names the engines and drivers give themselves; a wrapper's own name ("TeXWrapper 2.0") is not one of them.
        let names = ["pdfTeX", "e-pTeX", "e-upTeX", "pTeX", "upTeX", "e-TeX", "XeTeX", "LuaTeX", "LuaHBTeX", "LuajitTeX",
                     "LuajitHBTeX", "TeX", "dvips\\(k\\)", "dvips", "xdvipdfmx", "dvipdfmx", "dvipdfm"]
        let banner = try? NSRegularExpression(pattern: #"^\s*(?:This is )?(?:"# + names.joined(separator: "|") + #"),? (?:[Vv]ersion )?[0-9]"#)
        if let line = lines.first(where: { banner?.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }) { return line }
        return lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
    }

    /// The release named in a --version banner (bannerLine): name, year and whether it is a development build; nil when
    /// none. Between releases the sources say "YYYY/dev"; distributors may append "/Name". Builds outside TeX Live say
    /// "Web2C". "dev" counts only as a whole component, so that "/dev-tools" stays a distributor's name (TeXShop 6.00).
    static func release(inBanner output: String) -> (name: String, year: Int, dev: Bool)? {
        let line = bannerLine(in: output)
        guard let regex = try? NSRegularExpression(pattern: #"(?:TeX Live|Web2C) ([0-9]{4})(/dev(?=[/)\s]|$))?"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let whole = Range(match.range, in: line), let year = Range(match.range(at: 1), in: line) else { return nil }
        return (String(line[whole]), Int(line[year]) ?? 0, match.range(at: 2).location != NSNotFound)
    }

    /// The candidate to select first: the newest release a banner names; without one, the first (TeXShop 6.00).
    static func preselectedIndex(_ candidates: [Candidate]) -> Int {
        candidates.firstIndex { $0.year > 0 && !$0.dev } ?? 0
    }

    static func texLivePaths(roots: [String]) -> [String] {
        #if arch(arm64)
        let platforms = ["universal-darwin", "arm64-darwin", "x86_64-darwin", "x86_64-darwinlegacy"]
        #else
        let platforms = ["universal-darwin", "x86_64-darwin", "x86_64-darwinlegacy"]
        #endif
        return roots.flatMap { root in
            let years = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
            return years.filter { $0.count == 4 && $0.allSatisfy(\.isNumber) }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                .flatMap { year in platforms.map { "\(root)/\(year)/bin/\($0)" } }
        }
    }

    static func normalizedPaths(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.compactMap {
            let expanded = ($0.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
            guard (expanded as NSString).isAbsolutePath else { return nil }
            let path = (expanded as NSString).standardizingPath
            return seen.insert(path).inserted ? path : nil
        }
    }

    static let texBin = "/Library/TeX/texbin"
    /// The link of MacTeX before OS X 10.11, which cannot exist on the macOS versions TeX2img runs on.
    static let retiredTeXBin = "/usr/texbin"

    /// A command saved with /usr/texbin runs from /Library/TeX/texbin instead, as TeXShop 6.00 does at launch.
    /// The arguments, and a quote around the command, stay as they are.
    static func replacingRetiredTeXBin(_ command: String) -> String {
        let leading = command.prefix { $0 == " " || $0 == "\t" }
        var rest = command.dropFirst(leading.count)
        var quote = ""
        if let first = rest.first, first == "\"" || first == "'" {
            quote = String(first)
            rest = rest.dropFirst()
        }
        guard rest.hasPrefix(retiredTeXBin + "/") else { return command }
        return leading + quote + texBin + rest.dropFirst(retiredTeXBin.count)
    }

    static func systemSearchPaths() -> [String] {
        let files = ["/etc/paths"] + ((try? FileManager.default.contentsOfDirectory(atPath: "/etc/paths.d")) ?? [])
            .sorted().map { "/etc/paths.d/\($0)" }
        var paths = files.flatMap { ((try? String(contentsOfFile: $0, encoding: .utf8)) ?? "").components(separatedBy: .newlines) }
        paths += (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        paths += [texBin, "/Applications/TeXLive/Library/mactexaddons/bin"]
        paths += texLivePaths(roots: ["/Applications/TeXLive", "/Applications/TeXLive/Library/texlive", "/Applications/TeXLive/texlive", "/usr/local/texlive", "/opt/texlive"])
        paths += ["/Applications/UpTeX.app/Contents/Resources/TEX/texbin", "/Applications/UpTeX.app/Contents/Resources/texbin", "/Applications/UpTeX.app/teTeX/bin", "/Applications/pTeX.app/teTeX/bin", "/usr/local/teTeX/bin", "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/sw/bin"]
        return normalizedPaths(paths)
    }

    static func isExecutable(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }

    // Never invoke a shell; bound runtime and output even for broken/custom executables.
    static func versionOutput(_ path: String, timeout: TimeInterval = 2) -> String? {
        guard let result = boundedOutput(path, arguments: ["--version"], timeout: timeout),
              !result.timedOut, !result.tooLong, result.status == 0 else { return nil }
        return result.output
    }

    /// Runs a program without a shell for at most `timeout` seconds and reads at most 64 KiB of its standard output;
    /// nil when it cannot be started.
    static func boundedOutput(_ path: String, arguments: [String], timeout: TimeInterval)
        -> (output: String?, status: Int32, timedOut: Bool, tooLong: Bool)? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = pipe
        do { try task.run() } catch { return nil }
        defer {
            pipe.fileHandleForReading.closeFile()
            pipe.fileHandleForWriting.closeFile()
        }
        let fd = pipe.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) != -1 else {
            kill(task.processIdentifier, SIGKILL)
            task.waitUntilExit()
            return nil
        }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var timedOut = false
        var tooLong = false
        repeat {
            let exited = !task.isRunning
            while true {
                let count = read(fd, &buffer, buffer.count)
                if count <= 0 { break }
                if ProcessInfo.processInfo.systemUptime > deadline {
                    timedOut = true
                    break
                }
                if data.count + count > 65536 {
                    tooLong = true
                    break
                }
                data.append(contentsOf: buffer.prefix(count))
            }
            if ProcessInfo.processInfo.systemUptime > deadline { timedOut = true }
            if timedOut || tooLong || exited { break }
            Thread.sleep(forTimeInterval: 0.01)
        } while true
        if task.isRunning { kill(task.processIdentifier, SIGKILL) }
        task.waitUntilExit()
        return (String(data: data, encoding: .utf8), task.terminationStatus, timedOut, tooLong)
    }

    static func capture(_ pattern: String, in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return "" }
        return String(text[range])
    }

    /// - Parameter accepts: whether a path may be a candidate, asked of every executable path before the paths of one
    ///   file are taken as one (the first launch's check of the template's files), so that a path that is not
    ///   accepted leaves the place to another path of the same file.
    static func candidates(program: String, paths: [String], currentDirectory: String = "",
                           accepts: ((String) -> Bool)? = nil) -> [Candidate] {
        guard !program.isEmpty, !program.contains("/") else { return [] }
        var seen = Set<String>()
        var matches: [(Int, Candidate)] = []
        let preferred = paths.contains(texBin) ? [texBin] : []
        for directory in normalizedPaths(preferred + [currentDirectory] + paths) {
            let path = (directory as NSString).appendingPathComponent(program)
            guard isExecutable(path) else { continue }
            let identity = (path as NSString).resolvingSymlinksInPath
            if let accepts, !accepts(path) { continue }
            guard !seen.contains(identity) else { continue }
            guard let output = versionOutput(path) else { continue }
            seen.insert(identity)
            let release = program == "gs" ? nil : release(inBanner: output)
            let version = program == "gs" ? capture(#"^\s*([0-9]+(?:\.[0-9]+)+)"#, in: output)
                : capture(#"^[^\n]*?\s([0-9]+(?:[.\-][0-9]+)*)"#, in: bannerLine(in: output))
            matches.append((matches.count, Candidate(path: path, version: version, year: release?.year ?? 0,
                                                     release: release?.name ?? "", dev: release?.dev ?? false)))
        }
        return matches.sorted { a, b in
            let ak = a.1.year > 0 || !a.1.version.isEmpty, bk = b.1.year > 0 || !b.1.version.isEmpty
            if ak != bk { return ak }
            if a.1.year != b.1.year { return a.1.year > b.1.year }
            // "YYYY/dev" is the trunk before the YYYY release, so it is older than that release.
            if a.1.dev != b.1.dev { return b.1.dev }
            let order = a.1.version.compare(b.1.version, options: .numeric)
            return order == .orderedSame ? a.0 < b.0 : order == .orderedDescending
        }.map { $0.1 }
    }
}

/// The first launch's choice of the programs (C2-1): the targets of the automatic detection tried in order, each
/// engine found taken only when kpsewhich next to it finds every file that the target's template reads.
enum FirstLaunchTemplates {
    /// The tags of the targets in the pop-up of Settings, in the order they are tried: for Japanese (the first
    /// preferred language's code is "ja"), upLaTeX first; otherwise pdfLaTeX first.
    static func targetTags(preferredLanguages: [String] = Locale.preferredLanguages) -> [Int] {
        let code = preferredLanguages.first?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() }
        return code == "ja" ? [3, 2, 5, 4, 1, 6] : [1, 6]
    }

    /// The files that each template reads directly (its \documentclass and \usepackage), but xcolor where the
    /// template reads it only when it is there (alternativeFiles). Tests check this against the templates.
    static let requiredFiles: [String: [String]] = [
        "pdfLaTeX": ["article.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty"],
        "pLaTeX + dvipdfmx": ["jsarticle.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
        "upLaTeX + dvipdfmx": ["jsarticle.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
        "XeLaTeX (Japanese)": ["bxjsarticle.cls", "zxjatype.sty", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
        "LuaLaTeX (Japanese)": ["jlreq.cls", "luatexja-preset.sty", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
        "LaTeX + dvips + gs": ["article.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty"],
        "pLaTeX + dvips + gs": ["jsarticle.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
        "upLaTeX + dvips + gs": ["jsarticle.cls", "amsmath.sty", "amssymb.sty", "graphicx.sty", "xcolor.sty"],
    ]

    /// The files of which a template reads one: \IfFileExists{xcolor.sty}{\usepackage{xcolor}}{\usepackage{color}}.
    static let alternativeFiles: [String: [[String]]] = [
        "pdfLaTeX": [["xcolor.sty", "color.sty"]],
        "LaTeX + dvips + gs": [["xcolor.sty", "color.sty"]],
    ]

    enum Check: Equatable {
        case passed
        case missing([String])
        case noKpsewhich
        case timedOut
        case failed
    }

    static let kpsewhichTimeout: TimeInterval = 2

    /// The kpsewhich for an engine's path: the one in the same folder, else the one in the folder of its real file.
    static func kpsewhichPath(forEngine path: String) -> String? {
        let besides = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent("kpsewhich")
        if EnginePathDiscovery.isExecutable(besides) { return besides }
        let real = (path as NSString).resolvingSymlinksInPath
        let underReal = ((real as NSString).deletingLastPathComponent as NSString).appendingPathComponent("kpsewhich")
        return EnginePathDiscovery.isExecutable(underReal) ? underReal : nil
    }

    /// Asks kpsewhich, once, for all the files at a time, as the engine finds them (-progname): every file of files,
    /// and one file at least of each group of alternatives.
    static func check(engine path: String, files: [String], alternatives: [[String]] = [],
                      timeout: TimeInterval = kpsewhichTimeout) -> Check {
        guard let kpsewhich = kpsewhichPath(forEngine: path) else { return .noKpsewhich }
        let progname = (path as NSString).lastPathComponent
        let asked = files + alternatives.flatMap { $0 }.filter { !files.contains($0) }
        guard let result = EnginePathDiscovery.boundedOutput(kpsewhich, arguments: ["-progname=\(progname)"] + asked,
                                                             timeout: timeout) else { return .failed }
        if result.timedOut { return .timedOut }
        guard !result.tooLong, let output = result.output else { return .failed }
        let found = Set(output.components(separatedBy: .newlines).filter { !$0.isEmpty }.map { ($0 as NSString).lastPathComponent })
        let missing = files.filter { !found.contains($0) }
            + alternatives.filter { !$0.contains(where: found.contains) }.map { $0.joined(separator: "/") }
        return missing.isEmpty ? .passed : .missing(missing)
    }

    /// What the window shows after a path that did not pass.
    static func note(for check: Check, japanese: Bool) -> String {
        switch check {
        case .passed: return ""
        case .missing(let files):
            return japanese ? "\(files.joined(separator: "・"))がありません" : "\(files.joined(separator: ", ")) not found"
        case .noKpsewhich: return japanese ? "確認できません（kpsewhichがありません）" : "cannot be checked (no kpsewhich)"
        case .timedOut: return japanese ? "確認できません（時間切れ）" : "cannot be checked (timed out)"
        case .failed: return japanese ? "確認できません" : "cannot be checked"
        }
    }

    /// The engine and the DVI driver of a target, from its title ("upLaTeX + dvipdfmx" → uplatex, dvipdfmx); the
    /// driver is nil for an engine that makes PDF.
    static func programs(ofTarget title: String) -> (engine: String, dviDriver: String?) {
        let engine = title.lowercased().components(separatedBy: " ").first ?? ""
        if title.contains("dvips") { return (engine, "dvips") }
        if title.contains("dvipdfmx") { return (engine, "dvipdfmx") }
        return (engine, nil)
    }
}
