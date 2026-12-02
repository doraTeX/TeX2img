#!/usr/bin/env python3
"""Checks that a key a shortcut of macOS takes first is left out of the menu and kept for the command
(tests/SystemShortcutsRegression.swift). The shortcuts are the test's own; nothing of the Mac is read, no window is shown,
and the defaults are in memory.
"""
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    work = tempfile.mkdtemp(prefix="tex2img-system-shortcuts-")
    try:
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/SystemShortcutsRegression.swift"), main_file)
        name = defaults_guard.unique_tool_name("system-shortcuts")
        binary = os.path.join(work, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "SystemShortcutsTest",
                        os.path.join(ROOT, "Sources/Settings/KeyboardShortcuts.swift"),
                        os.path.join(ROOT, "tests/MemoryDefaults.swift"), main_file, "-o", binary], check=True)
        home = os.path.join(work, "home")
        os.makedirs(home)
        env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home)
        code = subprocess.run([binary], env=env, timeout=120).returncode
        return code or defaults_guard.check_untouched(name)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
