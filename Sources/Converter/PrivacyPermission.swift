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

    /// The result of AEDeterminePermissionToAutomateTarget for an application that has several identifiers: that of the
    /// ones running (procNotFound when none runs); one that macOS can still ask the user about wins, then one refused, then one that is not known.
    static func alternativesResult(_ results: [Int32]) -> Int32 {
        let running = results.filter { $0 != -600 }
        return running.first { $0 == -1744 } ?? running.first { $0 == -1743 } ?? running.first { $0 != 0 } ?? running.first ?? -600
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

/// Reads the permission to control each application for the lamps of Settings. An application may never answer (Word that
/// was not running, on macOS 27), so one that is not running is not asked, each of the others is asked on a thread of its
/// own, and one that does not answer in time is not checked. The same process is not asked again until it answers; one
/// opened anew is, and the answer to the older question is not used. Used on the main thread.
final class AutomationStatusReader {
    private struct Question: Equatable {
        let number: Int
        let processes: Set<Int32>
    }

    /// The result of an application that has not answered.
    private static let notAnswered: Int32 = 1

    private let applications: [[String]]
    private let processes: (String) -> [Int32]
    private let ask: (String) -> Int32
    private let patience: TimeInterval
    private let show: (Int, PermissionStatus) -> Void
    // By bundle identifier.
    private var results: [String: Int32] = [:]
    private var questions: [String: Question] = [:]
    private var askAgain: Set<String> = []
    private var lastNumber = 0
    private var shown: [Int: PermissionStatus] = [:]

    /// applications: the bundle identifiers of each lamp; processes: the process identifiers of those that run; ask: the
    /// result of AEDeterminePermissionToAutomateTarget, called on other threads; patience: how long a lamp keeps its last
    /// status without an answer; show: the lamp of the application at an index, called on the main thread.
    init(applications: [[String]], processes: @escaping (String) -> [Int32], ask: @escaping (String) -> Int32,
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

    private func read(_ bundleID: String) {
        let running = Set(processes(bundleID))
        if let question = questions[bundleID] {
            // The list of the running applications may be empty for a moment: the question is kept for the same process.
            if running.isEmpty {
                results[bundleID] = -600
                return
            }
            if question.processes == running {
                askAgain.insert(bundleID)
                if results[bundleID] == -600 { results[bundleID] = Self.notAnswered }
                return
            }
            questions[bundleID] = nil
            askAgain.remove(bundleID)
            results[bundleID] = Self.notAnswered
        }
        guard !running.isEmpty else {
            results[bundleID] = -600
            return
        }
        if results[bundleID] == nil || results[bundleID] == -600 {
            results[bundleID] = Self.notAnswered
        }
        lastNumber += 1
        let question = Question(number: lastNumber, processes: running)
        questions[bundleID] = question
        let ask = ask
        Thread.detachNewThread { [weak self] in
            let result = ask(bundleID)
            DispatchQueue.main.async { self?.answered(bundleID, question, result) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, self.questions[bundleID] == question, self.results[bundleID] != -600 else { return }
            self.results[bundleID] = Self.notAnswered
            self.showChanges()
        }
    }

    private func answered(_ bundleID: String, _ question: Question, _ result: Int32) {
        guard questions[bundleID] == question else { return }
        questions[bundleID] = nil
        // What changed meanwhile may have changed the answer.
        if askAgain.remove(bundleID) != nil || Set(processes(bundleID)) != question.processes {
            read(bundleID)
        } else {
            results[bundleID] = result
        }
        showChanges()
    }

    private func showChanges() {
        for (index, bundleIDs) in applications.enumerated() {
            let status = PrivacyPermission.automationStatus(PrivacyPermission.alternativesResult(bundleIDs.map { results[$0] ?? Self.notAnswered }))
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
