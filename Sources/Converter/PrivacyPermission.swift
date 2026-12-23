import Foundation

/// A permission of Privacy & Security in System Settings that an AppleScript failed for lack of.
/// Foundation only, so that the GUI, the CLI and TeX2eps can share it.
enum PrivacyPermission: Equatable {
    /// Automation: controlling another application with Apple events.
    case automation
    /// Accessibility: sending keystrokes with System Events.
    case accessibility

    /// The permission that an AppleScript error number says is missing, or nil when the error is not about a permission.
    init?(appleScriptErrorNumber number: Int) {
        switch number {
        case -1743: // errAEEventNotPermitted: the user did not allow this application to control the target.
            self = .automation
        case 1002, // System Events: not allowed to send keystrokes.
             -25211: // kAXErrorAPIDisabled: assistive access is not allowed.
            self = .accessibility
        default:
            return nil
        }
    }

    /// The permission that the error information of NSAppleScript.executeAndReturnError says is missing, with the
    /// application that could not be controlled when the error names one; nil when the error is not about a permission.
    static func from(appleScriptError errorInfo: NSDictionary?) -> (permission: PrivacyPermission, appName: String?)? {
        guard let number = (errorInfo?[NSAppleScript.errorNumber] as? NSNumber)?.intValue,
              let permission = PrivacyPermission(appleScriptErrorNumber: number) else { return nil }
        let appName = (errorInfo?[NSAppleScript.errorAppName] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (permission, appName)
    }

    /// The page of System Settings that turns the permission on.
    var settingsURL: URL {
        switch self {
        case .automation:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        }
    }

    /// The Notifications page of System Settings. The identifier of the macOS 12 pane, which later versions still open.
    static let notificationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!

    // MARK: Status shown in Settings

    /// The application that sends the keystrokes of pasting.
    static let systemEventsBundleID = "com.apple.systemevents"
    /// The application that places generated files.
    static let illustratorBundleID = "com.adobe.illustrator"

    /// The applications that pasting and placing control, in the order of the rows of Settings. Each has the bundle
    /// identifiers that its name in the scripts may open: Pages, Numbers and Keynote of Creator Studio have identifiers of
    /// their own, and the older ones those of iWork.
    static let automationApplications: [(name: String, bundleIDs: [String])] = [
        ("Microsoft Word", ["com.microsoft.Word"]),
        ("Microsoft PowerPoint", ["com.microsoft.Powerpoint"]),
        ("Pages", ["com.apple.Pages", "com.apple.iWork.Pages"]),
        ("Numbers", ["com.apple.Numbers", "com.apple.iWork.Numbers"]),
        ("Keynote", ["com.apple.Keynote", "com.apple.iWork.Keynote"]),
        ("Adobe Illustrator", [illustratorBundleID]),
        ("System Events", [systemEventsBundleID]),
    ]

    /// The versions of the application that its name in a script may open: those that run, or else those installed. All of
    /// them when none is installed, so that the permission for another application is not taken for one for this.
    static func bundleIDs(of appName: String, isRunning: (String) -> Bool, isInstalled: (String) -> Bool) -> [String] {
        let all = automationApplications.first { $0.name == appName }?.bundleIDs ?? []
        let running = all.filter(isRunning)
        let candidates = running.isEmpty ? all.filter(isInstalled) : running
        return candidates.isEmpty ? all : candidates
    }

    /// The versions that keystrokes to the application go to: the one in front, or else those of bundleIDs(of:).
    static func keystrokeTargets(of appName: String, frontmost: String?, isRunning: (String) -> Bool, isInstalled: (String) -> Bool) -> [String] {
        if let frontmost, automationApplications.contains(where: { $0.name == appName && $0.bundleIDs.contains(frontmost) }) { return [frontmost] }
        return bundleIDs(of: appName, isRunning: isRunning, isInstalled: isInstalled)
    }

    /// The result of AEDeterminePermissionToAutomateTarget for an application of which several may run: that of the
    /// ones running (procNotFound when none runs); one that macOS can still ask the user about wins, then one refused, then one that is not known.
    static func alternativesResult(_ results: [Int32]) -> Int32 {
        let running = results.filter { $0 != -600 }
        return running.first { $0 == -1744 } ?? running.first { $0 == -1743 } ?? running.first { $0 != 0 } ?? running.first ?? -600
    }

    /// The process as the target of AEDeterminePermissionToAutomateTarget, to be disposed of.
    static func address(of process: Int32) -> AEAddressDesc? {
        var address = AEAddressDesc()
        var process = process
        return AECreateDesc(DescType(typeKernelProcessID), &process, MemoryLayout.size(ofValue: process), &address) == noErr ? address : nil
    }

    /// The status of Automation for the result of AEDeterminePermissionToAutomateTarget for an application.
    static func automationStatus(_ result: Int32) -> PermissionStatus {
        switch result {
        case 0: return .allowed
        // errAEEventNotPermitted: refused.
        case -1743: return .notAllowed
        // errAEEventWouldRequireUserConsent: macOS has not asked the user yet, and System Settings does not list TeX2img.
        case -1744: return .notRequested
        // procNotFound: an application that is not running cannot be asked.
        case -600: return .notRunning
        default: return .unknown
        }
    }
}

/// Reads the permission to control each application for the lamps of Settings. A process may never answer, so each is asked
/// on a thread of its own, and one that does not answer in time is not known; the others show theirs. A process is not
/// asked again until it answers. Used on the main thread.
final class AutomationStatusReader {
    /// The result of a process that has not answered.
    private static let notAnswered: Int32 = 1

    private let applications: [[String]]
    private let processes: (String) -> [Int32]
    private let ask: (Int32) -> Int32
    private let patience: TimeInterval
    private let show: (Int, PermissionStatus) -> Void
    // By bundle identifier.
    private var running: [String: [Int32]] = [:]
    // By process.
    private var results: [Int32: Int32] = [:]
    private var questions: [Int32: Int] = [:]
    private var askAgain: Set<Int32> = []
    private var lastNumber = 0
    private var shown: [Int: PermissionStatus] = [:]

    /// applications: the bundle identifiers of each lamp; processes: the process identifiers of those that run; ask: the
    /// result of AEDeterminePermissionToAutomateTarget, called on other threads; patience: how long a lamp keeps its last
    /// status without an answer; show: the lamp of the application at an index, called on the main thread.
    init(applications: [[String]], processes: @escaping (String) -> [Int32], ask: @escaping (Int32) -> Int32,
         patience: TimeInterval = 3, show: @escaping (Int, PermissionStatus) -> Void) {
        self.applications = applications
        self.processes = processes
        self.ask = ask
        self.patience = patience
        self.show = show
    }

    func read() {
        applications.joined().forEach(read)
        showChanges()
    }

    /// The processes of the application at the index that macOS has not asked the user about yet.
    func notRequestedProcesses(at index: Int) -> [Int32] {
        applications[index].flatMap { bundleID in processes(bundleID).filter { running[bundleID]?.contains($0) == true && results[$0] == -1744 } }
    }

    private func read(_ bundleID: String) {
        update(bundleID)
        for process in running[bundleID] ?? [] {
            if questions[process] == nil {
                question(process, of: bundleID)
            } else {
                askAgain.insert(process)
            }
        }
    }

    /// Takes the processes that run now, and forgets the results of those that quit. Returns the ones that are new.
    @discardableResult
    private func update(_ bundleID: String) -> [Int32] {
        let before = running[bundleID] ?? [], now = processes(bundleID)
        for process in before where !now.contains(process) {
            results[process] = nil
        }
        running[bundleID] = now
        return now.filter { !before.contains($0) }
    }

    private func question(_ process: Int32, of bundleID: String) {
        lastNumber += 1
        let number = lastNumber
        questions[process] = number
        let ask = ask
        Thread.detachNewThread { [weak self] in
            let result = ask(process)
            DispatchQueue.main.async { self?.answered(process, of: bundleID, result) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, self.questions[process] == number else { return }
            self.results[process] = nil
            self.showChanges()
        }
    }

    private func answered(_ process: Int32, of bundleID: String, _ result: Int32) {
        questions[process] = nil
        for new in update(bundleID) where new != process && questions[new] == nil {
            question(new, of: bundleID)
        }
        // What changed meanwhile may have changed the answer.
        let again = askAgain.remove(process) != nil
        if running[bundleID]?.contains(process) == true {
            if again {
                question(process, of: bundleID)
            } else {
                results[process] = result
            }
        }
        showChanges()
    }

    private func showChanges() {
        for (index, bundleIDs) in applications.enumerated() {
            let answers = bundleIDs.flatMap { running[$0] ?? [] }.map { results[$0] ?? Self.notAnswered }
            let status = PrivacyPermission.automationStatus(PrivacyPermission.alternativesResult(answers))
            if shown[index] != status {
                shown[index] = status
                show(index, status)
            }
        }
    }
}

/// A lamp of Settings for a permission.
enum PermissionStatus: Equatable {
    case allowed
    case notAllowed
    /// macOS has not asked the user yet.
    case notRequested
    /// Not known now: the application to control is not running.
    case notRunning
    /// The application did not answer.
    case unknown
}
