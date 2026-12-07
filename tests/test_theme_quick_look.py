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
    ("Sources/Settings/ThemeSamplePreview.swift", "shownTitle = title\n        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)",
     "shownTitle = title\n        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)", "the sample on the trailing side"),
    ("Sources/Settings/ThemeSamplePreview.swift", "if settings.enclosedContent {", "if true {", "what braces enclose follows Settings"),
    ("Sources/Settings/ThemeSamplePreview.swift", "if settings.matchedBraces, enclosed", "if enclosed", "matched braces follow Settings"),
    ("Sources/Settings/ThemeSamplePreview.swift", "attributes: [.font: settings.font,", "attributes: [.font: NSFont.systemFont(ofSize: 11),",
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
    (LIST, "guard library.store.titles().contains(title), let colors", "guard let colors",
     "no sample of a theme renamed elsewhere"),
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
    (LIST, "ThemeStore.isTheme(colors), ThemeStore.hasReadableColors(colors) else", "ThemeStore.isTheme(colors) else", "a color that is not one"),
    (LIST, "guard library.store.titles().contains(title), let colors", "guard library.store.existingTitle(for: title) == title, let colors",
     "a file of another extension"),
    (LIST, " || preview.closed(title: title, atPressOf: NSApp.currentEvent)", "", "the click whose press closed the sample"),
    (LIST, "            document.scrollToVisible(document.convert(rect, from: themeTable))\n", "",
     "the pane brings the row into view"),
]


def mutate(work, index):
    path, old, new, _ = MUTATIONS[index]
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        text = f.read()
    if text.count(old) != 1:
        raise SystemExit(f"mutation {index}: the text is not found once in {path}: {old}")
    target = os.path.join(work, "mutated", path)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as f:
        f.write(text.replace(old, new))
    return path, target


def run(work, replaced=None, quiet=False):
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
    home = os.path.join(work, "home")
    shutil.rmtree(home, ignore_errors=True)
    os.makedirs(os.path.join(home, "Library/Application Support"))
    tmp = os.path.join(work, "tmp")
    os.makedirs(tmp, exist_ok=True)
    scratch = os.path.join(work, "scratch")
    os.makedirs(scratch, exist_ok=True)
    env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home, TMPDIR=tmp + "/")
    result = subprocess.run([binary, scratch, "-AppleLanguages", "(en)"], env=env, capture_output=True, text=True, timeout=300)
    if not quiet:
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        if result.returncode != 0:
            print(f"exit status {result.returncode}")
    if defaults_guard.check_untouched(domain):
        return "wrote user defaults"
    # Only checks that ran to the end and failed count; a crash or another exit is the harness's failure.
    if result.returncode == 0 and "PASS: theme quick look" in result.stdout:
        return "pass"
    if result.returncode == 1 and re.search(r"^FAIL: \d+ check", result.stdout, re.M):
        return "fail"
    return f"ended with status {result.returncode}"


def main():
    work = tempfile.mkdtemp(prefix="tex2img-theme-quick-look-")
    try:
        status = run(work)
        if status != "pass":
            print(f"FAIL: theme quick look ({status})")
            return 1
        if "--mutations" in sys.argv:
            bad = 0
            for index, (_, _, _, what) in enumerate(MUTATIONS):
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
