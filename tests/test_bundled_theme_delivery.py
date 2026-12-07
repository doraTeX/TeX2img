#!/usr/bin/env python3
"""Themes added to TeX2img reach the theme folder of earlier users, and a theme of the user's own with the name of one of
TeX2img's is never replaced (TeXShop 6.00). tests/BundledThemeDeliveryRegression.swift runs ThemeStore.swift, compiled as
it is, on folders in a temporary folder of its own, with TeX2img's themes and three made-up themes standing for themes a new
version adds: the real theme folder is never used, and no setting is read or written. --mutations changes key parts and
the test must fail."""
import os
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STORE = os.path.join(ROOT, "Sources/Settings/ThemeStore.swift")
EXTENSIONS = sorted(os.path.join(ROOT, "Sources/Extensions/AppKit", n) for n in os.listdir(os.path.join(ROOT, "Sources/Extensions/AppKit")) if n.endswith(".swift"))


def run(store_source):
    with tempfile.TemporaryDirectory(prefix="tex2img-theme-delivery-") as work:
        store = os.path.join(work, "ThemeStore.swift")
        with open(store, "w", encoding="utf-8") as f:
            f.write(store_source)
        main = os.path.join(work, "main.swift")
        with open(main, "w", encoding="utf-8") as f:
            f.write(open(os.path.join(ROOT, "tests/BundledThemeDeliveryRegression.swift"), encoding="utf-8").read())
        name = defaults_guard.unique_tool_name("theme-delivery")
        binary = os.path.join(work, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img", "-import-objc-header",
                        os.path.join(ROOT, "Sources/Core/Bridging-Header-G.h"), store, *EXTENSIONS, main, "-o", binary], check=True)
        home = os.path.join(work, "home")
        os.makedirs(os.path.join(home, "Library"))
        folders = os.path.join(work, "folders")
        os.makedirs(folders)
        try:
            result = subprocess.run([binary, os.path.join(ROOT, "Resources/Themes"), folders], capture_output=True, text=True,
                                    env=dict(os.environ, CFFIXED_USER_HOME=home, HOME=home), timeout=120)
        finally:
            # A folder the test locks is unlocked before it is removed.
            for path, dirs, _ in os.walk(folders):
                for d in dirs:
                    os.chmod(os.path.join(path, d), 0o755)
        untouched = defaults_guard.check_untouched(name)
        return result, untouched


def main():
    source = open(STORE, encoding="utf-8").read()
    problems = []
    if "        store.installBundledThemes(from: ThemeStore.bundledDirectory)\n" not in source:
        problems.append("the themes are not installed when the library is prepared at launch")
    for problem in problems:
        print("FAIL:", problem, file=sys.stderr)
    result, untouched = run(source)
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    if result.returncode or untouched or problems:
        return 1
    if "--mutations" in sys.argv:
        mutations = {
            "a theme of the user's own counts as TeX2img's": ("            if theirs == data || (colors(theirs)", "            if true || (colors(theirs)"),
            "the themes of earlier versions are looked at again": ("Self.uniqueNames(delivered ?? Self.themesBeforeDelivery)", "Self.uniqueNames(delivered ?? [])"),
            "a name the user's theme left stays the user's": ("                own.removeAll { Self.nameKey($0) == Self.nameKey(name) }\n", ""),
            "names are compared in their case": ("    static func nameKey(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }",
                                                 "    static func nameKey(_ name: String) -> String { name.precomposedStringWithCanonicalMapping }"),
            "a theme that was not written counts as copied": ("if (try? data.write(to: target, options: .withoutOverwriting)) != nil { sent.append(name) }",
                                                              "try? data.write(to: target, options: .withoutOverwriting); sent.append(name)"),
            "the repair takes the user's theme for TeX2img's": (" && !Self.names(usersOwn, contain: title) {", " {"),
            "the color update changes a theme of the user's own": ("for theme in themes where !Self.names(usersOwn, contain: theme) {", "for theme in themes {"),
            "a damaged theme of the user's own read from TeX2img's": ("store.isDamaged(title: title) && !store.isUsersOwn(title)", "store.isDamaged(title: title)"),
            "the record is not kept": ("        try? data.write(to: directory.appendingPathComponent(Self.bundledRecordName), options: .atomic)\n", ""),
            "the copy runs only for a new folder": ("        let usersOwn = deliverBundledThemes(from: bundled)?.usersOwn ?? []\n", "        let usersOwn: [String] = []\n"),
        }
        for label, (old, new) in mutations.items():
            assert source.count(old) == 1, label
            mutated, _ = run(source.replace(old, new))
            if mutated.returncode == 0 or "FAIL" not in mutated.stderr:
                print(f"FAIL: the mutation went unnoticed: {label}", file=sys.stderr)
                return 1
            print("DETECTED", label, mutated.stderr.strip().splitlines()[0])
    return 0


if __name__ == "__main__":
    sys.exit(main())
