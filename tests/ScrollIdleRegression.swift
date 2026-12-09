import AppKit

// Runs the product's TeXTextView in a window that is never shown, with a stand-in for ControllerG, scrolls a
// source of 4003 lines to its middle, and checks that coloring stops once the scrolling has stopped (12-10: giving
// the text view its text color on every coloring laid the text out again and asked for coloring again, without end).
// Run through tests/test_scroll_idle.py.

final class ControllerG: NSObject, DnDDelegate {
    var commandCompletionList: String?
    var sourceTextView: TeXTextView!
    let makeatletterEnabledCheckBox = NSSwitch()
    var profile: Profile = [:]
    var coloringProfileReads = 0
    func currentProfile() -> Profile {
        if sourceTextView?.coloring == true { coloringProfileReads += 1 }
        return profile
    }
    func showTabCharacterEnabled() -> Bool { false }
    func showNewLineCharacterEnabled() -> Bool { false }
    func showFullwidthSpaceCharacterEnabled() -> Bool { false }
    func showSpaceCharacterEnabled() -> Bool { false }
    func spaceCharacter() -> String { "␣" }
    func fullwidthSpaceCharacter() -> String { "□" }
    func returnCharacter() -> String { "↵" }
    func tabCharacter() -> String { "‣" }
    func invisibleColor() -> NSColor { .orange }
    // As the product's ControllerG.invisibleMarkers.
    func invisibleMarkers() -> InvisibleMarkers {
        InvisibleMarkers(tab: showTabCharacterEnabled() ? tabCharacter() : nil, newLine: showNewLineCharacterEnabled() ? returnCharacter() : nil,
                         fullwidthSpace: showFullwidthSpaceCharacterEnabled() ? fullwidthSpaceCharacter() : nil,
                         space: showSpaceCharacterEnabled() ? spaceCharacter() : nil, color: invisibleColor())
    }
    @discardableResult func importSource(fromFilePathOrPDFDocument input: Any, skipConfirm: Bool) -> Bool { false }
    func textViewDroppedFile(_ file: Any) {}
}

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
ThemeLibrary.shared.prepare(defaults: MemoryDefaults())  // nothing in the standard user defaults
let controller = ControllerG()
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
let scroll = NSScrollView(frame: window.contentView!.bounds)
scroll.hasVerticalScroller = true
let textView = TeXTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
textView.minSize = NSSize(width: 0, height: 300)
textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
textView.isVerticallyResizable = true
textView.autoresizingMask = [.width]
textView.textContainer?.widthTracksTextView = true
scroll.documentView = textView
window.contentView = scroll
textView.controller = controller
controller.sourceTextView = textView
textView.awakeFromNib()
textView.layoutManager?.allowsNonContiguousLayout = true
check(window.isVisible == false, "the window stays hidden")

func row(_ line: Int) -> String { "\\section{Line \(line)}\t全角Ａ１　$x_{\(line)}$ % コメント" }
func spin(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
textView.replaceEntireContents(with: (0..<4003).map(row).joined(separator: "\n"))
spin(0.8)
let target = (textView.string as NSString).range(of: row(2000))
textView.scrollRangeToVisible(target)
textView.prepareContent(in: textView.visibleRect)
spin(2)
let before = controller.coloringProfileReads
let wall = ProcessInfo.processInfo.systemUptime
let cpu = clock()
spin(4)
let elapsed = ProcessInfo.processInfo.systemUptime - wall
let cpuSeconds = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
let after = controller.coloringProfileReads
print("idle window: \(elapsed) s, process CPU: \(cpuSeconds) s, coloring profile reads: \(before) -> \(after)")
check(!window.isVisible, "the window stays hidden")
check(textView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: target.location, effectiveRange: nil) != nil, "destination colored")
check(after == before, "coloring continued after scrolling stopped")
print("Scroll idle regression tests passed")
