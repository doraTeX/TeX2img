#!/usr/bin/env python3
"""Runs the drop of files on the editor (TeXTextView) off screen, with a fake NSDraggingInfo (issue #92).

The drag methods are taken from the real source. With the Option key, files are inserted as the TeX code of TeXShop,
always with absolute paths (without TeXShop's empty [] after \\includegraphics): \\includegraphics{P} for images (Illustrator files .ai too, TeXShop 6.01), \\input{P} for .tex and other files, and
\\documentclass / \\usepackage / \\bibliography / \\bibliographystyle with the path without its extension for .cls,
.sty, .bib and .bst; one line per file, at the drop point, as one change that one Undo takes back. Finder aliases are
resolved. Without the Option key, the drop reads the file or restores the source, as before (extensions in capitals too); the preamble view takes
files only with the Option key. With --mutations, each mutation of the source must make the test fail.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VIEW = ROOT / "Sources/Editor/TeXTextView.swift"
FILEMANAGER = ROOT / "Sources/Extensions/Foundation/FileManager-Extension.swift"


def extract_block(text, marker):
    start = text.index(marker)
    end = text.index("{", start) + 1
    depth = 1
    while depth:
        depth += (text[end] == "{") - (text[end] == "}")
        end += 1
    return text[start:end]


def extract_line(text, marker):
    start = text.index(marker)
    return text[start:text.index("\n", start)]


MAIN = r'''
import AppKit
import PDFKit

__CONSTANTS__

__HELPERS__

protocol DnDDelegate: AnyObject { func textViewDroppedFile(_ file: Any) }

enum Utility { static func isTeX2imgAnnotation(_ annotation: PDFAnnotation) -> Bool { annotation.contents == "tex2img" } }

extension String { var nsLength: Int { (self as NSString).length } }

final class FakeController: DnDDelegate {
    weak var sourceTextView: NSTextView?
    var dropped: [Any] = []
    func textViewDroppedFile(_ file: Any) { dropped.append(file) }
}

final class FakeDrag: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard
    var location = NSPoint(x: 1, y: 1)
    init(pasteboard: NSPasteboard) { self.pasteboard = pasteboard }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .every }
    var draggingLocation: NSPoint { location }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    var draggingFormation: NSDraggingFormation { get { .default } set {} }
    var animatesToDestination: Bool { get { false } set {} }
    var numberOfValidItemsForDrop: Int { get { 1 } set {} }
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                                classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

final class TeXTextView: NSTextView {
    var controller: FakeController!
    weak var dropDelegate: DnDDelegate?
    var dragging = false
    var currentDragOperation: NSDragOperation = []
    var option = false
    var insertionIndex = 0
    var colorized = 0
    let manager = UndoManager()
    override var undoManager: UndoManager? { manager }
    override var selectedRange: NSRange { get { super.selectedRange() } set { super.setSelectedRange(newValue) } }
    func colorizeText() { colorized += 1 }
    // The drop point, as AppKit would give it for the mouse.
    override func characterIndexForInsertion(at point: NSPoint) -> Int { insertionIndex }
    var draggingState: Bool {
        get { dragging }
        set { dragging = newValue; currentDragOperation = newValue ? .copy : [] }
    }
    var optionKeyIsDown: Bool { option }
__METHODS__
}

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    if !condition { print("FAIL \(name) \(detail())"); failures += 1 }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func file(_ name: String) -> String {
    let url = folder.appendingPathComponent(name)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
    return url.path
}

let controller = FakeController()
func makeView(source: Bool = true, text: String = "AB\nCD") -> TeXTextView {
    let view = TeXTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    view.isRichText = false
    view.allowsUndo = true
    view.manager.groupsByEvent = false
    view.controller = controller
    view.dropDelegate = controller
    if source { controller.sourceTextView = view }
    view.string = text
    view.setSelectedRange(NSRange(location: 0, length: 1))
    return view
}

func drag(_ files: [String]) -> FakeDrag {
    let board = NSPasteboard(name: NSPasteboard.Name("tex2img-drop-test-\(UUID().uuidString)"))
    board.clearContents()
    board.declareTypes([NSPasteboard.PasteboardType("NSFilenamesPboardType")], owner: nil)
    board.setPropertyList(files, forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
    return FakeDrag(pasteboard: board)
}

func drop(_ files: [String], on view: TeXTextView, at index: Int, option: Bool = true) -> (NSDragOperation, Bool) {
    let info = drag(files)
    view.option = option
    view.insertionIndex = index
    view.manager.beginUndoGrouping()
    let entered = view.draggingEntered(info)
    let updated = view.draggingUpdated(info)
    let performed = (entered.isEmpty || updated.isEmpty) ? false : view.performDragOperation(info)
    view.concludeDragOperation(info)
    view.manager.endUndoGrouping()
    info.pasteboard.releaseGlobally()
    return (updated, performed)
}

@main
struct Main {
    static func main() {
        let dir = folder.path
        // Each type of file, with the absolute path; extensions in any case.
        let table: [(String, String)] = [
            ("a.pdf", "\\includegraphics{\(dir)/a.pdf}\n"),
            ("a.ai", "\\includegraphics{\(dir)/a.ai}\n"),
            ("B.AI", "\\includegraphics{\(dir)/B.AI}\n"),
            ("a.png", "\\includegraphics{\(dir)/a.png}\n"),
            ("a.jpeg", "\\includegraphics{\(dir)/a.jpeg}\n"),
            ("a.jpg", "\\includegraphics{\(dir)/a.jpg}\n"),
            ("a.tiff", "\\includegraphics{\(dir)/a.tiff}\n"),
            ("a.tif", "\\includegraphics{\(dir)/a.tif}\n"),
            ("a.eps", "\\includegraphics{\(dir)/a.eps}\n"),
            ("a.ps", "\\includegraphics{\(dir)/a.ps}\n"),
            ("B.PNG", "\\includegraphics{\(dir)/B.PNG}\n"),
            ("a.tex", "\\input{\(dir)/a.tex}\n"),
            ("a.svg", "\\input{\(dir)/a.svg}\n"),
            ("a.gif", "\\input{\(dir)/a.gif}\n"),
            ("noext", "\\input{\(dir)/noext}\n"),
            ("a.cls", "\\documentclass{\(dir)/a}\n"),
            ("a.sty", "\\usepackage{\(dir)/a}\n"),
            ("a.STY", "\\usepackage{\(dir)/a}\n"),
            ("a.bib", "\\bibliography{\(dir)/a}\n"),
            ("a.bst", "\\bibliographystyle{\(dir)/a}\n"),
            ("日本 語/画 像.pdf", "\\includegraphics{\(dir)/日本 語/画 像.pdf}\n"),
        ]
        for (name, expected) in table {
            let view = makeView()
            let (operation, performed) = drop([file(name)], on: view, at: 3)
            check("\(name) accepted", operation == .copy, "\(operation)")
            check("\(name) performed", performed)
            check("\(name) text", view.string == "AB\n" + expected + "CD", view.string.debugDescription)
            check("\(name) not read", controller.dropped.isEmpty, "\(controller.dropped)")
            check("\(name) cursor", view.selectedRange() == NSRange(location: 3 + expected.nsLength, length: 0), "\(view.selectedRange())")
            check("\(name) colorized", view.colorized >= 1)
            check("\(name) border off", !view.dragging)
            view.manager.undo()
            check("\(name) undo", view.string == "AB\nCD", view.string.debugDescription)
        }

        // Several files, in order, as one change.
        let several = [file("x.png"), file("y.tex"), file("z.sty")]
        let view = makeView()
        _ = drop(several, on: view, at: 2)
        let lines = "\\includegraphics{\(dir)/x.png}\n\\input{\(dir)/y.tex}\n\\usepackage{\(dir)/z}\n"
        check("several", view.string == "AB" + lines + "\nCD", view.string.debugDescription)
        view.manager.undo()
        check("several undo", view.string == "AB\nCD", view.string.debugDescription)

        // A Finder alias is resolved; a symbolic link is kept.
        let original = file("orig/real.png")
        let alias = folder.appendingPathComponent("alias.tex")
        let bookmark = try! URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile)
        try! URL.writeBookmarkData(bookmark, to: alias)
        let aliasView = makeView()
        _ = drop([alias.path], on: aliasView, at: 0)
        check("alias resolved", aliasView.string == "\\includegraphics{\(original)}\nAB\nCD", aliasView.string.debugDescription)
        let link = folder.appendingPathComponent("link.png").path
        try! FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: original)
        let linkView = makeView()
        _ = drop([link], on: linkView, at: 0)
        check("link kept", linkView.string == "\\includegraphics{\(link)}\nAB\nCD", linkView.string.debugDescription)

        // Not an insertion: a folder or a missing file among them, or a view that cannot be edited.
        let folderView = makeView()
        let (folderOperation, _) = drop([file("ok.png"), dir], on: folderView, at: 0)
        check("folder refused", folderOperation.isEmpty && folderView.string == "AB\nCD", folderView.string.debugDescription)
        let missingView = makeView()
        let (missingOperation, _) = drop([dir + "/missing.png"], on: missingView, at: 0)
        check("missing refused", missingOperation.isEmpty && missingView.string == "AB\nCD")
        let locked = makeView()
        locked.isEditable = false
        let (lockedOperation, _) = drop([file("ok.sty")], on: locked, at: 0)
        check("not editable refused", lockedOperation.isEmpty && locked.string == "AB\nCD")
        // There a file of the import types is read, as without the Option key.
        let (lockedRead, _) = drop([file("ok.png")], on: locked, at: 0)
        check("not editable reads", lockedRead == .copy && locked.string == "AB\nCD" && controller.dropped.count == 1,
              "\(controller.dropped)")
        controller.dropped.removeAll()

        // Without the Option key, as before: one file of the import types is read in the source view, others refused.
        let plain = makeView()
        let png = file("plain.png")
        let (plainOperation, plainPerformed) = drop([png], on: plain, at: 0, option: false)
        check("plain accepted", plainOperation == .copy && plainPerformed)
        check("plain read", (controller.dropped.last as? String) == png && controller.dropped.count == 1, "\(controller.dropped)")
        check("plain not inserted", plain.string == "AB\nCD")
        check("plain selection kept", plain.selectedRange() == NSRange(location: 0, length: 1))
        controller.dropped.removeAll()
        // An extension in capitals is read as well.
        for name in ["PLAIN.PNG", "Fig.Pdf", "MAIN.TEX"] {
            let path = file(name)
            let (upperOperation, upperPerformed) = drop([path], on: makeView(), at: 0, option: false)
            check("plain \(name) accepted", upperOperation == .copy && upperPerformed)
            check("plain \(name) read", (controller.dropped.last as? String) == path && controller.dropped.count == 1,
                  "\(controller.dropped)")
            controller.dropped.removeAll()
        }
        let (styOperation, _) = drop([file("plain.sty")], on: makeView(), at: 0, option: false)
        check("plain .sty refused", styOperation.isEmpty)
        let (twoOperation, _) = drop([file("p.png"), file("q.png")], on: makeView(), at: 0, option: false)
        check("plain two files refused", twoOperation.isEmpty)
        check("nothing read", controller.dropped.isEmpty)

        // The preamble view takes files only with the Option key.
        let source = makeView()
        let preamble = makeView(source: false)
        let (preamblePlain, _) = drop([file("pre.png")], on: preamble, at: 0, option: false)
        check("preamble plain refused", preamblePlain.isEmpty && preamble.string == "AB\nCD")
        _ = drop([file("pre.sty")], on: preamble, at: 0)
        check("preamble option", preamble.string == "\\usepackage{\(dir)/pre}\nAB\nCD", preamble.string.debugDescription)
        _ = source

        // The Option key pressed or released during the drag switches the drop; the insertion point follows the mouse.
        let switching = makeView()
        let info = drag([file("s.sty")])
        switching.option = false
        check("entered without Option", switching.draggingEntered(info).isEmpty)
        check("no border", !switching.dragging)
        switching.option = true
        switching.insertionIndex = 4
        check("Option pressed", switching.draggingUpdated(info) == .copy)
        check("border", switching.dragging)
        check("caret follows", switching.selectedRange() == NSRange(location: 4, length: 0), "\(switching.selectedRange())")
        switching.option = false
        check("Option released", switching.draggingUpdated(info).isEmpty)
        check("border off", !switching.dragging)
        switching.draggingExited(info)
        info.pasteboard.releaseGlobally()

        // A drop that stops being an insertion before it is performed is not read unless a drop without the Option
        // key would read it: two files where one is gone, or the Option key released over the preamble.
        let goneView = makeView()
        let gone = file("gone.png")
        let goneInfo = drag([file("first.tex"), gone])
        goneView.option = true
        check("two files entered", goneView.draggingEntered(goneInfo) == .copy)
        try! FileManager.default.removeItem(atPath: gone)
        check("gone not performed", !goneView.performDragOperation(goneInfo))
        check("gone not read", controller.dropped.isEmpty, "\(controller.dropped)")
        check("gone not inserted", goneView.string == "AB\nCD")
        check("gone border off", !goneView.dragging)
        goneInfo.pasteboard.releaseGlobally()
        let releasedView = makeView(source: false)
        let releasedInfo = drag([file("released.tex")])
        releasedView.option = true
        check("preamble entered", releasedView.draggingEntered(releasedInfo) == .copy)
        releasedView.option = false
        check("released not performed", !releasedView.performDragOperation(releasedInfo))
        check("released not read", controller.dropped.isEmpty, "\(controller.dropped)")
        check("released border off", !releasedView.dragging)
        releasedInfo.pasteboard.releaseGlobally()
        _ = makeView()  // the source view again

        // PDF data (not a file): restored only in the source view and only with the annotation of TeX2img, with or
        // without the Option key, as before.
        for annotated in [true, false] {
            let document = PDFDocument()
            let image = NSImage(size: NSSize(width: 10, height: 10))
            image.lockFocus(); NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 10, height: 10).fill(); image.unlockFocus()
            let page = PDFPage(image: image)!
            if annotated {
                let annotation = PDFAnnotation(bounds: NSRect(x: 0, y: 0, width: 1, height: 1), forType: .text, withProperties: nil)
                annotation.contents = "tex2img"
                page.addAnnotation(annotation)
            }
            document.insert(page, at: 0)
            let data = document.dataRepresentation()!
            for inSource in [true, false] {
                for option in [false, true] {
                    let pdfView = makeView(source: inSource)
                    if !inSource { _ = makeView(); controller.sourceTextView = nil }
                    let board = NSPasteboard(name: NSPasteboard.Name("tex2img-drop-test-\(UUID().uuidString)"))
                    board.clearContents()
                    board.setData(data, forType: .pdf)
                    let info = FakeDrag(pasteboard: board)
                    pdfView.option = option
                    let name = "pdf annotated=\(annotated) source=\(inSource) option=\(option)"
                    let operation = pdfView.draggingEntered(info)
                    let expected = annotated && inSource
                    check("\(name) accepted", operation == (expected ? .copy : []), "\(operation)")
                    if expected {
                        check("\(name) performed", pdfView.performDragOperation(info))
                        check("\(name) restored", controller.dropped.count == 1 && controller.dropped[0] is PDFDocument, "\(controller.dropped)")
                    }
                    check("\(name) not inserted", pdfView.string == "AB\nCD")
                    controller.dropped.removeAll()
                    board.releaseGlobally()
                }
            }
        }

        if failures > 0 { print("\(failures) failure(s)"); exit(1) }
        print("option drop: all checks passed")
    }
}
'''


def run(view_text, fm_text):
    helpers = "\n\n".join([
        extract_line(view_text, "private let dropGraphicsExtensions"),
        extract_block(view_text, "func resolvedDropPath("),
        extract_block(view_text, "func droppedFilesInsertionText("),
    ])
    constants = "\n".join(line for line in view_text.splitlines()
                          if line.startswith("private let importExtensions") or line.startswith("private let legacyFilenamesType"))
    methods = "\n\n".join(extract_block(view_text, marker) for marker in [
        "private func filelist(",
        "private func filesToInsert(",
        "private func importOperation(",
        "private func updateDragOperation(",
        "override func draggingEntered(",
        "override func draggingExited(",
        "override func draggingUpdated(",
        "override func performDragOperation(",
        "func insertDroppedFiles(",
        "override func concludeDragOperation(",
    ]) + "\n" + extract_line(view_text, "private var importDragOperation")
    with tempfile.TemporaryDirectory(prefix="option-drop-") as directory:
        path = Path(directory)
        main = MAIN.replace("__CONSTANTS__", constants).replace("__HELPERS__", helpers).replace("__METHODS__", methods)
        (path / "main.swift").write_text(main)
        (path / "FileManager.swift").write_text(
            "import Foundation\nextension FileManager {\n" + extract_block(fm_text, "func isDirectory(") + "\n}\n")
        build = subprocess.run(["swiftc", "-parse-as-library", str(path / "main.swift"), str(path / "FileManager.swift"),
                                "-o", str(path / "test")], capture_output=True, text=True)
        if build.returncode:
            print(build.stderr[-3000:])
            return False
        files = path / "files"
        files.mkdir()
        result = subprocess.run([str(path / "test"), str(files.resolve())], capture_output=True, text=True, timeout=60)
        print(result.stdout.strip())
        return result.returncode == 0


def main():
    view_text = VIEW.read_text()
    fm_text = FILEMANAGER.read_text()
    if not run(view_text, fm_text):
        sys.exit(1)
    if "--mutations" not in sys.argv:
        return
    mutations = [
        ("without the Option key", "guard optionKeyIsDown, isEditable else", "guard isEditable else"),
        ("in a view that cannot be edited", "guard optionKeyIsDown, isEditable else", "guard optionKeyIsDown else"),
        ("folders inserted", "&& !FileManager.default.isDirectory(atPath: $0) })", "})"),
        ("aliases kept", ".map(resolvedDropPath)", ""),
        ("symbolic links resolved", "(try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,", ""),
        ("extension case kept", "pathExtension.lowercased()", "pathExtension"),
        ("sty with its extension", 'case "sty": return "\\\\usepackage{\\(base)}\\n"', 'case "sty": return "\\\\usepackage{\\(path)}\\n"'),
        ("no line feed", 'return "\\\\includegraphics{\\(path)}\\n"', 'return "\\\\includegraphics{\\(path)}"'),
        ("empty brackets back", 'return "\\\\includegraphics{\\(path)}\\n"', 'return "\\\\includegraphics[]{\\(path)}\\n"'),
        ("only the first file", "    }.joined()", "    }.prefix(1).joined()"),
        ("Illustrator files read with \\input", '["pdf", "ai", "png",', '["pdf", "png",'),
        ("no undo", "        if shouldChangeText(in: range, replacementString: text) {\n            replaceCharacters",
         "        if true {\n            replaceCharacters"),
        ("cursor before the insertion", "setSelectedRange(NSRange(location: range.location + text.nsLength, length: 0))",
         "setSelectedRange(NSRange(location: range.location, length: 0))"),
        ("caret does not follow", "                setSelectedRange(NSRange(location: index, length: 0))\n            }\n            operation = .copy",
         "            }\n            operation = .copy"),
        ("Option state fixed on entering", "    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {\n        updateDragOperation(sender)",
         "    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {\n        currentDragOperation"),
        ("preamble reads files", "        guard self === controller.sourceTextView else { return [] }\n\n        let pboard",
         "        let pboard"),
        ("a drop no longer inserted is read", "        guard !importOperation(for: sender).isEmpty else {\n            draggingState = false\n            return false\n        }\n", ""),
        ("border left on a refused drop", "            draggingState = false\n            return false\n", "            return false\n"),
        ("PDF data without the annotation", "            for annotation in page.annotations where Utility.isTeX2imgAnnotation(annotation) {\n                return .copy\n            }\n            return []",
         "            return .copy"),
        ("import extension case kept", "importExtensions.contains(ext.lowercased())", "importExtensions.contains(ext)"),
        ("Option drop reads the file", "        if let files = filesToInsert(sender) {\n            let index",
         "        if false, let files = filesToInsert(sender) {\n            let index"),
    ]
    survived = []
    for name, old, new in mutations:
        assert view_text.count(old) == 1, name
        print(f"-- mutation: {name}")
        if run(view_text.replace(old, new), fm_text):
            survived.append(name)
    if survived:
        print("mutations not detected:", survived)
        sys.exit(1)
    print(f"all {len(mutations)} mutations detected")


main()
