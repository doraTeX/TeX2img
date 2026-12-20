#!/usr/bin/env python3
"""SF Mono in the Font panel: the SF Mono fonts of Terminal are registered for TeX2img's process when it starts, so that
SF Mono can be chosen as the source font (Sources/Utility/TerminalSFMono.swift, Sources/App/AppDelegate.swift; TeXShop
6.01).

Checked: which files of a folder are taken (SF-Mono-*.otf, not the SF Mono Terminal fonts or other files); nothing is
registered when SF Mono can already be used or the folder has no such fonts; a file that is not a font fails, and a
folder where only some files are fonts registers those; the entry main() calls registers the fonts of Terminal only
when this Mac has no SF Mono of its own; the fonts of Terminal of this Mac, registered from a folder of links to them,
are registered for this process before the call returns (unregistering them succeeds), are then listed among the fonts
of the Font panel, and a source font saved as SF Mono from the panel is used as it is, while the default font and
Restore Default stay the monospaced system font at 13 points; main() registers them before NSApplicationMain.
It also checks that Terminal of this macOS still has its twelve SF-Mono-*.otf files: run it after each update of
macOS. Fonts are registered only for the test's own process. No window is shown. Where SF Mono is not installed, the
mutation that makes the entry ignore the installed families cannot be told apart and is skipped.

Usage: python3 tests/test_terminal_sf_mono.py [--mutations]
With --mutations, each mutation of the sources is checked to make the test fail.
"""
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REGISTRATION = "Sources/Utility/TerminalSFMono.swift"
SOURCE_FONT = "Sources/Utility/SourceFont.swift"
APP_DELEGATE = "Sources/App/AppDelegate.swift"

MUTATIONS = [
    ("no-skip", REGISTRATION, "        if families.contains(family) { return .alreadyAvailable }\n", ""),
    ("any-extension", REGISTRATION, ' && ($0 as NSString).pathExtension.lowercased() == "otf"', ""),
    ("any-name", REGISTRATION, '$0.hasPrefix("SF-Mono-") && ', ""),
    ("failure-hidden", REGISTRATION, "return failed < urls.count ? .registered : .failed",
     "return failed < urls.count ? .registered : .registered"),
    ("one-per-error", REGISTRATION,
     "                if let failedURLs = error.userInfo[kCTFontManagerErrorFontURLsKey as String] as? NSArray {\n"
     "                    failed += max(failedURLs.count, 1)\n"
     "                } else {\n"
     "                    failed += 1\n"
     "                }\n",
     "                _ = error\n                failed += 1\n"),
    # Detectable only where SF Mono is installed (and enabled): elsewhere the entry registers the fonts either way.
    ("entry-ignores-families", REGISTRATION, "return register(from: fontsFolder, families: families)",
     "return register(from: fontsFolder, families: families.isEmpty ? [] : [])"),
    ("any-failure-fails", REGISTRATION, "return failed < urls.count ? .registered : .failed",
     "return failed == 0 ? .registered : .failed"),
    ("not-in-main", APP_DELEGATE, "        TerminalSFMono.register()\n", ""),
]


def run_probe(texts):
    work = tempfile.mkdtemp(prefix="tex2img-terminal-sf-mono-")
    try:
        for path in (REGISTRATION, SOURCE_FONT, APP_DELEGATE):
            with open(os.path.join(work, os.path.basename(path)), "w") as f:
                f.write(texts[path])
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/TerminalSFMonoRegression.swift"), main_file)
        name = defaults_guard.unique_tool_name("terminal-sf-mono")
        binary = os.path.join(work, name)
        build = subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img", os.path.join(work, "TerminalSFMono.swift"),
                                os.path.join(work, "SourceFont.swift"), main_file, "-o", binary], capture_output=True, text=True)
        if build.returncode:
            return 2, build.stdout + build.stderr
        fonts = os.path.join(work, "fonts")
        os.makedirs(fonts)
        home = os.path.join(work, "home")
        os.makedirs(home)
        env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home, TMPDIR=work + "/")
        out = subprocess.run([binary, fonts, os.path.join(work, "AppDelegate.swift")], env=env, capture_output=True,
                             text=True, timeout=120)
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    texts = {path: open(os.path.join(ROOT, path)).read() for path in (REGISTRATION, SOURCE_FONT, APP_DELEGATE)}
    code, output = run_probe(texts)
    print(output, end="")
    failed = code != 0
    installed = "the entry registers nothing on a Mac with SF Mono installed" in output
    if "--mutations" in sys.argv:
        for name, path, old, new in MUTATIONS:
            if name == "entry-ignores-families" and not installed:
                print(f"SKIP: mutation '{name}' (SF Mono is not installed on this Mac, so the entry registers the fonts either way)")
                continue
            if texts[path].count(old) != 1:
                print(f"FAIL: mutation '{name}' does not apply")
                failed = True
                continue
            changed = dict(texts)
            changed[path] = texts[path].replace(old, new)
            result, out = run_probe(changed)
            if result == 2:
                print(f"FAIL: mutation '{name}' does not build\n{out}")
                failed = True
                continue
            bad = result != 0
            print(f"{'PASS' if bad else 'FAIL'}: {'detected' if bad else 'missed'} mutation: {name}")
            failed = failed or not bad
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
