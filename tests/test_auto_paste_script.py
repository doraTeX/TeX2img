#!/usr/bin/env python3
"""Checks the auto-paste AppleScripts line by line against what the Objective-C Converter wrote (one line each)."""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATHS = ["/tmp/a b/out-1.png", "/tmp/a b/out-2.png"]

MAIN = r'''
import Foundation
let paths = CommandLine.arguments.dropFirst(2).map { String($0) }
switch CommandLine.arguments[1] {
case "word": print(AutoPasteScript.word(paths), terminator: "")
case "powerpoint": print(AutoPasteScript.powerPoint(paths), terminator: "")
case "illustrator": print(AutoPasteScript.illustrator(paths, ungroup: false), terminator: "")
case "illustrator-ungroup": print(AutoPasteScript.illustrator(paths, ungroup: true), terminator: "")
default: print(AutoPasteScript.iWork(CommandLine.arguments[1]), terminator: "")
}
'''

SYSTEM_EVENTS = 'tell application "System Events" to (keystroke "v" using command down)'


def picture(path):
    return 'file name:(POSIX file "%s") as Unicode text, save with document:true}' % path


def expected_word(paths):
    lines = ['tell application "Microsoft Word"', "activate", "if version < 15 then", "tell selection",
             "set myStart to selection start", "set myEnd to selection end", "end tell", "tell active document",
             "set theRange to create range start myStart end myEnd"]
    lines += ["make new inline picture at theRange with properties {" + picture(p) for p in reversed(paths)]
    lines += ["end tell", "else", "tell active document", SYSTEM_EVENTS, "end tell", "end if", "end tell"]
    return "".join(line + "\n" for line in lines)


def expected_powerpoint(paths):
    lines = ['tell application "Microsoft PowerPoint"', "activate", "if version < 15 then",
             "set thisSlide to slide index of slide of view of active window",
             "tell slide thisSlide of active presentation"]
    for p in paths:
        lines += ["set thePicture to make new picture at end with properties {" + picture(p), "tell thePicture",
                  "scale height factor 1 scale scale from top left with relative to original size",
                  "scale width factor 1 scale scale from top left with relative to original size", "end tell"]
    lines += ["end tell", "else", "tell active presentation", SYSTEM_EVENTS, "end tell", "end if", "end tell"]
    return "".join(line + "\n" for line in lines)


def expected_iwork(app):
    lines = ['tell application "%s"' % app, "activate", "tell document", SYSTEM_EVENTS, "end tell", "end tell"]
    return "".join(line + "\n" for line in lines)


ILLUSTRATOR_PATHS = ["/tmp/a b/out-1.eps", '/tmp/q"uote\\back/out-2.eps']
MOVE = "move page items of selection of current document to end of current document"


def check_illustrator(binary):
    """The Illustrator script compiles, tries an alias first and the old POSIX file in the tell block last for each file,
    hides dialogs and puts the level back, and moves the embedded items only when ungrouping."""
    problems = []
    for mode, moves in (("illustrator", 0), ("illustrator-ungroup", len(ILLUSTRATOR_PATHS))):
        script = subprocess.run([binary, mode] + ILLUSTRATOR_PATHS, capture_output=True, text=True, check=True).stdout
        compiled = subprocess.run(["osacompile", "-o", os.devnull, "-e", script], capture_output=True, text=True)
        if compiled.returncode != 0:
            problems.append("%s does not compile: %s" % (mode, compiled.stderr.strip()))
        lines = script.splitlines()
        for path in ILLUSTRATOR_PATHS:
            quoted = '"%s"' % path.replace("\\", "\\\\").replace('"', '\\"')
            ways = [lines.index(line) for line in (
                "set placedFile to (POSIX file %s) as alias" % quoted,
                "set placedFile to POSIX file %s" % quoted,
                "set placedFile to %s" % quoted,
                "set placedItem to make new placed item in current document with properties {file path:(POSIX file %s)}" % quoted,
            ) if line in lines]
            if len(ways) != 4 or ways != sorted(ways):
                problems.append("%s: the four ways for %s are not alias, file, path, POSIX file in order" % (mode, path))
        if lines.count("repeat with placementMethod from 1 to 4") != len(ILLUSTRATOR_PATHS):
            problems.append("%s does not try all four ways for every file" % mode)
        delete = ("if (count page items of current layer of current document) > itemCount and class of page item 1 of "
                  "current layer of current document is placed item then delete page item 1 of current layer of current document")
        refused = [i for i, line in enumerate(lines) if line == "on error errorMessage number errorNumber"]
        deletes = [i for i, line in enumerate(lines) if line == delete]
        if len(deletes) != len(ILLUSTRATOR_PATHS) or any(not any(r < d < r + 8 for r in refused) for d in deletes):
            problems.append("%s does not delete the empty placed item that a refused way leaves" % mode)
        if script.count(MOVE) != moves:
            problems.append("%s moves %d times" % (mode, script.count(MOVE)))
        if "set user interaction level to never interact" not in lines or \
                lines.count('tell application "Adobe Illustrator" to set user interaction level to previousInteractionLevel') != 2:
            problems.append("%s does not hide dialogs and put the level back on both ends" % mode)
        if "if errorNumber is in {-128, -1743, -1744} then error errorMessage number errorNumber" not in lines:
            problems.append("%s does not stop at errors of permission or cancelling" % mode)
    return problems


def main():
    work = tempfile.mkdtemp(prefix="tex2img-autopaste-")
    try:
        main_file = os.path.join(work, "main.swift")
        with open(main_file, "w") as f:
            f.write(MAIN)
        binary = os.path.join(work, "autopaste")
        subprocess.run(["xcrun", "swiftc", os.path.join(ROOT, "Sources/Converter/AutoPasteScript.swift"),
                        os.path.join(ROOT, "Sources/Extensions/Foundation/String-Extension.swift"),
                        os.path.join(ROOT, "Sources/NSString/NSString-Extension.swift"), main_file,
                        "-o", binary], check=True)
        cases = [(["word"] + PATHS, expected_word(PATHS)), (["powerpoint"] + PATHS, expected_powerpoint(PATHS))]
        cases += [([app], expected_iwork(app)) for app in ("Pages", "Numbers", "Keynote")]
        failures = 0
        for args, expected in cases:
            actual = subprocess.run([binary] + args, capture_output=True, text=True, check=True).stdout
            if actual != expected:
                failures += 1
                print("FAIL: %s\n--- expected\n%s--- actual\n%s" % (args[0], expected, actual), file=sys.stderr)
        for problem in check_illustrator(binary):
            failures += 1
            print("FAIL: " + problem, file=sys.stderr)
        if failures:
            return 1
        print("Auto-paste script tests passed")
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
