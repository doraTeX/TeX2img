#!/usr/bin/env python3
"""余白の比の固定（issue #107）を，製品の MarginRatioLock.swift と NumberField を AppKit の欄・ステッパで組んで確かめる。
窓は出さず，defaults にも書き込まない。固定中は 1 辺を打鍵・ステッパで変えると他の辺が固定したときの比で変わり，
基準を保つので戻せば元に戻る。基準が 0 の辺・すべて 0・1000 の上限，固定していないとき，プロファイルを読んだときの
基準の取り直しも確かめる。ControllerG がプロファイルに保存し読み込むことも，ソースから確かめる。
--mutations は要の部分を変えて，試験が落ちることを確かめる。"""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = Path(__file__).resolve().parents[1]
LOCK = ROOT / "Sources/Settings/MarginRatioLock.swift"

MAIN = r'''
import AppKit

var failures = 0
func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if !ok { print("FAIL \(name) \(detail())"); failures += 1 }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

func make() -> (MarginRatioLock, [NSTextField], [NSStepper]) {
    var fields: [NSTextField] = []
    var steppers: [NSStepper] = []
    for _ in 0..<4 {
        let field = SettingsUI.makeNumberField(minimum: 0, maximum: 1000)
        let stepper = SettingsUI.makeStepper(minimum: 0, maximum: 1000)
        stepper.target = field
        stepper.action = #selector(NSControl.takeIntValueFrom(_:))
        field.target = stepper
        field.action = #selector(NSControl.takeIntValueFrom(_:))
        fields.append(field)
        steppers.append(stepper)
    }
    return (MarginRatioLock(fields: fields, steppers: steppers, maximum: 1000, title: "Keep the ratio of the margins"), fields, steppers)
}
func set(_ values: [Int], _ fields: [NSTextField], _ steppers: [NSStepper]) {
    for (i, v) in values.enumerated() { fields[i].integerValue = v; steppers[i].integerValue = v }
}
func values(_ fields: [NSTextField]) -> [Int] { fields.map(\.integerValue) }
func step(_ stepper: NSStepper, by delta: Double) {
    stepper.doubleValue += delta
    NSApp.sendAction(stepper.action!, to: stepper.target, from: stepper)
}

// A window off screen, never shown, so that a field can be edited (typing goes through its field editor).
let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 400, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
func type(_ text: String, into field: NSTextField) {
    if field.superview == nil { window.contentView!.addSubview(field) }
    if field.currentEditor() == nil { _ = window.makeFirstResponder(field) }
    guard let editor = field.currentEditor() as? NSTextView else { expect("the field is edited", false); return }
    editor.string = text
    editor.didChangeText()
}

do {
    let (lock, fields, steppers) = make()
    expect("open by default", !lock.isLocked && lock.button.state == .off)
    expect("the steppers go through the lock", steppers.allSatisfy { $0.target === lock })
    expect("the fields keep their steppers", zip(fields, steppers).allSatisfy { $0.target === $1 && $0.action == #selector(NSControl.takeIntValueFrom(_:)) })
    expect("a lock image", lock.button.image != nil && lock.button.alternateImage != nil && lock.button.toolTip == "Keep the ratio of the margins")

    // Open: a margin changes alone, by the stepper as before.
    set([10, 20, 5, 0], fields, steppers)
    step(steppers[0], by: 1)
    expect("open: the stepper changes its margin alone", values(fields) == [11, 20, 5, 0], "\(values(fields))")

    // Locked by the button: the ratio when it was locked.
    set([10, 20, 5, 0], fields, steppers)
    lock.button.performClick(nil)
    expect("the button locks", lock.isLocked && lock.reference == [10, 20, 5, 0], "\(lock.reference)")
    step(steppers[0], by: 1)
    expect("the stepper changes the others by the ratio", values(fields) == [11, 22, 6, 0], "\(values(fields))")
    expect("the steppers follow", steppers.map(\.integerValue) == [11, 22, 6, 0], "\(steppers.map(\.integerValue))")
    step(steppers[0], by: -1)
    expect("back again: the reference is kept", values(fields) == [10, 20, 5, 0], "\(values(fields))")
    step(steppers[1], by: 20)
    expect("another margin", values(fields) == [20, 40, 10, 0], "\(values(fields))")

    // Typed: each keystroke, from the reference.
    type("1", into: fields[2])
    expect("typed 1", values(fields) == [2, 4, 1, 0], "\(values(fields))")
    type("15", into: fields[2])
    expect("typed 15", values(fields) == [30, 60, 15, 0], "\(values(fields))")
    expect("the steppers follow typing", steppers[0].integerValue == 30 && steppers[1].integerValue == 60, "\(steppers.map(\.integerValue))")
    window.makeFirstResponder(nil)
    // Held 15 (confirmed): an empty field or a number out of range counts as 15.
    type("", into: fields[2])
    expect("an empty field counts as its number", values(fields)[0...1] == [30, 60], "\(values(fields))")
    type("2000", into: fields[2])
    expect("out of range counts as its number, not 2000", values(fields)[0...1] == [30, 60], "\(values(fields))")
    window.makeFirstResponder(nil)

    // Rounding and the upper bound.
    set([10, 3, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[0], by: -5)
    expect("rounded to the nearest", values(fields) == [5, 2, 0, 0], "\(values(fields))")
    step(steppers[1], by: 1)
    expect("from the reference, not from the rounded margins", values(fields) == [10, 3, 0, 0], "\(values(fields))")
    set([10, 1, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[1], by: 199)
    expect("the upper bound", values(fields) == [1000, 200, 0, 0], "\(values(fields))")
    step(steppers[1], by: -190)
    expect("under the bound the ratio comes back", values(fields) == [100, 10, 0, 0], "\(values(fields))")

    // All 0: the margins change together.
    set([0, 0, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[3], by: 1)
    expect("all 0: the margins change together", values(fields) == [1, 1, 1, 1], "\(values(fields))")
    type("12", into: fields[0])
    expect("all 0 typed", values(fields) == [12, 12, 12, 12], "\(values(fields))")
    window.makeFirstResponder(nil)

    // A margin of 0 among others: it changes alone, also typed digit by digit; another margin then keeps the new ratio.
    set([0, 10, 10, 10], fields, steppers)
    lock.isLocked = true
    type("1", into: fields[0])
    type("12", into: fields[0])
    expect("a 0 margin changes alone", values(fields) == [12, 10, 10, 10], "\(values(fields))")
    window.makeFirstResponder(nil)
    step(steppers[0], by: 1)
    expect("and again alone", values(fields) == [13, 10, 10, 10], "\(values(fields))")
    step(steppers[1], by: 10)
    expect("another margin keeps the new ratio", values(fields) == [26, 20, 20, 20], "\(values(fields))")

    // A margin of 0 joining after the others were changed: the ratio is that of the margins shown, not of the old reference.
    set([10, 20, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[0], by: 10)
    expect("before joining", values(fields) == [20, 40, 0, 0], "\(values(fields))")
    step(steppers[2], by: 5)
    expect("the 0 margin changes alone", values(fields) == [20, 40, 5, 0], "\(values(fields))")
    step(steppers[0], by: 1)
    expect("the margins shown are the ratio", values(fields) == [21, 42, 5, 0], "\(values(fields))")

    // A margin of 0 left at 0 (emptied, typed 0, out of range) does not take the reference again.
    set([10, 3, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[0], by: -5)
    type("", into: fields[2])
    type("0", into: fields[2])
    type("2000", into: fields[2])
    window.makeFirstResponder(nil)
    step(steppers[0], by: 5)
    expect("a 0 margin left at 0 keeps the ratio", values(fields) == [10, 3, 0, 0], "\(values(fields))")

    // Another margin of 0 left at 0 does not end the margin changing alone.
    set([10, 3, 0, 0], fields, steppers)
    lock.isLocked = true
    type("1", into: fields[2])
    window.makeFirstResponder(nil)
    type("", into: fields[3])
    type("0", into: fields[3])
    window.makeFirstResponder(nil)
    step(steppers[2], by: 1)
    expect("another 0 margin left at 0", values(fields) == [10, 3, 2, 0], "\(values(fields))")
    // The same number again (emptied, typed again, out of range) changes nothing.
    set([10, 3, 0, 0], fields, steppers)
    lock.isLocked = true
    type("1", into: fields[2])
    window.makeFirstResponder(nil)
    type("", into: fields[0])
    type("10", into: fields[0])
    window.makeFirstResponder(nil)
    step(steppers[2], by: 1)
    expect("the same number again keeps the margin changing alone", values(fields) == [10, 3, 2, 0], "\(values(fields))")
    set([10, 3, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[0], by: -9)
    expect("rounded to 0", values(fields) == [1, 0, 0, 0], "\(values(fields))")
    type("", into: fields[1])
    window.makeFirstResponder(nil)
    expect("a margin rounded to 0 and emptied changes nothing", values(fields) == [1, 0, 0, 0], "\(values(fields))")

    // All 0: typed 0, the margins go back to 0 together.
    set([0, 0, 0, 0], fields, steppers)
    lock.isLocked = true
    step(steppers[0], by: 5)
    step(steppers[1], by: -5)
    expect("all 0: back to 0 together", values(fields) == [0, 0, 0, 0], "\(values(fields))")

    // Opened: the margins change alone again.
    set([26, 20, 20, 20], fields, steppers)
    lock.button.performClick(nil)
    step(steppers[0], by: 1)
    expect("opened: alone", !lock.isLocked && values(fields) == [27, 20, 20, 20], "\(values(fields))")

    // A profile taken while locked: its margins are the reference.
    set([4, 8, 0, 2], fields, steppers)
    lock.isLocked = true
    expect("a profile taken locked", lock.reference == [4, 8, 0, 2], "\(lock.reference)")
    step(steppers[3], by: 1)
    expect("from the profile's ratio", values(fields) == [6, 12, 0, 3], "\(values(fields))")
}

print(failures == 0 ? "PASS: the ratio of the margins is kept while locked" : "FAILED: \(failures)")
exit(failures == 0 ? 0 : 1)
'''


def static_failures():
    controller = (ROOT / "Sources/Controllers/ControllerG.swift").read_text(encoding="utf-8")
    settings = (ROOT / "Sources/Settings/ControllerG+Settings.swift").read_text(encoding="utf-8")
    constants = (ROOT / "Sources/Core/GlobalConstants.swift").read_text(encoding="utf-8")
    project = (ROOT / "TeX2img.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    failures = []
    for text, needle, message in [
        (constants, 'let MarginRatioLockedKey = "marginRatioLocked"\n', "the profile key"),
        (controller, "currentProfile[MarginRatioLockedKey] = marginRatioLock.button.state.rawValue\n", "the lock is saved"),
        # A profile without the key (an earlier version's) leaves it open.
        (controller, "marginRatioLock.isLocked = aProfile.boolForKey(MarginRatioLockedKey)\n", "the lock is read from a profile"),
        (settings, "marginRatioLock?.isLocked = false\n", "a new installation leaves it open"),
        (settings, 'marginRows.append(SettingsUI.row(label("Keep the ratio of the margins"), marginRatioLock.button))', "the row"),
        (project, "MarginRatioLock.swift in Sources */,", "the file is built into the app"),
    ]:
        if needle not in text:
            failures.append(message)
    # The margins are read before the lock takes them as the reference.
    if controller.find("marginRatioLock.isLocked = aProfile") < controller.find("bottomMarginStepper.integerValue = bottomMarginTextField.integerValue"):
        failures.append("the reference is taken after the margins are read")
    for lang in ("en", "ja"):
        if '"Keep the ratio of the margins" = ' not in (ROOT / f"Resources/{lang}.lproj/Localizable.strings").read_text(encoding="utf-8"):
            failures.append(f"the title in {lang}")
    return failures


def run(lock_source):
    work = Path(tempfile.mkdtemp(prefix="tex2img-margin-lock-"))
    try:
        (work / "main.swift").write_text(MAIN, encoding="utf-8")
        (work / "MarginRatioLock.swift").write_text(lock_source, encoding="utf-8")
        name = defaults_guard.unique_tool_name("margin-lock")
        binary = work / name
        build = subprocess.run(["xcrun", "swiftc", "-module-name", "MarginLock", str(work / "MarginRatioLock.swift"),
                                str(ROOT / "Sources/Editor/AutoSelectTextField.swift"), str(ROOT / "Sources/Settings/SettingsUI.swift"),
                                str(work / "main.swift"), "-o", str(binary)], capture_output=True, text=True)
        if build.returncode:
            return 1, build.stdout + build.stderr
        home = work / "home"
        home.mkdir()
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), TMPDIR=str(work) + "/")
        result = subprocess.run([str(binary)], env=env, capture_output=True, text=True, timeout=120)
        code = result.returncode
        if defaults_guard.check_untouched(name):
            code = 1
        return code, result.stdout + result.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


MUTATIONS = [
    ("        if base > 0 {\n", "        if base > 0 && false {\n", "the others do not follow"),
    ("        reference = fields.map(\\.integerValue)\n        lastValues = reference\n        marginChangedAlone = nil\n",
     "        lastValues = fields.map(\\.integerValue)\n        marginChangedAlone = nil\n",
     "locking takes no reference"),
    ("        guard isLocked else { return }\n", "", "open, the others follow too"),
    (".rounded(.toNearestOrAwayFromZero)", ".rounded(.down)", "rounded down"),
    ("            reference[index] = value\n            return\n", "            return\n", "a margin changed alone does not join the ratio"),
    ("            marginChangedAlone = index\n", "", "the digits typed in a margin of 0 multiply"),
    ("        if value == lastValues[index] { return }\n", "", "the same number again scales the others"),
    ("        lastValues[index] = value\n        if fields[index]", "        if fields[index]", "the margins set are not remembered"),
    ("            takeReference()\n            reference[index] = value\n", "            reference[index] = value\n", "the ratio of two references mixed"),
    ("            for other in fields.indices where other != index { set(value, at: other) }\n", "", "all 0: the others stay"),
]


def main():
    failures = static_failures()
    for f in failures:
        print("FAIL: " + f, file=sys.stderr)
    source = LOCK.read_text(encoding="utf-8")
    code, output = run(source)
    sys.stdout.write(output)
    if failures or code:
        return 1
    if "--mutations" in sys.argv:
        for old, new, label in MUTATIONS:
            assert source.count(old) == 1, label
            code, _ = run(source.replace(old, new))
            if code == 0:
                print(f"FAIL: the mutation went unnoticed: {label}")
                return 1
            print(f"DETECTED {label}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
