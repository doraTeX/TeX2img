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
    /// ones running (procNotFound when none runs); one that is not allowed wins, then one that is not known.
    static func alternativesResult(_ results: [Int32]) -> Int32 {
        let running = results.filter { $0 != -600 }
        return running.first { $0 == -1743 || $0 == -1744 } ?? running.first { $0 != 0 } ?? running.first ?? -600
    }

    /// The status of Automation for the result of AEDeterminePermissionToAutomateTarget for an application.
    static func automationStatus(_ result: Int32) -> PermissionStatus {
        switch result {
        case 0: return .allowed
        // errAEEventNotPermitted: refused; errAEEventWouldRequireUserConsent: not allowed yet.
        case -1743, -1744: return .notAllowed
        // procNotFound: an application that is not running cannot be asked.
        case -600: return .notRunning
        default: return .unknown
        }
    }
}

/// Reads the permission to control each application for the lamps of Settings. An application may never answer (Word that
/// was not running, on macOS 27), so one that is not running is not asked, each of the others is asked on a thread of its
/// own, and one that has not answered yet is not asked again meanwhile. Used on the main thread.
final class AutomationStatusReader {
    private let applications: [[String]]
    private let isRunning: (String) -> Bool
    private let ask: (String) -> Int32
    private let show: (Int, PermissionStatus) -> Void
    private var statuses: [Int: PermissionStatus] = [:]
    private var asking: Set<Int> = []
    private var askAgain: Set<Int> = []

    /// applications: the bundle identifiers of each; ask: the result of AEDeterminePermissionToAutomateTarget, called on
    /// other threads; show: the lamp of the application at an index, called on the main thread.
    init(applications: [[String]], isRunning: @escaping (String) -> Bool, ask: @escaping (String) -> Int32,
         show: @escaping (Int, PermissionStatus) -> Void) {
        self.applications = applications
        self.isRunning = isRunning
        self.ask = ask
        self.show = show
    }

    func read() {
        applications.indices.forEach(read)
    }

    private func read(_ index: Int) {
        let running = applications[index].filter(isRunning)
        if running.isEmpty {
            update(index, .notRunning)
        } else if statuses[index] == nil || statuses[index] == .notRunning {
            update(index, .unknown)
        }
        guard !asking.contains(index) else {
            askAgain.insert(index)
            return
        }
        guard !running.isEmpty else { return }
        asking.insert(index)
        let ask = ask
        Thread.detachNewThread { [weak self] in
            let result = PrivacyPermission.alternativesResult(running.map(ask))
            DispatchQueue.main.async { self?.answered(index, result) }
        }
    }

    private func answered(_ index: Int, _ result: Int32) {
        asking.remove(index)
        // What changed meanwhile may have changed the answer.
        if askAgain.remove(index) != nil {
            read(index)
        } else {
            update(index, applications[index].contains(where: isRunning) ? PrivacyPermission.automationStatus(result) : .notRunning)
        }
    }

    private func update(_ index: Int, _ status: PermissionStatus) {
        statuses[index] = status
        show(index, status)
    }
}

/// A lamp of Settings for a permission.
enum PermissionStatus: Equatable {
    case allowed
    case notAllowed
    /// Not known now: the application to control is not running.
    case notRunning
    /// The application did not answer.
    case unknown
}
