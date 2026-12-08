#!/usr/bin/env python3
"""Settings › Themes: the Quick Look of a theme (the eye at the end of a row, the Space bar), as TeXShop 6.00 has it.

Builds the theme list off screen with the popover's own method that shows it replaced, and checks the sample (colors,
font, braces and what they enclose, selection) and when it opens, follows, moves and closes.

Usage: python3 tests/test_theme_quick_look.py [--mutations]
With --mutations, each mutation of the sources is checked to make the test fail.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = [
    "Sources/Settings/SettingsUI.swift",
    "Sources/Settings/ThemeStore.swift",
    "Sources/Settings/ThemeSettingsController.swift",
    "Sources/Settings/ThemeSamplePreview.swift",
    "Sources/Editor/SourceSyntax.swift",
    "Sources/Editor/MyLayoutManager.swift",
    "Sources/Editor/MyATSTypesetter.swift",
    "Sources/Editor/AutoSelectTextField.swift",
    "Sources/Extensions/AppKit/NSColor-DefaultColor.swift",
    "Sources/Extensions/AppKit/NSColor-Extension.swift",
    "Sources/Extensions/AppKit/NSApplication-Extension.swift",
    "Sources/Extensions/AppKit/NSApperance-Extension.swift",
    "Sources/Extensions/Foundation/NSDictionary-Extension.swift",
]

LIST = "Sources/Settings/ThemeSettingsController.swift"
# (file, text, replacement, what the mutation breaks)
MUTATIONS = [
    (LIST, "        if themeTable.window?.firstResponder !== themeTable { themeTable.window?.makeFirstResponder(themeTable) }\n", "",
     "a click on the eye leaves the keyboard where it was"),
    ("Sources/Settings/ThemeSamplePreview.swift", "shownTitle = title\n        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)",
     "shownTitle = title\n        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)", "the sample on the trailing side"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            layout.addTemporaryAttribute(.backgroundColor, value: drawn(.enclosedContent), forCharacterRange: enclosed)\n",
     "", "what the braces enclose"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        if enclosed.location != NSNotFound, enclosed.length >= 2 {",
     "        if enclosed.location == NSNotFound, enclosed.length >= 2 {", "the matched braces"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        let fullwidth = ThemeLibrary.fullwidthAttributes(of: colors)\n",
     "        let fullwidth: [NSAttributedString.Key: Any]? = nil\n", "the fullwidth characters the theme has a color for"),
    ("Sources/Settings/ThemeSamplePreview.swift", "source.pointSize > largestFontSize ? NSFont(descriptor: source.fontDescriptor, size: largestFontSize) ?? source : source",
     "source.pointSize > largestFontSize ? NSFont.userFixedPitchFont(ofSize: largestFontSize) ?? source : source", "the largest size in the same typeface"),
    ("Sources/Settings/ThemeSamplePreview.swift", "source.pointSize > largestFontSize ? NSFont(descriptor",
     "source.pointSize > 96 ? NSFont(descriptor", "the largest size of the sample"),
    ("Sources/Settings/ThemeSamplePreview.swift", "fullwidth \\u{FF21}\\u{FF22}\\u{FF23}.", "fullwidth ABC.", "the fullwidth letters of the sample"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        \\tIndex", "        Index", "the tab of the sample"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        let layout = MyLayoutManager { InvisibleMarkers(tab: tabMarker, color: invisible) }\n",
     "        let layout = NSLayoutManager()\n", "the source's layout manager draws the sample"),
    ("Sources/Settings/ThemeSamplePreview.swift", "InvisibleMarkers(tab: tabMarker, color: invisible)", "InvisibleMarkers(color: invisible)", "the marker of the tab"),
    ("Sources/Settings/ThemeSamplePreview.swift", "InvisibleMarkers(tab: tabMarker, color: invisible)", "InvisibleMarkers(tab: tabMarker, newLine: \"\u00ac\", space: \"\u00b7\", color: invisible)",
     "no other marks of invisible characters"),
    ("Sources/Settings/ThemeSamplePreview.swift", "invisible = drawn(.invisible)", "invisible = drawn(.text)", "the marker in the theme's color for invisible characters"),
    ("Sources/Settings/ThemeSamplePreview.swift", "let tabMarker = settings.tabMarker,", "let tabMarker = \"\u2023\",", "the kind of the tab marker Settings chooses"),
    ("Sources/Settings/ThemeSamplePreview.swift", "range(of: \"selection\")", "range(of: \"SyncTeX\")", "the word shown as selected"),
    ("Sources/Settings/ThemeSamplePreview.swift", "attributes: [.font: font,", "attributes: [.font: NSFont.systemFont(ofSize: 11),",
     "the source font"),
    ("Sources/Settings/ThemeSamplePreview.swift", "case .comment: layout.addTemporaryAttribute(.foregroundColor, value: drawn(.comment)",
     "case .comment: layout.addTemporaryAttribute(.foregroundColor, value: drawn(.command)", "comment color"),
    (LIST, "    @objc private func applicationDidResignActive(_ notification: Notification) {\n        preview.close()",
     "    @objc private func applicationDidResignActive(_ notification: Notification) {\n        _ = 0", "closes when TeX2img is left"),
    (LIST, "guard let window = themeTable.window, notification.object as? NSWindow === window else",
     "guard let window = themeTable.window, notification.object as? NSWindow !== window else", "closes with its own window only"),
    (LIST, "    private func reloadList() {\n        preview.close()\n", "    private func reloadList() {\n", "closes when the list is read again"),
    (LIST, "        // The sample is of a theme under its name: it does not stay while the name is typed.\n        preview.close()\n", "",
     "closes when a name is edited"),
    (LIST, "guard library.store.hasFile(exactlyNamed: title), let colors", "guard let colors",
     "no sample of a theme renamed elsewhere", "case-insensitive"),
    (LIST, "if !handlingKey { previewFollowsSelection(bringingRowIntoView: false) }", "",
     "follows a selection"),
    (LIST, "if !event.isARepeat { toggleQuickLook(themeTable) }", "toggleQuickLook(themeTable)", "the Space bar held down"),
    (LIST, "        typedNameTookSpace = true\n", "", "a space in a typed name"),
    (LIST, "if let themes, themes.spaceBeingHandled === event { return }", "", "the Space bar stays in the list"),
    (LIST, "        if modifiers.isEmpty, characters == \"\\u{1b}\", themes.preview.shownTitle != nil {", "        if false {",
     "Escape closes the sample"),
    (LIST, "        previewScrollOrigin = themeTable.enclosingScrollView?.contentView.bounds.origin ?? .zero\n        outerOriginsAtPreview = outerScrollOrigins()\n        preview.move(relativeTo: rect, of: themeTable)",
     "        preview.close()", "moves with its row"),
    (LIST, "        if outerScrollOrigins() != outerOriginsAtPreview { previewMovesWithRow() }", "", "moves when the pane scrolls"),
    (LIST, "        if newWindow == nil { themes?.preview.close() }", "", "closes when the list leaves its window"),
    (LIST, "if let new = renamedTo, renamedFrom == title { title = new }", "", "the eye of a theme being renamed"),
    (LIST, "guard themeTable.window?.makeFirstResponder(themeTable) == true, !renameFailed else", "guard themeTable.window?.makeFirstResponder(themeTable) == true else",
     "the eye of a theme whose new name is taken"),
    (LIST, "ThemeStore.showsSample(colors, reference: sampleReference) else", "ThemeStore.isTheme(colors) else", "a color that is not one"),
    (LIST, "guard library.store.hasFile(exactlyNamed: title), let colors", "guard library.store.existingTitle(for: title) == title, let colors",
     "a file of another extension", "case-insensitive"),
    ("Sources/Settings/ThemeStore.swift", "        return hasColor || !entries", "        return hasColor", "a theme of a title only"),
    ("Sources/Settings/ThemeStore.swift", "            if value is [Any], colorKeys.contains(key) { hasColor = true }", "            hasColor = true",
     "a file of other settings"),
    ("Sources/Settings/ThemeStore.swift", "            } else if let expected, kind(value) != kind(expected) {", "            } else if false {",
     "a value of another kind than the reference's"),
    ("Sources/Settings/ThemeStore.swift", "            if colorKeys.contains(key) || (expected == nil && value is [Any]) {", "            if colorKeys.contains(key) {",
     "another array must be numbers"),
    ("Sources/Settings/ThemeStore.swift", "guard let array = value as? [Any], array.count >= 3,", "guard let array = value as? [Any], array.count == 3 || array.count == 4,",
     "a color of five numbers"),
    ("Sources/Settings/ThemeStore.swift", "array.prefix(4).allSatisfy({ ($0 as? NSNumber)?.doubleValue.isFinite == true })",
     "array.allSatisfy({ ($0 as? NSNumber)?.doubleValue.isFinite == true })", "a number past the four read"),
    ("Sources/Settings/ThemeStore.swift", "!drawnKeys.contains(key) || array.prefix", "array.prefix", "a color TeX2img does not draw"),
    ("Sources/Settings/ThemeStore.swift", "        if colors[ThemeRole.marker.key] == nil { drawnKeys.insert(\"SyntaxMarker\") }\n",
     "", "SyntaxMarker of earlier themes is drawn"),
    ("Sources/Settings/ThemeStore.swift", "        if colors[ThemeRole.marker.key] == nil { drawnKeys.insert(\"SyntaxMarker\") }",
     "        drawnKeys.insert(\"SyntaxMarker\")", "SyntaxMarker is drawn only without SyntaxMarkerCurly"),
    (LIST, "guard listTitles.contains(title), offersQuickLook, let colors = sampleColors(of: title) else",
     "guard listTitles.contains(title), offersQuickLook, library.store.hasFile(exactlyNamed: title), let colors = library.store.read(title: title) else",
     "the Space bar asks whether the colors show a sample"),
    ("Sources/Settings/ThemeStore.swift", "ThemeRole.allCases.filter { !ThemeSystemColor.uses($0, in: colors) }.map(\\.key)",
     "ThemeRole.allCases.map(\\.key)", "a color the system's replaces is not drawn"),
    ("Sources/Settings/ThemeStore.swift", "ThemeRole.allCases.filter { !ThemeSystemColor.uses($0, in: colors) }.map(\\.key)",
     "ThemeRole.allCases.filter { $0 != .cursor && $0 != .selection }.map(\\.key)", "the cursor and the selection of the theme are drawn"),
    ("Sources/Settings/ThemeStore.swift", "            let expected = reference?[key]\n",
     "            if ThemeSystemColor.roles.contains(where: { $0.key == key && ThemeSystemColor.uses($0, in: colors) }) { continue }\n"
     "            let expected = reference?[key]\n", "a color the system's replaces must still be a color"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            let scroll = NSScrollView(frame: content.bounds)",
     "            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: size.width, height: min(size.height, full.height)))",
     "the scroll view fills the popover"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        let scrollerStyle = NSScroller.preferredScrollerStyle\n",
     "        let scrollerStyle = NSScroller.Style.overlay\n", "the scrollers preferred when the sample opens"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        if let window = view.window, let visible = visibleScreenFrame(window) {",
     "        guard view.window.flatMap(visibleScreenFrame) != nil else { close(); return }\n        if let window = view.window, let visible = visibleScreenFrame(window) {",
     "a sample without a screen"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            room = Self.room(besideRect: anchor, inScreenFrame: visible)",
     "            room = NSSize(width: visible.width - 32, height: visible.height - 32)", "the room beside the row"),
    (LIST, "    @objc private func scrollerStyleDidChange(_ notification: Notification) {\n        preview.close()",
     "    @objc private func scrollerStyleDidChange(_ notification: Notification) {\n        _ = 0", "closes when the scrollers change"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        if !across && !down {", "        if true {", "a large sample scrolls"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        popover.contentSize = size", "        popover.contentSize = sample.frame.size", "the popover fits the screen"),
    (LIST, " || preview.closed(title: title, atPressOf: NSApp.currentEvent)", "", "the click whose press closed the sample"),
    (LIST, "            document.scrollToVisible(document.convert(rect, from: themeTable))\n", "",
     "the pane brings the row into view"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            down = down || frame.height > room.height\n", "            _ = room\n",
     "a legacy scroller without room below makes the sample scroll down"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            scroll.hasHorizontalScroller = across\n",
     "            scroll.hasHorizontalScroller = across && scrollerStyle == .legacy\n", "the horizontal scroller with overlay scrollers"),
    (LIST, "        preview.show(title: title, colors: colors, settings: settings, relativeTo: rect, of: themeTable)",
     "        var forced = settings\n        forced.font = NSFont.systemFont(ofSize: 11)\n"
     "        preview.show(title: title, colors: colors, settings: forced, relativeTo: rect, of: themeTable)", "the font Settings hands the list"),
    (LIST, "        if themeTable.selectedRow == rowBeforeKey && origin != scrollOriginBeforeKey {\n            previewMovesWithRow()",
     "        if themeTable.selectedRow == rowBeforeKey && origin != scrollOriginBeforeKey {\n            preview.close()",
     "End moves the sample with its row"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        popover.delegate = self\n", "        popover.delegate = nil\n", "the popover tells the sample it closes"),
    ("Sources/Settings/ThemeSamplePreview.swift", "            scroll.documentView = sample\n",
     "            if across { sample.setFrameSize(NSSize(width: sample.frame.width - 64, height: sample.frame.height)) }\n"
     "            scroll.documentView = sample\n", "the sample that scrolls is whole"),
    ("Sources/Settings/ThemeSamplePreview.swift", "shownTitle = title\n        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)",
     "shownTitle = title\n        NSPopover().show(relativeTo: rect, of: view, preferredEdge: .maxX)", "the popover that holds the sample is shown"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        forgetSample()\n        popover?.close()\n", "        forgetSample()\n        _ = popover\n",
     "the popover is told to close"),
    ("Sources/Settings/ThemeSamplePreview.swift", "        popover.appearance = sample.appearance\n", "        popover.appearance = NSAppearance(named: .aqua)\n",
     "the popover has the appearance of the theme"),
    (LIST, "guard themeTable.window?.makeFirstResponder(themeTable) == true, !renameFailed", "guard !renameFailed",
     "the eye takes the name being edited before it looks the theme up"),
    (LIST, "if let new = renamedTo, renamedFrom == title { title = new }", "if let new = renamedTo { title = new }",
     "the eye of another row while a name is edited"),
    (LIST, "    override func scrollRowToVisible(_ row: Int) {", "    func unusedScrollRowToVisible(_ row: Int) {",
     "the list scrolls with the system's animation"),
    (LIST, "            if selected >= 0 && selected != rowBeforeKey && !isEditingName { bringRowIntoView(selected) }\n", "",
     "a row an arrow key selects without a sample stays hidden in the pane"),
    (LIST, "            if selected >= 0 && selected != rowBeforeKey && !isEditingName { bringRowIntoView(selected) }",
     "            if selected >= 0 && !isEditingName { bringRowIntoView(selected) }", "a key that leaves the selection scrolls the pane"),
]


def mutate(work, index):
    path, old, new = MUTATIONS[index][:3]
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        text = f.read()
    if text.count(old) != 1:
        raise SystemExit(f"mutation {index}: the text is not found once in {path}: {old}")
    target = os.path.join(work, "mutated", path)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as f:
        f.write(text.replace(old, new))
    return path, target


# Narrow screens, where the sample scrolls in its popover, with either kind of scrollers (as TeXShop 6.00 tests it).
NARROW_SCREENS = [(800, 560, "overlay"), (640, 440, "legacy")]


def run(work, replaced=None, quiet=False, screens=()):
    binary_dir = os.path.join(work, "bin")
    shutil.rmtree(binary_dir, ignore_errors=True)
    os.makedirs(binary_dir)
    domain = defaults_guard.unique_tool_name("theme-quick-look")
    binary = os.path.join(binary_dir, domain)
    main_file = os.path.join(work, "main.swift")
    shutil.copy(os.path.join(ROOT, "tests/ThemeQuickLookRegression.swift"), main_file)
    constants = os.path.join(work, "constants.swift")
    with open(os.path.join(ROOT, "Sources/Core/GlobalConstants.swift")) as source, open(constants, "w") as target:
        target.write("import Foundation\n")
        for line in source:
            if re.match(r'(let \w+Key = "[^"]*"|typealias Profile)', line):
                target.write(line)
    sources = []
    for s in SOURCES:
        sources.append(replaced[1] if replaced and replaced[0] == s else os.path.join(ROOT, s))
    compiled = subprocess.run(["xcrun", "swiftc", "-Onone", "-module-name", "ThemeQuickLook", *sources,
                               os.path.join(ROOT, "tests/MemoryDefaults.swift"), main_file, constants, "-o", binary],
                              capture_output=quiet, text=True)
    if compiled.returncode != 0:
        if quiet:
            sys.stderr.write(compiled.stderr)
        return "did not compile"
    shutil.copytree(os.path.join(ROOT, "Resources/Themes"), os.path.join(binary_dir, "Themes"))
    shutil.copytree(os.path.join(ROOT, "Resources/en.lproj"), os.path.join(binary_dir, "en.lproj"),
                    ignore=shutil.ignore_patterns("*.xib"))
    for screen in [None, *screens]:
        status = run_binary(work, binary, domain, quiet, screen)
        if status != "pass":
            return status if screen is None else "on a screen of %d x %d points with %s scrollers: " % screen + status
        if screen is not None and not quiet:
            print("PASS: the same on a screen of %d x %d points with %s scrollers, where the samples scroll" % screen)
    return "pass"


def run_binary(work, binary, domain, quiet, screen):
    """Runs the test built, on the screen of the Mac, or on `screen` (width, height, scrollers) when given."""
    name = "" if screen is None else "-%dx%d-%s" % screen
    home = os.path.join(work, "home" + name)
    shutil.rmtree(home, ignore_errors=True)
    os.makedirs(os.path.join(home, "Library/Application Support"))
    tmp = os.path.join(work, "tmp" + name)
    os.makedirs(tmp, exist_ok=True)
    scratch = os.path.join(work, "scratch" + name)
    shutil.rmtree(scratch, ignore_errors=True)
    os.makedirs(scratch)
    env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home, TMPDIR=tmp + "/")
    pinned = [] if screen is None else [str(screen[0]), str(screen[1]), screen[2]]
    result = subprocess.run([binary, scratch, *pinned, "-AppleLanguages", "(en)"], env=env, capture_output=True, text=True, timeout=300)
    if not quiet:
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        if result.returncode != 0:
            print(f"exit status {result.returncode}")
    wrote = defaults_guard.check_untouched(domain)
    if screen is not None and result.returncode == 0:
        # The run counts for the screen asked for only if the samples saw that screen and those scrollers.
        seen = re.search(r"^SCREEN SEEN (\d+) (\d+) (\w+)$", result.stdout, re.M)
        if not seen or (int(seen.group(1)), int(seen.group(2)), seen.group(3)) != tuple(screen):
            return ("wrote user defaults, and " if wrote else "") + "the samples saw another screen: " + (seen.group(0) if seen else "none")
    if wrote:
        return "wrote user defaults"
    # Only checks that ran to the end and failed count; a crash or another exit is the harness's failure.
    if result.returncode == 0 and "PASS: theme quick look" in result.stdout:
        return "pass"
    if result.returncode == 1 and re.search(r"^FAIL: \d+ check", result.stdout, re.M):
        return "fail"
    if result.returncode == 3:
        return "the test could not set up: " + " ".join(l for l in result.stdout.splitlines() if l.startswith("SETUP"))
    return f"ended with status {result.returncode}"


def main():
    work = tempfile.mkdtemp(prefix="tex2img-theme-quick-look-")
    try:
        # On the screen of the Mac, then on narrow screens, where the samples scroll in their popovers. The mutations
        # run on the screen of the Mac.
        status = run(work, screens=NARROW_SCREENS)
        if status != "pass":
            print(f"FAIL: theme quick look ({status})")
            return 1
        if "--mutations" in sys.argv:
            bad = 0
            # A file renamed in case only, or given ".PLIST", is still read under its old name only where names are
            # not told apart by case: there the mutations that read it so must be caught; elsewhere they do no harm.
            probe = os.path.join(work, "Case.probe")
            open(probe, "w").close()
            insensitive = os.path.exists(os.path.join(work, "case.PROBE"))
            os.remove(probe)
            for index, mutation in enumerate(MUTATIONS):
                what = mutation[3]
                if "case-insensitive" in mutation[4:] and not insensitive:
                    print(f"skipped mutation {index}: {what} (the folder tells names apart by case)")
                    continue
                replaced = mutate(work, index)
                status = run(work, replaced, quiet=True)
                if status == "fail":
                    print(f"killed mutation {index}: {what}")
                elif status == "pass":
                    bad += 1
                    print(f"SURVIVED mutation {index}: {what}")
                else:
                    bad += 1
                    print(f"BROKEN mutation {index}: {what} ({status})")
            if bad:
                return 1
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
