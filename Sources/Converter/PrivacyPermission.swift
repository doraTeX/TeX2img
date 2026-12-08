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
}
