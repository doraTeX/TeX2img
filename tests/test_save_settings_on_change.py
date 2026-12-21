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
    if not marker.lstrip().startswith(("func", "private func", "@objc")):
        return text[start:line_end] + "\n"
    end = text.index("{", start) + 1
    depth = 1
    while depth:
        depth += (text[end] == "{") - (text[end] == "}")
        end += 1
    return text[start:end] + "\n"


controller = (ROOT / "Sources/Controllers/ControllerG.swift").read_text(encoding="utf-8")
# The launch starts saving on change at its end, after the settings have been put in the window.
LAUNCH_END = ("        preferencesChanged(self)\n        outputFilePathChanged(self)\n        observeSettingsChanges()\n"
              "        saveSettingsOnChange()\n    }\n")
if controller.count(LAUNCH_END) != 1:
    raise SystemExit("FAIL: the launch does not end with saveSettingsOnChange()")
# Restoring the current settings failed (or the first launch): the presets read are kept, and saving waits for the
# choice of the programs (the sheet's two ends and the case where no sheet is shown call firstLaunchSetupFinished).
FAILED_RESTORE = "        if !loadLastProfileSuccess {\n            // The presets read are kept: only the current settings could not be restored.\n            firstLaunchSetupPending = true\n"
if controller.count(FAILED_RESTORE) != 1 or "initProfiles" in controller:
    raise SystemExit("FAIL: a failed restore drops the presets, or does not wait for the first launch's choice")
search = extract(controller, "    func searchProgramsLogic(")
# Both ends go through firstLaunchSearchEnded, which lets the preamble be edited again and ends the wait (C2-1).
if search.count("firstLaunchSearchEnded()") != 2 or "firstLaunchSetupFinished()" not in extract(controller, "    private func firstLaunchSearchEnded() {"):
    raise SystemExit("FAIL: the first launch's choice of programs does not end the wait in both ways")
# The preamble, drawn in the color of text that cannot be edited during the search, takes the theme's text color again
# when it can be edited (applyThemeColors reads isEditable).
if "        preambleTextView.isEditable = true\n        preambleTextView.applyThemeColors()\n" not in extract(controller, "    private func firstLaunchSearchEnded() {"):
    raise SystemExit("FAIL: the preamble keeps the color of text that cannot be edited after the first launch's search")
# Generating takes the numbers the fields show as they hold them (not rounded to the digits shown), and the text being
# typed moves a stepper by the number it shows, decimals too (12th audit mediums 2 and 4).
if "let shown = (label as? NumberField).map { $0.numberShown }" not in extract(controller, "func generate(_ sender: Any) {"):
    raise SystemExit("FAIL: generating reads the numbers as shown")
if "stepper.doubleValue = textField.doubleValue" not in extract(controller, "    private func refreshRelatedStepperValue("):
    raise SystemExit("FAIL: typing a decimal number moves its stepper by the whole part")
# Moving presets in the list (a drag, which the test does not make) saves at once too.
profile_source = (ROOT / "Sources/Controllers/ProfileController.swift").read_text(encoding="utf-8")
if "controllerG.saveSettings()" not in extract(profile_source, "func tableView(_ tableView: NSTableView,\n                   acceptDrop"):
    raise SystemExit("FAIL: moving presets does not save them")
# The quit saves through the same method, the current settings too, as TeX2img always did.
if "        firstLaunchSetupPending = false\n        saveSettings()\n    }\n" not in extract(controller, "private func applicationWillTerminate() {"):
    raise SystemExit("FAIL: the quit does not save the current settings with saveSettings() (also before the first launch's choice)")
METHODS = "".join("    " + extract(controller, marker) for marker in (
    "private var readingSettingsForSaving",
    "private func integerValue(of field: NSTextField) -> Int {",
    "private func floatValue(of field: NSTextField) -> Float {",
    "func saveSettings() {",
    "private func save(_ settings: Profile) {",
    "private func settingsForSaving() -> Profile {",
    "private func saveSettingsOnChange() {",
    "private func observeSettingsChanges() {",
    "static let settingsSaveDelay",
    "@objc private func saveSettingsIfChanged() {",
    "private func firstLaunchSetupFinished() {",
    "private func observeNotification(",
    "private var savedSettings",
    "private var savingSettingsOnChange",
    "private var settingsCheckScheduled",
    "private var firstLaunchSetupPending",
))
# The editor records the confirmed text when a conversion begins, before the marked text goes in.
editor_source = (ROOT / "Sources/Editor/TeXTextView.swift").read_text(encoding="utf-8")
if "        if !hasMarkedText() { textBeforeConversion = self.string }\n        super.setMarkedText(" not in editor_source:
    raise SystemExit("FAIL: the editor does not record the text as it was when a conversion began")

MAIN = r'''
import AppKit

typealias Profile = [String: Any]
let autoSavedProfileName = "*AutoSavedProfile*"
let SourceBodyKey = "sourceBody"
let PreambleKey = "preamble"

/// A text view whose input method conversion the test turns on and off (TeXTextView records the text as it was when a
/// conversion began; the source check above looks at that).
final class EditorView: NSTextView {
    var converting = false
    var textBeforeConversion = ""
    override func hasMarkedText() -> Bool { converting }
}

enum UtilityG {
    static func runErrorPanel(message: String) { print("FAIL: an error panel: \(message)"); exit(1) }
    static func runConfirmPanel(message: String) -> Bool { true }
}
enum ThemeStore {
    static func profiles(_ profiles: [Profile], renamingTheme old: String, to new: String) -> [Profile]? { nil }
}

final class ControllerG: NSObject {
    var settings: Profile = ["tabWidth": 4, "sourceBody": "x", "preamble": "p"]
    var settingsReads = 0
    var profileController: ProfileController!
    private var notificationObservers = [NSObjectProtocol]()
    let sourceTextView: EditorView? = EditorView()
    let preambleTextView: EditorView? = EditorView()
    /// A number field as in the window (the product's NumberField with a formatter), read as the product reads it.
    let resolutionTextField = SettingsUI.makeNumberField(minimum: 1, maximum: 100, fractionDigits: 3) as! NumberField
    func currentProfile() -> Profile {
        settingsReads += 1
        var profile = settings
        profile["resolution"] = floatValue(of: resolutionTextField)
        return profile
    }
    func adoptProfile(_ profile: Profile) { settings = profile }
    func startSaving(firstLaunch: Bool = false) {
        firstLaunchSetupPending = firstLaunch
        observeSettingsChanges()
        saveSettingsOnChange()
    }
    func endFirstLaunchSetup() { firstLaunchSetupFinished() }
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
(controllerG.resolutionTextField.formatter as! NumberFormatter).locale = Locale(identifier: "en_US")
controllerG.resolutionTextField.floatValue = 2
let fieldWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.titled], backing: .buffered,
                           defer: false)
fieldWindow.isReleasedWhenClosed = false
controllerG.resolutionTextField.frame = NSRect(x: 10, y: 10, width: 120, height: 22)
fieldWindow.contentView?.addSubview(controllerG.resolutionTextField)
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
check(savedAuto()?["tabWidth"] as? Int == 4 && savedAuto()?["resolution"] as? Float == 2, "the current settings are saved")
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

// A burst of events (typing, 0.5 s): read at most once in each wait, not once for each event; the last text is saved.
reads = controllerG.settingsReads
for character in "abcdefghij" {
    controllerG.settings["sourceBody"] = "x" + String(character)
    event()
    pump(0.05)
}
pump(0.8)
check((1...3).contains(controllerG.settingsReads - reads), "a burst of 10 events read the settings \(controllerG.settingsReads - reads) times")
check(savedAuto()?["sourceBody"] as? String == "xj", "the last text is saved")

// Events that go on without changing anything do not put off saving a change (1st audit, medium 2).
controllerG.settings["tabWidth"] = 5
let changed = Date()
var savedAfter: TimeInterval?
while Date().timeIntervalSince(changed) < 1.5 {
    event()
    pump(0.05)
    if savedAfter == nil, savedAuto()?["tabWidth"] as? Int == 5 { savedAfter = Date().timeIntervalSince(changed) }
}
check((savedAfter ?? 99) < 1.2, "a change was saved \(savedAfter.map { "after \($0) s" } ?? "not at all") while events went on")

// A change is saved also while a modal loop runs (an alert, a sheet, a panel) or the mouse is tracked.
for mode in [RunLoop.Mode.modalPanel, .eventTracking] {
    controllerG.settings["tabWidth"] = mode == .modalPanel ? 6 : 7
    event()
    pump(0.02)  // the event is handled; the wait runs in the mode below
    // run(mode:before:) returns after any one source: keep running the mode until the change is saved (or 3 s).
    let until = Date().addingTimeInterval(3)
    while Date() < until, savedAuto()?["tabWidth"] as? Int != (mode == .modalPanel ? 6 : 7) {
        RunLoop.current.run(mode: mode, before: min(until, Date().addingTimeInterval(0.1)))
    }
    check(savedAuto()?["tabWidth"] as? Int == (mode == .modalPanel ? 6 : 7), "a change was not saved in \(mode.rawValue)")
}

// A number being typed is not validated under the typing; the number its text shows is saved (1st audit, medium 1).
let resolutionField = controllerG.resolutionTextField
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard")
guard let editor = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor.selectAll(nil)
editor.insertText("1.", replacementRange: editor.selectedRange())
controllerG.settings["tabWidth"] = 9  // another change, so that the settings are saved meanwhile
// Saved without an event: in a window off screen, AppKit itself validates the field at the next event, which it does
// not do in the window on screen; only the reading of the settings for saving is looked at here.
controllerG.saveSettings()
check(editor.string == "1." && editor.selectedRange().location == 2,
      "saving rewrote the number being typed: \"\(editor.string)\", caret at \(editor.selectedRange().location)")
check(savedAuto()?["tabWidth"] as? Int == 9 && savedAuto()?["resolution"] as? Float == 1,
      "the other change is saved with the number the text shows: \(String(describing: savedAuto()))")
// Text that is no number yet counts as the number the field holds (set in it or confirmed).
editor.selectAll(nil)
editor.insertText("", replacementRange: editor.selectedRange())
controllerG.saveSettings()
check(editor.string == "" && savedAuto()?["resolution"] as? Float == 2, "an empty field (the number held): \(String(describing: savedAuto()?["resolution"]))")
editor.insertText("-", replacementRange: editor.selectedRange())
controllerG.saveSettings()
check(editor.string == "-" && savedAuto()?["resolution"] as? Float == 2, "a field with \"-\": \(String(describing: savedAuto()?["resolution"]))")
editor.selectAll(nil)
editor.insertText("1.", replacementRange: editor.selectedRange())
editor.insertText("5", replacementRange: editor.selectedRange())
fieldWindow.makeFirstResponder(nil)
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 1.5, "the number typed is saved when its editing ends: \(String(describing: savedAuto()?["resolution"]))")
// A number confirmed and edited again before the settings are next looked at: the new editing is left alone and the
// number it shows is saved (3rd audit, medium 1).
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard again")
guard let editor2 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor2.selectAll(nil)
editor2.insertText("6", replacementRange: editor2.selectedRange())
fieldWindow.makeFirstResponder(nil)
check(fieldWindow.makeFirstResponder(resolutionField), "and again")
guard let editor3 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor3.selectAll(nil)
editor3.insertText("7.", replacementRange: editor3.selectedRange())
controllerG.saveSettings()
check(editor3.string == "7." && savedAuto()?["resolution"] as? Float == 7,
      "the number shown in the new editing: field \"\(editor3.string)\", saved \(String(describing: savedAuto()?["resolution"]))")
fieldWindow.makeFirstResponder(nil)
// A number set without an editing (by the field's stepper) and edited at once: the new editing is left alone and the
// number it shows is saved (4th audit, medium 1).
resolutionField.floatValue = 8
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard after the stepper")
guard let editor4 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor4.selectAll(nil)
editor4.insertText("9.", replacementRange: editor4.selectedRange())
controllerG.saveSettings()
check(editor4.string == "9." && savedAuto()?["resolution"] as? Float == 9,
      "the number shown after the stepper: field \"\(editor4.string)\", saved \(String(describing: savedAuto()?["resolution"]))")
fieldWindow.makeFirstResponder(nil)
// A number set by the stepper in a field that only has the keyboard (nothing typed): it is read and saved, and the
// field keeps its selection (5th audit, medium 1).
resolutionField.floatValue = 4
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard without typing")
guard let editor5 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor5.selectAll(nil)
controllerG.saveSettings()
check(editor5.string == "4" && editor5.selectedRange() == NSRange(location: 0, length: 1) && savedAuto()?["resolution"] as? Float == 4,
      "a field with the keyboard and nothing typed: field \"\(editor5.string)\" \(editor5.selectedRange()), saved \(String(describing: savedAuto()?["resolution"]))")
// A number put in a field being typed in (a preset taken from the Presets window, the stepper): the number shown is
// saved (6th audit, medium 1).
editor5.insertText("7.", replacementRange: editor5.selectedRange())
resolutionField.floatValue = 8
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == Float(Double(resolutionField.currentEditor()?.string ?? "") ?? -1),
      "a number put in a field being edited: field \"\(resolutionField.currentEditor()?.string ?? "")\", saved \(String(describing: savedAuto()?["resolution"]))")
check(savedAuto()?["resolution"] as? Float == 8, "the number put in is saved: \(String(describing: savedAuto()?["resolution"]))")
// Cleared after it: the number put in is what the field holds (7th audit, medium 1).
editor5.selectAll(nil)
editor5.insertText("", replacementRange: editor5.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 8, "cleared after a number was put in: \(String(describing: savedAuto()?["resolution"]))")
fieldWindow.makeFirstResponder(nil)
// A number typed and confirmed, then the field cleared at once: the confirmed number is saved.
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard to type")
guard let editorTyped = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editorTyped.selectAll(nil)
editorTyped.insertText("3", replacementRange: editorTyped.selectedRange())
fieldWindow.makeFirstResponder(nil)
check(fieldWindow.makeFirstResponder(resolutionField), "and again to clear it")
guard let editorCleared = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editorCleared.selectAll(nil)
editorCleared.insertText("", replacementRange: editorCleared.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 3, "cleared after a number typed and confirmed: \(String(describing: savedAuto()?["resolution"]))")
fieldWindow.makeFirstResponder(nil)
// A number set by the stepper, then the field cleared at once: the stepper's number is saved (7th audit, medium 1).
resolutionField.floatValue = 6
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard after the stepper")
guard let editor6 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor6.selectAll(nil)
editor6.insertText("", replacementRange: editor6.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 6, "cleared after the stepper: \(String(describing: savedAuto()?["resolution"]))")
fieldWindow.makeFirstResponder(nil)
// A number with more digits than the field shows: giving the field the keyboard, taking it away without typing, its
// stepper, undoing and a preset taken while typing all keep it (7th audit medium 2, 8th audit
// mediums 1-2, 9th audit mediums 1-3, 10th audit medium 1).
let resolutionStepper = NSStepper()
resolutionStepper.minValue = 1; resolutionStepper.maxValue = 100; resolutionStepper.increment = 1
resolutionStepper.target = resolutionField; resolutionStepper.action = #selector(NSControl.takeFloatValueFrom(_:))
resolutionField.target = resolutionStepper; resolutionField.action = #selector(NSControl.takeFloatValueFrom(_:))
fieldWindow.contentView?.addSubview(resolutionStepper)
func savedResolution() -> String { String(describing: savedAuto()?["resolution"]) }
resolutionField.floatValue = 1.23456
controllerG.saveSettings()
check(resolutionField.stringValue == "1.235" && savedAuto()?["resolution"] as? Float == 1.23456,
      "a number set with more digits: field \(resolutionField.stringValue), saved \(savedResolution())")
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard for the rounded number")
guard let editor7 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor7.selectAll(nil)
controllerG.saveSettings()
check(editor7.string == "1.235" && savedAuto()?["resolution"] as? Float == 1.23456, "keyboard only: saved \(savedResolution())")
fieldWindow.makeFirstResponder(nil)
controllerG.saveSettings()
check(resolutionField.floatValue == 1.23456 && savedAuto()?["resolution"] as? Float == 1.23456,
      "after an editing without typing: field \(resolutionField.floatValue), saved \(savedResolution())")
check(Float(resolutionStepper.doubleValue) == 1.23456, "the stepper gets the number kept: \(resolutionStepper.doubleValue)")
resolutionStepper.doubleValue += resolutionStepper.increment
resolutionField.takeFloatValueFrom(resolutionStepper)
controllerG.saveSettings()
check(resolutionField.stringValue == "2.235" && savedAuto()?["resolution"] as? Float == 2.23456,
      "the stepper after it: field \(resolutionField.stringValue), saved \(savedResolution())")
// Typed, then undone back to the text shown before: the number shown.
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard to type and undo")
guard let editor8 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor8.allowsUndo = true
editor8.selectAll(nil)
editor8.insertText("3", replacementRange: editor8.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 3, "typed 3: saved \(savedResolution())")
editor8.undoManager?.undo()
controllerG.saveSettings()
check(editor8.string == "2.235" && savedAuto()?["resolution"] as? Float == 2.23456,
      "undone: field \"\(editor8.string)\", saved \(savedResolution())")
// A preset with more digits taken while the field is edited after typing: the number it shows.
editor8.insertText("4", replacementRange: editor8.selectedRange())
resolutionField.floatValue = 1.34567
controllerG.saveSettings()
check(editor8.string == "1.346" && savedAuto()?["resolution"] as? Float == 1.34567,
      "a preset taken while typed: field \"\(editor8.string)\", saved \(savedResolution())")
fieldWindow.makeFirstResponder(nil)
controllerG.saveSettings()
check(resolutionField.floatValue == 1.34567 && savedAuto()?["resolution"] as? Float == 1.34567, "and confirmed: saved \(savedResolution())")
// Set as an object, the same; and set so while edited, then cleared: the number set.
resolutionField.objectValue = NSNumber(value: 1.23456)
check(resolutionField.stringValue == "1.235" && resolutionField.floatValue == 1.23456,
      "a number set as an object: field \(resolutionField.stringValue), \(resolutionField.floatValue)")
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard for an object set")
guard let editor9 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
resolutionField.objectValue = NSNumber(value: 1.34567)
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 1.34567, "an object with more digits set while edited: saved \(savedResolution())")
resolutionField.stringValue = "6"
editor9.selectAll(nil)
editor9.insertText("", replacementRange: editor9.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 6, "a string set while edited, then cleared: saved \(savedResolution())")
resolutionField.objectValue = NSNumber(value: 5)
editor9.selectAll(nil)
editor9.insertText("", replacementRange: editor9.selectedRange())
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 5, "an object set while edited, then cleared: saved \(savedResolution())")
fieldWindow.makeFirstResponder(nil)
// More digits typed than shown, confirmed at once: field, saved number and stepper agree (11th audit medium 3).
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard for 8 digits")
guard let editor10 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor10.selectAll(nil)
editor10.insertText("1.2345678", replacementRange: editor10.selectedRange())
fieldWindow.makeFirstResponder(nil)
controllerG.saveSettings()
check(resolutionField.floatValue == 1.2345678 && savedAuto()?["resolution"] as? Float == 1.2345678
      && Float(resolutionStepper.doubleValue) == 1.2345678,
      "8 digits typed: field \(resolutionField.floatValue), saved \(savedResolution()), stepper \(resolutionStepper.doubleValue)")
// Return confirms the text but keeps the field edited: the number typed is kept (12th audit medium 1).
resolutionField.floatValue = 1.23456
check(fieldWindow.makeFirstResponder(resolutionField), "the number field takes the keyboard for Return")
guard let editor11 = resolutionField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
editor11.selectAll(nil)
editor11.insertText("1.2345678", replacementRange: editor11.selectedRange())
// Left alone for a while (AppKit reads the field's text meanwhile, 13th audit medium 1): the text stays as typed.
NotificationCenter.default.post(name: NSApplication.didUpdateNotification, object: NSApp)
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
controllerG.saveSettings()
check(editor11.string == "1.2345678" && savedAuto()?["resolution"] as? Float == 1.2345678,
      "typed and left: \"\(editor11.string)\", saved \(savedResolution())")
editor11.doCommand(by: #selector(NSResponder.insertNewline(_:)))
controllerG.saveSettings()
check(savedAuto()?["resolution"] as? Float == 1.2345678 && Float(resolutionStepper.doubleValue) == 1.2345678,
      "Return: field \"\(resolutionField.currentEditor()?.string ?? "-")\", saved \(savedResolution()), stepper \(resolutionStepper.doubleValue)")
// Its number getters read while edited do not rewrite the text being typed, and give the number it shows (12th audit
// medium 2).
if let editor12 = resolutionField.currentEditor() as? NSTextView {
    editor12.selectAll(nil)
    editor12.insertText("3.", replacementRange: editor12.selectedRange())
    let read = (resolutionField.integerValue, resolutionField.floatValue, resolutionField.doubleValue)
    let text = resolutionField.stringValue  // read by AppKit itself while typing (13th audit medium 1)
    let object = resolutionField.objectValue as? NSNumber
    check(editor12.string == "3." && text == "3." && object == 3 && read.0 == 3 && read.1 == 3 && read.2 == 3,
          "getters while edited: text \"\(editor12.string)\", read \(read)")
    // Cleared and left: the field keeps the number it held, and its stepper gets it (12th audit medium 3).
    editor12.selectAll(nil)
    editor12.insertText("", replacementRange: editor12.selectedRange())
} else { check(false, "no field editor after Return") }
fieldWindow.makeFirstResponder(nil)
controllerG.saveSettings()
check(resolutionField.floatValue == 1.2345678 && savedAuto()?["resolution"] as? Float == 1.2345678
      && Float(resolutionStepper.doubleValue) == 1.2345678,
      "left empty: field \(resolutionField.stringValue), saved \(savedResolution()), stepper \(resolutionStepper.doubleValue)")
check(resolutionField.numberShown?.floatValue == 1.2345678, "the number shown: \(String(describing: resolutionField.numberShown))")
// Numbers saved by earlier versions keep their digits (10th audit medium 1): a small delay, a DPI just under a whole
// number; a whole-number field shows (and gives) the whole part, as earlier versions read it, also from typed decimals,
// and its stepper gets the same (10th audit medium 2).
let delayField = SettingsUI.makeNumberField(minimum: 0, maximum: 9999, fractionDigits: 3) as! NumberField
(delayField.formatter as! NumberFormatter).locale = Locale(identifier: "en_US")
delayField.floatValue = 0.0004
check(delayField.floatValue == 0.0004 && delayField.stringValue == "0", "a small delay: \(delayField.stringValue)")
delayField.floatValue = 1.2345678
check(delayField.stringValue == "1.235" && delayField.floatValue == 1.2345678,
      "more digits than shown are kept: \(delayField.stringValue), \(delayField.floatValue)")
let dpiField = SettingsUI.makeNumberField(minimum: 1, maximum: 10000, fractionDigits: 3) as! NumberField
(dpiField.formatter as! NumberFormatter).locale = Locale(identifier: "en_US")
dpiField.floatValue = 143.9996
check(dpiField.floatValue == 143.9996 && dpiField.stringValue == "144", "a DPI under 144: \(dpiField.stringValue)")
let loopField = SettingsUI.makeNumberField(minimum: 0, maximum: 9999) as! NumberField
(loopField.formatter as! NumberFormatter).locale = Locale(identifier: "en_US")
let loopStepper = NSStepper()
loopStepper.minValue = 0; loopStepper.maxValue = 9999; loopStepper.increment = 1
loopStepper.target = loopField; loopStepper.action = #selector(NSControl.takeIntValueFrom(_:))
loopField.target = loopStepper; loopField.action = #selector(NSControl.takeIntValueFrom(_:))
loopField.floatValue = 12.9
check(loopField.integerValue == 12 && loopField.stringValue == "12", "a whole number saved as 12.9: \(loopField.stringValue)")
loopField.translatesAutoresizingMaskIntoConstraints = true
loopField.frame = NSRect(x: 140, y: 10, width: 50, height: 22)
fieldWindow.contentView?.addSubview(loopField)
fieldWindow.contentView?.addSubview(loopStepper)
check(fieldWindow.makeFirstResponder(loopField), "the whole-number field takes the keyboard")
guard let loopEditor = loopField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
loopEditor.selectAll(nil)
loopEditor.insertText("12.9", replacementRange: loopEditor.selectedRange())
loopField.sendAction(loopField.action, to: loopField.target)
fieldWindow.makeFirstResponder(nil)
check(loopField.integerValue == 12 && loopField.stringValue == "12" && loopStepper.integerValue == 12,
      "12.9 typed in a whole-number field: field \(loopField.stringValue), stepper \(loopStepper.integerValue)")
loopStepper.integerValue += 1
loopField.takeIntValueFrom(loopStepper)
check(loopField.stringValue == "13", "its stepper after it: \(loopField.stringValue)")

// Text in the middle of an input method's conversion is not saved as typed text, but the text confirmed before it
// (not saved yet) is; other changes are saved (1st audit medium 5, 2nd audit medium 3).
controllerG.settings["sourceBody"] = "a仮cd"
controllerG.sourceTextView?.textBeforeConversion = "abcd"
controllerG.sourceTextView?.converting = true
controllerG.settings["tabWidth"] = 10
event()
pump(0.8)
check(savedAuto()?["sourceBody"] as? String == "abcd" && savedAuto()?["tabWidth"] as? Int == 10,
      "during a conversion: \(String(describing: savedAuto()))")
controllerG.settings["sourceBody"] = "a変c"
controllerG.sourceTextView?.converting = false
event()
pump(0.8)
check(savedAuto()?["sourceBody"] as? String == "a変c", "the text confirmed is saved")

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
check(savedAuto()?["stale"] == nil, "with the current settings")
profiles.removeProfileForName(autoSavedProfileName)

// The first launch saves nothing until the programs to use have been chosen (medium 3).
let firstDefaults = CountingDefaults()
let first = ControllerG()
let firstProfiles = ProfileController()
firstProfiles.defaults = firstDefaults
firstProfiles.setValue(first, forKey: "controllerG")
first.profileController = firstProfiles
let firstTable = NSTableView()
firstTable.addTableColumn(NSTableColumn(identifier: .init("name")))
firstTable.dataSource = firstProfiles
firstProfiles.setValue(firstTable, forKey: "profilesTableView")
let firstField = NSTextField()
firstProfiles.setValue(firstField, forKey: "saveAsTextField")
firstProfiles.setValue(NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), forKey: "profilesWindow")
(first.resolutionTextField.formatter as! NumberFormatter).locale = Locale(identifier: "en_US")
first.resolutionTextField.floatValue = 2
first.resolutionTextField.frame = NSRect(x: 10, y: 10, width: 120, height: 22)
let firstWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.titled], backing: .buffered,
                           defer: false)
firstWindow.isReleasedWhenClosed = false
firstWindow.contentView?.addSubview(first.resolutionTextField)
first.startSaving(firstLaunch: true)
first.settings["tabWidth"] = 3
event()
pump(0.8)
check(firstDefaults.profileWrites == 0, "the first launch saved before the programs were chosen")
// A number being typed when the choice ends is not rewritten by that first save (2nd audit, medium 1).
check(firstWindow.makeFirstResponder(first.resolutionTextField), "the number field takes the keyboard")
guard let firstEditor = first.resolutionTextField.currentEditor() as? NSTextView else { check(false, "no field editor"); exit(1) }
firstEditor.selectAll(nil)
firstEditor.insertText("1.", replacementRange: firstEditor.selectedRange())
let writesBefore = firstDefaults.profileWrites
first.endFirstLaunchSetup()
check(firstEditor.string == "1." && firstEditor.selectedRange().location == 2,
      "the first save rewrote the number being typed: \"\(firstEditor.string)\"")
check(firstDefaults.profileWrites == writesBefore + 1 && (firstDefaults.array(forKey: "profileNames") as? [String]) == [autoSavedProfileName],
      "the choice made, the settings are saved with the presets")
firstWindow.makeFirstResponder(nil)
first.settings["tabWidth"] = 11
event()
pump(0.8)
check(firstDefaults.profileWrites == writesBefore + 2, "and saved on change from then on")

// A preset added before the choice of programs is saved, but not the current settings: the next launch is a first
// launch again (2nd audit, medium 2).
let presetDefaults = CountingDefaults()
let presetFirst = ControllerG()
let presetProfiles = ProfileController()
presetProfiles.defaults = presetDefaults
presetProfiles.setValue(presetFirst, forKey: "controllerG")
let presetTable = NSTableView()
presetTable.dataSource = presetProfiles
presetProfiles.setValue(presetTable, forKey: "profilesTableView")
let presetField = NSTextField()
presetProfiles.setValue(presetField, forKey: "saveAsTextField")
presetProfiles.setValue(NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), forKey: "profilesWindow")
presetFirst.profileController = presetProfiles
presetFirst.startSaving(firstLaunch: true)
presetField.stringValue = "Print"
presetProfiles.addProfile(presetField)
check((presetDefaults.array(forKey: "profileNames") as? [String]) == ["Print"],
      "before the choice of programs, a preset is saved without the current settings: \(String(describing: presetDefaults.array(forKey: "profileNames")))")
presetFirst.endFirstLaunchSetup()
check((presetDefaults.array(forKey: "profileNames") as? [String]) == ["Print", autoSavedProfileName], "then with them")

// The next launch reads the settings saved last.
let next = ProfileController()
next.defaults = defaults
next.loadProfilesFromPlist()
check(next.profileForName(autoSavedProfileName)?["tabWidth"] as? Int == controllerG.settings["tabWidth"] as? Int,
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
                        str(ROOT / "Sources/Editor/AutoSelectTextField.swift"), str(ROOT / "Sources/Settings/SettingsUI.swift"),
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
