#!/usr/bin/env python3
"""Checks that coloring gives only temporary colors and the theme gives the view its colors. No window is shown."""
import glob
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = sorted(glob.glob(os.path.join(ROOT, "Sources/Editor/*.swift"))) + [
    os.path.join(ROOT, p) for p in [
        "Sources/Settings/ThemeStore.swift",
        "Sources/Utility/UtilityG.swift",
        "Sources/Utility/Utility.swift",
        "Sources/Core/Types.swift",
        "Sources/Core/GlobalConstants.swift",
        "Sources/Controllers/MyGlyphPopoverController.swift",
    ]] + sorted(glob.glob(os.path.join(ROOT, "Sources/NSString/*.swift"))) + sorted(
    glob.glob(os.path.join(ROOT, "Sources/Extensions/Foundation/*.swift"))) + sorted(
    glob.glob(os.path.join(ROOT, "Sources/Extensions/AppKit/*.swift")))


def check_launch_gives_colors():
    """The launch gives both editors the theme's colors whatever profile was read, an empty one included."""
    text = open(os.path.join(ROOT, "Sources/Controllers/ControllerG.swift"), encoding="utf-8").read()
    start = text.index("if !loadLastProfileSuccess {")
    end = text.index("commandCompletionList = completionList", start)
    part = text[start:end]
    # Past the branch of a launch without a profile: the line at the indentation of the if.
    branch_end = part.index("\n        }\n")
    after = part[branch_end:]
    for view in ("sourceTextView", "preambleTextView"):
        if view + ".applyThemeColors()" not in after:
            print("FAIL: the launch does not give " + view + " the theme's colors after a profile was read")
            return 1
    return 0


def main():
    if check_launch_gives_colors():
        return 1
    work = tempfile.mkdtemp(prefix="tex2img-theme-colors-apart-")
    try:
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/ThemeColorsApartRegression.swift"), main_file)
        binary_dir = os.path.join(work, "bin")
        os.makedirs(binary_dir)
        name = defaults_guard.unique_tool_name("theme-colors-apart")
        binary = os.path.join(binary_dir, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img",
                        "-import-objc-header", os.path.join(ROOT, "Sources/Core/Bridging-Header-G.h"), "-licucore",
                        *SOURCES, os.path.join(ROOT, "tests/MemoryDefaults.swift"), main_file, "-o", binary], check=True)
        shutil.copytree(os.path.join(ROOT, "Resources/Themes"), os.path.join(binary_dir, "Themes"))
        home = os.path.join(work, "home")
        os.makedirs(os.path.join(home, "Library/Application Support"))
        env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home)
        code = subprocess.run([binary], env=env).returncode
        return code or defaults_guard.check_untouched(name)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
