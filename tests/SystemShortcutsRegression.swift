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
// Show Help menu and Move focus to next window are matched by AppKit by the character of their key, on any key that
// types it with the modifiers it needs, not by the key's place (TeXShop 6.01): on a French layout the place of / is =,
// and Shift-Command-= (Zoom In) still reaches the application.
var layoutSources: [TISInputSource] = []
func layoutData(_ identifier: String) -> CFData? {
    let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
    let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
    layoutSources += sources
    return sources.first.flatMap { source in
        TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() }
    }
}
func keyboardType(_ wanted: PhysicalKeyboardLayoutType) -> UInt32 {
    for type in UInt32(0)..<256 where KBGetLayoutType(Int16(type)) == wanted { return type }
    return 0
}
do {
    let us = layoutData("com.apple.keylayout.US"), french = layoutData("com.apple.keylayout.French"), german = layoutData("com.apple.keylayout.German")
    let swissGerman = layoutData("com.apple.keylayout.SwissGerman"), adlam = layoutData("com.apple.keylayout.Adlam-QWERTY")
    check(us != nil && french != nil && german != nil && swissGerman != nil && adlam != nil, "the US, French, German, Swiss German and Adlam QWERTY layouts are at hand")
    let ansi = keyboardType(PhysicalKeyboardLayoutType(kKeyboardANSI)), iso = keyboardType(PhysicalKeyboardLayoutType(kKeyboardISO)),
        jis = keyboardType(PhysicalKeyboardLayoutType(kKeyboardJIS))
    let shift = UInt32(shiftKey), help = command | shift
    func typed(_ character: String, _ modifiers: UInt32, _ layout: CFData?, _ type: UInt32 = ansi) -> Set<ShortcutBinding> {
        Set(SystemShortcuts.characterBindings(character: character, carbonModifiers: modifiers, layout: layout, keyboardType: type))
    }
    func placed(_ code: UInt16, _ modifiers: UInt32, _ layout: CFData?) -> Set<ShortcutBinding> {
        Set(SystemShortcuts.bindings(code: code, carbonModifiers: modifiers, layout: layout, keyboardType: ansi))
    }
    let usHelp = typed("/", help, us)
    check(usHelp.contains(ShortcutBinding("/", [.command, .shift])) && usHelp.contains(ShortcutBinding("?", .command)),
          "on a US layout Show Help menu is Shift-Command-/, also spelled Command-?")
    check(placed(44, help, us).isSubset(of: usHelp), "on a US layout Show Help menu keeps the key it had by its place")
    // A key given to Show Help menu is looked for in the same way: a dead key, or a key that types a character outside
    // the BMP, counts by what it types with Shift (! at the place of = on a US keyboard, Swiss German, and at the place of
    // 2, Adlam QWERTY).
    check(!placed(30, help, swissGerman).isEmpty && placed(30, help, swissGerman).isSubset(of: typed("!", help, swissGerman)),
          "a dead key that types the character of Show Help menu with Shift is its key")
    check(!placed(18, help, adlam).isEmpty && placed(18, help, adlam).isSubset(of: typed("!", help, adlam)),
          "a key that types a character outside the BMP and the character of Show Help menu with Shift is its key")
    for type in [ansi, iso, jis] {
        check(!typed("/", help, us, type).contains(ShortcutBinding("/", .command)), "on a US layout Command-/ without Shift is not Show Help menu (keyboard type \(type))")
    }
    let frenchHelp = typed("/", help, french)
    check(frenchHelp.contains(ShortcutBinding(":", [.command, .shift])), "on a French layout Show Help menu is Shift-Command-:, the key that types /")
    check(!frenchHelp.contains(ShortcutBinding("=", [.command, .shift])) && !frenchHelp.contains(ShortcutBinding("+", .command)),
          "on a French layout Show Help menu is not Shift-Command-=, the place of / on a US layout")
    check(!frenchHelp.contains(ShortcutBinding("?", .command)) && !frenchHelp.contains(ShortcutBinding(",", [.command, .shift])),
          "on a French layout Show Help menu is not Command-?, the key that types ?")
    let germanHelp = typed("/", help, german)
    check(germanHelp.contains(ShortcutBinding("7", [.command, .shift])), "on a German layout Show Help menu is Shift-Command-7, the key that types /")
    check(!germanHelp.contains(ShortcutBinding("-", [.command, .shift])) && !germanHelp.contains(ShortcutBinding("_", .command))
          && !germanHelp.contains(ShortcutBinding("?", .command)), "on a German layout Show Help menu is neither Shift-Command-- nor Command-?")
    check(typed("", help, us).isEmpty && typed("/", help, nil).isEmpty, "without a character or a layout, Show Help menu has no key")

    // Move focus to next window: @ (as macOS saves it for a JIS keyboard, at the place of [ on a US one) is
    // Shift-Command-2 on a US layout and Option-Command-L on a German one, not Command-[ or Command-ü at that place.
    let usNext = typed("@", command, us)
    check(usNext.contains(ShortcutBinding("2", [.command, .shift])) && usNext.contains(ShortcutBinding("@", .command)),
          "on a US layout Move focus to next window given @ is Shift-Command-2, also spelled Command-@")
    check(!usNext.contains(ShortcutBinding("[", .command)) && !usNext.contains(ShortcutBinding("2", .command)),
          "on a US layout Move focus to next window given @ is neither Command-[ nor Command-2")
    let germanNext = typed("@", command, german)
    check(placed(37, command | option, german).isSubset(of: germanNext) && germanNext.contains(ShortcutBinding("l", [.command, .option])),
          "on a German layout Move focus to next window given @ is Option-Command-L")
    check(!germanNext.contains(ShortcutBinding("ü", .command)) && !germanNext.contains(ShortcutBinding("l", .command)),
          "on a German layout Move focus to next window given @ is neither Command-ü nor Command-L")
    let usDefault = typed("`", command, us)
    check(usDefault.contains(ShortcutBinding("`", .command)) && !usDefault.contains(ShortcutBinding("`", [.command, .option]))
          && !usDefault.contains(ShortcutBinding("~", [.command, .option])) && !usDefault.contains(ShortcutBinding("`", [.command, .shift, .option])),
          "on a US layout Move focus to next window is Command-` alone, not with modifiers ` does not need")
    check(!usHelp.contains(ShortcutBinding("/", [.command, .shift, .option])) && !usHelp.contains(ShortcutBinding("?", [.command, .option])),
          "on a US layout Show Help menu takes no key with Option, which / does not need")

    // The character of the key, from System Settings' tables and the saved keys.
    func keyboardTable(_ name: String, key: Int, modifier: UInt, number: Int) -> [[String: Any]] {
        [["items": [["name": "DO_NOT_LOCALIZE: Keyboard", "elements": [
            ["name": "DO_NOT_LOCALIZE: \(name)", "key": key, "modifier": modifier, "sybmolichotkey": number]]]]]]
    }
    let nextTables = keyboardTable("Move focus to next window", key: 50, modifier: NSEvent.ModifierFlags.command.rawValue, number: 27)
    var next = SystemShortcuts.entries(hotKeys: [hotKey(50, command)], saved: [:], tables: nextTables) { $0 }
    check(next.count == 1 && next.first?.character == "`", "Move focus to next window has the character of its key, ` by default")
    let jisSaved: [String: Any] = ["27": ["enabled": true, "value": ["parameters": [64, 33, NSEvent.ModifierFlags.command.rawValue]]]]
    next = SystemShortcuts.entries(hotKeys: [hotKey(33, command)], saved: jisSaved, tables: nextTables) { $0 }
    check(next.count == 1 && next.first?.character == "@", "Move focus to next window has the character of its key, @ as saved for a JIS keyboard")
    let helpTables = keyboardTable("Show Help menu", key: 44, modifier: NSEvent.ModifierFlags([.command, .shift]).rawValue, number: 98)
    var helpEntries = SystemShortcuts.entries(hotKeys: [hotKey(44, help)], saved: [:], tables: helpTables) { $0 }
    check(helpEntries.count == 1 && helpEntries.first?.character == "/", "Show Help menu has the character of its default key, /")
    let moved: [String: Any] = ["98": ["enabled": true, "value": ["parameters": [104, 4, NSEvent.ModifierFlags([.command, .option]).rawValue]]]]
    helpEntries = SystemShortcuts.entries(hotKeys: [hotKey(4, command | option)], saved: moved, tables: helpTables) { $0 }
    check(helpEntries.count == 1 && helpEntries.first?.character == "h", "Show Help menu given another key has that key's character")
    let function: [String: Any] = ["98": ["enabled": true, "value": ["parameters": [65535, 122, NSEvent.ModifierFlags.command.rawValue]]]]
    helpEntries = SystemShortcuts.entries(hotKeys: [hotKey(122, command)], saved: function, tables: helpTables) { $0 }
    check(helpEntries.count == 1 && helpEntries.first?.character == nil, "Show Help menu on a key without a character goes by the key's place")
    let malformed: [String: Any] = ["98": ["enabled": true, "value": ["parameters": ["47", 44, NSEvent.ModifierFlags([.command, .shift]).rawValue]]]]
    helpEntries = SystemShortcuts.entries(hotKeys: [hotKey(44, help)], saved: malformed, tables: helpTables) { $0 }
    check(helpEntries.count == 1 && helpEntries.first?.character == nil, "a saved key of Show Help menu that is not a number gives no character")
    let others = SystemShortcuts.entries(hotKeys: [hotKey(19, control)], saved: [:], tables: tables) { $0 }
    check(others.count == 1 && others.first?.character == nil, "other shortcuts of macOS go by the key's place")

    // A menu on the German and the US layout with Move focus to next window given @.
    var currentLayout: SystemShortcuts.Layout = ("German", german, ansi)
    SystemShortcuts.layoutProvider = { currentLayout }
    func makeMenu(_ items: [(String, String, NSEvent.ModifierFlags)]) -> (NSMenu, [NSMenuItem]) {
        let menu = NSMenu(title: "Main")
        let holder = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        holder.submenu = NSMenu(title: "View")
        menu.addItem(holder)
        let made = items.map { title, key, flags -> NSMenuItem in
            let item = holder.submenu!.addItem(withTitle: title, action: NSSelectorFromString("\(title):"), keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            item.allowsAutomaticKeyEquivalentLocalization = false
            return item
        }
        return (menu, made)
    }
    let (nextMenu, nextItems) = makeMenu([("uUmlaut", "ü", .command), ("bracket", "[", .command), ("optionL", "l", [.command, .option]), ("two", "2", [.command, .shift])])
    let (uUmlaut, bracket, optionL, two) = (nextItems[0], nextItems[1], nextItems[2], nextItems[3])
    SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 33, modifiers: command, name: "Move focus to next window", category: "Keyboard", character: "@")] }
    SystemShortcuts.reload()
    let nextStore = ShortcutStore(menu: nextMenu, defaults: MemoryDefaults())
    func commandIn(_ store: ShortcutStore, _ item: NSMenuItem) -> ShortcutCommand { store.commands.first { $0.item === item }! }
    check(uUmlaut.keyEquivalent == "ü" && nextStore.systemShortcut(taking: commandIn(nextStore, uUmlaut)) == nil, "on a German layout Command-ü reaches TeX2img")
    check(optionL.keyEquivalent == "" && nextStore.systemShortcut(taking: commandIn(nextStore, optionL))?.name == "Move focus to next window",
          "on a German layout Move focus to next window takes Option-Command-L")
    currentLayout = ("US", us, ansi)
    SystemShortcuts.reload(); nextStore.refreshMenu()
    check(bracket.keyEquivalent == "[" && uUmlaut.keyEquivalent == "ü" && optionL.keyEquivalent == "l", "on a US layout Command-[ reaches TeX2img")
    check(two.keyEquivalent == "" && nextStore.systemShortcut(taking: commandIn(nextStore, two))?.name == "Move focus to next window",
          "on a US layout Move focus to next window takes Shift-Command-2")

    // A menu on the French layout with Show Help menu, and the keys recorded in Settings.
    let (helpMenu, helpItems) = makeMenu([("zoomIn", "=", [.command, .shift]), ("colon", ":", [.command, .shift]), ("slash", "/", [.command, .shift]), ("question", "?", .command)])
    let (zoomIn, colon, slash, question) = (helpItems[0], helpItems[1], helpItems[2], helpItems[3])
    SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 44, modifiers: help, name: "Show Help menu", category: "Keyboard", character: "/")] }
    currentLayout = ("French", french, ansi)
    SystemShortcuts.reload()
    let helpDefaults = MemoryDefaults()
    let helpStore = ShortcutStore(menu: helpMenu, defaults: helpDefaults)
    let zoomInCommand = commandIn(helpStore, zoomIn), colonCommand = commandIn(helpStore, colon)
    check(zoomIn.keyEquivalent == "=" && helpStore.systemShortcut(taking: zoomInCommand) == nil, "on a French layout Zoom In keeps Shift-Command-=, the place of / on a US layout")
    check(colon.keyEquivalent == "" && helpStore.systemShortcut(taking: colonCommand)?.name == "Show Help menu", "on a French layout Show Help menu takes Shift-Command-:")
    check(question.keyEquivalent == "?", "on a French layout Command-? reaches TeX2img")
    check(slash.keyEquivalent == "", "on a French layout Shift-Command-/ is the same key as Shift-Command-:, which Show Help menu takes")
    check(helpStore.conflict(for: ShortcutBinding(":", [.command, .shift]), except: zoomIn)?.isEmpty == false,
          "another command cannot take the key Show Help menu takes while a command keeps it")
    check(helpStore.setKey("k", modifiers: .command, for: colonCommand) == nil && colon.keyEquivalent == "k" && helpStore.systemShortcut(taking: colonCommand) == nil,
          "a command whose key Show Help menu takes can be given another key")
    check(helpStore.setKey(":", modifiers: [.command, .shift], for: zoomInCommand) == nil && zoomIn.keyEquivalent == ""
          && helpStore.systemShortcut(taking: zoomInCommand)?.name == "Show Help menu" && helpStore.isCustomized(zoomInCommand)
          && helpStore.displayKey(for: zoomInCommand) == ShortcutKeys.display(key: ":", modifiers: [.command, .shift]),
          "the key of Show Help menu recorded for Zoom In is saved, kept out of the menu and warned about")
    check(helpStore.setKey("=", modifiers: [.command, .shift], for: zoomInCommand) == nil && zoomIn.keyEquivalent == "="
          && helpStore.systemShortcut(taking: zoomInCommand) == nil, "Shift-Command-= recorded for Zoom In is in the menu")
    check(helpStore.setKey(":", modifiers: [.command, .shift], for: zoomInCommand) == nil && helpStore.restore(zoomInCommand) == nil
          && zoomIn.keyEquivalent == "=" && zoomIn.keyEquivalentModifierMask == [.command, .shift] && !helpStore.isCustomized(zoomInCommand)
          && helpStore.systemShortcut(taking: zoomInCommand) == nil, "restoring Zoom In brings Shift-Command-= back to the menu, with no warning")
    check(helpStore.restore(colonCommand) == nil && colon.keyEquivalent == "" && helpStore.systemShortcut(taking: colonCommand)?.name == "Show Help menu",
          "restoring a default that Show Help menu takes keeps it out of the menu again")
    helpStore.restoreAll()
    check(zoomIn.keyEquivalent == "=" && colon.keyEquivalent == "" && slash.keyEquivalent == "" && question.keyEquivalent == "?",
          "Restore All gives the same keys as the defaults")
    currentLayout = ("German", german, ansi)
    SystemShortcuts.reload(); helpStore.refreshMenu()
    check(zoomIn.keyEquivalent == "=" && colon.keyEquivalent == ":" && question.keyEquivalent == "?" && slash.keyEquivalent == "",
          "on a German layout Show Help menu takes Shift-Command-/ (Shift-Command-7) and none of the other keys")
    currentLayout = ("US", us, ansi)
    SystemShortcuts.reload(); helpStore.refreshMenu()
    check(zoomIn.keyEquivalent == "=" && colon.keyEquivalent == ":", "on a US layout Shift-Command-= and Shift-Command-: reach TeX2img")
    check(slash.keyEquivalent == "" && question.keyEquivalent == "", "on a US layout Show Help menu takes Shift-Command-/, also spelled Command-?")
    check(helpStore.setKey("/", modifiers: .command, for: zoomInCommand) == nil && zoomIn.keyEquivalent == "/" && zoomIn.keyEquivalentModifierMask == .command
          && helpStore.systemShortcut(taking: zoomInCommand) == nil, "on a US layout Command-/ recorded without Shift is in the menu, with no warning")
    _ = helpStore.restore(zoomInCommand)
    SystemShortcuts.entriesProvider = { [] }
    SystemShortcuts.layoutProvider = { usLayout() }
    SystemShortcuts.reload()
}

SystemShortcuts.entriesProvider = nil
SystemShortcuts.reload()
check(SystemShortcuts.current.shortcuts.isEmpty, "until TeX2img reads them, there are no shortcuts of macOS")

if failures > 0 { exit(1) }
print("System shortcut checks passed")
