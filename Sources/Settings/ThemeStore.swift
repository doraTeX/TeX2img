import AppKit

/// A color theme in TeXShop's format: a property list whose values are [red, green, blue, alpha] arrays.
typealias ThemeColors = [String: Any]

/// The theme colors TeX2img uses, with the TeXShop key that stores each of them.
enum ThemeRole: CaseIterable {
    case text, background, cursor, selection, flash
    case comment, command, marker
    case invisible, highlightedBrace, enclosedContent
    case consoleText, consoleBackground
    /// Fullwidth letters, digits and symbols and the minus sign, easily mistaken for ASCII (TeXShop 5.60).
    case fullwidthSymbol, fullwidthBackground

    /// Only the flashing background is drawn with its opacity; the other colors are drawn opaque,
    /// and their wells offer no opacity (TeXShop's useOpaqueColorWells).
    var usesOpacity: Bool { self == .flash || self == .fullwidthBackground }

    var key: String {
        switch self {
        case .text: return "EditorText"
        case .background: return "EditorBackground"
        case .cursor: return "EditorInsertionPoint"
        case .selection: return "EditorSelection"
        case .flash: return "EditorFlash"
        case .comment: return "SyntaxComment"
        case .command: return "SyntaxCommand"
        case .marker: return "SyntaxMarkerCurly"
        case .invisible: return "EditorInvisibleChar"
        case .highlightedBrace: return "EditorHighlightBraces"
        case .enclosedContent: return "EditorHighlightContent"
        case .consoleText: return "ConsoleText"
        case .consoleBackground: return "ConsoleBackground"
        case .fullwidthSymbol: return "EditorHighlightZenkakuSymbol"
        case .fullwidthBackground: return "EditorHighlightZenkakuSymbolBackground"
        }
    }
}

/// Reads and writes theme files in one directory, as TeXShop's TSThemeFileStore does.
struct ThemeStore {
    static let defaultLightTitle = "TeX2img Lite"
    static let defaultDarkTitle = "TeX2img Dark"
    static let bundledDirectoryName = "Themes"

    let directory: URL

    init(directory: URL) {
        self.directory = directory.standardizedFileURL
    }

    static var userDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("TeX2img", isDirectory: true).appendingPathComponent("Themes", isDirectory: true)
    }

    static var texShopDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/TeXShop/Themes", isDirectory: true)
    }

    static var bundledDirectory: URL? {
        Bundle.main.url(forResource: bundledDirectoryName, withExtension: nil)
    }

    /// The file for a theme title, or nil when the title could leave the directory.
    func url(forTitle title: String) -> URL? {
        guard !title.isEmpty, !title.hasPrefix("."),
              title.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:")) == nil,
              title.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let url = directory.appendingPathComponent(title).appendingPathExtension("plist")
        // An existing symbolic link must not redirect editing or copying outside the directory.
        if let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType,
           type == .typeSymbolicLink { return nil }
        guard url.deletingLastPathComponent().resolvingSymlinksInPath() == directory.resolvingSymlinksInPath() else { return nil }
        return url
    }

    /// The themes of the folder: its property list files (not folders or links), by composed name (the file system may
    /// give a name decomposed), in Finder's order.
    func titles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var titles: [String] = []
        for name in names where name.hasSuffix(".plist") && !name.hasPrefix(".") {
            let title = (name as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping
            if let url = url(forTitle: title), Self.isRegularFile(url), !titles.contains(title) { titles.append(title) }
        }
        return titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    /// Colors that can be exported and imported as a theme: a dictionary with at least one color (TeXShop 6.00).
    static func isTheme(_ colors: ThemeColors) -> Bool {
        colors.keys.contains { $0 != "Title" && ThemePalette.components(colors, key: $0) != nil }
    }

    /// Whether Settings shows a sample of a theme, as TeXShop 6.00 does (its acceptsColors with TSLibraryThemeCheck),
    /// against `reference`, the colors of LiteTheme. A key that the reference has as a color, a color TeX2img draws, or
    /// any other array is a color: an array of three numbers or more (TeX2img reads three as an opaque color, and the
    /// first four of more). A color TeX2img draws must be finite in the four it reads; others are only numbers, as in
    /// TeXShop. The old SyntaxMarker is drawn only in a theme without SyntaxMarkerCurly, which inherits it; the cursor
    /// and the selection of a theme are not drawn while it uses the system's (ThemeSystemColor.uses). Another key the reference has must hold a value of its kind (the title a string). The
    /// switches of the cursor and the selection may hold anything. The theme must have a color the reference has, or
    /// nothing but a title and the switches. A file of other settings put in a theme's place shows none.
    static func showsSample(_ colors: ThemeColors, reference: ThemeColors?) -> Bool {
        var drawnKeys = Set(ThemeRole.allCases.filter { !ThemeSystemColor.uses($0, in: colors) }.map(\.key))
        if colors[ThemeRole.marker.key] == nil { drawnKeys.insert("SyntaxMarker") }
        var colorKeys = Set(ThemeRole.allCases.map(\.key) + ["SyntaxMarker"])
        for (key, value) in reference ?? [:] where value is [Any] { colorKeys.insert(key) }
        let switches = Set(ThemeSystemColor.roles.compactMap(ThemeSystemColor.key))
        func kind(_ value: Any) -> Int {
            switch value {
            case is String: return 0
            case is NSNumber: return 1
            case is [Any]: return 2
            case is [String: Any]: return 3
            case is Data: return 4
            case is Date: return 5
            default: return 6
            }
        }
        var entries = false, hasColor = false
        for (key, value) in colors where !switches.contains(key) {
            let expected = reference?[key]
            if colorKeys.contains(key) || (expected == nil && value is [Any]) {
                guard let array = value as? [Any], array.count >= 3, array.allSatisfy({ $0 is NSNumber }),
                      !drawnKeys.contains(key) || array.prefix(4).allSatisfy({ ($0 as? NSNumber)?.doubleValue.isFinite == true })
                else { return false }
            } else if let expected, kind(value) != kind(expected) {
                return false
            }
            guard key != "Title" else { continue }
            entries = true
            if value is [Any], colorKeys.contains(key) { hasColor = true }
        }
        return hasColor || !entries
    }

    /// Whether the folder has the file of a theme of that very name, as the list reads the folder (a name with
    /// ".plist", composed), and it is a file of its own: a theme renamed elsewhere, in case only too, or given another
    /// extension has not. Only that file is looked at.
    func hasFile(exactlyNamed title: String) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        guard names.contains(where: { $0.hasSuffix(".plist") && !$0.hasPrefix(".")
                  && ($0 as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping == title }),
              let url = url(forTitle: title) else { return false }
        return Self.isRegularFile(url)
    }

    /// An error about a theme, named by its title (the list tells the user which).
    static func error(_ code: CocoaError.Code, title: String) -> CocoaError {
        CocoaError(code, userInfo: [NSFilePathErrorKey: title])
    }

    // MARK: The list of themes (TeXShop 6.00's TSThemeFileStore)

    /// Profiles whose theme for Light or Dark Mode (lightTheme, darkTheme) is a renamed theme, with the new name; nil when
    /// none names it.
    static func profiles(_ profiles: [[String: Any]], renamingTheme old: String, to new: String) -> [[String: Any]]? {
        var result = profiles, changed = false
        for index in result.indices {
            for key in ["lightTheme", "darkTheme"] where result[index][key] as? String == old {
                result[index][key] = new
                changed = true
            }
        }
        return changed ? result : nil
    }

    /// Every name in the folder that a theme could have, in any case of its extension and whatever the item is: a new
    /// theme never takes one of them.
    private func takenTitles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { ($0 as NSString).pathExtension.caseInsensitiveCompare("plist") == .orderedSame }
            .map { ($0 as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping }
    }

    private func hasTitle(_ title: String, except: String? = nil) -> Bool {
        takenTitles().contains { $0 != except && $0.caseInsensitiveCompare(title) == .orderedSame }
    }

    /// The title, or the title with the first number from 2 that no theme has.
    func availableTitle(for title: String) -> String {
        guard hasTitle(title) else { return title }
        var number = 2
        while hasTitle("\(title) \(number)") { number += 1 }
        return "\(title) \(number)"
    }

    /// Adds a theme under the title, or the title with a number when it is taken, and returns the title given. The file is
    /// created only where none is: another TeX2img may take the free name meanwhile, and the next one is tried.
    @discardableResult
    func add(_ colors: ThemeColors, title proposed: String) throws -> String {
        let title = proposed.precomposedStringWithCanonicalMapping
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for _ in 0..<100 {
            let candidate = availableTitle(for: title)
            guard let url = url(forTitle: candidate) else { throw Self.error(.fileWriteInvalidFileName, title: candidate) }
            var copy = colors
            copy["Title"] = candidate
            let data = try PropertyListSerialization.data(fromPropertyList: copy, format: .xml, options: 0)
            do {
                // The name joins the names of the user's own first when it is one of TeX2img's themes (changeRecord).
                try changeRecord(adding: candidate, removing: nil) { coordinator in
                    var coordinationError: NSError?, writeError: Error?, written = false
                    coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
                        do { try data.write(to: url, options: .withoutOverwriting); written = true } catch { writeError = error }
                    }
                    if !written { throw writeError ?? coordinationError ?? CocoaError(.fileWriteUnknown) }
                }
                return candidate
            } catch {
                let failure = error as NSError
                let exists = (failure.domain == NSCocoaErrorDomain && failure.code == CocoaError.fileWriteFileExists.rawValue)
                    || (failure.domain == NSPOSIXErrorDomain && failure.code == Int(EEXIST))
                if !exists { throw error }
            }
        }
        throw Self.error(.fileWriteFileExists, title: title)
    }

    /// Renames a theme: the file is read, moved and given its new title inside it in one coordinated write, so that a color
    /// saved meanwhile waits for it. The new name joins the names of the user's own when it is one of TeX2img's themes,
    /// and the old name leaves them once the theme is renamed (changeRecord); a theme that `keeps` says is TeX2img's is
    /// not renamed.
    func rename(_ title: String, to proposed: String, keeps: ((String) -> Bool)? = nil) throws {
        let newTitle = proposed.precomposedStringWithCanonicalMapping
        guard title != newTitle else { return }
        guard let from = url(forTitle: title), let to = url(forTitle: newTitle) else { throw Self.error(.fileWriteInvalidFileName, title: newTitle) }
        if hasTitle(newTitle, except: title) { throw Self.error(.fileWriteFileExists, title: newTitle) }
        try changeRecord(adding: newTitle, removing: title, keeps: keeps) { coordinator in
            try move(title, to: newTitle, from: from, to: to, coordinator: coordinator)
        }
    }

    private func move(_ title: String, to newTitle: String, from: URL, to: URL, coordinator: NSFileCoordinator) throws {
        var coordinationError: NSError?, renameError: Error?, renamed = false
        coordinator.coordinate(writingItemAt: from, options: .forMoving, writingItemAt: to, options: .forReplacing,
                               error: &coordinationError) { oldURL, newURL in
            if hasTitle(newTitle, except: title) { renameError = Self.error(.fileWriteFileExists, title: newTitle); return }
            guard Self.isRegularFile(oldURL), var colors = read(title: title) else {
                renameError = Self.error(.fileReadCorruptFile, title: title)
                return
            }
            colors["Title"] = newTitle
            do {
                let data = try PropertyListSerialization.data(fromPropertyList: colors, format: .xml, options: 0)
                try FileManager.default.moveItem(at: oldURL, to: newURL)
                do {
                    try data.write(to: newURL, options: .atomic)
                } catch {
                    try? FileManager.default.moveItem(at: newURL, to: oldURL)
                    throw error
                }
                renamed = true
            } catch {
                renameError = error
            }
        }
        if !renamed { throw renameError ?? coordinationError ?? CocoaError(.fileWriteUnknown) }
    }

    /// Moves a theme's file to the Trash; never a folder that has a theme's name. The name leaves the names of the user's
    /// own once the theme is in the Trash (changeRecord); a theme that `keeps` says is TeX2img's is not moved.
    func trash(_ title: String, keeps: ((String) -> Bool)? = nil) throws {
        guard let url = url(forTitle: title), Self.isRegularFile(url) else { throw Self.error(.fileNoSuchFile, title: title) }
        try changeRecord(adding: nil, removing: title, keeps: keeps) { _ in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    /// Writes a theme's file where it is to go, when it can be imported again. Nothing is made where it was to go
    /// otherwise.
    func export(_ title: String, to destination: URL) throws {
        guard let url = url(forTitle: title) else { throw Self.error(.fileNoSuchFile, title: title) }
        let data = try Data(contentsOf: url)
        guard let colors = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? ThemeColors, Self.isTheme(colors) else {
            throw Self.error(.fileReadCorruptFile, title: title)
        }
        try data.write(to: destination, options: .atomic)
    }

    /// Adds the theme of a file under its name (with a number when the name is taken), and returns the title given.
    func importFile(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let colors = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? ThemeColors, Self.isTheme(colors) else {
            throw Self.error(.fileReadCorruptFile, title: url.lastPathComponent)
        }
        return try add(colors, title: url.deletingPathExtension().lastPathComponent)
    }

    func read(title: String) -> ThemeColors? {
        guard let url = url(forTitle: title), let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? ThemeColors
    }

    /// Writes a theme. With `existing`, only over the theme's own file: a theme renamed or deleted elsewhere is not made
    /// again under its old name.
    func write(_ colors: ThemeColors, title: String, existing: Bool = false) throws {
        guard let url = url(forTitle: title) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var copy = colors
        copy["Title"] = title
        let data = try PropertyListSerialization.data(fromPropertyList: copy, format: .xml, options: 0)
        // Coordinated with the update of the bundled theme colors at the launch of another TeX2img.
        var coordinationError: NSError?
        var writeError: Error?
        var written = false
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
            if existing && !Self.isRegularFile(url) {
                writeError = Self.error(.fileNoSuchFile, title: title)
                return
            }
            do {
                try data.write(to: url, options: .atomic)
                written = true
            } catch {
                writeError = error
            }
        }
        if !written { throw writeError ?? coordinationError ?? CocoaError(.fileWriteUnknown) }
    }

    func contains(title: String) -> Bool {
        guard let url = url(forTitle: title) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Copies the bundled themes into a new directory, and restores TeX2img's two default themes when they are missing.
    /// A copy of a bundled theme that is damaged is moved to the backups and put back from the bundled one, without a
    /// message (TeXShop's repair of ~/Library/TeXShop). This is done at launch only: while TeX2img runs, a damaged theme
    /// is read from the bundled copy (ThemeLibrary), since another application may still be saving the file.
    /// Themes added to TeX2img after the directory was made are copied into it then (deliverBundledThemes), before the
    /// repair, so that a damaged theme of the user's own with the name of one of TeX2img's stays the user's. A new
    /// directory is made with a record that has no theme copied yet, and all the themes are copied into it the same way:
    /// a launch that stops midway leaves the rest to the next.
    func installBundledThemes(from bundled: URL?) {
        guard let bundled else { return }
        let fileManager = FileManager.default
        let isNew = !fileManager.fileExists(atPath: directory.path)
        if isNew { makeDirectoryWithRecord() }
        let names = ((try? fileManager.contentsOfDirectory(atPath: bundled.path)) ?? []).filter { $0.hasSuffix(".plist") && !$0.hasPrefix(".") }
        deliverBundledThemes(from: bundled)
        for name in names {
            let title = (name as NSString).deletingPathExtension
            guard let destination = url(forTitle: title) else { continue }
            if !isNew && isDamaged(title: title) && !isUsersOwn(title) {
                repair(title: title, at: destination, from: bundled.appendingPathComponent(name))
            } else if (title == Self.defaultLightTitle || title == Self.defaultDarkTitle) && !fileManager.fileExists(atPath: destination.path) {
                try? fileManager.copyItem(at: bundled.appendingPathComponent(name), to: destination)
            }
        }
    }

    /// Makes the directory with a record of no theme copied, so that it is never there without one (a folder without a
    /// record is one of an earlier version, which has had the themes of earlier versions): made under a hidden name
    /// beside it, it then takes its name unless another TeX2img made it meanwhile. Where it cannot be made so, it is made
    /// in place and given the record at once, unless it has one.
    private func makeDirectoryWithRecord() {
        let fileManager = FileManager.default
        let parent = directory.deletingLastPathComponent()
        try? fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        guard let record = try? PropertyListSerialization.data(fromPropertyList: [Self.deliveredKey: [String](), Self.usersOwnKey: [String]()],
                                                                format: .xml, options: 0) else { return }
        let made = parent.appendingPathComponent(".\(directory.lastPathComponent)-\(UUID().uuidString)", isDirectory: true)
        if (try? fileManager.createDirectory(at: made, withIntermediateDirectories: false)) != nil {
            if (try? record.write(to: made.appendingPathComponent(Self.bundledRecordName))) != nil,
               renamex_np(made.path, directory.path, UInt32(RENAME_EXCL)) == 0 { return }
            try? fileManager.removeItem(at: made)
        }
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? record.write(to: bundledRecordURL, options: .withoutOverwriting)
    }

    /// Puts back a theme that comes with TeX2img when nothing of its name is in the folder, from TeX2img's copy; never a
    /// name that stands for a theme of the user's own. True when it was put back.
    /// The name is compared as the names of the record are (in any case, nameKey), and the theme is put back under
    /// TeX2img's name.
    func restoreMissingBundledTheme(_ title: String, from bundled: URL?) -> Bool {
        guard let bundled, !title.isEmpty, !isUsersOwn(title), existingTitle(for: title) == nil,
              let name = Self.bundledTitle(for: title, in: bundled), let destination = url(forTitle: name) else { return false }
        return (try? FileManager.default.copyItem(at: bundled.appendingPathComponent(name).appendingPathExtension("plist"), to: destination)) != nil
    }

    /// The name of the theme of TeX2img that a name stands for, in any case and Unicode form, or nil.
    static func bundledTitle(for title: String, in bundled: URL?) -> String? {
        guard let bundled, !title.isEmpty else { return nil }
        let key = nameKey(title)
        return ThemeStore(directory: bundled).titles().first { nameKey($0) == key }
    }

    /// Puts back a damaged copy. The bundled theme is first copied beside it under a hidden name; then the damaged
    /// file goes to the backups, and the copy takes its place. If a step fails, the damaged file stays (or is put
    /// back), so that the next launch tries again: a theme the user deleted is not brought back, and one that a
    /// repair left half done is not lost.
    private func repair(title: String, at destination: URL, from source: URL) {
        let fileManager = FileManager.default
        let fresh = directory.appendingPathComponent(".\(title).repair-\(UUID().uuidString).plist")
        guard (try? fileManager.copyItem(at: source, to: fresh)) != nil else { return }
        guard let backup = moveToBackups(title: title) else {
            try? fileManager.removeItem(at: fresh)
            return
        }
        if (try? fileManager.moveItem(at: fresh, to: destination)) == nil {
            try? fileManager.removeItem(at: fresh)
            try? fileManager.moveItem(at: backup, to: destination)
        }
    }

    /// Where damaged theme files are kept: ~/Library/Application Support/TeX2img/Backups/Themes.
    var backupDirectory: URL {
        directory.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
            .appendingPathComponent("Themes", isDirectory: true)
    }

    /// Whether the file of a theme is there but holds no colors: a folder, unreadable, or not a property list of a
    /// dictionary. A symbolic link and a name that could leave the folder are not checked (they are not used).
    func isDamaged(title: String) -> Bool {
        guard let url = url(forTitle: title) else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return false }
        return isDirectory.boolValue || read(title: title) == nil
    }

    /// Moves the file of a theme to the backups, under a name that no earlier backup has, and returns where it went.
    func moveToBackups(title: String) -> URL? {
        guard let url = url(forTitle: title) else { return nil }
        let fileManager = FileManager.default
        guard (try? fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)) != nil else { return nil }
        var backup = backupDirectory.appendingPathComponent(title).appendingPathExtension("plist")
        var number = 2
        while fileManager.fileExists(atPath: backup.path) || (try? backup.checkResourceIsReachable()) == true {
            backup = backupDirectory.appendingPathComponent("\(title) \(number)").appendingPathExtension("plist")
            number += 1
        }
        return (try? fileManager.moveItem(at: url, to: backup)) != nil ? backup : nil
    }
}

/// What a theme folder has had of TeX2img's themes (TeXShop 6.00's record of copied themes): the names copied, or there
/// already as TeX2img's, and the names of TeX2img's themes that stand for a theme of the user's own; and the names of
/// TeX2img's themes that a launch is copying, which move to the copied ones each as soon as it is copied.
struct BundledThemesRecord: Equatable {
    var delivered: [String]
    var usersOwn: [String]
    var delivering: [String] = []
}

/// The record of a folder as it is read (TeXShop's TSBundledThemesRecordIsUnreadable and TSBundledThemesRecord).
enum BundledThemesRecordReading: Equatable {
    /// There is certainly no record.
    case missing
    /// There is one that cannot be read, nor even looked at, or is a link, or is not as TeX2img writes it: whose the
    /// names are is not known, and it is never written over.
    case unreadable
    /// The lists. A record without a Delivered list (not written by TeX2img) has nil.
    case lists(delivered: [String]?, usersOwn: [String], delivering: [String])
}

extension ThemeStore {
    /// The record is kept in the folder itself, so that it goes with the folder when it is moved to another Mac.
    static let bundledRecordName = ".BundledThemes.plist"
    static let deliveredKey = "Delivered", usersOwnKey = "UsersOwn", deliveringKey = "Delivering"

    /// The themes that TeX2img copied into the folder when it was made, before themes were added. Where the folder has no
    /// record yet, these count as copied, whether the folder still has them or not: one that is gone was removed.
    static let themesBeforeDelivery = ["DarkTheme", "Dracula", "GLG-Lite", "LiteTheme", "Manteuffel", "PreTeXt-Dark",
                                       "SolarizedDark", "SolarizedLite", "TeX2img Dark", "TeX2img Lite", "TransparentTheme"]

    /// The themes that stay TeX2img's whatever the record says: TeX2img makes them again whenever they are missing.
    static func isReservedName(_ name: String) -> Bool { names([defaultLightTitle, defaultDarkTitle], contain: name) }

    /// Theme names are compared as the theme folder compares them (APFS): by Unicode case folding of the decomposed name,
    /// so that the long s and s, or ß and ss, are one name (TeXShop 6.00).
    static func nameKey(_ name: String) -> String {
        name.decomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    }

    static func names(_ names: [String], contain name: String) -> Bool {
        let key = nameKey(name)
        return names.contains { nameKey($0) == key }
    }

    private static func uniqueNames(_ names: [String]) -> [String] {
        var result: [String] = []
        for name in names where !name.isEmpty && !Self.names(result, contain: name) { result.append(name.precomposedStringWithCanonicalMapping) }
        return result
    }

    private static func removing(_ name: String, from names: [String]) -> [String] {
        let key = nameKey(name)
        return names.filter { nameKey($0) != key }
    }

    /// The noncharacters of Unicode (U+FDD0 to U+FDEF, and the last two of each plane), which APFS does not take in a name.
    private static let noncharacters: CharacterSet = {
        var set = CharacterSet(charactersIn: Unicode.Scalar(0xFDD0)!...Unicode.Scalar(0xFDEF)!)
        for plane in 0...0x10 {
            set.insert(charactersIn: Unicode.Scalar(plane * 0x10000 + 0xFFFE)!...Unicode.Scalar(plane * 0x10000 + 0xFFFF)!)
        }
        return set
    }()

    /// Whether a name can be the name of a theme's file, as Settings handles it (url(forTitle:)): also without a
    /// noncharacter, and not too long for a file's name with the extension (counted as APFS counts it, in UTF-16 units
    /// of the composed form). The record holds only such names, and no theme of TeX2img's is copied under another.
    static func isThemeFileName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("."), name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:")) == nil,
              name.rangeOfCharacter(from: .controlCharacters) == nil, name.rangeOfCharacter(from: noncharacters) == nil else { return false }
        return (name + ".plist").precomposedStringWithCanonicalMapping.utf16.count <= Int(NAME_MAX)
    }

    var bundledRecordURL: URL { directory.appendingPathComponent(Self.bundledRecordName) }

    /// Whether an error of reading a file says that it is not there. A folder on the way that is not one (ENOTDIR) is not:
    /// the folder is not what it should be.
    static func errorIsMissingFile(_ error: Error?) -> Bool {
        var missing = false
        var current = error.map { $0 as NSError }
        while let checked = current {
            if checked.domain == NSPOSIXErrorDomain && checked.code == Int(ENOTDIR) { return false }
            if checked.domain == NSCocoaErrorDomain
                && (checked.code == CocoaError.fileReadNoSuchFile.rawValue || checked.code == CocoaError.fileNoSuchFile.rawValue) { missing = true }
            if checked.domain == NSPOSIXErrorDomain && checked.code == Int(ENOENT) { missing = true }
            current = checked.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return missing
    }

    /// Whether a file looked up in a folder and not found is not there: not when the folder is a link whose target is
    /// away now, or is reached through one. A folder whose attributes cannot be read is there (the lookup got through
    /// it), and so is one taken away from a folder that is there (its files are gone with it).
    private static func folderIsReached(_ folder: String) -> Bool {
        var current = folder
        while !current.isEmpty {
            var info = stat()
            if stat(current, &info) == 0 { return (info.st_mode & S_IFMT) == S_IFDIR }
            if errno == EACCES { return true }
            if errno != ENOENT { return false }
            // Not found: a link whose target is away, or nothing there (then the folder it was in tells).
            if lstat(current, &info) == 0 || errno != ENOENT { return false }
            let up = (current as NSString).deletingLastPathComponent
            if up == current { return false }
            current = up
        }
        return false
    }

    /// Whether there is certainly nothing at a path (TeXShop's TSLibraryPathIsMissing): a file that cannot be looked at
    /// now, or that a link to a folder that is away hides, is not taken as gone.
    static func pathIsMissing(_ url: URL) -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return false
        } catch {
            return errorIsMissingFile(error) && folderIsReached(url.deletingLastPathComponent().path)
        }
    }

    private static func namesAreList(_ value: Any?) -> Bool {
        guard let items = value as? [Any] else { return false }
        return items.allSatisfy { ($0 as? String).map(isThemeFileName) == true }
    }

    /// The number of keys in a record's XML: each <key> element, also one whose start tag has white space before its end
    /// (in a name, '<' is written as an entity).
    private static func recordKeyCount(_ data: Data) -> Int {
        let bytes = [UInt8](data), mark = Array("<key".utf8)
        var count = 0, index = 0
        while index + mark.count <= bytes.count {
            if Array(bytes[index..<(index + mark.count)]) == mark {
                let next = index + mark.count
                let after: UInt8 = next < bytes.count ? bytes[next] : 0
                if [UInt8(ascii: ">"), UInt8(ascii: "/"), UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"), UInt8(ascii: "\n")].contains(after) {
                    count += 1
                }
                index = next
            } else {
                index += 1
            }
        }
        return count
    }

    /// The record in the bytes of its file, when it is one TeX2img writes: in XML, one whole document, with each key once,
    /// no other key than the lists, a list of the user's own names of themes' files, and a Delivered list of them if
    /// it has one (TeXShop 6.00), and a Delivering one while a launch copies themes. Anything else says nothing sure about
    /// whose the names are.
    static func understoodRecord(_ data: Data) -> [String: Any]? {
        guard let record = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              record.keys.allSatisfy({ $0 == deliveredKey || $0 == usersOwnKey || $0 == deliveringKey }),
              namesAreList(record[usersOwnKey]), record[deliveredKey] == nil || namesAreList(record[deliveredKey]),
              record[deliveringKey] == nil || namesAreList(record[deliveringKey]),
              // Foundation reads a property list that is followed by more, and one in another format.
              XMLParser(data: data).parse(),
              // One with a key given twice is read with the key once.
              recordKeyCount(data) == record.count else { return nil }
        return record
    }

    /// The record of the folder as it is now. One that is a link is taken as one that cannot be read, even when its target
    /// can: TeX2img does not keep it (writing it would put a file in place of the link). One that cannot be read is told
    /// from a missing one by the error of reading it: one whose attributes cannot be read either is not missing, nor is a
    /// link to a record that is not there now.
    func readBundledRecord() -> BundledThemesRecordReading {
        let url = bundledRecordURL
        if (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink { return .unreadable }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return Self.errorIsMissingFile(error) && Self.pathIsMissing(url) ? .missing : .unreadable
        }
        guard let record = Self.understoodRecord(data) else { return .unreadable }
        // The Lite and Dark themes are TeX2img's, whatever the record says.
        let own = (record[Self.usersOwnKey] as? [String] ?? []).filter { !Self.isReservedName($0) }
        return .lists(delivered: record[Self.deliveredKey] as? [String], usersOwn: own, delivering: record[Self.deliveringKey] as? [String] ?? [])
    }

    /// Whether the record is there but cannot be read (readBundledRecord): no name but the Lite and Dark themes is
    /// TeX2img's then; nothing is copied or recorded, and the color updates wait.
    var bundledRecordIsUnreadable: Bool { readBundledRecord() == .unreadable }

    /// The lists of the record as a launch reads them (a record without a Delivered list has the themes copied before
    /// there was a record), or nil when there is none or it cannot be read.
    var bundledRecord: BundledThemesRecord? {
        guard case let .lists(delivered, own, delivering) = readBundledRecord() else { return nil }
        return BundledThemesRecord(delivered: delivered ?? Self.themesBeforeDelivery, usersOwn: own, delivering: delivering)
    }

    /// Whether the name of one of TeX2img's themes stands for a theme of the user's own in this folder: such a theme is
    /// not taken for TeX2img's (it is not repaired, updated, restored or read from TeX2img's copy, and can be renamed).
    /// While the record cannot be read, every name but those of the Lite and Dark themes may be the user's. A name that a
    /// launch has not sorted yet (one not in the Delivered list either, as when the record could not be written then) may
    /// be the user's too: it is not taken as TeX2img's until a launch has written it down (TeXShop 6.00); so is one that a
    /// launch is copying, until it is copied.
    func isUsersOwn(_ title: String) -> Bool {
        guard !title.isEmpty, !Self.isReservedName(title) else { return false }
        switch readBundledRecord() {
        case .missing: return false
        case .unreadable: return true
        case let .lists(delivered, own, _): return Self.names(own, contain: title) || (delivered.map { !Self.names($0, contain: title) } ?? false)
        }
    }

    /// The title of the item of the folder whose name is the title in any case and Unicode form, whatever the item is.
    func existingTitle(for title: String) -> String? {
        let key = Self.nameKey(title)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.first { ($0 as NSString).pathExtension.caseInsensitiveCompare("plist") == .orderedSame
            && Self.nameKey(($0 as NSString).deletingPathExtension) == key }.map { ($0 as NSString).deletingPathExtension }
    }

    /// Copies the bundled themes that the folder has not had yet, never replacing a file, and returns the lists as they
    /// are now. Lists that are nil are those of a folder without a record, where the themes of earlier versions were
    /// copied when it was made. A theme of the user's own with the name of a new one (in any case) is kept, and the name
    /// then stands for it while it is there, or may be (it cannot be looked at now); a theme the user removed is not
    /// brought back. A theme there already counts as TeX2img's when it has the same colors (a copy imported from TeXShop,
    /// too), and so do the Lite and Dark themes. A name that a theme's file cannot have is not copied (nor put into the
    /// record, which would then not be read). Before anything is copied, `beforeCopying` is given the lists with the names
    /// of the themes to copy among those being copied (`delivering`), which it writes into the record; when it cannot,
    /// nothing is copied and nil is returned, as for a folder whose themes cannot be listed (nothing is decided then).
    /// Each theme is copied whole, and `afterCopying` is then given the lists with its name moved to the copied ones; a
    /// theme that could not be copied is taken out of the lists again (TeXShop 505321cbe, 5b15c2e9a). So a theme that a
    /// launch stopped before copying is still being copied for the next launch, which copies it where there is certainly
    /// no file of its name; a theme of that name that is there is looked at as one never looked at: TeX2img's when it is
    /// the same (the copy that launch made), else the user's (put there meanwhile; one made in Settings is recorded so,
    /// changeRecord). One that arrived and was then removed is a copied one, and is not brought back.
    func deliverBundledThemes(from bundled: URL, delivered: [String]?, usersOwn: [String]?, delivering: [String] = [],
                              beforeCopying: ((BundledThemesRecord) -> Bool)? = nil,
                              afterCopying: ((BundledThemesRecord) -> Void)? = nil) -> BundledThemesRecord? {
        var sent = Self.uniqueNames(delivered ?? Self.themesBeforeDelivery)
        var own = Self.uniqueNames(usersOwn ?? [])
        // The names a launch before was copying, and those of them that cannot be looked at now (copied later).
        let started = Self.uniqueNames(delivering).filter { !Self.names(sent, contain: $0) && !Self.names(own, contain: $0) }
        var waiting: [String] = []
        var isDirectory: ObjCBool = false
        let folder = FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) && isDirectory.boolValue
        if folder && (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) == nil { return nil }
        let items = folder ? ((try? FileManager.default.contentsOfDirectory(atPath: bundled.path)) ?? []).sorted() : []
        var copying: [(name: String, data: Data, target: URL)] = []
        for item in items where item.hasSuffix(".plist") && !item.hasPrefix(".") {
            let name = (item as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping
            guard Self.isThemeFileName(name), !Self.names(sent, contain: name),
                  let data = try? Data(contentsOf: bundled.appendingPathComponent(item)) else { continue }
            let existing = existingTitle(for: name)
            let target = directory.appendingPathComponent(name).appendingPathExtension("plist")
            if Self.names(own, contain: name) {
                // The user's theme keeps the name while it is there, or may be.
                if existing != nil || !Self.pathIsMissing(target) { continue }
                own = Self.removing(name, from: own)
            }
            guard let existing else {
                // Only into a place where there is certainly no file: a theme of the user's that cannot be looked at now
                // is not taken as gone. Looked at again at the next launch.
                guard Self.pathIsMissing(target), url(forTitle: name) != nil else {
                    if Self.names(started, contain: name) { waiting.append(name) }
                    continue
                }
                copying.append((name, data, target))
                continue
            }
            // A theme of that name that has never been looked at: TeX2img's if it is the same, else the user's own.
            let theirs = url(forTitle: existing).flatMap { Self.isRegularFile($0) ? try? Data(contentsOf: $0) : nil }
            let colors = { (data: Data?) in data.flatMap { (try? PropertyListSerialization.propertyList(from: $0, format: nil)) as? ThemeColors } }
            if theirs == data || Self.isReservedName(name)
                || (colors(theirs).flatMap { mine in colors(data).map { ThemePalette.sameColors(mine, $0) } } ?? false) {
                sent.append(name)
            } else {
                own.append(name)
            }
        }
        var lists = BundledThemesRecord(delivered: sent, usersOwn: own, delivering: waiting + copying.map(\.name))
        if !copying.isEmpty, let beforeCopying, !beforeCopying(lists) { return nil }
        // Never replaces a file: one written meanwhile (by another TeX2img) is looked at again at the next launch, and so
        // is a theme that could not be written now.
        for theme in copying {
            lists.delivering = Self.removing(theme.name, from: lists.delivering)
            if copyWhole(theme.data, to: theme.target) { lists.delivered.append(theme.name) }
            afterCopying?(lists)
        }
        return lists
    }

    /// The prefix of the hidden name a theme is written under before it takes its own.
    private static let deliveryPrefix = ".delivery-"

    /// Writes a theme where there is no file, whole: under a hidden name first, which then takes the theme's name unless a
    /// file has it now. False when nothing was written.
    private func copyWhole(_ data: Data, to target: URL) -> Bool {
        let hidden = directory.appendingPathComponent(Self.deliveryPrefix + UUID().uuidString + ".plist")
        guard (try? data.write(to: hidden, options: .withoutOverwriting)) != nil else { return false }
        if renamex_np(hidden.path, target.path, UInt32(RENAME_EXCL)) == 0 { return true }
        let failure = errno
        try? FileManager.default.removeItem(at: hidden)
        // A volume that cannot rename so: written in place.
        guard failure == ENOTSUP || failure == EINVAL else { return false }
        return (try? data.write(to: target, options: .withoutOverwriting)) != nil
    }

    /// Removes what a launch that was stopped left under a hidden name: a theme being copied, or the record being written
    /// (Foundation writes it beside under a name of its own first).
    private func removeUnfinishedCopies() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where (name.hasPrefix(Self.deliveryPrefix) && name.hasSuffix(".plist")) || name.hasPrefix(Self.bundledRecordName + ".sb-") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// The same with the record of the folder. The record is read, the themes copied and the record written in one
    /// coordinated write: a name that Settings in another TeX2img records meanwhile waits for it, and is not lost. The
    /// names of the themes to copy are written into the record as being copied before they are copied, and each moves to
    /// the copied ones once it is copied, so that a theme TeX2img copied is never in the folder without its name in the
    /// record, and a launch that stops midway leaves the rest to the next; a folder whose record cannot be written gets no
    /// theme. A record that cannot be read (or is a link) is left alone, and so is a folder that is not there: nil, and the
    /// next launch looks again. The Lite or Dark theme recorded as the user's is written out.
    @discardableResult
    func deliverBundledThemes(from bundled: URL?) -> BundledThemesRecord? {
        guard let bundled else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        var result: BundledThemesRecord?
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: bundledRecordURL, options: .forReplacing, error: &coordinationError) { url in
            let reading = readBundledRecord()
            guard reading != .unreadable else { return }
            removeUnfinishedCopies()
            var record: BundledThemesRecord?
            var reserved = false
            if case let .lists(delivered, own, delivering) = reading {
                record = BundledThemesRecord(delivered: delivered ?? Self.themesBeforeDelivery, usersOwn: own, delivering: delivering)
                // readBundledRecord reads past the Lite and Dark themes recorded as the user's.
                let written = (try? Data(contentsOf: url)).flatMap(Self.understoodRecord)?[Self.usersOwnKey] as? [String] ?? []
                reserved = written.contains(where: Self.isReservedName)
            }
            var written: BundledThemesRecord?
            func write(_ lists: BundledThemesRecord) -> Bool {
                var values: [String: Any] = [Self.deliveredKey: lists.delivered, Self.usersOwnKey: lists.usersOwn]
                if !lists.delivering.isEmpty { values[Self.deliveringKey] = lists.delivering }
                guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0),
                      (try? data.write(to: url, options: .atomic)) != nil else { return false }
                written = lists
                return true
            }
            guard let lists = deliverBundledThemes(from: bundled, delivered: record?.delivered, usersOwn: record?.usersOwn,
                                                   delivering: record?.delivering ?? [], beforeCopying: write,
                                                   afterCopying: { _ = write($0) }) else { return }
            result = lists
            // The record is written again unless it has the lists now.
            let unchanged = written.map { $0 == lists } ?? (lists == record && !reserved)
            if !unchanged { _ = write(lists) }
        }
        return result
    }

    /// Changes the record and makes, renames or moves to the Trash a theme (`action`, given the coordinator of the record)
    /// in one coordinated write of the record, as the launch of another TeX2img writes it and Settings in another TeX2img
    /// changes it: no one else changes the record or makes a theme under the name in between (TeXShop 6.00).
    ///
    /// A name the folder has had of TeX2img's themes is free again once TeX2img's theme was removed. The theme made under
    /// it in Settings (added, imported or renamed to it, `added`) is the user's, so the name joins the names of the user's
    /// own before the theme is made: the list and every later launch then take it as the user's. The name stays the user's
    /// until the theme is renamed (not only in case) or moved to the Trash in Settings (`removed`), and is taken out once
    /// that is done; a theme removed elsewhere leaves it the user's, so that TeX2img's is never put in its place. A
    /// folder without a record has had the themes copied before there was a record. A record that is there but cannot be
    /// read, or is a link, or is not as TeX2img writes it, is left alone, and nothing is done; nor when the record cannot
    /// be written (also when it only has an old name to give up afterwards). The record is put back when the action fails.
    /// The Lite and Dark themes stay TeX2img's. `keeps` says whether a theme is TeX2img's as the record now has it: such a
    /// theme is neither renamed nor moved to the Trash.
    func changeRecord(adding added: String?, removing removed: String?, keeps: ((String) -> Bool)? = nil,
                      during action: (NSFileCoordinator) throws -> Void) throws {
        let added = added.flatMap { Self.isReservedName($0) ? nil : $0 }
        let leaving = removed
        // A change of case only keeps the name the user's.
        var removed = removed
        if let added, let old = removed, Self.nameKey(added) == Self.nameKey(old) { removed = nil }
        let title = added ?? leaving ?? ""
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var recorded = false
        var recordError: Error?, actionError: Error?, coordinationError: NSError?
        coordinator.coordinate(writingItemAt: bundledRecordURL, options: .forReplacing, error: &coordinationError) { url in
            if (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink {
                recordError = Self.error(.fileWriteNoPermission, title: title)
                return
            }
            // Only a record that is not there is taken as missing: one that cannot be read (nor even looked at) stops it.
            var original: Data?
            do {
                original = try Data(contentsOf: url)
            } catch {
                guard Self.errorIsMissingFile(error), Self.pathIsMissing(url) else { recordError = error; return }
            }
            var record: [String: Any] = [:]
            if let original {
                guard let understood = Self.understoodRecord(original) else {
                    recordError = Self.error(.fileReadCorruptFile, title: title)
                    return
                }
                record = understood
            }
            if let leaving, let keeps, keeps(leaving) {
                recordError = Self.error(.fileWriteNoPermission, title: leaving)
                return
            }
            if record[Self.deliveredKey] == nil { record[Self.deliveredKey] = Self.themesBeforeDelivery }
            let delivered = record[Self.deliveredKey] as? [String] ?? []
            let names = record[Self.usersOwnKey] as? [String] ?? []
            var updated = names
            if let added, !Self.names(updated, contain: added), Self.names(delivered, contain: added) { updated.append(added) }
            // A name that a launch was copying, given to a theme made here before the copy was made (the launch stopped):
            // the theme is the user's, and TeX2img's is no longer to be copied. Not a theme of that name renamed in case.
            let delivering = record[Self.deliveringKey] as? [String] ?? []
            var stillDelivering = delivering
            if let added, Self.names(delivering, contain: added), leaving.map({ Self.nameKey($0) != Self.nameKey(added) }) ?? true {
                stillDelivering = Self.removing(added, from: delivering)
                if !Self.names(updated, contain: added) { updated.append(added) }
            }
            func write(_ own: [String]) throws {
                var changed = record
                changed[Self.usersOwnKey] = own
                changed[Self.deliveringKey] = stillDelivering.isEmpty ? nil : stillDelivering
                try PropertyListSerialization.data(fromPropertyList: changed, format: .xml, options: 0).write(to: url, options: .atomic)
            }
            // An old name to give up afterwards needs a record that can be written: it is written now, before the action.
            var wrote = false
            if updated != names || stillDelivering != delivering || removed.map({ Self.names(names, contain: $0) }) == true {
                do { try write(updated) } catch { recordError = error; return }
                wrote = true
            }
            recorded = true
            do {
                try action(coordinator)
            } catch {
                actionError = error
                if wrote {
                    if let original { try? original.write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }
                }
                return
            }
            // The old name is taken out once the theme is renamed or in the Trash: until then it is still the user's.
            if let removed {
                let kept = Self.removing(removed, from: updated)
                if kept != updated { try? write(kept) }
            }
        }
        if recorded {
            if let actionError { throw actionError }
            return
        }
        // Told as a failure to save the theme: the record is a hidden file of the folder.
        let cause = (recordError ?? coordinationError) as NSError?
        let code = cause.map { $0.domain == NSCocoaErrorDomain ? CocoaError.Code(rawValue: $0.code) : .fileWriteUnknown } ?? .fileWriteUnknown
        var info: [String: Any] = [NSFilePathErrorKey: title]
        if let cause { info[NSUnderlyingErrorKey] = cause }
        throw CocoaError(code, userInfo: info)
    }
}

/// A color of a bundled theme that a later version changed (TeXShop's TSBundledThemeColorChanges).
struct BundledThemeColorChange {
    let update: Int
    let theme: String
    let key: String
    let from: [Double]
    let to: [Double]
}

extension ThemeStore {
    static let bundledColorsUpdateKey = "BundledThemeColorsUpdate"

    /// The themes in the theme folder are copies made when the folder was created. Each change belongs to an update;
    /// the last update done is kept in the user defaults.
    static let bundledColorChanges: [BundledThemeColorChange] = [
        // TeXShop 6.00: the content of braces, the active line and the text found by SyncTeX are painted behind the text,
        // which must stay readable on them; brackets, markers, index entries, XML and the commands of Manteuffel are made
        // readable on the background of their themes. TeX2img draws the content of braces, the curly braces and the commands.
        .init(update: 1, theme: "DarkTheme", key: "EditorHighlightContent", from: [0.4756349325, 0.4756467342, 0.4756404161], to: [0.270588, 0.25098, 0.176471]),
        .init(update: 1, theme: "DarkTheme", key: "EntryColor", from: [0.6386525630950928, 0.1230164617300034, 0.1503929197788239], to: [0.258824, 0.258824, 0.258824]),
        .init(update: 1, theme: "DarkTheme", key: "XMLSpecial", from: [0.0, 0.3, 1.0], to: [0.431373, 0.607843, 1.0]),
        .init(update: 1, theme: "Dracula", key: "EditorHighlightContent", from: [0.4756349325, 0.4756467342, 0.4756404161], to: [0.25098, 0.243137, 0.172549]),
        .init(update: 1, theme: "Dracula", key: "EditorReverseSync", from: [0.9872317910194397, 0.2329826056957245, 0.2662559449672699], to: [0.478431, 0.14902, 0.2]),
        .init(update: 1, theme: "Dracula", key: "EntryColor", from: [1.0, 0.0, 0.0630970448255539], to: [0.180392, 0.188235, 0.243137]),
        .init(update: 1, theme: "Dracula", key: "SyntaxMarkerCurly", from: [0.0, 0.0, 0.0], to: [0.9725490196078431, 0.9725490196078431, 0.9490196078431372]),
        .init(update: 1, theme: "Dracula", key: "SyntaxMarkerParen", from: [0.0, 0.0, 0.0], to: [0.9725490196078431, 0.9725490196078431, 0.9490196078431372]),
        .init(update: 1, theme: "Dracula", key: "SyntaxMarkerSquare", from: [0.0, 0.0, 0.0], to: [0.9725490196078431, 0.9725490196078431, 0.9490196078431372]),
        .init(update: 1, theme: "Dracula", key: "XMLSpecial", from: [0.0, 0.3, 1.0], to: [0.431373, 0.607843, 1.0]),
        .init(update: 1, theme: "GLG-Lite", key: "EditorReverseSync", from: [0.2000000029802322, 0.6000000238418579, 0.9900000095367432], to: [0.74902, 0.866667, 0.988235]),
        .init(update: 1, theme: "GLG-Lite", key: "SyntaxIndex", from: [1.0, 1.0, 0.0], to: [0.541176, 0.427451, 0.0]),
        .init(update: 1, theme: "GLG-Lite", key: "XMLParameter", from: [0.0, 1.0, 0.0], to: [0.0, 0.541176, 0.0]),
        .init(update: 1, theme: "GLG-Lite", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.478431, 0.478431, 0.121569]),
        .init(update: 1, theme: "LiteTheme", key: "EditorHighlightContent", from: [0.8946298956871033, 0.241200892533709, 0.2138740761137153], to: [1.0, 0.956863, 0.768627]),
        .init(update: 1, theme: "LiteTheme", key: "SyntaxIndex", from: [1.0, 0.9932006001472473, 0.0], to: [0.541176, 0.427451, 0.0]),
        .init(update: 1, theme: "LiteTheme", key: "XMLParameter", from: [0.0, 1.0, 0.0], to: [0.0, 0.541176, 0.0]),
        .init(update: 1, theme: "LiteTheme", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.478431, 0.478431, 0.121569]),
        .init(update: 1, theme: "Manteuffel", key: "SyntaxCommand", from: [0.08235294371843338, 0.7098039388656616, 0.9137254953384399], to: [0.043137, 0.52549, 0.701961]),
        .init(update: 1, theme: "Manteuffel", key: "SyntaxIndex", from: [1.0, 1.0, 0.0], to: [0.541176, 0.427451, 0.0]),
        .init(update: 1, theme: "Manteuffel", key: "XMLParameter", from: [0.0, 1.0, 0.0], to: [0.0, 0.541176, 0.0]),
        .init(update: 1, theme: "Manteuffel", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.478431, 0.478431, 0.121569]),
        .init(update: 1, theme: "PreTeXt-Dark", key: "EditorHighlightContent", from: [0.4756349325, 0.4756467342, 0.4756404161], to: [0.239216, 0.227451, 0.156863]),
        .init(update: 1, theme: "PreTeXt-Dark", key: "EntryColor", from: [1.0, 0.0, 0.0], to: [0.188235, 0.192157, 0.164706]),
        .init(update: 1, theme: "PreTeXt-Dark", key: "XMLSpecial", from: [0.0, 0.3, 1.0], to: [0.431373, 0.607843, 1.0]),
        .init(update: 1, theme: "SolarizedDark", key: "EditorHighlightContent", from: [1.0, 1.0, 0.0], to: [0.2, 0.188235, 0.039216]),
        .init(update: 1, theme: "SolarizedDark", key: "EditorReverseSync", from: [1.0, 1.0, 0.0], to: [0.352941, 0.121569, 0.105882]),
        .init(update: 1, theme: "SolarizedDark", key: "EntryColor", from: [1.0, 0.0, 0.07932668179273605], to: [0.027451, 0.211765, 0.258824]),
        .init(update: 1, theme: "SolarizedDark", key: "XMLSpecial", from: [0.0, 0.3, 1.0], to: [0.431373, 0.607843, 1.0]),
        .init(update: 1, theme: "SolarizedLite", key: "SyntaxMarker", from: [0.1650000065565109, 0.6299999952316284, 0.5960000157356262], to: [0.8299999833106995, 0.2099999934434891, 0.5099999904632568]),
        .init(update: 1, theme: "SolarizedLite", key: "XMLParameter", from: [0.0, 1.0, 0.0], to: [0.0, 0.541176, 0.0]),
        .init(update: 1, theme: "SolarizedLite", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.478431, 0.478431, 0.121569]),
        .init(update: 1, theme: "TransparentTheme", key: "EditorHighlightContent", from: [0.9816838723753915, 0.3395324724758731, 0.1522207877986456], to: [1.0, 0.956863, 0.768627]),
        .init(update: 1, theme: "TransparentTheme", key: "SyntaxIndex", from: [1.0, 1.0, 0.0], to: [0.541176, 0.427451, 0.0]),
        .init(update: 1, theme: "TransparentTheme", key: "SyntaxMarker", from: [1.0, 0.9703128892638841, 0.2354147580939638], to: [0.5, 0.4, 0.0]),
        .init(update: 1, theme: "TransparentTheme", key: "XMLParameter", from: [0.0, 1.0, 0.0], to: [0.0, 0.541176, 0.0]),
        .init(update: 1, theme: "TransparentTheme", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.478431, 0.478431, 0.121569]),
        // TeXShop 6.00 (1cc26b7d, 35dc9325, 09987057): every color drawn as text and the console text are readable on the
        // background of their themes (contrast 4.5 or more), and most matching braces; the text found by SyncTeX in Dracula
        // and PreTeXt-Dark is readable on its color, and the background of copied images is white. TeX2img draws the text,
        // comment, command, brace, cursor and console colors of these; the others keep the copies the same as the bundled
        // themes. TeX2img Lite, by the same rule: its comments and matching braces (the colors of LiteTheme and GLG-Lite).
        .init(update: 2, theme: "DarkTheme", key: "ImageBackground", from: [0.0, 0.0, 0.0], to: [1.0, 1.0, 1.0]),
        .init(update: 2, theme: "DarkTheme", key: "SyntaxComment", from: [0.4214648995014463, 0.4841349735731593, 0.4887142229806348], to: [0.596078, 0.764706, 0.47451]),
        .init(update: 2, theme: "DarkTheme", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.615686, 0.615686, 0.615686]),
        .init(update: 2, theme: "DarkTheme", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [1.0, 0.423529, 0.541176]),
        .init(update: 2, theme: "DarkTheme", key: "XMLValue", from: [0.6, 0.6, 0.2], to: [0.635294, 0.635294, 0.211765]),
        .init(update: 2, theme: "DarkTheme", key: "explFunction", from: [0.5738074183, 0.5655357838, 0.0], to: [0.647059, 0.635294, 0.0]),
        .init(update: 2, theme: "DarkTheme", key: "explVariable", from: [0.3612271356295268, 0.5538832545280457, 0.1470971305796211], to: [0.443137, 0.682353, 0.180392]),
        .init(update: 2, theme: "DarkTheme", key: "explmsg", from: [0.2445922347363184, 0.5628632708533178, 0.5655312538146973], to: [0.294118, 0.67451, 0.678431]),
        .init(update: 2, theme: "DarkTheme", key: "explmykey", from: [0.5337947981286083, 0.2416767935226142, 0.9631578326225281], to: [0.709804, 0.529412, 0.976471]),
        .init(update: 2, theme: "DarkTheme", key: "explmykeyArgument", from: [0.7865745425224304, 0.3276950635431077, 0.3814485680324715], to: [0.85098, 0.529412, 0.564706]),
        .init(update: 2, theme: "Dracula", key: "EditorReverseSync", from: [0.478431, 0.14902, 0.2], to: [0.439216, 0.137255, 0.184314]),
        .init(update: 2, theme: "Dracula", key: "ImageBackground", from: [0.0, 0.0, 0.0], to: [1.0, 1.0, 1.0]),
        .init(update: 2, theme: "Dracula", key: "SyntaxComment", from: [0.3119781017303467, 0.3640799522399902, 0.5760171413421631], to: [0.639216, 0.682353, 0.858824]),
        .init(update: 2, theme: "Dracula", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.533333, 0.533333, 0.533333]),
        .init(update: 2, theme: "Dracula", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [1.0, 0.211765, 0.368627]),
        .init(update: 2, theme: "GLG-Lite", key: "EditorHighlightBraces", from: [1.0, 0.0, 1.0], to: [0.752941, 0.0, 0.752941]),
        .init(update: 2, theme: "GLG-Lite", key: "SyntaxCommand", from: [0.1294117718935013, 0.4627451002597809, 0.7803921699523926], to: [0.121569, 0.439216, 0.741176]),
        .init(update: 2, theme: "GLG-Lite", key: "SyntaxIndex", from: [0.541176, 0.427451, 0.0], to: [0.533333, 0.419608, 0.0]),
        .init(update: 2, theme: "GLG-Lite", key: "SyntaxMarker", from: [0.8627451062202454, 0.196078434586525, 0.1843137294054031], to: [0.835294, 0.152941, 0.141176]),
        .init(update: 2, theme: "GLG-Lite", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.431373, 0.431373, 0.431373]),
        .init(update: 2, theme: "GLG-Lite", key: "XMLParameter", from: [0.0, 0.541176, 0.0], to: [0.0, 0.505882, 0.0]),
        .init(update: 2, theme: "GLG-Lite", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [0.870588, 0.0, 0.172549]),
        .init(update: 2, theme: "GLG-Lite", key: "XMLValue", from: [0.478431, 0.478431, 0.121569], to: [0.447059, 0.447059, 0.113725]),
        .init(update: 2, theme: "GLG-Lite", key: "explFunction", from: [0.4235, 0.4431, 0.7686], to: [0.376471, 0.396078, 0.74902]),
        .init(update: 2, theme: "GLG-Lite", key: "explIntenseFunction", from: [0.8275, 0.2118, 0.5098], to: [0.792157, 0.172549, 0.47451]),
        .init(update: 2, theme: "GLG-Lite", key: "explVariable", from: [0.5216, 0.6, 0.0], to: [0.4, 0.462745, 0.0]),
        .init(update: 2, theme: "GLG-Lite", key: "explmsg", from: [0.1647, 0.6314, 0.5961], to: [0.12549, 0.478431, 0.454902]),
        .init(update: 2, theme: "GLG-Lite", key: "explmykey", from: [0.7961, 0.2941, 0.0863], to: [0.752941, 0.278431, 0.082353]),
        .init(update: 2, theme: "GLG-Lite", key: "explmykeyArgument", from: [0.7098, 0.5373, 0.0], to: [0.545098, 0.411765, 0.0]),
        .init(update: 2, theme: "LiteTheme", key: "ImageBackground", from: [0.0, 0.0, 0.0], to: [1.0, 1.0, 1.0]),
        .init(update: 2, theme: "LiteTheme", key: "SyntaxComment", from: [1.0, 0.0, 0.0], to: [0.921569, 0.0, 0.0]),
        .init(update: 2, theme: "LiteTheme", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.458824, 0.458824, 0.458824]),
        .init(update: 2, theme: "LiteTheme", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [0.913725, 0.0, 0.184314]),
        .init(update: 2, theme: "LiteTheme", key: "explVariable", from: [0.3084011078, 0.5618229508, 0.0], to: [0.282353, 0.513725, 0.0]),
        .init(update: 2, theme: "LiteTheme", key: "explmsg", from: [0.0, 0.5690457821, 0.5746168494], to: [0.0, 0.509804, 0.513725]),
        .init(update: 2, theme: "LiteTheme", key: "explmykeyArgument", from: [0.8478753566741943, 0.2924012940011032, 0.36077542561165], to: [0.835294, 0.231373, 0.305882]),
        .init(update: 2, theme: "Manteuffel", key: "EditorHighlightBraces", from: [1.0, 0.0, 1.0], to: [0.752941, 0.0, 0.752941]),
        .init(update: 2, theme: "Manteuffel", key: "EditorInsertionPoint", from: [0.08235294371843338, 0.7098039388656616, 0.9137254953384399], to: [0.054902, 0.466667, 0.603922]),
        .init(update: 2, theme: "Manteuffel", key: "FootnoteColor", from: [0.1077135801315308, 0.6468018293380737, 0.8915331959724426], to: [0.07451, 0.466667, 0.639216]),
        .init(update: 2, theme: "Manteuffel", key: "SyntaxCommand", from: [0.043137, 0.52549, 0.701961], to: [0.039216, 0.466667, 0.623529]),
        .init(update: 2, theme: "Manteuffel", key: "SyntaxComment", from: [0.7529411911964417, 0.7411764860153198, 0.729411780834198], to: [0.243137, 0.490196, 0.243137]),
        .init(update: 2, theme: "Manteuffel", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.435294, 0.435294, 0.435294]),
        .init(update: 2, theme: "Manteuffel", key: "XMLParameter", from: [0.0, 0.541176, 0.0], to: [0.0, 0.509804, 0.0]),
        .init(update: 2, theme: "Manteuffel", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [0.878431, 0.0, 0.176471]),
        .init(update: 2, theme: "Manteuffel", key: "XMLValue", from: [0.478431, 0.478431, 0.121569], to: [0.45098, 0.45098, 0.113725]),
        .init(update: 2, theme: "Manteuffel", key: "explFunction", from: [0.2471, 0.4549, 0.7216], to: [0.239216, 0.443137, 0.701961]),
        .init(update: 2, theme: "Manteuffel", key: "explIntenseFunction", from: [0.6039, 0.3569, 0.7098], to: [0.588235, 0.329412, 0.698039]),
        .init(update: 2, theme: "Manteuffel", key: "explIntenseVariable", from: [0.5412, 0.5412, 0.5412], to: [0.435294, 0.435294, 0.435294]),
        .init(update: 2, theme: "Manteuffel", key: "explVariable", from: [0.3608, 0.6039, 0.2353], to: [0.290196, 0.486275, 0.188235]),
        .init(update: 2, theme: "Manteuffel", key: "explmsg", from: [0.1647, 0.6157, 0.5608], to: [0.129412, 0.486275, 0.443137]),
        .init(update: 2, theme: "Manteuffel", key: "explmykey", from: [0.8157, 0.5176, 0.1098], to: [0.611765, 0.388235, 0.082353]),
        .init(update: 2, theme: "Manteuffel", key: "explmykeyArgument", from: [0.7608, 0.3216, 0.2902], to: [0.745098, 0.286275, 0.25098]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "EditorReverseSync", from: [0.5807225108, 0.066734083, 0.0], to: [0.486275, 0.054902, 0.0]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "ImageBackground", from: [0.0, 0.0, 0.0], to: [1.0, 1.0, 1.0]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "SyntaxComment", from: [0.4214648995014463, 0.4841349735731593, 0.4887142229806348], to: [0.662745, 0.713725, 0.721569]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.529412, 0.529412, 0.529412]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "XMLTag", from: [1.0, 0.0, 0.3689290583133698], to: [1.0, 0.156863, 0.466667]),
        .init(update: 2, theme: "PreTeXt-Dark", key: "explmykeyArgument", from: [0.9765, 0.149, 0.4471], to: [0.976471, 0.207843, 0.486275]),
        .init(update: 2, theme: "SolarizedDark", key: "FootnoteColor", from: [0.8104339838027954, 0.1117527186870575, 0.1393231600522995], to: [0.917647, 0.392157, 0.415686]),
        .init(update: 2, theme: "SolarizedDark", key: "SyntaxCommand", from: [0.8600000143051147, 0.1959999948740005, 0.1840000003576279], to: [0.894118, 0.403922, 0.396078]),
        .init(update: 2, theme: "SolarizedDark", key: "SyntaxComment", from: [0.5992382592506159, 0.1415595600346804, 0.849357360208095], to: [0.611765, 0.8, 0.239216]),
        .init(update: 2, theme: "SolarizedDark", key: "SyntaxIndex", from: [0.8299999833106995, 0.2099999934434891, 0.5099999904632568], to: [0.870588, 0.4, 0.627451]),
        .init(update: 2, theme: "SolarizedDark", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.560784, 0.560784, 0.560784]),
        .init(update: 2, theme: "SolarizedDark", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [1.0, 0.290196, 0.431373]),
        .init(update: 2, theme: "SolarizedDark", key: "explFunction", from: [0.149, 0.5451, 0.8235], to: [0.2, 0.584314, 0.854902]),
        .init(update: 2, theme: "SolarizedDark", key: "explIntenseFunction", from: [0.4235, 0.4431, 0.7686], to: [0.521569, 0.537255, 0.807843]),
        .init(update: 2, theme: "SolarizedDark", key: "explmykey", from: [0.7961, 0.2941, 0.0863], to: [0.913725, 0.403922, 0.192157]),
        .init(update: 2, theme: "SolarizedLite", key: "EditorHighlightBraces", from: [1.0, 0.0, 1.0], to: [0.752941, 0.0, 0.752941]),
        .init(update: 2, theme: "SolarizedLite", key: "EditorText", from: [0.4000000059604645, 0.4799999892711639, 0.5099999904632568], to: [0.372549, 0.447059, 0.478431]),
        .init(update: 2, theme: "SolarizedLite", key: "LogText", from: [0.4000000059604645, 0.4799999892711639, 0.5099999904632568], to: [0.372549, 0.447059, 0.478431]),
        .init(update: 2, theme: "SolarizedLite", key: "SyntaxCommand", from: [0.8600000143051147, 0.1959999948740005, 0.1840000003576279], to: [0.839216, 0.156863, 0.145098]),
        .init(update: 2, theme: "SolarizedLite", key: "SyntaxComment", from: [0.5799999833106995, 0.6299999952316284, 0.6299999952316284], to: [0.376471, 0.396078, 0.74902]),
        .init(update: 2, theme: "SolarizedLite", key: "SyntaxIndex", from: [0.8299999833106995, 0.2099999934434891, 0.5099999904632568], to: [0.796078, 0.172549, 0.47451]),
        .init(update: 2, theme: "SolarizedLite", key: "SyntaxMarker", from: [0.8299999833106995, 0.2099999934434891, 0.5099999904632568], to: [0.796078, 0.172549, 0.47451]),
        .init(update: 2, theme: "SolarizedLite", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.435294, 0.435294, 0.435294]),
        .init(update: 2, theme: "SolarizedLite", key: "XMLParameter", from: [0.0, 0.541176, 0.0], to: [0.0, 0.509804, 0.0]),
        .init(update: 2, theme: "SolarizedLite", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [0.87451, 0.0, 0.176471]),
        .init(update: 2, theme: "SolarizedLite", key: "XMLValue", from: [0.478431, 0.478431, 0.121569], to: [0.447059, 0.447059, 0.113725]),
        .init(update: 2, theme: "SolarizedLite", key: "explFunction", from: [0.149, 0.5451, 0.8235], to: [0.12549, 0.454902, 0.686275]),
        .init(update: 2, theme: "SolarizedLite", key: "explIntenseFunction", from: [0.4235, 0.4431, 0.7686], to: [0.376471, 0.396078, 0.74902]),
        .init(update: 2, theme: "SolarizedLite", key: "explVariable", from: [0.5216, 0.6, 0.0], to: [0.4, 0.462745, 0.0]),
        .init(update: 2, theme: "SolarizedLite", key: "explmsg", from: [0.1647, 0.6314, 0.5961], to: [0.12549, 0.478431, 0.454902]),
        .init(update: 2, theme: "SolarizedLite", key: "explmykey", from: [0.7961, 0.2941, 0.0863], to: [0.756863, 0.278431, 0.082353]),
        .init(update: 2, theme: "SolarizedLite", key: "explmykeyArgument", from: [0.7098, 0.5373, 0.0], to: [0.545098, 0.411765, 0.0]),
        .init(update: 2, theme: "TransparentTheme", key: "ConsoleText", from: [0.03342935759671994, 0.490464023518719, 1.0], to: [0.0, 0.423529, 0.898039]),
        .init(update: 2, theme: "TransparentTheme", key: "EditorText", from: [0.659283788071066, 0.3899459829154598, 0.519830080548534], to: [0.619608, 0.345098, 0.478431]),
        .init(update: 2, theme: "TransparentTheme", key: "FootnoteColor", from: [0.2264918088912964, 0.5419937968254089, 0.9477165937423706], to: [0.058824, 0.411765, 0.870588]),
        .init(update: 2, theme: "TransparentTheme", key: "ImageBackground", from: [0.0, 0.0, 0.0], to: [1.0, 1.0, 1.0]),
        .init(update: 2, theme: "TransparentTheme", key: "SyntaxCommand", from: [0.2747414999891776, 0.6231743567483239, 0.9596965909004211], to: [0.043137, 0.431373, 0.807843]),
        .init(update: 2, theme: "TransparentTheme", key: "SyntaxComment", from: [0.9175150990486145, 0.4509730964372159, 0.05484317457009981], to: [0.760784, 0.254902, 0.047059]),
        .init(update: 2, theme: "TransparentTheme", key: "XMLComment", from: [0.5, 0.5, 0.5], to: [0.431373, 0.431373, 0.431373]),
        .init(update: 2, theme: "TransparentTheme", key: "XMLParameter", from: [0.0, 0.541176, 0.0], to: [0.0, 0.505882, 0.0]),
        .init(update: 2, theme: "TransparentTheme", key: "XMLTag", from: [1.0, 0.0, 0.2], to: [0.87451, 0.0, 0.176471]),
        .init(update: 2, theme: "TransparentTheme", key: "XMLValue", from: [0.478431, 0.478431, 0.121569], to: [0.447059, 0.447059, 0.113725]),
        .init(update: 2, theme: "TransparentTheme", key: "explIntenseFunction", from: [0.7059, 0.2824, 0.6078], to: [0.690196, 0.27451, 0.592157]),
        .init(update: 2, theme: "TransparentTheme", key: "explIntenseVariable", from: [0.4588, 0.4588, 0.4588], to: [0.431373, 0.431373, 0.431373]),
        .init(update: 2, theme: "TransparentTheme", key: "explVariable", from: [0.1804, 0.5451, 0.3412], to: [0.160784, 0.490196, 0.305882]),
        .init(update: 2, theme: "TransparentTheme", key: "explmsg", from: [0.0, 0.5137, 0.5608], to: [0.0, 0.482353, 0.52549]),
        .init(update: 2, theme: "TeX2img Lite", key: "SyntaxComment", from: [1.0, 0.0, 0.0], to: [0.921569, 0.0, 0.0]),
        .init(update: 2, theme: "TeX2img Lite", key: "EditorHighlightBraces", from: [1.0, 0.0, 1.0], to: [0.752941, 0.0, 0.752941]),
        // TeXShop 6.00 after RC 6: footnotes are told from commands in every theme that had them in nearly the same color,
        // the content of braces shows more in LiteTheme and SolarizedDark, and brackets take the color of markers in both;
        // LiteTheme also takes the brace, flash and invisible character colors that go with them (those of TeXShop's Old
        // (Light)). TeX2img draws the content of braces, the curly braces, the matching braces, the flash and the
        // invisible characters of these; the others keep the copies the same as the bundled themes.
        .init(update: 3, theme: "GLG-Lite", key: "FootnoteColor", from: [0.110009, 0.372924, 0.731393], to: [0.082353, 0.47451, 0.215686]),
        .init(update: 3, theme: "Manteuffel", key: "FootnoteColor", from: [0.07451, 0.466667, 0.639216], to: [0.8, 0.141176, 0.305882]),
        .init(update: 3, theme: "PreTeXt-Dark", key: "FootnoteColor", from: [0.848721, 0.655555, 0.417726], to: [0.803922, 0.372549, 0.890196]),
        .init(update: 3, theme: "TransparentTheme", key: "FootnoteColor", from: [0.058824, 0.411765, 0.870588], to: [0.662745, 0.145098, 0.831373]),
        .init(update: 3, theme: "LiteTheme", key: "EditorFlash", from: [0.98198, 0.939169, 0.99983], to: [1.0, 0.95, 1.0]),
        .init(update: 3, theme: "LiteTheme", key: "EditorHighlightBraces", from: [0.961952, 0.222588, 0.218964], to: [1.0, 0.0, 1.0]),
        .init(update: 3, theme: "LiteTheme", key: "EditorHighlightContent", from: [1.0, 0.956863, 0.768627], to: [1.0, 1.0, 0.0]),
        .init(update: 3, theme: "LiteTheme", key: "EditorInvisibleChar", from: [1.235, 0.013, 0.011], to: [1.0, 0.5, 0.0]),
        .init(update: 3, theme: "LiteTheme", key: "FootnoteColor", from: [0.0, 0.0, 1.0], to: [0.35, 0.35, 0.35]),
        .init(update: 3, theme: "LiteTheme", key: "SyntaxMarkerParen", from: [0.0, 0.0, 0.0], to: [0.02, 0.51, 0.13]),
        .init(update: 3, theme: "LiteTheme", key: "SyntaxMarkerCurly", from: [0.0, 0.0, 0.0], to: [0.02, 0.51, 0.13]),
        .init(update: 3, theme: "LiteTheme", key: "SyntaxMarkerSquare", from: [0.0, 0.0, 0.0], to: [0.02, 0.51, 0.13]),
        .init(update: 3, theme: "SolarizedDark", key: "EditorHighlightContent", from: [0.2, 0.188235, 0.039216], to: [0.227451, 0.219608, 0.039216]),
        .init(update: 3, theme: "SolarizedDark", key: "FootnoteColor", from: [0.917647, 0.392157, 0.415686], to: [0.0, 0.717647, 0.498039]),
        .init(update: 3, theme: "SolarizedDark", key: "SyntaxMarkerParen", from: [1.0, 1.0, 1.0], to: [0.1650000065565109, 0.6299999952316284, 0.5960000157356262]),
        .init(update: 3, theme: "SolarizedDark", key: "SyntaxMarkerCurly", from: [1.0, 1.0, 1.0], to: [0.1650000065565109, 0.6299999952316284, 0.5960000157356262]),
        .init(update: 3, theme: "SolarizedDark", key: "SyntaxMarkerSquare", from: [1.0, 1.0, 1.0], to: [0.1650000065565109, 0.6299999952316284, 0.5960000157356262]),
        .init(update: 3, theme: "SolarizedLite", key: "FootnoteColor", from: [0.81554, 0.110157, 0.143004], to: [0.0, 0.501961, 0.34902]),
        // Later in TeXShop 6.00 (fc5611fc2): the marks of invisible characters show more in DarkTheme, Dracula and
        // PreTeXt-Dark, and are told from comments in PreTeXt-Dark and TransparentTheme. An update of its own, since
        // TeX2img had done the third update before (the numbers of the updates are TeX2img's).
        .init(update: 4, theme: "DarkTheme", key: "EditorInvisibleChar", from: [0.5, 0.5, 0.5], to: [0.631373, 0.631373, 0.631373]),
        .init(update: 4, theme: "Dracula", key: "EditorInvisibleChar", from: [0.5, 0.5, 0.5], to: [0.6, 0.6, 0.6]),
        .init(update: 4, theme: "PreTeXt-Dark", key: "EditorInvisibleChar", from: [0.5, 0.5, 0.5], to: [0.694118, 0.576471, 0.470588]),
        .init(update: 4, theme: "TransparentTheme", key: "EditorInvisibleChar", from: [1.0, 0.2591806980749561, 0.08802808622434433], to: [0.458824, 0.517647, 0.529412]),
    ]

    /// Gives the colors of the updates after the given one to a copy of a bundled theme, where it still has the old color.
    /// Each update compares a color with the old color of its own row. A copy keeps no history, so a color that is the
    /// bundled color of a release in between counts as that release's color (the user chose the look of the bundled
    /// theme), and it takes the later colors as an untouched copy does; also when an update after it was not finished
    /// (TeXShop 6.00). The opacity, if any, stays.
    static func applyBundledColorChanges(to colors: inout ThemeColors, theme: String, after update: Int) -> Bool {
        var changed = false
        for change in bundledColorChanges where change.update > update && change.theme == theme {
            guard var color = colors[change.key] as? [Any], color.count >= 3 else { continue }
            let unchanged = (0..<3).allSatisfy { index in
                (color[index] as? NSNumber).map { abs($0.doubleValue - change.from[index]) < 0.0005 } ?? false
            }
            guard unchanged else { continue }
            for index in 0..<3 { color[index] = NSNumber(value: change.to[index]) }
            colors[change.key] = color
            changed = true
        }
        return changed
    }

    /// Updates one theme file; false if it is there but could not be read or written. Another TeX2img may save the theme
    /// at the same time: the file is coordinated with the theme saves, and replaced only if it still holds what was read;
    /// otherwise it is read again, so that a color saved meanwhile is kept.
    private func updateBundledThemeFile(_ url: URL, theme: String, after update: Int) -> Bool {
        var done = false
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            // Whose the theme is, is read from the record now, before the theme: Settings records the name before it
            // writes a theme under it, which waits for this. A theme of the user's own is not read at all. A record that
            // cannot be read leaves the update for the next launch.
            if bundledRecordIsUnreadable { return }
            if isUsersOwn(theme) { done = true; return }
            for _ in 0..<5 {
                guard let data = try? Data(contentsOf: url),
                      var colors = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? ThemeColors else { return }
                guard Self.applyBundledColorChanges(to: &colors, theme: theme, after: update) else { done = true; return }
                guard let updated = try? PropertyListSerialization.data(fromPropertyList: colors, format: .xml, options: 0) else { return }
                guard (try? Data(contentsOf: url)) == data else { continue }
                done = (try? updated.write(to: url, options: .atomic)) != nil
                return
            }
        }
        return done
    }

    /// Returns the last update done: every update after the given one, or the given one if a theme that is there could
    /// not be read or written, so that the update is tried again at the next launch. A theme that is not there, or is
    /// reached through a symbolic link, is left alone; so are renamed copies and the user's own themes, those with the
    /// name of one of TeX2img's included (told from the record as each theme is updated). Nothing is counted as done while
    /// the folder cannot be reached or its record cannot be read; a theme that cannot be looked at is tried again at the
    /// next launch, unless it is the user's (TeXShop 6.00).
    func updateBundledThemeColors(after update: Int) -> Int {
        let last = Self.bundledColorChanges.map(\.update).max() ?? update
        guard last > update else { return update }
        var themes: [String] = []
        for change in Self.bundledColorChanges where change.update > update && !themes.contains(change.theme) {
            themes.append(change.theme)
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue,
              !bundledRecordIsUnreadable else { return update }
        var written = true
        for theme in themes {
            guard let url = url(forTitle: theme) else { continue }
            do {
                _ = try FileManager.default.attributesOfItem(atPath: url.path)
            } catch {
                if !Self.pathIsMissing(url) && !isUsersOwn(theme) { written = false }
                continue
            }
            if !updateBundledThemeFile(url, theme: theme, after: update) { written = false }
        }
        return written ? last : update
    }
}

/// Color lookup with TeXShop's fallbacks (TSColorSupport).
enum ThemePalette {
    /// Bracket colors added later inherit SyntaxMarker in older themes.
    static func components(_ theme: ThemeColors, key: String) -> [Double]? {
        var value = theme[key]
        if value == nil, ["SyntaxMarkerParen", "SyntaxMarkerCurly", "SyntaxMarkerSquare"].contains(key) {
            value = theme["SyntaxMarker"]
        }
        guard let array = value as? [Any], array.count >= 3 else { return nil }
        var numbers = [Double]()
        for item in array.prefix(4) {
            guard let number = item as? NSNumber, number.doubleValue.isFinite else { return nil }
            numbers.append(min(1, max(0, number.doubleValue)))
        }
        if numbers.count == 3 { numbers.append(1) }
        return numbers
    }

    static func color(_ theme: ThemeColors?, key: String) -> NSColor? {
        guard let theme, let c = components(theme, key: key) else { return nil }
        return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])
    }

    /// The color of a role in a theme, or the default of that mode when the theme lacks it. A missing color of text
    /// and what it is drawn on is chosen so that the pair reads (ThemePairs).
    static func color(_ role: ThemeRole, in theme: ThemeColors?, dark: Bool) -> NSColor {
        // A theme without the fullwidth colors shows those characters like other text.
        if role == .fullwidthSymbol, color(theme, key: role.key) == nil { return color(.text, in: theme, dark: dark) }
        if role == .fullwidthBackground, color(theme, key: role.key) == nil { return color(.background, in: theme, dark: dark) }
        let color = color(theme, key: role.key) ?? ThemePairs.missingColor(role, in: theme, dark: dark) ?? defaultColor(role, dark: dark)
        return role.usesOpacity ? color : color.withAlphaComponent(1)
    }

    static func defaultColor(_ role: ThemeRole, dark: Bool) -> NSColor {
        switch (role, dark) {
        case (.text, false): return .defaultForegroundColorForLightMode
        case (.background, false): return .defaultBackgroundColorForLightMode
        case (.cursor, false): return .defaultCursorColorForLightMode
        case (.selection, false): return NSColor(srgbRed: 0xB3 / 255.0, green: 0xD7 / 255.0, blue: 1, alpha: 1)
        case (.flash, false): return .defaultFlashingBackgroundColorForLightMode
        case (.comment, false): return .defaultCommentColorForLightMode
        case (.command, false): return .defaultCommandColorForLightMode
        case (.marker, false): return .defaultBraceColorForLightMode
        case (.invisible, false): return .defaultInvisibleColorForLightMode
        case (.highlightedBrace, false): return .defaultHighlightedBraceColorForLightMode
        case (.enclosedContent, false): return .defaultEnclosedContentBackgroundColorForLightMode
        case (.consoleText, false): return .defaultConsoleForegroundColorForLightMode
        case (.consoleBackground, false): return .defaultConsoleBackgroundColorForLightMode
        case (.text, true): return .defaultForegroundColorForDarkMode
        case (.background, true): return .defaultBackgroundColorForDarkMode
        case (.cursor, true): return .defaultCursorColorForDarkMode
        case (.selection, true): return NSColor(srgbRed: 0x3F / 255.0, green: 0x63 / 255.0, blue: 0x8B / 255.0, alpha: 1)
        case (.flash, true): return .defaultFlashingBackgroundColorForDarkMode
        case (.comment, true): return .defaultCommentColorForDarkMode
        case (.command, true): return .defaultCommandColorForDarkMode
        case (.marker, true): return .defaultBraceColorForDarkMode
        case (.invisible, true): return .defaultInvisibleColorForDarkMode
        case (.highlightedBrace, true): return .defaultHighlightedBraceColorForDarkMode
        case (.enclosedContent, true): return .defaultEnclosedContentBackgroundColorForDarkMode
        case (.consoleText, true): return .defaultConsoleForegroundColorForDarkMode
        case (.consoleBackground, true): return .defaultConsoleBackgroundColorForDarkMode
        case (.fullwidthSymbol, _): return defaultColor(.text, dark: dark)
        case (.fullwidthBackground, _): return defaultColor(.background, dark: dark)
        }
    }

    static func components(of color: NSColor) -> [NSNumber]? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent].map { NSNumber(value: Double($0)) }
    }

    static func set(_ color: NSColor, for key: String, in theme: inout ThemeColors) {
        if let value = components(of: color) { theme[key] = value }
    }

    /// The settings added to themes with the selection color (TeXShop 6.00): copies made before have none of them.
    static let keysAddedWithSelection: Set<String> = ["EditorSelection", "EditorInsertionPointUsesSystemColor", "EditorSelectionUsesSystemColor"]

    /// Whether a copy of a bundled theme still has the bundled settings. The settings added with the selection color
    /// that the copy does not have yet do not count (earlier copies lack them, and TeX2img reads them as before); any
    /// other difference, a color of earlier versions missing included, does.
    static func sameSharedColors(_ copy: ThemeColors, _ bundled: ThemeColors) -> Bool {
        var bundled = bundled
        for key in keysAddedWithSelection where copy[key] == nil { bundled[key] = nil }
        return sameColors(copy, bundled)
    }

    /// Whether two themes show the same colors (titles are ignored).
    static func sameColors(_ a: ThemeColors, _ b: ThemeColors) -> Bool {
        var a = a, b = b
        a["Title"] = nil
        b["Title"] = nil
        return NSDictionary(dictionary: a).isEqual(to: b)
    }

    /// Whether two themes agree in every color TeX2img draws, and in the system color switches. Keys that only TeXShop
    /// uses, such as the expl3 colors, are ignored.
    /// A color whose system color switch is on in both comes back when the switch is turned off: the one stored, or, for a
    /// selection color that a theme does not store (an earlier copy), the color of the bundled theme of the same name
    /// (`bundled`), which turning the switch off gives it (the cursor gets no color then). An earlier copy and the new
    /// bundled theme are then the same, while a color of its own stored on either side counts.
    static func sameUsedColors(_ a: ThemeColors, _ b: ThemeColors, bundled: ThemeColors? = nil) -> Bool {
        ThemeSystemColor.roles.allSatisfy { ThemeSystemColor.uses($0, in: a) == ThemeSystemColor.uses($0, in: b) }
            && ThemeRole.allCases.allSatisfy { role in
                var x = components(a, key: role.key), y = components(b, key: role.key)
                if role == .selection, ThemeSystemColor.uses(role, in: a) && ThemeSystemColor.uses(role, in: b), let bundled {
                    x = x ?? components(bundled, key: role.key)
                    y = y ?? components(bundled, key: role.key)
                }
                return x == y
            }
    }

    /// Colors that TeXShop's update of its bundled colors (TSColorSupport.m) writes in fewer digits than the plists of
    /// TeXShop and TeX2img have: the brackets of SolarizedDark (update 3). Only these, as written, are the same color.
    static let texShopUpdateDigits: [(theme: String, key: String, texShop: [Double], tex2img: [Double])] =
        ["SyntaxMarkerParen", "SyntaxMarkerCurly", "SyntaxMarkerSquare"].map {
            ("SolarizedDark", $0, [0.165, 0.63, 0.596], [0.1650000065565109, 0.6299999952316284, 0.5960000157356262])
        }

    /// A theme with the colors TeXShop's update writes in fewer digits (texShopUpdateDigits) in the digits of TeX2img's
    /// plists: a copy TeXShop updated so is the same theme. The alpha is kept.
    static func withBundledUpdateDigits(_ colors: ThemeColors, theme: String) -> ThemeColors {
        var colors = colors
        for row in texShopUpdateDigits where row.theme == theme {
            guard let color = colors[row.key] as? [Any], color.count >= 3,
                  (0..<3).allSatisfy({ (color[$0] as? NSNumber)?.doubleValue == row.texShop[$0] }) else { continue }
            var updated = color
            for c in 0..<3 { updated[c] = NSNumber(value: row.tex2img[c]) }
            colors[row.key] = updated
        }
        return colors
    }

    /// The color drawn for a role: the system's while the theme's switch of the cursor or the selection is on, left
    /// dynamic so that each view draws it as its appearance and the system's settings have it; the theme's otherwise.
    static func drawnColor(_ role: ThemeRole, in theme: ThemeColors?, dark: Bool) -> NSColor {
        if role == .selection { return ThemeSystemColor.selectionColor(in: theme, dark: dark) }
        if ThemeSystemColor.uses(role, in: theme), let system = ThemeSystemColor.systemColor(role) { return system }
        return color(role, in: theme, dark: dark)
    }
}

/// The colors a theme lacks of text and what it is drawn on, chosen so that they read, as TeXShop 6.00 chooses them
/// (TSColorSupport opaqueColorForKey:fromDictionary:isWindowDark:). A theme of either kind can be used in a light or a
/// dark window, and its file may lack colors or have lost them. The colors that go together, as a chain of four places
/// (TeXShop's active line comes first; TeX2img has none), and the pairs next to each other in it that must read:
///   the source: EditorText on EditorBackground, EditorInsertionPoint on EditorBackground;
///   the output window: ConsoleText on ConsoleBackground.
/// The missing colors of a group are chosen together. Each may be the default color of the mode, that of the other mode,
/// white, black, one of 64 grays, or the opposite of one of the theme's own colors of the group. Of all the choices,
/// the one is taken whose pairs with a missing color read best, the weakest of them counted up to a contrast of 4.5
/// (WCAG); of the choices that read as well, the one nearest the default colors: the default of the mode first, then
/// that of the other mode, then white or black, then the nearest of the others. When none of these makes all the pairs
/// read, grays of any lightness are tried. The theme file is not changed; every view and the Settings wells ask here.
enum ThemePairs {
    static let chains: [[ThemeRole?]] = [[nil, .text, .background, .cursor], [nil, .consoleText, .consoleBackground, nil]]

    private static let lock = NSLock()
    private static var chosen: [String: [NSColor]] = [:]

    /// The color drawn for a role the theme lacks, or nil when the role is not in a group.
    static func missingColor(_ role: ThemeRole, in theme: ThemeColors?, dark: Bool) -> NSColor? {
        guard let chain = chains.first(where: { $0.contains(role) }), let place = chain.firstIndex(of: role) else { return nil }
        // The choice depends only on the group, the theme's colors of the group and the mode: it is made once for them.
        let signature = "\(dark) \(chain[1]?.key ?? "") " + chain.map { role -> String in
            guard let role, let theme, let components = ThemePalette.components(theme, key: role.key) else { return "-" }
            return "\(components)"
        }.joined(separator: " ")
        lock.lock()
        if let known = chosen[signature] { lock.unlock(); return known[place] }
        lock.unlock()
        let result = choose(chain, in: theme, dark: dark)
        lock.lock()
        if chosen.count > 256 { chosen.removeAll() }
        chosen[signature] = result
        lock.unlock()
        return result[place]
    }

    /// The relative luminance of a color (sRGB, WCAG).
    static func luminance(_ color: NSColor) -> Double {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0 }
        let c = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { component -> Double in
            let v = Double(component)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func choose(_ chain: [ThemeRole?], in theme: ThemeColors?, dark: Bool) -> [NSColor] {
        let own: [NSColor?] = chain.map { role in role.flatMap { ThemePalette.color(theme, key: $0.key) } }
        // The theme's own colors of the group, and their opposites.
        let opposites = own.compactMap { $0?.usingColorSpace(.sRGB) }.map {
            NSColor(srgbRed: 1 - $0.redComponent, green: 1 - $0.greenComponent, blue: 1 - $0.blueComponent, alpha: 1)
        }
        // For each place of the chain: no role (absent), the theme's own color (one choice), or the choices with their cost.
        var choices: [[NSColor]] = [], costs: [[Double]] = []
        var missing = [false, false, false, false]
        for k in 0..<4 {
            guard let role = chain[k] else { choices.append([]); costs.append([]); continue }
            if let mine = own[k] { choices.append([mine]); costs.append([0]); continue }
            missing[k] = true
            let mine = ThemePalette.defaultColor(role, dark: dark)
            var list = [mine, ThemePalette.defaultColor(role, dark: !dark),
                        NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)]
            var cost: [Double] = [0, 10, 20, 20]
            let origin = mine.usingColorSpace(.sRGB) ?? mine
            let grays = (0..<64).map { NSColor(srgbRed: Double($0) / 63, green: Double($0) / 63, blue: Double($0) / 63, alpha: 1) }
            for other in opposites + grays {
                let rgb = other.usingColorSpace(.sRGB) ?? other
                let dr = Double(rgb.redComponent - origin.redComponent), dg = Double(rgb.greenComponent - origin.greenComponent)
                let db = Double(rgb.blueComponent - origin.blueComponent)
                list.append(other)
                cost.append(30 + (dr * dr + dg * dg + db * db).squareRoot())
            }
            choices.append(list)
            costs.append(cost)
        }
        let n = choices.map(\.count)
        let lum = choices.map { $0.map(luminance) }
        // The score of a pair: its contrast up to 4.5; a pair of two of the theme's own colors does not count.
        func score(_ a: Int, _ i: Int, _ b: Int, _ j: Int) -> Double {
            if n[a] == 0 || n[b] == 0 || (!missing[a] && !missing[b]) { return 4.5 }
            let x = lum[a][i], y = lum[b][j]
            return min(4.5, (max(x, y) + 0.05) / (min(x, y) + 0.05))
        }
        // The chain 0-1-2-3: for a text (1) and a background (2), the best active line (0) and cursor (3) are found on
        // their own. First the best score; then the cheapest choice that reaches it.
        let n0 = max(n[0], 1), n3 = max(n[3], 1)
        let bestLine = (0..<n[1]).map { t in (0..<n0).map { score(0, $0, 1, t) }.max() ?? 0 }
        let bestCursor = (0..<n[2]).map { bg in (0..<n3).map { score(2, bg, 3, $0) }.max() ?? 0 }
        var best = -1.0
        for t in 0..<n[1] { for bg in 0..<n[2] { best = max(best, min(score(1, t, 2, bg), bestLine[t], bestCursor[bg])) } }
        var cheapest = Double.infinity
        var pick = [0, 0, 0, 0]
        for t in 0..<n[1] {
            for bg in 0..<n[2] {
                if min(score(1, t, 2, bg), bestLine[t], bestCursor[bg]) < best - 1e-9 { continue }
                var lineCost = Double.infinity, cursorCost = Double.infinity, line = 0, cursor = 0
                for e in 0..<n0 where score(0, e, 1, t) >= best - 1e-9 && (n[0] == 0 ? 0 : costs[0][e]) < lineCost {
                    lineCost = n[0] == 0 ? 0 : costs[0][e]
                    line = e
                }
                for c in 0..<n3 where score(2, bg, 3, c) >= best - 1e-9 && (n[3] == 0 ? 0 : costs[3][c]) < cursorCost {
                    cursorCost = n[3] == 0 ? 0 : costs[3][c]
                    cursor = c
                }
                let total = costs[1][t] + costs[2][bg] + lineCost + cursorCost
                if total < cheapest - 1e-9 {
                    cheapest = total
                    pick = [line, t, bg, cursor]
                }
            }
        }
        var gray: [NSColor?] = [nil, nil, nil, nil]
        if best < 4.5 - 1e-9 {
            gray = graysForChain(present: n.map { $0 > 0 }, missing: missing,
                                 point: (0..<4).map { n[$0] > 0 ? log(lum[$0][missing[$0] ? 0 : pick[$0]] + 0.05) : 0 })
        }
        return (0..<4).map { k in gray[k] ?? (n[k] > 0 ? choices[k][pick[k]] : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)) }
    }

    /// When no choice makes all the pairs read, grays of any lightness are tried. The chain is solved in the lightness
    /// x = ln(L + 0.05), where a pair reads when its two x are at least ln(4.5) apart: going along the chain, each place
    /// keeps the set of x (intervals) for which the places before it can still be chosen, then the x are picked back from
    /// the end, each nearest the default color (`point`, also the x of the theme's own colors). If even that cannot make
    /// all the pairs read, the text comes first: the pairs of text read if they can, else they read as well as they can,
    /// and the cursor on the background reads as well as it can besides (the greatest contrasts are found by halving).
    private static func graysForChain(present: [Bool], missing: [Bool], point: [Double]) -> [NSColor?] {
        let low = log(0.05), high = log(1.05)
        // For the distances of the text pairs and of the cursor pair: the x of each place, or nil when there are none.
        func solve(_ textDistance: Double, _ cursorDistance: Double) -> [Double]? {
            var sets: [[(Double, Double)]] = [[], [], [], []]
            var previous = -1
            for k in 0..<4 where present[k] {
                // The place's own x.
                let a = missing[k] ? low : point[k], b = missing[k] ? high : point[k]
                var pieces = [(a, b)]
                if previous >= 0 && (missing[k] || missing[previous]) {
                    // x at least d from some x of the previous place: x <= max - d, or x >= min + d.
                    let d = k == 3 ? cursorDistance : textDistance
                    let least = sets[previous][0].0, most = sets[previous][sets[previous].count - 1].1
                    pieces = [(a, min(b, most - d)), (max(a, least + d), b)]
                }
                for piece in pieces where piece.0 <= piece.1 {
                    // Pieces in order and not overlapping.
                    if let last = sets[k].last, piece.0 <= last.1 {
                        sets[k][sets[k].count - 1].1 = max(last.1, piece.1)
                    } else {
                        sets[k].append(piece)
                    }
                }
                if sets[k].isEmpty { return nil }
                previous = k
            }
            // Back from the end: each x nearest the place's default color, far enough from the next one.
            var x = [0.0, 0.0, 0.0, 0.0]
            var next = -1
            for k in stride(from: 3, through: 0, by: -1) where present[k] {
                var chosenX = Double.nan, distance = Double.infinity
                for interval in sets[k] {
                    var ranges = [interval]
                    if next >= 0 && (missing[k] || missing[next]) {
                        let d = next == 3 ? cursorDistance : textDistance
                        ranges = [(interval.0, min(interval.1, x[next] - d)), (max(interval.0, x[next] + d), interval.1)]
                    }
                    for range in ranges where range.0 <= range.1 {
                        // Nearest the default color, but inside the range by up to 0.001, so that the pairs keep what
                        // margin they can: a thin range gives its middle.
                        let inside = min(1e-3, (range.1 - range.0) / 2)
                        let candidate = min(max(point[k], range.0 + inside), range.1 - inside)
                        if abs(candidate - point[k]) < distance {
                            distance = abs(candidate - point[k])
                            chosenX = candidate
                        }
                    }
                }
                if chosenX.isNaN { return nil }
                x[k] = chosenX
                next = k
            }
            return x
        }
        // The gray of lightness exp(x) - 0.05 (sRGB).
        func grayOf(_ value: Double) -> NSColor {
            let l = min(1, max(0, exp(value) - 0.05))
            let v = l <= 0.03928 / 12.92 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055
            return NSColor(srgbRed: v, green: v, blue: v, alpha: 1)
        }
        // Whether the grays for x, made into colors, let every pair with a missing color read.
        func reads(_ values: [Double]) -> Bool {
            let drawn = (0..<4).map { k in present[k] ? (missing[k] ? luminance(grayOf(values[k])) : exp(point[k]) - 0.05) : 0 }
            for k in 1..<4 where present[k - 1] && present[k] && (missing[k - 1] || missing[k]) {
                if (max(drawn[k - 1], drawn[k]) + 0.05) / (min(drawn[k - 1], drawn[k]) + 0.05) < 4.5 { return false }
            }
            return true
        }
        // The greatest distance for which test(distance) holds, by halving.
        func greatest(_ test: (Double) -> Bool) -> Double {
            var reached = 0.0, unreached = log(21.0) + 1e-6
            for _ in 0..<50 {
                let middle = (reached + unreached) / 2
                if test(middle) { reached = middle } else { unreached = middle }
            }
            return reached
        }
        // Exactly 4.5: the margin comes from choosing inside the ranges (above).
        let enough = log(4.5)
        var x = solve(enough, enough)
        if let found = x, !reads(found) { x = nil }
        if x == nil {
            let text = solve(enough, 0) != nil ? enough : greatest { solve($0, 0) != nil }
            let cursor = greatest { solve(text, $0) != nil }
            x = solve(text, cursor)
        }
        guard let x else { return [nil, nil, nil, nil] }
        return (0..<4).map { present[$0] && missing[$0] ? grayOf(x[$0]) : nil }
    }
}

/// The switches "Use system color" of the cursor and the selection (TeXShop 6.00's TSThemeSystemColor.h): a theme keeps
/// its own color while the switch is on. A theme without the switch, or with anything but a number in its place, shows
/// what TeX2img drew before there were switches: the theme's cursor color and the system's selection color.
enum ThemeSystemColor {
    static let roles: [ThemeRole] = [.cursor, .selection]

    static func key(_ role: ThemeRole) -> String? {
        switch role {
        case .cursor: return "EditorInsertionPointUsesSystemColor"
        case .selection: return "EditorSelectionUsesSystemColor"
        default: return nil
        }
    }

    static func uses(_ role: ThemeRole, in theme: ThemeColors?) -> Bool {
        guard let key = key(role) else { return false }
        if let number = theme?[key] as? NSNumber { return number.boolValue }
        return role == .selection
    }

    static func systemColor(_ role: ThemeRole) -> NSColor? {
        switch role {
        // Before macOS 14 a text view draws its cursor in the text color unless it is given another.
        case .cursor:
            if #available(macOS 14.0, *) { return .textInsertionPointColor }
            return .textColor
        case .selection: return .selectedTextBackgroundColor
        default: return nil
        }
    }

    /// The system's selection as a dark window draws it. A dark theme that takes the system's selection is given it in a
    /// light window, with the selected text in white as in a dark window: in the light selection of a light window, where
    /// AppKit leaves the text its own colors, the light text of a dark theme could not be read (TeXShop fc5611fc2).
    static var darkSystemSelectionColor: NSColor {
        resolved(.selectedTextBackgroundColor, in: NSAppearance(named: .darkAqua)) ?? .selectedTextBackgroundColor
    }

    /// The selection drawn for a theme in a window: its own color while the switch is off; the system's while it is on,
    /// but for a dark theme (whose background is dark) in a light window the system's selection of a dark window
    /// (darkSystemSelectionColor), drawn with white text as there. A light theme in a dark window keeps the system's:
    /// AppKit draws the selected text in white there (TeXShop 6.00's selectionColorFromDictionary).
    static func selectionColor(in theme: ThemeColors?, dark: Bool) -> NSColor {
        guard uses(.selection, in: theme) else { return ThemePalette.color(.selection, in: theme, dark: dark) }
        if !dark, theme?[ThemeRole.background.key] != nil {
            let lightness = luminance(ThemePalette.color(.background, in: theme, dark: dark))
            if lightness >= 0 && lightness < 0.18 { return darkSystemSelectionColor }
        }
        return .selectedTextBackgroundColor
    }

    /// A color as it is drawn in an appearance (nil: the current one), in sRGB.
    static func resolved(_ color: NSColor?, in appearance: NSAppearance?) -> NSColor? {
        guard let color else { return nil }
        guard let appearance else { return color.usingColorSpace(.sRGB) }
        var result: NSColor?
        appearance.performAsCurrentDrawingAppearance { result = color.usingColorSpace(.sRGB) }
        return result
    }

    /// The relative luminance of a color as WCAG defines it, from 0 (black) to 1 (white); -1 for a color that has no red,
    /// green and blue.
    static func luminance(_ color: NSColor?) -> Double {
        guard let rgb = color?.usingColorSpace(.sRGB) else { return -1 }
        let c = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { v -> Double in
            let v = Double(v)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    /// The contrast of two colors as WCAG defines it, from 1 to 21; 0 for a color that has no red, green and blue.
    static func contrast(_ one: NSColor?, _ other: NSColor?) -> Double {
        let a = luminance(one), b = luminance(other)
        guard a >= 0, b >= 0 else { return 0 }
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Gives a text view its selection color, each time the theme's colors are applied: the system's included, so that
    /// a view whose theme turns the switch on again draws the system's, not the color it had. Under the theme's own color
    /// the text keeps the colors of the theme, which are chosen for it; under the system's, the system's selected text
    /// color (white in a dark window), as before; under the system's selection of a dark window that a dark theme takes
    /// in a light window, the white selected text of a dark window. Otherwise a light selection of a theme drew white text
    /// in a dark window (TeXShop 6.00).
    static func setSelectionColor(_ color: NSColor, of view: NSTextView) {
        var attributes = view.selectedTextAttributes
        let system = color == NSColor.selectedTextBackgroundColor
        attributes[.backgroundColor] = system ? NSColor.selectedTextBackgroundColor : color
        if system {
            attributes[.foregroundColor] = NSColor.selectedTextColor
        } else if color == darkSystemSelectionColor {
            attributes[.foregroundColor] = resolved(.selectedTextColor, in: NSAppearance(named: .darkAqua)) ?? NSColor.white
        } else {
            attributes[.foregroundColor] = nil
        }
        view.selectedTextAttributes = attributes
    }

    // MARK: The selection of a view not in use (TeXShop 6.00's TSThemeInactiveSelectionAppearance)

    /// The selection of a text view that is not the one in use (its window is not key, or another view of the window has
    /// the keyboard). AppKit fills it with a gray of its own, a light one in a light window and a dark one in a dark
    /// window, whatever selection color the view has. A theme may be used in a window of the other kind, a dark theme in
    /// Light Mode: its light text could not be read on the light gray. The selection is then drawn as a window of the
    /// theme's kind draws it: in its gray, and the selected text in the color that window gives it (white under the
    /// system's selection, where the view has the keyboard of its window). The kind of the theme is that of its text on
    /// its ground: dark where the text is the lighter. `themeText` is the text color the theme gave the view; without
    /// it, the view's text color. The appearance of that window, or nil where the selection is drawn as AppKit draws it:
    /// where the theme is of the window's kind, where the view draws no ground, and where the selected text is drawn in a
    /// color of the selection that reads better on the window's gray (white, in a dark window).
    static func inactiveSelectionAppearance(of view: NSTextView?, themeText: NSColor?) -> NSAppearance? {
        guard let view else { return nil }
        let appearance = view.effectiveAppearance
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let other = NSAppearance(named: dark ? .aqua : .darkAqua), let text = themeText ?? view.textColor,
              view.drawsBackground else { return nil }
        let background = view.backgroundColor
        // AppKit draws the selected text in the color the view's selection gives it only in the view that has the keyboard
        // of its window, and the system's selected text color only in a dark window.
        var selected = view.window?.firstResponder === view ? view.selectedTextAttributes[.foregroundColor] as? NSColor : nil
        if let color = selected, !dark, color == NSColor.selectedTextColor { selected = nil }
        let gray = NSColor.unemphasizedSelectedContentBackgroundColor
        guard let here = resolved(gray, in: appearance), let there = resolved(gray, in: other),
              let textHere = resolved(text, in: appearance), background.alphaComponent > 0,
              let groundHere = resolved(background, in: appearance) else { return nil }
        if let selectedHere = resolved(selected, in: appearance) {
            return contrast(selectedHere, there) > contrast(selectedHere, here) ? other : nil
        }
        let themeDark = luminance(textHere) > luminance(groundHere)
        return themeDark == dark ? nil : other
    }

    /// The ground the layout manager of a view fills: the gray of inactiveSelectionAppearance for the selection of a view
    /// not in use (AppKit's gray, unemphasizedSelectedContentBackgroundColor); any other ground as it is.
    static func inactiveSelectionColor(of view: NSTextView?, themeText: NSColor?, color: NSColor) -> NSColor {
        guard color == NSColor.unemphasizedSelectedContentBackgroundColor,
              let appearance = inactiveSelectionAppearance(of: view, themeText: themeText) else { return color }
        return resolved(color, in: appearance) ?? color
    }

    /// The color the selected glyphs of a view not in use are drawn in when its selection is drawn as a window of
    /// `appearance` draws it: there, the color of the view's selection where the view has the keyboard of its window
    /// (white under the system's selection, `appearance` being dark); nil where each character keeps its own, and where
    /// there is no such window.
    static func inactiveSelectedTextColor(of view: NSTextView?, appearance: NSAppearance?) -> NSColor? {
        guard let view, let appearance, view.window?.firstResponder === view,
              let selected = view.selectedTextAttributes[.foregroundColor] as? NSColor else { return nil }
        return resolved(selected, in: appearance)
    }

    /// Fills the grounds of the layout manager of a view, the selection when the view is not in use in the gray of
    /// inactiveSelectionColor; `fill` is the layout manager's own filling, with the color to fill. The color given is
    /// already the one of the drawing, and is again on return. The appearance whose gray it filled, or nil.
    static func fillBackground(of view: NSTextView?, themeText: NSColor?, color: NSColor, fill: (NSColor) -> Void) -> NSAppearance? {
        let ground = inactiveSelectionColor(of: view, themeText: themeText, color: color)
        guard ground !== color else {
            fill(color)
            return nil
        }
        ground.setFill()
        fill(ground)
        color.setFill()
        return inactiveSelectionAppearance(of: view, themeText: themeText)
    }

    /// The index of the first of the selected ranges (in order, apart from each other, as a text view keeps them) that ends
    /// after a character, or the count of the ranges. Only the ranges looked at are read.
    static func firstSelection(after location: Int, in ranges: [NSValue]) -> Int {
        var low = 0, high = ranges.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(ranges[middle].rangeValue) <= location { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Draws a range of glyphs in parts, in order: `draw` is given each part and whether it is selected in the view. The
    /// glyphs drawn as one (a ligature, a character with its combining marks) are never in two parts, as each part would
    /// draw all of them: they are selected where their first character is, the one whose colors AppKit draws them in (a
    /// ligature of which only a later character is selected is not). Only the selected ranges within the characters of
    /// the glyphs are read (TeXShop 273c6258a, dad0bc1f5).
    static func drawBySelection(_ manager: NSLayoutManager, view: NSTextView?, glyphs: NSRange, draw: (NSRange, Bool) -> Void) {
        guard glyphs.length > 0 else { return }
        var at = glyphs.location
        let end = NSMaxRange(glyphs)
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let ranges = view?.selectedRanges ?? []
        var index = firstSelection(after: characters.location, in: ranges)
        while index < ranges.count {
            let selected = ranges[index].rangeValue
            index += 1
            if selected.location >= NSMaxRange(characters) { break }
            if selected.length == 0 { continue }
            // The glyphs of the selected characters, all the glyphs drawn as one with them: the first of these may begin
            // with a character before the selection.
            let shown = manager.glyphRange(forCharacterRange: selected, actualCharacterRange: nil)
            var first = max(shown.location, at)
            let last = min(NSMaxRange(shown), end)
            guard first < last else { continue }
            var cluster = NSRange(location: first, length: 1)
            let character = manager.characterRange(forGlyphRange: cluster, actualGlyphRange: &cluster).location
            first = character < selected.location ? NSMaxRange(cluster) : max(cluster.location, at)
            guard first < last else { continue }
            if first > at { draw(NSRange(location: at, length: first - at), false) }
            draw(NSRange(location: first, length: last - first), true)
            at = last
        }
        if end > at { draw(NSRange(location: at, length: end - at), false) }
    }
}

/// The selected light and dark themes, read once and refreshed when a theme file is saved.
final class ThemeLibrary {
    static let shared = ThemeLibrary(store: ThemeStore(directory: ThemeStore.userDirectory))

    let store: ThemeStore
    let bundledDirectory: URL?
    private var cache: [String: ThemeColors] = [:]
    /// The themes asked for that could not be read: what was drawn for them is the default theme's.
    private var missing: Set<String> = []

    init(store: ThemeStore, bundledDirectory: URL? = ThemeStore.bundledDirectory) {
        self.store = store
        self.bundledDirectory = bundledDirectory
    }

    /// Installs the bundled themes, and once gives earlier copies of them the colors of later versions.
    func prepare(defaults: UserDefaults = .standard) {
        store.installBundledThemes(from: ThemeStore.bundledDirectory)
        let update = defaults.integer(forKey: ThemeStore.bundledColorsUpdateKey)
        let done = store.updateBundledThemeColors(after: update)
        if done != update { defaults.set(done, forKey: ThemeStore.bundledColorsUpdateKey) }
        invalidate()
    }

    func colors(title: String) -> ThemeColors? {
        if let cached = cache[title] { return cached }
        guard let colors = load(title: title) else { missing.insert(title); return nil }
        missing.remove(title)
        cache[title] = colors
        return colors
    }

    /// The colors of a theme as they are now. A damaged copy of a bundled theme is read from the bundled one until the
    /// next launch repairs it, and so is a missing one until it is put back; a theme of the user's own with the name of
    /// one of TeX2img's is not.
    private func load(title: String) -> ThemeColors? {
        // A missing one too, while it cannot be put back (TeXShop's initializeColors).
        let bundled = (store.isDamaged(title: title) || store.existingTitle(for: title) == nil) && !store.isUsersOwn(title)
            ? bundledDirectory.flatMap { ThemeStore(directory: $0).read(title: title) } : nil
        return store.read(title: title) ?? bundled
    }

    /// Coming back to TeX2img: theme files may have been changed or deleted meanwhile, as in the Finder (TeXShop 6.00). A
    /// missing theme in use (`titles`) that comes with TeX2img is put back from TeX2img's copy, as TeX2img puts back its
    /// default themes. The themes read before are compared with what their files give now (for a damaged copy of a
    /// bundled theme, the bundled one), and those that could not be read are looked for again; when any differs, all
    /// are read again. True then: what is drawn may have changed.
    func refreshAfterActivation(using titles: [String]) -> Bool {
        var changed = false
        for title in titles where store.restoreMissingBundledTheme(title, from: bundledDirectory) { changed = true }
        for (title, before) in cache {
            guard let now = load(title: title), NSDictionary(dictionary: now).isEqual(to: before) else { changed = true; break }
        }
        if !changed { changed = missing.contains { load(title: $0) != nil } }
        if changed { invalidate() }
        return changed
    }

    func invalidate(title: String? = nil) {
        if let title {
            cache[title] = nil
            missing.remove(title)
        } else {
            cache.removeAll()
            missing.removeAll()
        }
    }

    /// Attributes for fullwidth letters, digits and symbols, or nil when the theme does not color them.
    /// A transparent background adds none.
    func fullwidthAttributes(lightTitle: String?, darkTitle: String?, dark: Bool) -> [NSAttributedString.Key: Any]? {
        let title = (dark ? darkTitle : lightTitle) ?? (dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle)
        let theme = colors(title: title) ?? colors(title: dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle)
        return Self.fullwidthAttributes(of: theme)
    }

    /// The attributes of fullwidth letters, digits and symbols in a theme, or nil when it does not color them (the sample
    /// of a theme in Settings is given them too).
    static func fullwidthAttributes(of theme: ThemeColors?) -> [NSAttributedString.Key: Any]? {
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let text = ThemePalette.color(theme, key: ThemeRole.fullwidthSymbol.key) { attributes[.foregroundColor] = text.withAlphaComponent(1) }
        if let background = ThemePalette.color(theme, key: ThemeRole.fullwidthBackground.key), background.alphaComponent > 0 {
            attributes[.backgroundColor] = background
        }
        return attributes.isEmpty ? nil : attributes
    }

    static func isHighlightedFullwidthCharacter(_ c: unichar) -> Bool {
        (0xFF01...0xFF0B).contains(c) || c == 0xFF0D || (0xFF0F...0xFF5D).contains(c) || c == 0x2212
    }

    /// Falls back to the default theme of the mode when the selected file cannot be read. The cursor and the selection
    /// follow the theme's system color switches (ThemePalette.drawnColor).
    func color(_ role: ThemeRole, lightTitle: String?, darkTitle: String?, dark: Bool) -> NSColor {
        let title = (dark ? darkTitle : lightTitle) ?? (dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle)
        let theme = colors(title: title) ?? colors(title: dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle)
        return ThemePalette.drawnColor(role, in: theme, dark: dark)
    }
}
