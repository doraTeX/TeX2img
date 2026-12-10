#!/usr/bin/env python3
"""Checks that the settings are saved as soon as they change, as TeXShop saves its preferences (12-10), not only at quit.

Runs the product's ProfileController and the saving methods of the product's ControllerG (copied into a stand-in that
gives the settings as a dictionary) in an application that shows no window, with in-memory user defaults that count
the writes:

- the presets and the current settings (the profile the next launch restores) are saved together; that profile stays out
  of the list of presets;
- a changed setting is saved a short while after the event that changed it, once for a burst of events;
- events that change nothing save nothing, a change is saved once, and an idle TeX2img does not even read the settings;
- adding, removing and moving a preset saves at once (moving, by a drag, is checked in the source);
- the next launch reads the settings saved last.
"""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = Path(__file__).resolve().parents[1]


def extract(text, marker):
    """The declaration that begins with marker: a function up to its closing brace, anything else its line."""
    if marker not in text:
        raise SystemExit(f"FAIL: ControllerG.swift has no {marker!r}")
    start = text.index(marker)
    line_end = text.index("\n", start)
    if not marker.startswith(("func", "private func", "@objc")):
        return text[start:line_end] + "\n"
    end = text.index("{", start) + 1
    depth = 1
    while depth:
        depth += (text[end] == "{") - (text[end] == "}")
        end += 1
    return text[start:end] + "\n"


controller = (ROOT / "Sources/Controllers/ControllerG.swift").read_text(encoding="utf-8")
# The launch starts saving on change at its end, after the settings have been put in the window.
LAUNCH_END = "        preferencesChanged(self)\n        outputFilePathChanged(self)\n        saveSettingsOnChange()\n    }\n"
if controller.count(LAUNCH_END) != 1:
    raise SystemExit("FAIL: the launch does not end with saveSettingsOnChange()")
# Moving presets in the list (a drag, which the test does not make) saves at once too.
profile_source = (ROOT / "Sources/Controllers/ProfileController.swift").read_text(encoding="utf-8")
if "controllerG.saveSettings()" not in extract(profile_source, "func tableView(_ tableView: NSTableView,\n                   acceptDrop"):
    raise SystemExit("FAIL: moving presets does not save them")
# The quit saves through the same method.
if "        saveSettings()\n    }\n" not in extract(controller, "private func applicationWillTerminate() {"):
    raise SystemExit("FAIL: the quit does not save with saveSettings()")
METHODS = "".join("    " + extract(controller, marker) for marker in (
    "func saveSettings() {",
    "private func save(_ settings: Profile) {",
    "private func saveSettingsOnChange() {",
    "static let settingsSaveDelay",
    "@objc private func saveSettingsIfChanged() {",
    "private func observeNotification(",
))

MAIN = r'''
import AppKit

typealias Profile = [String: Any]
let autoSavedProfileName = "*AutoSavedProfile*"

enum UtilityG {
    static func runErrorPanel(message: String) { print("FAIL: an error panel: \(message)"); exit(1) }
    static func runConfirmPanel(message: String) -> Bool { true }
}
enum ThemeStore {
    static func profiles(_ profiles: [Profile], renamingTheme old: String, to new: String) -> [Profile]? { nil }
}

final class ControllerG: NSObject {
    var settings: Profile = ["tabWidth": 4, "sourceBody": "x"]
    var settingsReads = 0
    var profileController: ProfileController!
    private var notificationObservers = [NSObjectProtocol]()
    private var savedSettings: NSDictionary?
    func currentProfile() -> Profile { settingsReads += 1; return settings }
    func adoptProfile(_ profile: Profile) { settings = profile }
    func startSaving() { saveSettingsOnChange() }
__METHODS__
}

func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: \(message)"); exit(1) }
}
func spin(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
func event() {
    NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
}
// Events are taken from the queue as the application's loop takes them; AppKit updates its windows (and posts
// didUpdateNotification) when an event comes, and not while it waits.
func pump(_ seconds: TimeInterval) {
    let until = Date().addingTimeInterval(seconds)
    while Date() < until {
        if let e = NSApp.nextEvent(matching: .any, until: min(until, Date().addingTimeInterval(0.02)), inMode: .default, dequeue: true) {
            NSApp.sendEvent(e)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.finishLaunching()
/// In-memory defaults (as tests/MemoryDefaults.swift) that count the writes of the profiles.
final class CountingDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    var profileWrites = 0
    init() { super.init(suiteName: "tex2img.memory-defaults.unused")! }
    override func object(forKey defaultName: String) -> Any? { values[defaultName] }
    override func array(forKey defaultName: String) -> [Any]? { values[defaultName] as? [Any] }
    override func set(_ value: Any?, forKey defaultName: String) {
        if defaultName == "profiles" { profileWrites += 1 }
        values[defaultName] = value
    }
    override func removeObject(forKey defaultName: String) { values[defaultName] = nil }
    override func synchronize() -> Bool { true }
}
let defaults = CountingDefaults()
let controllerG = ControllerG()
let profiles = ProfileController()
profiles.defaults = defaults
profiles.setValue(controllerG, forKey: "controllerG")
let table = NSTableView()
table.addTableColumn(NSTableColumn(identifier: .init("name")))
table.dataSource = profiles
profiles.setValue(table, forKey: "profilesTableView")
let field = NSTextField()
profiles.setValue(field, forKey: "saveAsTextField")
profiles.setValue(NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), forKey: "profilesWindow")
controllerG.profileController = profiles

func savedNames() -> [String] { defaults.array(forKey: "profileNames") as? [String] ?? [] }
func savedAuto() -> NSDictionary? {
    guard let index = savedNames().firstIndex(of: autoSavedProfileName) else { return nil }
    return (defaults.array(forKey: "profiles") as? [Profile])?[index] as NSDictionary?
}

// Presets and the current settings, saved together; the profile saved automatically is not a preset.
profiles.updateProfile(["tabWidth": 2], forName: "Narrow")
profiles.updateProfile(["old": true], forName: autoSavedProfileName)  // as read at launch, before it is taken out
profiles.removeProfileForName(autoSavedProfileName)
controllerG.startSaving()
check(savedNames() == ["Narrow", autoSavedProfileName], "saved at the end of the launch: \(savedNames())")
check(savedAuto() == controllerG.settings as NSDictionary, "the current settings are saved")
check(profiles.profileForName(autoSavedProfileName) == nil, "the profile saved automatically stays out of the presets")

// Idle (after the updates that follow the launch): nothing read, nothing saved.
pump(1.0)
var reads = controllerG.settingsReads
pump(1.5)
check(controllerG.settingsReads == reads, "an idle TeX2img read the settings \(controllerG.settingsReads - reads) times")

// An event that changes nothing: read once, nothing written.
var writes = defaults.profileWrites
event()
pump(0.8)
check(controllerG.settingsReads == reads + 1, "one event read the settings \(controllerG.settingsReads - reads) times")
check(defaults.profileWrites == writes, "an event that changed nothing saved \(defaults.profileWrites - writes) times")

// A change: saved a short while after the event.
controllerG.settings["tabWidth"] = 8
event()
pump(0.1)
check(savedAuto()?["tabWidth"] as? Int == 4, "not saved before the wait")
pump(0.8)
check(savedAuto()?["tabWidth"] as? Int == 8, "the changed setting is saved: \(String(describing: savedAuto()))")
// Saved once; the next event, with nothing changed since, saves nothing more.
writes = defaults.profileWrites
event()
pump(0.8)
check(defaults.profileWrites == writes, "the settings saved already were saved again")

// A burst of events (typing): read once, after the last.
reads = controllerG.settingsReads
for character in "abcdefghij" {
    controllerG.settings["sourceBody"] = "x" + String(character)
    event()
    pump(0.05)
}
pump(0.8)
check(controllerG.settingsReads == reads + 1, "a burst of 10 events read the settings \(controllerG.settingsReads - reads) times")
check(savedAuto()?["sourceBody"] as? String == "xj", "the last text is saved")

// Presets added, moved and removed are saved at once, with the current settings last.
field.stringValue = "Wide"
controllerG.settings["tabWidth"] = 12
profiles.addProfile(field)
check(savedNames() == ["Narrow", "Wide", autoSavedProfileName], "a preset added is saved at once: \(savedNames())")
check(savedAuto()?["tabWidth"] as? Int == 12, "with the current settings")
table.reloadData()
table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
profiles.removeProfile(table)
check(savedNames() == ["Wide", autoSavedProfileName], "a preset removed is saved at once: \(savedNames())")

// A profile under the name of the one saved automatically, left in the list, is saved once, with the current settings.
profiles.updateProfile(["stale": true], forName: autoSavedProfileName)
controllerG.saveSettings()
check(savedNames().filter { $0 == autoSavedProfileName }.count == 1 && savedNames().last == autoSavedProfileName,
      "the profile saved automatically is saved once, last: \(savedNames())")
check(savedAuto() == controllerG.settings as NSDictionary, "with the current settings")
profiles.removeProfileForName(autoSavedProfileName)

// The next launch reads the settings saved last.
let next = ProfileController()
next.defaults = defaults
next.loadProfilesFromPlist()
check((next.profileForName(autoSavedProfileName)).map { $0 as NSDictionary } == controllerG.settings as NSDictionary,
      "the next launch restores the settings saved last")
check(next.profileForName("Wide")?["tabWidth"] as? Int == 12, "and the presets")
print("PASS: settings are saved as soon as they change")
'''


def main():
    work = Path(tempfile.mkdtemp(prefix="tex2img-save-settings-"))
    try:
        main_file = work / "main.swift"
        main_file.write_text(MAIN.replace("__METHODS__", METHODS), encoding="utf-8")
        name = defaults_guard.unique_tool_name("save-settings")
        binary = work / name
        subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img", str(ROOT / "Sources/Controllers/ProfileController.swift"),
                        str(main_file), "-o", str(binary)], check=True)
        home = work / "home"
        home.mkdir()
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), TMPDIR=str(work) + "/")
        result = subprocess.run([str(binary)], env=env, capture_output=True, text=True, timeout=120)
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        if result.returncode != 0 or "PASS" not in result.stdout:
            return 1
        return defaults_guard.check_untouched(name)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
