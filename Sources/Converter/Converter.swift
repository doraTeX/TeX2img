import AppKit
import Foundation
import ImageIO
import Quartz
import UniformTypeIdentifiers

private let resolutionScale = 5.0
/// The pixels per point of a bitmap image: those of a Retina screen, on every screen, so that the size of the image does
/// not depend on the Mac.
private let bitmapDensity: CGFloat = 2
private let emptyBBox = "%%BoundingBox: 0 0 0 0\n"
private let eaKey = "com.loveinequality.TeX2img"
private let targetExtensions = ["eps", "pdf", "svg", "svgz", "jpg", "png", "gif", "tiff", "bmp"]
private let bitmapExtensions = ["png", "jpg", "gif", "tiff", "bmp"]
private let mergeableExtensions = ["pdf", "tiff", "gif", "svg", "svgz"]
private let vectorExtensions = ["pdf", "eps", "svg", "svgz"]
/// The largest side of a page, in bp, that Ghostscript's pdfwrite takes (2^23 pixels at its 720 dpi).
private let maximumScaledPDFSide = 838_860.0
/// The shortest side of a scaled PDF page (bp): Ghostscript writes the size to 0.01 bp, which would change a shorter
/// side by more than 5 %.
private let minimumScaledPDFSide = 0.1

/// Why a vector image cannot be scaled (a resolution level other than 5).
enum VectorScaleError {
    /// Ghostscript older than 9.15 (epswrite): the images are not scaled with it.
    case oldGhostscript
    /// An EPS file whose header comments, bounding box or %%EOF line are not as the scaling needs them.
    case unreadableEPS(String)
    /// An SVG file whose outer <svg> element or its size cannot be read.
    case unreadableSVG(String)
    /// A PDF page with a scaled side under 0.1 bp: TeX2img's limit, as Ghostscript writes sizes in steps of 0.01 bp.
    case tooSmallPDF(String)
}

protocol OutputController: AnyObject {
    func showExtensionError()
    func showNotFoundError(_ aPath: String)
    /// Whether the programs exist; a nil DVI driver is not looked for (it is looked for when a DVI file needs it).
    func latexExists(atPath latexPath: String, dviDriverPath: String?, gsPath: String) -> Bool
    /// Whether the DVI driver exists, looked for once a DVI file needs it.
    func dviDriverExists(atPath dviDriverPath: String) -> Bool
    /// A directive at the beginning of the source names a program that cannot be run (issue #99); the reasons are
    /// those of DirectedProgramResolver.
    func showDirectiveError(name: String, kind: CompileDirectives.Kind, reasons: [DirectedProgramResolver.Reason])
    /// The command-line tool compiled with its fixed default (pdflatex), and the compilation failed.
    func showDefaultCompilerHint()
    /// The command with its program as it is run (the command-line tool looks for it on PATH when a DVI file needs it).
    func resolvedCommand(_ command: String) -> String
    func epstopdfExists() -> Bool
    func mudrawExists() -> Bool
    func pdftopsExists() -> Bool
    func showFileFormatError(_ aPath: String)
    func showFileGenerationError(_ aPath: String)
    func showExecError(_ command: String)
    func showCannotOverwriteError(_ path: String)
    func showSameInputOutputError(_ path: String)
    func showCannotCreateDirectoryError(_ dir: String)
    func showCompileError()
    func showImageSizeError()
    func showImageTooSmallError()
    func showVectorScaleError(_ error: VectorScaleError)
    func showPermissionError(_ permission: PrivacyPermission, appName: String?)
    /// Pasting the generated files into the application failed.
    func showPasteError(_ failure: PasteFailure, appName: String)
    /// Placing in Illustrator failed; the detail is the message of the script (the files and the errors of each way).
    func showIllustratorPlacementError(_ detail: String)
    func appendOutputAndScroll(_ str: String, quiet: Bool)
    func prepareOutputTextView()
    func releaseOutputTextView()
    func showOutputWindow()
    func showMainWindow()
    func showErrorsIgnoredWarning()
    /// The text that is kept in the output may not be that of the original.
    func showTextMayDifferWarning()
    func showPageSkippedWarning(_ pages: [Int])
    func showWhitePageWarning(_ pages: [Int])
    func execCommand(_ command: String, atDirectory path: String, withArguments arguments: [String], quiet: Bool) -> Bool
    /// Runs a command as execCommand does, showing `shown` in its place in the output (with the same arguments).
    func execCommand(_ command: String, shownAs shown: String, atDirectory path: String, withArguments arguments: [String],
                     quiet: Bool) -> Bool
    /// Runs a program directly, without a shell, with this environment. What it writes is read in the kanji
    /// encoding outputKanji gives, or in that of the settings when it is nil.
    func execProgram(_ executablePath: String, atDirectory path: String, withArguments arguments: [String],
                     environment: [String: String], outputKanji: String?, quiet: Bool) -> Bool
    /// The environment that a shell has after these commands, in the same environment as execCommand's shell.
    func shellEnvironment(_ commands: String, atDirectory path: String, quiet: Bool) -> [String: String]?
    /// The PATH that execCommand's shell starts with.
    var commandSearchPath: String { get }
    func previewFiles(_ files: [String], withApplication app: String)
    func printResult(_ generatedFiles: [String], quiet: Bool)
    func generationDidFinish(_ status: ExitStatus)
    func exitCurrentThreadIfTaskKilled() -> Bool
}

class Converter: NSObject {
    // MARK: - Public properties

    var keepPageSizeFlag = false
    var leftMargin: Int = 0
    var rightMargin: Int = 0
    var topMargin: Int = 0
    var bottomMargin: Int = 0
    var pageBoxType: CGPDFBox = .mediaBox

    // MARK: - Private properties

    private var latexPath = ""
    private var dviDriverPath = ""
    private var gsPath = ""
    private var encoding = ""
    private var outputFilePath = ""
    private var preambleStr = ""
    private var resolutionLevel: Float = 0
    private var dpi: Int = 0
    private var guessCompilation = false
    private var numberOfCompilation: Int = 0
    private var leaveTextFlag = false
    private var transparentFlag = false
    private var plainTextFlag = false
    private var deleteDisplaySizeFlag = false
    private var mergeOutputsFlag = false
    private var showOutputWindowFlag = false
    private var sendNotificationFlag = false
    private var previewFlag = false
    private var deleteTmpFileFlag = false
    private var autoPasteFlag = false
    private var embedInIllustratorFlag = false
    private var ungroupFlag = false
    private var ignoreErrorsFlag = false
    private var utfExportFlag = false
    private var quietFlag = false
    private var textMayDifferWarningShown = false
    private var autoPasteDestination: Int = 0
    private weak var controller: OutputController?
    private let fileManager = FileManager.default
    private var workingDirectoryType: Int = 0
    private var workingDirectory = ""
    private var tempFileBaseName = ""
    private var epstopdfPath = ""
    private var mudrawPath = ""
    private var pdftopsPath = ""
    private var pageCount: Int = 1
    private var useBP = false
    private var speedPriorityMode = false
    private var embedSource = false
    private var copyToClipboard = false
    /// The change count of the clipboard after the last copy.
    private var copiedChangeCount = 0
    private var additionalInputPath: String?
    private var inputFilePath: String?
    private var pdfInputMode = false
    private var psInputMode = false
    private var errorsIgnored = false
    private var delay: Float = 0
    private var loopCount: Int = 0
    private var usingNewGsFlag: Bool?
    private var emptyPageFlags = [Bool]()
    private var whitePageFlags = [Bool]()
    private var bboxDictionary = [String: String]()
    private var fillColor = NSColor.white
    /// Where the command-line tool took the compiler and the DVI driver from (CommandSource); nil in the app.
    private var latexSource: CommandSource?
    private var dviDriverSource: CommandSource?
    /// The compiler and the DVI driver that directives at the beginning of the source chose (issue #99), run directly.
    private var directedLatexPath: String?
    private var directedDviDriverPath: String?
    /// The name of the engine that compiles: for kpsewhich's -progname and for -kanji.
    private var engineName = ""
    /// Whether -kanji is given to the compiler.
    private var addsKanjiOption = false
    /// The DVI driver is looked for only when a DVI file needs it.
    private var dviDriverCheckDeferred = false
    /// The environment of the programs run directly, made once.
    private var directEnvironment: [String: String]?
    /// The source that TeX2img wrote (the app's preamble and body), and the kanji encoding it was written in.
    private var generatedSource: String?
    private var sourceEncoding = ""
    /// The kanji encoding of what a program run directly writes; nil for that of the settings.
    private var directOutputKanji: String?
    /// The folders of the sources that the app opened: a directive never runs a program in them.
    private var importedSourceFolders = [String]()
    /// The folder of the input file as it really is (when the file is a link).
    private var inputRealFolder: String?
    /// The DVI driver that a directive names, looked for when a DVI file needs it.
    private var pendingDirectedDviDriver: String?
    /// A directive turns shell escape on: the compiler is run with -shell-escape.
    private var shellEscapeByDirective = false

    // MARK: - Initialization

    init(profile aProfile: Profile) {
        super.init()
        pageCount = 1

        latexPath = aProfile.stringForKey(LatexPathKey) ?? ""
        dviDriverPath = aProfile.stringForKey(DviDriverPathKey) ?? ""
        gsPath = aProfile.stringForKey(GsPathKey) ?? ""
        epstopdfPath = aProfile.stringForKey(EpstopdfPathKey) ?? ""
        mudrawPath = aProfile.stringForKey(MudrawPathKey) ?? ""
        pdftopsPath = aProfile.stringForKey(PdftopsPathKey) ?? ""
        guessCompilation = aProfile.boolForKey(GuessCompilationKey)
        numberOfCompilation = aProfile.integerForKey(NumberOfCompilationKey)

        outputFilePath = (aProfile.stringForKey(OutputFileKey) ?? "").standardizingPath
        preambleStr = aProfile.stringForKey(PreambleKey) ?? ""

        encoding = aProfile.stringForKey(EncodingKey) ?? ""
        resolutionLevel = aProfile.floatForKey(ResolutionKey) / Float(resolutionScale)
        dpi = aProfile.integerForKey(DPIKey)
        leftMargin = aProfile.integerForKey(LeftMarginKey)
        rightMargin = aProfile.integerForKey(RightMarginKey)
        topMargin = aProfile.integerForKey(TopMarginKey)
        bottomMargin = aProfile.integerForKey(BottomMarginKey)
        leaveTextFlag = !aProfile.boolForKey(GetOutlineKey)
        transparentFlag = aProfile.boolForKey(TransparentKey)
        plainTextFlag = aProfile.boolForKey(PlainTextKey)
        deleteDisplaySizeFlag = aProfile.boolForKey(DeleteDisplaySizeKey)
        mergeOutputsFlag = aProfile.boolForKey(MergeOutputsKey)
        keepPageSizeFlag = aProfile.boolForKey(KeepPageSizeKey)
        showOutputWindowFlag = aProfile.boolForKey(ShowOutputWindowKey)
        sendNotificationFlag = aProfile.boolForKey(SendNotificationKey)
        previewFlag = aProfile.boolForKey(PreviewKey)
        deleteTmpFileFlag = aProfile.boolForKey(DeleteTmpFileKey)
        copyToClipboard = aProfile.boolForKey(CopyToClipboardKey)
        autoPasteFlag = aProfile.boolForKey(AutoPasteKey)
        autoPasteDestination = aProfile.integerForKey(AutoPasteDestinationKey)
        embedInIllustratorFlag = aProfile.boolForKey(EmbedInIllustratorKey)
        ungroupFlag = aProfile.boolForKey(UngroupKey)
        ignoreErrorsFlag = aProfile.boolForKey(IgnoreErrorKey)
        utfExportFlag = aProfile.boolForKey(UtfExportKey)
        quietFlag = aProfile.boolForKey(QuietKey)
        controller = aProfile[ControllerKey] as? OutputController
        useBP = aProfile.integerForKey(UnitKey) == BP_UNIT_TAG
        speedPriorityMode = aProfile.integerForKey(PriorityKey) == SPEED_PRIORITY_TAG
        embedSource = aProfile.boolForKey(EmbedSourceKey)
        // A profile can hold any number; only the five page boxes are used.
        pageBoxType = CGPDFBox.pageBox(number: aProfile.integerForKey(PageBoxKey))
        delay = aProfile.floatForKey(DelayKey)
        loopCount = aProfile.integerForKey(LoopCountKey)
        fillColor = aProfile.colorForKey(FillColorKey) ?? .white
        workingDirectoryType = aProfile.integerForKey(WorkingDirectoryTypeKey)
        latexSource = aProfile.stringForKey(LatexSourceKey).flatMap(CommandSource.init(rawValue:))
        dviDriverSource = aProfile.stringForKey(DviDriverSourceKey).flatMap(CommandSource.init(rawValue:))
        engineName = latexPath.programName
        sourceEncoding = encoding
        importedSourceFolders = aProfile[ImportedSourceFoldersKey] as? [String] ?? []

        switch workingDirectoryType {
        case Int(WorkingDirectoryCurrent):
            workingDirectory = aProfile.stringForKey(WorkingDirectoryPathKey) ?? ""
        default:
            workingDirectory = fileManager.tex2imgTemporaryDirectory.path
        }

        usingNewGsFlag = nil
        additionalInputPath = nil
        pdfInputMode = false
        psInputMode = false
        errorsIgnored = false

        tempFileBaseName = String(format: "temp%d-%@", getpid(), String.uuidString())
        bboxDictionary = [:]
    }

    static func converter(withProfile aProfile: Profile) -> Converter {
        return Converter(profile: aProfile)
    }

    // MARK: - Thread control

    @discardableResult
    private func exitCurrentThread() -> Bool {
        if controller?.exitCurrentThreadIfTaskKilled() == true {
            deleteTemporaryFiles()
            return true
        }
        return false
    }

    // MARK: - TeX source writing

    private func writeStringWithYenBackslashConverting(_ targetString: String, toFile path: String, kanji: String) -> Bool {
        var output = targetString.replacingYenWithBackslash()
        let enc: UInt
        if kanji == PTEX_ENCODING_SJIS {
            enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue))
        } else if kanji == PTEX_ENCODING_EUC {
            enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_JP.rawValue))
        } else if kanji == PTEX_ENCODING_JIS {
            enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.ISO_2022_JP.rawValue))
        } else {
            enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringBuiltInEncodings.UTF8.rawValue))
        }

        if utfExportFlag {
            output = output.stringByReplacingUnicodeCharactersWithUTF(outputEncoding: String.Encoding(rawValue: enc))
        }

        return (try? output.write(toFile: path, atomically: false, encoding: String.Encoding(rawValue: enc))) != nil
    }

    /// The places where package managers and /etc/paths and /etc/paths.d put programs, which the commands look in after
    /// the PATH they were given and the TeX and Ghostscript folders of the settings (TeXShop 6.01), so that a program
    /// that TeX runs, such as Graphviz of MacPorts, is found also from an app opened in the Finder. The files of
    /// /etc/paths.d are read in the order of their names (numbers by their value), each line an absolute folder or one
    /// beginning with ~. A folder with a colon is left out, as the PATH would split it (TeXShop 6.01).
    static func fallbackSearchFolders(pathsFile: String = "/etc/paths", pathsDirectory: String = "/etc/paths.d",
                                      home: String = NSHomeDirectory()) -> [String] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: pathsDirectory)) ?? []).sorted { first, second in
            let numeric = first.compare(second, options: .numeric)
            return (numeric == .orderedSame ? first.compare(second, options: .literal) : numeric) == .orderedAscending
        }
        var folders = ["/opt/homebrew/bin", "/opt/local/bin"]
        for file in [pathsFile] + names.map({ (pathsDirectory as NSString).appendingPathComponent($0) }) {
            guard let contents = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            for line in contents.components(separatedBy: .newlines) {
                var folder = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if folder == "~" {
                    folder = home
                } else if folder.hasPrefix("~/") {
                    folder = (home as NSString).appendingPathComponent(String(folder.dropFirst(2)))
                } else if folder.hasPrefix("~") {
                    folder = (folder as NSString).expandingTildeInPath
                }
                guard folder.hasPrefix("/") else { continue }
                folder = (folder as NSString).standardizingPath
                // By its byte: a colon followed by a combining mark is still where the PATH is split.
                guard !folder.utf8.contains(0x3A) else { continue }
                if !folders.contains(folder) { folders.append(folder) }
            }
        }
        return folders
    }

    /// The PATH the commands are given: the shell's PATH, the TeX and Ghostscript folders of the settings, then the
    /// fallback folders that are not among them (TeXShop 6.01). A program that the earlier places have is found there as
    /// before. Empty fallback folders and those with a colon are left out; the TeX and Ghostscript folders are given as
    /// they were before.
    static func searchPathCommand(texFolder: String, gsFolder: String, shellPath: String, fallbackFolders: [String]) -> String {
        let given = Set(shellPath.split(separator: ":").map(String.init) + [texFolder, gsFolder])
        var added = [texFolder, gsFolder]
        for folder in fallbackFolders where !folder.isEmpty && !folder.utf8.contains(0x3A) && !given.contains(folder) && !added.contains(folder) {
            added.append(folder)
        }
        return "export PATH=$PATH:" + added.map { $0.quotingWithDoubleQuotations() }.joined(separator: ":") + ";"
    }

    /// The commands that set the PATH (and TEXINPUTS) before a program. `shown`: as the output shows them, without the
    /// fallback folders, which would make the command hard to find there.
    private func preliminaryCommandsForEnvironmentVariables(shown: Bool = false) -> String {
        var cmdline = Self.searchPathCommand(texFolder: latexPath.programPath.deletingLastPathComponent,
                                             gsFolder: gsPath.programPath.deletingLastPathComponent,
                                             shellPath: controller?.commandSearchPath ?? "",
                                             fallbackFolders: shown ? [] : Self.fallbackSearchFolders())

        if let additionalInputPath {
            // The name of the engine is one quoted word, so that a name with a space or a line break (kept since the
            // programs are found by their whole names) does not split the command.
            cmdline += String(format: "export TEXINPUTS=\"%@:$(kpsewhich -progname=%@ -expand-var='$TEXINPUTS')\";", additionalInputPath.escapingForShellDoubleQuotes(), engineName.quotingForShell())
        }

        return cmdline
    }

    /// The environment that the shell gives the commands it runs (the PATH and the TEXINPUTS that
    /// preliminaryCommandsForEnvironmentVariables exports), for a program run directly.
    private func environmentForDirectPrograms() -> [String: String]? {
        if let directEnvironment { return directEnvironment }
        directEnvironment = controller?.shellEnvironment(preliminaryCommandsForEnvironmentVariables(),
                                                         atDirectory: workingDirectory, quiet: quietFlag)
        return directEnvironment
    }

    private func compile(withArguments arguments: [String]) -> Bool {
        if let directedLatexPath {
            guard let environment = environmentForDirectPrograms() else { return false }
            return controller?.execProgram(directedLatexPath, atDirectory: workingDirectory, withArguments: arguments,
                                           environment: environment, outputKanji: directOutputKanji, quiet: quietFlag) ?? false
        }
        let cmdline = preliminaryCommandsForEnvironmentVariables() + latexPath
        let shown = preliminaryCommandsForEnvironmentVariables(shown: true) + latexPath
        return controller?.execCommand(cmdline, shownAs: shown, atDirectory: workingDirectory, withArguments: arguments, quiet: quietFlag) ?? false
    }

    private func tex2dvi(_ texFilePath: String) -> Bool {
        var arguments = ["-interaction=nonstopmode"]

        if shellEscapeByDirective {
            arguments.append("-shell-escape")
        }

        if addsKanjiOption {
            arguments.append("-kanji=" + encoding)
        }

        // A program run directly takes its arguments as they are; the shell, as words.
        arguments.append(directedLatexPath == nil ? texFilePath.quotingWithDoubleQuotations() : texFilePath)

        let auxFileBasePath = workingDirectory.appendingPathComponent(tempFileBaseName)
        let auxFilePath = auxFileBasePath.appendingPathExtension("aux") ?? "\(auxFileBasePath).aux"

        if fileManager.fileExists(atPath: auxFilePath) && !((try? fileManager.removeItem(atPath: auxFilePath)) != nil) {
            return false
        }

        var success = compile(withArguments: arguments)
        if !success && !ignoreErrorsFlag { return false }

        if guessCompilation {
            guard var oldAuxData = try? Data(contentsOf: URL(fileURLWithPath: auxFilePath)) else { return success }
            let relaxData = "\\relax \n".data(using: .utf8)!
            if oldAuxData == relaxData { return success }

            // stride, not 1..<n: a number of compilations below 1 (the CLI's --num 0) compiles once.
            for _ in stride(from: 1, to: numberOfCompilation, by: 1) {
                success = compile(withArguments: arguments)
                if !success && !ignoreErrorsFlag { return false }
                guard let newAuxData = try? Data(contentsOf: URL(fileURLWithPath: auxFilePath)) else { return success }
                if newAuxData == oldAuxData { return success }
                oldAuxData = newAuxData
            }
        } else {
            for _ in stride(from: 1, to: numberOfCompilation, by: 1) {
                success = compile(withArguments: arguments)
                if !success && !ignoreErrorsFlag { return false }
            }
        }

        return success
    }

    private func execDviDriver(_ dviFilePath: String) -> Bool {
        if let directedDviDriverPath {
            guard let environment = environmentForDirectPrograms() else { return false }
            let status = controller?.execProgram(directedDviDriverPath, atDirectory: workingDirectory, withArguments: [dviFilePath],
                                                 environment: environment, outputKanji: nil, quiet: quietFlag) ?? false
            controller?.appendOutputAndScroll("\n", quiet: quietFlag)
            return status
        }
        let cmdline = preliminaryCommandsForEnvironmentVariables() + dviDriverPath
        let shown = preliminaryCommandsForEnvironmentVariables(shown: true) + dviDriverPath

        let status = controller?.execCommand(cmdline, shownAs: shown, atDirectory: workingDirectory, withArguments: [dviFilePath.quotingWithDoubleQuotations()], quiet: quietFlag) ?? false
        controller?.appendOutputAndScroll("\n", quiet: quietFlag)
        return status
    }

    private func ps2pdf(_ psFilePath: String, outputFile pdfFilePath: String) -> Bool {
        let cmdline = preliminaryCommandsForEnvironmentVariables() + gsPath
        let shown = preliminaryCommandsForEnvironmentVariables(shown: true) + gsPath

        let status = controller?.execCommand(cmdline,
                                             shownAs: shown,
                                             atDirectory: workingDirectory,
                                             withArguments: ["-dSAFER",
                                                             "-dNOPAUSE",
                                                             "-dBATCH",
                                                             "-sOutputFile=" + pdfFilePath.quotingWithDoubleQuotations(),
                                                             "-sDEVICE=pdfwrite",
                                                             "-dCompatibilityLevel=1.5",
                                                             "-dAutoRotatePages=/None",
                                                             "-f",
                                                             psFilePath.quotingWithDoubleQuotations()],
                                             quiet: quietFlag) ?? false
        controller?.appendOutputAndScroll("\n", quiet: quietFlag)

        if !status {
            controller?.showExecError("Ghostscript")
        }

        return status
    }

    func bboxString(ofPdf pdfPath: String, page: Int, hires: Bool) -> String? {
        let key = String(format: "%@-%ld-%d", pdfPath.lastPathComponent, page, hires ? 1 : 0)

        if bboxDictionary[key] == nil {
            let bboxFileName = tempFileBaseName + "-bbox"
            let bboxFilePath = workingDirectory.appendingPathComponent(bboxFileName)

            controller?.appendOutputAndScroll("TeX2img: Getting the bounding box...\n\n", quiet: quietFlag)

            let success = controller?.execCommand(gsPath.programPath.quotingCommandPathIfNeeded(),
                                                  atDirectory: workingDirectory,
                                                  withArguments: ["-dBATCH",
                                                                  "-dNOPAUSE",
                                                                  "-sDEVICE=bbox",
                                                                  "-c '<< /WhiteIsOpaque true >> setpagedevice'",
                                                                  "-f",
                                                                  pdfPath.lastPathComponent.quotingWithDoubleQuotations(),
                                                                  "> " + bboxFileName],
                                                  quiet: quietFlag) ?? false

            guard let lines = extractBoundingBoxLines(from: bboxFilePath) as? [String] else {
                try? fileManager.removeItem(atPath: bboxFilePath)
                controller?.showExecError("Ghostscript")
                return nil
            }
            try? fileManager.removeItem(atPath: bboxFilePath)

            var currentPage = 0
            var parseSuccess = success

            for line in lines {
                if line.count >= 5 && line.substring(with: NSRange(location: 0, length: 5)) == "Page " {
                    currentPage = Int(line.substring(from: 5)) ?? 0
                    parseSuccess = true
                    continue
                }
                if line.count >= 14 && line.substring(with: NSRange(location: 0, length: 14)) == "%%BoundingBox:" {
                    let dictKey = String(format: "%@-%ld-0", pdfPath.lastPathComponent, currentPage)
                    bboxDictionary[dictKey] = line + "\n"
                    continue
                }
                if line.count >= 19 && line.substring(with: NSRange(location: 0, length: 19)) == "%%HiResBoundingBox:" {
                    let dictKey = String(format: "%@-%ld-1", pdfPath.lastPathComponent, currentPage)
                    bboxDictionary[dictKey] = line + "\n"
                    continue
                }
            }

            if !parseSuccess {
                controller?.showExecError("Ghostscript")
                return nil
            }
        }

        return bboxDictionary[key]
    }

    private func isEmptyPage(_ pdfPath: String, page: UInt, success: inout Bool) -> Bool {
        guard let bbStr = bboxString(ofPdf: pdfPath, page: Int(page), hires: false) else {
            success = false
            return false
        }
        success = true
        return bbStr == emptyBBox
    }

    /// Whether a margin is added. Not from the sum of the margins: each fits in Int, their sum need not.
    private var hasMargin: Bool {
        [leftMargin, rightMargin, topMargin, bottomMargin].contains { $0 > 0 }
    }

    private func willEmptyPageBeCreated(_ pdfPath: String, page: UInt, success: inout Bool) -> Bool {
        let isEmpty = isEmptyPage(pdfPath, page: page, success: &success)
        if !success { return false }
        return !keepPageSizeFlag && isEmpty && ((leftMargin == 0 && rightMargin == 0) || (topMargin == 0 && bottomMargin == 0))
    }


    /// Whether the output is a PDF or SVG file with its text: the animated SVG file of several pages is outlined.
    private var keepsText: Bool {
        guard leaveTextFlag else { return false }
        switch outputFilePath.pathExtension.lowercased() {
        case "pdf": return true
        case "svg", "svgz": return !(mergeOutputsFlag && (pageCount - emptyPageFlags.trueValueCount > 1))
        default: return false
        }
    }

    /// A page that PDFPageCopier cannot copy is written by Quartz or Ghostscript.
    func showTextMayDiffer() {
        if !textMayDifferWarningShown { controller?.showTextMayDifferWarning() }
        textMayDifferWarningShown = true
    }

    private func pdfcrop(_ pdfPath: String,
                         outputFileName: String,
                         page: UInt,
                         addMargin: Bool,
                         useCache: Bool,
                         fillBackground: Bool) -> Bool {
        let cropFileBasePath = String(format: "%@-pdfcrop-%ld%d",
                                      workingDirectory.appendingPathComponent(tempFileBaseName), page, addMargin ? 1 : 0)
        let cropPdfSourcePath = cropFileBasePath.appendingPathExtension("pdf") ?? "\(cropFileBasePath).pdf"

        if useCache && fileManager.fileExists(atPath: cropPdfSourcePath) {
            try? fileManager.removeItem(atPath: outputFileName)
            return (try? fileManager.copyItem(atPath: cropPdfSourcePath, toPath: outputFileName)) != nil
        }

        controller?.appendOutputAndScroll("TeX2img: Adjusting bounding boxes...\n\n", quiet: quietFlag)

        var success = generateCroppedPDF(of: pdfPath, page: Int(page), to: cropPdfSourcePath, addMargin: addMargin, keepsText: keepsText)

        try? fileManager.removeItem(atPath: outputFileName)

        if success {
            if !useCache || page > 0 {
                success = (try? fileManager.moveItem(atPath: cropPdfSourcePath, toPath: outputFileName)) != nil
            } else {
                success = (try? fileManager.copyItem(atPath: cropPdfSourcePath, toPath: outputFileName)) != nil
            }
        }

        if !transparentFlag && fillBackground {
            let path = workingDirectory.appendingPathComponent(outputFileName.lastPathComponent)
            if !keepsText || !PDFPageCopier.fillBackground(of: path, with: fillColor) {
                if keepsText { showTextMayDiffer() }
                PDFDocument.fillBackground(of: path, with: fillColor)
            }
        }

        return success
    }

    private func isUsingNewGS() -> Bool {
        if let usingNewGsFlag {
            return usingNewGsFlag
        }

        var result = true
        let gsVerFileName = tempFileBaseName + "-gsver"
        let gsVerFilePath = workingDirectory.appendingPathComponent(gsVerFileName)

        let success = controller?.execCommand(gsPath.programPath.quotingCommandPathIfNeeded(),
                                              atDirectory: workingDirectory,
                                              withArguments: ["--version", "> " + gsVerFileName],
                                              quiet: true) ?? false

        if !success {
            // The file the shell made for the output is not left (the scaling of vector images asks for the version
            // first, so this is the step that fails when Ghostscript cannot run).
            try? fileManager.removeItem(atPath: gsVerFilePath)
            controller?.showExecError("Ghostscript")
            return true
        }

        let versionString = try? String(contentsOfFile: gsVerFilePath, encoding: .utf8)
        try? fileManager.removeItem(atPath: gsVerFilePath)

        if let versionString,
           let regex = try? NSRegularExpression(pattern: "\\d+(?:\\.\\d+)?"),
           let match = regex.firstMatch(in: versionString, range: NSRange(location: 0, length: versionString.nsLength)) {
            let versionSubstring = versionString.substring(with: match.range(at: 0))
            let version = Double(versionSubstring) ?? 0
            if version < 9.15 {
                result = false
            }
        }

        usingNewGsFlag = result
        return result
    }

    private func replaceEpsBBox(_ epsName: String, withBBoxOfPdf pdfName: String, page: UInt) -> Bool {
        let epsPath = workingDirectory.appendingPathComponent(epsName)
        guard let bbStr = bboxString(ofPdf: pdfName, page: Int(page), hires: false) else { return false }
        if bbStr == emptyBBox { return true }

        let hiresBbStr = bboxString(ofPdf: pdfName, page: Int(page), hires: true)?
            .replacingOccurrences(of: "%%HiResBoundingBox: ", with: "")
        let bbContent = bbStr.replacingOccurrences(of: "%%BoundingBox: ", with: "")

        guard replaceBBoxOf(epsPath: epsPath, boundingBox: bbContent, hiresBoundingBox: hiresBbStr ?? bbContent) else {
            controller?.showFileGenerationError(epsPath)
            return false
        }
        return true
    }

    private func replaceEpsBBoxWithEmptyBBox(_ epsName: String) -> Bool {
        let epsPath = workingDirectory.appendingPathComponent(epsName)
        guard replaceBBoxOf(epsPath: epsPath, boundingBox: "0 0 0 0\n", hiresBoundingBox: "0.000000 0.000000 0.000000 0.000000\n") else {
            controller?.showFileGenerationError(epsPath)
            return false
        }
        return true
    }

    private func replaceEpsBBox(_ epsName: String, withPageBoxOfPdf pdfName: String, page: UInt) -> Bool {
        let epsPath = workingDirectory.appendingPathComponent(epsName)
        // The EPS file is changed only with both boxes of the page. A page that cannot be read, or a box whose numbers
        // cannot be written, fails the conversion and leaves the file as Ghostscript wrote it.
        guard let pageBox = PDFPageBox(filePath: workingDirectory.appendingPathComponent(pdfName), page: Int(page)),
              let bbStr = pageBox.bboxString(of: pageBoxType, hires: false, addHeader: false),
              let hiresBbStr = pageBox.bboxString(of: pageBoxType, hires: true, addHeader: false) else {
            controller?.showFileGenerationError(epsPath)
            return false
        }

        guard replaceBBoxOf(epsPath: epsPath, boundingBox: bbStr, hiresBoundingBox: hiresBbStr) else {
            controller?.showFileGenerationError(epsPath)
            return false
        }
        return true
    }

    private func pdf2eps(_ pdfName: String, outputFileName epsName: String, resolution: Int, page: UInt) -> Bool {
        var arguments = ["-dNOPAUSE",
                         "-dBATCH",
                         "-dAutoRotatePages=/None",
                         String(format: "-r%ld", resolution),
                         String(format: "-sOutputFile=%@", epsName.quotingWithDoubleQuotations()),
                         String(format: "-dFirstPage=%lu", page),
                         String(format: "-dLastPage=%lu", page)]

        if isUsingNewGS() {
            arguments += ["-sDEVICE=eps2write", "-dNoOutputFonts", "-dCompressPages=true", "-dASCII85EncodePages=false"]
        } else {
            arguments += ["-sDEVICE=epswrite", "-dNOCACHE"]
        }

        arguments.append(pdfName.quotingWithDoubleQuotations())

        let status = controller?.execCommand(gsPath, atDirectory: workingDirectory, withArguments: arguments, quiet: quietFlag) ?? false

        if !status {
            controller?.showExecError("Ghostscript")
            return false
        }

        var success = true
        let isEmpty = isEmptyPage(pdfName, page: page, success: &success)

        if !success { return false }

        if isEmpty && !keepPageSizeFlag {
            return replaceEpsBBoxWithEmptyBBox(epsName)
        }

        if keepPageSizeFlag {
            return replaceEpsBBox(epsName, withPageBoxOfPdf: pdfName, page: page)
        } else {
            return replaceEpsBBox(epsName, withBBoxOfPdf: pdfName, page: page)
        }
    }

    private func pdf2pdf(_ pdfName: String, outputFileName: String, resolution: Int, page: UInt) -> Bool {
        let pdfOutName = tempFileBaseName + "-pdfwrite.pdf"
        let arguments = ["-dNOPAUSE",
                         "-dBATCH",
                         "-sDEVICE=pdfwrite",
                         "-dCompatibilityLevel=1.5",
                         "-dNoOutputFonts",
                         String(format: "-r%ld", resolution),
                         String(format: "-sOutputFile=%@", pdfOutName),
                         String(format: "-dFirstPage=%lu", page),
                         String(format: "-dLastPage=%lu", page),
                         "-dAutoRotatePages=/None",
                         "-f",
                         pdfName]

        let status = controller?.execCommand(gsPath, atDirectory: workingDirectory, withArguments: arguments, quiet: quietFlag) ?? false

        if !status {
            controller?.showExecError("Ghostscript")
            return false
        }

        let thisOutputPath = workingDirectory.appendingPathComponent(outputFileName)
        try? fileManager.removeItem(atPath: thisOutputPath)
        try? fileManager.moveItem(atPath: workingDirectory.appendingPathComponent(pdfOutName), toPath: thisOutputPath)

        return true
    }

    private func epstopdf(_ epsName: String, outputFileName pdfName: String) -> Bool {
        guard controller?.epstopdfExists() == true else { return false }

        let temporaryOutputPdfFileName = tempFileBaseName + "-out.pdf"

        let hiresOption: String
        if #available(macOS 10.11, *) {
            hiresOption = "--hires"
        } else {
            hiresOption = "--nohires"
        }

        // epstopdf runs the chosen Ghostscript by its full path. Its folder goes before the PATH, which is kept, so that
        // a Ghostscript that is a script can run the commands it needs (uname and the like).
        let gsProgram = gsPath.programPath
        let gsFolder = gsProgram.deletingLastPathComponent
        // No empty entry, which would stand for the current folder.
        let exportPath = gsFolder.isEmpty ? "" : String(format: "export PATH=%@:\"$PATH\";", gsFolder.quotingWithDoubleQuotations())
        let command = exportPath + "/usr/bin/perl " + epstopdfPath.quotingWithDoubleQuotations()

        _ = controller?.execCommand(command,
                                    atDirectory: workingDirectory,
                                    withArguments: [String(format: "--gscmd=%@", gsProgram.quotingWithDoubleQuotations()),
                                                    String(format: "--outfile=%@", temporaryOutputPdfFileName.quotingWithDoubleQuotations()),
                                                    hiresOption,
                                                    epsName.quotingWithDoubleQuotations()],
                                    quiet: quietFlag)

        // A full path (the PDF that previews an output EPS) is kept as it is; a name is in the working folder.
        let outFilePath = (pdfName as NSString).isAbsolutePath ? pdfName : workingDirectory.appendingPathComponent(pdfName.lastPathComponent)
        let temporaryOutputPdfFilePath = workingDirectory.appendingPathComponent(temporaryOutputPdfFileName)
        guard fileManager.fileExists(atPath: temporaryOutputPdfFilePath) else { return false }
        try? fileManager.removeItem(atPath: outFilePath)
        return (try? fileManager.moveItem(atPath: temporaryOutputPdfFilePath, toPath: outFilePath)) != nil
    }

    private func eps2pdf(_ epsName: String, outputFileName pdfName: String, addMargin: Bool) -> Bool {
        if addMargin && hasMargin {
            let trimFileName = String(format: "%@-trim.pdf", epsName.deletingPathExtension)
            return epstopdf(epsName, outputFileName: trimFileName) &&
                pdfcrop(trimFileName, outputFileName: pdfName, page: 0, addMargin: true, useCache: false, fillBackground: false)
        } else {
            return epstopdf(epsName, outputFileName: pdfName)
        }
    }

    private func fillBackground(_ bitmapRep: NSBitmapImageRep) -> NSBitmapImageRep? {
        let srcImage = NSImage()
        srcImage.addRepresentation(bitmapRep)
        let size = srcImage.size
        let bgColor = fillColor.usingColorSpace(.deviceRGB) ?? fillColor

        return bitmap(size: size) {
            bgColor.set()
            NSBezierPath.fill(NSRect(x: 0, y: 0, width: size.width, height: size.height))
            srcImage.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    /// Draws a bitmap of a size in points with `bitmapDensity` pixels per point, with the result of `NSImage.lockFocus` on a
    /// Retina screen: in the colors of the screen, and, when a part of a pixel at the edge makes a pixel, converted to sRGB.
    private func bitmap(size: NSSize, draw: () -> Void) -> NSBitmapImageRep? {
        let width = size.width * bitmapDensity, height = size.height * bitmapDensity
        let pixels = CGRect(x: 0, y: 0, width: width.rounded(.up), height: height.rounded(.up))
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)

        func context(_ colorSpace: CGColorSpace?) -> CGContext? {
            colorSpace.flatMap {
                CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
                          space: $0, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            }
        }

        // A bitmap cannot be drawn in some color spaces, such as that of a gray screen.
        guard let drawing = context(mainScreenColorSpace()) ?? context(sRGB) else { return nil }
        drawing.scaleBy(x: bitmapDensity, y: bitmapDensity)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: drawing, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()

        guard var image = drawing.makeImage() else { return nil }
        if pixels.size != CGSize(width: width, height: height) {
            guard let converting = context(sRGB) else { return nil }
            converting.draw(image, in: pixels)
            guard let converted = converting.makeImage() else { return nil }
            image = converted
        }
        let drawnRep = NSBitmapImageRep(cgImage: image)
        drawnRep.size = size
        return drawnRep.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
    }

    private func gif89aData(fromGIF87aData gif87aData: Data?) -> Data? {
        guard let gif87aData, gif87aData.count >= 5 else { return nil }
        let gif89aData = NSMutableData(data: gif87aData)
        var gif89a: CChar = CChar(UnicodeScalar("9").value)
        gif89aData.replaceBytes(in: NSRange(location: 4, length: 1), withBytes: &gif89a, length: 1)
        return gif89aData as Data
    }

    private func mainScreenColorSpace() -> CGColorSpace? {
        if Thread.isMainThread {
            return NSScreen.main?.colorSpace?.cgColorSpace
        }
        return DispatchQueue.main.sync { NSScreen.main?.colorSpace?.cgColorSpace }
    }

    private func copyFilePathsToPasteboard(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let urls = paths.map { NSURL(fileURLWithPath: $0) }
        let work = {
            let pboard = NSPasteboard.general
            pboard.declareTypes([.fileURL], owner: nil)
            pboard.clearContents()
            pboard.writeObjects(urls)
            self.copiedChangeCount = pboard.changeCount
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    private func pdf2image(_ pdfFilePath: String, outputFileName: String, page: UInt, crop: Bool) -> Bool {
        let extension_ = outputFileName.pathExtension.lowercased()
        let cropPdfFilePath = workingDirectory.appendingPathComponent(tempFileBaseName + "-image.pdf")

        var success = true
        let isEmpty = willEmptyPageBeCreated(pdfFilePath, page: page, success: &success)
        if !success { return false }

        if crop && isEmpty { return true }

        var sourcePdfPath = pdfFilePath
        if crop {
            let cropSuccess = pdfcrop(pdfFilePath, outputFileName: cropPdfFilePath, page: 0, addMargin: false, useCache: true, fillBackground: false)
            if !cropSuccess {
                controller?.showCannotOverwriteError(cropPdfFilePath)
                return false
            }
            sourcePdfPath = cropPdfFilePath
        }

        guard let pdfDoc = PDFDocument(filePath: sourcePdfPath),
              let pdfPage = pdfDoc.page(at: Int(page) - 1),
              let pageData = pdfPage.dataRepresentation else {
            controller?.showFileGenerationError(crop ? cropPdfFilePath : pdfFilePath)
            return false
        }

        guard let pdfImageRep = NSPDFImageRep(data: pageData) else {
            controller?.showFileGenerationError(crop ? cropPdfFilePath : pdfFilePath)
            return false
        }

        controller?.appendOutputAndScroll(String(format: "TeX2img: PDF → %@ (Page %ld)\n", extension_.uppercased(), page), quiet: quietFlag)

        let rect = pdfImageRep.bounds
        let width = rect.size.width
        let height = rect.size.height

        var thisLeftMargin = CGFloat(leftMargin)
        var thisRightMargin = CGFloat(rightMargin)
        var thisTopMargin = CGFloat(topMargin)
        var thisBottomMargin = CGFloat(bottomMargin)

        if useBP {
            thisLeftMargin *= CGFloat(resolutionLevel)
            thisRightMargin *= CGFloat(resolutionLevel)
            thisTopMargin *= CGFloat(resolutionLevel)
            thisBottomMargin *= CGFloat(resolutionLevel)
        } else {
            thisLeftMargin /= bitmapDensity
            thisRightMargin /= bitmapDensity
            thisTopMargin /= bitmapDensity
            thisBottomMargin /= bitmapDensity
        }

        // As in TeX2img 2.x: the page is truncated to whole pixels, the margins are added as they are.
        let scaledWidth = width * CGFloat(resolutionLevel)
        let scaledHeight = height * CGFloat(resolutionLevel)
        let drawnWidth = scaledWidth.isFinite ? scaledWidth.rounded(.towardZero) : scaledWidth
        let drawnHeight = scaledHeight.isFinite ? scaledHeight.rounded(.towardZero) : scaledHeight
        let pixelWidth = drawnWidth + thisLeftMargin + thisRightMargin
        let pixelHeight = drawnHeight + thisTopMargin + thisBottomMargin
        let maximumBitmapDimension: CGFloat = 32_768
        guard pixelWidth.isFinite,
              pixelHeight.isFinite,
              pixelWidth <= maximumBitmapDimension,
              pixelHeight <= maximumBitmapDimension else {
            controller?.showImageSizeError()
            return false
        }
        // A scale that underflows to 0, or an image with no pixel, makes nothing. Any other positive level is drawn as
        // asked, even when the page is too small to leave a pixel (as in TeX2img 3.x and earlier).
        guard resolutionLevel > 0, pixelWidth > 0, pixelHeight > 0 else {
            controller?.showImageTooSmallError()
            return false
        }
        let size = NSSize(width: pixelWidth, height: pixelHeight)

        guard var imageRep = bitmap(size: size, draw: {
            if extension_ == "bmp" || !transparentFlag {
                let bgColor = fillColor.usingColorSpace(.deviceRGB) ?? fillColor
                bgColor.set()
                NSBezierPath.fill(NSRect(x: 0, y: 0, width: size.width, height: size.height))
            }
            pdfImageRep.draw(in: NSRect(x: thisLeftMargin, y: thisBottomMargin,
                                        width: width * CGFloat(resolutionLevel),
                                        height: height * CGFloat(resolutionLevel)))
        }) else {
            controller?.showImageSizeError()
            return false
        }

        var outputData: Data?
        if extension_ == "jpg" {
            guard let backgroundRep = fillBackground(imageRep) else {
                controller?.showImageSizeError()
                return false
            }
            imageRep = backgroundRep
            outputData = imageRep.representation(usingType: UTType.jpeg.identifier as CFString, usingDPI: dpi)
        } else if extension_ == "png" {
            if !transparentFlag {
                guard let backgroundRep = fillBackground(imageRep) else {
                    controller?.showImageSizeError()
                    return false
                }
                imageRep = backgroundRep
            }
            outputData = imageRep.representation(usingType: UTType.png.identifier as CFString, usingDPI: dpi)
        } else if extension_ == "gif" {
            if !transparentFlag {
                guard let backgroundRep = fillBackground(imageRep) else {
                    controller?.showImageSizeError()
                    return false
                }
                imageRep = backgroundRep
            }
            if let pngData = imageRep.representation(usingType: UTType.png.identifier as CFString, usingDPI: dpi),
               let decodedRep = NSBitmapImageRep(data: pngData) {
                outputData = gif89aData(fromGIF87aData: decodedRep.representation(using: .gif, properties: [:]))
            }
        } else if extension_ == "tiff" {
            if !transparentFlag {
                guard let backgroundRep = fillBackground(imageRep) else {
                    controller?.showImageSizeError()
                    return false
                }
                imageRep = backgroundRep
            }
            outputData = imageRep.representation(usingType: UTType.tiff.identifier as CFString, usingDPI: dpi)
        } else if extension_ == "bmp" {
            if !transparentFlag {
                guard let backgroundRep = fillBackground(imageRep) else {
                    controller?.showImageSizeError()
                    return false
                }
                imageRep = backgroundRep
            }
            if let pngData = imageRep.representation(usingType: UTType.png.identifier as CFString, usingDPI: dpi),
               let decodedRep = NSBitmapImageRep(data: pngData) {
                outputData = decodedRep.representation(using: .bmp, properties: [:])
            }
        }

        let outputPath = workingDirectory.appendingPathComponent(outputFileName)
        try? outputData?.write(to: URL(fileURLWithPath: outputPath))

        guard NSImageRep(contentsOfFile: outputPath) != nil else {
            controller?.showImageSizeError()
            return false
        }

        return true
    }

    private func pdf2plainTextEps(_ pdfName: String, outputFileName epsName: String, page: UInt) -> Bool {
        guard controller?.pdftopsExists() == true else { return false }

        let pageStr = String(page)
        let arguments = ["-f", pageStr, "-l", pageStr, "-eps", pdfName, epsName]

        return controller?.execCommand(pdftopsPath.quotingWithDoubleQuotations(),
                                     atDirectory: workingDirectory,
                                     withArguments: arguments,
                                     quiet: quietFlag) ?? false
    }

    private func mergeTIFFFiles(_ sourcePaths: [String], toPath destPath: String) -> Bool {
        var arguments = ["-cat"]
        arguments += sourcePaths.map { $0.quotingWithDoubleQuotations() }
        let mergedFileName = tempFileBaseName + "-out.tiff"
        arguments += ["-out", mergedFileName.quotingWithDoubleQuotations()]

        var success = controller?.execCommand("/usr/bin/tiffutil",
                                              atDirectory: workingDirectory,
                                              withArguments: arguments,
                                              quiet: quietFlag) ?? false
        if success {
            success = copyTarget(from: workingDirectory.appendingPathComponent(mergedFileName), toPath: destPath)
        } else {
            controller?.showExecError("tiffutil")
        }
        return success
    }

    private func normalizedGIFFrame(from rep: NSBitmapImageRep, canvasWidth: Int, canvasHeight: Int) -> NSBitmapImageRep? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context = CGContext(data: nil,
                                      width: canvasWidth,
                                      height: canvasHeight,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: bitmapInfo.rawValue),
              let sourceImage = rep.cgImage else {
            return nil
        }

        if !transparentFlag {
            let bgColor = fillColor.usingColorSpace(.deviceRGB) ?? fillColor
            context.setFillColor(bgColor.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        }

        let x = (canvasWidth - rep.pixelsWide) / 2
        let y = (canvasHeight - rep.pixelsHigh) / 2
        context.draw(sourceImage,
                     in: CGRect(x: x, y: y, width: rep.pixelsWide, height: rep.pixelsHigh))

        guard let resultImage = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: resultImage)
    }

    private func generateAnimatedGIF(from sourcePaths: [String], toPath destPath: String) -> Bool {
        let frameProperties: [String: Any] = [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: delay]]
        let gifProperties: [String: Any] = [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: loopCount]]

        var reps = [NSBitmapImageRep]()
        var maxWidth = 0
        var maxHeight = 0
        for path in sourcePaths {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let rep = NSBitmapImageRep(data: data) else {
                controller?.showFileGenerationError(destPath)
                return false
            }
            reps.append(rep)
            maxWidth = max(maxWidth, rep.pixelsWide)
            maxHeight = max(maxHeight, rep.pixelsHigh)
        }

        guard maxWidth > 0, maxHeight > 0,
              let gifData = CFDataCreateMutable(kCFAllocatorDefault, 0),
              let destination = CGImageDestinationCreateWithData(gifData, UTType.gif.identifier as CFString, reps.count, nil) else {
            controller?.showFileGenerationError(destPath)
            return false
        }
        CGImageDestinationSetProperties(destination, gifProperties as CFDictionary)

        var success = true

        for rep in reps {
            guard let normalizedRep = normalizedGIFFrame(from: rep, canvasWidth: maxWidth, canvasHeight: maxHeight),
                  let cgImage = normalizedRep.cgImage else {
                success = false
                break
            }
            CGImageDestinationAddImage(destination, cgImage, frameProperties as CFDictionary)
        }

        if success {
            success = CGImageDestinationFinalize(destination)
        }
        let tempOutPath = workingDirectory.appendingPathComponent(tempFileBaseName + "-out.gif")
        if success, let animatedData = gif89aData(fromGIF87aData: gifData as Data) {
            try? fileManager.removeItem(atPath: tempOutPath)
            success = (try? animatedData.write(to: URL(fileURLWithPath: tempOutPath))) != nil
        } else {
            success = false
        }
        guard success else {
            controller?.showFileGenerationError(destPath)
            return false
        }

        return copyTarget(from: tempOutPath, toPath: destPath)
    }

    private func generateAnimatedSVG(from sourcePaths: [String], toPath destPath: String) -> Bool {
        var result = ""
        var svgIds = [String]()
        // The largest frame, for the size of the scaled file (the frames are at its top left corner).
        var maxWidth: Double?
        var maxHeight: Double?

        for (idx, path) in sourcePaths.enumerated() {
            guard var svg = try? String(contentsOfFile: path, encoding: .utf8),
                  !svg.isEmpty else { continue }

            if let size = outerSVGSize(of: svg) {
                maxWidth = max(maxWidth ?? size.width, size.width)
                maxHeight = max(maxHeight ?? size.height, size.height)
            }

            var lines = svg.components(separatedBy: "\n")
            if lines.count >= 2,
               lines[0].hasPrefix("<?xml"),
               lines[1].hasPrefix("<!DOCTYPE") {
                lines.removeSubrange(0..<2)
            }
            svg = lines.joined(separator: "\n")

            let idPrefix = String(format: "%@-%ld-",
                                  destPath.lastPathComponent.deletingPathExtension.replacingOccurrences(of: " ", with: "_"),
                                  idx)

            svg = svg.replacingOccurrences(of: " id=\"", with: " id=\"\(idPrefix)")

            if let regex = try? NSRegularExpression(pattern: "(?<!\\&)\\#(?![0-9a-f]{6}(?![0-9a-f]))") {
                let range = NSRange(location: 0, length: svg.nsLength)
                svg = regex.stringByReplacingMatches(in: svg, options: [], range: range, withTemplate: "#\(idPrefix)")
            }

            let svgId = idPrefix + "svg"
            svgIds.append("#\(svgId)")

            let mstr = NSMutableString(string: svg)
            _ = mstr.replaceFirstOccuarnce(ofString: "<svg ", replacment: "<svg id=\"\(svgId)\" ")
            result += mstr as String
        }

        guard !svgIds.isEmpty else {
            controller?.showFileGenerationError(destPath)
            return false
        }

        let dur = Float(svgIds.count) * delay
        let repeatCount = loopCount == 0 ? "indefinite" : String(loopCount)
        let svgIdRefs = svgIds.joined(separator: ";")
        // Unscaled, the file has no size, as before.
        var sizeAttributes = ""
        if isScaled, let maxWidth, let maxHeight {
            sizeAttributes = String(format: " width=\"%@\" height=\"%@\"", svgNumberString(maxWidth), svgNumberString(maxHeight))
        }

        let output = String(format: "<?xml version=\"1.0\" standalone=\"no\"?>\n"
                            + "<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" \"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd\">\n"
                            + "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" version=\"1.1\"%@>\n"
                            + "<defs>%@</defs><use><animate attributeName=\"xlink:href\" begin=\"0s\" dur=\"%fs\" repeatCount=\"%@\" values=\"%@\" /></use></svg>",
                            sizeAttributes, result, dur, repeatCount, svgIdRefs)

        let tempOutPath = workingDirectory.appendingPathComponent(tempFileBaseName + "-out.svg")
        try? fileManager.removeItem(atPath: tempOutPath)

        do {
            try output.write(toFile: tempOutPath, atomically: false, encoding: .utf8)
        } catch {
            controller?.showFileGenerationError(destPath)
            return false
        }

        return copyTarget(from: tempOutPath, toPath: destPath)
    }

    private func pdf2svg(_ pdfFilePath: String, outputFileName svgFilePath: String, page: UInt, skipEmptyPage: Bool) -> Bool {
        guard controller?.mudrawExists() == true else { return false }

        if skipEmptyPage && page > 0 && page <= UInt(emptyPageFlags.count) && emptyPageFlags[Int(page) - 1] {
            return true
        }

        let arguments = ["-o", svgFilePath.quotingWithDoubleQuotations(),
                         pdfFilePath.quotingWithDoubleQuotations(),
                         String(format: "%ld", page)]

        let success = controller?.execCommand(mudrawPath.quotingWithDoubleQuotations(),
                                              atDirectory: workingDirectory,
                                              withArguments: arguments,
                                              quiet: quietFlag) ?? false
        if !success {
            controller?.showExecError("mudraw")
            return false
        }

        let outputExtension = (svgFilePath as NSString).pathExtension
        let outputtedSvgPath = "\(svgFilePath.deletingPathExtension)\(page).\(outputExtension)"
        if fileManager.fileExists(atPath: outputtedSvgPath) {
            try? fileManager.removeItem(atPath: svgFilePath)
            do {
                try fileManager.moveItem(atPath: outputtedSvgPath, toPath: svgFilePath)
            } catch {
                controller?.showFileGenerationError(svgFilePath)
                return false
            }
        }

        if deleteDisplaySizeFlag {
            if var mstr = try? String(contentsOfFile: svgFilePath, encoding: .utf8) {
                let pattern = "width=\".+?\" height=\".+?\" "
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: mstr, range: NSRange(location: 0, length: mstr.nsLength)) {
                    let nsstr = NSMutableString(string: mstr)
                    nsstr.replaceCharacters(in: match.range, with: "")
                    mstr = nsstr as String
                }
                try? mstr.write(toFile: svgFilePath, atomically: false, encoding: .utf8)
            }
        }

        return true
    }


    private func outlinePDF(_ pdfFileName: String,
                            intermediateOutlinedFileName: String,
                            outputFileName: String,
                            page: UInt,
                            addMargin: Bool,
                            useCache: Bool,
                            fillBackground fill: Bool) -> Bool {
        let extension_ = outputFileName.pathExtension.lowercased()
        // Int(_:) traps on a resolution level that is not finite or too large (from the command line or a profile).
        // Ghostscript cannot use such a resolution either; the quality priority one is used then. The speed priority
        // one, floor(720 s), is kept from 72 (Ghostscript refuses -r0) to the quality priority one.
        let qualityResolution = 20016
        let lowResolution = Int(exactly: (resolutionLevel * Float(Int(resolutionScale)) * 2 * 72).rounded(.towardZero))
            .map { min(max($0, 72), qualityResolution) } ?? qualityResolution
        let resolution = speedPriorityMode ? lowResolution : qualityResolution
        let trimFileName = tempFileBaseName + "-trim.pdf"

        if extension_ == "eps" {
            if isUsingNewGS() && plainTextFlag {
                _ = pdfcrop(pdfFileName, outputFileName: trimFileName, page: 0, addMargin: addMargin, useCache: useCache, fillBackground: false)

                var success = true
                let isEmpty = isEmptyPage(pdfFileName, page: page, success: &success)
                if !success { return false }

                if isEmpty {
                    _ = pdfcrop(pdfFileName, outputFileName: intermediateOutlinedFileName, page: page, addMargin: true, useCache: false, fillBackground: false)
                } else {
                    if !pdf2pdf(trimFileName, outputFileName: intermediateOutlinedFileName, resolution: resolution, page: page) ||
                        !fileManager.fileExists(atPath: workingDirectory.appendingPathComponent(intermediateOutlinedFileName)) {
                        return false
                    }
                }

                if !pdf2plainTextEps(intermediateOutlinedFileName, outputFileName: outputFileName, page: 1) {
                    return false
                }
            } else {
                if !pdf2eps(pdfFileName, outputFileName: outputFileName, resolution: resolution, page: page) ||
                    !fileManager.fileExists(atPath: workingDirectory.appendingPathComponent(outputFileName)) {
                    return false
                }
            }
        } else if extension_ == "pdf" {
            var success = true
            let isEmpty = isEmptyPage(pdfFileName, page: page, success: &success)
            if !success { return false }

            if isEmpty {
                _ = pdfcrop(pdfFileName, outputFileName: outputFileName, page: page, addMargin: addMargin, useCache: useCache, fillBackground: false)
            } else {
                if isUsingNewGS() {
                    _ = pdfcrop(pdfFileName, outputFileName: trimFileName, page: page, addMargin: addMargin, useCache: useCache, fillBackground: false)

                    if !pdf2pdf(trimFileName, outputFileName: outputFileName, resolution: resolution, page: 1) ||
                        !fileManager.fileExists(atPath: workingDirectory.appendingPathComponent(outputFileName)) {
                        return false
                    }
                } else {
                    if !pdf2eps(pdfFileName, outputFileName: intermediateOutlinedFileName, resolution: resolution, page: page) ||
                        !fileManager.fileExists(atPath: workingDirectory.appendingPathComponent(intermediateOutlinedFileName)) {
                        return false
                    }
                    _ = eps2pdf(intermediateOutlinedFileName, outputFileName: outputFileName, addMargin: addMargin)
                }
            }

            if fill && !transparentFlag {
                PDFDocument.fillBackground(of: workingDirectory.appendingPathComponent(outputFileName), with: fillColor)
            }
        } else {
            return false
        }

        return true
    }

    private func modifyEpsForOutliningPaths(_ epsName: String) -> Bool {
        guard let epsData = try? Data(contentsOf: URL(fileURLWithPath: epsName)) else { return false }

        var newData = Data("/oldstroke /stroke load def\n/stroke {strokepath fill} def\n".utf8)
        newData.append(epsData)
        return (try? newData.write(to: URL(fileURLWithPath: epsName))) != nil
    }

    private func convertPDF(_ pdfFileName: String,
                            intermediateOutlinedFileName: String,
                            outputFileName: String,
                            page: UInt,
                            useCache: Bool,
                            skipEmptyPage: Bool) -> Bool {
        let extension_ = outputFileName.pathExtension.lowercased()
        let outlinedPdfFileName = tempFileBaseName + "-outline.pdf"

        if emptyPageFlags.isEmpty {
            return false
        }
        if exitCurrentThread() {
            return false
        }

        if skipEmptyPage && page > 0 && page <= UInt(emptyPageFlags.count) && emptyPageFlags[Int(page) - 1] {
            return true
        }

        // A step that fails fails the conversion: what it left in the working folder is not the result.
        if extension_ == "pdf" {
            if !outlinePDF(pdfFileName,
                           intermediateOutlinedFileName: intermediateOutlinedFileName,
                           outputFileName: outputFileName,
                           page: page,
                           addMargin: true,
                           useCache: useCache,
                           fillBackground: true) {
                return false
            }
        } else if extension_ == "eps" {
            if !outlinePDF(pdfFileName,
                           intermediateOutlinedFileName: outlinedPdfFileName,
                           outputFileName: intermediateOutlinedFileName,
                           page: page,
                           addMargin: false,
                           useCache: useCache,
                           fillBackground: false) {
                return false
            }

            if transparentFlag && hasMargin {
                // Scaling needs the box with the margins: one that is not enlarged is an error then.
                if !enlargeBoundingBox(of: workingDirectory.appendingPathComponent(intermediateOutlinedFileName)) && isScaled {
                    controller?.showVectorScaleError(.unreadableEPS(outputFilePath))
                    return false
                }
            }

            if fileManager.fileExists(atPath: outputFileName) {
                try? fileManager.removeItem(atPath: outputFileName)
            }
            try? fileManager.moveItem(atPath: workingDirectory.appendingPathComponent(intermediateOutlinedFileName), toPath: outputFileName)
        } else {
            if !outlinePDF(pdfFileName,
                           intermediateOutlinedFileName: intermediateOutlinedFileName,
                           outputFileName: outlinedPdfFileName,
                           page: page,
                           addMargin: false,
                           useCache: useCache,
                           fillBackground: false) {
                return false
            }

            if !pdf2image(workingDirectory.appendingPathComponent(outlinedPdfFileName),
                          outputFileName: outputFileName, page: 1, crop: false) {
                return false
            }
        }

        return true
    }

    private func copyTarget(from sourcePath: String, toPath destPath: String) -> Bool {
        // The same file written another way (/tmp and /private/tmp, a symbolic link): removing the
        // destination would remove the source.
        if sourcePath == destPath || Utility.isSameFile(sourcePath, destPath) { return true }

        let fileExists = fileManager.fileExists(atPath: destPath)

        if fileExists {
            if fileManager.isDirectory(atPath: destPath) || ((try? fileManager.removeItem(atPath: destPath)) == nil) {
                controller?.showCannotOverwriteError(destPath)
                return false
            }
        } else {
            let destDir = destPath.deletingLastPathComponent
            let dirExists = fileManager.fileExists(atPath: destDir)

            if (!dirExists && ((try? fileManager.createDirectory(atPath: destDir, withIntermediateDirectories: true)) == nil)) ||
                (dirExists && !fileManager.isDirectory(atPath: destDir)) {
                controller?.showCannotCreateDirectoryError(destDir)
                return false
            }
        }

        guard (try? fileManager.copyItem(atPath: sourcePath, toPath: destPath)) != nil else {
            controller?.showFileGenerationError(destPath)
            return false
        }
        return true
    }

    /// The source to keep in the outputs. nil when it is not kept or cannot be read.
    private func sourceToEmbed(_ texFilePath: String) -> String? {
        guard embedSource,
              fileManager.isRegularFile(atPath: texFilePath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: texFilePath)) else { return nil }

        var detectedEncoding: UInt = 0
        return String.stringWithAutoEncodingDetectionOfData(data, detectedEncoding: &detectedEncoding,
            url: URL(fileURLWithPath: texFilePath), preferred: EncodingDetector.preferredEncoding(forKanji: sourceEncoding))
    }

    /// Copies a finished PDF of the working folder to the output, with the source kept in an annotation of its first page.
    /// The annotation is added before the copy: an output is never written twice, nor left without its source.
    private func copyPDF(from sourcePath: String, toPath destPath: String, embedding texFilePath: String) -> Bool {
        if let contents = sourceToEmbed(texFilePath) {
            guard let doc = PDFDocument(filePath: sourcePath),
                  let page = doc.page(at: 0) else {
                controller?.showFileGenerationError(destPath)
                return false
            }

            let annotation = PDFAnnotation(bounds: .zero, forType: .text, withProperties: nil)
            annotation.shouldDisplay = false
            annotation.shouldPrint = false
            annotation.contents = AnnotationHeader + contents

            page.addAnnotation(annotation)
            // PDFDocument.write(to:) goes through a file of the same name in the temporary folder that all processes share.
            guard let pdfData = doc.dataRepresentation(),
                  (try? pdfData.write(to: URL(fileURLWithPath: sourcePath))) != nil else {
                controller?.showFileGenerationError(destPath)
                return false
            }
        }
        return copyTarget(from: sourcePath, toPath: destPath)
    }

    /// Keeps the source in an extended attribute of the output.
    private func embedTeXSource(_ texFilePath: String, intoFile filePath: String) {
        guard let contents = sourceToEmbed(texFilePath) else { return }

        // withCStringの外へポインタを持ち出すと、原稿の拡張属性保存に失敗する。
        _ = filePath.withCString { target in
            contents.withCString { val in
                setxattr(target, eaKey, val, strlen(val), 0, 0)
            }
        }
    }

    private func fileModificationDate(atPath filePath: String) -> Date? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: filePath) else { return nil }
        return attributes[.modificationDate] as? Date
    }

    private func convertPDF(_ pdfFilePath: String, toOutlinedSVG svgFilePath: String, page: UInt) -> Bool {
        let baseName = tempFileBaseName.pathStringByAppendingPageNumber(page)
        let outlinedPdfFileName = baseName + "-outline.pdf"
        let croppedPdfFileName = baseName + "-crop.pdf"
        let trimmedPdfFileName = baseName + "-trim.pdf"
        let tempEpsFileName = baseName.appendingPathExtension("eps") ?? "\(baseName).eps"

        if isUsingNewGS() {
            // 背景合成はアウトライン化より先に行い、Quartzによる再描画で
            // GhostscriptのExtGState参照が壊れるのを防ぐ。
            if !pdfcrop(pdfFilePath, outputFileName: croppedPdfFileName, page: page, addMargin: true, useCache: false, fillBackground: true) {
                controller?.showFileGenerationError(svgFilePath)
                return false
            }

            let originalKeepPageSizeFlag = keepPageSizeFlag
            keepPageSizeFlag = true

            if !outlinePDF(croppedPdfFileName,
                           intermediateOutlinedFileName: outlinedPdfFileName,
                           outputFileName: outlinedPdfFileName,
                           page: 1,
                           addMargin: false,
                           useCache: false,
                           fillBackground: false) {
                keepPageSizeFlag = originalKeepPageSizeFlag
                return false
            }

            keepPageSizeFlag = originalKeepPageSizeFlag

            guard pdf2svg(outlinedPdfFileName, outputFileName: svgFilePath, page: 1, skipEmptyPage: false) else { return false }
            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
        } else {
            if !pdfcrop(pdfFilePath, outputFileName: croppedPdfFileName, page: page, addMargin: false, useCache: true, fillBackground: false) {
                controller?.showFileGenerationError(svgFilePath)
                return false
            }

            if !outlinePDF(croppedPdfFileName,
                           intermediateOutlinedFileName: tempEpsFileName,
                           outputFileName: trimmedPdfFileName,
                           page: 1,
                           addMargin: true,
                           useCache: false,
                           fillBackground: true) {
                return false
            }

            guard pdf2svg(trimmedPdfFileName, outputFileName: svgFilePath, page: 1, skipEmptyPage: false) else { return false }
            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
        }

        return true
    }

    // MARK: - Scaling vector images

    /// Whether the vector images are scaled: the resolution level is the factor times 5, and 5 leaves them as before.
    private var isScaled: Bool {
        resolutionLevel != 1 && vectorExtensions.contains(outputFilePath.pathExtension.lowercased())
    }

    /// The factor as it is written for Ghostscript and in EPS files: the shortest decimal of the level divided by 5.
    private var scaleText: String { "\(resolutionLevel)" }

    /// The factor, the number that scaleText writes.
    private var scale: Double { Double(scaleText) ?? Double(resolutionLevel) }

    /// Whether the vector images can be scaled, checked before anything is converted. A factor that is not a finite
    /// positive number is the error of too large an image, as for bitmap images; an old Ghostscript cannot scale.
    private func checkScale() -> Bool {
        guard isScaled else { return true }
        guard scale.isFinite, scale > 0 else {
            controller?.showImageSizeError()
            return false
        }
        guard isUsingNewGS() else {
            controller?.showVectorScaleError(.oldGhostscript)
            return false
        }
        return true
    }

    /// Scales a finished page (a file of one page in the working folder) in place, once, after every margin,
    /// background and outline is in it.
    private func scaleVectorFile(atPath path: String, outputPath: String) -> Bool {
        switch path.pathExtension.lowercased() {
        case "pdf":
            return scalePDF(atPath: path, outputPath: outputPath)
        case "eps":
            guard let data = Data(filePath: path) else {
                controller?.showFileGenerationError(outputPath)
                return false
            }
            switch scaledEPS(data, by: scale, scaleText: scaleText) {
            case .scaled(let scaledData):
                guard scaledData.writeToPath(path) else {
                    controller?.showFileGenerationError(outputPath)
                    return false
                }
                return true
            case .unreadable:
                controller?.showVectorScaleError(.unreadableEPS(outputPath))
                return false
            case .tooLarge:
                controller?.showImageSizeError()
                return false
            }
        case "svg":
            guard let svg = try? String(contentsOfFile: path, encoding: .utf8) else {
                controller?.showFileGenerationError(outputPath)
                return false
            }
            switch scaledSVG(svg, by: scale) {
            case .scaled(let scaledSVG):
                guard (try? scaledSVG.write(toFile: path, atomically: false, encoding: .utf8)) != nil else {
                    controller?.showFileGenerationError(outputPath)
                    return false
                }
                return true
            case .unreadable:
                controller?.showVectorScaleError(.unreadableSVG(outputPath))
                return false
            case .tooLarge:
                controller?.showImageSizeError()
                return false
            }
        default:
            return true
        }
    }

    /// Scales a PDF file of one page with Ghostscript's pdfwrite (not PDFKit, whose rewriting can break the page), or
    /// without it when the text is kept: pdfwrite changes the characters that can be searched and copied.
    /// The page shown (the CropBox within the MediaBox, turned by /Rotate) becomes a page of that size times the
    /// factor, at the origin, with the rotation drawn in it.
    private func scalePDF(atPath path: String, outputPath: String) -> Bool {
        guard let document = CGPDFDocument(URL(fileURLWithPath: path) as CFURL), let page = document.page(at: 1) else {
            controller?.showFileGenerationError(outputPath)
            return false
        }
        let mediaBox = page.getBoxRect(.mediaBox)
        let shownBox = page.getBoxRect(.cropBox).intersection(mediaBox)
        // A CropBox outside the MediaBox: the whole page is kept, as the margins keep it.
        let useCropBox = !shownBox.isNull && !shownBox.isEmpty
        let box = useCropBox ? shownBox : mediaBox
        let turned = ((page.rotationAngle % 360) + 360) % 360 % 180 == 90
        // A page in units larger than 1 bp (/UserUnit, PDF 1.6): its size in bp is the box times the unit.
        var userUnit: CGPDFReal = 1
        if let dictionary = page.dictionary, CGPDFDictionaryGetNumber(dictionary, "UserUnit", &userUnit),
           userUnit.isFinite, userUnit > 0 {
        } else {
            userUnit = 1
        }
        let exactWidth = (turned ? box.height : box.width) * userUnit * scale
        let exactHeight = (turned ? box.width : box.height) * userUnit * scale
        guard exactWidth.isFinite, exactHeight.isFinite,
              exactWidth <= maximumScaledPDFSide, exactHeight <= maximumScaledPDFSide else {
            controller?.showImageSizeError()
            return false
        }
        // The size as it is written for Ghostscript (six decimals), which the limits and the result are checked with.
        let width = (exactWidth * 1_000_000).rounded() / 1_000_000
        let height = (exactHeight * 1_000_000).rounded() / 1_000_000
        guard width >= minimumScaledPDFSide, height >= minimumScaledPDFSide else {
            controller?.showVectorScaleError(.tooSmallPDF(outputPath))
            return false
        }

        controller?.appendOutputAndScroll(String(format: "TeX2img: Scaling the PDF by %@...\n\n", scaleText), quiet: quietFlag)
        if keepsText {
            let scaling = PDFPageCopier.Scaling(shownBox: box, factor: userUnit * scale, width: width, height: height)
            if PDFPageCopier.write([.init(document: document, page: page, scaling: scaling)], to: path) { return true }
            showTextMayDiffer()
        }

        let scaledFileName = tempFileBaseName + "-scale.pdf"
        var arguments = ["-dSAFER",
                         "-dNOPAUSE",
                         "-dBATCH",
                         "-sDEVICE=pdfwrite",
                         "-dCompatibilityLevel=1.5"]
        if !leaveTextFlag {
            arguments.append("-dNoOutputFonts")
        }
        if useCropBox {
            arguments.append("-dUseCropBox")
        }
        arguments += ["-dFIXEDMEDIA",
                      String(format: "-dDEVICEWIDTHPOINTS=%.6f", width),
                      String(format: "-dDEVICEHEIGHTPOINTS=%.6f", height),
                      "-dPDFFitPage",
                      "-dAutoRotatePages=/None",
                      "-dFirstPage=1",
                      "-dLastPage=1",
                      "-sOutputFile=" + scaledFileName.quotingWithDoubleQuotations(),
                      "-f",
                      path.quotingWithDoubleQuotations()]

        let scaledFilePath = workingDirectory.appendingPathComponent(scaledFileName)
        try? fileManager.removeItem(atPath: scaledFilePath)
        let status = controller?.execCommand(gsPath, atDirectory: workingDirectory, withArguments: arguments, quiet: quietFlag) ?? false
        controller?.appendOutputAndScroll("\n", quiet: quietFlag)
        guard status, fileManager.fileExists(atPath: scaledFilePath) else {
            controller?.showExecError("Ghostscript")
            return false
        }
        // Ghostscript rounds the size it writes to 0.01 bp: a side off by more than that (and 1 % of it) is an error.
        guard let scaledDocument = CGPDFDocument(URL(fileURLWithPath: scaledFilePath) as CFURL),
              let scaledPage = scaledDocument.page(at: 1) else {
            controller?.showFileGenerationError(outputPath)
            return false
        }
        let scaledMediaBox = scaledPage.getBoxRect(.mediaBox)
        let scaledShownBox = scaledPage.getBoxRect(.cropBox).intersection(scaledMediaBox)
        let scaledBox = scaledShownBox.isNull || scaledShownBox.isEmpty ? scaledMediaBox : scaledShownBox
        var scaledUserUnit: CGPDFReal = 1
        if let dictionary = scaledPage.dictionary, CGPDFDictionaryGetNumber(dictionary, "UserUnit", &scaledUserUnit),
           scaledUserUnit.isFinite, scaledUserUnit > 0 {
        } else {
            scaledUserUnit = 1
        }
        let scaledTurned = ((scaledPage.rotationAngle % 360) + 360) % 360 % 180 == 90
        let scaledWidth = (scaledTurned ? scaledBox.height : scaledBox.width) * scaledUserUnit
        let scaledHeight = (scaledTurned ? scaledBox.width : scaledBox.height) * scaledUserUnit
        let tolerance = { (side: Double) in max(0.005 + 1e-9, side * 0.01) }
        guard abs(scaledWidth - width) <= tolerance(width), abs(scaledHeight - height) <= tolerance(height) else {
            try? fileManager.removeItem(atPath: scaledFilePath)
            controller?.showExecError("Ghostscript")
            return false
        }
        try? fileManager.removeItem(atPath: path)
        guard (try? fileManager.moveItem(atPath: scaledFilePath, toPath: path)) != nil else {
            controller?.showFileGenerationError(outputPath)
            return false
        }
        return true
    }

    private func gzipSVG(_ svgPath: String, toSVGZ svgzPath: String) -> Bool {
        // Into a file of its own, then copied as the other formats are: the shell's ">" writes through a symbolic
        // link at the output path, into the file it points to (the input, for one).
        let gzipFileName = tempFileBaseName + "-out.svgz"
        let success = controller?.execCommand("/usr/bin/gzip",
                                              atDirectory: workingDirectory,
                                              withArguments: ["-cfq9",
                                                              svgPath.quotingWithDoubleQuotations(),
                                                              "> " + gzipFileName.quotingWithDoubleQuotations()],
                                              quiet: quietFlag) ?? false
        if !success {
            controller?.showFileGenerationError(svgzPath)
            return false
        }
        return copyTarget(from: workingDirectory.appendingPathComponent(gzipFileName), toPath: svgzPath)
    }


    /// The products are made in the working folder under temporary names, "<temp>-output.<ext>",
    /// "<temp>-output-2.<ext>", … (SVG for SVGZ), and copied to the output files at the end. A file in the
    /// working folder that has the name of an output file is not touched.
    private var intermediateOutputFileName: String {
        let extension_ = outputFilePath.pathExtension.lowercased()
        return tempFileBaseName + "-output." + (extension_ == "svgz" ? "svg" : extension_)
    }

    /// The files that the conversion writes, before empty pages are known.
    private func outputFilePaths() -> [String] {
        let extension_ = outputFilePath.pathExtension.lowercased()
        if mergeableExtensions.contains(extension_) && mergeOutputsFlag {
            return [outputFilePath]
        }
        return stride(from: 1, through: pageCount, by: 1).map { outputFilePath.pathStringByAppendingPageNumber(UInt($0)) }
    }

    private func compileAndConvert() -> Bool {
        let texFilePath = String(format: "%@.tex", workingDirectory.appendingPathComponent(tempFileBaseName))
        let dviFilePath = String(format: "%@.dvi", workingDirectory.appendingPathComponent(tempFileBaseName))
        let psFilePath = String(format: "%@.ps", workingDirectory.appendingPathComponent(tempFileBaseName))
        let pdfFilePath = String(format: "%@.pdf", workingDirectory.appendingPathComponent(tempFileBaseName))
        let croppedPdfFilePath = String(format: "%@-crop.pdf", workingDirectory.appendingPathComponent(tempFileBaseName))
        let pdfFileName = tempFileBaseName + ".pdf"
        let outputEpsFileName = tempFileBaseName + ".eps"
        let outputFileName = intermediateOutputFileName
        let extension_ = outputFilePath.pathExtension.lowercased()

        var texDate: Date?
        var dviDate: Date?
        var psDate: Date?
        var pdfDate: Date?
        var success = false
        var compilationSucceeded = false
        var requireDviDriver = false
        var requireGS = false

        errorsIgnored = false
        fileManager.changeCurrentDirectoryPath(workingDirectory)

        if !pdfInputMode && !psInputMode {
            success = tex2dvi(texFilePath)
            if !success {
                if ignoreErrorsFlag {
                    errorsIgnored = true
                } else {
                    controller?.showCompileError()
                    if latexSource == .fixedDefault && directedLatexPath == nil {
                        controller?.showDefaultCompilerHint()
                    }
                    return false
                }
            }
            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

            compilationSucceeded = false
            requireDviDriver = false
            texDate = fileModificationDate(atPath: texFilePath)

            if fileManager.fileExists(atPath: pdfFilePath) {
                pdfDate = fileModificationDate(atPath: pdfFilePath)
                if let pdfDate, let texDate, (pdfDate as NSDate).isNewerThan(texDate as NSDate) {
                    requireDviDriver = false
                    compilationSucceeded = true
                }
            }

            if !compilationSucceeded && fileManager.fileExists(atPath: dviFilePath) {
                dviDate = fileModificationDate(atPath: dviFilePath)
                if let dviDate, let texDate, (dviDate as NSDate).isNewerThan(texDate as NSDate) {
                    requireDviDriver = true
                    compilationSucceeded = true
                }
            }

            if !compilationSucceeded {
                controller?.showExecError("LaTeX")
                return false
            }

            if requireDviDriver {
                // The DVI driver of the settings is looked for now, as when the options were read (the folder where that
                // of a directive is looked for).
                if dviDriverCheckDeferred {
                    dviDriverPath = controller?.resolvedCommand(dviDriverPath) ?? dviDriverPath
                }
                if let name = pendingDirectedDviDriver {
                    switch DirectedProgramResolver.resolve(name: name, settingProgram: dviDriverPath.programPath,
                                                           excludedFolders: excludedFoldersForDirectives) {
                    case .found(let path):
                        directedDviDriverPath = path
                        controller?.appendOutputAndScroll("TeX2img: Converting the DVI file with \(name) (\(path)), as a directive in the source says.\n",
                                                          quiet: quietFlag)
                    case .notFound(let reasons):
                        controller?.showDirectiveError(name: name, kind: .driver, reasons: reasons)
                        return false
                    }
                }
                if dviDriverCheckDeferred && directedDviDriverPath == nil
                    && controller?.dviDriverExists(atPath: dviDriverPath.programPath) != true {
                    return false
                }
                success = execDviDriver(dviFilePath)
                if !success {
                    if ignoreErrorsFlag {
                        errorsIgnored = true
                    } else {
                        controller?.showExecError("DVI driver")
                        return false
                    }
                }
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                compilationSucceeded = false
                requireGS = false

                if fileManager.fileExists(atPath: pdfFilePath) {
                    pdfDate = fileModificationDate(atPath: pdfFilePath)
                    if let pdfDate, let texDate, (pdfDate as NSDate).isNewerThan(texDate as NSDate) {
                        requireGS = false
                        compilationSucceeded = true
                    }
                }

                if !compilationSucceeded && fileManager.fileExists(atPath: psFilePath) {
                    psDate = fileModificationDate(atPath: psFilePath)
                    if let psDate, let dviDate, (psDate as NSDate).isNewerThan(dviDate as NSDate) {
                        requireGS = true
                        compilationSucceeded = true
                    }
                }

                if !compilationSucceeded {
                    controller?.showExecError("DVI driver")
                    return false
                }
            }
        }

        if psInputMode || requireGS {
            // PS/EPS直接入力ではDVI変換を通らないため、ここで入力日時を取得する。
            psDate = fileModificationDate(atPath: psFilePath)
            success = ps2pdf(psFilePath, outputFile: pdfFilePath)
            if !success {
                if ignoreErrorsFlag {
                    errorsIgnored = true
                } else {
                    return false
                }
            }
            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

            compilationSucceeded = false

            if fileManager.fileExists(atPath: pdfFilePath) {
                pdfDate = fileModificationDate(atPath: pdfFilePath)
                if let pdfDate, let psDate, (pdfDate as NSDate).isNewerThan(psDate as NSDate) {
                    compilationSucceeded = true
                }
            }

            if !compilationSucceeded {
                controller?.showExecError("Ghostscript")
                return false
            }
        }

        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

        // A PDF that needs a password to open has no pages for PDFKit.
        guard let pdfDocument = PDFDocument(filePath: pdfFilePath), !pdfDocument.isLocked, pdfDocument.pageCount > 0 else {
            controller?.showFileFormatError(pdfFilePath)
            return false
        }

        pageCount = pdfDocument.pageCount

        // An output file that is the input file (a page-numbered one too) would replace it.
        if let inputFilePath, let samePath = outputFilePaths().first(where: { Utility.outputReplacesInput(output: $0, input: inputFilePath) }) {
            controller?.showSameInputOutputError(samePath)
            return false
        }

        // Before anything is converted: a factor that cannot be used, or an old Ghostscript, is an error then.
        if !checkScale() { return false }
        // A scale that underflows to 0 makes no bitmap image, a blank page included (it would be skipped).
        if bitmapExtensions.contains(extension_) && resolutionLevel <= 0 {
            controller?.showImageTooSmallError()
            return false
        }

        emptyPageFlags = []
        for i in stride(from: 1, through: pageCount, by: 1) {
            var pageSuccess = true
            let isEmpty = willEmptyPageBeCreated(pdfFilePath, page: UInt(i), success: &pageSuccess)
            if !pageSuccess { return false }
            emptyPageFlags.append(isEmpty)
        }

        whitePageFlags = []
        for i in stride(from: 1, through: pageCount, by: 1) {
            var pageSuccess = true
            let isWhite = isEmptyPage(pdfFilePath, page: UInt(i), success: &pageSuccess)
            if !pageSuccess { return false }
            let isSkipped = i <= emptyPageFlags.count && emptyPageFlags[i - 1]
            whitePageFlags.append(isWhite && !isSkipped)
        }

        // PDFから各形式に変換
        if bitmapExtensions.contains(extension_) && speedPriorityMode {
            for i in stride(from: 1, through: pageCount, by: 1) {
                success = pdf2image(pdfFilePath,
                                    outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                    page: UInt(i), crop: true)
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                if !success { return success }
            }
        } else if extension_ == "pdf" && keepsText {
            for i in stride(from: 1, through: pageCount, by: 1) {
                success = pdfcrop(pdfFilePath,
                                  outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                  page: UInt(i), addMargin: true, useCache: false, fillBackground: !transparentFlag)
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                if !success {
                    controller?.showFileGenerationError(outputFilePath.pathStringByAppendingPageNumber(UInt(i)))
                    return success
                }
            }
        } else if (extension_ == "svg" || extension_ == "svgz") && keepsText {
            // Text-keeping SVG, unless the pages are merged into one file: that is the animated SVG below.
            if transparentFlag {
                _ = pdfcrop(pdfFilePath, outputFileName: croppedPdfFilePath, page: 0, addMargin: true, useCache: true, fillBackground: false)
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                for i in stride(from: 1, through: pageCount, by: 1) {
                    success = pdf2svg(croppedPdfFilePath,
                                      outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                      page: UInt(i), skipEmptyPage: true)
                    if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                    if !success { return success }
                }
            } else {
                _ = pdfcrop(pdfFilePath, outputFileName: croppedPdfFilePath, page: 1, addMargin: true, useCache: false, fillBackground: true)
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                for i in stride(from: 1, through: pageCount, by: 1) {
                    _ = pdfcrop(pdfFilePath,
                                outputFileName: croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i)),
                                page: UInt(i), addMargin: true, useCache: false, fillBackground: true)
                    if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                    success = pdf2svg(croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i)),
                                      outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                      page: 1, skipEmptyPage: false)
                    if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                    if !success { return success }
                }
            }
        } else {
            if transparentFlag || bitmapExtensions.contains(extension_) {
                if extension_ == "svg" || extension_ == "svgz" {
                    for i in stride(from: 1, through: pageCount, by: 1) {
                        if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }
                        success = convertPDF(pdfFileName,
                                             toOutlinedSVG: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             page: UInt(i))
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                        if !success { return success }
                    }
                } else if isUsingNewGS() {
                    if extension_ == "eps" {
                        for i in stride(from: 1, through: pageCount, by: 1) {
                            if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }
                            let croppedFile = croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i))
                            _ = pdfcrop(pdfFilePath, outputFileName: croppedFile, page: UInt(i), addMargin: false, useCache: false, fillBackground: false)
                            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                            success = convertPDF(croppedFile.lastPathComponent,
                                                 intermediateOutlinedFileName: outputEpsFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 page: 1, useCache: false, skipEmptyPage: false)
                            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                            if !success { return success }
                        }
                    } else {
                        for i in stride(from: 1, through: pageCount, by: 1) {
                            success = convertPDF(pdfFileName,
                                                 intermediateOutlinedFileName: outputEpsFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 page: UInt(i), useCache: true, skipEmptyPage: true)
                            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                            if !success { return success }
                        }
                    }
                } else {
                    for i in stride(from: 1, through: pageCount, by: 1) {
                        if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }
                        let croppedFile = croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i))
                        _ = pdfcrop(pdfFilePath, outputFileName: croppedFile, page: UInt(i), addMargin: false, useCache: false, fillBackground: false)
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                        success = convertPDF(croppedFile.lastPathComponent,
                                             intermediateOutlinedFileName: outputEpsFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             page: 1, useCache: false, skipEmptyPage: false)
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                        if !success { return success }
                    }
                }
            } else {
                if extension_ == "eps" {
                    for i in stride(from: 1, through: pageCount, by: 1) {
                        if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }
                        let croppedFile = croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i))
                        _ = pdfcrop(pdfFilePath, outputFileName: croppedFile, page: UInt(i), addMargin: true, useCache: false, fillBackground: true)
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                        success = convertPDF(croppedFile.lastPathComponent,
                                             intermediateOutlinedFileName: outputEpsFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             page: 1, useCache: false, skipEmptyPage: false)
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                        if !success { return success }
                    }
                } else if extension_ == "pdf" {
                    for i in stride(from: 1, through: pageCount, by: 1) {
                        if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }

                        if i <= whitePageFlags.count && whitePageFlags[i - 1] {
                            _ = pdfcrop(pdfFilePath,
                                        outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                        page: UInt(i), addMargin: true, useCache: false, fillBackground: !transparentFlag)
                        } else {
                            _ = pdfcrop(pdfFilePath,
                                        outputFileName: croppedPdfFilePath.pathStringByAppendingPageNumber(UInt(i)),
                                        page: UInt(i), addMargin: false, useCache: false, fillBackground: false)
                            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }

                            success = convertPDF(croppedPdfFilePath.lastPathComponent.pathStringByAppendingPageNumber(UInt(i)),
                                                 intermediateOutlinedFileName: outputEpsFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 outputFileName: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                                 page: 1, useCache: false, skipEmptyPage: false)
                            if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                            if !success { return success }
                        }
                    }
                } else if extension_ == "svg" || extension_ == "svgz" {
                    for i in stride(from: 1, through: pageCount, by: 1) {
                        if i <= emptyPageFlags.count && emptyPageFlags[i - 1] { continue }
                        success = convertPDF(pdfFileName,
                                             toOutlinedSVG: outputFileName.pathStringByAppendingPageNumber(UInt(i)),
                                             page: UInt(i))
                        if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
                        if !success { return success }
                    }
                }
            }
        }

        // Each finished page is scaled once, before the pages are merged or compressed and the source is embedded.
        if isScaled {
            let merged = mergeableExtensions.contains(extension_) && mergeOutputsFlag
            for i in stride(from: 1, through: pageCount, by: 1) where i <= emptyPageFlags.count && !emptyPageFlags[i - 1] {
                let pagePath = workingDirectory.appendingPathComponent(outputFileName.pathStringByAppendingPageNumber(UInt(i)))
                let outputPath = merged ? outputFilePath : outputFilePath.pathStringByAppendingPageNumber(UInt(i))
                guard fileManager.fileExists(atPath: pagePath) else {
                    controller?.showFileGenerationError(outputPath)
                    return false
                }
                if !scaleVectorFile(atPath: pagePath, outputPath: outputPath) { return false }
                if controller?.exitCurrentThreadIfTaskKilled() == true { return false }
            }
        }

        if mergeableExtensions.contains(extension_) && mergeOutputsFlag {
            var outputFiles = [String]()
            for i in stride(from: 1, through: pageCount, by: 1) {
                if i <= emptyPageFlags.count && !emptyPageFlags[i - 1] {
                    outputFiles.append(workingDirectory.appendingPathComponent(outputFileName.pathStringByAppendingPageNumber(UInt(i))))
                }
            }

            if !outputFiles.isEmpty {
                if fileManager.isDirectory(atPath: outputFilePath) {
                    controller?.showCannotOverwriteError(outputFilePath)
                    return false
                }

                if outputFiles.count > 1 {
                    controller?.appendOutputAndScroll(String(format: "TeX2img: Merging %@s...\n\n", extension_.uppercased()), quiet: quietFlag)
                }

                if extension_ == "pdf" {
                    if outputFiles.count > 1 {
                        let tempOutPath = workingDirectory.appendingPathComponent(tempFileBaseName + "-out.pdf")
                        try? fileManager.removeItem(atPath: tempOutPath)
                        success = keepsText && PDFPageCopier.merge(outputFiles, to: tempOutPath)
                        if !success {
                            if keepsText { showTextMayDiffer() }
                            success = PDFDocument(merging: outputFiles)?.writeToFilePath(tempOutPath) ?? false
                        }
                        if success {
                            success = copyPDF(from: tempOutPath, toPath: outputFilePath, embedding: texFilePath)
                        } else {
                            controller?.showFileGenerationError(outputFilePath)
                        }
                    } else {
                        success = copyPDF(from: outputFiles[0], toPath: outputFilePath, embedding: texFilePath)
                    }
                    if !success { return false }
                }

                if extension_ == "tiff" {
                    if outputFiles.count > 1 {
                        success = mergeTIFFFiles(outputFiles, toPath: outputFilePath)
                    } else {
                        success = copyTarget(from: outputFiles[0], toPath: outputFilePath)
                    }
                    if !success { return false }
                }

                if extension_ == "gif" {
                    if outputFiles.count > 1 {
                        success = generateAnimatedGIF(from: outputFiles, toPath: outputFilePath)
                    } else {
                        success = copyTarget(from: outputFiles[0], toPath: outputFilePath)
                    }
                    if !success { return false }
                }

                if extension_ == "svg" || extension_ == "svgz" {
                    if outputFiles.count > 1 {
                        if extension_ == "svgz" {
                            let newSvgPath = workingDirectory.appendingPathComponent(tempFileBaseName + "-merge.svg")
                            success = generateAnimatedSVG(from: outputFiles, toPath: newSvgPath)
                            if success {
                                success = gzipSVG(newSvgPath, toSVGZ: outputFilePath)
                            }
                        } else {
                            success = generateAnimatedSVG(from: outputFiles, toPath: outputFilePath)
                        }
                    } else if extension_ == "svgz" {
                        success = gzipSVG(outputFiles[0], toSVGZ: outputFilePath)
                    } else {
                        success = copyTarget(from: outputFiles[0], toPath: outputFilePath)
                    }
                    if !success { return false }
                }

                if success {
                    embedTeXSource(texFilePath, intoFile: outputFilePath)
                }

                if copyToClipboard {
                    copyFilePathsToPasteboard([outputFilePath])
                }
            }
        } else {
            var destURLs = [NSURL]()

            for i in stride(from: 1, through: pageCount, by: 1) {
                if i <= emptyPageFlags.count && !emptyPageFlags[i - 1] {
                    let destPath = outputFilePath.pathStringByAppendingPageNumber(UInt(i))
                    destURLs.append(NSURL(fileURLWithPath: destPath))

                    let origPath = workingDirectory.appendingPathComponent(outputFileName.pathStringByAppendingPageNumber(UInt(i)))
                    if extension_ == "svgz" {
                        success = gzipSVG(origPath, toSVGZ: destPath)
                    } else if extension_ == "pdf" {
                        success = copyPDF(from: origPath, toPath: destPath, embedding: texFilePath)
                    } else {
                        success = copyTarget(from: origPath, toPath: destPath)
                    }

                    if success {
                        embedTeXSource(texFilePath, intoFile: destPath)
                    } else {
                        return false
                    }
                }
            }

            if copyToClipboard && !destURLs.isEmpty {
                copyFilePathsToPasteboard(destURLs.compactMap { $0.path })
            }
        }

        return true
    }
    /// Every AppleScript of TeX2img runs here, one after another and not on the main thread: an application that does not
    /// answer, or macOS asking the user to allow it, would hold TeX2img meanwhile. The main thread must not wait for it.
    static let appleScriptQueue = DispatchQueue(label: "TeX2img.AppleScript", qos: .userInitiated)

    /// Compiles the script and returns what runs it, which returns the error, or nil when the script succeeded.
    private static func compile(_ source: String) -> () -> NSDictionary? {
        let script = NSAppleScript(source: source)
        var compileError: NSDictionary?
        guard let script, script.compileAndReturnError(&compileError) else { return { compileError ?? [:] } }
        return {
            var errorInfo: NSDictionary?
            // It returns nil on failure, although it is imported as never nil.
            let result: NSAppleEventDescriptor? = script.executeAndReturnError(&errorInfo)
            return result == nil ? errorInfo ?? [:] : nil
        }
    }

    /// Shows the permission that the script failed for lack of; false for any other error. Cancelling shows nothing.
    /// Without the permission to send keystrokes, the application is the one pasted into, not System Events that sends them.
    private static func showsPermissionError(_ errorInfo: NSDictionary?, _ controller: OutputController?, pastingInto destination: String? = nil) -> Bool {
        if let missing = PrivacyPermission.from(appleScriptError: errorInfo) {
            controller?.showPermissionError(missing.permission, appName: missing.permission == .accessibility ? destination : missing.appName)
            return true
        }
        return (errorInfo?[NSAppleScript.errorNumber] as? NSNumber)?.intValue == -128
    }

    /// Whether macOS sends keystrokes to the application without asking the user. macOS 27.3 and later allow it for each
    /// application; earlier versions fail with an error when it is not allowed.
    private static func keystrokesAllowed(to appName: String) -> Bool {
        guard #available(macOS 27.3, *) else { return true }
        let targets = PrivacyPermission.keystrokeTargets(
            of: appName, frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            isRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty },
            isInstalled: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: targets] as CFDictionary)
    }

    /// Pastes the files that this conversion copied to the clipboard.
    private func paste(into appName: String) {
        let controller = controller, changeCount = copiedChangeCount, deadline = Date(timeIntervalSinceNow: 60)
        Self.appleScriptQueue.async {
            guard let (failure, errorInfo) = AutoPasteScript.paste(into: appName, until: deadline,
                                                                   clipboardIsOurs: { NSPasteboard.general.changeCount == changeCount },
                                                                   keystrokesAllowed: { Self.keystrokesAllowed(to: appName) },
                                                                   compile: Self.compile),
                  !Self.showsPermissionError(errorInfo, controller, pastingInto: appName) else { return }
            controller?.showPasteError(failure, appName: appName)
        }
    }

    private func placeInIllustrator(_ files: [String]) {
        let controller = controller, script = AutoPasteScript.illustrator(files, ungroup: ungroupFlag)
        Self.appleScriptQueue.async {
            guard let errorInfo = Self.compile(script)(), !Self.showsPermissionError(errorInfo, controller) else { return }
            controller?.showIllustratorPlacementError(errorInfo[NSAppleScript.errorMessage] as? String ?? "")
        }
    }

    /// Reads the directives at the beginning of the source (issue #99) and chooses the compiler and the DVI driver
    /// that they name, unless the command line named them. The lines for the output are added to messages; false
    /// when the compiler that a directive names cannot be run (the error has been shown). A DVI driver that cannot be
    /// run is an error only when a DVI file needs it.
    private func followDirectives(messages: inout [String]) -> Bool {
        let texFilePath = workingDirectory.appendingPathComponent(tempFileBaseName) + ".tex"
        // The source that the app made is read before it is written: its directives choose its encoding.
        let directives = generatedSource.map { CompileDirectives.parse(Data($0.replacingYenWithBackslash().utf8)) }
            ?? CompileDirectives.read(fileAtPath: texFilePath)
        // A line is told only for a role that the command line did not name (its lines are not read).
        for ignored in directives.ignored where (ignored.kind == .compiler ? latexSource : dviDriverSource) != .option {
            let role = ignored.kind == .compiler ? "a LaTeX compiler" : "a DVI driver"
            messages.append("TeX2img: The line \"\(ignored.line)\" was ignored: \(ignored.name) cannot be used as \(role) by a directive.")
        }
        let excludedFolders = excludedFoldersForDirectives
        var latexFrom = latexSource
        var dviDriverFrom = dviDriverSource
        var dviDriverNote = ""

        // The lines of the compiler and the parameter lines count unless the command line named the compiler: their
        // arguments other than -shell-escape are told before the compiler is looked for (and may not be found).
        if latexSource != .option {
            for ignored in directives.ignoredArguments {
                let arguments = ignored.arguments.map { "\"\($0)\"" }.joined(separator: ", ")
                messages.append("TeX2img: Ignored on the line \"\(ignored.line)\": \(arguments) (a directive gives only -shell-escape).")
            }
        }

        if let name = directives.compiler, latexSource != .option {
            switch DirectedProgramResolver.resolve(name: name, settingProgram: latexPath.programPath, excludedFolders: excludedFolders) {
            case .found(let path):
                directedLatexPath = path
                engineName = name
                latexFrom = .directive
                let usesKanji = CompileDirectives.kanjiEngineNames.contains(name)
                addsKanjiOption = usesKanji && encoding != PTEX_ENCODING_NONE
                // Other engines read UTF-8: the app writes its source in UTF-8, and what they write of it is UTF-8.
                // A source file is kept as it is, and what is written of it is read as Settings say.
                if !usesKanji && generatedSource != nil {
                    sourceEncoding = PTEX_ENCODING_UTF8
                    directOutputKanji = PTEX_ENCODING_UTF8
                }
                messages.append("TeX2img: Compiling with \(name) (\(path)), as a directive in the source says.")
            case .notFound(let reasons):
                showMessages(messages)
                controller?.showDirectiveError(name: name, kind: .compiler, reasons: reasons)
                return false
            }
        }

        // -shell-escape, the only argument that a directive gives, goes with the compiler that runs (told when the
        // compilation begins: compileAndConvertWithCheck).
        if directives.shellEscape && latexSource != .option {
            shellEscapeByDirective = true
        }

        // A DVI driver is looked for when a DVI file needs it; one of the same name as that of the settings is run
        // without the arguments of the settings.
        if let name = directives.driver, dviDriverSource != .option {
            pendingDirectedDviDriver = name
            dviDriverFrom = .directive
            dviDriverNote = "; looked for when a DVI file needs it"
        }

        // With a directive that is followed, the DVI driver is looked for when a DVI file needs it.
        if directives.compiler != nil && latexSource != .option || directives.driver != nil && dviDriverSource != .option {
            dviDriverCheckDeferred = true
        }

        // The command-line tool tells the compiler and the DVI driver that run, and where it took them from.
        if let latexFrom, let dviDriverFrom {
            // In the order in which they are run: the arguments of the command, then those that TeX2img adds (tex2dvi).
            let added = (shellEscapeByDirective ? " -shell-escape" : "") + (addsKanjiOption ? " -kanji=" + encoding : "")
            let latexCommand: String
            if let directedLatexPath {
                latexCommand = directedLatexPath.quotingCommandPathIfNeeded() + added
            } else {
                latexCommand = latexPath.programPath.quotingCommandPathIfNeeded()
                    + (latexPath.argumentsString.isEmpty ? "" : " " + latexPath.argumentsString) + added
            }
            let dviDriverCommand = pendingDirectedDviDriver ?? dviDriverPath
            messages.insert("TeX2img: LaTeX compiler: \(latexCommand) (from \(latexFrom.description(for: .compiler)))", at: 0)
            messages.insert("TeX2img: DVI driver: \(dviDriverCommand) (from \(dviDriverFrom.description(for: .driver))\(dviDriverNote))", at: 1)
        }
        return true
    }

    /// The folders whose programs a directive never runs: the folder of the source (as given and as it really is), the
    /// folders of the sources that the app opened, the working folder and TeX2img's
    /// temporary folder.
    private var excludedFoldersForDirectives: [String] {
        [additionalInputPath ?? "", inputRealFolder ?? ""] + importedSourceFolders
            + [workingDirectory, fileManager.tex2imgTemporaryDirectory.path]
    }

    /// Shows the lines about the directives (also when the conversion stops before it begins).
    private func showMessages(_ messages: [String]) {
        guard !messages.isEmpty else { return }
        controller?.prepareOutputTextView()
        for message in messages {
            controller?.appendOutputAndScroll(message + "\n", quiet: quietFlag)
        }
        controller?.releaseOutputTextView()
    }

    private func compileAndConvertWithCheck() -> Bool {
        // The command-line tool's fixed default DVI driver is looked for only when a DVI file needs it.
        dviDriverCheckDeferred = dviDriverSource == .fixedDefault
        addsKanjiOption = encoding != PTEX_ENCODING_NONE && latexSource != .fixedDefault
        var messages = [String]()
        if !pdfInputMode && !psInputMode {
            guard followDirectives(messages: &messages) else {
                controller?.generationDidFinish(.failed)
                return false
            }
        }

        // The source that the app made, in the encoding that the compiler reads.
        if let generatedSource {
            let texFilePath = workingDirectory.appendingPathComponent(tempFileBaseName) + ".tex"
            guard writeStringWithYenBackslashConverting(generatedSource, toFile: texFilePath, kanji: sourceEncoding) else {
                showMessages(messages)
                controller?.showFileGenerationError(texFilePath)
                controller?.generationDidFinish(.failed)
                return false
            }
        }

        guard controller?.latexExists(atPath: directedLatexPath ?? latexPath.programPath,
                                      dviDriverPath: dviDriverCheckDeferred ? nil : dviDriverPath.programPath,
                                      gsPath: gsPath.programPath) == true else {
            showMessages(messages)
            controller?.generationDidFinish(.failed)
            return false
        }
        // A DVI driver checked now is kept as it was found.
        if !dviDriverCheckDeferred {
            dviDriverPath = controller?.resolvedCommand(dviDriverPath) ?? dviDriverPath
        }

        let extension_ = outputFilePath.pathExtension.lowercased()


        if !targetExtensions.contains(extension_) {
            showMessages(messages)
            controller?.showExtensionError()
            controller?.generationDidFinish(.failed)
            return false
        }

        controller?.prepareOutputTextView()
        if showOutputWindowFlag {
            controller?.showOutputWindow()
        }
        controller?.showMainWindow()
        // Told only now that nothing stops the compilation before it begins.
        if shellEscapeByDirective {
            messages.append("TeX2img: Compiling with -shell-escape, as a directive in the source says.")
        }
        for message in messages {
            controller?.appendOutputAndScroll(message + "\n", quiet: quietFlag)
        }

        let status = compileAndConvert()
        controller?.releaseOutputTextView()

        if !status {
            controller?.generationDidFinish(.failed)
            return false
        }

        var generatedFiles = [String]()
        let skippedIndexes = emptyPageFlags.indexesOfTrueValue()
        let generatedPageCount = pageCount - skippedIndexes.count
        if mergeableExtensions.contains(extension_) && mergeOutputsFlag && generatedPageCount > 0 {
            generatedFiles.append(outputFilePath)
        } else {
            for i in stride(from: 1, through: pageCount, by: 1) {
                if i <= emptyPageFlags.count && !emptyPageFlags[i - 1] {
                    generatedFiles.append(outputFilePath.pathStringByAppendingPageNumber(UInt(i)))
                }
            }
        }

        if status && previewFlag {
            let previewApp: String
            if extension_ == "gif" && mergeOutputsFlag && generatedPageCount > 1 {
                previewApp = fileManager.fileExists(atPath: "/System/Applications/Safari.app") ? "/System/Applications/Safari.app" : "/Applications/Safari.app"
            } else if extension_ == "svgz" {
                previewApp = SVG_PREVIEWER
            } else if extension_ == "svg" {
                if fileManager.fileExists(atPath: SVG_PREVIEWER) {
                    previewApp = SVG_PREVIEWER
                } else if fileManager.fileExists(atPath: "/System/Applications/Safari.app") {
                    previewApp = "/System/Applications/Safari.app"
                } else {
                    previewApp = "/Applications/Safari.app"
                }
            } else {
                previewApp = fileManager.fileExists(atPath: "/System/Applications/Preview.app") ? "/System/Applications/Preview.app" : "/Applications/Preview.app"
            }

            var pathsForPreview = generatedFiles
            if #available(macOS 13, *), extension_ == "eps" {
                // Preview does not open EPS: each is converted to a PDF with its name, in a new folder of its own in
                // the temporary folder. The name alone could be a file there (the input, for one), which epstopdf
                // replaces. A PDF that is not made is not previewed (an older one could be opened).
                let previewDirectory = fileManager.tex2imgTemporaryDirectory.path.appendingPathComponent(tempFileBaseName + "-preview")
                if (try? fileManager.createDirectory(atPath: previewDirectory, withIntermediateDirectories: false)) == nil {
                    controller?.showCannotCreateDirectoryError(previewDirectory)
                    pathsForPreview = []
                } else {
                    pathsForPreview = generatedFiles.compactMap { path in
                        let pdfPathForPreview = previewDirectory.appendingPathComponent(path.lastPathComponent.deletingPathExtension + ".pdf")
                        guard epstopdf(path, outputFileName: pdfPathForPreview) else {
                            controller?.showFileGenerationError(pdfPathForPreview)
                            return nil
                        }
                        return pdfPathForPreview
                    }
                }
            }

            if !pathsForPreview.isEmpty {
                controller?.previewFiles(pathsForPreview, withApplication: previewApp)
            }
        }

        if status && copyToClipboard && autoPasteFlag && autoPasteDestination != 0 && !generatedFiles.isEmpty {
            let appNames = ["Microsoft Word", "Microsoft PowerPoint", "Pages", "Numbers", "Keynote"]
            if appNames.indices.contains(autoPasteDestination - 1) {
                paste(into: appNames[autoPasteDestination - 1])
            }
        }

        if status && embedInIllustratorFlag && !generatedFiles.isEmpty {
            placeInIllustrator(generatedFiles)
        }

        if status {
            controller?.printResult(generatedFiles, quiet: quietFlag)
        }

        let skippedPages = emptyPageFlags.enumerated().compactMap { $0.element ? $0.offset + 1 : nil }
        if !skippedPages.isEmpty {
            controller?.showPageSkippedWarning(skippedPages)
        }

        let whitePages = whitePageFlags.enumerated().compactMap { $0.element ? $0.offset + 1 : nil }
        if status && !whitePages.isEmpty {
            controller?.showWhitePageWarning(whitePages)
        }

        if ignoreErrorsFlag && errorsIgnored {
            controller?.showErrorsIgnoredWarning()
        }

        deleteTemporaryFiles()

        let exitStatus: ExitStatus = status ? .succeeded : .failed
        controller?.generationDidFinish(exitStatus)
        return status
    }

    func deleteTemporaryFiles() {
        guard deleteTmpFileFlag else { return }

        let outputFileName = intermediateOutputFileName
        let basePath = workingDirectory.appendingPathComponent(tempFileBaseName)
        let extension_ = outputFilePath.pathExtension.lowercased()

        let tempFiles = [
            "\(basePath).tex", "\(basePath).dvi", "\(basePath).log", "\(basePath).aux", "\(basePath).ps",
            "\(basePath).pdf", "\(basePath)-crop.pdf", "\(basePath)-image.pdf", "\(basePath)-outline.pdf",
            "\(basePath).eps", "\(basePath)-trim.pdf", "\(basePath)-pdftops.pdf", "\(basePath)-pdftops.eps",
            "\(basePath)-pdfcrop-00.pdf", "\(basePath)-pdfcrop-01.pdf", "\(basePath)-out.\(extension_)",
            "\(basePath)-scale.pdf"
        ]

        for path in tempFiles {
            try? fileManager.removeItem(atPath: path)
        }

        if extension_ == "svgz" {
            try? fileManager.removeItem(atPath: "\(basePath)-out.svg")
            try? fileManager.removeItem(atPath: "\(basePath)-merge.svg")
        }

        for i in stride(from: 1, through: pageCount, by: 1) {
            // The pages under temporary names; the output files are elsewhere or have other names.
            try? fileManager.removeItem(atPath: workingDirectory.appendingPathComponent(outputFileName.pathStringByAppendingPageNumber(UInt(i))))

            let pageTempFiles = [
                String(format: "%@-crop-%ld.pdf", basePath, i),
                String(format: "%@-%ld.eps", basePath, i),
                String(format: "%@-%ld-outline.pdf", basePath, i),
                String(format: "%@-%ld-crop.pdf", basePath, i),
                String(format: "%@-%ld-trim.pdf", basePath, i),
                String(format: "%@-%ld-pdftops.eps", basePath, i),
                String(format: "%@-%ld-pdftops.pdf", basePath, i)
            ]
            for path in pageTempFiles {
                try? fileManager.removeItem(atPath: path)
            }
        }

        let auxFiles = ["bbl", "bcf", "blg", "fls", "idx", "ind", "ilg", "out", "toc", "synctex", "synctex.gz"]
        for ext in auxFiles {
            try? fileManager.removeItem(atPath: "\(basePath).\(ext)")
        }
        try? fileManager.removeItem(atPath: "\(basePath)-blx.bib")
        try? fileManager.removeItem(atPath: "\(basePath).run.xml")
        try? fileManager.removeItem(atPath: "\(basePath).synctex.gz(busy)")
    }

    @discardableResult
    func compileAndConvert(withSource texSourceStr: String) -> Bool {
        // Written once the directives have chosen the compiler, in the encoding that it reads.
        generatedSource = texSourceStr
        return compileAndConvertWithCheck()
    }

    @discardableResult
    func compileAndConvert(withBody texBodyStr: String) -> Bool {
        autoreleasepool {
            let texSourceStr = String(format: "%@\n\\begin{document}\n%@\n\\end{document}", preambleStr, texBodyStr)
            return compileAndConvert(withSource: texSourceStr)
        }
    }

    /// Whether a file begins as a PDF does ("%PDF-" in its first 1024 bytes). CoreGraphics in the Intel build,
    /// under Rosetta, can crash on a file that is not a PDF.
    private static func looksLikePDF(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        return handle.readData(ofLength: 1024).range(of: Data("%PDF-".utf8)) != nil
    }

    @discardableResult
    func compileAndConvert(withInputPath sourcePath: String) -> Bool {
        autoreleasepool {
            additionalInputPath = Utility.getFullPath(sourcePath)?.deletingLastPathComponent
            inputRealFolder = DirectedProgramResolver.realPath(sourcePath)?.deletingLastPathComponent
            if workingDirectoryType == Int(WorkingDirectoryFile) {
                workingDirectory = additionalInputPath ?? workingDirectory
            }

            if fileManager.isDirectory(atPath: sourcePath) {
                controller?.showFileFormatError(sourcePath)
                controller?.generationDidFinish(.failed)
                return false
            }

            // Absolute: the conversion changes the current folder.
            inputFilePath = Utility.getFullPath(sourcePath)
            if Utility.outputReplacesInput(output: outputFilePath, input: sourcePath) {
                controller?.showSameInputOutputError(outputFilePath)
                controller?.generationDidFinish(.failed)
                return false
            }

            let ext = sourcePath.pathExtension.lowercased()
            // The contents are copied, not a symbolic link: a relative link would point into the working folder.
            let readPath = URL(fileURLWithPath: sourcePath).resolvingSymlinksInPath().path
            pdfInputMode = ext == "pdf"
            psInputMode = ext == "ps" || ext == "eps"
            let basePath = workingDirectory.appendingPathComponent(tempFileBaseName)

            if pdfInputMode {
                guard Self.looksLikePDF(sourcePath), let document = PDFDocument(filePath: sourcePath), !document.isLocked,
                      document.pageCount > 0 else {
                    controller?.showFileFormatError(sourcePath)
                    controller?.generationDidFinish(.failed)
                    return false
                }

                let tempPdfFilePath = basePath.appendingPathExtension("pdf") ?? "\(basePath).pdf"
                guard (try? fileManager.copyItem(atPath: readPath, toPath: tempPdfFilePath)) != nil else {
                    controller?.showFileGenerationError(tempPdfFilePath)
                    controller?.generationDidFinish(.failed)
                    return false
                }
            } else if psInputMode {
                let tempPsFilePath = basePath.appendingPathExtension("ps") ?? "\(basePath).ps"
                guard (try? fileManager.copyItem(atPath: readPath, toPath: tempPsFilePath)) != nil else {
                    controller?.showFileGenerationError(tempPsFilePath)
                    controller?.generationDidFinish(.failed)
                    return false
                }
            } else {
                let tempTeXFilePath = basePath.appendingPathExtension("tex") ?? "\(basePath).tex"
                guard (try? fileManager.copyItem(atPath: readPath, toPath: tempTeXFilePath)) != nil else {
                    controller?.showFileGenerationError(tempTeXFilePath)
                    controller?.generationDidFinish(.failed)
                    return false
                }
            }

            return compileAndConvertWithCheck()
        }
    }
}
