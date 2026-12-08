#!/usr/bin/env python3
"""The selection of a text view that is not the one in use, in a theme whose kind is not the window's: it is drawn as a
window of the theme's kind draws it (TeXShop 6.00). ThemeStore.swift and MyLayoutManager.swift are compiled as they are,
and text views in windows that are never shown are drawn into bitmaps. --mutations changes key parts and the test must
fail. Nothing is shown on screen."""
import os
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = ["Sources/Settings/ThemeStore.swift", "Sources/Editor/MyLayoutManager.swift", "Sources/Editor/MyATSTypesetter.swift"]
EXTENSIONS = sorted(os.path.join(ROOT, "Sources/Extensions/AppKit", n) for n in os.listdir(os.path.join(ROOT, "Sources/Extensions/AppKit")) if n.endswith(".swift"))
MUTATIONS = [
    ("Sources/Settings/ThemeStore.swift", "        let themeDark = luminance(textHere) > luminance(groundHere)\n        return themeDark == dark ? nil : other",
     "        return nil", "the window's gray for every theme"),
    ("Sources/Settings/ThemeStore.swift", "            return contrast(selectedHere, there) > contrast(selectedHere, here) ? other : nil",
     "            return other", "the other gray under white selected text"),
    ("Sources/Settings/ThemeStore.swift", "        if let color = selected, !dark, color == NSColor.selectedTextColor { selected = nil }\n", "",
     "the system's selected text color counted in a light window"),
    ("Sources/Settings/ThemeStore.swift", "guard let here = resolved(gray, in: appearance), let there = resolved(gray, in: other),\n              let textHere = resolved(text, in: appearance)",
     "guard let here = resolved(gray, in: appearance), let there = resolved(gray, in: other),\n              let textHere = resolved(view.textColor, in: appearance)",
     "the kind told by the view's text color"),
    ("Sources/Settings/ThemeStore.swift", "            first = character < selected.location ? NSMaxRange(cluster) : max(cluster.location, at)",
     "            first = max(first, at)", "glyphs drawn as one split"),
    ("Sources/Settings/ThemeStore.swift", "        var index = firstSelection(after: characters.location, in: ranges)", "        var index = 0",
     "every selection looked at"),
    ("Sources/Settings/ThemeStore.swift", "        let ranges = view?.selectedRanges ?? []\n", "        let ranges = (view?.selectedRanges ?? []).map { NSValue(range: $0.rangeValue) }\n",
     "every selected range read first"),
    ("Sources/Editor/MyLayoutManager.swift", "        if let appearance { inactiveSelectionAppearance = appearance }\n", "",
     "the selected text not drawn as the other window"),
    ("Sources/Editor/MyLayoutManager.swift", "        if let color = inactiveSelectionTextColor { context.setFillColor(color.cgColor) }\n", "",
     "the selected glyphs keep their colors"),
    ("Sources/Editor/MyLayoutManager.swift", "            inactiveSelectionTextColor = selected ? selectedText : nil", "            inactiveSelectionTextColor = selectedText",
     "every glyph in the selected text color"),
    ("Sources/Editor/MyLayoutManager.swift", "    override func fillBackgroundRectArray(", "    func unusedFillBackgroundRectArray(",
     "the layout manager fills as AppKit"),
]


def run(sources, label):
    with tempfile.TemporaryDirectory(prefix="tex2img-inactive-selection-") as work:
        paths = []
        for name in FILES:
            path = os.path.join(work, os.path.basename(name))
            with open(path, "w", encoding="utf-8") as f:
                f.write(sources[name])
            paths.append(path)
        main = os.path.join(work, "main.swift")
        with open(main, "w", encoding="utf-8") as f:
            f.write(open(os.path.join(ROOT, "tests/InactiveSelectionRegression.swift"), encoding="utf-8").read())
        name = defaults_guard.unique_tool_name("inactive-selection")
        binary = os.path.join(work, name)
        built = subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img", "-import-objc-header", os.path.join(ROOT, "Sources/Core/Bridging-Header-G.h"),
                                *paths, *EXTENSIONS, main, "-o", binary], capture_output=True, text=True)
        if built.returncode != 0:
            print(built.stderr, file=sys.stderr)
            return None, 0
        home = os.path.join(work, "home")
        os.makedirs(os.path.join(home, "Library"))
        result = subprocess.run([binary], capture_output=True, text=True, env=dict(os.environ, CFFIXED_USER_HOME=home, HOME=home))
        untouched = defaults_guard.check_untouched(name)
        return result, untouched


def main():
    sources = {name: open(os.path.join(ROOT, name), encoding="utf-8").read() for name in FILES}
    result, untouched = run(sources, "as it is")
    if result is None:
        return 1
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    if result.returncode != 0 or untouched != 0:
        return 1
    if "--mutations" in sys.argv:
        for name, old, new, label in MUTATIONS:
            if sources[name].count(old) != 1:
                print(f"FAIL: the mutation does not apply: {label}")
                return 1
            changed = dict(sources)
            changed[name] = sources[name].replace(old, new)
            result, _ = run(changed, label)
            if result is not None and result.returncode == 0:
                print(f"FAIL: the mutation went unnoticed: {label}")
                return 1
            first = (result.stderr.splitlines() or ["(build failed)"])[0] if result is not None else "(build failed)"
            print(f"DETECTED {label} {first[:160]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
