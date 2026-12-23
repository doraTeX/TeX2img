#!/usr/bin/env python3
"""Checks the auto-paste AppleScripts line by line, and the script that places files in Illustrator."""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

MAIN = r'''
import Foundation
let paths = CommandLine.arguments.dropFirst(2).map { String($0) }
switch CommandLine.arguments[1] {
case "failures":
    print([9997, 9998, -1712, -2740, nil].map { "\(PasteFailure(errorNumber: $0, message: "m"))" }.joined(separator: " "))
case "illustrator": print(AutoPasteScript.illustrator(paths, ungroup: false), terminator: "")
case "illustrator-ungroup": print(AutoPasteScript.illustrator(paths, ungroup: true), terminator: "")
case "sequence":SEQUENCE_CASES
default: AutoPasteScript.Step.allCases.forEach { print(AutoPasteScript.script(of: $0, appName: CommandLine.arguments[1], seconds: 7), terminator: "") }
}
'''

def expected_paste(app):
    """The scripts of the steps: the document is checked again, then the application in front just before the key."""
    count = "if (count %s) is 0 then error number 9997" % ("presentations" if app == "Microsoft PowerPoint" else "documents")
    front = 'if not (frontmost of application "%s") then error number 9998' % app
    steps = [['tell application "System Events" to count processes'],
             ['tell application "%s"' % app, "activate", count, "end tell", "repeat 50 times",
              'if frontmost of application "%s" then exit repeat' % app, "delay 0.1", "end repeat", front],
             ['tell application "%s"' % app, count, "end tell"],
             [front, 'tell application "System Events" to keystroke "v" using command down']]
    return "".join(line + "\n" for lines in steps for line in ["with timeout of 7 seconds"] + lines + ["end timeout"])


# How paste ends: the failure, how many scripts were compiled, and how many ran. Each case fails at one step.
SEQUENCE = r'''
func sequence(_ name: String, seconds: Double = 60, ours: @escaping (Int) -> Bool = { _ in true }, allowed: @escaping (Int) -> Bool = { _ in true }, slow: Double = 0, compiling: Double = 0, _ error: @escaping (Int) -> Int?) {
    var ran = 0, compiled = 0
    let end = AutoPasteScript.paste(into: "Pages", until: Date(timeIntervalSinceNow: seconds), clipboardIsOurs: { ours(compiled) }, keystrokesAllowed: { allowed(ran) }, compile: { _ in
      compiled += 1; Thread.sleep(forTimeInterval: compiling)
      return {
        ran += 1; Thread.sleep(forTimeInterval: slow)
        return error(ran).map { [NSAppleScript.errorNumber: $0, NSAppleScript.errorMessage: "m"] as NSDictionary }
      }
    })
    print("\(name): \(end.map { "\($0.failure)" } ?? "pasted") \(compiled) \(ran) \(end?.errorInfo == nil ? "-" : "info")")
}
'''
SEQUENCE_CASES = r'''
    sequence("ok") { _ in nil }
    sequence("clipboard", ours: { $0 < 4 }) { _ in nil }
    sequence("expired", seconds: 0) { _ in nil }
    sequence("slow", seconds: 2.9, slow: 0.7) { _ in nil }
    sequence("slow compiling", seconds: 1.9, compiling: 2) { _ in nil }
    sequence("System Events") { $0 == 1 ? -1712 : nil }
    sequence("application") { $0 == 2 ? -1712 : nil }
    sequence("System Events at the key") { $0 == 4 ? -1712 : nil }
    sequence("document closed") { $0 == 3 ? 9997 : nil }
    sequence("permission") { $0 == 1 ? -1743 : nil }
    sequence("keystrokes", allowed: { _ in false }) { _ in nil }
    sequence("keystrokes allowed once in front", allowed: { $0 == 3 }) { _ in nil }
    sequence("deadline passed while asking", seconds: 1.9, allowed: { _ in Thread.sleep(forTimeInterval: 2); return true }) { _ in nil }
    sequence("refused after the deadline", seconds: 1.9, allowed: { _ in Thread.sleep(forTimeInterval: 2); return false }) { _ in nil }
    sequence("refused with another clipboard", ours: { $0 < 4 }, allowed: { _ in false }) { _ in nil }
    print(AutoPasteScript.bundleIDScript(of: "Pages"))
    print(PrivacyPermission(appleScriptErrorNumber: AutoPasteScript.keystrokesNotAllowedErrorNumber) == .accessibility)
'''
SEQUENCE_EXPECTED = """ok: pasted 4 4 -
clipboard: clipboardChanged 4 3 -
expired: timedOut 0 0 -
slow: timedOut 3 3 -
slow compiling: timedOut 1 0 -
System Events: systemEventsNotResponding 1 1 info
application: notResponding 2 2 info
System Events at the key: systemEventsNotResponding 4 4 info
document closed: noDocument 3 3 info
permission: other("m") 1 1 info
keystrokes: other("") 4 3 info
keystrokes allowed once in front: pasted 4 4 -
deadline passed while asking: timedOut 4 3 -
refused after the deadline: timedOut 4 3 -
refused with another clipboard: clipboardChanged 4 3 -
id of application "Pages"
true
"""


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
            f.write(MAIN.replace("SEQUENCE_CASES", SEQUENCE_CASES) + SEQUENCE)
        binary = os.path.join(work, "autopaste")
        subprocess.run(["xcrun", "swiftc", os.path.join(ROOT, "Sources/Converter/AutoPasteScript.swift"),
                        os.path.join(ROOT, "Sources/Converter/PrivacyPermission.swift"),
                        os.path.join(ROOT, "Sources/Extensions/Foundation/String-Extension.swift"),
                        os.path.join(ROOT, "Sources/NSString/NSString-Extension.swift"), main_file,
                        "-o", binary], check=True)
        cases = [([app], expected_paste(app)) for app in ("Microsoft Word", "Microsoft PowerPoint", "Pages", "Numbers", "Keynote")]
        cases.append((["sequence"], SEQUENCE_EXPECTED))
        cases.append((["failures"], 'noDocument notFrontmost notResponding other("m") other("m")\n'))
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
