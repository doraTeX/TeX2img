import AppKit

// Themes added to TeX2img reach the theme folder of earlier users, and a theme of the user's own is never replaced
// (TeXShop 6.00's copy of new themes). ThemeStore.swift is compiled as it is. Run through
// tests/test_bundled_theme_delivery.py with the bundled themes' folder and a folder of its own to work in; TeX2img's themes
// and three made-up themes, standing for themes a new version adds, are put in a folder of the test. No window is shown,
// and no setting is read or written.

// A launch run by itself (the test runs it in a process of its own and stops it midway): the themes of a folder are
// installed as TeX2img's launch installs them.
if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--install" {
    ThemeStore(directory: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
        .installBundledThemes(from: URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true))
    exit(0)
}

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; FileHandle.standardError.write("FAIL: \(message)\n".data(using: .utf8)!) }
}

let themes = URL(fileURLWithPath: CommandLine.arguments[1])
let work = URL(fileURLWithPath: CommandLine.arguments[2])
let fm = FileManager.default
let old = ThemeStore.themesBeforeDelivery
// The themes TeXShop 6.00 added after RC 6, which TeX2img has too.
let texShop600 = ["Blueprint", "Chalkboard", "Chapter Head (Dark)", "Chapter Head (Light)", "Galley Proof (Dark)", "Galley Proof (Light)",
                  "Grove (Dark)", "Grove (Light)", "Handbill (Dark)", "Handbill (Light)", "Lagoon (Dark)", "Lagoon (Light)",
                  "Microscope (Dark)", "Microscope (Light)", "Prism (Dark)", "Prism (Light)", "Readout (Dark)", "Readout (Light)",
                  "Signpost (Dark)", "Signpost (Light)", "Thin Section (Dark)", "Thin Section (Light)", "Tidepool (Dark)",
                  "Tidepool (Light)", "Washi"]
check(Set(ThemeStore(directory: themes).titles()) == Set(old + texShop600),
      "the bundled themes are those copied before and the 25 of TeXShop 6.00: \(ThemeStore(directory: themes).titles())")
// The folder of an earlier version gets the 25 themes as TeX2img has them; its own themes stay.
do {
    let earlier = work.appendingPathComponent("earlier-real", isDirectory: true)
    try! fm.createDirectory(at: earlier, withIntermediateDirectories: true)
    for title in old { try! fm.copyItem(at: themes.appendingPathComponent(title + ".plist"), to: earlier.appendingPathComponent(title + ".plist")) }
    let lists = ThemeStore(directory: earlier).deliverBundledThemes(from: themes)
    check(lists.map { Set($0.delivered) == Set(old + texShop600) && $0.usersOwn.isEmpty } == true, "an earlier folder gets the 25 themes: \(String(describing: lists))")
    for title in texShop600 {
        check((try? Data(contentsOf: earlier.appendingPathComponent(title + ".plist"))) == (try? Data(contentsOf: themes.appendingPathComponent(title + ".plist"))),
              "an earlier folder: \(title) is copied as it is")
    }
}
// Themes that a new version adds, made up from the Lite and Dark themes.
let added = ["Added": "LiteTheme", "Added (Dark)": "DarkTheme", "Extra": "LiteTheme"]
let bundled = work.appendingPathComponent("bundled", isDirectory: true)
try! fm.createDirectory(at: bundled, withIntermediateDirectories: true)
for title in old { try! fm.copyItem(at: themes.appendingPathComponent(title + ".plist"), to: bundled.appendingPathComponent(title + ".plist")) }
for (title, base) in added {
    try! fm.copyItem(at: themes.appendingPathComponent(base + ".plist"), to: bundled.appendingPathComponent(title + ".plist"))
}
let newThemes = added.keys.sorted()
let names = ThemeStore(directory: bundled).titles()
check(Set(names) == Set(old + newThemes), "the themes of the test are the earlier ones and the new ones: \(names)")

func folder(_ name: String, with titles: [String]) -> ThemeStore {
    let url = work.appendingPathComponent(name, isDirectory: true)
    try! fm.createDirectory(at: url, withIntermediateDirectories: true)
    for title in titles {
        try! fm.copyItem(at: bundled.appendingPathComponent(title + ".plist"), to: url.appendingPathComponent(title + ".plist"))
    }
    return ThemeStore(directory: url)
}
func data(_ store: ThemeStore, _ title: String) -> Data? { try? Data(contentsOf: store.directory.appendingPathComponent(title + ".plist")) }
func bundledData(_ title: String) -> Data { try! Data(contentsOf: bundled.appendingPathComponent(title + ".plist")) }
/// The files of a folder with their contents and modification dates.
func files(_ store: ThemeStore) -> [String: String] {
    var result: [String: String] = [:]
    for name in (try? fm.contentsOfDirectory(atPath: store.directory.path)) ?? [] {
        let url = store.directory.appendingPathComponent(name)
        let date = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        result[name] = "\((try? Data(contentsOf: url))?.hashValue ?? 0) \(date)"
    }
    return result
}
func same(_ a: [String], _ b: [String]) -> Bool { Set(a.map(ThemeStore.nameKey)) == Set(b.map(ThemeStore.nameKey)) && a.count == b.count }
let mine = try! PropertyListSerialization.data(fromPropertyList: ["Title": "mine", "EditorText": [0, 0, 0, 1]], format: .xml, options: 0)

// A folder made with all of TeX2img's themes: every theme counts as copied, nothing is written, nothing is the user's.
var store = folder("new", with: names)
var before = files(store)
var lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)!
check(same(lists.delivered, names) && lists.usersOwn.isEmpty && files(store) == before, "a folder with all themes: \(lists)")

// A folder of an earlier version: changed and removed themes stay so; the new ones are copied as they are.
store = folder("earlier", with: old.filter { $0 != "Dracula" })
var lite = store.read(title: "LiteTheme")!
lite["EditorText"] = [0.1, 0.2, 0.3, 1]
try! store.write(lite, title: "LiteTheme")
let changed = data(store, "LiteTheme")
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)!
check(same(lists.delivered, names) && lists.usersOwn.isEmpty, "an earlier folder: \(lists)")
check(data(store, "Dracula") == nil, "an earlier folder: a removed theme is not brought back")
check(data(store, "LiteTheme") == changed, "an earlier folder: a changed theme is not replaced")
for title in newThemes { check(data(store, title) == bundledData(title), "an earlier folder: \(title) is copied as it is") }

// Themes of the user's own named as new ones (in another case, too) are kept, and their names are the user's. A theme
// with the colors of TeX2img's (imported from TeXShop, written again) is TeX2img's.
store = folder("own", with: old)
try! mine.write(to: store.directory.appendingPathComponent("added.plist"))
try! mine.write(to: store.directory.appendingPathComponent("Extra.plist"))
try! store.write(ThemeStore(directory: bundled).read(title: "Added (Dark)")!, title: "Added (Dark)")
check(data(store, "Added (Dark)") != bundledData("Added (Dark)"), "the imported Added (Dark) is another file")
let imported = data(store, "Added (Dark)")
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)!
check(same(lists.usersOwn, ["Added", "Extra"]) && !ThemeStore.names(lists.delivered, contain: "Added")
      && !ThemeStore.names(lists.delivered, contain: "Extra") && ThemeStore.names(lists.delivered, contain: "Added (Dark)"),
      "themes of the user's own: \(lists)")
check(data(store, "added") == mine && data(store, "Extra") == mine, "themes of the user's own are kept")
check(data(store, "Added (Dark)") == imported, "a theme with TeX2img's colors is kept as it is")
check(store.titles().count == names.count, "themes of the user's own: \(store.titles().count) themes for \(names.count)")

// A second run changes nothing.
before = files(store)
let again = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)!
check(again == lists && files(store) == before, "a second run changes something: \(again)")

// A copied theme the user removed stays removed; a name the user's theme left is TeX2img's again.
try! fm.removeItem(at: store.url(forTitle: "Added (Dark)")!)
try! fm.removeItem(at: store.url(forTitle: "Extra")!)
let third = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)!
check(data(store, "Added (Dark)") == nil, "a removed copy is not brought back")
check(data(store, "Extra") == bundledData("Extra"), "TeX2img's theme is copied when the user's theme of that name is gone")
check(same(third.usersOwn, ["Added"]) && ThemeStore.names(third.delivered, contain: "Extra"), "a name the user's theme left: \(third)")

// A folder that cannot be written, then can.
store = folder("locked", with: old)
try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.directory.path)
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)!
try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
check(!newThemes.contains { ThemeStore.names(lists.delivered, contain: $0) } && lists.usersOwn.isEmpty, "a folder that cannot be written: \(lists)")
lists = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)!
check(same(lists.delivered, names) && newThemes.allSatisfy { data(store, $0) != nil }, "the themes are copied once the folder can be written")

// A folder that is not there is not made.
store = ThemeStore(directory: work.appendingPathComponent("missing", isDirectory: true))
_ = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)!
_ = store.deliverBundledThemes(from: bundled)
check(!fm.fileExists(atPath: store.directory.path), "a missing folder is made")

// The record is kept in the folder itself: the names of the user's own are read from it, in any case, and it goes with
// the folder, keeping an edited copy of a new theme TeX2img's.
store = folder("record", with: old)
try! mine.write(to: store.directory.appendingPathComponent("Extra.plist"))
check(store.bundledRecord == nil && !store.isUsersOwn("Extra"), "a folder without a record has no names of the user's own")
let recorded = store.deliverBundledThemes(from: bundled)
check(store.bundledRecord == recorded && recorded.map { same($0.usersOwn, ["Extra"]) } == true, "the record is written: \(String(describing: store.bundledRecord))")
check(store.isUsersOwn("EXTRA") && !store.isUsersOwn("Added") && !store.isUsersOwn(""), "the names of the user's own are read from the record")
check(!store.titles().contains { $0.hasPrefix(".") } && store.titles().count == names.count, "the record is not a theme")
var edited = store.read(title: "Added")!
edited["EditorBackground"] = [0.2, 0.2, 0.2, 1]
try! store.write(edited, title: "Added")
let moved = work.appendingPathComponent("record-moved", isDirectory: true)
try! fm.copyItem(at: store.directory, to: moved)
let movedLists = ThemeStore(directory: moved).deliverBundledThemes(from: bundled)
check(movedLists.map { same($0.usersOwn, ["Extra"]) && ThemeStore.names($0.delivered, contain: "Added") } == true,
      "an edited copy of a new theme in a moved folder with its record: \(String(describing: movedLists))")

// At launch: the new themes are copied before the repair. A damaged theme of the user's own with a name of TeX2img's
// stays as it is and is not read from TeX2img's copy; a damaged copy of TeX2img's is put back.
store = folder("launch", with: old)
try! Data("garbage".utf8).write(to: store.directory.appendingPathComponent("Extra.plist"))
store.installBundledThemes(from: bundled)
check(data(store, "Extra") == Data("garbage".utf8) && store.isUsersOwn("Extra"), "a damaged theme of the user's own is kept at launch")
check(data(store, "Added") == bundledData("Added"), "the new themes are copied at launch")
let library = ThemeLibrary(store: store, bundledDirectory: bundled)
check(library.colors(title: "Extra") == nil, "a damaged theme of the user's own is not read from TeX2img's copy")
try! Data("garbage".utf8).write(to: store.directory.appendingPathComponent("Added.plist"))
check(library.colors(title: "Added").map { ThemePalette.sameColors($0, ThemeStore(directory: bundled).read(title: "Added")!) } == true,
      "a damaged copy of TeX2img's is read from its copy")
store.installBundledThemes(from: bundled)
check(data(store, "Added") == bundledData("Added") && data(store, "Extra") == Data("garbage".utf8), "the next launch repairs only TeX2img's")

// The color updates leave a theme of the user's own with a name of TeX2img's alone.
for (skip, kept) in [(["litetheme"], true), ([], false)] {
    store = folder("update-\(skip.count)", with: [])
    var earlier = ThemeStore(directory: bundled).read(title: "LiteTheme")!
    earlier["SyntaxComment"] = [1.0, 0.0, 0.0, 1]
    try! store.write(earlier, title: "LiteTheme")
    let record = try! PropertyListSerialization.data(fromPropertyList: ["Delivered": ["LiteTheme"], "UsersOwn": skip], format: .xml, options: 0)
    try! record.write(to: store.directory.appendingPathComponent(ThemeStore.bundledRecordName))
    let written = data(store, "LiteTheme")
    _ = store.updateBundledThemeColors(after: 1)
    check((data(store, "LiteTheme") == written) == kept, "the color update with \(skip) as the user's: kept \(!kept)")
}

// A theme made in Settings under the name of a theme of TeX2img's that was removed is the user's: the name joins the
// names of the user's own before the theme is made, until the theme is renamed or moved to the Trash in Settings. A theme
// removed elsewhere leaves the name the user's, so that TeX2img's is never put in its place (TeXShop f92df0031 to
// 562aa6f6b).
func record(_ store: ThemeStore) -> [String: [String]]? {
    (try? Data(contentsOf: store.bundledRecordURL)).flatMap { (try? PropertyListSerialization.propertyList(from: $0, format: nil)) as? [String: [String]] }
}
func writeRecord(_ store: ThemeStore, _ lists: [String: Any]) {
    try! PropertyListSerialization.data(fromPropertyList: lists, format: .xml, options: 0).write(to: store.bundledRecordURL)
}
let colorsOfMine: ThemeColors = ["EditorText": [0.1, 0.2, 0.3, 1]]
store = folder("settings", with: old.filter { $0 != "Dracula" })
_ = store.deliverBundledThemes(from: bundled)
check(record(store)?["UsersOwn"] == [], "settings: no names of the user's own at first")
let made = try! store.add(colorsOfMine, title: "dracula")
check(made == "dracula" && store.isUsersOwn("Dracula") && record(store)?["UsersOwn"] == ["dracula"], "a theme added under a removed name is the user's: \(String(describing: record(store)))")
_ = store.deliverBundledThemes(from: bundled)
check(store.existingTitle(for: "Dracula") == "dracula" && data(store, "dracula") != bundledData("Dracula") && store.isUsersOwn("DRACULA"),
      "a launch keeps the theme the user's")
// Removed elsewhere: the name stays the user's, and TeX2img's theme is not copied again.
try! fm.removeItem(at: store.url(forTitle: "dracula")!)
_ = store.deliverBundledThemes(from: bundled)
check(store.isUsersOwn("Dracula") && store.existingTitle(for: "Dracula") == nil, "a theme removed elsewhere leaves its name the user's")
// Imported and then renamed: the name is the user's until the rename is done; a change of case only keeps it.
let importFile = work.appendingPathComponent("Dracula.plist")
try! PropertyListSerialization.data(fromPropertyList: colorsOfMine, format: .xml, options: 0).write(to: importFile)
check(try! store.importFile(at: importFile) == "Dracula" && store.isUsersOwn("Dracula"), "an imported theme under a removed name is the user's")
try! store.rename("Dracula", to: "DRACULA")
check(store.isUsersOwn("Dracula") && data(store, "DRACULA") != nil, "a change of case keeps the name the user's: \(String(describing: record(store)))")
try! store.rename("DRACULA", to: "My Colors")
check(!store.isUsersOwn("Dracula") && record(store)?["UsersOwn"] == [], "a rename gives the old name up: \(String(describing: record(store)))")
try! store.rename("My Colors", to: "Dracula")
check(store.isUsersOwn("Dracula"), "a theme renamed to a removed name is the user's")
// The move to the Trash, as trash(_:keeps:) makes it, without putting a file into the Trash of the user.
let trashURL = store.url(forTitle: "Dracula")!
try! store.changeRecord(adding: nil, removing: "Dracula") { _ in try fm.removeItem(at: trashURL) }
check(!store.isUsersOwn("Dracula") && data(store, "Dracula") == nil, "a theme moved to the Trash gives its name up")
_ = store.deliverBundledThemes(from: bundled)
check(data(store, "Dracula") == nil, "TeX2img's theme is not copied again after the Trash")
// Another name, and a theme of TeX2img's that is there, are not recorded; the Lite and Dark themes stay TeX2img's.
_ = try! store.add(colorsOfMine, title: "Something Else")
check(record(store)?["UsersOwn"] == [], "a name TeX2img never had is not recorded")
try! fm.removeItem(at: store.url(forTitle: ThemeStore.defaultLightTitle)!)
_ = try! store.add(colorsOfMine, title: ThemeStore.defaultLightTitle)
check(record(store)?["UsersOwn"] == [] && !store.isUsersOwn(ThemeStore.defaultLightTitle), "the Lite theme stays TeX2img's")
// A theme of TeX2img's, as the record has it at that moment, is neither renamed nor moved to the Trash.
let isTeX2imgs = { (title: String) in ThemeStore.names(old, contain: title) && !store.isUsersOwn(title) }
check((try? store.rename("LiteTheme", to: "Other", keeps: isTeX2imgs)) == nil && data(store, "LiteTheme") != nil, "TeX2img's theme is not renamed")
check((try? store.changeRecord(adding: nil, removing: "LiteTheme", keeps: isTeX2imgs) { _ in try fm.removeItem(at: store.url(forTitle: "LiteTheme")!) }) == nil
      && data(store, "LiteTheme") != nil, "TeX2img's theme is not moved to the Trash")
// A move to the Trash that fails keeps the name the user's.
_ = try! store.add(colorsOfMine, title: "Dracula")
check((try? store.changeRecord(adding: nil, removing: "Dracula") { _ in throw CocoaError(.fileWriteNoPermission) }) == nil && store.isUsersOwn("Dracula"),
      "a move to the Trash that fails keeps the name the user's")
try! fm.removeItem(at: store.url(forTitle: "Dracula")!)
try! store.changeRecord(adding: nil, removing: "Dracula") { _ in }
// An action that fails puts the record back as it was.
let before6 = try? Data(contentsOf: store.bundledRecordURL)
check((try? store.rename("Gone", to: "Dracula")) == nil && (try? Data(contentsOf: store.bundledRecordURL)) == before6 && !store.isUsersOwn("Dracula"),
      "a rename that fails leaves the record as it was")
// A folder without a record: the record written has the themes copied before as copied.
store = folder("settings-norecord", with: old.filter { $0 != "Manteuffel" })
_ = try! store.add(colorsOfMine, title: "Manteuffel")
check(record(store).map { Set($0["Delivered"] ?? []) == Set(old) && $0["UsersOwn"] == ["Manteuffel"] } == true,
      "a folder without a record: \(String(describing: record(store)))")
try! fm.removeItem(at: store.bundledRecordURL)
try! fm.removeItem(at: store.url(forTitle: "Manteuffel")!)
check((try? store.rename("Ghost", to: "Manteuffel")) == nil && !fm.fileExists(atPath: store.bundledRecordURL.path),
      "a rename that fails in a folder without a record leaves none")

// A record that cannot be read, or is not as TeX2img writes it, is held: no name but the Lite and Dark themes is
// TeX2img's, nothing is copied or recorded, Settings makes no theme, and the color updates wait (TeXShop 45ebf20c7 to
// 74a24c625).
let goodRecord = try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": [String]()], format: .xml, options: 0)
var held: [(String, Data)] = [
    ("not a property list", Data("garbage".utf8)),
    ("binary", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": [String]()], format: .binary, options: 0)),
    ("another key", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": [String](), "Other": 1], format: .xml, options: 0)),
    ("no list of the user's own", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names], format: .xml, options: 0)),
    ("a name a file cannot have", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": ["a/b"]], format: .xml, options: 0)),
    ("a noncharacter", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": ["a" + String(Unicode.Scalar(0xFDD0)!)]], format: .xml, options: 0)),
    ("a name too long", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": names, "UsersOwn": [String(repeating: "あ", count: 250)]], format: .xml, options: 0)),
    ("not a list", try! PropertyListSerialization.data(fromPropertyList: ["Delivered": "LiteTheme", "UsersOwn": [String]()], format: .xml, options: 0)),
    ("followed by more", goodRecord + Data("<plist/>".utf8)),
]
let goodText = String(data: goodRecord, encoding: .utf8)!
held.append(("a key given twice", Data(goodText.replacingOccurrences(of: "<key>UsersOwn</key>", with: "<key>UsersOwn</key>\n\t<array/>\n\t<key >UsersOwn</key>").utf8)))
check(ThemeStore.understoodRecord(goodRecord) != nil, "a record as TeX2img writes it is understood")
check(ThemeStore.understoodRecord(try! PropertyListSerialization.data(fromPropertyList: ["UsersOwn": ["X"]], format: .xml, options: 0)) != nil,
      "a record without a Delivered list is understood")
for (label, bytes) in held {
    store = folder("held-\(label)", with: old.filter { $0 != "Dracula" })
    var lite = store.read(title: "LiteTheme")!
    lite["SyntaxComment"] = [1.0, 0.0, 0.0, 1]
    try! store.write(lite, title: "LiteTheme")
    try! bytes.write(to: store.bundledRecordURL)
    let files0 = files(store)
    check(store.bundledRecordIsUnreadable && store.isUsersOwn("LiteTheme") && store.isUsersOwn("Added")
          && !store.isUsersOwn(ThemeStore.defaultLightTitle) && !store.isUsersOwn(ThemeStore.defaultDarkTitle), "\(label): every name may be the user's")
    check(store.deliverBundledThemes(from: bundled) == nil && files(store) == files0, "\(label): nothing is copied or written")
    check(store.updateBundledThemeColors(after: 1) == 1 && files(store) == files0, "\(label): the color updates wait")
    check((try? store.add(colorsOfMine, title: "Dracula")) == nil && files(store) == files0, "\(label): Settings makes no theme")
}
// Nothing is counted as done while the record cannot be read, even with no theme to update in the folder; nor while the
// folder is not there.
store = folder("held-empty", with: [])
try! Data("garbage".utf8).write(to: store.bundledRecordURL)
check(store.updateBundledThemeColors(after: 1) == 1, "the color updates wait for a record that can be read")
check(ThemeStore(directory: work.appendingPathComponent("no-folder", isDirectory: true)).updateBundledThemeColors(after: 1) == 1,
      "the color updates wait for the folder")
// A record that is a link is held too, even when its target can be read, and is never written.
store = folder("held-link", with: old)
let target = work.appendingPathComponent("record-target.plist")
try! goodRecord.write(to: target)
try! fm.createSymbolicLink(at: store.bundledRecordURL, withDestinationURL: target)
check(store.bundledRecordIsUnreadable && store.deliverBundledThemes(from: bundled) == nil && (try? Data(contentsOf: target)) == goodRecord
      && data(store, "Added") == nil, "a record that is a link is held")
check((try? store.add(colorsOfMine, title: "Mine")) == nil
      && (try? fm.attributesOfItem(atPath: store.bundledRecordURL.path)[.type] as? FileAttributeType) == .typeSymbolicLink, "a link is not written over")
// A record without a Delivered list: a name not in it is not taken as unsorted. A name not in the Delivered list of a
// record is (a launch has not written it down yet).
store = folder("record-lists", with: old)
writeRecord(store, ["UsersOwn": ["Extra"]])
check(!store.bundledRecordIsUnreadable && store.isUsersOwn("extra") && !store.isUsersOwn("Added"), "a record without a Delivered list")
writeRecord(store, ["Delivered": old, "UsersOwn": [String]()])
check(store.isUsersOwn("Added") && !store.isUsersOwn("LiteTheme"), "a name a launch has not sorted is the user's")
// The Lite and Dark themes recorded as the user's are TeX2img's, and a launch writes them out.
writeRecord(store, ["Delivered": names, "UsersOwn": [ThemeStore.defaultDarkTitle, "Extra"]])
check(!store.isUsersOwn(ThemeStore.defaultDarkTitle), "the Dark theme stays TeX2img's")
_ = store.deliverBundledThemes(from: bundled)
check(record(store)?["UsersOwn"] == ["Extra"], "a launch writes the Dark theme out of the user's names: \(String(describing: record(store)))")

// Names are compared as the folder compares them, by Unicode case folding: the long s and s, ß and ss (TeXShop 5f24428f2).
check(ThemeStore.names(["Maſs"], contain: "MASS") && ThemeStore.names(["Straße"], contain: "STRASSE") && ThemeStore.names(["É"], contain: "e\u{301}"),
      "names compared by case folding")

// The names of the themes to copy are written into the record before they are copied; when that cannot be done, none
// is copied (TeXShop 505321cbe).
store = folder("before-copying", with: old)
var planned: BundledThemesRecord?
let copied = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil) { lists in
    planned = lists
    return newThemes.allSatisfy { data(store, $0) == nil }
}
check(planned.map { same($0.delivered + $0.delivering, names) && same($0.delivering, newThemes) } == true
      && copied.map { same($0.delivered, names) && $0.delivering.isEmpty } == true, "the names are planned before copying: \(String(describing: planned))")
// Each theme moves to the copied ones as soon as it is copied, and not before.
store = folder("after-copying", with: old)
var steps: [BundledThemesRecord] = []
_ = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil, beforeCopying: { _ in true }) { step in
    steps.append(step)
    for title in newThemes {
        let there = data(store, title) != nil
        check(ThemeStore.names(step.delivered, contain: title) == there && ThemeStore.names(step.delivering, contain: title) == !there,
              "step \(steps.count): \(title) is recorded as copied once it is there: \(step)")
    }
}
check(steps.count == newThemes.count && steps.last.map { same($0.delivered, names) && $0.delivering.isEmpty } == true,
      "each theme is recorded as copied once it is: \(steps.map(\.delivering))")
// A launch that stopped: a theme it was copying that is there is TeX2img's when it is the same (the copy it made), and
// the user's when it is not (put there meanwhile, as in the Finder); one that is not there is copied; one of the user's
// own made in Settings under such a name before it was copied is the user's.
store = folder("stopped", with: old)
let placed = try! PropertyListSerialization.data(fromPropertyList: ThemeStore(directory: bundled).read(title: "Added")!.merging(["SyntaxComment": [0.7, 0.1, 0.3, 1]]) { $1 },
                                                 format: .xml, options: 0)
try! placed.write(to: store.directory.appendingPathComponent("Added.plist"))
let changedCopy = data(store, "Added")
writeRecord(store, ["Delivered": old, "UsersOwn": [String](), "Delivering": newThemes])
check(store.isUsersOwn("Extra") && store.isUsersOwn("Added"), "a theme being copied is not taken as TeX2img's yet")
_ = try! store.add(colorsOfMine, title: "Added (Dark)")
check(store.isUsersOwn("Added (Dark)") && record(store).map { $0["UsersOwn"] == ["Added (Dark)"] && $0["Delivering"] == ["Added", "Extra"] } == true,
      "a theme made under a name being copied is the user's: \(String(describing: record(store)))")
let resumed = store.deliverBundledThemes(from: bundled)
check(resumed.map { same($0.delivered, old + ["Extra"]) && same($0.usersOwn, ["Added (Dark)", "Added"]) && $0.delivering.isEmpty } == true
      && record(store)?["Delivering"] == nil, "the next launch: \(String(describing: resumed))")
check(data(store, "Added") == changedCopy && data(store, "Extra") == bundledData("Extra") && data(store, "Added (Dark)") != bundledData("Added (Dark)"),
      "the theme put there is kept, the one not made is made, and the user's theme stays")
check(store.isUsersOwn("Added") && store.isUsersOwn("Added (Dark)") && !store.isUsersOwn("Extra"), "a theme put there with other colors is the user's")
// The copy that a stopped launch made, the same as TeX2img's, is TeX2img's.
store = folder("stopped-copied", with: old + ["Added"])
writeRecord(store, ["Delivered": old, "UsersOwn": [String](), "Delivering": ["Added", "Extra"]])
let resumedCopy = store.deliverBundledThemes(from: bundled)
check(resumedCopy.map { same($0.delivered, names) && $0.usersOwn.isEmpty && $0.delivering.isEmpty } == true && !store.isUsersOwn("Added"),
      "the copy a stopped launch made is TeX2img's: \(String(describing: resumedCopy))")
store = folder("cannot-record", with: old)
check(store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil, beforeCopying: { _ in false }) == nil
      && newThemes.allSatisfy { data(store, $0) == nil }, "nothing is copied when the record cannot be written")
// A record that is a folder cannot be written: the launch copies nothing.
store = folder("record-folder", with: old)
try! fm.createDirectory(at: store.bundledRecordURL, withIntermediateDirectories: false)
check(store.deliverBundledThemes(from: bundled) == nil && newThemes.allSatisfy { data(store, $0) == nil }, "a record that is a folder")
// A theme that cannot be looked at is not taken as gone (TeXShop 5b15c2e9a): a name of the user's own whose file is
// behind a folder that cannot be gone through stays the user's.
check(ThemeStore.pathIsMissing(work.appendingPathComponent("nothing-here.plist")), "a path where nothing is")
let closed = work.appendingPathComponent("closed", isDirectory: true)
try! fm.createDirectory(at: closed, withIntermediateDirectories: false)
try! fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed.path)
check(!ThemeStore.pathIsMissing(closed.appendingPathComponent("theme.plist")), "a file in a folder that cannot be gone through is not missing")
try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path)
let away = work.appendingPathComponent("away-link", isDirectory: true)
try! fm.createSymbolicLink(at: away, withDestinationURL: work.appendingPathComponent("not-there", isDirectory: true))
check(!ThemeStore.pathIsMissing(away.appendingPathComponent("theme.plist")), "a file behind a link whose target is away is not missing")

// A launch stopped while it copies TeX2img's themes: the next launch copies those that did not arrive, and a theme the
// user removed after it arrived is not brought back. Many made-up themes are added, so that the launch, run in a process
// of its own, is stopped midway; in a folder of an earlier version, and in a new folder.
do {
    let many = work.appendingPathComponent("bundled-many", isDirectory: true)
    try! fm.createDirectory(at: many, withIntermediateDirectories: true)
    for title in old { try! fm.copyItem(at: themes.appendingPathComponent(title + ".plist"), to: many.appendingPathComponent(title + ".plist")) }
    var liteColors = ThemeStore(directory: themes).read(title: "LiteTheme")!
    let manyNew = (1...600).map { String(format: "Many %03d", $0) }
    for (index, title) in manyNew.enumerated() {
        liteColors["Title"] = title
        liteColors["EditorText"] = [Double(index) / 600, 0, 0, 1]
        try! PropertyListSerialization.data(fromPropertyList: liteColors, format: .xml, options: 0).write(to: many.appendingPathComponent(title + ".plist"))
    }
    let oldBundled = work.appendingPathComponent("bundled-old", isDirectory: true)
    try! fm.createDirectory(at: oldBundled, withIntermediateDirectories: true)
    for title in old { try! fm.copyItem(at: themes.appendingPathComponent(title + ".plist"), to: oldBundled.appendingPathComponent(title + ".plist")) }
    let all = old + manyNew
    func present(_ store: ThemeStore) -> Set<String> {
        Set(((try? fm.contentsOfDirectory(atPath: store.directory.path)) ?? []).filter { $0.hasSuffix(".plist") && !$0.hasPrefix(".") }
            .map { ($0 as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping })
    }
    func launch(_ store: ThemeStore, from bundled: URL) -> Process {
        let process = Process()
        process.executableURL = Bundle.main.executableURL!
        process.arguments = ["--install", store.directory.path, bundled.path]
        try! process.run()
        return process
    }
    /// Launches and stops the launch while some of the themes are copied: true when it was stopped so.
    func interruptedLaunch(_ store: ThemeStore, from bundled: URL) -> Bool {
        let process = launch(store, from: bundled)
        var stopped = false
        while process.isRunning {
            let count = present(store).intersection(manyNew).count
            if count >= 5 && count < manyNew.count {
                kill(process.processIdentifier, SIGKILL)
                stopped = true
                break
            }
        }
        process.waitUntilExit()
        return stopped && present(store).intersection(manyNew).count < manyNew.count
    }
    for kind in ["earlier", "new"] {
        var interrupted = 0
        for attempt in 0..<8 where interrupted < 2 {
            let store = ThemeStore(directory: work.appendingPathComponent("interrupted-\(kind)-\(attempt)", isDirectory: true))
            if kind == "earlier" {
                try! fm.createDirectory(at: store.directory, withIntermediateDirectories: true)
                for title in old { try! fm.copyItem(at: oldBundled.appendingPathComponent(title + ".plist"), to: store.url(forTitle: title)!) }
                store.installBundledThemes(from: oldBundled)
                check(present(store) == Set(old), "\(kind): the folder of an earlier version: \(present(store).count)")
            }
            guard interruptedLaunch(store, from: many) else { continue }
            interrupted += 1
            // Nothing is recorded as copied that is not there, and what is there is recorded as copied but for the one
            // being copied when the launch stopped.
            let recorded = Set((store.bundledRecord?.delivered ?? []).filter { manyNew.contains($0) })
            let there = present(store).intersection(manyNew)
            check(recorded.isSubset(of: there), "\(kind): themes recorded as copied are there: \(recorded.subtracting(there).count) are not")
            check(there.subtracting(recorded).count <= 1, "\(kind): themes there are recorded as copied: \(there.subtracting(recorded).count) are not")
            // A theme that arrived, as the record has it, is removed by the user.
            let arrived = (store.bundledRecord?.delivered ?? []).filter { manyNew.contains($0) && present(store).contains($0) }
            let removed = arrived.first
            if let removed { try! fm.removeItem(at: store.url(forTitle: removed)!) }
            for _ in 0..<2 {
                let process = launch(store, from: many)
                process.waitUntilExit()
            }
            let missing = Set(all).subtracting(present(store)).subtracting(removed.map { [$0] } ?? [])
            check(missing.isEmpty, "\(kind): the themes a stopped launch did not copy arrive at the next launch: \(missing.count) missing, as \(missing.sorted().prefix(3))")
            if let removed { check(!present(store).contains(removed), "\(kind): a theme the user removed after it arrived is not brought back: \(removed)") }
            check(store.bundledRecord.map { Set($0.delivered) == Set(all) && $0.delivering.isEmpty } == true,
                  "\(kind): the record has every theme as copied: \(String(describing: store.bundledRecord?.delivering.count))")
            let hidden = ((try? fm.contentsOfDirectory(atPath: store.directory.path)) ?? []).filter { $0.hasPrefix(".") && $0 != ThemeStore.bundledRecordName }
            check(hidden.isEmpty, "\(kind): nothing half copied is left: \(hidden)")
        }
        check(interrupted > 0, "\(kind): a launch was stopped while it copied the themes")
    }
}

if failures == 0 { print("PASS: themes added to TeX2img reach earlier folders, and themes of the user's own with their names are kept") }
exit(failures == 0 ? 0 : 1)
