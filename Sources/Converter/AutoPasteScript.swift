import Foundation

/// Why pasting failed.
enum PasteFailure: Equatable {
    case noDocument
    case notFrontmost
    case notResponding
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

    /// Pastes the clipboard into the document of the application. The keystroke goes to whichever application is in front,
    /// so it is sent only after this one has come there. An application that does not answer makes the error -1712.
    static func paste(into appName: String) -> String {
        let application = "application \(appName.quotingForAppleScript())"
        return script([
            "with timeout of 60 seconds",
            "tell \(application)",
            "activate",
            "if (count \(appName == "Microsoft PowerPoint" ? "presentations" : "documents")) is 0 then error number \(noDocumentErrorNumber)",
            "end tell",
            "repeat 50 times",
            "if frontmost of \(application) then exit repeat",
            "delay 0.1",
            "end repeat",
            "if not (frontmost of \(application)) then error number \(notFrontmostErrorNumber)",
            "tell application \"System Events\" to keystroke \"v\" using command down",
            "end timeout",
        ])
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
