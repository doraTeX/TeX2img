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

    /// The applications that pasting into the destination of this tag (that of the pop-up of Settings) controls. Each is
    /// a list of the bundle identifiers that the name in the script may open: Pages, Numbers and Keynote of Creator
    /// Studio have identifiers of their own, and the older ones those of iWork.
    static func pasteBundleIDs(destination: Int) -> [[String]] {
        let destinations: [Int: [String]] = [1: ["com.microsoft.Word"], 2: ["com.microsoft.Powerpoint"],
                                             3: ["com.apple.Pages", "com.apple.iWork.Pages"],
                                             4: ["com.apple.Numbers", "com.apple.iWork.Numbers"],
                                             5: ["com.apple.Keynote", "com.apple.iWork.Keynote"]]
        guard let destination = destinations[destination] else { return [] }
        return [destination, [systemEventsBundleID]]
    }

    /// The applications that the settings turned on control: pasting (nil when it is off) and placing in Illustrator.
    static func automationTargets(pasteDestination: Int?, placesInIllustrator: Bool) -> [[String]] {
        (pasteDestination.map(pasteBundleIDs(destination:)) ?? []) + (placesInIllustrator ? [[illustratorBundleID]] : [])
    }

    /// The result of AEDeterminePermissionToAutomateTarget for an application that has several identifiers: that of the
    /// ones running (procNotFound when none runs); one that is not allowed wins, then one that is not known.
    static func alternativesResult(_ results: [Int32]) -> Int32 {
        let running = results.filter { $0 != -600 }
        return running.first { $0 == -1743 || $0 == -1744 } ?? running.first { $0 != 0 } ?? running.first ?? -600
    }

    /// The status of Automation for the results of AEDeterminePermissionToAutomateTarget for each application; nil when
    /// no application is controlled. An application that is not running cannot be asked (procNotFound): unknown.
    static func automationStatus(_ results: [Int32]) -> PermissionStatus? {
        guard !results.isEmpty else { return nil }
        // errAEEventNotPermitted: refused; errAEEventWouldRequireUserConsent: not allowed yet.
        if results.contains(where: { $0 == -1743 || $0 == -1744 }) { return .notAllowed }
        return results.allSatisfy { $0 == 0 } ? .allowed : .unknown
    }
}

/// A lamp of Settings for a permission.
enum PermissionStatus: Equatable {
    case allowed
    case notAllowed
    /// Not known now: an application to control is not running.
    case unknown
}
