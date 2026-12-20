import AppKit
import CoreText

// SF Mono in the Font panel: the SF Mono fonts of Terminal are registered for TeX2img's process when it starts
// (Sources/Utility/TerminalSFMono.swift). Fonts are registered only for this process. No window is shown.
// Arguments: a folder for the test's files, and Sources/App/AppDelegate.swift.

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if condition { print("PASS: \(message)") } else { print("FAIL: \(message)"); failures += 1 }
}

func names(_ urls: [URL]) -> [String] { urls.map(\.lastPathComponent) }

/// How many of `urls` this process had registered: unregistering a font that was not registered fails. Checks by the
/// files themselves, as SF Mono may also be installed on the Mac that runs the test.
func unregistered(_ urls: [URL]) -> Int {
    var count = 0
    for url in urls {
        CTFontManagerUnregisterFontURLs([url] as CFArray, .process) { errors, done in
            if done && CFArrayGetCount(errors) == 0 { count += 1 }
            return true
        }
    }
    return count
}

let files = FileManager.default
let base = CommandLine.arguments[1]
let appDelegate = CommandLine.arguments[2]

/// A folder of `base` with files that are not fonts.
func folder(_ name: String, _ contents: [String]) -> String {
    let path = (base as NSString).appendingPathComponent(name)
    try? files.createDirectory(atPath: path, withIntermediateDirectories: true)
    for file in contents {
        try? "not a font".write(toFile: (path as NSString).appendingPathComponent(file), atomically: false, encoding: .utf8)
    }
    return path
}

let missing = (base as NSString).appendingPathComponent("missing")
let mixed = folder("mixed", ["SF-Mono-Regular.otf", "SF-Mono-Bold.otf", "SF-Mono-Light.OTF", "SFMono-Terminal.ttf",
                             "SFMonoItalic-Terminal.ttf", "SF-Mono-Regular.ttf", "Menlo.otf", "Read Me.txt"])
check(names(TerminalSFMono.fontURLs(in: mixed)) == ["SF-Mono-Bold.otf", "SF-Mono-Light.OTF", "SF-Mono-Regular.otf"],
      "only the SF-Mono-*.otf files are taken, by name (\(names(TerminalSFMono.fontURLs(in: mixed))))")
check(TerminalSFMono.fontURLs(in: missing).isEmpty, "a missing folder has no fonts")

check(TerminalSFMono.register(from: mixed, families: ["Menlo", "SF Mono"]) == .alreadyAvailable,
      "nothing is registered when SF Mono can already be used")
check(TerminalSFMono.register(from: folder("empty", ["SFMono-Terminal.ttf"]), families: []) == .noFonts,
      "a folder without SF Mono fonts registers nothing")
check(TerminalSFMono.register(from: missing, families: []) == .noFonts, "a missing folder registers nothing")
check(unregistered(TerminalSFMono.fontURLs(in: mixed)) == 0, "nothing was registered so far")
check(TerminalSFMono.register(from: folder("damaged", ["SF-Mono-Regular.otf"]), families: []) == .failed,
      "a file that is not a font fails")
check(TerminalSFMono.register(from: folder("damaged2", ["SF-Mono-Bold.otf", "SF-Mono-Regular.otf"]), families: []) == .failed,
      "two files that are not fonts fail, also when one error stands for both")

// The entry that main() calls: it registers nothing when this Mac already has SF Mono, and the fonts of Terminal
// otherwise.
let familiesBefore = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
let installed = familiesBefore.contains("SF Mono")
let entry = TerminalSFMono.register()
check(entry == (installed ? .alreadyAvailable : .registered),
      installed ? "the entry registers nothing on a Mac with SF Mono installed" : "the entry registers the fonts of Terminal")
let fromTerminal = unregistered(TerminalSFMono.fontURLs(in: TerminalSFMono.fontsFolder))
check(installed ? fromTerminal == 0 : fromTerminal == 12,
      "the entry registered the fonts of Terminal only when SF Mono was not installed (\(fromTerminal))")

// The fonts of Terminal of this Mac, through links: SF Mono may also be installed here, so the folder of links tells
// the fonts registered now from any others.
let terminal = TerminalSFMono.fontURLs(in: TerminalSFMono.fontsFolder)
check(terminal.count == 12, "Terminal of this macOS has the twelve SF-Mono-*.otf files (\(terminal.count))")
let links = (base as NSString).appendingPathComponent("links")
try? files.createDirectory(atPath: links, withIntermediateDirectories: true)
for url in terminal {
    try? files.createSymbolicLink(atPath: (links as NSString).appendingPathComponent(url.lastPathComponent), withDestinationPath: url.path)
}
if let regular = terminal.first(where: { $0.lastPathComponent == "SF-Mono-Regular.otf" }) {
    // One font and two files that are not fonts: registered, as one font could be.
    let partial = folder("partial", ["SF-Mono-Bold.otf", "SF-Mono-Heavy.otf"])
    try? files.createSymbolicLink(atPath: (partial as NSString).appendingPathComponent("SF-Mono-Regular.otf"), withDestinationPath: regular.path)
    check(TerminalSFMono.register(from: partial, families: []) == .registered, "some fonts registered and some not counts as registered")
    check(unregistered(TerminalSFMono.fontURLs(in: partial)) == 1, "only the font was registered")

    check(TerminalSFMono.register(from: links, families: ["Menlo"]) == .registered, "the fonts of Terminal are registered")
    check(NSFontManager.shared.availableFonts.contains("SFMono-Regular"), "the Font panel lists SF Mono")
    check(NSFontManager.shared.availableMembers(ofFontFamily: "SF Mono")?.count == 12, "the Font panel lists the twelve faces of SF Mono")
    let chosen = NSFont(name: "SFMono-Regular", size: 14)
    check(chosen?.fontName == "SFMono-Regular" && chosen?.isFixedPitch == true, "SF Mono of the panel is a fixed-pitch font")
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    if let chosen { view.font = chosen }
    check(view.font?.fontName == "SFMono-Regular", "a text view takes SF Mono of the panel")
    let saved = SourceFont.saved(name: "SFMono-Regular", size: 14)
    check(saved.fontName == "SFMono-Regular" && saved.pointSize == 14, "a source font saved as SF Mono from the panel is used as it is")
    check(!SourceFont.isSystemMonospaced(saved), "SF Mono of the panel is not taken for the default font")
    check(!SourceFont.isDefault(SourceFont.saved(name: "SFMono-Regular", size: 13)), "SF Mono of the panel at 13 points is not the default (Restore Default stays enabled)")
    check(SourceFont.displayName(saved) == saved.displayName, "Settings names SF Mono of the panel by its own name (\(SourceFont.displayName(saved)))")
    let standard = SourceFont.defaultFont()
    check(SourceFont.isSystemMonospaced(standard) && standard.pointSize == 13 && SourceFont.isDefault(standard),
          "the default font stays the monospaced system font at 13 points (\(standard.fontName))")
    check(unregistered(TerminalSFMono.fontURLs(in: links)) == terminal.count, "all of them had been registered for this process")
}
let saved = SourceFont.saved(name: "SFMono-Regular", size: 14)
check(!installed ? SourceFont.isSystemMonospaced(saved) && saved.pointSize == 14 : true,
      "without the registration, a saved SF Mono of the panel gives the default font at its size")

// main() registers the fonts first, before NSApplicationMain and so before the main nib reads the saved source font.
let source = (try? String(contentsOfFile: appDelegate, encoding: .utf8)) ?? ""
let start = source.range(of: "static func main() {")
let call = source.range(of: "TerminalSFMono.register()")
let app = source.range(of: "NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)")
if let start, let call, let app {
    check(start.upperBound <= call.lowerBound && call.upperBound <= app.lowerBound, "main() registers the fonts before NSApplicationMain")
} else {
    check(false, "main() registers the fonts before NSApplicationMain")
}

exit(failures == 0 ? 0 : 1)
