import AppKit
import Foundation
import Quartz
import UserNotifications
import UniformTypeIdentifiers

private let enabledLabel = "enabled"
private let disabledLabel = "disabled"
private let autoSavedProfileName = "*AutoSavedProfile*"
private let templateDirectoryName = "Templates"
private let eaKey = "com.loveinequality.TeX2img"
private let targetExtensions = ["eps", "pdf", "svg", "svgz", "jpg", "png", "gif", "tiff", "bmp"]
private let importExtensions = ["eps", "pdf", "svg", "svgz", "jpg", "png", "gif", "tiff", "bmp", "tex"]
private let inputExtensions = ["tex", "pdf", "ps", "eps"]
private let outputFlushInterval: TimeInterval = 0.05
private let maximumOutputTextLength = 200_000
private enum InputMethod: Int {
    case direct = 0
    case fromFile = 1
}

private enum EncodingTag: Int {
    case none = 0
    case utf8 = 1
    case sjis = 2
    case jis = 3
    case euc = 4
}

class ControllerG: NSObject, OutputController, DnDDelegate {
    private var engineSearchGeneration = 0
    // 保存パネルのアクセサリは別ウインドウに配置される場合がある。
    private weak var outputSavePanel: NSSavePanel?

    @IBOutlet var sourceTextView: TeXTextView!
    var commandCompletionList: String?

    @IBOutlet private var profileController: ProfileController!
    @IBOutlet private var mainWindow: NSWindow!
    @IBOutlet private var outputWindow: NSWindow!
    @IBOutlet private var outputTextView: NSTextView!
    @IBOutlet private var outputFileTextField: NSTextField!
    @IBOutlet private var extensionPopupButton: NSPopUpButton!
    @IBOutlet private var templatePopupButton: NSPopUpButton!

    @IBOutlet private var preambleWindow: NSWindow!
    @IBOutlet private var preambleTextView: TeXTextView!
    @IBOutlet private var convertYenMarkMenuItem: NSMenuItem!
    @IBOutlet private var richTextMenuItem: NSMenuItem!
    @IBOutlet private var outputWindowMenuItem: NSMenuItem!
    @IBOutlet private var preambleWindowMenuItem: NSMenuItem!
    @IBOutlet private var generateMenuItem: NSMenuItem!
    @IBOutlet private var abortMenuItem: NSMenuItem!
    @IBOutlet private var autoCompleteMenuItem: NSMenuItem!
    @IBOutlet private var autoIndentMenuItem: NSMenuItem!

    var flashInMovingCheckBox: NSSwitch!
    var highlightContentCheckBox: NSSwitch!
    var beepCheckBox: NSSwitch!
    var flashBackgroundCheckBox: NSSwitch!
    var checkBraceCheckBox: NSButton!
    var checkBracketCheckBox: NSButton!
    var checkSquareCheckBox: NSButton!
    var checkParenCheckBox: NSButton!

    var fontTextField: NSTextField!
    var fontDefaultButton: NSButton!
    var tabWidthTextField: NSTextField!
    var tabWidthStepper: NSStepper!
    var tabIndentCheckBox: NSSwitch!
    var wrapLineCheckBox: NSSwitch!

    var showTabCharacterCheckBox: NSSwitch!
    var showSpaceCharacterCheckBox: NSSwitch!
    var showNewLineCharacterCheckBox: NSSwitch!
    var showFullwidthSpaceCharacterCheckBox: NSSwitch!

    var commandCompletionKeyPopUp: NSPopUpButton!

    @IBOutlet private var colorPalleteWindow: NSWindow!
    @IBOutlet private var colorPalleteWindowMenuItem: NSMenuItem!
    @IBOutlet private var colorPalleteColorWell: NSColorWell!
    @IBOutlet private var colorStyleMatrix: NSMatrix!
    @IBOutlet private var colorTextField: NSTextField!

    @IBOutlet private var directInputButton: NSButton!
    @IBOutlet private var inputSourceFileButton: NSButton!
    @IBOutlet private var inputSourceFileTextField: NSTextField!
    @IBOutlet private var browseSourceFileButton: NSButton!

    @IBOutlet private var generateButton: NSButton!

    var autoRestoreCheckBox: NSSwitch!
    var transparentCheckBox: NSSwitch!
    var plainTextCheckBox: NSSwitch!
    var deleteDisplaySizeCheckBox: NSSwitch!
    var mergeOutputsCheckBox: NSSwitch!
    var keepPageSizeCheckBox: NSSwitch!
    var showOutputWindowCheckBox: NSSwitch!
    var sendNotificationCheckBox: NSSwitch!
    var previewCheckBox: NSSwitch!
    var deleteTmpFileCheckBox: NSSwitch!
    var toClipboardCheckBox: NSSwitch!
    var embedSourceCheckBox: NSSwitch!
    var autoPasteCheckBox: NSSwitch!
    var autoPasteDestinationPopUpButton: NSPopUpButton!
    var embedInIllustratorCheckBox: NSSwitch!
    var ungroupCheckBox: NSSwitch!


    var resolutionTextField: NSTextField!
    var dpiTextField: NSTextField!
    var leftMarginTextField: NSTextField!
    var rightMarginTextField: NSTextField!
    var topMarginTextField: NSTextField!
    var bottomMarginTextField: NSTextField!

    var resolutionStepper: NSStepper!
    var dpiStepper: NSStepper!
    var leftMarginStepper: NSStepper!
    var rightMarginStepper: NSStepper!
    var topMarginStepper: NSStepper!
    var bottomMarginStepper: NSStepper!
    var marginRatioLock: MarginRatioLock!

    var latexPathTextField: NSTextField!
    var dviDriverPathTextField: NSTextField!
    var gsPathTextField: NSTextField!
    var guessCompilationButton: NSSwitch!
    var numberOfCompilationTextField: NSTextField!
    var numberOfCompilationStepper: NSStepper!
    var textPdfCheckBox: NSSwitch!
    var ignoreErrorCheckBox: NSSwitch!
    var utfExportCheckBox: NSSwitch!
    var encodingPopUpButton: NSPopUpButton!
    var unitPopUp: NSPopUpButton!
    var priorityPopUp: NSPopUpButton!
    var workInInputFileDirectoryCheckBox: NSSwitch!

    var fillColorWell: NSColorWell!



    var makeatletterEnabledCheckBox: NSSwitch!
    var highlightFullwidthCharactersCheckBox: NSSwitch!

    var autoDetectionTargetPopUp: NSPopUpButton!



    var spaceCharacterKindPopUp: NSPopUpButton!

    var fullwidthSpaceCharacterKindPopUp: NSPopUpButton!

    var returnCharacterKindPopUp: NSPopUpButton!

    var tabCharacterKindPopUp: NSPopUpButton!

    var pageBoxPopUp: NSPopUpButton!

    var delayTextField: NSTextField!
    var delayStepper: NSStepper!
    var loopCountTextField: NSTextField!
    var loopCountStepper: NSStepper!

    var settingsWindowController: SettingsWindowController!
    var themeSettings: ThemeSettingsController!
    var updateCheckSwitch: NSSwitch!
    var settingsDependentRows: [SettingsDependentRow: SettingsRowView] = [:]
    var shortcutPane: ShortcutPaneController!
    /// Does the command of a key the menu leaves out to keep an item one line with its Option alternate.
    var heldKeyMonitor: Any?

    var cuiToolInstallButton: NSButton!
    var cuiToolStatusView: NSImageView!
    var cuiToolStatusTextField: NSTextField!
    var automationStatusLamps: [(view: NSImageView, text: NSTextField)] = []
    var automationRequestButtons: [NSButton] = []
    /// The processes that macOS is asking the user about.
    var automationRequests: Set<Int32> = []
    var accessibilityStatusView: NSImageView!
    var accessibilityStatusTextField: NSTextField!
    var accessibilityRequestButton: NSButton!
    var automationStatusReader: AutomationStatusReader?

    private var lastSavedPath: String?
    private var lastActiveWindow: NSWindow?
    private var lastColorDict: [String: Any] = [:]
    private var converter: Converter?
    private var runningTask: Process?
    /// The user defaults of the settings window: the standard ones (tests of the settings code give their own).
    var settingsDefaults: UserDefaults { .standard }
    /// The name under which the settings window keeps its frame.
    var settingsFrameAutosaveName: String { "SettingsWindow" }
    /// The process group of runningTask, recorded when it was launched.
    private var runningGroup: pid_t = 0
    /// Commands that Abort is stopping (up to 0.5 s); quitting finishes stopping them.
    private var stoppingCommands: [(task: Process, group: pid_t)] = []
    private var outputPipe: Pipe?
    private var taskKilled = false
    private var generationAborted = false
    /// Whether a conversion thread is running (main thread only).
    private var generationThreadRunning = false
    /// The direct input of the last generation, for Go to Error (nil after a generation from a file).
    private var errorJumpInput: (preamble: String, body: String, utfExport: Bool, encoding: String.Encoding)?
    /// errorJumpInput read for Go to Error, the first time it is used.
    private var errorJumpLocatorInput: CompileErrorLocator.Input?
    /// The errors of the output of the last generation, read as it comes (the output window drops its beginning).
    /// nil when the last generation was not from the direct input.
    private var errorOutputReader: CompileErrorLocator.OutputReader?
    private var errorJumpIndex = 0
    /// The Go to Error button of the output window (made in code, not in the nibs).
    private var goToErrorButton: NSButton?
    /// The errors of the output (with the line not yet ended) when the button was last updated; nil before.
    private var errorsOfButton: [CompileErrorLocator.OutputError]?
    /// NSTextView.setFont: raises when given nil, so this is never optional.
    /// A stored NSFont can still be a null pointer; read it through presentFont.
    private var sourceFont: NSFont = ControllerG.defaultSourceFont() ?? .systemFont(ofSize: 13)
    private var userNotificationDelegate: UserNotificationDelegate?
    private var notificationObservers = [NSObjectProtocol]()
    private var runningApplicationsObservation: NSKeyValueObservation?
    /// The settings as saved last (saveSettings).
    private var savedSettings: NSDictionary?
    /// Whether the settings are saved on change (from the end of the launch).
    private var savingSettingsOnChange = false
    private var settingsCheckScheduled = false
    /// The first launch has not finished choosing the programs to use.
    private var firstLaunchSetupPending = false
    /// A source put its preamble in the preamble while the first launch searched the programs (C2-1).
    private var preambleImportedDuringFirstLaunchSearch = false
    /// The first launch is searching the programs: the preamble cannot be changed, by typing or by a template (C2-1).
    private var firstLaunchSearchRunning = false
    /// The folders of all the files whose sources were opened (imported), as given and as they really are: a
    /// directive never runs a program in them (B2-5). None is ever forgotten, and they are saved: the preamble that
    /// a source put in may come back (Undo, the next launch) whatever was opened since.
    private var importedSourceFolders = [String]()
    private let taskStateLock = NSLock()
    private let outputBufferLock = NSLock()
    private var pendingOutput = ""
    private var outputFlushScheduled = false

    private func observeNotification(forName name: Notification.Name,
                                     object: Any? = nil,
                                     handler: @escaping (Notification) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { notification in
            handler(notification)
        }
        notificationObservers.append(token)
    }

    // MARK: - Sudo / Process helpers

    /// Runs the command with administrator privileges, then calls completion on the main thread with the error to show, if any.
    private func sudoCommand(_ command: String, atDirectory path: String, withArguments arguments: [String],
                             completion: @escaping (_ errorMessage: String?) -> Void) {
        let script = String.administratorShellAppleScript(command: command, directory: path, arguments: arguments)
        Converter.appleScriptQueue.async {
            let errorMessage: String? = autoreleasepool {
                var errorInfo: NSDictionary?
                guard NSAppleScript(source: script)?.executeAndReturnError(&errorInfo) == nil else { return nil }
                if (errorInfo?[NSAppleScript.errorNumber] as? NSNumber)?.intValue == -128 {
                    return NSLocalizedString("Admin password required", comment: "")
                }
                return errorInfo?[NSAppleScript.errorMessage] as? String
            }
            DispatchQueue.main.async { completion(errorMessage) }
        }
    }

    // MARK: - OutputController

    private func performOnMainThread(waitUntilDone: Bool = true, _ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else if waitUntilDone {
            DispatchQueue.main.sync(execute: work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func stopTracking(_ task: Process) {
        taskStateLock.lock()
        if runningTask === task {
            runningTask = nil
            runningGroup = 0
        }
        taskStateLock.unlock()
    }

    private func resetTaskState() {
        taskStateLock.lock()
        runningTask = nil
        runningGroup = 0
        taskKilled = false
        generationAborted = false
        taskStateLock.unlock()
    }

    /// Whether the generation was aborted. An abort that has not been noticed yet is noticed here, so that
    /// the failure that the abort causes is not reported as an error.
    private func generationWasAborted() -> Bool {
        exitCurrentThreadIfTaskKilled()
    }

    func exitCurrentThreadIfTaskKilled() -> Bool {
        var shouldNotifyAbort = false
        let shouldExit: Bool

        taskStateLock.lock()
        if taskKilled {
            taskKilled = false
            if !generationAborted {
                generationAborted = true
                shouldNotifyAbort = true
            }
            shouldExit = true
        } else {
            shouldExit = generationAborted
        }
        taskStateLock.unlock()

        if shouldNotifyAbort {
            appendOutputAndScroll(String(format: "\n\nTeX2img: %@\n\n", NSLocalizedString("processAborted", comment: "")), quiet: false)
            generationDidFinish(.aborted)
        }
        return shouldExit
    }

    /// TeX2img 2.x ran the commands with PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin. An app opened from
    /// the Finder has no /usr/local/bin in its PATH, where programs that TeX runs (shell escape) often are.
    /// Those folders come first; the rest of the environment is kept.
    private static let commandEnvironment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        let folders = ["/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let inherited = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { !folders.contains($0) }
        environment["PATH"] = (folders + inherited).joined(separator: ":")
        return environment
    }()

    var commandSearchPath: String { Self.commandEnvironment["PATH"] ?? "" }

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
        return runCommand(executable: "/bin/sh", arguments: ["-c", command + tail], environment: Self.commandEnvironment,
                          display: shown + tail, atDirectory: path, outputKanji: nil, quiet: quiet)
    }

    func execProgram(_ executablePath: String,
                     atDirectory path: String,
                     withArguments arguments: [String],
                     environment: [String: String],
                     outputKanji: String?,
                     quiet: Bool) -> Bool {
        let display = ([executablePath] + arguments).map { $0.quotingCommandPathIfNeeded() }.joined(separator: " ")
        return runCommand(executable: executablePath, arguments: arguments, environment: environment,
                          display: display, atDirectory: path, outputKanji: outputKanji, quiet: quiet)
    }

    func shellEnvironment(_ commands: String, atDirectory path: String, quiet: Bool) -> [String: String]? {
        let task = Process()
        let pipe = Pipe()
        let errorPipe = Pipe()
        task.currentDirectoryURL = URL(fileURLWithPath: path)
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.environment = Self.commandEnvironment
        task.arguments = ["-c", commands + "/usr/bin/env -0"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = errorPipe
        // Launched and tracked as runCommand does, so that Abort stops it (kpsewhich can take long).
        var launched = false
        taskStateLock.lock()
        let aborted = taskKilled || generationAborted
        if !aborted {
            runningTask = task
            if (try? task.run()) != nil {
                launched = true
                runningGroup = Utility.processGroup(of: task)
            } else {
                runningTask = nil
            }
        }
        taskStateLock.unlock()
        guard launched else {
            if aborted { _ = exitCurrentThreadIfTaskKilled() }
            return nil
        }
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
        stopTracking(task)
        if exitCurrentThreadIfTaskKilled() { return nil }
        if let message = String(data: errorData, encoding: .utf8), !message.isEmpty {
            appendOutputAndScroll(message, quiet: quiet)
        }
        guard task.terminationStatus == 0 else { return nil }
        return Utility.environment(fromNullSeparated: data)
    }

    /// Runs a command, shows what it writes in the output, and returns whether it ended successfully. The kanji
    /// encoding of what the command writes is the one in Settings, unless outputKanji gives another.
    private func runCommand(executable: String,
                            arguments: [String],
                            environment: [String: String],
                            display: String,
                            atDirectory path: String,
                            outputKanji: String?,
                            quiet: Bool) -> Bool {
        if exitCurrentThreadIfTaskKilled() { return false }

        appendOutputAndScroll(String(format: "$ %@\n", display), quiet: quiet)

        let task = Process()
        let pipe = Pipe()
        outputPipe = pipe

        task.currentDirectoryURL = URL(fileURLWithPath: path)
        task.executableURL = URL(fileURLWithPath: executable)
        task.environment = environment
        task.standardOutput = pipe
        task.standardError = pipe
        task.arguments = arguments

        // Output in pieces that divide characters or lines is read whole (TeXShop's console reading).
        let decoder = ConsoleOutputDecoder(encoding: ConsoleOutputDecoder.encoding(forKanji: outputKanji ?? currentProfile().stringForKey(EncodingKey)))
        let reader = ConsolePipeReader(handle: pipe.fileHandleForReading, decoder: decoder, showsPausedLine: true) { [weak self] text in
            self?.appendOutputAndScroll(text, quiet: quiet)
        }

        // The launch and Abort take the same lock: an Abort that comes before the launch keeps the command from running
        // (it could come while the output was being prepared), and one that comes after it finds the command with its
        // process group.
        var launched = false
        taskStateLock.lock()
        let aborted = taskKilled || generationAborted
        if !aborted {
            runningTask = task
            if (try? task.run()) != nil {
                launched = true
                runningGroup = Utility.processGroup(of: task)
            } else {
                runningTask = nil
            }
        }
        taskStateLock.unlock()
        guard launched else {
            reader.cancel()
            outputPipe = nil
            if aborted { _ = exitCurrentThreadIfTaskKilled() }
            return false
        }

        task.waitUntilExit()
        stopTracking(task)
        reader.finish()
        performOnMainThread {
            self.flushPendingOutputOnMainThread()
            self.outputPipe = nil
        }
        appendOutputAndScroll("\n", quiet: quiet)
        if exitCurrentThreadIfTaskKilled() { return false }
        return task.terminationStatus == 0
    }

    func showMainWindow() {
        DispatchQueue.main.async {
            self.mainWindow.makeKeyAndOrderFront(nil)
        }
    }

    private func refreshTextView(_ textView: NSTextView,
                                 foregroundColor: NSColor?,
                                 backgroundColor: NSColor?,
                                 cursorColor: NSColor?) {
        let foregroundColor = foregroundColor ?? .defaultForegroundColor
        let backgroundColor = backgroundColor ?? .defaultBackgroundColor
        let cursorColor = cursorColor ?? .defaultCursorColor

        textView.textColor = foregroundColor
        (textView.layoutManager as? ThemeLayoutManager)?.themeText = foregroundColor
        textView.backgroundColor = backgroundColor
        textView.insertionPointColor = cursorColor

        let entireRange = NSRange(location: 0, length: textView.string.nsLength)
        var attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: foregroundColor,
            .backgroundColor: backgroundColor
        ]
        if let font = Self.presentFont(resolvedSourceFont()) {
            attributes[.font] = font
            textView.textStorage?.setAttributes(attributes, range: entireRange)
            setTextViewFont(font, on: textView)
        } else {
            textView.textStorage?.setAttributes(attributes, range: entireRange)
        }
    }

    private func outputTextAttributes() -> [NSAttributedString.Key: Any] {
        let profile = currentProfile()
        var attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: UtilityG.consoleForegroundColor(inProfile: profile),
            .backgroundColor: UtilityG.consoleBackgroundColor(inProfile: profile)
        ]
        if let font = Self.presentFont(resolvedSourceFont()) {
            attributes[.font] = font
        }
        return attributes
    }

    /// Appends at the end, never in place of the selection. While text is selected the selection is kept and
    /// the view does not scroll; otherwise the view follows the output (TeXShop's TSAppendConsoleOutput).
    private func appendOutputOnMainThread(_ str: String) {
        guard !str.isEmpty, let textStorage = outputTextView.textStorage else { return }
        let selection = outputTextView.selectedRanges.map(\.rangeValue)
        let selecting = selection.contains { $0.length > 0 }
        errorOutputReader?.append(str)
        updateGoToErrorButton()
        textStorage.beginEditing()
        textStorage.append(NSAttributedString(string: str, attributes: outputTextAttributes()))
        var removed = 0
        if textStorage.length > maximumOutputTextLength {
            removed = textStorage.length - maximumOutputTextLength
            textStorage.deleteCharacters(in: NSRange(location: 0, length: removed))
        }
        textStorage.endEditing()
        let end = textStorage.length
        if selecting {
            // Old output removed from the start moves the selection back with its text.
            let kept = selection.compactMap { range -> NSValue? in
                let start = max(0, range.location - removed)
                let stop = max(0, NSMaxRange(range) - removed)
                return stop > start || selection.count == 1 ? NSValue(range: NSRange(location: start, length: stop - start)) : nil
            }
            outputTextView.selectedRanges = kept.isEmpty ? [NSValue(range: NSRange(location: end, length: 0))] : kept
        } else {
            outputTextView.setSelectedRange(NSRange(location: end, length: 0))
            outputTextView.scrollRangeToVisible(NSRange(location: end, length: 0))
        }
    }

    private func flushPendingOutputOnMainThread() {
        outputBufferLock.lock()
        let str = pendingOutput
        pendingOutput = ""
        outputFlushScheduled = false
        outputBufferLock.unlock()

        appendOutputOnMainThread(str)
    }

    private func resetPendingOutput() {
        outputBufferLock.lock()
        pendingOutput = ""
        outputFlushScheduled = false
        outputBufferLock.unlock()
    }

    func appendOutputAndScroll(_ str: String, quiet: Bool) {
        guard !quiet, !str.isEmpty else { return }

        var shouldScheduleFlush = false
        outputBufferLock.lock()
        pendingOutput += str
        if !outputFlushScheduled {
            outputFlushScheduled = true
            shouldScheduleFlush = true
        }
        outputBufferLock.unlock()

        if shouldScheduleFlush {
            DispatchQueue.main.asyncAfter(deadline: .now() + outputFlushInterval) { [weak self] in
                self?.flushPendingOutputOnMainThread()
            }
        }
    }

    func prepareOutputTextView() {
    }

    func releaseOutputTextView() {
        performOnMainThread {
            self.flushPendingOutputOnMainThread()
        }
    }

    private func presentOutputWindow() {
        if mainWindow.isInFullScreenMode {
            outputWindow.makeKeyAndOrderFront(nil)
            return
        }

        if outputWindow.isVisible {
            outputWindow.makeKeyAndOrderFront(nil)
            return
        }

        outputWindowMenuItem.state = .on

        let outputWindowRect = outputWindow.frame
        guard let screen = mainWindow.screen ?? NSScreen.main else { return }
        let outputWindowNewOriginY = max(mainWindow.frame.minY, screen.visibleFrame.minY)
        let outputWindowNewHeight = max(mainWindow.frame.maxY - outputWindowNewOriginY, outputWindow.minSize.height)

        var newRect = NSRect(x: mainWindow.frame.maxX,
                             y: outputWindowNewOriginY,
                             width: outputWindowRect.width,
                             height: outputWindowNewHeight)

        if newRect.maxX <= screen.visibleFrame.maxX {
            outputWindow.setFrame(newRect, display: false)
        } else {
            newRect = NSRect(x: mainWindow.frame.minX - outputWindowRect.width,
                             y: outputWindowNewOriginY,
                             width: outputWindowRect.width,
                             height: outputWindowNewHeight)

            if screen.visibleFrame.minX <= newRect.minX {
                outputWindow.setFrame(newRect, display: false)
            } else {
                let newWidth = max(screen.visibleFrame.maxX - outputWindowRect.width - mainWindow.frame.minX - 1,
                                   mainWindow.minSize.width)
                newRect = NSRect(x: mainWindow.frame.minX,
                                 y: mainWindow.frame.minY,
                                 width: newWidth,
                                 height: mainWindow.frame.height)
                mainWindow.setFrame(newRect, display: true, animate: true)

                newRect = NSRect(x: mainWindow.frame.maxX,
                                 y: outputWindowNewOriginY,
                                 width: screen.visibleFrame.maxX - mainWindow.frame.maxX,
                                 height: outputWindowNewHeight)
                outputWindow.setFrame(newRect, display: false)
            }
        }

        outputWindow.makeKeyAndOrderFront(nil)
    }

    func showOutputWindow() {
        performOnMainThread { self.presentOutputWindow() }
    }

    func showExtensionError() {
        performOnMainThread {
            UtilityG.runErrorPanel(message: NSLocalizedString("extensionErrMsg", comment: ""))
        }
    }

    func showNotFoundError(_ aPath: String) {
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("programNotFoundErrorMsg", comment: ""), aPath))
        }
    }

    /// What the error names for a program that cannot be found: its path, or, when no path is set, the name of its
    /// row in Settings.
    static func notFoundName(path: String, settingsRow: String) -> String {
        path.trimmingCharacters(in: .whitespaces).isEmpty ? settingsRow : path
    }

    /// The paths are the programs themselves (programPath), without their arguments.
    func latexExists(atPath latexPath: String, dviDriverPath: String?, gsPath: String) -> Bool {
        let fileManager = FileManager.default

        if !fileManager.fileExists(atPath: latexPath) {
            showNotFoundError(Self.notFoundName(path: latexPath, settingsRow: "LaTeX"))
            return false
        }
        if let dviDriverPath, !dviDriverExists(atPath: dviDriverPath) {
            return false
        }
        if !fileManager.fileExists(atPath: gsPath) {
            showNotFoundError(Self.notFoundName(path: gsPath, settingsRow: "Ghostscript"))
            return false
        }
        return true
    }

    func dviDriverExists(atPath dviDriverPath: String) -> Bool {
        if !FileManager.default.fileExists(atPath: dviDriverPath) {
            showNotFoundError(Self.notFoundName(path: dviDriverPath, settingsRow: NSLocalizedString("DVI driver", comment: "")))
            return false
        }
        return true
    }

    func showDirectiveError(name: String, kind: CompileDirectives.Kind, reasons: [DirectedProgramResolver.Reason]) {
        if generationWasAborted() { return }
        let key = kind == .compiler ? "directiveCompilerErrorMsg" : "directiveDriverErrorMsg"
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString(key, comment: ""), name, reasons.map(\.localizedDescription).joined(separator: "\n")))
        }
    }

    /// The app's settings hold the programs as they are run.
    func resolvedCommand(_ command: String) -> String {
        command
    }

    func showDefaultCompilerHint() {}

    func epstopdfExists() -> Bool { true }
    func mudrawExists() -> Bool {
        if UtilityG.bundledToolPath("mudraw", in: "mupdf") != nil {
            return true
        }
        performOnMainThread {
            self.showNotFoundError("mudraw")
        }
        return false
    }
    func pdftopsExists() -> Bool { true }

    func showFileFormatError(_ aPath: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("fileFormatErrorMsg", comment: ""), aPath))
        }
    }

    func showFileGenerationError(_ aPath: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("fileGenerationErrorMsg", comment: ""), aPath))
        }
    }

    func showExecError(_ command: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("execErrorMsg", comment: ""), command))
        }
    }

    func showCannotOverwriteError(_ path: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotOverwriteErrorMsg", comment: ""), path))
        }
    }

    func showSameInputOutputError(_ path: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("sameInputOutputErrorMsg", comment: ""), path))
        }
    }

    func showCannotCreateDirectoryError(_ dir: String) {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotCreateDirectoryErrorMsg", comment: ""), dir))
        }
    }

    func showCompileError() {
        if generationWasAborted() { return }
        performOnMainThread {
            // An abort taken while the generation thread came here ends the generation as aborted, with no panel.
            if self.generationWasAborted() { return }
            // The first error is selected first, and the panel is shown over it (#81), whatever Go to Error had
            // selected while the output came; the next Go to Error goes on to the second.
            self.flushPendingOutputOnMainThread()
            self.errorJumpIndex = 0
            self.jumpToNextError()
            UtilityG.runErrorPanel(message: NSLocalizedString("compileErrorMsg", comment: ""))
        }
    }

    func showImageSizeError() {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: NSLocalizedString("imageSizeErrorMsg", comment: ""))
        }
    }

    func showImageTooSmallError() {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runErrorPanel(message: NSLocalizedString("imageTooSmallErrorMsg", comment: ""))
        }
    }

    func showVectorScaleError(_ error: VectorScaleError) {
        if generationWasAborted() { return }
        let message: String
        switch error {
        case .oldGhostscript:
            message = NSLocalizedString("oldGhostscriptScaleErrorMsg", comment: "")
        case .unreadableEPS(let path):
            message = String(format: NSLocalizedString("unreadableEPSScaleErrorMsg", comment: ""), path)
        case .unreadableSVG(let path):
            message = String(format: NSLocalizedString("unreadableSVGScaleErrorMsg", comment: ""), path)
        case .tooSmallPDF(let path):
            message = String(format: NSLocalizedString("tooSmallPDFScaleErrorMsg", comment: ""), path)
        }
        performOnMainThread {
            UtilityG.runErrorPanel(message: message)
        }
    }

    func showPermissionError(_ permission: PrivacyPermission, appName: String?) {
        performOnMainThread(waitUntilDone: false) {
            let message: String
            let information: String
            switch permission {
            case .automation:
                message = appName.map { String(format: NSLocalizedString("automationPermissionErrorMsg", comment: ""), $0) }
                    ?? NSLocalizedString("automationPermissionErrorMsgNoApp", comment: "")
                information = NSLocalizedString("automationPermissionErrorInfo", comment: "")
            case .accessibility:
                message = NSLocalizedString("accessibilityPermissionErrorMsg", comment: "")
                // macOS 27.3 names TeX2img in the menu of + only after it has asked for the permission.
                if #available(macOS 27.3, *) {
                    information = NSLocalizedString("accessibilityPermissionErrorInfoAdd", comment: "")
                    UtilityG.runPermissionPanel(message: message, information: information) {
                        self.requestAccessibility(appName: appName)
                        NSWorkspace.shared.open(permission.settingsURL)
                    }
                } else {
                    information = NSLocalizedString("accessibilityPermissionErrorInfo", comment: "")
                    UtilityG.runPermissionPanel(message: message, information: information, button: NSLocalizedString("Request Permission…", comment: "")) {
                        self.requestAccessibility(appName: appName)
                    }
                }
                return
            }
            UtilityG.runPermissionPanel(message: message, information: information) { NSWorkspace.shared.open(permission.settingsURL) }
        }
    }

    func showPasteError(_ failure: PasteFailure, appName: String) {
        performOnMainThread(waitUntilDone: false) {
            let reason: String
            switch failure {
            case .noDocument: reason = String(format: NSLocalizedString("pasteErrorNoDocument", comment: ""), appName)
            case .notFrontmost: reason = String(format: NSLocalizedString("pasteErrorNotFrontmost", comment: ""), appName)
            case .notResponding: reason = String(format: NSLocalizedString("pasteErrorNotResponding", comment: ""), appName)
            case .systemEventsNotResponding: reason = String(format: NSLocalizedString("pasteErrorNotResponding", comment: ""), "System Events")
            case .timedOut: reason = NSLocalizedString("pasteErrorTimedOut", comment: "")
            case .clipboardChanged: reason = NSLocalizedString("pasteErrorClipboardChanged", comment: "")
            case .other(let message): reason = message
            }
            let message = String(format: NSLocalizedString("pasteErrorMsg", comment: ""), appName)
            UtilityG.runErrorPanel(message: reason.isEmpty ? message : message + "\n\n" + reason)
        }
    }

    func showIllustratorPlacementError(_ detail: String) {
        performOnMainThread(waitUntilDone: false) {
            let message = NSLocalizedString("illustratorPlacementErrorMsg", comment: "")
            UtilityG.runErrorPanel(message: detail.isEmpty ? message : message + "\n\n" + detail)
        }
    }

    func showErrorsIgnoredWarning() {
        if generationWasAborted() { return }
        performOnMainThread {
            UtilityG.runWarningPanel(message: NSLocalizedString("errorsIgnoredWarning", comment: ""))
        }
    }

    func showTextMayDifferWarning() {
        appendOutputAndScroll(String(format: "TeX2img: [%@] ", NSLocalizedString("Warning", comment: "")), quiet: false)
        appendOutputAndScroll(NSLocalizedString("textMayDifferWarning", comment: "") + "\n", quiet: false)
    }

    func showPageSkippedWarning(_ pages: [Int]) {
        appendOutputAndScroll(String(format: "TeX2img: [%@] ", NSLocalizedString("Warning", comment: "")), quiet: false)
        if pages.count > 1 {
            appendOutputAndScroll(String(format: NSLocalizedString("pagesSkippedWarning", comment: ""),
                                         pages.map(String.init).joined(separator: ", ")), quiet: false)
        } else if let page = pages.first {
            appendOutputAndScroll(String(format: NSLocalizedString("pageSkippedWarning", comment: ""), String(page)), quiet: false)
        }
        appendOutputAndScroll("\n", quiet: false)
    }

    func showWhitePageWarning(_ pages: [Int]) {
        appendOutputAndScroll(String(format: "TeX2img: [%@] ", NSLocalizedString("Warning", comment: "")), quiet: false)
        if pages.count > 1 {
            appendOutputAndScroll(String(format: NSLocalizedString("whitePagesWarning", comment: ""),
                                         pages.map(String.init).joined(separator: ", ")), quiet: false)
        } else if let page = pages.first {
            appendOutputAndScroll(String(format: NSLocalizedString("whitePageWarning", comment: ""), String(page)), quiet: false)
        }
        appendOutputAndScroll("\n", quiet: false)
    }

    private func previewFilesOnMainThread(_ files: [String], app: String) {
        if app == SVG_PREVIEWER && !FileManager.default.fileExists(atPath: SVG_PREVIEWER) {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Warning", comment: "")
            alert.informativeText = NSLocalizedString("Gapplin required", comment: "")
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: NSLocalizedString("Open in App Store", comment: ""))
            let result = alert.runModal()
            if result == .alertSecondButtonReturn, let url = URL(string: GAPPLIN_URL) {
                NSWorkspace.shared.open(url)
            }
        } else {
            Utility.previewFiles(files, app: app)
        }
    }

    func previewFiles(_ files: [String], withApplication app: String) {
        performOnMainThread(waitUntilDone: false) {
            self.previewFilesOnMainThread(files, app: app)
        }
    }

    func printResult(_ generatedFiles: [String], quiet: Bool) {
        let count = generatedFiles.count
        if count > 1 {
            appendOutputAndScroll(String(format: "TeX2img: %@\n",
                                         String(format: NSLocalizedString("generatedFilesMessage", comment: ""), count)), quiet: quiet)
        } else {
            appendOutputAndScroll(String(format: "TeX2img: %@\n",
                                         String(format: NSLocalizedString("generatedFileMessage", comment: ""), count)), quiet: quiet)
        }
    }

    // MARK: - Profile helpers

    private func loadStringSetting(for textField: NSTextField, from profile: Profile, key: String) {
        if let tempStr = profile.stringForKey(key) {
            textField.stringValue = tempStr
            outputFilePathChanged(nil)
        }
    }

    private func loadNumberSetting(for textField: NSTextField, from profile: Profile, key: String) {
        if let tempNumber = profile[key] as? NSNumber {
            textField.floatValue = tempNumber.floatValue
        }
    }

    private func loadSetting(for textView: NSTextView, from profile: Profile, key: String) {
        if let tempStr = profile.stringForKey(key) {
            textView.textStorage?.mutableString.setString(tempStr)
            // Text put into an empty view has no font of its own: the preamble was in Helvetica after a launch.
            setTextViewFont(resolvedSourceFont(), on: textView)
        }
    }

    private func loadColorWell(_ well: NSColorWell, from profile: Profile, key: String, defaultColor: NSColor) {
        if profile.keys.contains(key) {
            well.color = profile.colorForKey(key) ?? defaultColor
        } else {
            well.color = defaultColor
        }
        well.saveColor(to: &lastColorDict)
    }

    func adoptProfile(_ aProfile: Profile) {
        guard aProfile.count > 0 else { return }
        engineSearchGeneration += 1
        let keys = Array(aProfile.keys)

        loadStringSetting(for: outputFileTextField, from: aProfile, key: OutputFileKey)

        if keys.contains(AutoRestoreSourceKey) {
            autoRestoreCheckBox.state = aProfile.integerForKey(AutoRestoreSourceKey) == 0 ? .off : .on
        } else {
            autoRestoreCheckBox.state = .on
        }

        showOutputWindowCheckBox.state = aProfile.integerForKey(ShowOutputWindowKey) == 0 ? .off : .on
        sendNotificationCheckBox.state = aProfile.integerForKey(SendNotificationKey) == 0 ? .off : .on
        previewCheckBox.state = aProfile.integerForKey(PreviewKey) == 0 ? .off : .on
        deleteTmpFileCheckBox.state = aProfile.integerForKey(DeleteTmpFileKey) == 0 ? .off : .on

        if keys.contains(EmbedSourceKey) {
            embedSourceCheckBox.state = aProfile.integerForKey(EmbedSourceKey) == 0 ? .off : .on
        } else {
            embedSourceCheckBox.state = .on
        }

        toClipboardCheckBox.state = aProfile.integerForKey(CopyToClipboardKey) == 0 ? .off : .on
        autoPasteCheckBox.state = aProfile.integerForKey(AutoPasteKey) == 0 ? .off : .on

        var autoPasteDestinationTag = aProfile.integerForKey(AutoPasteDestinationKey)
        if autoPasteDestinationTag == 0 { autoPasteDestinationTag = 1 }
        autoPasteDestinationPopUpButton.selectItem(withTag: autoPasteDestinationTag)

        embedInIllustratorCheckBox.state = aProfile.integerForKey(EmbedInIllustratorKey) == 0 ? .off : .on
        ungroupCheckBox.state = aProfile.integerForKey(UngroupKey) == 0 ? .off : .on
        transparentCheckBox.state = aProfile.boolForKey(TransparentKey) ? .on : .off
        plainTextCheckBox.state = aProfile.boolForKey(PlainTextKey) ? .on : .off
        textPdfCheckBox.state = aProfile.boolForKey(GetOutlineKey) ? .off : .on
        deleteDisplaySizeCheckBox.state = aProfile.boolForKey(DeleteDisplaySizeKey) ? .on : .off
        mergeOutputsCheckBox.state = aProfile.boolForKey(MergeOutputsKey) ? .on : .off
        keepPageSizeCheckBox.state = aProfile.boolForKey(KeepPageSizeKey) ? .on : .off
        ignoreErrorCheckBox.state = aProfile.boolForKey(IgnoreErrorKey) ? .on : .off
        utfExportCheckBox.state = aProfile.boolForKey(UtfExportKey) ? .on : .off
        workInInputFileDirectoryCheckBox.state = aProfile.integerForKey(WorkingDirectoryTypeKey) == WorkingDirectoryFile ? .on : .off

        convertYenMarkMenuItem.state = aProfile.boolForKey(ConvertYenMarkKey) ? .on : .off
        richTextMenuItem.state = aProfile.boolForKey(RichTextKey) ? .on : .off
        flashInMovingCheckBox.state = aProfile.boolForKey(FlashInMovingKey) ? .on : .off
        highlightContentCheckBox.state = aProfile.boolForKey(HighlightContentKey) ? .on : .off
        beepCheckBox.state = aProfile.boolForKey(BeepKey) ? .on : .off
        flashBackgroundCheckBox.state = aProfile.boolForKey(FlashBackgroundKey) ? .on : .off
        checkBraceCheckBox.state = aProfile.boolForKey(CheckBraceKey) ? .on : .off
        checkBracketCheckBox.state = aProfile.boolForKey(CheckBracketKey) ? .on : .off
        checkSquareCheckBox.state = aProfile.boolForKey(CheckSquareBracketKey) ? .on : .off
        checkParenCheckBox.state = aProfile.boolForKey(CheckParenKey) ? .on : .off

        tabWidthTextField.integerValue = validTabWidth(aProfile.integerForKey(TabWidthKey))
        tabWidthStepper.integerValue = tabWidthTextField.integerValue

        if keys.contains(TabIndentKey) {
            tabIndentCheckBox.state = aProfile.integerForKey(TabIndentKey) == 0 ? .off : .on
        } else {
            tabIndentCheckBox.state = .on
        }

        if keys.contains(WrapLineKey) {
            wrapLineCheckBox.state = aProfile.integerForKey(WrapLineKey) == 0 ? .off : .on
        } else {
            wrapLineCheckBox.state = .on
        }

        loadColorWell(fillColorWell, from: aProfile, key: FillColorKey, defaultColor: .white)

        // Theme migration recolors the output view, and that calls setFont:. The font has to exist first.
        if let editorFont = Self.presentFont(editorFont(from: aProfile)) {
            sourceFont = editorFont
            setTextViewFont(editorFont, on: sourceTextView)
            setTextViewFont(editorFont, on: preambleTextView)
            setTextViewFont(editorFont, on: outputTextView)
            setupFontTextField(editorFont)
        }

        if let light = aProfile.stringForKey(LightThemeKey), let dark = aProfile.stringForKey(DarkThemeKey) {
            themeSettings.select(light: light, dark: dark)
        } else if keys.contains(ForegroundColorForLightModeKey) {
            // A profile saved before themes (the one saved at quitting, or one saved with a name).
            migrateLegacyColors(from: aProfile)
        }

        if keys.contains(ColorPalleteColorKey) {
            colorPalleteColorWell.color = aProfile.colorForKey(ColorPalleteColorKey) ?? .red
        } else {
            colorPalleteColorWell.color = .red
        }
        colorPalleteColorWell.saveColor(to: &lastColorDict)

        if keys.contains(MakeatletterEnabledKey) {
            makeatletterEnabledCheckBox.state = aProfile.boolForKey(MakeatletterEnabledKey) ? .on : .off
        } else {
            makeatletterEnabledCheckBox.state = .on
        }
        if keys.contains(HighlightFullwidthCharactersKey) {
            highlightFullwidthCharactersCheckBox.state = aProfile.boolForKey(HighlightFullwidthCharactersKey) ? .on : .off
        } else {
            highlightFullwidthCharactersCheckBox.state = .on
        }

        autoCompleteMenuItem.state = aProfile.boolForKey(AutoCompleteKey) ? .on : .off
        autoIndentMenuItem.state = aProfile.boolForKey(AutoIndentKey) ? .on : .off
        showTabCharacterCheckBox.state = aProfile.boolForKey(ShowTabCharacterKey) ? .on : .off
        showSpaceCharacterCheckBox.state = aProfile.boolForKey(ShowSpaceCharacterKey) ? .on : .off
        showFullwidthSpaceCharacterCheckBox.state = aProfile.boolForKey(ShowFullwidthSpaceCharacterKey) ? .on : .off
        showNewLineCharacterCheckBox.state = aProfile.boolForKey(ShowNewLineCharacterKey) ? .on : .off
        guessCompilationButton.state = aProfile.boolForKey(GuessCompilationKey) ? .on : .off

        if let encoding = aProfile.stringForKey(EncodingKey) {
            var tag = EncodingTag.none
            if encoding == PTEX_ENCODING_UTF8 || encoding == "uptex" {
                tag = .utf8
            } else if encoding == PTEX_ENCODING_SJIS {
                tag = .sjis
            } else if encoding == PTEX_ENCODING_JIS {
                tag = .jis
            } else if encoding == PTEX_ENCODING_EUC {
                tag = .euc
            }
            encodingPopUpButton.selectItem(withTag: tag.rawValue)
        }

        loadStringSetting(for: latexPathTextField, from: aProfile, key: LatexPathKey)
        loadStringSetting(for: dviDriverPathTextField, from: aProfile, key: DviDriverPathKey)
        loadStringSetting(for: gsPathTextField, from: aProfile, key: GsPathKey)
        // Profiles of earlier versions may run TeX from /usr/texbin (TeXShop 6.00).
        for field in [latexPathTextField, dviDriverPathTextField, gsPathTextField] as [NSTextField] {
            let command = EnginePathDiscovery.replacingRetiredTeXBin(field.stringValue)
            if command != field.stringValue { field.stringValue = command }
        }

        loadNumberSetting(for: resolutionTextField, from: aProfile, key: ResolutionKey)
        loadNumberSetting(for: dpiTextField, from: aProfile, key: DPIKey)
        loadNumberSetting(for: leftMarginTextField, from: aProfile, key: LeftMarginKey)
        loadNumberSetting(for: rightMarginTextField, from: aProfile, key: RightMarginKey)
        loadNumberSetting(for: topMarginTextField, from: aProfile, key: TopMarginKey)
        loadNumberSetting(for: bottomMarginTextField, from: aProfile, key: BottomMarginKey)

        resolutionStepper.floatValue = resolutionTextField.floatValue
        dpiStepper.floatValue = dpiTextField.floatValue
        leftMarginStepper.integerValue = leftMarginTextField.integerValue
        rightMarginStepper.integerValue = rightMarginTextField.integerValue
        topMarginStepper.integerValue = topMarginTextField.integerValue
        bottomMarginStepper.integerValue = bottomMarginTextField.integerValue
        // Locked, the margins taken are the ratio kept.
        marginRatioLock.isLocked = aProfile.boolForKey(MarginRatioLockedKey)

        numberOfCompilationTextField.integerValue = max(1, aProfile.integerForKey(NumberOfCompilationKey))
        numberOfCompilationStepper.integerValue = numberOfCompilationTextField.integerValue

        unitPopUp.selectItem(withTag: aProfile.integerForKey(UnitKey))
        priorityPopUp.selectItem(withTag: aProfile.integerForKey(PriorityKey))

        if keys.contains(AutoDetectionTargetKey) {
            autoDetectionTargetPopUp.selectItem(withTag: aProfile.integerForKey(AutoDetectionTargetKey))
        }
        if keys.contains(SpaceCharacterKindKey) {
            spaceCharacterKindPopUp.selectItem(withTag: aProfile.integerForKey(SpaceCharacterKindKey))
        }
        if keys.contains(FullwidthSpaceCharacterKindKey) {
            fullwidthSpaceCharacterKindPopUp.selectItem(withTag: aProfile.integerForKey(FullwidthSpaceCharacterKindKey))
        }
        if keys.contains(ReturnCharacterKindKey) {
            returnCharacterKindPopUp.selectItem(withTag: aProfile.integerForKey(ReturnCharacterKindKey))
        }
        if keys.contains(TabCharacterKindKey) {
            tabCharacterKindPopUp.selectItem(withTag: aProfile.integerForKey(TabCharacterKindKey))
        }
        if keys.contains(PageBoxKey) {
            // Another number selects no item and would keep the box selected before; it is the MediaBox, as in conversion.
            pageBoxPopUp.selectItem(withTag: Int(CGPDFBox.pageBox(number: aProfile.integerForKey(PageBoxKey)).rawValue))
        }
        if keys.contains(DelayKey) {
            delayTextField.floatValue = max(0, aProfile.floatForKey(DelayKey))
            delayStepper.floatValue = delayTextField.floatValue
        }
        if keys.contains(LoopCountKey) {
            loopCountTextField.integerValue = max(0, aProfile.integerForKey(LoopCountKey))
            loopCountStepper.integerValue = loopCountTextField.integerValue
        }
        if keys.contains(CommandCompletionKeyKey) {
            commandCompletionKeyPopUp.selectItem(withTag: aProfile.integerForKey(CommandCompletionKeyKey))
        }

        invisibleCharacterKindChanged(nil)
        loadSetting(for: preambleTextView, from: aProfile, key: PreambleKey)
        // A preset adds its folders: those of sources opened in this session are kept.
        for folder in aProfile[ImportedSourceFoldersKey] as? [String] ?? [] { rememberImportedSourceFolder(folder) }
        refreshOutputTextView(usingProfile: aProfile)

        sourceTextView.fixupTabs()
        sourceTextView.refreshWordWrap()
        preambleTextView.colorizeText()
        preambleTextView.fixupTabs()
        preambleTextView.refreshWordWrap()

        if let font = Self.presentFont(resolvedSourceFont()) {
            setInvisibleCharacterFont(NSFont(name: font.fontName, size: NSFont.systemFontSize))
        }

        if let inputSourceFilePath = aProfile.stringForKey(InputSourceFilePathKey) {
            inputSourceFileTextField.stringValue = inputSourceFilePath
        }

        switch InputMethod(rawValue: aProfile.integerForKey(InputMethodKey)) ?? .direct {
        case .direct:
            if let directInputButton {
                sourceSettingChanged(directInputButton)
            }
        case .fromFile:
            if let inputSourceFileButton {
                sourceSettingChanged(inputSourceFileButton)
            }
        }
        updateSettingsDependencies()
        // Another profile: the highlights of brackets and enclosed contents in the text that was there end.
        for textView in [sourceTextView!, preambleTextView!] {
            textView.resetBackgroundColor(nil)
            textView.refreshSelectionHighlighting()
        }
        themeColorsChanged()
    }

    func refreshOutputTextView(usingProfile aProfile: Profile?) {
        let profile = aProfile ?? currentProfile()
        refreshTextView(outputTextView,
                        foregroundColor: UtilityG.consoleForegroundColor(inProfile: profile),
                        backgroundColor: UtilityG.consoleBackgroundColor(inProfile: profile),
                        cursorColor: UtilityG.cursorColor(inProfile: profile))
    }

    private func setInvisibleCharacterFont(_ font: NSFont?) {
        guard let font else { return }
        for popup in [spaceCharacterKindPopUp, fullwidthSpaceCharacterKindPopUp, returnCharacterKindPopUp, tabCharacterKindPopUp] {
            popup?.font = font
        }
    }

    private func adoptProfileDuringLauching() -> Bool {
        guard let aProfile = profileController.profileForName(autoSavedProfileName) else { return false }
        adoptProfile(aProfile)

        // A saved frame that is not finite or has no size keeps the frame of the nib.
        if let frame = aProfile.windowFrame(xKey: XKey, yKey: YKey, widthKey: MainWindowWidthKey, heightKey: MainWindowHeightKey,
                                            screens: NSScreen.screens.map(\.frame)) {
            mainWindow.setFrame(frame, display: true)
        }

        if aProfile.boolForKey(AutoRestoreSourceKey), let body = aProfile.stringForKey(SourceBodyKey) {
            sourceTextView.replaceEntireContents(with: body)
        }
        return true
    }

    func currentProfile() -> Profile {
        if Thread.isMainThread {
            return buildCurrentProfile()
        }
        var profile: Profile = [:]
        DispatchQueue.main.sync {
            profile = self.buildCurrentProfile()
        }
        return profile
    }

    /// True while the settings are read for saving them (saveSettings): a field being edited is not validated then.
    private var readingSettingsForSaving = false

    /// The number in a field. While the settings are read for saving, a number field being edited is not asked for it
    /// (asking validates the edit and rewrites it under the typing): it gives the number it shows (NumberField).
    private func integerValue(of field: NSTextField) -> Int {
        if readingSettingsForSaving, let number = (field as? NumberField)?.numberWhileEdited { return number.intValue }
        return field.integerValue
    }

    private func floatValue(of field: NSTextField) -> Float {
        if readingSettingsForSaving, let number = (field as? NumberField)?.numberWhileEdited { return number.floatValue }
        return field.floatValue
    }

    private func buildCurrentProfile() -> Profile {
        var currentProfile: Profile = [:]
        do {
            currentProfile[TeX2imgVersionKey] = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
            currentProfile[XKey] = mainWindow.frame.minX
            currentProfile[YKey] = mainWindow.frame.minY
            currentProfile[MainWindowWidthKey] = mainWindow.frame.width
            currentProfile[MainWindowHeightKey] = mainWindow.frame.height
            currentProfile[OutputFileKey] = outputFileTextField.stringValue
            currentProfile[AutoRestoreSourceKey] = autoRestoreCheckBox.state.rawValue
            currentProfile[ShowOutputWindowKey] = showOutputWindowCheckBox.state.rawValue
            currentProfile[SendNotificationKey] = sendNotificationCheckBox.state.rawValue
            currentProfile[PreviewKey] = previewCheckBox.state.rawValue
            currentProfile[DeleteTmpFileKey] = deleteTmpFileCheckBox.state.rawValue
            currentProfile[EmbedSourceKey] = embedSourceCheckBox.state.rawValue
            currentProfile[CopyToClipboardKey] = toClipboardCheckBox.state.rawValue
            currentProfile[AutoPasteKey] = autoPasteCheckBox.state.rawValue
            currentProfile[AutoPasteDestinationKey] = autoPasteDestinationPopUpButton.selectedTag()
            currentProfile[EmbedInIllustratorKey] = embedInIllustratorCheckBox.state.rawValue
            currentProfile[UngroupKey] = ungroupCheckBox.state.rawValue
            currentProfile[TransparentKey] = transparentCheckBox.state.rawValue
            currentProfile[PlainTextKey] = plainTextCheckBox.state.rawValue
            currentProfile[GetOutlineKey] = textPdfCheckBox.state == .off
            currentProfile[DeleteDisplaySizeKey] = deleteDisplaySizeCheckBox.state.rawValue
            currentProfile[MergeOutputsKey] = mergeOutputsCheckBox.state.rawValue
            currentProfile[KeepPageSizeKey] = keepPageSizeCheckBox.state.rawValue
            currentProfile[IgnoreErrorKey] = ignoreErrorCheckBox.state.rawValue
            currentProfile[UtfExportKey] = utfExportCheckBox.state.rawValue
            currentProfile[LatexPathKey] = latexPathTextField.stringValue
            currentProfile[DviDriverPathKey] = dviDriverPathTextField.stringValue
            currentProfile[GsPathKey] = gsPathTextField.stringValue
            currentProfile[GuessCompilationKey] = guessCompilationButton.state.rawValue
            currentProfile[NumberOfCompilationKey] = integerValue(of: numberOfCompilationTextField)
            currentProfile[ResolutionKey] = floatValue(of: resolutionTextField)
            currentProfile[DPIKey] = floatValue(of: dpiTextField)
            currentProfile[LeftMarginKey] = integerValue(of: leftMarginTextField)
            currentProfile[RightMarginKey] = integerValue(of: rightMarginTextField)
            currentProfile[TopMarginKey] = integerValue(of: topMarginTextField)
            currentProfile[BottomMarginKey] = integerValue(of: bottomMarginTextField)
            currentProfile[MarginRatioLockedKey] = marginRatioLock.button.state.rawValue

            currentProfile[TabWidthKey] = validTabWidth(integerValue(of: tabWidthTextField))
            currentProfile[TabIndentKey] = tabIndentCheckBox.state.rawValue
            currentProfile[WrapLineKey] = wrapLineCheckBox.state.rawValue
            currentProfile[UnitKey] = unitPopUp.selectedTag()
            currentProfile[PriorityKey] = priorityPopUp.selectedTag()
            currentProfile[CommandCompletionKeyKey] = commandCompletionKeyPopUp.selectedTag()
            currentProfile[AutoDetectionTargetKey] = autoDetectionTargetPopUp.selectedTag()
            currentProfile[SpaceCharacterKindKey] = spaceCharacterKindPopUp.selectedTag()
            currentProfile[FullwidthSpaceCharacterKindKey] = fullwidthSpaceCharacterKindPopUp.selectedTag()
            currentProfile[ReturnCharacterKindKey] = returnCharacterKindPopUp.selectedTag()
            currentProfile[TabCharacterKindKey] = tabCharacterKindPopUp.selectedTag()
            currentProfile[PageBoxKey] = pageBoxPopUp.selectedTag()
            currentProfile[DelayKey] = floatValue(of: delayTextField)
            currentProfile[LoopCountKey] = integerValue(of: loopCountTextField)
            currentProfile[ConvertYenMarkKey] = convertYenMarkMenuItem.state.rawValue
            currentProfile[RichTextKey] = richTextMenuItem.state.rawValue
            currentProfile[FlashInMovingKey] = flashInMovingCheckBox.state.rawValue
            currentProfile[HighlightContentKey] = highlightContentCheckBox.state.rawValue
            currentProfile[BeepKey] = beepCheckBox.state.rawValue
            currentProfile[FlashBackgroundKey] = flashBackgroundCheckBox.state.rawValue
            currentProfile[CheckBraceKey] = checkBraceCheckBox.state.rawValue
            currentProfile[CheckBracketKey] = checkBracketCheckBox.state.rawValue
            currentProfile[CheckSquareBracketKey] = checkSquareCheckBox.state.rawValue
            currentProfile[CheckParenKey] = checkParenCheckBox.state.rawValue
            currentProfile[AutoCompleteKey] = autoCompleteMenuItem.state.rawValue
            currentProfile[AutoIndentKey] = autoIndentMenuItem.state.rawValue
            currentProfile[ShowTabCharacterKey] = showTabCharacterCheckBox.state.rawValue
            currentProfile[ShowSpaceCharacterKey] = showSpaceCharacterCheckBox.state.rawValue
            currentProfile[ShowFullwidthSpaceCharacterKey] = showFullwidthSpaceCharacterCheckBox.state.rawValue
            currentProfile[ShowNewLineCharacterKey] = showNewLineCharacterCheckBox.state.rawValue
            if let storedFont = Self.presentFont(resolvedSourceFont()) {
                currentProfile[SourceFontNameKey] = storedFont.fontName
                currentProfile[SourceFontSizeKey] = storedFont.pointSize
            }
            currentProfile[PreambleKey] = preambleTextView.textStorage?.string ?? ""
            currentProfile[ImportedSourceFoldersKey] = importedSourceFolders
            currentProfile[SourceBodyKey] = sourceTextView.textStorage?.string ?? ""
            currentProfile[InputMethodKey] = directInputButton.state == .on ? InputMethod.direct.rawValue : InputMethod.fromFile.rawValue
            currentProfile[InputSourceFilePathKey] = inputSourceFileTextField.stringValue
            currentProfile[WorkingDirectoryTypeKey] = workInInputFileDirectoryCheckBox.state == .on ? WorkingDirectoryFile : WorkingDirectoryTmp

            let workingDirectoryType = currentProfile.integerForKey(WorkingDirectoryTypeKey)
            let inputMethod = currentProfile.integerForKey(InputMethodKey)
            if workingDirectoryType == WorkingDirectoryFile && inputMethod == InputMethod.fromFile.rawValue {
                currentProfile[WorkingDirectoryPathKey] = currentProfile.stringForKey(InputSourceFilePathKey)?.deletingLastPathComponent
            } else {
                currentProfile[WorkingDirectoryPathKey] = FileManager.default.tex2imgTemporaryDirectory.path
            }

            currentProfile[FillColorKey] = fillColorWell.color.serializedString
            currentProfile[LightThemeKey] = themeSettings.lightTitle
            currentProfile[DarkThemeKey] = themeSettings.darkTitle
            currentProfile[MakeatletterEnabledKey] = makeatletterEnabledCheckBox.state.rawValue
            currentProfile[HighlightFullwidthCharactersKey] = highlightFullwidthCharactersCheckBox.state.rawValue
            currentProfile[ColorPalleteColorKey] = colorPalleteColorWell.color.serializedString
        }

        switch encodingPopUpButton.selectedTag() {
        case EncodingTag.utf8.rawValue:
            currentProfile[EncodingKey] = PTEX_ENCODING_UTF8
        case EncodingTag.sjis.rawValue:
            currentProfile[EncodingKey] = PTEX_ENCODING_SJIS
        case EncodingTag.jis.rawValue:
            currentProfile[EncodingKey] = PTEX_ENCODING_JIS
        case EncodingTag.euc.rawValue:
            currentProfile[EncodingKey] = PTEX_ENCODING_EUC
        default:
            currentProfile[EncodingKey] = PTEX_ENCODING_NONE
        }

        return currentProfile
    }

    // MARK: - Templates

    private func addTemplateMenuItem(_ filename: String, atDirectory directory: String, to menu: NSMenu, at index: NSNumber?) {
        let fileManager = FileManager.default
        let fullPath = directory.appendingPathComponent(filename)

        if filename.pathExtension == "tex" {
            let title = filename.deletingPathExtension
            let menuItem = NSMenuItem(title: title, action: #selector(adoptPreambleTemplate(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.toolTip = fullPath
            if let index {
                menu.insertItem(menuItem, at: index.intValue)
            } else {
                menu.addItem(menuItem)
            }
        }

        if fileManager.isDirectory(atPath: fullPath) {
            let itemWithSubmenu = NSMenuItem(title: filename, action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            constructTemplatePopupRecursively(atDirectory: directory.appendingPathComponent(filename), parentMenu: submenu)
            itemWithSubmenu.submenu = submenu
            if let index {
                menu.insertItem(itemWithSubmenu, at: index.intValue)
            } else {
                menu.addItem(itemWithSubmenu)
            }
        }
    }

    private func constructTemplatePopup(_ sender: Any) {
        guard let menu = templatePopupButton.menu else { return }
        while menu.numberOfItems > 5 {
            menu.removeItem(at: 1)
        }

        let templateDirectoryPath = self.templateDirectoryPath
        guard let filenames = try? FileManager.default.contentsOfDirectory(atPath: templateDirectoryPath) else { return }
        for filename in filenames.reversed() {
            addTemplateMenuItem(filename, atDirectory: templateDirectoryPath, to: menu, at: 1)
        }
    }

    private func constructTemplatePopupRecursively(atDirectory directory: String, parentMenu menu: NSMenu) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for filename in files {
            addTemplateMenuItem(filename, atDirectory: directory, to: menu, at: nil)
        }
    }

    @IBAction func adoptPreambleTemplate(_ sender: Any) {
        // While the first launch searches the programs, the preamble keeps the template of the target it tries.
        if firstLaunchSearchRunning {
            NSSound.beep()
            return
        }
        let templatePath: String?
        if let menuItem = sender as? NSMenuItem {
            templatePath = menuItem.toolTip
        } else if let path = sender as? String {
            templatePath = path
        } else {
            return
        }

        guard let templatePath,
              let data = try? Data(contentsOf: URL(fileURLWithPath: templatePath)) else {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotReadErrorMsg", comment: ""), templatePath ?? ""))
            return
        }

        var detectedEncoding: UInt = 0
        guard let contents = String.stringWithAutoEncodingDetectionOfData(data, detectedEncoding: &detectedEncoding) else {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotReadErrorMsg", comment: ""), templatePath))
            return
        }

        let message = String(format: "%@\n\n%@", NSLocalizedString("resotrePreambleMsg", comment: ""), contents)
        if UtilityG.runConfirmPanel(message: message) {
            preambleTextView.replaceEntireContents(with: contents)
        }
    }

    private var templateDirectoryPath: String {
        let applicationSupportDirectoryPath = FileManager.default.applicationSupportDirectory ?? FileManager.default.temporaryDirectory.path
        return applicationSupportDirectoryPath.appendingPathComponent(templateDirectoryName)
    }

    @IBAction func restoreDefaultTemplates(_ sender: Any) {
        if UtilityG.runConfirmPanel(message: NSLocalizedString("restoreTemplatesConfirmationMsg", comment: "")) {
            restoreDefaultTemplatesLogic()
        }
    }

    private func restoreDefaultTemplatesLogic() {
        let fileManager = FileManager.default
        let templateDirectoryPath = self.templateDirectoryPath
        guard let originalTemplateDirectory = Bundle.main.path(forResource: templateDirectoryName, ofType: nil) else { return }

        if !fileManager.fileExists(atPath: templateDirectoryPath) {
            try? fileManager.createDirectory(atPath: templateDirectoryPath, withIntermediateDirectories: true)
        }

        if let files = try? fileManager.contentsOfDirectory(atPath: originalTemplateDirectory) {
            for file in files {
                let src = originalTemplateDirectory.appendingPathComponent(file)
                let dst = templateDirectoryPath.appendingPathComponent(file)
                try? fileManager.removeItem(atPath: dst)
                try? fileManager.copyItem(atPath: src, toPath: dst)
            }
        }
    }

    // MARK: - Lifecycle / notifications

    override func awakeFromNib() {
        ThemeLibrary.shared.prepare()
        buildSettingsWindow()
        // The output view is drawn in the theme's console colors: its selection, when it is not in use, as a window of the
        // theme's kind draws it (ThemeLayoutManager).
        outputTextView.textContainer?.replaceLayoutManager(ThemeLayoutManager())
        outputTextView.layoutManager?.allowsNonContiguousLayout = true
        addGoToErrorButton()
        // Long sources are laid out only where needed (TeXShop 5.60).
        sourceTextView.layoutManager?.allowsNonContiguousLayout = true
        preambleTextView.layoutManager?.allowsNonContiguousLayout = true

        userNotificationDelegate = UserNotificationDelegate()
        UNUserNotificationCenter.current().delegate = userNotificationDelegate

        observeNotification(forName: NSApplication.didBecomeActiveNotification, object: NSApp) { [weak self] _ in
            self?.showMainWindow()
        }
        observeNotification(forName: NSApplication.willTerminateNotification, object: NSApp) { [weak self] _ in
            self?.applicationWillTerminate()
        }
        observeNotification(forName: NSWindow.willCloseNotification, object: outputWindow) { [weak self] _ in
            self?.uncheckOutputWindowMenuItem()
        }
        observeNotification(forName: NSWindow.willCloseNotification, object: preambleWindow) { [weak self] _ in
            self?.uncheckPreambleWindowMenuItem()
        }
        observeNotification(forName: NSWindow.willCloseNotification, object: colorPalleteWindow) { [weak self] _ in
            self?.uncheckColorPalleteWindowMenuItem()
        }
        observeNotification(forName: NSWindow.willCloseNotification, object: mainWindow) { [weak self] _ in
            self?.closeOtherWindows()
        }
        observeNotification(forName: NSPopUpButton.willPopUpNotification, object: templatePopupButton) { [weak self] notification in
            self?.constructTemplatePopup(notification)
        }
        observeNotification(forName: NSWindow.didBecomeKeyNotification, object: mainWindow) { [weak self] notification in
            self?.otherWindowsDidBecomeKey(notification)
        }
        observeNotification(forName: NSWindow.didBecomeKeyNotification, object: outputWindow) { [weak self] notification in
            self?.otherWindowsDidBecomeKey(notification)
        }
        observeNotification(forName: NSWindow.didBecomeKeyNotification, object: preambleWindow) { [weak self] notification in
            self?.otherWindowsDidBecomeKey(notification)
        }
        observeNotification(forName: NSWindow.didBecomeKeyNotification, object: settingsWindowController.window) { [weak self] notification in
            self?.preferenceWindowDidBecomeKey(notification)
        }
        observeNotification(forName: SettingsWindowController.willCloseNotification, object: settingsWindowController) { [weak self] _ in
            self?.engineSearchGeneration += 1
        }
        // Back from System Settings, the lamps of the permissions show what was changed there.
        observeNotification(forName: NSApplication.didBecomeActiveNotification, object: NSApp) { [weak self] _ in
            self?.updatePermissionStatus(launchingSystemEvents: true)
        }
        // An application to control that starts or quits changes its lamp. The running applications are observed, not
        // the notifications of launching and quitting, which do not come for System Events (it has no Dock icon).
        runningApplicationsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, change in
            // The change may give the inserted and removed ones, or the lists before and after.
            let bundleIDs = Set(PrivacyPermission.automationApplications.flatMap(\.bundleIDs))
            func processes(_ applications: [NSRunningApplication]?) -> Set<Int32> {
                Set((applications ?? []).filter { bundleIDs.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier))
            }
            guard processes(change.oldValue) != processes(change.newValue) else { return }
            // Read again a little later: right after an application was killed, macOS 26 may say for a moment that none runs.
            for delay in [0.0, 1.0, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.updatePermissionStatus() }
            }
        }
        observeNotification(forName: NSWindow.didBecomeKeyNotification, object: colorPalleteWindow) { [weak self] notification in
            self?.colorPalleteWindowDidBecomeKey(notification)
        }

        for textField in [dpiTextField, leftMarginTextField, rightMarginTextField, topMarginTextField, bottomMarginTextField, numberOfCompilationTextField] {
            observeNotification(forName: NSControl.textDidChangeNotification, object: textField) { [weak self] notification in
                self?.refreshRelatedStepperValue(notification)
            }
        }
        observeNotification(forName: NSControl.textDidChangeNotification, object: tabWidthTextField) { [weak self] _ in
            guard let self, let tabWidthTextField = self.tabWidthTextField else { return }
            self.refreshTextView(tabWidthTextField)
        }
        observeNotification(forName: NSControl.textDidChangeNotification, object: outputFileTextField) { [weak self] _ in
            self?.outputFilePathChanged(nil)
        }

        outputFileTextField.stringValue = "\(NSHomeDirectory())/Desktop/equation.eps"
        closeColorPanel()
        closeFontPanel()
        lastActiveWindow = mainWindow

        colorPalleteColorWell.color = .red
        if let colorPalleteColorWell {
            colorPalleteColorSet(colorPalleteColorWell)
        }

        let fileManager = FileManager.default
        let bundleID = Bundle.main.object(forInfoDictionaryKey: "CFBundleIdentifier") as? String ?? ""
        let plistFile = "\(NSHomeDirectory())/Library/Preferences/\(bundleID).plist"
        var loadLastProfileSuccess = false

        if fileManager.fileExists(atPath: plistFile) {
            profileController.loadProfilesFromPlist()
            loadLastProfileSuccess = adoptProfileDuringLauching()
            profileController.removeProfileForName(autoSavedProfileName)
        }

        if !loadLastProfileSuccess {
            // The presets read are kept: only the current settings could not be restored.
            firstLaunchSetupPending = true
            // The first target for the language, with its template; the search may choose a later one (C2-1).
            let targetTitles = FirstLaunchTemplates.targetTags().compactMap { tag in autoDetectionTargetPopUp.itemArray.first { $0.tag == tag }?.title }
            if let first = targetTitles.first { autoDetectionTargetPopUp.selectItem(withTitle: first) }
            putBundledTemplateInPreamble(autoDetectionTargetPopUp.titleOfSelectedItem ?? "")
            // Until the search ends, the preamble shows the template but cannot be edited.
            preambleImportedDuringFirstLaunchSearch = false
            preambleTextView.isEditable = false
            firstLaunchSearchRunning = true
            searchProgramsLogic([
                "Title": NSLocalizedString("initSettingsMsg", comment: ""),
                "waitUntilDone": false,
                "Targets": targetTitles
            ])

            loadDefaultFont()
            makeatletterEnabledCheckBox.state = .on
            // What matched braces enclose is highlighted for new users (TeXShop 6.00). An earlier user's profile without
            // the value keeps it off, as before (adoptProfile).
            highlightContentCheckBox.state = .on
            UserDefaults.standard.set(true, forKey: "SUEnableAutomaticChecks")
            updateCheckSwitch.state = .on
            // The editors take the colors of the default themes (a profile that was read gave them its own).
            themeColorsChanged()
        }

        // A profile read without anything in it (an empty one saved automatically) gave the editors no colors.
        sourceTextView.applyThemeColors()
        preambleTextView.applyThemeColors()

        let completionPath = "~/Library/TeXShop/CommandCompletion/CommandCompletion.txt".expandingTildeInPath.standardizingPath
        if fileManager.fileExists(atPath: completionPath),
           let completionData = try? Data(contentsOf: URL(fileURLWithPath: completionPath)),
           var completionList = String(data: completionData, encoding: .utf8) {
            if !completionList.hasPrefix("\n") {
                completionList = "\n" + completionList
            }
            if !completionList.hasSuffix("\n") {
                completionList += "\n"
            }
            commandCompletionList = completionList
        }

        if !fileManager.fileExists(atPath: templateDirectoryPath) {
            restoreDefaultTemplatesLogic()
        }

        updateCUIToolStatus()
        preferencesChanged(self)
        outputFilePathChanged(self)
        observeSettingsChanges()
        saveSettingsOnChange()
    }

    private func updateCUIToolStatus() {
        if FileManager.default.fileExists(atPath: CUI_PATH) {
            cuiToolInstallButton.title = NSLocalizedString("Uninstall...", comment: "")
            cuiToolStatusView.image = NSImage(named: NSImage.statusAvailableName)
            cuiToolStatusTextField.stringValue = String(format: NSLocalizedString("Installed", comment: ""), CUI_PATH)
        } else {
            cuiToolInstallButton.title = NSLocalizedString("Install...", comment: "")
            cuiToolStatusView.image = NSImage(named: NSImage.statusUnavailableName)
            cuiToolStatusTextField.stringValue = NSLocalizedString("Not Installed", comment: "")
        }
    }

    private static func defaultSourceFont(size: CGFloat = SourceFont.defaultSize) -> NSFont? {
        presentFont(SourceFont.defaultFont(size: size))
    }

    /// NSFont is a class, so a value typed as non-optional can still be a null pointer. setFont: raises on that.
    /// Not inlined: the compiler would otherwise delete the check because the static type is non-optional.
    @inline(never)
    @_optimize(none)
    private static func presentFont(_ font: NSFont?) -> NSFont? { SourceFont.present(font) }

    /// How the source shows text, for the sample of a theme in Settings: the source font at its own size, how the
    /// source reads commands and the marker of tabs. The sample shows every highlight of a theme, whatever the settings
    /// of the editor.
    func themeSampleSettings() -> ThemeSampleSettings {
        ThemeSampleSettings(font: resolvedSourceFont(), atIsLetter: makeatletterEnabledCheckBox.state == .on, tabMarker: tabCharacter())
    }

    private func resolvedSourceFont() -> NSFont {
        if let font = Self.presentFont(sourceFont) { return font }
        if let font = Self.presentFont(Self.defaultSourceFont() ?? .systemFont(ofSize: 13)) {
            sourceFont = font
            return font
        }
        return .systemFont(ofSize: 13)
    }

    private func setTextViewFont(_ font: NSFont, on textView: NSTextView) {
        guard let font = Self.presentFont(font) ?? Self.presentFont(resolvedSourceFont()) else { return }
        textView.font = font
    }

    private func editorFont(from profile: Profile) -> NSFont {
        // A size that is not finite and positive makes no font.
        SourceFont.saved(name: profile.stringForKey(SourceFontNameKey), size: profile.positiveFiniteNumberForKey(SourceFontSizeKey))
    }

    private func loadDefaultFont() {
        guard let defaultFont = Self.defaultSourceFont() else { return }
        applySourceFont(defaultFont)
    }

    /// Shows `font` in Settings and gives it to the source, the preamble and the output.
    private func applySourceFont(_ font: NSFont) {
        guard let font = Self.presentFont(font) else { return }
        sourceFont = font
        setTextViewFont(font, on: sourceTextView)
        setTextViewFont(font, on: preambleTextView)
        setTextViewFont(font, on: outputTextView)
        setupFontTextField(font)
    }

    private func setupFontTextField(_ font: NSFont) {
        guard let font = Self.presentFont(font) else { return }
        fontTextField.stringValue = String(format: "%@ - %.1fpt", SourceFont.displayName(font), font.pointSize)
        fontTextField.toolTip = fontTextField.stringValue
        // Pressable unless the source has the default font at the default size already (TeXShop 6.01).
        fontDefaultButton?.isEnabled = !SourceFont.isDefault(font)
    }

    private func applicationWillTerminate() {
        // Quitting during a generation stops its commands as Abort does (at most 0.5 s), so that TeX and Ghostscript
        // do not go on after TeX2img.
        // A command that Abort has just begun to stop is stopped to the end too (its SIGKILL comes after 0.5 s).
        var commands: [(task: Process, group: pid_t)] = []
        if generationThreadRunning, let command = takeRunningCommand() {
            commands.append(command)
        }
        taskStateLock.lock()
        commands += stoppingCommands
        taskStateLock.unlock()
        for command in commands {
            Utility.stopCommand(command.task, group: command.group)
        }
        if NSColorPanel.sharedColorPanelExists {
            closeColorPanel()
        }
        if NSFontPanel.sharedFontPanelExists {
            closeFontPanel()
        }
        // Quitting saves the current settings also before the first launch's choice of programs, as TeX2img always did.
        firstLaunchSetupPending = false
        saveSettings()
    }

    // MARK: - Saving the settings

    /// Saves the settings now (with the presets), as the profile the next launch restores.
    func saveSettings() {
        save(settingsForSaving())
    }

    /// Until the first launch has chosen the programs to use, only the presets are saved (their changes are kept), not
    /// the current settings: the next launch is then a first launch again.
    private func save(_ settings: Profile) {
        if firstLaunchSetupPending {
            profileController.saveProfiles(withCurrentSettings: nil, named: autoSavedProfileName)
            return
        }
        profileController.saveProfiles(withCurrentSettings: settings, named: autoSavedProfileName)
        savedSettings = settings as NSDictionary
    }

    /// The current settings as they are saved. A number field being edited gives the number it shows (see
    /// integerValue(of:)); a source or preamble in the middle of an input method's conversion counts as it was
    /// when the conversion began, so that the next launch does not restore unconfirmed text as if it had been typed.
    private func settingsForSaving() -> Profile {
        readingSettingsForSaving = true
        defer { readingSettingsForSaving = false }
        var settings = currentProfile()
        for (view, key) in [(sourceTextView, SourceBodyKey), (preambleTextView, PreambleKey)] {
            if let view, view.hasMarkedText() { settings[key] = view.textBeforeConversion }
        }
        return settings
    }

    /// From the end of the launch on, the settings are saved as soon as they change, as TeXShop saves its preferences:
    /// within a short while of an event that may have changed them (a key, a click, a menu, a drop), when they differ
    /// from those saved last. Only events tell AppKit to update the windows, so an idle TeX2img does nothing.
    /// At the first launch, saving begins once the programs to use have been chosen (or the choice was put aside), so
    /// that a TeX2img stopped before then asks again at its next launch.
    private func saveSettingsOnChange() {
        savingSettingsOnChange = true
        if firstLaunchSetupPending { return }
        saveSettings()
    }

    private func observeSettingsChanges() {
        observeNotification(forName: NSApplication.didUpdateNotification, object: NSApp) { [weak self] _ in
            guard let self, self.savingSettingsOnChange, !self.firstLaunchSetupPending, !self.settingsCheckScheduled else { return }
            // Not put off by later events: a change is saved within the wait even while events go on. Also in modal
            // loops (alerts, sheets, panels) and while the mouse is tracked.
            self.settingsCheckScheduled = true
            self.perform(#selector(self.saveSettingsIfChanged), with: nil, afterDelay: Self.settingsSaveDelay,
                         inModes: [.common])
        }
    }

    /// The longest wait from an event to saving what it changed; events within it are saved together.
    static let settingsSaveDelay: TimeInterval = 0.3

    @objc private func saveSettingsIfChanged() {
        settingsCheckScheduled = false
        let current = settingsForSaving()
        if current as NSDictionary != savedSettings { save(current) }
    }

    /// The programs to use have been chosen at the first launch, or the choice was put aside: saving begins.
    private func firstLaunchSetupFinished() {
        guard firstLaunchSetupPending else { return }
        firstLaunchSetupPending = false
        if savingSettingsOnChange { saveSettings() }
    }

    /// A theme renamed in Settings: the saved profiles that name it for Light or Dark Mode name it by its new name, so
    /// that loading one of them later does not fall back to TeX2img's themes.
    func themeWasRenamed(from old: String, to new: String) {
        profileController?.renameTheme(from: old, to: new)
    }

    deinit {
        notificationObservers.forEach { NotificationCenter.default.removeObserver($0) }
        runningApplicationsObservation?.invalidate()
    }

    private func closeOtherWindows() {
        outputWindow.close()
        preambleWindow.close()
        settingsWindowController.close()
    }

    private func uncheckOutputWindowMenuItem() {
        outputWindowMenuItem.state = .off
    }

    private func uncheckPreambleWindowMenuItem() {
        preambleWindowMenuItem.state = .off
    }

    private func otherWindowsDidBecomeKey(_ notification: Notification) {
        lastActiveWindow = notification.object as? NSWindow
        closeColorPanel()
    }

    @IBAction func showMainWindow(_ sender: Any) {
        showMainWindow()
    }

    // MARK: - Import / Export

    private func analyzeContents(_ contents: String) -> [String] {
        var contents = contents
        if currentProfile().boolForKey(ConvertYenMarkKey) {
            contents = contents.replacingYenWithBackslash()
        }

        let pattern = "^(.*?)(?:\\r|\\n|\\r\\n)*(?:\\\\|¥)begin\\{document\\}(?:\\r|\\n|\\r\\n)*(.*)(?:\\\\|¥)end\\{document\\}"
        let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators)
        let range = NSRange(location: 0, length: contents.utf16.count)
        if let match = regex?.firstMatch(in: contents, options: [], range: range) {
            let preamble = contents.substring(with: match.range(at: 1)) + "\n"
            let body = contents.substring(with: match.range(at: 2)).deletingLastReturnCharacters() + "\n"
            return [preamble, body]
        }
        return ["", contents]
    }

    /// What reading a source puts in the preamble and the body; nil for a part that stays as it is.
    private func importedParts(_ contents: String) -> (preamble: String?, body: String?) {
        // Windows (CRLF) and old Mac (CR) line breaks become LF, as TeXShop does when opening a file.
        // \UTF commands that \UTF output wrote (TeX2img's embedded source, or a file saved by TeXShop) become
        // characters again, as TeXShop does when opening a file; \CID commands are kept.
        let contents = contents.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .stringByDecodingUTFCommandsForReading()
        let parts = analyzeContents(contents)
        return (parts[0].isEmpty ? nil : parts[0], parts[1].isEmpty ? nil : parts[1])
    }

    private func placeImportedSource(_ parts: (preamble: String?, body: String?)) {
        if let preamble = parts.preamble {
            preambleTextView.replaceEntireContents(with: preamble)
            preambleImportedDuringFirstLaunchSearch = true
        }
        if let body = parts.body {
            sourceTextView.replaceEntireContents(with: body)
        }
        if let directInputButton {
            sourceSettingChanged(directInputButton)
        }
    }

    private func rememberImportedSourceFolder(_ folder: String) {
        guard !folder.isEmpty, !importedSourceFolders.contains(folder) else { return }
        importedSourceFolders.append(folder)
    }

    private func stringEncoding(from option: String?) -> String.Encoding {
        guard let option else { return .utf8 }
        if option == PTEX_ENCODING_SJIS {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
        }
        if option == PTEX_ENCODING_EUC {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_JP.rawValue)))
        }
        if option == PTEX_ENCODING_JIS {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.ISO_2022_JP.rawValue)))
        }
        return .utf8
    }

    private func extractTeXSourceString(fromAnnotationOf document: PDFDocument?) -> String? {
        guard let document else { return nil }
        guard let page = document.page(at: 0) else {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("doesNotContainSource", comment: ""), document.description))
            return nil
        }
        let annotations = page.annotations
        for annotation in annotations where Utility.isTeX2imgAnnotation(annotation) {
            // CR alone too, as in reading a file: Ghostscript (the scaling of a vector image) writes the line breaks
            // of a note as CR.
            let contents = annotation.contents?.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") ?? ""
            return contents.substring(from: AnnotationHeader.count)
        }
        return nil
    }

    @discardableResult
    /// The source that TeX2img saved in the extended attribute of an image (always UTF-8), or nil.
    private func sourceInExtendedAttribute(of path: String) -> String? {
        let bufferLength = getxattr(path, eaKey, nil, 0, 0, 0)
        guard bufferLength > 0 else { return nil }
        var data = Data(count: bufferLength)
        let bytesRead = data.withUnsafeMutableBytes { buffer in
            getxattr(path, eaKey, buffer.baseAddress, bufferLength, 0, 0)
        }
        guard bytesRead > 0, bytesRead <= bufferLength else { return nil }
        data.removeSubrange(bytesRead..<data.count)
        return String(data: data, encoding: .utf8)
    }

    func importSource(fromFilePathOrPDFDocument input: Any, skipConfirm: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)

        var contents: String?
        var outputFilePath: String?
        var savedPath: String?

        if let inputPath = input as? String {
            let extensionLower = inputPath.pathExtension.lowercased()
            if extensionLower == "tex" {
                if let data = try? Data(contentsOf: URL(fileURLWithPath: inputPath)) {
                    var detectedEncoding: UInt = 0
                    contents = String.stringWithAutoEncodingDetectionOfData(data, detectedEncoding: &detectedEncoding,
                        url: URL(fileURLWithPath: inputPath), preferred: EncodingDetector.preferredEncoding(forKanji: currentProfile().stringForKey(EncodingKey)))
                }
                savedPath = inputPath
            } else if let source = sourceInExtendedAttribute(of: inputPath) {
                // The source saved in the extended attribute comes first; a PDF also keeps it in an annotation.
                contents = source
                outputFilePath = inputPath
            } else if extensionLower == "pdf" {
                let doc = PDFDocument(filePath: inputPath)
                contents = extractTeXSourceString(fromAnnotationOf: doc)
                if contents == nil {
                    UtilityG.runErrorPanel(message: String(format: NSLocalizedString("doesNotContainSource", comment: ""), inputPath))
                    return false
                }
                outputFilePath = inputPath
            } else {
                UtilityG.runErrorPanel(message: String(format: NSLocalizedString("doesNotContainSource", comment: ""), inputPath))
                return false
            }
        } else if let document = input as? PDFDocument {
            contents = extractTeXSourceString(fromAnnotationOf: document)
            if contents == nil {
                UtilityG.runErrorPanel(message: String(format: NSLocalizedString("doesNotContainSource", comment: ""), document.description))
                return false
            }
        } else {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("doesNotContainSource", comment: ""), String(describing: input)))
            return false
        }

        if let contents {
            // A source that turns shell escape on with a directive is always asked about, with a word on it (#99): it
            // may come from someone else's image. What is checked is what the generation will read: the preamble and
            // the body as they will be once the source is placed.
            let parts = importedParts(contents)
            let shellEscape = CompileDirectives.parse(preamble: parts.preamble ?? preambleTextView.string,
                                                      body: parts.body ?? sourceTextView.string).shellEscape
            var message = NSLocalizedString("overwriteContentsWarningMsg", comment: "")
            if shellEscape {
                message += "\n\n" + NSLocalizedString("shellEscapeDirectiveMsg", comment: "")
            }
            if (skipConfirm && !shellEscape) || UtilityG.runConfirmPanel(message: message) {
                if let inputPath = input as? String {
                    // The folder of the file as given and as it really is (a link to a file elsewhere, a linked folder).
                    [Utility.getFullPath(inputPath)?.deletingLastPathComponent,
                     DirectedProgramResolver.realPath(inputPath)?.deletingLastPathComponent].compactMap { $0 }
                        .forEach(rememberImportedSourceFolder)
                }
                placeImportedSource(parts)
                if let savedPath {
                    lastSavedPath = savedPath
                }
                if let outputFilePath {
                    outputFileTextField.stringValue = outputFilePath
                }
            }
        } else {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotReadErrorMsg", comment: ""), String(describing: input)))
            return false
        }
        return true
    }

    @IBAction func importSource(_ sender: Any) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true
        openPanel.allowsMultipleSelection = false
        openPanel.allowedContentTypes = importExtensions.compactMap { UTType(filenameExtension: $0) }
        openPanel.beginSheetModal(for: mainWindow) { returnCode in
            guard returnCode == .OK, let path = openPanel.url?.path else { return }
            // The panel is still on screen while this runs, and orderOut does not take it away: ask about
            // overwriting once it has gone, or the question shows it behind.
            DispatchQueue.main.async {
                _ = self.importSource(fromFilePathOrPDFDocument: path, skipConfirm: false)
            }
        }
    }

    @IBAction func exportSource(_ sender: Any) {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = ["tex"].compactMap { UTType(filenameExtension: $0) }
        savePanel.isExtensionHidden = false
        savePanel.canSelectHiddenExtension = true

        if let lastSavedPath {
            savePanel.nameFieldStringValue = lastSavedPath.lastPathComponent
            savePanel.directoryURL = URL(fileURLWithPath: lastSavedPath.deletingLastPathComponent)
        }

        savePanel.beginSheetModal(for: mainWindow) { returnCode in
            guard returnCode == .OK, let outputPath = savePanel.url?.path else { return }
            self.lastSavedPath = outputPath
            let preamble = self.preambleTextView.textStorage?.string ?? ""
            let body = self.sourceTextView.textStorage?.string ?? ""
            let contents = "\(preamble)\n\\begin{document}\n\(body)\n\\end{document}\n"
            let encoding = self.stringEncoding(from: self.currentProfile().stringForKey(EncodingKey))
            do {
                try EncodingDetector.textForSaving(contents, encoding: encoding).write(toFile: outputPath, atomically: true, encoding: encoding)
            } catch {
                // Once the panel has gone (see importSource).
                DispatchQueue.main.async {
                    UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotWriteErrorMsg", comment: ""), outputPath))
                }
            }
        }
    }

    func textViewDroppedFile(_ file: Any) {
        _ = importSource(fromFilePathOrPDFDocument: file, skipConfirm: false)
    }

    // MARK: - Color palette

    @IBAction func toggleColorPalleteWindow(_ sender: Any) {
        if colorPalleteWindow.isVisible {
            colorPalleteWindow.close()
        } else {
            colorPalleteWindowMenuItem.state = .on
            colorPalleteWindow.makeKeyAndOrderFront(nil)
            colorStyleMatrix.sendAction()
        }
    }

    @IBAction func colorPalleteColorSet(_ sender: Any) {
        guard colorPalleteWindow.isKeyWindow else { return }
        colorPalleteColorWell.saveColor(to: &lastColorDict)
        let color = colorPalleteColorWell.color

        var formatString: String?
        guard let (r, g, b) = color.rgbComponentsForColorCommand else { return }
        switch colorStyleMatrix.selectedTag() {
        case Int(COLOR_TAG):
            formatString = "\\color[rgb]{%lf,%lf,%lf}"
        case Int(TEXTCOLOR_TAG):
            formatString = "\\textcolor[rgb]{%lf,%lf,%lf}{}"
        case Int(COLORBOX_TAG):
            formatString = "\\colorbox[rgb]{%lf,%lf,%lf}{}"
        case Int(DEFINECOLOR_TAG):
            formatString = "\\definecolor{}{rgb}{%lf,%lf,%lf}"
        default:
            break
        }
        if let formatString {
            colorTextField.stringValue = String(format: formatString, r, g, b)
        }
    }

    @IBAction func insertColorCommand(_ sender: Any) {
        if lastActiveWindow == mainWindow {
            sourceTextView.insertText(withIndicator: colorTextField.stringValue)
        } else if lastActiveWindow == preambleWindow {
            preambleTextView.insertText(withIndicator: colorTextField.stringValue)
        }
    }

    private func uncheckColorPalleteWindowMenuItem() {
        colorPalleteWindowMenuItem.state = .off
        if NSColorPanel.sharedColorPanelExists {
            NSColorPanel.shared.orderOut(self)
        }
    }

    private func preferenceWindowDidBecomeKey(_ notification: Notification) {
        lastActiveWindow = notification.object as? NSWindow
        updatePermissionStatus(launchingSystemEvents: true)
        fillColorWell.restoreColor(from: lastColorDict)
    }

    private func colorPalleteWindowDidBecomeKey(_ notification: Notification) {
        colorPalleteColorWell.restoreColor(from: lastColorDict)
    }

    private func closeColorPanel() {
        fillColorWell.deactivate()
        themeSettings.wells.values.forEach { $0.deactivate() }
        colorPalleteColorWell.deactivate()
        NSColorPanel.shared.perform(#selector(NSColorPanel.orderOut(_:)), with: self, afterDelay: 0)
        fillColorWell.restoreColor(from: lastColorDict)
        colorPalleteColorWell.restoreColor(from: lastColorDict)
    }

    private func closeFontPanel() {
        NSFontPanel.shared.perform(#selector(NSFontPanel.orderOut(_:)), with: self, afterDelay: 0)
    }

    @IBAction private func dialogOk(_ sender: Any) {
        NSApp.stopModal(withCode: .OK)
    }

    @IBAction private func dialogCancel(_ sender: Any) {
        NSApp.stopModal(withCode: .cancel)
    }

    @IBAction func saveAsTemplate(_ sender: Any) {
        let dialogSize = NSSize(width: 340, height: 120)
        let dialog = NSWindow(contentRect: NSRect(origin: .zero, size: dialogSize),
                              styleMask: [.titled, .resizable],
                              backing: .buffered,
                              defer: false)
        dialog.setFrame(NSRect(origin: .zero, size: dialogSize), display: false)
        dialog.minSize = NSSize(width: 250, height: dialogSize.height)
        dialog.maxSize = NSSize(width: 10000, height: dialogSize.height)
        dialog.title = NSLocalizedString("saveCurrentPreambleAsTemplate", comment: "")

        let input = NSTextField(frame: NSRect(x: 17, y: 54, width: dialogSize.width - 40, height: 25))
        input.autoresizingMask = .width
        dialog.contentView?.addSubview(input)
        if let title = sender as? String {
            input.stringValue = title
        }

        let cancelButton = NSButton(frame: NSRect(x: dialogSize.width - 206, y: 12, width: 96, height: 32))
        cancelButton.title = NSLocalizedString("Cancel", comment: "")
        cancelButton.bezelStyle = .rounded
        cancelButton.autoresizingMask = .minXMargin
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(dialogCancel(_:))
        dialog.contentView?.addSubview(cancelButton)

        let okButton = NSButton(frame: NSRect(x: dialogSize.width - 110, y: 12, width: 96, height: 32))
        okButton.title = "OK"
        okButton.bezelStyle = .rounded
        okButton.autoresizingMask = .minXMargin
        okButton.keyEquivalent = "\r"
        okButton.target = self
        okButton.action = #selector(dialogOk(_:))
        dialog.contentView?.addSubview(okButton)

        let returnCode = NSApp.runModal(for: dialog)
        dialog.orderOut(self)

        guard returnCode == .OK else { return }
        let title = input.stringValue
        if title.isEmpty {
            saveAsTemplate(title)
            return
        }

        let filePath = templateDirectoryPath.appendingPathComponent(title.appendingPathExtension("tex") ?? title)
        if FileManager.default.fileExists(atPath: filePath),
           !UtilityG.runConfirmPanel(message: NSLocalizedString("profileOverwriteMsg", comment: "")) {
            saveAsTemplate(title)
            return
        }

        let preamble = preambleTextView.textStorage?.string ?? ""
        do {
            try preamble.write(toFile: filePath, atomically: false, encoding: .utf8)
        } catch {
            UtilityG.runErrorPanel(message: String(format: NSLocalizedString("cannotWriteErrorMsg", comment: ""), filePath))
        }
    }

    @IBAction func openTemplateDirectory(_ sender: Any) {
        Utility.openFolderInFinder(templateDirectoryPath)
    }

    @IBAction func openTempDir(_ sender: Any) {
        Utility.openFolderInFinder(FileManager.default.tex2imgTemporaryDirectory.path)
    }

    @IBAction func showPreferenceWindow(_ sender: Any) {
        if settingsWindowController.window?.isVisible != true {
            themeSettings.prepareForDisplay(dark: NSApp.isDarkMode)
            updateCheckSwitch.state = UserDefaults.standard.bool(forKey: "SUEnableAutomaticChecks") ? .on : .off
            updateCUIToolStatus()
        }
        settingsWindowController.show()
    }

    @IBAction func showProfilesWindow(_ sender: Any) {
        profileController.showProfileWindow()
    }

    @IBAction func sourceSettingChanged(_ sender: Any) {
        switch (sender as? NSView)?.tag {
        case Int(DIRECT_INPUT_TAG):
            directInputButton.state = .on
            inputSourceFileButton.state = .off
            sourceTextView.setEnabled(true as Bool)
            mainWindow.endEditing(for: inputSourceFileTextField)
            inputSourceFileTextField.isEnabled = false
            browseSourceFileButton.isEnabled = false
        case Int(INPUT_FILE_TAG):
            directInputButton.state = .off
            inputSourceFileButton.state = .on
            sourceTextView.setEnabled(false as Bool)
            inputSourceFileTextField.isEnabled = true
            browseSourceFileButton.isEnabled = true
        default:
            break
        }
    }

    @IBAction func showInputSourceFilePanel(_ sender: Any) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true
        openPanel.allowsMultipleSelection = false
        openPanel.allowedContentTypes = inputExtensions.compactMap { UTType(filenameExtension: $0) }
        openPanel.beginSheetModal(for: mainWindow) { returnCode in
            if returnCode == .OK {
                self.inputSourceFileTextField.stringValue = openPanel.url?.path ?? ""
            }
        }
    }

    @IBAction func showSavePanel(_ sender: Any) {
        let accessoryView = NSView(frame: NSRect(x: 0, y: 0, width: 270, height: 50))
        let popUpButton = NSPopUpButton(frame: NSRect(x: 130, y: 10, width: 120, height: 25))
        let titles = targetExtensions.map { $0.uppercased() }
        popUpButton.addItems(withTitles: titles)

        let label = NSTextField(frame: NSRect(x: 20, y: 15, width: 100, height: 18))
        label.stringValue = NSLocalizedString("Format", comment: "")
        label.alignment = .right
        label.isBordered = false
        label.isSelectable = false
        label.isEditable = false
        label.backgroundColor = .clear
        accessoryView.addSubview(popUpButton)
        accessoryView.addSubview(label)

        let savePanel = NSSavePanel()
        outputSavePanel = savePanel
        savePanel.allowedContentTypes = targetExtensions.compactMap { UTType(filenameExtension: $0) }
        savePanel.isExtensionHidden = false
        savePanel.canSelectHiddenExtension = false
        savePanel.accessoryView = accessoryView
        popUpButton.action = #selector(extensionPopUpButtonInSavePanelChanged(_:))
        popUpButton.target = self

        let defaultFilePath = outputFileTextField.stringValue
        let defaultExtensionUpper = extensionPopupButton.selectedItem?.title ?? "EPS"
        let defaultExtensionLower = defaultExtensionUpper.lowercased()
        savePanel.nameFieldStringValue = defaultFilePath.lastPathComponent.deletingPathExtension + ".\(defaultExtensionLower)"
        popUpButton.selectItem(withTitle: defaultExtensionUpper)
        savePanel.directoryURL = URL(fileURLWithPath: defaultFilePath.deletingLastPathComponent)

        savePanel.beginSheetModal(for: mainWindow) { returnCode in
            self.outputSavePanel = nil
            if returnCode == .OK, let path = savePanel.url?.path {
                self.outputFileTextField.stringValue = path
                self.outputFilePathChanged(nil)
            }
        }
    }

    @IBAction private func extensionPopUpButtonInSavePanelChanged(_ sender: NSPopUpButton) {
        guard let savePanel = outputSavePanel else { return }
        let oldName = savePanel.nameFieldStringValue
        let extensionLower = sender.selectedItem?.title.lowercased() ?? ""
        savePanel.nameFieldStringValue = oldName.deletingPathExtension.appendingPathExtension(extensionLower) ?? oldName
        if let type = UTType(filenameExtension: extensionLower) {
            savePanel.allowedContentTypes = [type] + savePanel.allowedContentTypes.filter { $0 != type }
        }
    }

    @IBAction func toggleMenuItem(_ sender: Any) {
        guard let menuItem = sender as? NSMenuItem else { return }
        menuItem.state = menuItem.state == .on ? .off : .on
        refreshTextView(sender)
    }

    @IBAction func refreshTextView(_ sender: Any) {
        tabWidthStepper.integerValue = tabWidthTextField.integerValue
        sourceTextView.refreshWordWrap()
        sourceTextView.colorizeText()
        sourceTextView.fixupTabs()
        preambleTextView.refreshWordWrap()
        preambleTextView.colorizeText()
        preambleTextView.fixupTabs()
    }

    /// Colors the whole text of both views again, so that no fullwidth color is left in lines out of view.
    @IBAction func fullwidthHighlightChanged(_ sender: Any?) {
        sourceTextView.colorizeEntireText()
        preambleTextView.colorizeEntireText()
    }

    @IBAction func tabWidthStepperPressed(_ sender: Any) {
        tabWidthTextField.integerValue = tabWidthStepper.integerValue
        refreshTextView(sender)
    }

    private func refreshRelatedStepperValue(_ notification: Notification) {
        guard let textField = notification.object as? NSTextField,
              let stepper = textField.target as? NSStepper else { return }
        // The number the text shows (a NumberField gives it without rewriting the text being typed).
        if textField.action == #selector(NSControl.takeFloatValueFrom(_:)) {
            stepper.doubleValue = textField.doubleValue
        } else {
            stepper.integerValue = textField.integerValue
        }
    }

    @IBAction func toggleOutputWindow(_ sender: Any) {
        if outputWindow.isVisible {
            outputWindow.close()
        } else {
            showOutputWindow()
        }
    }

    @IBAction func togglePreambleWindow(_ sender: Any) {
        if mainWindow.isInFullScreenMode {
            preambleWindow.makeKeyAndOrderFront(nil)
            preambleTextView.colorizeText()
            return
        }

        if preambleWindow.isVisible {
            preambleWindow.close()
        } else {
            preambleWindowMenuItem.state = .on
            let preambleWindowRect = preambleWindow.frame
            guard let screen = mainWindow.screen ?? NSScreen.main else { return }
            let preambleWindowNewOriginY = max(mainWindow.frame.minY, screen.visibleFrame.minY)
            let preambleWindowNewHeight = max(mainWindow.frame.maxY - preambleWindowNewOriginY, preambleWindow.minSize.height)

            var newRect = NSRect(x: mainWindow.frame.minX - preambleWindowRect.width,
                                 y: preambleWindowNewOriginY,
                                 width: preambleWindowRect.width,
                                 height: preambleWindowNewHeight)

            if screen.visibleFrame.minX <= newRect.minX {
                preambleWindow.setFrame(newRect, display: false)
            } else {
                newRect = NSRect(x: mainWindow.frame.maxX,
                                 y: preambleWindowNewOriginY,
                                 width: preambleWindowRect.width,
                                 height: preambleWindowNewHeight)
                if newRect.maxX <= screen.visibleFrame.maxX {
                    preambleWindow.setFrame(newRect, display: false)
                } else {
                    let newWidth = max(mainWindow.frame.maxX - screen.visibleFrame.minX - preambleWindow.frame.width - 1, mainWindow.minSize.width)
                    let newX = mainWindow.frame.maxX - newWidth
                    mainWindow.setFrame(NSRect(x: newX, y: mainWindow.frame.origin.y, width: newWidth, height: mainWindow.frame.height), display: true, animate: true)
                    newRect = NSRect(x: screen.visibleFrame.minX,
                                     y: preambleWindowNewOriginY,
                                     width: mainWindow.frame.minX - screen.visibleFrame.minX,
                                     height: preambleWindowNewHeight)
                    preambleWindow.setFrame(newRect, display: false)
                }
            }
            preambleWindow.makeKeyAndOrderFront(nil)
            preambleTextView.colorizeText()
        }
    }

    @IBAction func closeWindow(_ sender: Any) {
        NSApp.keyWindow?.close()
    }

    @IBAction func preferencesChanged(_ sender: Any) {
        updateSettingsDependencies()
    }

    @IBAction func showFontPanelOfSource(_ sender: Any) {
        let fontMgr = NSFontManager.shared
        fontMgr.target = self
        fontMgr.action = #selector(changeFont(_:))
        guard let font = Self.presentFont(resolvedSourceFont()), let panel = fontMgr.fontPanel(true) else { return }
        // The font manager converts the font of the source with what the panel changes (TeXShop 6.01).
        fontMgr.setSelectedFont(font, isMultiple: false)
        panel.setPanelFont(font, isMultiple: false)
        panel.makeKeyAndOrderFront(self)
        panel.isEnabled = true
    }

    @IBAction private func changeFont(_ sender: Any) {
        // The font of the source as the panel changes it: while the panel sends this, the manager's selectedFont is
        // still the font before the change (TeXShop 6.01 converts the font in use, too).
        guard let current = Self.presentFont(resolvedSourceFont()),
              let selected = Self.presentFont(NSFontManager.shared.convert(current)) else { return }
        let size = SourceFont.size(selected.pointSize)
        guard let font = size == selected.pointSize ? selected : Self.presentFont(NSFont(descriptor: selected.fontDescriptor, size: size)) else { return }
        applySourceFont(font)
        if let displayFont = NSFont(name: font.fontName, size: NSFont.systemFontSize) {
            setInvisibleCharacterFont(displayFont)
        }
    }

    /// Gives back the default font (SF Mono) at the default size, 13 points (TeXShop 6.01).
    @IBAction func restoreDefaultSourceFont(_ sender: Any) {
        guard let font = Self.defaultSourceFont(size: SourceFont.defaultSize) else { return }
        applySourceFont(font)
        if let displayFont = NSFont(name: font.fontName, size: NSFont.systemFontSize) {
            setInvisibleCharacterFont(displayFont)
        }
        // The Font panel shows the font again, while it is open for the source font. Not when another window has made
        // itself the panel's target.
        let manager = NSFontManager.shared
        if let panel = manager.fontPanel(false), panel.isVisible, manager.target === self {
            manager.setSelectedFont(font, isMultiple: false)
        }
    }

    @IBAction func colorSettingChanged(_ sender: Any) {
        guard settingsWindowController.window?.isKeyWindow == true, let well = sender as? NSColorWell else { return }
        well.saveColor(to: &lastColorDict)
        sourceTextView.refreshSelectionHighlighting()
        preambleTextView.refreshSelectionHighlighting()
        recolorOutputView()
    }

    /// Recolors the editors and the output window after a theme or its colors change. The highlights of brackets
    /// and enclosed contents stay, in the new colors, so that a theme can be adjusted while looking at them.
    func themeColorsChanged() {
        sourceTextView.recolorForThemeChange()
        preambleTextView.recolorForThemeChange()
        recolorOutputView()
    }

    /// After the themes were read again: recolors as themeColorsChanged when what an editor would be given now is not
    /// what it was given last (a theme file changed or repaired outside, a fixed color that became the system's).
    func themeColorsMayHaveChanged() {
        if sourceTextView.themeChangedSinceApplied() || preambleTextView.themeChangedSinceApplied() {
            themeColorsChanged()
        }
    }

    private func recolorOutputView() {
        let profile = currentProfile()
        refreshTextView(outputTextView,
                        foregroundColor: UtilityG.consoleForegroundColor(inProfile: profile),
                        backgroundColor: UtilityG.consoleBackgroundColor(inProfile: profile),
                        cursorColor: UtilityG.cursorColor(inProfile: profile))
    }

    /// Puts a template that TeX2img has in the preamble (the first launch's).
    private func putBundledTemplateInPreamble(_ templateName: String) {
        guard let originalTemplateDirectory = Bundle.main.path(forResource: templateDirectoryName, ofType: nil) else { return }
        let templatePath = originalTemplateDirectory.appendingPathComponent(templateName).appendingPathExtension("tex") ?? ""
        if let data = try? Data(contentsOf: URL(fileURLWithPath: templatePath)) {
            var detectedEncoding: UInt = 0
            if let contents = String.stringWithAutoEncodingDetectionOfData(data, detectedEncoding: &detectedEncoding) {
                preambleTextView.replaceEntireContents(with: contents)
            }
        }
    }

    /// The candidates of the first launch (C2-1): the targets are tried in order, and the first one with an engine whose
    /// kpsewhich finds every file of the template (and, through DVI, with a DVI driver) is taken, with the engines that
    /// passed only. When none passes, the first target's candidates, each with what was found about it.
    private static func firstLaunchCandidates(targets: [String], currentDirectories: [String], paths: [String], japanese: Bool)
        -> (target: String, candidates: [[EnginePathDiscovery.Candidate]]) {
        var checks = [String: FirstLaunchTemplates.Check]()
        func check(_ path: String, _ target: String) -> FirstLaunchTemplates.Check {
            let key = target + "\u{0}" + path
            if let known = checks[key] { return known }
            let result = FirstLaunchTemplates.check(engine: path, files: FirstLaunchTemplates.requiredFiles[target] ?? [],
                                                    alternatives: FirstLaunchTemplates.alternativeFiles[target] ?? [])
            checks[key] = result
            return result
        }
        func names(_ target: String) -> [String] {
            let programs = FirstLaunchTemplates.programs(ofTarget: target)
            return [programs.engine, programs.dviDriver ?? "dvipdfmx", "gs"]
        }
        for target in targets {
            let programs = FirstLaunchTemplates.programs(ofTarget: target)
            let engines = EnginePathDiscovery.candidates(program: programs.engine, paths: paths,
                                                         currentDirectory: currentDirectories[0],
                                                         accepts: { check($0, target) == .passed })
            guard !engines.isEmpty else { continue }
            var drivers = [EnginePathDiscovery.Candidate]()
            if let driver = programs.dviDriver {
                drivers = EnginePathDiscovery.candidates(program: driver, paths: paths, currentDirectory: currentDirectories[1])
                guard !drivers.isEmpty else { continue }
            } else {
                drivers = EnginePathDiscovery.candidates(program: "dvipdfmx", paths: paths, currentDirectory: currentDirectories[1])
            }
            let gs = EnginePathDiscovery.candidates(program: "gs", paths: paths, currentDirectory: currentDirectories[2])
            return (target, [engines, drivers, gs])
        }
        // None passed: the first target as the detection shows it, with what was found about each engine.
        let first = targets.first ?? ""
        let candidates = zip(names(first), currentDirectories).enumerated().map { index, pair in
            EnginePathDiscovery.candidates(program: pair.0, paths: paths, currentDirectory: pair.1).map { candidate -> EnginePathDiscovery.Candidate in
                guard index == 0 else { return candidate }
                var noted = candidate
                noted.note = FirstLaunchTemplates.note(for: check(candidate.path, first), japanese: japanese)
                return noted
            }
        }
        return (first, candidates)
    }

    func searchProgramsLogic(_ parameters: [String: Any]) {
        let initial = parameters["waitUntilDone"] as? Bool == false
        // At the first launch, the targets to try (C2-1); otherwise the target chosen in Settings.
        let firstLaunchTargets = initial ? parameters["Targets"] as? [String] : nil
        let startTemplateName = autoDetectionTargetPopUp.titleOfSelectedItem ?? ""
        guard let latexPathTextField, let dviDriverPathTextField, let gsPathTextField else { return }
        let fields = [latexPathTextField, dviDriverPathTextField, gsPathTextField]
        let snapshot = fields.map(\.stringValue)
        engineSearchGeneration += 1
        let generation = engineSearchGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let paths = EnginePathDiscovery.systemSearchPaths()
            let currentDirectories = snapshot.map { $0.programPath.deletingLastPathComponent }
            let found: (target: String, candidates: [[EnginePathDiscovery.Candidate]])
            if let firstLaunchTargets, !firstLaunchTargets.isEmpty {
                found = Self.firstLaunchCandidates(targets: firstLaunchTargets, currentDirectories: currentDirectories,
                                                   paths: paths, japanese: UtilityG.isJapaneseLanguage())
            } else {
                let programs = FirstLaunchTemplates.programs(ofTarget: startTemplateName)
                let names = [programs.engine, programs.dviDriver ?? "dvipdfmx", "gs"]
                found = (startTemplateName, zip(names, currentDirectories).map { name, directory in
                    EnginePathDiscovery.candidates(program: name, paths: paths, currentDirectory: directory)
                })
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard generation == self.engineSearchGeneration,
                      fields.map(\.stringValue) == snapshot,
                      self.autoDetectionTargetPopUp.titleOfSelectedItem == startTemplateName,
                      initial || self.settingsWindowController.window?.isVisible == true else {
                    // At the first launch, the paths were set otherwise meanwhile: there is nothing left to choose.
                    if initial { self.firstLaunchSearchEnded() }
                    return
                }
                // The first launch takes the target found, with its template, unless a source put its own preamble
                // in meanwhile: then the preamble and the target stay, and only the programs are chosen.
                if initial, found.target != startTemplateName, !self.preambleImportedDuringFirstLaunchSearch {
                    self.autoDetectionTargetPopUp.selectItem(withTitle: found.target)
                    self.putBundledTemplateInPreamble(found.target)
                }
                let templateName = self.autoDetectionTargetPopUp.titleOfSelectedItem ?? ""
                let candidates = found.candidates
                let programs = FirstLaunchTemplates.programs(ofTarget: found.target)
                let dviDriverName = programs.dviDriver ?? "dvipdfmx"
                let names = [programs.engine, dviDriverName, "gs"]
                let japanese = UtilityG.isJapaneseLanguage()
                let alert = NSAlert()
                alert.messageText = parameters["Title"] as? String ?? ""
                alert.informativeText = NSLocalizedString("Choose the path of each program to use.", comment: "")
                let view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 180))
                var menus: [NSPopUpButton] = []
                var noteLabels: [CandidateNoteLabel] = []
                for i in names.indices {
                    let y = CGFloat(2 - i) * 60
                    let label = NSTextField(labelWithString: names[i])
                    label.frame = NSRect(x: 0, y: y + 32, width: 600, height: 20)
                    label.lineBreakMode = .byTruncatingTail
                    view.addSubview(label)
                    let menu = NSPopUpButton(frame: NSRect(x: 0, y: y, width: 600, height: 30))
                    menu.addItems(withTitles: candidates[i].map(\.label))
                    // The newest release is selected, not a development build before it (TeXShop 6.00).
                    if !candidates[i].isEmpty { menu.selectItem(at: EnginePathDiscovery.preselectedIndex(candidates[i])) }
                    if candidates[i].isEmpty {
                        menu.addItem(withTitle: japanese ? "見つかりません" : "Not found")
                        menu.isEnabled = false
                    }
                    // When no path passed (the first launch), why the chosen path did not pass is also shown after the
                    // program's name: the pop-up cuts a long title at its end, where the reason is.
                    if candidates[i].contains(where: { !$0.note.isEmpty }) {
                        noteLabels.append(CandidateNoteLabel(label: label, name: names[i], notes: candidates[i].map(\.note), menu: menu))
                    }
                    menus.append(menu)
                    view.addSubview(menu)
                }
                alert.accessoryView = view
                alert.addButton(withTitle: japanese ? "適用" : "Apply")
                alert.addButton(withTitle: japanese ? "キャンセル" : "Cancel")
                let finish = { [weak self] (response: NSApplication.ModalResponse) in
                    // The sheet is still on screen while its completion handler runs: take it away before the
                    // preamble question, or it stays behind that alert until the question is answered.
                    alert.window.orderOut(nil)
                    // The labels follow their pop-ups until the window is closed.
                    withExtendedLifetime(noteLabels) {}
                    // Applied or put aside, the first launch's choice is over (after the paths, below).
                    defer { if initial { self?.firstLaunchSearchEnded() } }
                    guard let self, response == .alertFirstButtonReturn,
                          generation == self.engineSearchGeneration,
                          fields.map(\.stringValue) == snapshot,
                          self.autoDetectionTargetPopUp.titleOfSelectedItem == templateName else { return }
                    for i in names.indices {
                        let index = menus[i].indexOfSelectedItem
                        guard candidates[i].indices.contains(index) else { continue }
                        let path = candidates[i][index].path
                        guard EnginePathDiscovery.isExecutable(path) else { continue }
                        // A path with a space is kept in quotes, so that the shell and programPath read it whole.
                        fields[i].stringValue = path.quotingCommandPathIfNeeded() + (i == 1 ? (dviDriverName == "dvipdfmx" ? " -vv" : " -Ppdf") : "")
                    }
                    if !initial, let directory = Bundle.main.path(forResource: templateDirectoryName, ofType: nil) {
                        self.adoptPreambleTemplate(directory.appendingPathComponent(templateName).appendingPathExtension("tex") ?? "")
                    }
                }
                // A sheet, as in TeXShop: an alert of its own gives the keyboard to the window behind it each time one
                // of its pop-ups closes (macOS 27.2). Settings has the sheet; at the first launch, the main window.
                let parent = initial ? self.mainWindow : self.settingsWindowController.window
                if let parent, parent.isVisible, parent.attachedSheet == nil {
                    alert.beginSheetModal(for: parent, completionHandler: finish)
                } else {
                    finish(alert.runModal())
                }
            }
        }
    }

    /// The first launch's search of the programs is over (applied, put aside, or overtaken): the preamble can be
    /// edited again, in the text color of the theme (it was drawn as text that cannot be edited), and saving begins.
    private func firstLaunchSearchEnded() {
        firstLaunchSearchRunning = false
        preambleTextView.isEditable = true
        preambleTextView.applyThemeColors()
        firstLaunchSetupFinished()
    }

    @IBAction func searchPrograms(_ sender: Any) {
        searchProgramsLogic([
            "Title": NSLocalizedString("autoDetectionResult", comment: ""),
            "waitUntilDone": true
        ])

    }

    private func completeGenerationDidFinish(_ status: ExitStatus) {
        // After an abort the converter returns failures; the generation has already finished as aborted.
        taskStateLock.lock()
        let alreadyAborted = generationAborted && status != .aborted
        runningTask = nil
        taskKilled = false
        taskStateLock.unlock()
        if alreadyAborted { return }

        converter?.deleteTemporaryFiles()
        generateButton.title = NSLocalizedString("Generate", comment: "")
        generateButton.action = #selector(generate(_:))
        // The aborted conversion may still be on its way out; a new one starts after it has returned.
        generateButton.isEnabled = !generationThreadRunning
        generateMenuItem.isEnabled = !generationThreadRunning
        abortMenuItem.isEnabled = false

        if currentProfile().boolForKey(SendNotificationKey) {
            sendUserNotification(status: status)
        }
    }

    func generationDidFinish(_ status: ExitStatus) {
        performOnMainThread {
            self.completeGenerationDidFinish(status)
        }
    }

    private func printCurrentStatus(_ profile: Profile) {
        var output = ""
        output += "************************************\n  TeX2img settings\n************************************\n"
        output += "Version: \(profile.stringForKey(TeX2imgVersionKey) ?? "")\n"
        let outputFilePath = profile.stringForKey(OutputFileKey) ?? ""
        output += "Output file: \(outputFilePath)\n"
        let encoding = profile.stringForKey(EncodingKey) ?? ""
        let kanji = encoding == PTEX_ENCODING_NONE ? "" : " -kanji=\(encoding)"
        output += "LaTeX compiler: \(profile.stringForKey(LatexPathKey) ?? "") \(kanji)\n"
        output += "Auto detection of the number of compilation: "
        if profile.boolForKey(GuessCompilationKey) {
            output += "enabled\nThe maximal number of compilation: \(profile.integerForKey(NumberOfCompilationKey))\n"
        } else {
            output += "disabled\nThe number of compilation: \(profile.integerForKey(NumberOfCompilationKey))\n"
        }
        output += "DVI Driver: \(profile.stringForKey(DviDriverPathKey) ?? "")\n"
        output += "Ghostscript: \(profile.stringForKey(GsPathKey) ?? "")\nWorking directory: "
        if profile.integerForKey(WorkingDirectoryTypeKey) == WorkingDirectoryFile && profile.integerForKey(InputMethodKey) == InputMethod.fromFile.rawValue {
            output += profile.stringForKey(InputSourceFilePathKey)?.deletingLastPathComponent ?? ""
        } else {
            output += FileManager.default.tex2imgTemporaryDirectory.path
        }
        output += String(format: "\nResolution level: %.1f\n", profile.floatForKey(ResolutionKey))
        output += "DPI: \(profile.integerForKey(DPIKey))\n"
        let ext = outputFilePath.pathExtension
        let unit = profile.integerForKey(UnitKey) == PX_UNIT_TAG && ["png", "gif", "tiff"].contains(ext) ? "px" : "bp"
        output += "Left   margin: \(profile.integerForKey(LeftMarginKey))\(unit)\n"
        output += "Right  margin: \(profile.integerForKey(RightMarginKey))\(unit)\n"
        output += "Top    margin: \(profile.integerForKey(TopMarginKey))\(unit)\n"
        output += "Bottom margin: \(profile.integerForKey(BottomMarginKey))\(unit)\n"
        output += "Transparent: \(profile.boolForKey(TransparentKey) ? enabledLabel : disabledLabel)\n"
        output += "Background color: \(profile.colorForKey(FillColorKey)?.descriptionString ?? "")\n"
        if ext == "pdf" {
            output += "Text embedded PDF: \(profile.boolForKey(GetOutlineKey) ? disabledLabel : enabledLabel)\n"
        }
        if ext == "eps" {
            output += "Plain text EPS: \(profile.boolForKey(PlainTextKey) ? enabledLabel : disabledLabel)\n"
        }
        if ext == "svg" || ext == "svgz" {
            output += "Delete width and height attributes of SVG: \(profile.boolForKey(DeleteDisplaySizeKey) ? enabledLabel : disabledLabel)\n"
        }
        output += "Ignore nonfatal errors: \(profile.boolForKey(IgnoreErrorKey) ? enabledLabel : disabledLabel)\n"
        output += "Substitute \\UTF / \\CID for non-JIS X 0208 characters: \(profile.boolForKey(UtfExportKey) ? enabledLabel : disabledLabel)\n"
        output += "Conversion mode: \(profile.integerForKey(PriorityKey) == SPEED_PRIORITY_TAG ? "speed" : "quality") priority mode\n"
        output += "Send notification: \(profile.boolForKey(SendNotificationKey) ? enabledLabel : disabledLabel)\n"
        output += "Preview generated files: \(profile.boolForKey(PreviewKey) ? enabledLabel : disabledLabel)\n"
        output += "Delete temporary files: \(profile.boolForKey(DeleteTmpFileKey) ? enabledLabel : disabledLabel)\n"
        output += "Embed source into generated files: \(profile.boolForKey(EmbedSourceKey) ? enabledLabel : disabledLabel)\n"
        output += "Copy generated files to clipboard: \(profile.boolForKey(CopyToClipboardKey) ? enabledLabel : disabledLabel)\n"
        output += "Paste generated files into \(autoPasteDestinationPopUpButton.selectedItem?.title ?? ""): \(profile.boolForKey(AutoPasteKey) ? enabledLabel : disabledLabel)\n"
        if profile.boolForKey(EmbedInIllustratorKey) {
            output += "Embed generated files in Illustrator: enabled\nUngroup after embedding: \(profile.boolForKey(UngroupKey) ? enabledLabel : disabledLabel)\n"
        } else {
            output += "Embed generated files in Illustrator: disabled\n"
        }
        output += "************************************\n\n"
        appendOutputAndScroll(output, quiet: false)
    }

    private func generateImage() {
        var profile = currentProfile()
        profile[EpstopdfPathKey] = Bundle.main.path(forResource: "epstopdf", ofType: nil)
        profile[MudrawPathKey] = UtilityG.bundledToolPath("mudraw", in: "mupdf")
        profile[PdftopsPathKey] = UtilityG.bundledToolPath("pdftops", in: "pdftops")
        profile[QuietKey] = false
        profile[ControllerKey] = self

        converter = Converter.converter(withProfile: profile)
        resetPendingOutput()
        outputTextView.textStorage?.mutableString.setString("")
        errorOutputReader = nil
        if (InputMethod(rawValue: profile.integerForKey(InputMethodKey)) ?? .direct) == .direct {
            // TeX's working folder (Converter's workingDirectory), for the names of the files TeX opens.
            let workingDirectory = profile.integerForKey(WorkingDirectoryTypeKey) == WorkingDirectoryCurrent
                ? profile.stringForKey(WorkingDirectoryPathKey) ?? ""
                : FileManager.default.tex2imgTemporaryDirectory.path
            errorOutputReader = CompileErrorLocator.OutputReader(workingDirectory: workingDirectory) {
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && !isDirectory.boolValue
            }
        }
        printCurrentStatus(profile)

        let inputMethod = InputMethod(rawValue: profile.integerForKey(InputMethodKey)) ?? .direct
        let body = sourceTextView.textStorage?.string ?? ""
        resetErrorJump(input: inputMethod == .direct
            ? (profile.stringForKey(PreambleKey) ?? "", body, profile.boolForKey(UtfExportKey),
               stringEncoding(from: profile.stringForKey(EncodingKey)))
            : nil)
        switch inputMethod {
        case .direct:
            runGenerationThread { converter in converter?.compileAndConvert(withBody: body) }
        case .fromFile:
            let inputSourceFilePath = profile.stringForKey(InputSourceFilePathKey)?.standardizingPath ?? ""
            if FileManager.default.fileExists(atPath: inputSourceFilePath) {
                let ext = inputSourceFilePath.pathExtension
                if inputExtensions.contains(ext) {
                    runGenerationThread { converter in converter?.compileAndConvert(withInputPath: inputSourceFilePath) }
                } else {
                    UtilityG.runErrorPanel(message: String(format: NSLocalizedString("inputFileTypeErrorMsg", comment: ""), inputSourceFilePath))
                    generationDidFinish(.failed)
                }
            } else {
                UtilityG.runErrorPanel(message: String(format: NSLocalizedString("inputFileNotFoundErrorMsg", comment: ""), inputSourceFilePath))
                generationDidFinish(.failed)
            }
        }
    }

    private func runGenerationThread(_ work: @escaping (Converter?) -> Void) {
        generationThreadRunning = true
        DispatchQueue.global(qos: .userInitiated).async { [converter] in
            work(converter)
            DispatchQueue.main.async {
                self.generationThreadRunning = false
                if self.generateButton.action == #selector(self.generate(_:)) {
                    self.generateButton.isEnabled = true
                    self.generateMenuItem.isEnabled = true
                }
            }
        }
    }

    @IBAction func generate(_ sender: Any) {
        if generationThreadRunning { return }
        var valid = true
        let fields: [NSTextField] = [leftMarginTextField, rightMarginTextField, topMarginTextField, bottomMarginTextField, resolutionTextField, dpiTextField, numberOfCompilationTextField, tabWidthTextField]
        for label in fields {
            // The number shown (as held when the text shows it, not rounded to the digits shown).
            let shown = (label as? NumberField).map { $0.numberShown }
                ?? (label.formatter as? NumberFormatter)?.number(from: label.stringValue)
            guard label.formatter is NumberFormatter, let value = shown else {
                UtilityG.runErrorPanel(message: String(format: NSLocalizedString("formatErrorMsg", comment: ""), label.toolTip ?? ""))
                valid = false
                continue
            }
            let actionName = label.action.map { NSStringFromSelector($0) } ?? ""
            if actionName == "takeIntValueFrom:" {
                label.integerValue = value.intValue
            } else if actionName == "takeFloatValueFrom:" {
                label.floatValue = value.floatValue
            }
            if let action = label.action, let target = label.target {
                NSApp.sendAction(action, to: target, from: label)
            }
        }
        guard valid else { return }

        mainWindow.makeKey()
        if showOutputWindowCheckBox.state == .on {
            showOutputWindow()
        }
        resetTaskState()
        generateButton.title = NSLocalizedString("Abort", comment: "")
        generateButton.action = #selector(abortCompilation(_:))
        generateMenuItem.isEnabled = false
        abortMenuItem.isEnabled = true
        generateImage()
    }

    /// Marks the generation as stopped and takes the running command, for the caller to stop.
    private func takeRunningCommand() -> (task: Process, group: pid_t)? {
        taskStateLock.lock()
        defer { taskStateLock.unlock() }
        taskKilled = true
        let task = runningTask
        let group = runningGroup
        runningTask = nil
        runningGroup = 0
        return task.map { ($0, group) }
    }

    /// The places of the errors of the output in the preamble and the body (CompileErrorLocator), as TeXShop's
    /// Go to Error finds them; none when the last generation was not from the direct input.
    private func currentErrorTargets() -> [CompileErrorLocator.Target] {
        guard let input = errorJumpInput, let reader = errorOutputReader else { return [] }
        let locatorInput: CompileErrorLocator.Input
        if let cached = errorJumpLocatorInput {
            locatorInput = cached
        } else {
            let composed = CompileErrorLocator.composedSource(preamble: input.preamble, body: input.body).replacingYenWithBackslash()
            var sources = [composed]
            if input.utfExport {
                sources.append(composed.stringByReplacingUnicodeCharactersWithUTF(outputEncoding: input.encoding))
            }
            locatorInput = CompileErrorLocator.Input(preamble: input.preamble, body: input.body, sources: sources)
            errorJumpLocatorInput = locatorInput
        }
        return CompileErrorLocator.targets(for: reader.errorsSoFar(), input: locatorInput)
    }

    /// At the start of a generation: Go to Error starts from the first error of `input` (nil for a generation from
    /// a file), and the button is disabled until the output has an error in it.
    private func resetErrorJump(input: (preamble: String, body: String, utfExport: Bool, encoding: String.Encoding)?) {
        errorJumpIndex = 0
        errorJumpInput = input
        errorJumpLocatorInput = nil
        errorsOfButton = nil
        updateGoToErrorButton()
    }

    /// Enables the Go to Error button while the output has an error to go to. The places are found again whenever
    /// the errors read change, the line not yet ended included (its text may still grow).
    private func updateGoToErrorButton() {
        let errors = errorOutputReader?.errorsSoFar() ?? []
        guard errors != errorsOfButton else { return }
        errorsOfButton = errors
        goToErrorButton?.isEnabled = !errors.isEmpty && !currentErrorTargets().isEmpty
    }

    /// Selects the next error in the preamble or the body. Returns false when there is none.
    @discardableResult
    private func jumpToNextError() -> Bool {
        let targets = currentErrorTargets()
        guard !targets.isEmpty else { return false }
        // The index is kept as it is: output that comes during the generation adds errors after it.
        let target = targets[errorJumpIndex % targets.count]
        errorJumpIndex = errorJumpIndex % targets.count + 1

        let textView: NSTextView
        switch target.field {
        case .preamble:
            if !preambleWindow.isVisible {
                togglePreambleWindow(self)
            }
            preambleWindow.makeKeyAndOrderFront(nil)
            textView = preambleTextView
        case .body:
            mainWindow.makeKeyAndOrderFront(nil)
            textView = sourceTextView
        }
        textView.window?.makeFirstResponder(textView)
        let range = CompileErrorLocator.selection(for: target, in: textView.string)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        return true
    }

    /// Goes to the next error of the output in the preamble or the body, as TeXShop's Go to Error does
    /// (the menu item and the button of the output window). Beeps when there is none.
    @IBAction func goToError(_ sender: Any) {
        flushPendingOutputOnMainThread()
        if !jumpToNextError() {
            NSSound.beep()
        }
    }

    /// Puts the Go to Error button under the output, at the trailing side.
    private func addGoToErrorButton() {
        guard let contentView = outputWindow.contentView, let scrollView = outputTextView.enclosingScrollView else { return }
        let button = NSButton(title: NSLocalizedString("Go to Error", comment: ""), target: self, action: #selector(goToError(_:)))
        button.bezelStyle = .rounded
        button.isEnabled = false
        button.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(button)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            button.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
        ])
        goToErrorButton = button
    }

    @IBAction func abortCompilation(_ sender: Any) {
        guard let command = takeRunningCommand() else { return }
        taskStateLock.lock()
        stoppingCommands.append(command)
        taskStateLock.unlock()
        // SIGTERM, up to 0.5 s, then SIGKILL: off the main thread, which stays responsive.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            Utility.stopCommand(command.task, group: command.group)
            guard let self else { return }
            self.taskStateLock.lock()
            self.stoppingCommands.removeAll { $0.task === command.task }
            self.taskStateLock.unlock()
        }
    }

    @IBAction func extensionPopUpButtonChanged(_ sender: NSPopUpButton) {
        let ext = sender.selectedItem?.title.lowercased() ?? ""
        outputFileTextField.stringValue = outputFileTextField.stringValue.deletingPathExtension.appendingPathExtension(ext) ?? outputFileTextField.stringValue
    }

    @IBAction func outputFilePathChanged(_ sender: Any?) {
        let newExtension = outputFileTextField.stringValue.lastPathComponent.pathExtension
        if targetExtensions.contains(newExtension) {
            extensionPopupButton.selectItem(withTitle: newExtension.uppercased())
        }
    }

    @IBAction func openSystemPreferencePane(_ sender: Any) {
        NSWorkspace.shared.open(PrivacyPermission.automation.settingsURL)
    }

    @IBAction func openAccessibilityPreferencePane(_ sender: Any) {
        NSWorkspace.shared.open(PrivacyPermission.accessibility.settingsURL)
    }

    @IBAction func installCUITool(_ sender: Any) {
        let fileManager = FileManager.default
        let button = sender as? NSControl
        let finish: (String?) -> Void = { [weak self] errorMessage in
            button?.isEnabled = true
            if let errorMessage { UtilityG.runErrorPanel(message: errorMessage) }
            self?.updateCUIToolStatus()
        }
        if fileManager.fileExists(atPath: CUI_PATH) {
            let message = String(format: NSLocalizedString("Uninstall CUI Confirmation", comment: ""), CUI_PATH)
            if UtilityG.runConfirmPanel(message: message) {
                do {
                    try fileManager.removeItem(atPath: CUI_PATH)
                } catch {
                    button?.isEnabled = false
                    sudoCommand("/bin/rm", atDirectory: FileManager.default.temporaryDirectory.path, withArguments: [CUI_PATH], completion: finish)
                }
            }
        } else {
            let message = String(format: NSLocalizedString("Install CUI Confirmation", comment: ""), CUI_PATH)
            if UtilityG.runConfirmPanel(message: message) {
                let cuiInAppPath = Bundle.main.sharedSupportPath.map {
                    $0.appendingPathComponent("bin").appendingPathComponent("tex2img")
                } ?? ""
                do {
                    try fileManager.createSymbolicLink(atPath: CUI_PATH, withDestinationPath: cuiInAppPath)
                } catch {
                    let cuiDir = CUI_PATH.deletingLastPathComponent
                    // One command, so that the password is asked once (as in TeX2img 2.x).
                    let script = "mkdir -p \(cuiDir.quotingForShell()) && ln -sf \(cuiInAppPath.quotingForShell()) \(CUI_PATH.quotingForShell())"
                    button?.isEnabled = false
                    sudoCommand("/bin/sh", atDirectory: FileManager.default.temporaryDirectory.path, withArguments: ["-c", script], completion: finish)
                }
            }
        }
        updateCUIToolStatus()
    }

    @IBAction func invisibleCharacterKindChanged(_ sender: Any?) {
        sourceTextView.colorizeText()
        preambleTextView.colorizeText()
    }

    func spaceCharacter() -> String {
        spaceCharacterKindPopUp.titleOfSelectedItem ?? ""
    }

    func fullwidthSpaceCharacter() -> String {
        fullwidthSpaceCharacterKindPopUp.titleOfSelectedItem ?? ""
    }

    func returnCharacter() -> String {
        returnCharacterKindPopUp.titleOfSelectedItem ?? ""
    }

    func tabCharacter() -> String {
        tabCharacterKindPopUp.titleOfSelectedItem ?? ""
    }

    /// The marks of the invisible characters the source shows, in the theme's color for them.
    func invisibleMarkers() -> InvisibleMarkers {
        InvisibleMarkers(tab: showTabCharacterEnabled() ? tabCharacter() : nil,
                         newLine: showNewLineCharacterEnabled() ? returnCharacter() : nil,
                         fullwidthSpace: showFullwidthSpaceCharacterEnabled() ? fullwidthSpaceCharacter() : nil,
                         space: showSpaceCharacterEnabled() ? spaceCharacter() : nil, color: invisibleColor())
    }

    func showTabCharacterEnabled() -> Bool {
        showTabCharacterCheckBox.state == .on
    }

    func showNewLineCharacterEnabled() -> Bool {
        showNewLineCharacterCheckBox.state == .on
    }

    func showFullwidthSpaceCharacterEnabled() -> Bool {
        showFullwidthSpaceCharacterCheckBox.state == .on
    }

    func showSpaceCharacterEnabled() -> Bool {
        showSpaceCharacterCheckBox.state == .on
    }

    func invisibleColor() -> NSColor {
        ThemeLibrary.shared.color(.invisible, lightTitle: themeSettings.lightTitle, darkTitle: themeSettings.darkTitle, dark: NSApp.isDarkMode)
    }
}

/// The name of a program over its pop-up in the window of the paths, followed by why the chosen path did not pass
/// ("uplatex — jsarticle.clsがありません"), kept up to date as another path is chosen.
private final class CandidateNoteLabel: NSObject {
    private let label: NSTextField
    private let name: String
    private let notes: [String]

    init(label: NSTextField, name: String, notes: [String], menu: NSPopUpButton) {
        self.label = label
        self.name = name
        self.notes = notes
        super.init()
        menu.target = self
        menu.action = #selector(chosen(_:))
        chosen(menu)
    }

    @objc func chosen(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        let note = notes.indices.contains(index) ? notes[index] : ""
        label.stringValue = note.isEmpty ? name : "\(name) — \(note)"
    }
}
