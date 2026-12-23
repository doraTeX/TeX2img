import AppKit
import Foundation

class UtilityG: NSObject {
    static func runOkPanel(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func runErrorPanel(message: String) {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Error", comment: "")
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func runWarningPanel(message: String) {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Warning", comment: "")
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Says that a permission is missing, with a button that goes on to allow it: by default, one for System Settings.
    static func runPermissionPanel(message: String, information: String, button: String = NSLocalizedString("Open System Settings", comment: ""), action: () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = information
        alert.alertStyle = .warning
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "OK")
        if alert.runModal() == .alertFirstButtonReturn {
            action()
        }
    }

    static func runConfirmPanel(message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Confirm", comment: "")
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func isJapaneseLanguage() -> Bool {
        struct Cache {
            static let value: Bool = {
                guard let locale = Locale.preferredLanguages.first else { return false }
                return locale == "ja" || locale == "ja-JP"
            }()
        }
        return Cache.value
    }

    /// A color of the theme selected for the current appearance.
    private static func readColor(from profile: Profile, role: ThemeRole) -> NSColor {
        ThemeLibrary.shared.color(role, lightTitle: profile.stringForKey(LightThemeKey), darkTitle: profile.stringForKey(DarkThemeKey), dark: NSApp.isDarkMode)
    }

    static func foregroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .text)
    }

    static func backgroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .background)
    }

    static func cursorColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .cursor)
    }

    static func selectionColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .selection)
    }

    static func braceColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .marker)
    }

    static func commentColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .comment)
    }

    static func commandColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .command)
    }

    static func invisibleColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .invisible)
    }

    static func highlightedBraceColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .highlightedBrace)
    }

    static func enclosedContentBackgroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .enclosedContent)
    }

    static func flashingBackgroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .flash)
    }

    static func consoleForegroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .consoleText)
    }

    static func consoleBackgroundColor(inProfile profile: Profile) -> NSColor {
        readColor(from: profile, role: .consoleBackground)
    }

    /// Nil when the switch is off: the characters are then colored as any other text. A profile without the switch
    /// (an earlier version's) has it on.
    static func fullwidthAttributes(inProfile profile: Profile) -> [NSAttributedString.Key: Any]? {
        guard profile[HighlightFullwidthCharactersKey] == nil || profile.boolForKey(HighlightFullwidthCharactersKey) else { return nil }
        return ThemeLibrary.shared.fullwidthAttributes(lightTitle: profile.stringForKey(LightThemeKey), darkTitle: profile.stringForKey(DarkThemeKey),
                                                dark: NSApp.isDarkMode)
    }

    /// Bundled command-line tool inside `Contents/Resources/<resourceDirectory>/`.
    static func bundledToolPath(_ name: String, in resourceDirectory: String) -> String? {
        guard let directory = Bundle.main.path(forResource: resourceDirectory, ofType: nil) else { return nil }
        let path = directory.appendingPathComponent(name).standardizingPath
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return path
    }
}
