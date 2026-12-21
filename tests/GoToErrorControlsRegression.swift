import AppKit

// Checks the Go to Error button of the output window and the move to the first error before the compile error
// panel (issue #81). Run through tests/test_go_to_error_controls.py, which copies the product's methods of
// ControllerG into the stand-in below. No window is shown: the windows never order front.

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

/// A window that is never put on screen; it records the requests to bring it forward.
final class OffscreenWindow: NSWindow {
    var broughtForward = 0
    override func makeKeyAndOrderFront(_ sender: Any?) { broughtForward += 1 }
    override func orderFront(_ sender: Any?) { broughtForward += 1 }
    override var isVisible: Bool { broughtForward > 0 }
}

extension String {
    func replacingYenWithBackslash() -> String { replacingOccurrences(of: "\u{00A5}", with: "\\") }
    func stringByReplacingUnicodeCharactersWithUTF(outputEncoding: String.Encoding? = nil) -> String { self }
}

/// What the error panel saw when it was shown.
var panelsShown: [(message: String, bodySelection: NSRange, preambleSelection: NSRange)] = []

enum UtilityG {
    static func runErrorPanel(message: String) {
        panelsShown.append((message, stand.sourceTextView.selectedRange(), stand.preambleTextView.selectedRange()))
    }
}

func makeTextWindow() -> (OffscreenWindow, NSTextView) {
    let window = OffscreenWindow(contentRect: NSRect(x: 0, y: 0, width: 356, height: 292),
                                 styleMask: [.titled, .resizable], backing: .buffered, defer: true)
    let scrollView = NSScrollView(frame: NSRect(x: -1, y: -1, width: 358, height: 294))
    scrollView.autoresizingMask = [.width, .height]
    let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 356, height: 292))
    scrollView.documentView = textView
    window.contentView?.addSubview(scrollView)
    return (window, textView)
}

final class ControllerG: NSObject {
    let mainWindow: OffscreenWindow
    let sourceTextView: NSTextView
    let preambleWindow: OffscreenWindow
    let preambleTextView: NSTextView
    let outputWindow: OffscreenWindow
    let outputTextView: NSTextView

    var errorJumpInput: (preamble: String, body: String, utfExport: Bool, encoding: String.Encoding)?
    var errorJumpLocatorInput: CompileErrorLocator.Input?
    var errorOutputReader: CompileErrorLocator.OutputReader?
    var errorJumpIndex = 0
    var goToErrorButton: NSButton?
    var errorsOfButton: [CompileErrorLocator.OutputError]?

    var aborted = false
    /// Answers of generationWasAborted to give first, before `aborted` (an abort taken between two checks).
    var abortAnswers: [Bool] = []
    var pendingOutput = ""
    var preambleToggled = 0

    override init() {
        (mainWindow, sourceTextView) = makeTextWindow()
        (preambleWindow, preambleTextView) = makeTextWindow()
        (outputWindow, outputTextView) = makeTextWindow()
        super.init()
    }

    func generationWasAborted() -> Bool { abortAnswers.isEmpty ? aborted : abortAnswers.removeFirst() }
    func performOnMainThread(waitUntilDone: Bool = true, _ work: @escaping () -> Void) { work() }
    @objc func togglePreambleWindow(_ sender: Any) {
        preambleToggled += 1
        preambleWindow.orderFront(nil)
    }

    /// As the product's: the output that came is read, and the button is updated, before it is drawn.
    func flushPendingOutputOnMainThread() {
        let str = pendingOutput
        pendingOutput = ""
        guard !str.isEmpty else { return }
        errorOutputReader?.append(str)
        updateGoToErrorButton()
    }

    /// The start of a generation, as generateImage does it (with the product's resetErrorJump).
    func start(preamble: String, body: String, direct: Bool = true) {
        errorOutputReader = direct ? CompileErrorLocator.OutputReader() : nil
        resetErrorJump(input: direct ? (preamble, body, false, .utf8) : nil)
        preambleTextView.string = preamble
        sourceTextView.string = body
        sourceTextView.setSelectedRange(NSRange(location: 0, length: 0))
        preambleTextView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    // @@CONTROLLER ACTIONS@@
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

let stand = ControllerG()
stand.addGoToErrorButton()
guard let button = stand.goToErrorButton, let content = stand.outputWindow.contentView,
      let scroll = stand.outputTextView.enclosingScrollView else {
    check(false, "the output window has a Go to Error button")
    exit(1)
}

// The button: under the output, at the trailing side, and it stays there when the window is resized.
check(!button.isEnabled, "the button is disabled before a generation")
check(button.action == #selector(ControllerG.goToError(_:)) && button.target === stand, "the button runs Go to Error")
for size in [NSSize(width: 356, height: 292), NSSize(width: 230, height: 154), NSSize(width: 700, height: 500)] {
    stand.outputWindow.setContentSize(size)
    content.layoutSubtreeIfNeeded()
    let b = button.frame, s = scroll.frame, c = content.bounds
    check(b.maxY <= s.minY && b.minY >= c.minY && b.maxX <= c.maxX && b.maxX >= c.maxX - 20,
          "the button is under the output at the trailing side (\(size): button \(b), output \(s))")
    check(c.size == size && s.height > c.height / 2, "the window keeps its size and the output most of it (\(size): output \(s))")
    check(b.minY - c.minY >= 4 && b.minY - c.minY <= 12, "the button is near the bottom edge (\(size): button \(b))")
    check(s.minY - b.maxY >= 4 && s.minY - b.maxY <= 20, "the output ends just above the button (\(size): button \(b), output \(s))")
    check(s.minX <= c.minX && s.maxX >= c.maxX && s.maxY >= c.maxY, "the output fills the rest of the window (\(size))")
}

let preamble = "\\documentclass{article}\n\\undefinedA"
let body = "Hello\nx \\undefinedB y\n\\undefinedC"
// Lines of the compiled file: preamble 1-2, \begin{document} 3, body 4-6.
let errorB = "! Undefined control sequence.\nl.5 x \\undefinedB\n                  y\n"
let errorA = "! Undefined control sequence.\nl.2 \\undefinedA\n\n"
let errorC = "! Undefined control sequence.\nl.6 \\undefinedC\n\n"
let errorElsewhere = "! Undefined control sequence.\nl.40 \\somewhereElse\n\n"

// No error, then errors that come while TeX runs.
stand.start(preamble: preamble, body: body)
stand.pendingOutput = "This is pdfTeX\n(./main.tex\n"
stand.flushPendingOutputOnMainThread()
check(!button.isEnabled, "the button is disabled while the output has no error")
stand.pendingOutput = errorElsewhere
stand.flushPendingOutputOnMainThread()
check(!button.isEnabled, "an error that is not in the input does not enable the button")
stand.pendingOutput = errorB
stand.flushPendingOutputOnMainThread()
check(button.isEnabled, "an error of the body enables the button as it comes")

// The compile error: the first error is selected before the panel, which is still shown.
stand.pendingOutput = errorA + errorC
stand.showCompileError()
check(panelsShown.count == 1, "the panel is shown after the move")
let bodyText = body as NSString
check(panelsShown[0].bodySelection == bodyText.range(of: "x \\undefinedB"), "the first error is selected when the panel is shown: \(panelsShown[0].bodySelection)")
check(stand.mainWindow.broughtForward > 0, "the main window is brought forward for the error of the body")
// The next Go to Error goes on to the second error (the preamble), then the third, then back to the first.
button.performClick(nil)
check(stand.preambleTextView.selectedRange() == (preamble as NSString).range(of: "\\undefinedA"), "the button goes to the next error, in the preamble")
check(stand.preambleToggled == 1, "the preamble window is opened for an error of the preamble")
button.performClick(nil)
check(stand.sourceTextView.selectedRange() == bodyText.range(of: "\\undefinedC"), "the button goes to the third error")
button.performClick(nil)
check(stand.sourceTextView.selectedRange() == bodyText.range(of: "x \\undefinedB"), "after the last error the button goes back to the first")

// A new generation disables the button again, and Go to Error starts again from the first error.
stand.start(preamble: preamble, body: body)
check(!button.isEnabled, "a new generation disables the button")
stand.pendingOutput = errorC + errorB
stand.flushPendingOutputOnMainThread()
button.performClick(nil)
check(stand.sourceTextView.selectedRange() == bodyText.range(of: "\\undefinedC"), "a new generation goes to its first error first")

// Output that comes in pieces: the button follows the errors as they are read, the line not yet ended included.
stand.start(preamble: preamble, body: body)
stand.pendingOutput = "! Undefined control sequence.\nl.4"
stand.flushPendingOutputOnMainThread()
let enabledOnPart = button.isEnabled
stand.pendingOutput = "0 \\somewhereElse\n\n"
stand.flushPendingOutputOnMainThread()
check(enabledOnPart, "the part \"l.4\" already enables the button (line 4 is in the input)")
check(!button.isEnabled, "an error that turns out to be outside the input disables the button again")
// The same number of errors, whose text grows into one in the input: TeX shortens a long line with "...".
stand.start(preamble: preamble, body: body)
stand.pendingOutput = "! Undefined control sequence.\nl.5 ."
stand.flushPendingOutputOnMainThread()
check(!button.isEnabled, "the part \"l.5 .\" is not in the input")
stand.pendingOutput = "..x \\undefinedB\n                  y\n"
stand.flushPendingOutputOnMainThread()
check(button.isEnabled, "the same error, read to its end, enables the button")
stand.pendingOutput = "! Undefined control sequence.\nl."
stand.flushPendingOutputOnMainThread()
stand.pendingOutput = "5 x \\undefinedB\n                  y\n"
stand.flushPendingOutputOnMainThread()
check(button.isEnabled, "an error read in two pieces enables the button")

// Go to Error used while the output came: the compile error still selects the first error, then the second.
stand.start(preamble: preamble, body: body)
stand.pendingOutput = errorB
stand.flushPendingOutputOnMainThread()
button.performClick(nil)
stand.pendingOutput = errorC
panelsShown = []
stand.showCompileError()
check(panelsShown.count == 1 && panelsShown[0].bodySelection == bodyText.range(of: "x \\undefinedB"), "the compile error selects the first error after a manual move")
button.performClick(nil)
check(stand.sourceTextView.selectedRange() == bodyText.range(of: "\\undefinedC"), "then Go to Error goes on to the second")

// An abort taken after the generation thread checked, before the main thread runs: no move and no panel.
stand.start(preamble: preamble, body: body)
stand.pendingOutput = errorB
stand.abortAnswers = [false, true]
panelsShown = []
stand.showCompileError()
check(panelsShown.isEmpty && stand.sourceTextView.selectedRange().length == 0, "an abort taken before the main thread neither moves nor shows the panel")
stand.abortAnswers = []

// An error that has come but is not read yet is read before the move.
stand.pendingOutput = errorC
panelsShown = []
stand.showCompileError()
check(panelsShown.count == 1 && panelsShown[0].bodySelection == bodyText.range(of: "\\undefinedC"), "the output not read yet is read before the move")
stand.start(preamble: preamble, body: body)

// With no error to go to, the panel is shown and nothing is selected.
stand.pendingOutput = errorElsewhere
panelsShown = []
stand.showCompileError()
check(panelsShown.count == 1 && panelsShown[0].bodySelection == NSRange(location: 0, length: 0), "with no error to go to, only the panel is shown")
check(!button.isEnabled, "with no error to go to, the button stays disabled")

// A generation from a file: no button, no move.
stand.start(preamble: preamble, body: body, direct: false)
stand.pendingOutput = errorB
panelsShown = []
stand.showCompileError()
check(!button.isEnabled && panelsShown.count == 1 && panelsShown[0].bodySelection.length == 0, "a generation from a file does not move")

// An aborted generation: no panel and no move.
stand.start(preamble: preamble, body: body)
stand.pendingOutput = errorB
stand.aborted = true
panelsShown = []
stand.showCompileError()
check(panelsShown.isEmpty && stand.sourceTextView.selectedRange().length == 0, "an aborted generation neither moves nor shows the panel")

print("PASS: Go to Error button and move to the first error")
