import AppKit
import ArgumentParser
import Foundation
import Quartz

let tex2imgVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"

private let defaultMaximalNumberOfCompilation = 3
private let enabledStatus = "enabled"
private let disabledStatus = "disabled"
private let inputExtensions = ["tex", "pdf", "ps", "eps"]
private let defaultLatex = "pdflatex"
private let defaultDviDriver = "dvipdfmx"

private enum Tex2imgCLIError: Error {
    case usage
    case failed
}

@main
struct Tex2imgCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "tex2img",
        abstract: "Convert TeX/PDF/PS/EPS files to image formats.",
        helpNames: []
    )

    // MARK: - Conversion Settings

    @Option(name: [.customLong("latex"), .customLong("compiler")], help: "LaTeX compiler (default: pdflatex, or $TEX2IMG_LATEX)")
    var latex: String?

    @Option(name: .customLong("kanji"), help: "Japanese encoding (no|utf8|sjis|jis|euc)")
    var kanji: String?

    @Flag(name: .customLong("guess-compile"))
    var guessCompile = false

    @Flag(name: .customLong("no-guess-compile"))
    var noGuessCompile = false

    @Option(name: .customLong("num"), help: "Maximal number of compilation")
    var num: Int?

    @Option(name: [.customLong("dvidriver"), .customLong("dviware"), .customLong("dvipdfmx")], help: "DVI driver (default: dvipdfmx, or $TEX2IMG_DVIDRIVER)")
    var dviDriver: String?

    @Option(name: .customLong("gs"), help: "Ghostscript (default: gs)")
    var gs = "gs"

    @Flag(name: .customLong("ignore-errors"))
    var ignoreErrors = false

    @Flag(name: .customLong("no-ignore-errors"))
    var noIgnoreErrors = false

    @Flag(name: .customLong("utf-export"))
    var utfExport = false

    @Flag(name: .customLong("no-utf-export"))
    var noUtfExport = false

    @Flag(name: .customLong("quick"))
    var quick = false

    @Flag(name: .customLong("no-quick"))
    var noQuick = false

    @Option(name: .customLong("workingdir"), help: "Working directory (tmp|file|current)")
    var workingDir: String?

    // MARK: - Image Settings

    @Option(name: .customLong("resolution"), help: "Resolution level: 5 is the actual size, RESOLUTION / 5 is the scale (default: 5, or $TEX2IMG_RESOLUTION)")
    var resolution: Float?

    @Option(name: .customLong("dpi"), help: "DPI for bitmap images (default: 72)")
    var dpi: Int = 72

    @Option(name: .customLong("margins"), help: "Margins (1, 2, or 4 values)")
    var margins: String?

    @Option(name: .customLong("left-margin"), help: "Left margin (default: 0)")
    var leftMarginOption: Int?

    @Option(name: .customLong("right-margin"), help: "Right margin (default: 0)")
    var rightMarginOption: Int?

    @Option(name: .customLong("top-margin"), help: "Top margin (default: 0)")
    var topMarginOption: Int?

    @Option(name: .customLong("bottom-margin"), help: "Bottom margin (default: 0)")
    var bottomMarginOption: Int?

    @Option(name: .customLong("unit"), help: "Margin unit (px|bp)")
    var unit: String?

    @Flag(name: .customLong("keep-page-size"))
    var keepPageSize = false

    @Flag(name: .customLong("no-keep-page-size"))
    var noKeepPageSize = false

    @Option(name: .customLong("pagebox"), help: "Page box type (media|crop|bleed|trim|art)")
    var pagebox: String?

    @Flag(name: .customLong("transparent"))
    var transparent = false

    @Flag(name: .customLong("no-transparent"))
    var noTransparent = false

    @Option(name: .customLong("background-color"), help: "Background color")
    var backgroundColor: String?

    // MARK: - Format-specific Settings

    @Flag(name: .customLong("with-text"))
    var withText = false

    @Flag(name: .customLong("no-with-text"))
    var noWithText = false

    @Flag(name: .customLong("plain-text"))
    var plainText = false

    @Flag(name: .customLong("no-plain-text"))
    var noPlainText = false

    @Flag(name: .customLong("merge-output-files"))
    var mergeOutputFiles = false

    @Flag(name: .customLong("no-merge-output-files"))
    var noMergeOutputFiles = false

    @Option(name: .customLong("animation-delay"), help: "Animation delay in seconds")
    var animationDelay: Float?

    @Option(name: .customLong("animation-loop"), help: "Animation loop count (0 = infinity)")
    var animationLoop: Int?

    @Flag(name: .customLong("delete-display-size"))
    var deleteDisplaySize = false

    @Flag(name: .customLong("no-delete-display-size"))
    var noDeleteDisplaySize = false

    // MARK: - Behavior

    @Flag(name: .customLong("preview"))
    var preview = false

    @Flag(name: .customLong("no-preview"))
    var noPreview = false

    @Flag(name: .customLong("delete-tmpfiles"))
    var deleteTmpfiles = false

    @Flag(name: .customLong("no-delete-tmpfiles"))
    var noDeleteTmpfiles = false

    @Flag(name: .customLong("embed-source"))
    var embedSource = false

    @Flag(name: .customLong("no-embed-source"))
    var noEmbedSource = false

    @Flag(name: .customLong("copy-to-clipboard"))
    var copyToClipboard = false

    @Flag(name: .customLong("no-copy-to-clipboard"))
    var noCopyToClipboard = false

    // MARK: - Other

    @Flag(name: .customLong("quiet"))
    var quiet = false

    @Flag(name: .customLong("no-quiet"))
    var noQuiet = false

    @Flag(name: .customLong("version"))
    var showVersion = false

    @Flag(name: .customLong("help"))
    var showHelp = false

    @Argument(help: "Input file path")
    var inputFile: String?

    @Argument(help: "Output file path")
    var outputFile: String?

    /// The arguments as parsed: after the expansion of abbreviated options (see `getoptStyleArguments`).
    nonisolated(unsafe) fileprivate static var parsedArguments = CommandLine.arguments

    /// Parses the arguments as getopt_long did in TeX2img 2.x: an option may be abbreviated to a unique prefix,
    /// an option that takes a value takes the next argument even when it starts with "-", and an error in the
    /// arguments prints the usage and ends with status 1.
    static func main() {
        let arguments = getoptStyleArguments(Array(CommandLine.arguments.dropFirst()))
        parsedArguments = [CommandLine.arguments.first ?? "tex2img"] + arguments
        var command: Tex2imgCommand
        do {
            command = try parse(arguments)
        } catch {
            UtilityC.printStdErr("tex2img: \(message(for: error))\n")
            printUsage()
            Foundation.exit(1)
        }
        do {
            try command.run()
        } catch {
            exit(withError: error)
        }
    }

    /// The long options and whether each takes a value, read from the help that ArgumentParser makes.
    private static func longOptions() -> [String: Bool] {
        let help = helpMessage(columns: 10_000)
        var options = [String: Bool]()
        let pattern = try! NSRegularExpression(pattern: #"--([A-Za-z0-9][A-Za-z0-9-]*)( <[^>]+>)?"#)
        for match in pattern.matches(in: help, range: NSRange(help.startIndex..., in: help)) {
            guard let name = Range(match.range(at: 1), in: help).map({ String(help[$0]) }) else { continue }
            options[name] = (options[name] ?? false) || match.range(at: 2).location != NSNotFound
        }
        return options
    }

    static func getoptStyleArguments(_ arguments: [String]) -> [String] {
        let options = longOptions()
        var result = [String]()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if argument == "--" {
                result += arguments[(index - 1)...]
                break
            }
            guard argument.hasPrefix("--"), argument.count > 2 else {
                result.append(argument)
                continue
            }
            let body = argument.dropFirst(2)
            let name = String(body.prefix { $0 != "=" })
            let value = body.firstIndex(of: "=").map { String(body[body.index(after: $0)...]) }
            let candidates = options[name] != nil ? [name] : options.keys.filter { $0.hasPrefix(name) }
            guard candidates.count == 1, let fullName = candidates.first, let takesValue = options[fullName] else {
                result.append(argument) // unknown or ambiguous: ArgumentParser reports it
                continue
            }
            if let value {
                result.append("--\(fullName)=\(value)")
            } else if takesValue && index < arguments.count {
                result.append("--\(fullName)=\(arguments[index])")
                index += 1
            } else {
                result.append("--\(fullName)")
            }
        }
        return result
    }

    mutating func run() throws {
        if showVersion {
            printVersion()
            throw ExitCode.success
        }

        // The help the user asked for ends successfully, as --version does; only a usage error ends with status 1.
        if showHelp {
            printUsage()
            throw ExitCode.success
        }

        guard let inputFile, let outputFile else {
            printUsage()
            throw ExitCode(1)
        }

        do {
            let exitCode = try execute(inputFile: inputFile, outputFile: outputFile)
            throw ExitCode(exitCode)
        } catch let error as Tex2imgCLIError {
            switch error {
            case .usage:
                printUsage()
                throw ExitCode(1)
            case .failed:
                throw ExitCode.failure
            }
        }
    }

    private mutating func execute(inputFile: String, outputFile: String) throws -> Int32 {
        _ = NSApplication.shared

        let quietFlag = resolveFlag(positive: "quiet", negative: "no-quiet",
                                    positiveSet: quiet, negativeSet: noQuiet, defaultValue: false)

        if !quietFlag {
            printVersion()
        }

        // A resolution level that cannot be used is told before anything else is checked.
        let resolutionLevel = try Self.resolutionLevel(option: resolution)

        guard FileManager.default.fileExists(atPath: inputFile) else {
            UtilityC.printStdErr("tex2img : No such file or directory - \(inputFile)\n")
            throw Tex2imgCLIError.failed
        }

        let inputExtension = inputFile.pathExtension
        guard inputExtensions.contains(inputExtension) else {
            UtilityC.printStdErr("tex2img : Invalid input file type - \(inputFile)\n")
            throw Tex2imgCLIError.failed
        }

        // Options apply in the order they are given, as with getopt in TeX2img 2.x: --margins sets the margins
        // given before it, and a margin given after it wins.
        var leftMargin = 0
        var rightMargin = 0
        var topMargin = 0
        var bottomMargin = 0
        let marginsIndex = lastArgumentIndex("margins")
        if let margins {
            try applyMargins(margins, left: &leftMargin, right: &rightMargin, top: &topMargin, bottom: &bottomMargin)
        }
        if let leftMarginOption, lastArgumentIndex("left-margin") > marginsIndex { leftMargin = leftMarginOption }
        if let rightMarginOption, lastArgumentIndex("right-margin") > marginsIndex { rightMargin = rightMarginOption }
        if let topMarginOption, lastArgumentIndex("top-margin") > marginsIndex { topMargin = topMarginOption }
        if let bottomMarginOption, lastArgumentIndex("bottom-margin") > marginsIndex { bottomMargin = bottomMarginOption }

        guard leftMargin >= 0, rightMargin >= 0, topMargin >= 0, bottomMargin >= 0 else {
            UtilityC.printStdErr("tex2img : Margins must not be negative.\n")
            throw Tex2imgCLIError.failed
        }

        let encoding = try resolveKanjiEncoding()
        let unitTag = try resolveUnitTag()
        let pageBoxType = try resolvePageBoxType()
        let workingDirectoryType = try resolveWorkingDirectoryType()

        var numberOfCompilation = num
        let guessFlag = resolveFlag(positive: "guess-compile", negative: "no-guess-compile",
                                    positiveSet: guessCompile, negativeSet: noGuessCompile, defaultValue: true)
        if numberOfCompilation == nil {
            numberOfCompilation = guessFlag ? defaultMaximalNumberOfCompilation : 1
        }

        var transparentFlag = resolveFlag(positive: "transparent", negative: "no-transparent",
                                          positiveSet: transparent, negativeSet: noTransparent, defaultValue: true)
        var fillColor = NSColor.white

        if let backgroundColor {
            fillColor = try parseBackgroundColor(backgroundColor)
            // --background-color turns transparency off, unless --transparent comes after it.
            if lastArgumentIndex("background-color") > max(lastArgumentIndex("transparent"), lastArgumentIndex("no-transparent")) {
                transparentFlag = false
            }
        }

        let delay = animationDelay ?? 1
        if delay < 0 {
            print("error: --animation-delay is invalid.")
            throw Tex2imgCLIError.failed
        }

        let loopCount = animationLoop ?? 0
        if loopCount < 0 {
            print("error: --animation-loop is invalid.")
            throw Tex2imgCLIError.failed
        }

        let controller = ControllerC()
        ControllerC.stopRunningCommandOnSignals()
        // --latex > a directive in the source > $TEX2IMG_LATEX > pdflatex, and likewise for the DVI driver (the
        // directives are read by the converter).
        let (latex, latexSource) = Self.command(option: latex, environmentVariable: CommandSource.latexEnvironmentVariable,
                                                defaultValue: defaultLatex)
        let (dviDriver, dviDriverSource) = Self.command(option: dviDriver, environmentVariable: CommandSource.dviDriverEnvironmentVariable,
                                                        defaultValue: defaultDviDriver)
        // A compiler named with an option must exist. One from the environment or the default may be replaced by a
        // directive, and a DVI driver may not be needed: the converter looks for it when it is to be run.
        let latexPath = UtilityC.getPath(latex.programPath)
        if latexPath == nil && latexSource == .option {
            controller.showNotFoundError(latex.programName)
            UtilityC.suggestLatexOption()
            throw Tex2imgCLIError.failed
        }
        guard let gsPath = UtilityC.getPath(gs.programPath) else {
            controller.showNotFoundError(gs.programName)
            throw Tex2imgCLIError.failed
        }
        guard let epstopdfPath = UtilityC.getPath("epstopdf") else {
            controller.showNotFoundError("epstopdf")
            throw Tex2imgCLIError.failed
        }

        let mudrawPath = UtilityC.mudrawPath() ?? "mudraw"
        let pdftopsPath = UtilityC.getPath("xpdf-pdftops") ?? UtilityC.getPath("pdftops") ?? "pdftops"
        controller.mudrawPath = mudrawPath

        guard let outputFilePath = Utility.getFullPath(outputFile) else { throw Tex2imgCLIError.failed }

        var profile: Profile = [:]
        // The path found is written as one word of the command (it may have a space); a program not found is kept
        // as it was given.
        profile[LatexPathKey] = latexPath.map { $0.quotingCommandPathIfNeeded().appendingStringSeparatedBySpace(latex.argumentsString) } ?? latex
        // The DVI driver is kept as it was given: it is looked for when it is checked or a DVI file needs it.
        profile[DviDriverPathKey] = dviDriver
        profile[LatexSourceKey] = latexSource.rawValue
        profile[DviDriverSourceKey] = dviDriverSource.rawValue
        profile[GsPathKey] = gsPath.quotingCommandPathIfNeeded().appendingStringSeparatedBySpace(gs.argumentsString)
        profile[EpstopdfPathKey] = epstopdfPath
        profile[MudrawPathKey] = mudrawPath
        profile[PdftopsPathKey] = pdftopsPath
        profile[OutputFileKey] = outputFilePath
        profile[EncodingKey] = encoding
        profile[NumberOfCompilationKey] = numberOfCompilation ?? 1
        profile[ResolutionKey] = resolutionLevel
        profile[DPIKey] = dpi
        profile[LeftMarginKey] = leftMargin
        profile[RightMarginKey] = rightMargin
        profile[TopMarginKey] = topMargin
        profile[BottomMarginKey] = bottomMargin

        let textPdfFlag = resolveFlag(positive: "with-text", negative: "no-with-text",
                                      positiveSet: withText, negativeSet: noWithText, defaultValue: false)
        profile[GetOutlineKey] = !textPdfFlag
        profile[TransparentKey] = transparentFlag
        profile[FillColorKey] = fillColor.serializedString

        let deleteDisplaySizeFlag = resolveFlag(positive: "delete-display-size", negative: "no-delete-display-size",
                                                positiveSet: deleteDisplaySize, negativeSet: noDeleteDisplaySize, defaultValue: false)
        profile[DeleteDisplaySizeKey] = deleteDisplaySizeFlag
        profile[ShowOutputWindowKey] = false

        let previewFlag = resolveFlag(positive: "preview", negative: "no-preview",
                                      positiveSet: preview, negativeSet: noPreview, defaultValue: false)
        profile[PreviewKey] = previewFlag

        let deleteTmpFileFlag = resolveFlag(positive: "delete-tmpfiles", negative: "no-delete-tmpfiles",
                                            positiveSet: deleteTmpfiles, negativeSet: noDeleteTmpfiles, defaultValue: true)
        profile[DeleteTmpFileKey] = deleteTmpFileFlag
        profile[AutoPasteKey] = false
        profile[AutoPasteDestinationKey] = 0
        profile[EmbedInIllustratorKey] = false
        profile[UngroupKey] = false

        let ignoreErrorFlag = resolveFlag(positive: "ignore-errors", negative: "no-ignore-errors",
                                          positiveSet: ignoreErrors, negativeSet: noIgnoreErrors, defaultValue: false)
        profile[IgnoreErrorKey] = ignoreErrorFlag

        let utfExportFlag = resolveFlag(positive: "utf-export", negative: "no-utf-export",
                                        positiveSet: utfExport, negativeSet: noUtfExport, defaultValue: false)
        profile[UtfExportKey] = utfExportFlag
        profile[QuietKey] = quietFlag
        profile[GuessCompilationKey] = guessFlag
        profile[ControllerKey] = controller
        controller.outputEncoding = ConsoleOutputDecoder.encoding(forKanji: profile.stringForKey(EncodingKey))
        profile[UnitKey] = unitTag

        let quickFlag = resolveFlag(positive: "quick", negative: "no-quick",
                                    positiveSet: quick, negativeSet: noQuick, defaultValue: false)
        profile[PriorityKey] = quickFlag ? Int(SPEED_PRIORITY_TAG) : Int(QUALITY_PRIORITY_TAG)

        let copyToClipboardFlag = resolveFlag(positive: "copy-to-clipboard", negative: "no-copy-to-clipboard",
                                              positiveSet: copyToClipboard, negativeSet: noCopyToClipboard, defaultValue: false)
        profile[CopyToClipboardKey] = copyToClipboardFlag

        let embedSourceFlag = resolveFlag(positive: "embed-source", negative: "no-embed-source",
                                          positiveSet: embedSource, negativeSet: noEmbedSource, defaultValue: true)
        profile[EmbedSourceKey] = embedSourceFlag

        let mergeFlag = resolveFlag(positive: "merge-output-files", negative: "no-merge-output-files",
                                    positiveSet: mergeOutputFiles, negativeSet: noMergeOutputFiles, defaultValue: false)
        profile[MergeOutputsKey] = mergeFlag

        let keepPageSizeFlag = resolveFlag(positive: "keep-page-size", negative: "no-keep-page-size",
                                           positiveSet: keepPageSize, negativeSet: noKeepPageSize, defaultValue: false)
        profile[KeepPageSizeKey] = keepPageSizeFlag

        let plainTextFlag = resolveFlag(positive: "plain-text", negative: "no-plain-text",
                                        positiveSet: plainText, negativeSet: noPlainText, defaultValue: false)
        profile[PlainTextKey] = plainTextFlag
        profile[PageBoxKey] = Int(pageBoxType.rawValue) // the profile holds numbers: a CGPDFBox is read as 0
        profile[LoopCountKey] = loopCount
        profile[DelayKey] = delay
        profile[WorkingDirectoryTypeKey] = workingDirectoryType
        profile[WorkingDirectoryPathKey] = workingDirectoryType == Int(WorkingDirectoryCurrent)
            ? FileManager.default.currentDirectoryPath
            : ""

        if !quietFlag {
            printCurrentStatus(inputFilePath: inputFile, profile: profile)
        }

        let converter = Converter(profile: profile)
        // Converter holds the controller weakly; it must live until the conversion has finished.
        let success = withExtendedLifetime(controller) { converter.compileAndConvert(withInputPath: inputFile) }
        return success ? Int32(ExitStatus.succeeded.rawValue) : Int32(ExitStatus.failed.rawValue)
    }

    static let resolutionEnvironmentVariable = "TEX2IMG_RESOLUTION"
    static let defaultResolutionLevel: Float = 5

    /// The resolution level from --resolution, else from $TEX2IMG_RESOLUTION (an empty value counts as not set, as for
    /// the compiler), else 5, the actual size. A value of the variable that is not a number is an error, as it is for
    /// the option.
    static func resolutionLevel(option: Float?, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> Float {
        if let option {
            // 0, a negative level, inf or nan makes no image (with margins, it made an empty one and succeeded).
            guard option.isFinite, option > 0 else {
                UtilityC.printStdErr("tex2img: [Error] The resolution level must be a positive number, not \(option).\n")
                throw Tex2imgCLIError.failed
            }
            return option
        }
        guard let value = environment[resolutionEnvironmentVariable], !value.isEmpty else { return defaultResolutionLevel }
        guard let level = Float(value.trimmingCharacters(in: .whitespaces)), level.isFinite, level > 0 else {
            UtilityC.printStdErr("tex2img: [Error] $\(resolutionEnvironmentVariable) must be a positive number (the resolution level), not \"\(value)\".\n")
            throw Tex2imgCLIError.failed
        }
        return level
    }

    /// A command from its option, else from its environment variable (an empty value counts as not set), else the
    /// default.
    static func command(option: String?, environmentVariable: String, defaultValue: String,
                        environment: [String: String] = ProcessInfo.processInfo.environment) -> (String, CommandSource) {
        if let option { return (option, .option) }
        if let value = environment[environmentVariable], !value.isEmpty { return (value, .environment) }
        return (defaultValue, .fixedDefault)
    }

    private func resolveKanjiEncoding() throws -> String {
        guard let kanji else { return PTEX_ENCODING_NONE }

        if kanji == "no" {
            return PTEX_ENCODING_NONE
        }
        if kanji == PTEX_ENCODING_UTF8 || kanji == PTEX_ENCODING_SJIS
            || kanji == PTEX_ENCODING_JIS || kanji == PTEX_ENCODING_EUC {
            return kanji
        }

        print("error: --kanji is invalid. It must be no/utf8/sjis/jis/euc.")
        throw Tex2imgCLIError.failed
    }

    private func resolveUnitTag() throws -> Int {
        guard let unit else { return Int(PX_UNIT_TAG) }

        if unit == "px" {
            return Int(PX_UNIT_TAG)
        }
        if unit == "bp" {
            return Int(BP_UNIT_TAG)
        }

        print("error: --unit is invalid. It must be \"px\" or \"bp\".")
        throw Tex2imgCLIError.failed
    }

    private func resolvePageBoxType() throws -> CGPDFBox {
        guard let pagebox else { return CGPDFBox.cropBox }

        switch pagebox {
        case "media":
            return .mediaBox
        case "crop":
            return .cropBox
        case "bleed":
            return .bleedBox
        case "trim":
            return .trimBox
        case "art":
            return .artBox
        default:
            print("error: --pagebox is invalid. It must be media/crop/bleed/trim/art.")
            throw Tex2imgCLIError.failed
        }
    }

    private func resolveWorkingDirectoryType() throws -> Int {
        guard let workingDir else { return Int(WorkingDirectoryTmp) }

        switch workingDir {
        case "tmp":
            return Int(WorkingDirectoryTmp)
        case "file":
            return Int(WorkingDirectoryFile)
        case "current":
            return Int(WorkingDirectoryCurrent)
        default:
            print("error: --workingdir is invalid. It must be tmp/file/current.")
            throw Tex2imgCLIError.failed
        }
    }

    private func applyMargins(_ marginsString: String,
                              left: inout Int,
                              right: inout Int,
                              top: inout Int,
                              bottom: inout Int) throws {
        let values = marginsString
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }

        switch values.count {
        case 1:
            let value = try parseInteger(values[0])
            left = value
            right = value
            top = value
            bottom = value
        case 2:
            left = try parseInteger(values[0])
            right = left
            top = try parseInteger(values[1])
            bottom = top
        case 4:
            left = try parseInteger(values[0])
            top = try parseInteger(values[1])
            right = try parseInteger(values[2])
            bottom = try parseInteger(values[3])
        default:
            print("error: The number of \"--margins\" values must be 1, 2 or 4.")
            throw Tex2imgCLIError.failed
        }
    }

    private func parseBackgroundColor(_ colorString: String) throws -> NSColor {
        let values = colorString
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }

        switch values.count {
        case 1:
            let colorValue = values[0].lowercased()
            let hexPattern = #"^#?([0-9a-f]{6}|[0-9a-f]{3})$"#
            if let regex = try? NSRegularExpression(pattern: hexPattern),
               let match = regex.firstMatch(in: colorValue, range: NSRange(colorValue.startIndex..., in: colorValue)),
               let hexRange = Range(match.range(at: 1), in: colorValue) {
                let hex = String(colorValue[hexRange])
                // 正規表現で検証済みの3桁または6桁の16進数。
                var result = UInt32(hex, radix: 16) ?? 0

                let r: Int
                let g: Int
                let b: Int
                if hex.count == 6 {
                    r = Int(result >> 16)
                    result -= UInt32(r << 16)
                    g = Int(result >> 8)
                    b = Int(result - UInt32(g << 8))
                } else {
                    r = Int(result >> 8)
                    result -= UInt32(r << 8)
                    g = Int(result >> 4)
                    b = Int(result - UInt32(g << 4))
                    let expandedR = (r << 4) + r
                    let expandedG = (g << 4) + g
                    let expandedB = (b << 4) + b
                    return NSColor(deviceRed: CGFloat(expandedR) / 255,
                                   green: CGFloat(expandedG) / 255,
                                   blue: CGFloat(expandedB) / 255,
                                   alpha: 1.0)
                }
                return NSColor(deviceRed: CGFloat(r) / 255,
                               green: CGFloat(g) / 255,
                               blue: CGFloat(b) / 255,
                               alpha: 1.0)
            }

            guard let color = NSColor(cssName: colorValue) else {
                print("error: --background-color is invalid.")
                throw Tex2imgCLIError.failed
            }
            return color

        case 3:
            let rgb = values.joined()
            let regex = try? NSRegularExpression(pattern: #"^\d+$"#, options: .caseInsensitive)
            let range = NSRange(rgb.startIndex..., in: rgb)
            guard regex?.firstMatch(in: rgb, range: range) != nil else {
                print("error: --background-color is invalid.")
                throw Tex2imgCLIError.failed
            }

            let r = Int(values[0]) ?? -1
            let g = Int(values[1]) ?? -1
            let b = Int(values[2]) ?? -1
            guard r >= 0, g >= 0, b >= 0, r <= 255, g <= 255, b <= 255 else {
                print("error: --background-color is invalid. Each RGB value must be less than 256.")
                throw Tex2imgCLIError.failed
            }
            return NSColor(deviceRed: CGFloat(r) / 255,
                           green: CGFloat(g) / 255,
                           blue: CGFloat(b) / 255,
                           alpha: 1.0)

        default:
            print("error: The number of --background-color values must be 1 or 3.")
            throw Tex2imgCLIError.failed
        }
    }

    private func resolveFlag(positive: String,
                             negative: String,
                             positiveSet: Bool,
                             negativeSet: Bool,
                             defaultValue: Bool) -> Bool {
        if positiveSet && negativeSet {
            let args = Self.parsedArguments
            var lastPositive = -1
            var lastNegative = -1
            for (index, arg) in args.enumerated() {
                if arg == "--\(positive)" {
                    lastPositive = index
                }
                if arg == "--\(negative)" {
                    lastNegative = index
                }
            }
            return lastPositive > lastNegative
        }
        if positiveSet { return true }
        if negativeSet { return false }
        return defaultValue
    }

    /// The position of the last `--name` or `--name=value` on the command line, or -1.
    private func lastArgumentIndex(_ name: String) -> Int {
        let args = Self.parsedArguments
        // Arguments after "--" are not options.
        let end = args.firstIndex(of: "--") ?? args.count
        return args[..<end].lastIndex { $0 == "--\(name)" || $0.hasPrefix("--\(name)=") } ?? -1
    }
}

// MARK: - Integer Parsing

private func parseInteger(_ string: String) throws -> Int {
    guard !string.isEmpty else {
        UtilityC.printStdErr("error : Not a number.\n")
        throw Tex2imgCLIError.failed
    }

    var value = 0
    let scanner = Scanner(string: string)
    guard scanner.scanInt(&value), scanner.isAtEnd else {
        UtilityC.printStdErr("error : \(string) is not a number.\n")
        throw Tex2imgCLIError.failed
    }

    return value
}

// MARK: - Output

private func printVersion() {
    print("tex2img Ver.\(tex2imgVersion)")
}

private func printUsage() {
    printVersion()
    print("Usage: tex2img [options] InputFile OutputFile")
    print("")
    print("Arguments:")
    print("  InputFile  : path of a TeX source or PDF/PS/EPS file")
    print("  OutputFile : path of an output file")
    print("               (*extension: eps/pdf/svg/svgz/jpg/png/gif/tiff/bmp)")
    print("")
    print("Conversion Settings:")
    print("  --latex      COMPILER      : set the LaTeX compiler (default: pdflatex, or $TEX2IMG_LATEX if set)")
    print("   *synonym: --compiler")
    print("  --kanji      ENCODING      : set the Japanese encoding (no|utf8|sjis|jis|euc) (default: no)")
    print("                               (*passed to the compiler of --latex or $TEX2IMG_LATEX, as before;")
    print("                                 not passed to the default pdflatex; see \"Choosing the compiler\")")
    print("  --[no-]guess-compile       : disable/enable guessing the appropriate number of compilation (default: enabled)")
    print("  --num        NUMBER        : set the (maximal) number of compilation")
    print("  --dvidriver  DRIVER        : set the DVI driver    (default: dvipdfmx, or $TEX2IMG_DVIDRIVER if set)")
    print("   *synonym: --dviware, --dvipdfmx")
    print("  --gs         GS            : set ghostscript (default: gs)")
    print("  --[no-]ignore-errors       : disable/enable ignoring nonfatal errors (default: disabled)")
    print("  --[no-]utf-export          : disable/enable substitution of \\UTF / \\CID for non-JIS X 0208 characters (default: disabled)")
    print("  --[no-]quick               : disable/enable speed priority mode (default: disabled)")
    print("  --workingdir DIR           : set the working directory (tmp|file|current) (default: tmp)")
    print("   *DIR values:")
    print("      tmp            : A folder of TeX2img in the user temporary directory ($TMPDIR)")
    print("      file           : The same directory as the input file")
    print("      current        : Current directory")
    print("")
    print("Image Settings:")
    print("  --resolution RESOLUTION    : set the resolution level (default: 5, or $TEX2IMG_RESOLUTION if set)")
    print("                               5 is the actual size, 15 is 3 times as large: the scale is RESOLUTION / 5,")
    print("                               for vector images (EPS/PDF/SVG/SVGZ) too. The margins are scaled with the")
    print("                               image. TeX2img 3.x and earlier used 15 as the default, for bitmap images")
    print("                               only. For bitmap images with as many pixels as they made (vector images")
    print("                               are then 3 times as large too): export TEX2IMG_RESOLUTION=15")
    print("                               *EPS/PDF: in bp. SVG/SVGZ: width and height without a unit (CSS px,")
    print("                                so 1 in SVG is 0.75 bp, at any scale). Ghostscript 9.15 or later is")
    print("                                needed to scale vector images.")
    print("  --dpi        DPI           : set the DPI value for bitmap images (default: 72)")
    print("  --margins    \"VALUE\"       : set the margins (default: \"0 0 0 0\")")
    print("   *VALUE format:")
    print("      a single value : used for all margins")
    print("      two values     : left/right and top/bottom margins")
    print("      four values    : left, top, right, and bottom margin respectively")
    print("  --left-margin    MARGIN    : set the left margin   (default: 0)")
    print("  --top-margin     MARGIN    : set the top margin    (default: 0)")
    print("  --right-margin   MARGIN    : set the right margin  (default: 0)")
    print("  --bottom-margin  MARGIN    : set the bottom margin (default: 0)")
    print("  --unit UNIT                : set the unit of margins to \"px\" or \"bp\" (default: px)")
    print("                               (*bp is always used for EPS/PDF/SVG/SVGZ)")
    print("  --[no-]keep-page-size      : disable/enable keeping the original page size (default: disabled)")
    print("  --pagebox BOX              : select the page box type used as the page size (media|crop|bleed|trim|art) (default: crop)")
    print("  --[no-]transparent         : disable/enable transparent (if possible) (default: enabled)")
    print("  --background-color COLOR   : set the background color (default: white)")
    print("   *COLOR format examples:")
    print("      magenta     : CSS-style color name")
    print("      FF00FF      : CSS-style 6-digit HEX format")
    print("      F0F         : CSS-style 3-digit HEX format")
    print("      \"255 0 255\" : RGB integers (0..255)")
    print("")
    print("Image Settings (peculiar to image formats):")
    print("  --[no-]with-text           : disable/enable text-embedded PDF/SVG/SVGZ (default: disabled)")
    print("  --[no-]plain-text          : disable/enable outputting EPS as a plain text (default: disabled)")
    print("  --[no-]merge-output-files  : disable/enable merging products as a single file (PDF/TIFF) or an animation GIF/SVG/SVGZ (default: disabled)")
    print("  --animation-delay TIME     : set the delay time (sec) of an animated GIF/SVG/SVGZ (default: 1)")
    print("  --animation-loop  NUMBER   : set the number of times to repeat an animated GIF/SVG/SVGZ (default: 0 (infinity))")
    print("  --[no-]delete-display-size : disable/enable deleting width and height attributes of SVG/SVGZ (default: disabled)")
    print("")
    print("Behavior After Compiling:")
    print("  --[no-]preview             : disable/enable opening products (default: disabled)")
    print("  --[no-]delete-tmpfiles     : disable/enable deleting temporary files (default: enabled)")
    print("  --[no-]embed-source        : disable/enable embedding of the source in products (default: enabled)")
    print("  --[no-]copy-to-clipboard   : disable/enable copying products to the clipboard (default: disabled)")
    print("")
    print("Choosing the compiler:")
    print("  The LaTeX compiler and the DVI driver are chosen in this order (each one on its own):")
    print("    1. --latex (--compiler) / --dvidriver (--dviware, --dvipdfmx)")
    print("    2. a directive at the beginning of the source (TeX input only)")
    print("    3. the environment variable TEX2IMG_LATEX / TEX2IMG_DVIDRIVER (an empty value is ignored)")
    print("    4. the default: pdflatex / dvipdfmx")
    print("  The environment variables take what the options take, arguments included:")
    print("      export TEX2IMG_LATEX=uplatex")
    print("      export TEX2IMG_LATEX='uplatex -shell-escape'")
    print("      export TEX2IMG_DVIDRIVER='dvipdfmx -vv'")
    print("  TeX2img 3.x and earlier used platex as the default. To compile as they did:")
    print("      export TEX2IMG_LATEX=platex")
    print("    This applies to a source without a directive; to win over a directive, use --latex platex.")
    print("  Directives: the lines that begin with \"%\" at the top of the source are read, up to an empty line or")
    print("  another line:")
    print("      % LaTeX compiler: NAME      (NAME: latex, pdflatex, platex, uplatex, lualatex, xelatex)")
    print("      % !TEX program = NAME       (also \"% !TEX TS-program = NAME\"; \"% LaTeX compiler:\" comes first)")
    print("      % DVI driver: NAME          (NAME: dvipdfmx, dvips)")
    print("      % !TEX parameter = -shell-escape   (also \"% !TEX TS-parameter =\")")
    print("    Other names are ignored, with a message. A directive is not followed when its option is given.")
    print("    The only argument a directive gives is -shell-escape (or --shell-escape), after the name of the compiler")
    print("    or on a parameter line; other arguments there are ignored, with a message. A DVI driver line takes only")
    print("    a name. With --latex, the lines of the compiler and the parameter lines are not read.")
    print("    Unlike TeXShop, which looks for \"% !TEX\" lines in the first 20 lines of a file, also after an empty")
    print("    line or other lines, TeX2img stops at the first line that does not begin with \"%\".")
    print("    The program is looked for in the folder of the compiler (or DVI driver) that would be used otherwise,")
    print("    then in /Library/TeX/texbin, and run without the arguments of that compiler (or DVI driver), also when")
    print("    it has the same name: the directive takes the place of the whole command.")
    print("      --latex 'uplatex -synctex=1'           : the compiler line is not read; uplatex -synctex=1 compiles")
    print("      TEX2IMG_LATEX='uplatex -synctex=1' and \"% LaTeX compiler: uplatex\"")
    print("                                             : uplatex compiles, without -synctex=1")
    print("      TEX2IMG_LATEX='uplatex -synctex=1' and \"% !TEX parameter = -shell-escape\"")
    print("                                             : uplatex -synctex=1 -shell-escape compiles")
    print("      TEX2IMG_LATEX='uplatex -synctex=1' and \"% LaTeX compiler: lualatex\"")
    print("                                             : lualatex compiles, without -synctex=1")
    print("    With a directive that is followed (for the compiler or the DVI driver, even with the same name), the DVI")
    print("    driver is looked for only when the compiler has made a DVI file; without one, a DVI driver from an option or")
    print("    the environment is checked before compiling.")
    print("    When a directive changes the compiler, -kanji is given to it only if it is platex or uplatex.")
    print("  The output tells where the compiler and the DVI driver were taken from.")
    print("")
    print("Other Options:")
    print("  --[no-]quiet               : disable/enable quiet mode (default: disabled)")
    print("  --version                  : display version info")
    print("  --help                     : display this message")
}

private func printCurrentStatus(inputFilePath: String, profile: Profile) {
    print("************************************")
    print("  TeX2img settings")
    print("************************************")
    print("Version: \(tex2imgVersion)")
    print("Input  file: \(inputFilePath)")

    let outputFilePath = profile.stringForKey(OutputFileKey) ?? ""
    print("Output file: \(outputFilePath)")

    // The compiler and the DVI driver are told once the directives of the source have been read (TeX input):
    // "TeX2img: LaTeX compiler: ..." and "TeX2img: DVI driver: ...".
    let inputExtension = inputFilePath.pathExtension.lowercased()
    let compiles = !["pdf", "ps", "eps"].contains(inputExtension)
    if !compiles {
        print("LaTeX compiler: not used (\(inputExtension.uppercased()) input)")
    }

    print("Auto detection of the number of compilation: ", terminator: "")
    if profile.boolForKey(GuessCompilationKey) {
        print("enabled")
        print("The maximal number of compilation: \(profile.integerForKey(NumberOfCompilationKey))")
    } else {
        print("disabled")
        print("The number of compilation: \(profile.integerForKey(NumberOfCompilationKey))")
    }

    let gs = profile.stringForKey(GsPathKey) ?? ""
    let gsPath = UtilityC.getPath(gs.programPath) ?? ""
    print("Ghostscript: \(gsPath) \(gs.argumentsString)")

    let epstopdfPath = UtilityC.getPath(profile.stringForKey(EpstopdfPathKey) ?? "") ?? "NOT FOUND"
    print("epstopdf: \(epstopdfPath)")

    let mudrawPath = UtilityC.getPath(profile.stringForKey(MudrawPathKey) ?? "")
    print("mudraw: \(mudrawPath ?? "NOT FOUND")")

    let pdftopsPath = UtilityC.getPath(profile.stringForKey(PdftopsPathKey) ?? "")
    print("pdftops: \(pdftopsPath ?? "NOT FOUND")")

    print("Working directory: ", terminator: "")
    switch profile.integerForKey(WorkingDirectoryTypeKey) {
    case Int(WorkingDirectoryTmp):
        print(FileManager.default.tex2imgTemporaryDirectory.path, terminator: "")
    case Int(WorkingDirectoryFile):
        if let fullPath = Utility.getFullPath(inputFilePath) {
            print(fullPath.deletingLastPathComponent, terminator: "")
        }
    case Int(WorkingDirectoryCurrent):
        print(FileManager.default.currentDirectoryPath, terminator: "")
    default:
        break
    }
    print("")

    // A level too small for 6 decimals is shown with its exponent, not as 0.000000.
    let resolutionLevel = Double(profile.floatForKey(ResolutionKey))
    print(String(format: resolutionLevel > 0 && String(format: "%f", resolutionLevel) == "0.000000" ? "Resolution level: %g" : "Resolution level: %f", resolutionLevel))
    print("DPI: \(profile.integerForKey(DPIKey))")

    let ext = outputFilePath.pathExtension
    let unit: String
    if profile.integerForKey(UnitKey) == Int(PX_UNIT_TAG)
        && (ext == "png" || ext == "gif" || ext == "tiff") {
        unit = "px"
    } else {
        unit = "bp"
    }

    print("Left   margin: \(profile.integerForKey(LeftMarginKey))\(unit)")
    print("Top    margin: \(profile.integerForKey(TopMarginKey))\(unit)")
    print("Right  margin: \(profile.integerForKey(RightMarginKey))\(unit)")
    print("Bottom margin: \(profile.integerForKey(BottomMarginKey))\(unit)")

    print("Transparent: \(profile.boolForKey(TransparentKey) ? enabledStatus : disabledStatus)")
    print("Background color: \(profile.colorForKey(FillColorKey)?.descriptionString ?? "")")

    if ext == "pdf" {
        print("Text embedded PDF: \(profile.boolForKey(GetOutlineKey) ? disabledStatus : enabledStatus)")
    }
    if ext == "eps" {
        print("Plain text EPS: \(profile.boolForKey(PlainTextKey) ? enabledStatus : disabledStatus)")
    }
    if ext == "svg" || ext == "svgz" {
        print("Delete width and height attributes of SVG: \(profile.boolForKey(DeleteDisplaySizeKey) ? enabledStatus : disabledStatus)")
    }

    print("Ignore nonfatal errors: \(profile.boolForKey(IgnoreErrorKey) ? enabledStatus : disabledStatus)")
    print("Substitute \\UTF / \\CID for non-JIS X 0208 characters: \(profile.boolForKey(UtfExportKey) ? enabledStatus : disabledStatus)")
    let priority = profile.integerForKey(PriorityKey) == Int(SPEED_PRIORITY_TAG) ? "speed" : "quality"
    print("Conversion mode: \(priority) priority mode")
    print("Preview generated files: \(profile.boolForKey(PreviewKey) ? enabledStatus : disabledStatus)")
    print("Delete temporary files: \(profile.boolForKey(DeleteTmpFileKey) ? enabledStatus : disabledStatus)")
    print("Embed the source in generated files: \(profile.boolForKey(EmbedSourceKey) ? enabledStatus : disabledStatus)")
    print("Copy generated files to the clipboard: \(profile.boolForKey(CopyToClipboardKey) ? enabledStatus : disabledStatus)")
    print("************************************\n")
}
