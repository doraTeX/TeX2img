import Foundation

class ControllerC: NSObject, OutputController {
    /// The folder in which tex2img was started: programs are looked for on PATH from there, as the options are read,
    /// also after the conversion has moved to its working folder.
    private let launchDirectory = FileManager.default.currentDirectoryPath

    var mudrawPath = "mudraw"
    private static let runningTaskLock = NSLock()
    private static var runningTask: Process?
    private static var runningGroup: pid_t = 0
    /// A signal came: no further command is launched (tex2img is ending).
    private static var interrupted = false
    private static var signalSources: [DispatchSourceSignal] = []

    /// Ctrl-C (and a termination or hang-up signal) stops the running command with what it started, then
    /// tex2img. The commands run in process groups of their own, which Ctrl-C to tex2img's group does not reach.
    static func stopRunningCommandOnSignals() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler {
                runningTaskLock.lock()
                interrupted = true
                let task = runningTask
                let group = runningGroup
                runningTaskLock.unlock()
                // As the GUI's Abort: SIGTERM to the process group of the command (TeX can take Ctrl-C as an
                // interruption and go on), then SIGKILL to what remains.
                if let task {
                    Utility.stopCommand(task, group: group)
                }
                exit(128 + signalNumber)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    /// Launches a command and records it, under the lock that the signal handler takes: a signal before the launch keeps
    /// the command from running, and one after it finds the command with its process group.
    private static func launch(_ task: Process) -> Bool {
        runningTaskLock.lock()
        defer { runningTaskLock.unlock() }
        guard !interrupted, (try? task.run()) != nil else { return false }
        runningTask = task
        runningGroup = Utility.processGroup(of: task)
        return true
    }

    private static func setRunningTask(_ task: Process?) {
        runningTaskLock.lock()
        runningTask = task
        runningGroup = task.map(Utility.processGroup(of:)) ?? 0
        runningTaskLock.unlock()
    }

    /// The encoding of TeX's output, from the kanji encoding.
    var outputEncoding: String.Encoding = .utf8
    /// The command-line tool's shell has the PATH it was started with.
    var commandSearchPath: String { ProcessInfo.processInfo.environment["PATH"] ?? "" }
    func execCommand(_ command: String,
                           atDirectory path: String,
                           withArguments arguments: [String],
                           quiet: Bool) -> Bool {
        execCommand(command, shownAs: command, atDirectory: path, withArguments: arguments, quiet: quiet)
    }

    func execCommand(_ command: String,
                     shownAs shown: String,
                     atDirectory path: String,
                     withArguments arguments: [String],
                     quiet: Bool) -> Bool {
        var tail = " "
        for argument in arguments {
            tail += argument + " "
        }
        tail += "2>&1"
        return runCommand(executable: "/bin/sh", arguments: ["-c", command + tail], environment: nil, display: shown + tail,
                          atDirectory: path, outputEncoding: outputEncoding, quiet: quiet)
    }

    func execProgram(_ executablePath: String,
                     atDirectory path: String,
                     withArguments arguments: [String],
                     environment: [String: String],
                     outputKanji: String?,
                     quiet: Bool) -> Bool {
        let display = ([executablePath] + arguments).map { $0.quotingCommandPathIfNeeded() }.joined(separator: " ")
        let encoding = outputKanji.map { ConsoleOutputDecoder.encoding(forKanji: $0) } ?? outputEncoding
        return runCommand(executable: executablePath, arguments: arguments, environment: environment, display: display,
                          atDirectory: path, outputEncoding: encoding, quiet: quiet)
    }

    func shellEnvironment(_ commands: String, atDirectory path: String, quiet: Bool) -> [String: String]? {
        let task = Process()
        let pipe = Pipe()
        let errorPipe = Pipe()
        task.currentDirectoryURL = URL(fileURLWithPath: path)
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", commands + "/usr/bin/env -0"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = errorPipe
        guard Self.launch(task) else { return nil }
        // Read at the same time: either pipe could fill up while the other is read.
        var errorData = Data()
        let errorReading = DispatchGroup()
        errorReading.enter()
        DispatchQueue.global().async {
            errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            errorReading.leave()
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        errorReading.wait()
        task.waitUntilExit()
        Self.setRunningTask(nil)
        if let message = String(data: errorData, encoding: .utf8), !message.isEmpty {
            appendOutputAndScroll(message, quiet: quiet)
        }
        guard task.terminationStatus == 0 else { return nil }
        return Utility.environment(fromNullSeparated: data)
    }

    private func runCommand(executable: String,
                            arguments: [String],
                            environment: [String: String]?,
                            display: String,
                            atDirectory path: String,
                            outputEncoding: String.Encoding,
                            quiet: Bool) -> Bool {
        FileManager.default.changeCurrentDirectoryPath(path)

        appendOutputAndScroll(String(format: "$ %@\n", display), quiet: quiet)

        let task = Process()
        let pipe = Pipe()
        task.currentDirectoryURL = URL(fileURLWithPath: path)
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        if let environment { task.environment = environment }
        task.standardOutput = pipe
        task.standardError = pipe

        // Output in pieces that divide characters or lines is read whole (TeXShop's console reading).
        let reader = ConsolePipeReader(handle: pipe.fileHandleForReading, decoder: ConsoleOutputDecoder(encoding: outputEncoding),
                                       showsPausedLine: false) { [weak self] text in
            self?.appendOutputAndScroll(text, quiet: quiet)
        }

        guard Self.launch(task) else {
            reader.cancel()
            return false
        }

        task.waitUntilExit()
        Self.setRunningTask(nil)
        reader.finish()
        return task.terminationStatus == 0
    }

    func prepareOutputTextView() {
    }

    func releaseOutputTextView() {
    }

    func showOutputWindow() {
    }

    func showMainWindow() {
    }

    func latexExists(atPath latexPath: String,
                           dviDriverPath: String?,
                           gsPath: String) -> Bool {
        if !UtilityC.checkWhich(latexPath) {
            showNotFoundError(latexPath.lastPathComponent)
            UtilityC.suggestLatexOption()
            return false
        }
        if let dviDriverPath, !dviDriverExists(atPath: dviDriverPath) {
            return false
        }
        if !UtilityC.checkWhich(gsPath) {
            showNotFoundError(gsPath.programName)
            return false
        }
        return true
    }

    func dviDriverExists(atPath dviDriverPath: String) -> Bool {
        // Looked for as when it is run (resolvedCommand): from the folder where tex2img was started.
        if pathFromLaunchDirectory(dviDriverPath) == nil {
            showNotFoundError(dviDriverPath.lastPathComponent)
            UtilityC.printStdErr("Specify the DVI driver with --dvidriver or $\(CommandSource.dviDriverEnvironmentVariable), or use a LaTeX compiler that makes PDF files.\n")
            return false
        }
        return true
    }

    func showDirectiveError(name: String, kind: CompileDirectives.Kind, reasons: [DirectedProgramResolver.Reason]) {
        let role = kind == .compiler ? "LaTeX compiler" : "DVI driver"
        let option = kind == .compiler ? "--latex" : "--dvidriver"
        UtilityC.printStdErr("tex2img: [Error] The \(role) \(name) that a directive at the beginning of the source names cannot be used: "
                             + reasons.map(\.description).joined(separator: "; ") + ".\nInstall it, or specify the \(role) with \(option).\n")
    }

    /// The program found on PATH (or the path given) from the folder where tex2img was started, as an absolute path
    /// of an executable file; nil when there is none. A relative folder of PATH gives a path from the folder where
    /// tex2img was started (UtilityC.absoluteProgramPath).
    private func pathFromLaunchDirectory(_ program: String) -> String? {
        guard let path = UtilityC.getPath(program, atDirectory: launchDirectory) else { return nil }
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    /// The command with its program found from the folder where tex2img was started; as it is when not found (it is
    /// then not run: dviDriverExists looks for it in the same way).
    func resolvedCommand(_ command: String) -> String {
        guard let path = pathFromLaunchDirectory(command.programPath) else { return command }
        return path.quotingCommandPathIfNeeded().appendingStringSeparatedBySpace(command.argumentsString)
    }

    func showDefaultCompilerHint() {
        UtilityC.printStdErr("""
            tex2img: The LaTeX compiler was the default, pdflatex. For another compiler, write a directive such as \
            "% LaTeX compiler: platex" at the beginning of the source, set $\(CommandSource.latexEnvironmentVariable) \
            (export \(CommandSource.latexEnvironmentVariable)=platex), or use --latex. See tex2img --help.

            """)
    }

    // The helpers are looked for from the folder where tex2img was started, as when they were found at launch: the
    // conversion works in another folder, where a relative folder of PATH is another one.
    func epstopdfExists() -> Bool {
        if pathFromLaunchDirectory("epstopdf") == nil {
            showNotFoundError("epstopdf")
            return false
        }
        return true
    }

    func mudrawExists() -> Bool {
        if FileManager.default.isExecutableFile(atPath: mudrawPath) {
            return true
        }
        if pathFromLaunchDirectory("mudraw") != nil {
            return true
        }
        showNotFoundError("mudraw")
        return false
    }

    func pdftopsExists() -> Bool {
        if pathFromLaunchDirectory("xpdf-pdftops") == nil && pathFromLaunchDirectory("pdftops") == nil {
            showNotFoundError("pdftops")
            UtilityC.printStdErr("tex2img: [Error] Place GUI app (TeX2img.app) in /Applications.\n")
            return false
        }
        return true
    }

    func showNotFoundError(_ aPath: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] Command \"%@\" cannot be found.\nCheck the environment variable $PATH.\n", aPath))
    }

    func showExtensionError() {
        UtilityC.printStdErr("tex2img: [Error] The extension of output file must be either eps/pdf/jpg/png/gif/tiff/bmp/svg.\n")
    }

    func showFileFormatError(_ aPath: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] Invalid file format: %@\n", aPath))
    }

    func showFileGenerationError(_ aPath: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be created, and so generation has been aborted.\nCheck permission.\n", aPath))
    }

    func showExecError(_ command: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be executed.\nCheck errors in the source code.\n", command))
    }

    func showCannotOverwriteError(_ path: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be overwritten.\n", path))
    }

    func showSameInputOutputError(_ path: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] The output file %@ is the input file. Specify another output file.\n", path))
    }

    func showCannotCreateDirectoryError(_ dir: String) {
        UtilityC.printStdErr(String(format: "tex2img: [Error] Directory %@ cannot be overwritten.\n", dir))
    }

    func showCompileError() {
        UtilityC.printStdErr("tex2img: [Error] A TeX compile error occurred.\nCheck errors in the source code.\n")
    }

    func showImageSizeError() {
        UtilityC.printStdErr("tex2img: [Error] An image format error occurred.\nThe image size may be too large.\nTry lower the resolution level.\n")
    }

    func showImageTooSmallError() {
        UtilityC.printStdErr("tex2img: [Error] An image format error occurred.\nThe image size may be too small.\nTry a higher resolution level.\n")
    }

    func showVectorScaleError(_ error: VectorScaleError) {
        switch error {
        case .oldGhostscript:
            UtilityC.printStdErr("tex2img: [Error] This Ghostscript is too old to scale vector images.\nSet the resolution level to 5 (actual size), or use Ghostscript 9.15 or later.\n")
        case .unreadableEPS(let path):
            UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be scaled.\nThe header of the EPS file (%%%%BoundingBox and the like) or its last line, %%%%EOF, cannot be read.\nTry the resolution level 5 (actual size).\n", path))
        case .unreadableSVG(let path):
            UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be scaled.\nThe width and height of the SVG file cannot be read.\nTry the resolution level 5 (actual size).\n", path))
        case .tooSmallPDF(let path):
            UtilityC.printStdErr(String(format: "tex2img: [Error] %@ cannot be scaled.\nA side of the scaled PDF page would be shorter than 0.1 bp. TeX2img needs every side to be 0.1 bp or longer, as Ghostscript writes sizes in steps of 0.01 bp.\nRaise the resolution level.\n", path))
        }
    }

    func showPermissionError(_ permission: PrivacyPermission, appName: String?) {
        let message: String
        switch permission {
        case .automation:
            message = "tex2img is not allowed to control \(appName ?? "other applications").\nAllow it in Automation"
        case .accessibility:
            if #available(macOS 27.3, *) {
                message = "tex2img is not allowed to send keystrokes.\nAllow it in System & App Protection Override"
            } else {
                message = "tex2img is not allowed to send keystrokes.\nAllow it in Accessibility"
            }
        }
        UtilityC.printStdErr("tex2img: [Error] \(message): \(permission.settingsURL.absoluteString)\n")
    }

    func showPasteError(_ failure: PasteFailure, appName: String) {
        let reason: String
        switch failure {
        case .noDocument: reason = "No document is open in \(appName)."
        case .notFrontmost: reason = "\(appName) did not come to the front."
        case .notResponding: reason = "\(appName) is not responding."
        case .systemEventsNotResponding: reason = "System Events is not responding."
        case .timedOut: reason = "It took too long."
        case .clipboardChanged: reason = "The clipboard was changed before pasting."
        case .other(let message): reason = message
        }
        UtilityC.printStdErr("tex2img: [Error] Could not paste the generated files into \(appName).\n\(reason)\n")
    }

    func showIllustratorPlacementError(_ detail: String) {
        UtilityC.printStdErr("tex2img: [Error] Could not place the generated files in Adobe Illustrator.\n\(detail)\n")
    }

    func appendOutputAndScroll(_ str: String, quiet: Bool) {
        if !quiet {
            print(str, terminator: "")
        }
    }

    func showErrorsIgnoredWarning() {
        UtilityC.printStdErr("tex2img: [Warning] Some errors were ignored. The result may be different from what you expected.\n")
    }

    func showTextMayDifferWarning() {
        UtilityC.printStdErr("tex2img: [Warning] The text that can be searched and copied may not be the same as in the original.\n")
    }

    func showPageSkippedWarning(_ pages: [Int]) {
        if pages.count > 1 {
            let joined = pages.map(String.init).joined(separator: ", ")
            UtilityC.printStdErr(String(format: "tex2img: [Warning] Page %@ were empty and they were skipped.\n", joined))
        } else if let page = pages.first {
            UtilityC.printStdErr(String(format: "tex2img: [Warning] Page %ld was empty and it was skipped.\n", page))
        }
    }

    func showWhitePageWarning(_ pages: [Int]) {
        if pages.count > 1 {
            let joined = pages.map(String.init).joined(separator: ", ")
            UtilityC.printStdErr(String(format: "tex2img: [Warning] Page %@ were empty and white pages were generated.\n", joined))
        } else if let page = pages.first {
            UtilityC.printStdErr(String(format: "tex2img: [Warning] Page %ld was empty and a white page was generated.\n", page))
        }
    }

    func previewFiles(_ files: [String], withApplication app: String) {
        Utility.previewFiles(files, app: app)
    }

    func printResult(_ generatedFiles: [String], quiet: Bool) {
        let count = generatedFiles.count
        guard !quiet else { return }

        appendOutputAndScroll("\n", quiet: quiet)

        if count > 1 {
            appendOutputAndScroll(String(format: "TeX2img: %ld files were generated.\n", count), quiet: quiet)
            appendOutputAndScroll("Generated files:\n", quiet: quiet)
        } else {
            appendOutputAndScroll(String(format: "TeX2img: %ld file was generated.\n", count), quiet: quiet)
            appendOutputAndScroll("Generated file:\n", quiet: quiet)
        }

        for path in generatedFiles {
            appendOutputAndScroll(String(format: "%@\n", path), quiet: quiet)
        }
    }

    func generationDidFinish(_ status: ExitStatus) {
    }

    func exitCurrentThreadIfTaskKilled() -> Bool {
        false
    }
}