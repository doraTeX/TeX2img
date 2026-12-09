#!/usr/bin/env python3
"""The rows of the two permissions in Settings › After Generation have a lamp, as the command-line tool has: green when
allowed, red when not, and for controlling other applications gray while one of the applications that the settings turned
on control is not running (macOS cannot tell then); no lamp when none is turned on. Runs
tests/PermissionStatusRegression.swift with the product's PrivacyPermission.swift and reads how Settings uses it.
--mutations changes key parts and the test must fail."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Sources/Converter/PrivacyPermission.swift"
SETTINGS = ROOT / "Sources/Settings/ControllerG+Settings.swift"
CONTROLLER = ROOT / "Sources/Controllers/ControllerG.swift"


def run(source):
    with tempfile.TemporaryDirectory(prefix="tex2img-permission-status-") as directory:
        path = Path(directory)
        (path / "PrivacyPermission.swift").write_text(source)
        build = subprocess.run(["xcrun", "swiftc", "-parse-as-library", str(ROOT / "tests/PermissionStatusRegression.swift"),
                                str(path / "PrivacyPermission.swift"), "-o", str(path / "test")], capture_output=True, text=True)
        if build.returncode:
            return subprocess.CompletedProcess(build.args, 1, build.stdout, build.stderr)
        return subprocess.run([str(path / "test")], capture_output=True, text=True, timeout=60, cwd=directory,
                              env={"TMPDIR": directory, "PATH": "/usr/bin:/bin"})


def static_failures():
    settings, controller = SETTINGS.read_text(), CONTROLLER.read_text()
    failures = []
    for needle, message in [
        ("SettingsUI.hstack([automationStatusView, automationStatusTextField,", "no lamp on the row of controlling other applications"),
        ("SettingsUI.hstack([accessibilityStatusView, accessibilityStatusTextField,", "no lamp on the row of sending keystrokes"),
        ("show(AXIsProcessTrusted() ? .allowed : .notAllowed", "sending keystrokes is not read from AXIsProcessTrusted"),
        ("AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)",
         "the permission is not read without asking"),
        ("DispatchQueue.global(qos: .utility).async { [weak self] in\n            let status = PrivacyPermission.automationStatus(",
         "Automation is asked on the main thread"),
        ("        updatePermissionStatus()\n    }\n\n    // MARK: Permissions", "the lamps do not follow the switches"),
        ("target: self, action: changed)\n        (automationStatusView", "the lamp does not follow the destination of pasting"),
        ("        if targets != automationStatusTargets {\n            automationStatusTargets = targets\n            show(targets.isEmpty ? nil : .unknown,",
         "the lamp of the earlier applications stays while the new ones are asked"),
        ("PrivacyPermission.alternativesResult($0.map(Self.automationPermission(bundleID:)))", "the identifiers of an application are not asked together"),
    ]:
        if needle not in settings:
            failures.append(message)
    if "NSApplication.didBecomeActiveNotification, object: NSApp) { [weak self] _ in\n            self?.updatePermissionStatus()" not in controller:
        failures.append("the lamps are not read again back from System Settings")
    for lang, words in [("en", ("Allowed", "Not allowed", "Not checked")), ("ja", ("許可済み", "未許可", "未確認"))]:
        strings = (ROOT / f"Resources/{lang}.lproj/Localizable.strings").read_text()
        for key, word in zip(("Permission Allowed", "Permission Not Allowed", "Permission Not Checked"), words):
            if f'"{key}" = "{word}";' not in strings:
                failures.append(f"{lang}: {key}")
    return failures


def main():
    failures = static_failures()
    for failure in failures:
        print("FAIL:", failure, file=sys.stderr)
    source = SOURCE.read_text()
    result = run(source)
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    if result.returncode or failures:
        return 1
    if "--mutations" in sys.argv:
        mutations = {
            "not asked yet is allowed": ("results.contains(where: { $0 == -1743 || $0 == -1744 })", "results.contains(where: { $0 == -1743 })"),
            "not running is allowed": ("results.allSatisfy { $0 == 0 } ? .allowed : .unknown", ".allowed"),
            "System Events left out": ("return [destination, [systemEventsBundleID]]", "return [destination]"),
            "Illustrator left out": ("(placesInIllustrator ? [[illustratorBundleID]] : [])", "[]"),
            "Pages of iWork only": ('3: ["com.apple.Pages", "com.apple.iWork.Pages"]', '3: ["com.apple.iWork.Pages"]'),
            "Keynote of Creator Studio only": ('5: ["com.apple.Keynote", "com.apple.iWork.Keynote"]', '5: ["com.apple.Keynote"]'),
            "a version that is not running decides": ("let running = results.filter { $0 != -600 }", "let running = results"),
            "the first answer decides": ("return running.first { $0 == -1743 || $0 == -1744 } ?? running.first { $0 != 0 }", "return running.first { $0 != 0 }"),
            "a lamp with nothing on": ("guard !results.isEmpty else { return nil }", ""),
        }
        for name, (old, new) in mutations.items():
            assert source.count(old) == 1, name
            if run(source.replace(old, new)).returncode == 0:
                print(f"FAIL: the mutation went unnoticed: {name}", file=sys.stderr)
                return 1
            print("DETECTED", name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
