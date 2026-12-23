import Foundation

/// Why pasting failed.
enum PasteFailure: Equatable {
    case noDocument
    case notFrontmost
    case notResponding
    case systemEventsNotResponding
    /// The time for the whole paste ran out, the time that it waited for an earlier one included.
    case timedOut
    /// The clipboard no longer has the generated files.
    case clipboardChanged
    /// Any other error, with the message of the script.
    case other(String)

    init(errorNumber: Int?, message: String) {
        switch errorNumber {
        case AutoPasteScript.noDocumentErrorNumber: self = .noDocument
        case AutoPasteScript.notFrontmostErrorNumber: self = .notFrontmost
        case -1712: self = .notResponding
        default: self = .other(message)
        }
    }
}

/// The AppleScripts that paste generated images into Office and iWork documents and place them in Illustrator. Each
/// line ends with a newline.
enum AutoPasteScript {
    /// The error numbers of the script of pasting: no document is open; the application did not come to the front.
    static let noDocumentErrorNumber = 9997
    static let notFrontmostErrorNumber = 9998
    /// The error number of System Events when keystrokes are not allowed.
    static let keystrokesNotAllowedErrorNumber = 1002

    /// Pastes the clipboard into the document of the application, and returns why it failed, with the error of the script
    /// if there is one. The keystroke goes to whichever application is in front, so everything that may wait (macOS asking
    /// the user to allow System Events, the application opening and coming to the front) is done before, and the document,
    /// the application in front and the clipboard are checked again just before it. Nothing is sent after the deadline.
    /// keystrokesAllowed is asked when the application is in front: a keystroke that macOS asks the user about is lost
    /// without an error, even when the user allows it.
    static func paste(into appName: String, until deadline: Date, clipboardIsOurs: () -> Bool, keystrokesAllowed: () -> Bool,
                      compile: (String) -> () -> NSDictionary?) -> (failure: PasteFailure, errorInfo: NSDictionary?)? {
        for step in Step.allCases {
            // with timeout takes whole seconds.
            let seconds = Int(deadline.timeIntervalSinceNow)
            guard seconds > 0 else { return (.timedOut, nil) }
            // Compiled before the checks, as that takes time too.
            let run = compile(script(of: step, appName: appName, seconds: seconds))
            let allowed = step != .send || keystrokesAllowed()
            guard deadline.timeIntervalSinceNow > 0 else { return (.timedOut, nil) }
            guard clipboardIsOurs() else { return (.clipboardChanged, nil) }
            guard allowed else { return (.other(""), [NSAppleScript.errorNumber: keystrokesNotAllowedErrorNumber]) }
            guard let errorInfo = run() else { continue }
            let failure = PasteFailure(errorNumber: (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue,
                                       message: errorInfo[NSAppleScript.errorMessage] as? String ?? "")
            return (failure == .notResponding && (step == .askSystemEvents || step == .send) ? .systemEventsNotResponding : failure, errorInfo)
        }
        return nil
    }

    /// The bundle identifier of the application that the name in the scripts opens, of which several versions may be installed.
    static func bundleIDScript(of appName: String) -> String {
        "id of application \(appName.quotingForAppleScript())"
    }

    enum Step: CaseIterable {
        case askSystemEvents, prepare, checkDocument, send
    }

    /// Each command of the script waits for its answer for the seconds at the most.
    static func script(of step: Step, appName: String, seconds: Int) -> String {
        let application = "application \(appName.quotingForAppleScript())"
        let checkDocument = "if (count \(appName == "Microsoft PowerPoint" ? "presentations" : "documents")) is 0 then error number \(noDocumentErrorNumber)"
        let checkFrontmost = "if not (frontmost of \(application)) then error number \(notFrontmostErrorNumber)"
        let lines: [String]
        switch step {
        case .askSystemEvents:
            lines = ["tell application \"System Events\" to count processes"]
        case .prepare:
            lines = ["tell \(application)", "activate", checkDocument, "end tell",
                     "repeat 50 times", "if frontmost of \(application) then exit repeat", "delay 0.1", "end repeat", checkFrontmost]
        case .checkDocument:
            lines = ["tell \(application)", checkDocument, "end tell"]
        case .send:
            // Nothing here waits for the application: what paste checked before this step still holds.
            lines = [checkFrontmost, "tell application \"System Events\" to keystroke \"v\" using command down"]
        }
        return script(["with timeout of \(seconds) seconds"] + lines + ["end timeout"])
    }

    /// The error number of the Illustrator script when some files could not be placed in any way; its message lists them.
    static let illustratorPlacementErrorNumber = 9999

    /// Places the files in the current document of Illustrator and embeds them. Which way of giving the file Illustrator
    /// accepts differs between versions (Illustrator 30.8.2 refuses the path and the POSIX file given in the tell block,
    /// and accepts an alias), so each file is tried as an alias, as a file made outside the tell block, as a POSIX path
    /// and as the POSIX file in the tell block that older TeX2img gave, until one is placed. Illustrator leaves an empty
    /// placed item when it refuses the file, so that item is deleted before the next way. Errors of permission and of
    /// cancelling stop the script at once; the files that no way placed make one error with the messages of the ways.
    /// Illustrator shows no dialog meanwhile (a dialog would wait for a click instead of failing), and its level of user
    /// interaction is put back however the script ends.
    static func illustrator(_ paths: [String], ungroup: Bool) -> String {
        let layer = "current layer of current document"
        var lines = [
            "set placementFailures to {}",
            "tell application \"Adobe Illustrator\"",
            "activate",
            "set previousInteractionLevel to user interaction level",
            "set user interaction level to never interact",
            "end tell",
            "try",
        ]
        for posixPath in paths {
            let quoted = posixPath.quotingForAppleScript()
            lines += [
                "set placedItem to missing value",
                "set placementErrors to {}",
                "repeat with placementMethod from 1 to 4",
                "tell application \"Adobe Illustrator\" to set itemCount to count page items of \(layer)",
                "try",
                "if placementMethod is 1 then",
                "set placedFile to (POSIX file \(quoted)) as alias",
                "else if placementMethod is 2 then",
                "set placedFile to POSIX file \(quoted)",
                "else",
                "set placedFile to \(quoted)",
                "end if",
                "tell application \"Adobe Illustrator\"",
                "if placementMethod is 4 then",
                "set placedItem to make new placed item in current document with properties {file path:(POSIX file \(quoted))}",
                "else",
                "set placedItem to make new placed item in current document with properties {file path:placedFile}",
                "end if",
                "end tell",
                "exit repeat",
                "on error errorMessage number errorNumber",
                "if errorNumber is in {-128, -1743, -1744} then error errorMessage number errorNumber",
                "if errorMessage is not in placementErrors then set end of placementErrors to errorMessage",
                "tell application \"Adobe Illustrator\"",
                "try",
                "if (count page items of \(layer)) > itemCount and class of page item 1 of \(layer) is placed item then delete page item 1 of \(layer)",
                "end try",
                "end tell",
                "end try",
                "end repeat",
                "if placedItem is missing value then",
                "set AppleScript's text item delimiters to \" / \"",
                "set end of placementFailures to \(quoted) & \": \" & (placementErrors as text)",
                "else",
                "tell application \"Adobe Illustrator\"",
                "embed placedItem",
            ]
            if ungroup {
                lines.append("move page items of selection of current document to end of current document")
            }
            lines += [
                "end tell",
                "end if",
            ]
        }
        lines += [
            "if placementFailures is not {} then",
            "set AppleScript's text item delimiters to linefeed",
            "error (placementFailures as text) number \(illustratorPlacementErrorNumber)",
            "end if",
            "on error errorMessage number errorNumber",
            "tell application \"Adobe Illustrator\" to set user interaction level to previousInteractionLevel",
            "error errorMessage number errorNumber",
            "end try",
            "tell application \"Adobe Illustrator\" to set user interaction level to previousInteractionLevel",
        ]
        return script(lines)
    }

    private static func script(_ lines: [String]) -> String {
        lines.map { $0 + "\n" }.joined()
    }
}
