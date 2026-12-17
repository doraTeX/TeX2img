#!/usr/bin/env python3
"""The error for a program that cannot be found names it (ControllerG.swift): by its path, or, when no path is set (the
first launch with no Ghostscript found, or an emptied field), by its row in Settings, never with an empty name.
notFoundName is compiled on its own; the three checks in the GUI must use it. --mutations changes key parts and the test
must fail."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Sources/Controllers/ControllerG.swift"

HARNESS = r'''
import Foundation

enum Probe {
%s
}

precondition(Probe.notFoundName(path: "", settingsRow: "Ghostscript") == "Ghostscript")
precondition(Probe.notFoundName(path: "  ", settingsRow: "LaTeX") == "LaTeX")
precondition(Probe.notFoundName(path: "/usr/local/bin/gs", settingsRow: "Ghostscript") == "/usr/local/bin/gs")
print("notFoundName: OK")
'''

CALLS = [
    'showNotFoundError(Self.notFoundName(path: latexPath, settingsRow: "LaTeX"))',
    'showNotFoundError(Self.notFoundName(path: gsPath, settingsRow: "Ghostscript"))',
    'showNotFoundError(Self.notFoundName(path: dviDriverPath, settingsRow: NSLocalizedString("DVI driver", comment: "")))',
]


def check(source):
    match = re.search(r"    static func notFoundName\(path: String, settingsRow: String\) -> String \{\n.*?\n    \}\n", source, re.S)
    if not match:
        print("FAIL: notFoundName is missing", file=sys.stderr)
        return 1
    for call in CALLS:
        if source.count(call) != 1:
            print(f"FAIL: not used: {call}", file=sys.stderr)
            return 1
    body = source[source.index("    func latexExists(atPath latexPath: String"):source.index("    func showDirectiveError(")]
    if re.search(r"showNotFoundError\((latexPath|gsPath|dviDriverPath)\)", body):
        print("FAIL: a path is shown without notFoundName", file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory(prefix="tex2img-not-found-name-") as directory:
        path = Path(directory) / "main.swift"
        path.write_text(HARNESS % match.group(0))
        build = subprocess.run(["xcrun", "swiftc", str(path), "-o", str(Path(directory) / "test")], capture_output=True, text=True)
        if build.returncode:
            sys.stderr.write(build.stderr)
            return 1
        result = subprocess.run([str(Path(directory) / "test")], capture_output=True, text=True, timeout=60)
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        return result.returncode


def main():
    source = SOURCE.read_text()
    if check(source):
        return 1
    if "--mutations" in sys.argv:
        mutations = {
            "the path always": ("        path.trimmingCharacters(in: .whitespaces).isEmpty ? settingsRow : path\n", "        path\n"),
            "blank not trimmed": ("path.trimmingCharacters(in: .whitespaces).isEmpty", "path.isEmpty"),
            "gs shown by its path": (CALLS[1], "showNotFoundError(gsPath)"),
            "DVI driver shown by its path": (CALLS[2], "showNotFoundError(dviDriverPath)"),
        }
        for name, (old, new) in mutations.items():
            assert source.count(old) == 1, name
            if check(source.replace(old, new)) == 0:
                print(f"FAIL: the mutation went unnoticed: {name}", file=sys.stderr)
                return 1
            print("DETECTED", name)
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
