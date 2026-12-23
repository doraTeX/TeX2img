#!/usr/bin/env python3
"""The rows of the two permissions in Settings › After Generation have lamps, as the command-line tool has: green when
allowed, red when not. Controlling other applications has a row and a lamp for each application that pasting and placing
control, gray while it is not running (macOS cannot tell then); System Events, which has no window, is opened in the
background to be asked while Settings is shown, and the others are not opened. Runs
tests/PermissionStatusRegression.swift with the product's PrivacyPermission.swift and reads how Settings uses it.
--mutations changes key parts and the test must fail."""
from concurrent.futures import ThreadPoolExecutor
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
            raise RuntimeError(build.stderr)
        return subprocess.run([str(path / "test")], capture_output=True, text=True, timeout=60, cwd=directory,
                              env={"TMPDIR": directory, "PATH": "/usr/bin:/bin"})


def static_failures():
    settings, controller = SETTINGS.read_text(), CONTROLLER.read_text()
    failures = []
    for needle, message in [
        ("SettingsUI.row(application.name, SettingsUI.hstack([automationStatusLamps[index].view, automationStatusLamps[index].text,\n"
         "                                                                    automationRequestButtons[index]], spacing: 6), indent: 1)",
         "no row with a lamp and a button for each application"),
        ("self.automationRequestButtons[index].isHidden = status != .notRequested", "the button does not follow the status"),
        ("for process in automationStatusReader?.notRequestedProcesses(at: sender.tag) ?? [] where automationRequests.insert(process).inserted {", "the button asks for others than those macOS has not asked about, or twice"),
        ("if Self.automationPermission(process: process, asksUser: false) == -1744 {\n                    _ = Self.automationPermission(process: process, asksUser: true)", "the button does not have macOS ask"),
        ("if #available(macOS 27.3, *) {\n            showPermissionError(.accessibility, appName: pasteDestinationName)\n        } else {\n            requestAccessibility(appName: nil)", "the button of sending keystrokes does not follow the version of macOS"),
        ("return Self.bundleIDs(of: pasteDestinationName).allSatisfy {", "one version allowed decides for the others"),
        ("options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = Self.bundleIDs(of: appName)", "macOS is not told the application to send keystrokes to"),
        ("self?.automationRequests.remove(process)", "a process that answered cannot be asked about again"),
        ("private static func automationPermission(process: Int32, asksUser: Bool) -> Int32 {", "reading the lamps may ask the user"),
        ("accessibilityRequestButton?.isHidden = accessibility == .allowed", "the button of sending keystrokes does not follow the status"),
        ("var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]", "macOS is not asked to allow sending keystrokes"),
        ("kAXTrustedCheckOptionTargetBundleIdentifier as String: $0", "sending keystrokes to the application pasted into is not read"),
        ("SettingsUI.hstack([accessibilityStatusView, accessibilityStatusTextField, accessibilityRequestButton,", "no lamp on the row of sending keystrokes"),
        ("return AXIsProcessTrusted() ? .allowed : .notAllowed", "sending keystrokes is not read from AXIsProcessTrusted"),
        ("AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), asksUser)",
         "the permission is not read without asking"),
        ("guard var target = PrivacyPermission.address(of: process) else { return -600 }", "an application is asked by its bundle identifier, which Word never answers"),
        ("NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, _ in\n"
         "            DispatchQueue.main.async { self?.updatePermissionStatus() }", "System Events is not asked when it has opened"),
        ("automationStatusLamps.forEach { show(.unknown, lamp: $0.view, text: $0.text) }", "the lamps are empty until the first answer"),
        ("AutomationStatusReader(applications: PrivacyPermission.automationApplications.map(\\.bundleIDs), processes: Self.processes(bundleID:),\n"
         "                                                            ask: { Self.automationPermission(process: $0, asksUser: false) })",
         "the applications are not asked with AutomationStatusReader"),
        ("if launchingSystemEvents && settingsWindowController?.window?.isVisible == true && Self.processes(bundleID: PrivacyPermission.systemEventsBundleID).isEmpty {\n"
         "            openSystemEventsInBackground()", "System Events is opened while Settings is hidden or while it runs"),
        ("configuration.activates = false\n        configuration.hides = true", "System Events is opened in front"),
    ]:
        if needle not in settings:
            failures.append(message)
    for needle, message in [
        ("NSApplication.didBecomeActiveNotification, object: NSApp) { [weak self] _ in\n            self?.updatePermissionStatus(launchingSystemEvents: true)",
         "the lamps are not read again back from System Settings"),
        ("lastActiveWindow = notification.object as? NSWindow\n        updatePermissionStatus(launchingSystemEvents: true)",
         "the lamps are not read when Settings comes to the front"),
        ("runningApplicationsObservation = NSWorkspace.shared.observe(\\.runningApplications, options: [.old, .new])",
         "the lamps do not follow the applications that start and quit, System Events included"),
        ("guard processes(change.oldValue) != processes(change.newValue) else { return }", "an application that quits is not followed, or the others ask again"),
        ("self.requestAccessibility(appName: appName)\n                        NSWorkspace.shared.open(permission.settingsURL)", "macOS does not list TeX2img on the page that opens"),
        ("for delay in [0.0, 1.0, 3.0] {\n                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.updatePermissionStatus() }\n            }",
         "an application that starts or quits opens System Events, or its lamp is not read again"),
        ("runningApplicationsObservation?.invalidate()", "the observation of the running applications is left"),
    ]:
        if needle not in controller:
            failures.append(message)
    for lang, words in [("en", ("Allowed", "Not allowed", "Not set", "Not checked", "Not running")), ("ja", ("許可済み", "未許可", "未設定", "未確認", "未起動"))]:
        strings = (ROOT / f"Resources/{lang}.lproj/Localizable.strings").read_text()
        for key, word in zip(("Permission Allowed", "Permission Not Allowed", "Permission Not Requested", "Permission Not Checked", "Permission Not Running"), words):
            if f'"{key}" = "{word}";' not in strings:
                failures.append(f"{lang}: {key}")
    for lang, words in [("en", ("System & App Protection Override", "click +", "Recently Requested", "Always")),
                        ("ja", ("「システムとアプリの保護の上書き」", "「＋」", "「最近の要求」", "「常に許可」"))]:
        strings = (ROOT / f"Resources/{lang}.lproj/Localizable.strings").read_text()
        line = next(line for line in strings.splitlines() if line.startswith('"accessibilityPermissionErrorInfoAdd"'))
        failures += [f"{lang}: the panel does not name {word}" for word in words if word not in line]
    converter = (ROOT / "Sources/Converter/Converter.swift").read_text()
    if "missing.permission == .accessibility ? destination : missing.appName" not in converter or "Self.showsPermissionError(errorInfo, controller, pastingInto: appName)" not in converter:
        failures.append("the failure of pasting does not name the application pasted into")
    if ("keystrokesAllowed: { Self.keystrokesAllowed(to: appName) }" not in converter
            or "guard #available(macOS 27.3, *) else { return true }" not in converter
            or "return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID] as CFDictionary)" not in converter
            or "NSAppleScript(source: AutoPasteScript.bundleIDScript(of: appName))" not in converter
            or "guard let bundleID = result?.stringValue else { return true }" not in converter):
        failures.append("pasting does not read whether keystrokes to the application are allowed")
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
            "not asked yet is refused": ("case -1744: return .notRequested", "case -1744: return .notAllowed"),
            "not running is not checked": ("case -600: return .notRunning", "case -600: return .unknown"),
            "System Events left out": ('        ("System Events", [systemEventsBundleID]),\n', ""),
            "Illustrator left out": ('        ("Adobe Illustrator", [illustratorBundleID]),\n', ""),
            "Pages of iWork only": ('("Pages", ["com.apple.Pages", "com.apple.iWork.Pages"])', '("Pages", ["com.apple.iWork.Pages"])'),
            "Keynote of Creator Studio only": ('("Keynote", ["com.apple.Keynote", "com.apple.iWork.Keynote"])', '("Keynote", ["com.apple.Keynote"])'),
            "a version that is not running decides": ("let running = results.filter { $0 != -600 }", "let running = results"),
            "the first answer decides": ("return running.first { $0 == -1744 } ?? running.first { $0 == -1743 } ?? running.first { $0 != 0 }", "return running.first { $0 != 0 }"),
            "a refused version hides one not asked yet": ("running.first { $0 == -1744 } ?? running.first { $0 == -1743 }", "running.first { $0 == -1743 || $0 == -1744 }"),
            "one that quit keeps its answer": ("            results[process] = nil\n        }\n        running", "            _ = process\n        }\n        running"),
            "asked again before the answer": ("if questions[process] == nil {", "if true {"),
            "not asked again": ("                askAgain.insert(process)\n", "                _ = process\n"),
            "the late answer is kept": ("            if again {", "            if false {"),
            "one that quit shows its answer": ("        if running[bundleID]?.contains(process) == true {\n            if again", "        if true {\n            if again"),
            "another order asks again": ("return now.filter { !before.contains($0) }", "return now == before ? [] : now"),
            "one that opened meanwhile is not asked": (" where new != process && questions[new] == nil {", " where new != process && questions[new] == nil && false {"),
            "the request is for one that quit": ("bundleID in processes(bundleID).filter", "bundleID in (running[bundleID] ?? []).filter"),
            "another application allowed decides": ("return candidates.isEmpty ? all : candidates", "return candidates"),
            "the target is not whole": ("MemoryLayout.size(ofValue: process), &address)", "MemoryLayout.size(ofValue: process) - 1, &address)"),
            "the last status is left without an answer": ("            self.results[process] = nil\n", ""),
            "one that has not answered is left out": (".map { results[$0] ?? Self.notAnswered }", ".compactMap { results[$0] }"),
            "the request is for all processes": (" && results[$0] == -1744 }", " }"),
        }
        for name, (old, _) in mutations.items():
            assert source.count(old) == 1, name
        # A few at a time: more of them would slow each other down, and the test watches the time.
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(lambda mutation: run(source.replace(*mutation)), mutations.values()))
        unnoticed = [name for name, result in zip(mutations, results) if result.returncode == 0]
        for name in mutations:
            print("FAIL: the mutation went unnoticed:" if name in unnoticed else "DETECTED", name)
        if unnoticed:
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
