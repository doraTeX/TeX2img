import AppKit

// Themes added to TeX2img reach the theme folder of earlier users, and a theme of the user's own is never replaced
// (TeXShop 6.00's copy of new themes). ThemeStore.swift is compiled as it is. Run through
// tests/test_bundled_theme_delivery.py with the bundled themes' folder and a folder of its own to work in; TeX2img's themes
// and three made-up themes, standing for themes a new version adds, are put in a folder of the test. No window is shown,
// and no setting is read or written.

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
var lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)
check(same(lists.delivered, names) && lists.usersOwn.isEmpty && files(store) == before, "a folder with all themes: \(lists)")

// A folder of an earlier version: changed and removed themes stay so; the new ones are copied as they are.
store = folder("earlier", with: old.filter { $0 != "Dracula" })
var lite = store.read(title: "LiteTheme")!
lite["EditorText"] = [0.1, 0.2, 0.3, 1]
try! store.write(lite, title: "LiteTheme")
let changed = data(store, "LiteTheme")
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)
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
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)
check(same(lists.usersOwn, ["Added", "Extra"]) && !ThemeStore.names(lists.delivered, contain: "Added")
      && !ThemeStore.names(lists.delivered, contain: "Extra") && ThemeStore.names(lists.delivered, contain: "Added (Dark)"),
      "themes of the user's own: \(lists)")
check(data(store, "added") == mine && data(store, "Extra") == mine, "themes of the user's own are kept")
check(data(store, "Added (Dark)") == imported, "a theme with TeX2img's colors is kept as it is")
check(store.titles().count == names.count, "themes of the user's own: \(store.titles().count) themes for \(names.count)")

// A second run changes nothing.
before = files(store)
let again = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)
check(again == lists && files(store) == before, "a second run changes something: \(again)")

// A copied theme the user removed stays removed; a name the user's theme left is TeX2img's again.
try! fm.removeItem(at: store.url(forTitle: "Added (Dark)")!)
try! fm.removeItem(at: store.url(forTitle: "Extra")!)
let third = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)
check(data(store, "Added (Dark)") == nil, "a removed copy is not brought back")
check(data(store, "Extra") == bundledData("Extra"), "TeX2img's theme is copied when the user's theme of that name is gone")
check(same(third.usersOwn, ["Added"]) && ThemeStore.names(third.delivered, contain: "Extra"), "a name the user's theme left: \(third)")

// A folder that cannot be written, then can.
store = folder("locked", with: old)
try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.directory.path)
lists = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)
try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
check(!newThemes.contains { ThemeStore.names(lists.delivered, contain: $0) } && lists.usersOwn.isEmpty, "a folder that cannot be written: \(lists)")
lists = store.deliverBundledThemes(from: bundled, delivered: lists.delivered, usersOwn: lists.usersOwn)
check(same(lists.delivered, names) && newThemes.allSatisfy { data(store, $0) != nil }, "the themes are copied once the folder can be written")

// A folder that is not there is not made.
store = ThemeStore(directory: work.appendingPathComponent("missing", isDirectory: true))
_ = store.deliverBundledThemes(from: bundled, delivered: nil, usersOwn: nil)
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
    let record = try! PropertyListSerialization.data(fromPropertyList: ["Delivered": [String](), "UsersOwn": skip], format: .xml, options: 0)
    try! record.write(to: store.directory.appendingPathComponent(ThemeStore.bundledRecordName))
    let written = data(store, "LiteTheme")
    _ = store.updateBundledThemeColors(after: 1)
    check((data(store, "LiteTheme") == written) == kept, "the color update with \(skip) as the user's: kept \(!kept)")
}

if failures == 0 { print("PASS: themes added to TeX2img reach earlier folders, and themes of the user's own with their names are kept") }
exit(failures == 0 ? 0 : 1)
