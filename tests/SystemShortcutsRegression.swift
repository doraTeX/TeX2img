import AppKit
import Carbon.HIToolbox

// A key that a turned-on shortcut of macOS takes first never reaches TeX2img: the menu leaves it out, Settings keeps it
// as the command's key and names the shortcut of macOS (TeXShop 6.00). The shortcuts are given by the test; nothing of
// the Mac it runs on is read, and no window is shown. The defaults are in memory (MemoryDefaults).

_ = NSApplication.shared
var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { failures += 1; print("FAIL: \(message)") }
}

/// The US layout, so that key codes are the same keys on any Mac.
func usLayout(_ identifier: String = "com.apple.keylayout.US") -> SystemShortcuts.Layout {
    let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.US"] as CFDictionary
    let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
    let data = sources.first.flatMap { source in
        TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() }
    }
    return (identifier, data, UInt32(LMGetKbdType()))
}
SystemShortcuts.layoutProvider = { usLayout() }
let layout = usLayout()
check(layout.data != nil, "the US layout is found")
let control = UInt32(controlKey), command = UInt32(cmdKey), option = UInt32(optionKey)

// Keys of macOS as menu items give them.
check(SystemShortcuts.bindings(code: 122, carbonModifiers: 0, layout: layout.data, keyboardType: layout.keyboardType)
      == [ShortcutBinding(String(Character(Unicode.Scalar(NSF1FunctionKey)!)), [])], "F1")
check(SystemShortcuts.bindings(code: 123, carbonModifiers: control | SystemShortcuts.carbonGlobe, layout: layout.data, keyboardType: layout.keyboardType)
      == [ShortcutBinding(String(Character(Unicode.Scalar(NSLeftArrowFunctionKey)!)), .control)], "an arrow with the Globe key it carries")
check(SystemShortcuts.bindings(code: 3, carbonModifiers: control | command, layout: layout.data, keyboardType: layout.keyboardType)
      .contains(ShortcutBinding("f", [.control, .command])), "Control-Command-F")
check(SystemShortcuts.bindings(code: 44, carbonModifiers: command | UInt32(shiftKey), layout: layout.data, keyboardType: layout.keyboardType)
      .contains(ShortcutBinding("?", .command)), "Shift-Command-/ is Command-? too")
check(SystemShortcuts.bindings(code: 3, carbonModifiers: control | SystemShortcuts.carbonGlobe, layout: layout.data, keyboardType: layout.keyboardType).isEmpty,
      "a character key with the Globe key is no key of TeX2img")

// Names and groups from System Settings' tables; the saved key decides which shortcut has a key.
let tables: [[String: Any]] = [
    ["items": [["name": "Mission Control", "elements": [
        ["name": "Move left a space", "sybmolichotkey": 79, "key": 123, "modifier": NSEvent.ModifierFlags.control.rawValue],
        ["name": "Move right a space", "sybmolichotkey": 81, "key": 124, "modifier": NSEvent.ModifierFlags.control.rawValue],
    ]], ["name": "DO_NOT_LOCALIZE: Windows", "elements": [
        ["name": "Minimize", "sybmolichotkey": 233, "key": 46, "modifier": NSEvent.ModifierFlags.command.rawValue],
    ]]]],
    ["items": [["name": "Switch to Desktop 2", "sybmolichotkey": 119, "key": 19, "modifier": NSEvent.ModifierFlags.control.rawValue]],
     "category": "Expose and Spaces"],
]
func hotKey(_ code: Int, _ modifiers: UInt32, enabled: Bool = true) -> [String: Any] {
    [kHISymbolicHotKeyCode as String: code, kHISymbolicHotKeyModifiers as String: modifiers, kHISymbolicHotKeyEnabled as String: enabled]
}
// Move right a space was moved to Control-Option-Right Arrow.
let saved: [String: Any] = ["81": ["enabled": true, "value": ["parameters": [65535, 124, NSEvent.ModifierFlags([.control, .option]).rawValue]]]]
let entries = SystemShortcuts.entries(
    hotKeys: [hotKey(123, control), hotKey(124, control | option), hotKey(124, control), hotKey(19, control), hotKey(19, control | command, enabled: false),
              hotKey(46, command), hotKey(0, control | command)],
    saved: saved, tables: tables) { "<\($0)>" }
check(entries == [SystemShortcuts.Entry(code: 123, modifiers: control, name: "<Move left a space>", category: "<Mission Control>"),
                  SystemShortcuts.Entry(code: 124, modifiers: control | option, name: "<Move right a space>", category: "<Mission Control>"),
                  SystemShortcuts.Entry(code: 19, modifiers: control, name: "<Switch to Desktop 2>", category: "<Expose and Spaces>")],
      "named entries; the moved default, a turned-off key, window management and unnamed keys are left out: \(entries)")
check(SystemShortcuts.entries(hotKeys: [hotKey(0, control | command)], saved: [:], tables: []) { $0 } == [SystemShortcuts.Entry(code: 0, modifiers: control | command)],
      "without System Settings' tables every turned-on shortcut counts, without a name")

// The menu: Next Mark with its Option alternate, a command with no key, and Find.
let menu = NSMenu(title: "Main")
let editHolder = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
let edit = NSMenu(title: "Edit")
editHolder.submenu = edit
menu.addItem(editHolder)
let nextMark = edit.addItem(withTitle: "Next Mark", action: NSSelectorFromString("doNextBullet:"), keyEquivalent: "f")
nextMark.keyEquivalentModifierMask = [.control, .command]
let nextMarkDel = edit.addItem(withTitle: "Next Mark (Del)", action: NSSelectorFromString("doNextBulletAndDelete:"), keyEquivalent: "f")
nextMarkDel.keyEquivalentModifierMask = [.control, .option, .command]
nextMarkDel.isAlternate = true
let other = edit.addItem(withTitle: "Other", action: NSSelectorFromString("doOther:"), keyEquivalent: "")
let find = edit.addItem(withTitle: "Find", action: NSSelectorFromString("doFind:"), keyEquivalent: "e")
SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 3, modifiers: control | command, name: "Test Shortcut", category: "Mission Control")] }
let defaults = MemoryDefaults()
let store = ShortcutStore(menu: menu, defaults: defaults)
func commandOf(_ item: NSMenuItem) -> ShortcutCommand { store.commands.first { $0.item === item }! }
check(nextMark.keyEquivalent == "" && nextMarkDel.keyEquivalent == "", "the menu leaves out the key macOS takes, and its alternate's: \(nextMark.keyEquivalent)|\(nextMarkDel.keyEquivalent)")
check(store.systemShortcut(taking: commandOf(nextMark))?.name == "Test Shortcut" && store.systemShortcut(taking: commandOf(nextMarkDel)) == nil,
      "the shortcut of macOS is named for the command whose key it takes")
check(store.shownBinding(for: commandOf(nextMark)) == ShortcutBinding("f", [.control, .command]) && store.displayKey(for: commandOf(nextMark)) == "⌃⌘F"
      && !store.isCustomized(commandOf(nextMark)), "Settings keeps the key as the command's")
check(store.setKey("f", modifiers: [.control, .command], for: commandOf(other))?.contains("Edit › Next Mark") == true && other.keyEquivalent == "",
      "no other command takes the key")
func event(_ characters: String, _ flags: NSEvent.ModifierFlags, code: UInt16) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}
check(store.heldItem(for: event("f", [.control, .option, .command], code: 3)) === nextMarkDel, "the alternate's key still does its command")
check(store.heldItem(for: event("f", [.control, .command], code: 3)) == nil, "the key macOS takes is not held")
check(store.matches(for: event("f", [.control, .command], code: 3)).map(\.path) == ["Edit › Next Mark"], "key search finds the command")
// A key recorded while macOS has it is kept, and left out of the menu.
SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 3, modifiers: control | command, name: "Test Shortcut", category: "Mission Control"),
                                     SystemShortcuts.Entry(code: 38, modifiers: control | command, name: "Other Shortcut", category: nil)] }
store.refreshForSystemShortcuts()
check(store.setKey("j", modifiers: [.control, .command], for: commandOf(other)) == nil && other.keyEquivalent == ""
      && store.systemShortcut(taking: commandOf(other))?.name == "Other Shortcut" && store.isCustomized(commandOf(other)),
      "a recorded key macOS has is kept for the command")
check(defaults.dictionary(forKey: ShortcutStore.overridesKey)?["TSShortcut.doOther:.0"] != nil, "and saved")
// Turned off in System Settings, the keys come back to the menu.
SystemShortcuts.entriesProvider = { [] }
store.refreshForSystemShortcuts()
check(nextMark.keyEquivalent == "f" && nextMarkDel.keyEquivalent == "f" && other.keyEquivalent == "j" && store.systemShortcut(taking: commandOf(nextMark)) == nil,
      "the keys come back: \(nextMark.keyEquivalent)|\(nextMarkDel.keyEquivalent)|\(other.keyEquivalent)")
check(store.heldItem(for: event("f", [.control, .option, .command], code: 3)) == nil, "nothing is held then")
check(find.keyEquivalent == "e", "other keys are left alone")
// The same shortcuts are read again on another keyboard layout.
check(!SystemShortcuts.reload(), "nothing changed")
SystemShortcuts.layoutProvider = { usLayout("com.apple.keylayout.Other") }
check(SystemShortcuts.current.layout == "com.apple.keylayout.Other" && SystemShortcuts.reload() == false, "another layout reads the keys again")
SystemShortcuts.layoutProvider = { usLayout() }
check(SystemShortcuts.reload(), "a change of layout is a change when the shortcuts are read again")
SystemShortcuts.entriesProvider = nil
SystemShortcuts.reload()
check(SystemShortcuts.current.shortcuts.isEmpty, "until TeX2img reads them, there are no shortcuts of macOS")

if failures > 0 { exit(1) }
print("System shortcut checks passed")
