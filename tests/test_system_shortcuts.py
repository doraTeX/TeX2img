#!/usr/bin/env python3
"""Checks that a key a shortcut of macOS takes first is left out of the menu and kept for the command
(tests/SystemShortcutsRegression.swift), and that Show Help menu and Move focus to next window take the keys that type
their character, as AppKit matches them (TeXShop 6.01). The shortcuts are the test's own; nothing of the Mac is read, no
window is shown, and the defaults are in memory. With --mutations, checks that broken versions fail.
"""
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Sources/Settings/KeyboardShortcuts.swift")

# (name, text of the source, its replacement, a check that must fail)
MUTATIONS = [
    ("help-by-place", "let byCharacter = entry.character.map { !$0.isEmpty } == true && entry.modifiers & carbonGlobe == 0",
     "let byCharacter = false", "on a French layout Zoom In keeps"),
    ("help-no-character", "                entry.character = character\n", "", "Show Help menu has the character of its default key"),
    ("help-saved-character-ignored", "            return String(Character(scalar)).lowercased()", '            return "/"',
     "Show Help menu given another key has that key's character"),
    ("help-function-key-character", "            guard c > 0x20, c < 0x7f, let scalar = Unicode.Scalar(c) else { return nil }",
     "            guard let scalar = Unicode.Scalar(c) else { return nil }", "Show Help menu on a key without a character"),
    ("help-unshifted-only", "for needed: NSEvent.ModifierFlags in [[], .shift, .option, [.shift, .option]] {",
     "for needed: NSEvent.ModifierFlags in [[]] {", "on a French layout Show Help menu is Shift-Command-:"),
    ("help-shifted-only", "for needed: NSEvent.ModifierFlags in [[], .shift, .option, [.shift, .option]] {",
     "for needed: NSEvent.ModifierFlags in [.shift] {", "on a US layout Show Help menu is Shift-Command-/"),
    ("help-any-key", "                        .elementsEqual(character.utf16) else { continue }",
     "                        .elementsEqual(character.utf16) || true else { continue }", "on a French layout Show Help menu is not Shift-Command-="),
    ("next-window-no-option", "for needed: NSEvent.ModifierFlags in [[], .shift, .option, [.shift, .option]] {",
     "for needed: NSEvent.ModifierFlags in [[], .shift] {", "on a German layout Move focus to next window given @ is Option-Command-L"),
    ("next-window-needed-modifiers-dropped", "carbonModifiers: carbonModifiers | carbon(fromFlags: needed.rawValue), layout: layout,",
     "carbonModifiers: carbonModifiers, layout: layout,", "on a US layout Move focus to next window given @ is Shift-Command-2"),
    ("next-window-by-place", "static let characterShortcuts: Set<Int> = [27, 98]", "static let characterShortcuts: Set<Int> = [98]",
     "Move focus to next window has the character of its key"),
    ("next-window-extra-modifiers", "                if typing.contains(where: { needed.isSuperset(of: $0) }) { continue }\n", "",
     "on a US layout Move focus to next window is Command-` alone"),
    ("help-control-key-counted", "            if first < 0x20 || first == 0x7f { continue }\n", "",
     "on a US layout Command-/ without Shift is not Show Help menu"),
    ("help-dead-key-dropped", "let first = plain.count == 1 ? plain.first! : 0x20", "let first = plain.count == 1 ? plain.first! : 0",
     "a dead key that types the character of Show Help menu with Shift is its key"),
    ("saved-character-not-number-drops-entry", "let savedCode = parameters[1] as? NSNumber, let savedModifiers = parameters[2] as? NSNumber else { continue }",
     "let _ = parameters as? [NSNumber], let savedCode = parameters[1] as? NSNumber, let savedModifiers = parameters[2] as? NSNumber else { continue }",
     "a saved key of Show Help menu that is not a number gives no character"),
]


def run(source_text):
    """The exit code and the output of the checks built with `source_text` as KeyboardShortcuts.swift."""
    work = tempfile.mkdtemp(prefix="tex2img-system-shortcuts-")
    try:
        source = os.path.join(work, "KeyboardShortcuts.swift")
        with open(source, "w") as f:
            f.write(source_text)
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/SystemShortcutsRegression.swift"), main_file)
        name = defaults_guard.unique_tool_name("system-shortcuts")
        binary = os.path.join(work, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "SystemShortcutsTest", source,
                        os.path.join(ROOT, "tests/MemoryDefaults.swift"), main_file, "-o", binary], check=True)
        home = os.path.join(work, "home")
        os.makedirs(home)
        env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home)
        out = subprocess.run([binary], env=env, timeout=120, capture_output=True, text=True)
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    production = open(SOURCE).read()
    code, output = run(production)
    print(output, end="")
    failed = code != 0
    if "--mutations" in sys.argv:
        for name, old, new, expected in MUTATIONS:
            if production.count(old) != 1:
                print(f"FAIL: mutation {name} does not apply ({production.count(old)})")
                failed = True
                continue
            code, output = run(production.replace(old, new))
            caught = code != 0 and f"FAIL: {expected}" in output
            print(f"{'PASS' if caught else 'FAIL'}: mutation {name} {'detected' if caught else 'missed'} ({expected})")
            failed = failed or not caught
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
