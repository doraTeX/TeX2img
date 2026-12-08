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
            "a theme of the user's own counts as TeX2img's": ("            if theirs == data || Self.isReservedName(name)", "            if true || Self.isReservedName(name)"),
            "the themes of earlier versions are looked at again": ("Self.uniqueNames(delivered ?? Self.themesBeforeDelivery)", "Self.uniqueNames(delivered ?? [])"),
            "a name the user's theme left stays the user's": ("                own = Self.removing(name, from: own)\n", ""),
            "names are compared in their case": (".folding(options: .caseInsensitive, locale: nil)", ""),
            "names are compared by lowercasing": (".folding(options: .caseInsensitive, locale: nil)", ".lowercased()"),
            "a theme that was not written counts as copied": ("            if copyWhole(theme.data, to: theme.target) { lists.delivered.append(theme.name) }",
                                                              "            _ = copyWhole(theme.data, to: theme.target); lists.delivered.append(theme.name)"),
            "the themes to copy are recorded as copied": ("BundledThemesRecord(delivered: sent, usersOwn: own, delivering: waiting + copying.map(\\.name))",
                                                          "BundledThemesRecord(delivered: sent + copying.map(\\.name), usersOwn: own, delivering: waiting)"),
            "the copies are recorded only at the end": ("            afterCopying?(lists)\n", ""),
            "a new folder is made without a record": ("        if isNew { makeDirectoryWithRecord() }", "        if isNew { try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true) }"),
            "a theme put under a name being copied is TeX2img's": ("            if theirs == data || Self.isReservedName(name)", "            if theirs == data || Self.isReservedName(name) || Self.names(started, contain: name)"),
            "a theme made under a name being copied is TeX2img's": ("                stillDelivering = Self.removing(added, from: delivering)\n                if !Self.names(updated, contain: added) { updated.append(added) }\n", ""),
            "the repair takes the user's theme for TeX2img's": ("isDamaged(title: title) && !isUsersOwn(title) {", "isDamaged(title: title) {"),
            "the color update changes a theme of the user's own": ("            if isUsersOwn(theme) { done = true; return }\n", ""),
            "a damaged theme of the user's own read from TeX2img's": ("(store.isDamaged(title: title) || store.existingTitle(for: title) == nil) && !store.isUsersOwn(title)", "(store.isDamaged(title: title) || store.existingTitle(for: title) == nil)"),
            "the record is not kept": ("            if !unchanged { _ = write(lists) }\n", ""),
            "the copy runs only for a new folder": ("        deliverBundledThemes(from: bundled)\n        for name in names {", "        for name in names {"),
            "a theme made in Settings under a removed name is TeX2img's":
                ("            if let added, !Self.names(updated, contain: added), Self.names(delivered, contain: added) { updated.append(added) }\n", ""),
            "every name made in Settings is recorded":
                ("!Self.names(updated, contain: added), Self.names(delivered, contain: added) {", "!Self.names(updated, contain: added) {"),
            "the old name is kept after a rename": ("            if let removed {\n                let kept", "            if false, let removed {\n                let kept"),
            "a change of case gives the name up": ("        if let added, let old = removed, Self.nameKey(added) == Self.nameKey(old) { removed = nil }\n", ""),
            "a failed action leaves the record changed": ("                    if let original { try? original.write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }\n", ""),
            "a theme of TeX2img's is renamed": ("            if let leaving, let keeps, keeps(leaving) {", "            if let leaving, let keeps, keeps(leaving) && false {"),
            "a record that is not understood is taken as missing": ("        guard let record = Self.understoodRecord(data) else { return .unreadable }", "        guard let record = Self.understoodRecord(data) else { return .missing }"),
            "a key given twice is read": ("              recordKeyCount(data) == record.count else { return nil }", "              true else { return nil }"),
            "a record followed by more is read": ("              XMLParser(data: data).parse(),\n", ""),
            "a record with another key is read": ("              record.keys.allSatisfy({ $0 == deliveredKey || $0 == usersOwnKey || $0 == deliveringKey }),\n", ""),
            "a record that is a link is read": ("if (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink { return .unreadable }",
                                                "if (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink && false { return .unreadable }"),
            "names a file cannot have are read": ("        return items.allSatisfy { ($0 as? String).map(isThemeFileName) == true }", "        return items.allSatisfy { $0 is String }"),
            "unsorted names are TeX2img's": (" || (delivered.map { !Self.names($0, contain: title) } ?? false)", ""),
            "the Lite and Dark themes may be the user's": ("        guard !title.isEmpty, !Self.isReservedName(title) else { return false }\n        switch", "        guard !title.isEmpty else { return false }\n        switch"),
            "the color updates go on with a record that cannot be read": ("              !bundledRecordIsUnreadable else { return update }", "              true else { return update }"),
            "nothing is planned before copying": ("        if !copying.isEmpty, let beforeCopying, !beforeCopying(lists) { return nil }\n", ""),
            "a file behind a link whose target is away is missing": ("            if lstat(current, &info) == 0 || errno != ENOENT { return false }\n", ""),
            "a file that cannot be looked at is missing": ("        return errorIsMissingFile(error) && folderIsReached(url.deletingLastPathComponent().path)", "        return true"),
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
