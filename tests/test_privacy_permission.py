#!/usr/bin/env python3
"""Checks which permission of System Settings an AppleScript error number means, and the page that each opens."""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AUTOMATION = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
ACCESSIBILITY = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
NOTIFICATIONS = "x-apple.systempreferences:com.apple.preference.notifications"

MAIN = r'''
import Foundation
func describe(_ permission: PrivacyPermission?) -> String {
    guard let permission else { return "nil" }
    return "\(permission) \(permission.settingsURL.absoluteString)"
}
switch CommandLine.arguments[1] {
case "number":
    print(describe(PrivacyPermission(appleScriptErrorNumber: Int(CommandLine.arguments[2])!)))
case "error":
    // Arguments: the error number ("-" for none) and the application name ("-" for none).
    var info: [String: Any] = [NSAppleScript.errorMessage: "message"]
    if CommandLine.arguments[2] != "-" { info[NSAppleScript.errorNumber] = NSNumber(value: Int(CommandLine.arguments[2])!) }
    if CommandLine.arguments[3] != "-" { info[NSAppleScript.errorAppName] = CommandLine.arguments[3] }
    if let result = PrivacyPermission.from(appleScriptError: info as NSDictionary) {
        print("\(describe(result.permission)) app=\(result.appName ?? "nil")")
    } else {
        print("nil")
    }
case "notifications":
    print(PrivacyPermission.notificationSettingsURL.absoluteString)
default:
    exit(2)
}
'''

NUMBER_CASES = [
    ("-1743", "automation " + AUTOMATION),
    ("1002", "accessibility " + ACCESSIBILITY),
    ("-25211", "accessibility " + ACCESSIBILITY),
    # Other errors are not about a permission: no dialog.
    ("0", "nil"), ("-1728", "nil"), ("-1708", "nil"), ("-1744", "nil"), ("-128", "nil"), ("-600", "nil"),
    ("1743", "nil"), ("-1002", "nil"), ("25211", "nil"), ("1001", "nil"), ("-25204", "nil"),
]

ERROR_CASES = [
    (["-1743", "Microsoft Word"], "automation %s app=Microsoft Word" % AUTOMATION),
    (["-1743", "-"], "automation %s app=nil" % AUTOMATION),
    (["-1743", ""], "automation %s app=nil" % AUTOMATION),
    (["1002", "System Events"], "accessibility %s app=System Events" % ACCESSIBILITY),
    (["-25211", "-"], "accessibility %s app=nil" % ACCESSIBILITY),
    (["-1728", "Adobe Illustrator"], "nil"),
    (["-", "System Events"], "nil"),
]


def main():
    work = tempfile.mkdtemp(prefix="tex2img-permission-")
    try:
        main_file = os.path.join(work, "main.swift")
        with open(main_file, "w") as f:
            f.write(MAIN)
        binary = os.path.join(work, "permission")
        subprocess.run(["xcrun", "swiftc", os.path.join(ROOT, "Sources/Converter/PrivacyPermission.swift"), main_file,
                        "-o", binary], check=True)
        cases = [(["number", n], expected) for n, expected in NUMBER_CASES]
        cases += [(["error"] + args, expected) for args, expected in ERROR_CASES]
        cases.append((["notifications"], NOTIFICATIONS))
        failures = 0
        for args, expected in cases:
            actual = subprocess.run([binary] + args, capture_output=True, text=True, check=True).stdout.rstrip("\n")
            if actual != expected:
                failures += 1
                print("FAIL: %s\n  expected: %s\n  actual:   %s" % (args, expected, actual), file=sys.stderr)
        if failures:
            return 1
        print("Privacy permission tests passed (%d cases)" % len(cases))
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
