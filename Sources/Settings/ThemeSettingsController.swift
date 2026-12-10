import AppKit

/// The Themes category (identifier "Appearance"): choosing the light and dark themes and editing theme files.
/// Follows TeXShop's theme settings (TSPreferences-Color): a color change is written to the edited theme file at once
/// (the changes of one drag in the color panel together). The themes are listed as in TeXShop 6.00 (TSSettingsThemeList):
/// ＋, − and the actions menu under the list, and the same actions in each row's contextual menu. A theme that comes with
/// TeX2img cannot be renamed or deleted; one whose colors differ from TeX2img's copy can be restored. The eye at the end of
/// a row, or the Space bar for the selected row, shows a sample of the theme beside the row (ThemeSamplePreview) and closes
/// it again; Escape closes it too. (A space in a name being typed to select its row is part of the name.) The sample shows
/// what the theme's file holds when it is opened; a theme whose file has another name now, or cannot be read, shows none.
/// While the sample is shown it follows the selection, brought into view by the keys that move it. When the list, or the
/// pane around it, scrolls, the sample moves with its row as it is, and closes when the row has left the view. It closes
/// when TeX2img is left and when the window closes or is minimized, when a name is edited, and when the list is read again.
final class ThemeSettingsController: NSObject {
    let library: ThemeLibrary
    let lightPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let darkPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    /// The list of themes and the bar under it.
    let themeTable = ThemeListTable()
    private(set) var addButton: NSButton!
    private(set) var removeButton: NSButton!
    let actionsButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let contextMenu = NSMenu()
    private(set) var listView: NSView!
    /// The themes of the list, and the one whose colors the wells show.
    private(set) var listTitles: [String] = []
    private(set) var editingTitle: String?
    private var reloadingList = false
    private(set) var wells: [ThemeRole: NSColorWell] = [:]
    /// "Use system color" under the wells of the cursor and the selection (ThemeSystemColor).
    private(set) var systemColorSwitches: [ThemeRole: NSButton] = [:]
    private var editingColors: ThemeColors?
    /// Colors changed in the color panel and not yet written: a drag in the panel changes the color many times
    /// a second, and each write rereads and recolors the source.
    private var pendingColors: [ThemeRole: NSColor] = [:]
    private var pendingTitle: String?
    private static let saveDelay: TimeInterval = 0.2
    private static let visibleRows = 8, rowHeight: CGFloat = 24
    private var colorLabels: [SettingsLabel] = []
    /// The narrowest pane that shows the three columns of colors, known once the groups are made.
    private(set) var minimumPaneWidth: CGFloat = 0

    /// How the source shows text with a theme, for the sample of a theme; with it, each row of the list has an eye.
    var sampleSettings: (() -> ThemeSampleSettings?)?
    /// The sample of a theme shown beside its row.
    let preview = ThemeSamplePreview()
    /// While the table handles a key, the sample waits: the key may change the selection and scroll the list, in either
    /// order, and the sample is placed once both are done.
    private var handlingKey = false
    /// The row selected and where the list was scrolled to before the table handled the key.
    private var rowBeforeKey = -1
    private var scrollOriginBeforeKey = NSPoint.zero
    /// The press of the Space bar the table is handling, and whether it went into a name being typed to select its row.
    fileprivate var spaceBeingHandled: NSEvent?
    private var typedNameTookSpace = false
    /// Where the list was scrolled to when the sample was placed or last moved with its row.
    private var previewScrollOrigin = NSPoint.zero
    /// The clip views around the list (Settings scrolls its pane), and where they were scrolled to when the sample was
    /// placed or last moved with its row.
    private var outerClips: [NSClipView] = []
    private var outerOriginsAtPreview: [NSPoint] = []
    /// The theme that the name just taken from the list renamed, and its new name; whether the name could not be taken.
    private var renamedFrom: String?, renamedTo: String?
    private var renameFailed = false
    /// While the list scrolls to bring a row into view for the sample.
    private var placingSample = false

    /// Called after the selected themes or the colors of a selected theme change.
    var colorsChanged: (() -> Void)?
    /// The themes were read again: the editors take their colors if they are not those they were given last.
    var colorsMayHaveChanged: (() -> Void)?
    /// The themes are being read again because TeX2img is active again; the editors compare their colors once, after.
    private var readingAfterActivation = false

    /// Tells the editors that the colors of a theme in use changed; while the themes are read again because TeX2img is
    /// active again, they compare their colors once at the end instead.
    private func tellColorsChanged() {
        if !readingAfterActivation { colorsChanged?() }
    }
    /// Called after a theme is renamed in the list: the saved profiles that name it follow.
    var themeRenamed: ((_ old: String, _ new: String) -> Void)?
    weak var window: NSWindow?

    var lightTitle: String { heldLight ?? lightPopup.titleOfSelectedItem ?? ThemeStore.defaultLightTitle }
    var darkTitle: String { heldDark ?? darkPopup.titleOfSelectedItem ?? ThemeStore.defaultDarkTitle }
    /// The theme of Light or Dark Mode that stays chosen while it is not in the menu, since whether it is gone cannot be
    /// told now (select(light:dark:)); TeX2img's default of the mode is drawn meanwhile.
    private var heldLight: String?, heldDark: String?

    init(library: ThemeLibrary) {
        self.library = library
        super.init()
        for popup in [lightPopup, darkPopup] {
            popup.target = self
            popup.action = #selector(themeSelectionChanged(_:))
        }
        for role in ThemeRole.allCases {
            let well = SettingsUI.makeColorWell(target: self, action: #selector(colorChanged(_:)))
            if #available(macOS 14.0, *) { well.supportsAlpha = role.usesOpacity }
            wells[role] = well
        }
        for role in ThemeSystemColor.roles {
            systemColorSwitches[role] = SettingsUI.makeColorSwitch(NSLocalizedString("Use system color", comment: ""),
                                                                    target: self, action: #selector(systemColorSwitchChanged(_:)))
        }
        buildList()
        reloadThemeMenus()
        // The accent or highlight color changed in System Settings: the wells of the switches that are on show it.
        NotificationCenter.default.addObserver(self, selector: #selector(systemColorsChanged(_:)),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(savePendingColors),
                                               name: NSApplication.willTerminateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(themesMayHaveChangedOutside),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        // The sample shows what the theme's file held when it was opened. It closes when TeX2img or the window is left: a
        // theme may be changed elsewhere then, and opened again it is read again.
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidResignActive(_:)),
                                               name: NSApplication.didResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillGoAway(_:)), name: NSWindow.willCloseNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillGoAway(_:)), name: NSWindow.willMiniaturizeNotification, object: nil)
        // A sample that scrolls has the scrollers of when it was opened, and its size with them: it closes when they change.
        NotificationCenter.default.addObserver(self, selector: #selector(scrollerStyleDidChange(_:)),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        preview.close()
    }

    @objc private func applicationDidResignActive(_ notification: Notification) {
        preview.close()
    }

    @objc private func scrollerStyleDidChange(_ notification: Notification) {
        preview.close()
    }

    @objc private func windowWillGoAway(_ notification: Notification) {
        guard let window = themeTable.window, notification.object as? NSWindow === window else { return }
        preview.close()
    }

    // MARK: Groups

    func groups() -> [NSView] {
        let themes = SettingsUI.group(NSLocalizedString("Theme", comment: ""), [
            SettingsUI.row(NSLocalizedString("Theme in Light Mode", comment: ""), lightPopup),
            SettingsUI.row(NSLocalizedString("Theme in Dark Mode", comment: ""), darkPopup),
        ])
        // The list takes the width of the card; the colors below edit the theme chosen in it.
        let listRow = SettingsUI.contentRow(listView, searchTitle: [
            NSLocalizedString("New Theme", comment: ""), NSLocalizedString("Duplicate", comment: ""),
            NSLocalizedString("Rename", comment: ""), NSLocalizedString("Restore", comment: ""),
            NSLocalizedString("Delete", comment: ""), NSLocalizedString("Move to Trash", comment: ""),
            NSLocalizedString("Export…", comment: ""), NSLocalizedString("Import…", comment: ""),
            NSLocalizedString("Show in Finder", comment: ""), NSLocalizedString("Import from TeXShop", comment: ""),
            NSLocalizedString("Quick Look", comment: ""),
        ].joined(separator: "\n"))
        listView.trailingAnchor.constraint(equalTo: listRow.trailingAnchor, constant: -12).isActive = true
        let editing = SettingsUI.group(NSLocalizedString("Editing Themes", comment: ""), [listRow])
        let colorGroups: [(String, [(ThemeRole, String)])] = [
            // The cursor and the selection, with their switches, on the second row together.
            (NSLocalizedString("Colors: Source", comment: ""), [
                (.text, NSLocalizedString("Text", comment: "")),
                (.background, NSLocalizedString("Background", comment: "")),
                (.flash, NSLocalizedString("Flashing Background", comment: "")),
                (.cursor, NSLocalizedString("Cursor", comment: "")),
                (.selection, NSLocalizedString("Selection", comment: "")),
            ]),
            (NSLocalizedString("Colors: Syntax Highlighting", comment: ""), [
                (.comment, NSLocalizedString("% Comment", comment: "")),
                (.command, NSLocalizedString("\\command", comment: "")),
                (.marker, NSLocalizedString("{ } and $", comment: "")),
            ]),
            (NSLocalizedString("Colors: Highlighting", comment: ""), [
                (.highlightedBrace, NSLocalizedString("Highlighted Brackets", comment: "")),
                (.enclosedContent, NSLocalizedString("Enclosed Contents", comment: "")),
                (.invisible, NSLocalizedString("Invisible Characters", comment: "")),
                (.fullwidthSymbol, NSLocalizedString("Fullwidth Letters and Symbols", comment: "")),
                (.fullwidthBackground, NSLocalizedString("Fullwidth Letters and Symbols Background", comment: "")),
            ]),
            (NSLocalizedString("Colors: Output Window", comment: ""), [
                (.consoleText, NSLocalizedString("Text", comment: "")),
                (.consoleBackground, NSLocalizedString("Background", comment: "")),
            ]),
        ]
        // The columns line up from group to group: as wide as the longest name that does not take the empty columns
        // after it.
        let names = colorGroups.flatMap { _, items in
            items.enumerated().filter { !SettingsUI.colorItemIsMerged($0.offset, count: items.count) }.map(\.element.1)
        }
        // A switch in a column of its own (the cursor's) must fit the column too.
        let switchWidth = systemColorSwitches.values.map { ceil($0.intrinsicContentSize.width) }.max() ?? 0
        let columnWidth = max(SettingsUI.colorColumnWidth(names), switchWidth)
        minimumPaneWidth = ceil(SettingsUI.colorGridWidth(columnWidth: columnWidth) + SettingsUI.paneContentInsets)
        let switchTitle = NSLocalizedString("Use system color", comment: "")
        return [themes, editing] + colorGroups.map { title, items in
            var switches: [Int: NSButton] = [:]
            for (index, item) in items.enumerated() { switches[index] = systemColorSwitches[item.0] }
            let (grid, labels) = SettingsUI.colorGrid(items.map { (wells[$0.0]!, $0.1) }, columnWidth: columnWidth, switches: switches)
            colorLabels += labels
            let names = items.map(\.1) + (switches.isEmpty ? [] : [switchTitle])
            let row = SettingsUI.contentRow(grid, searchTitle: names.joined(separator: "\n"))
            return SettingsUI.group(title, [row])
        }
    }

    // MARK: Selection

    func reloadThemeMenus() {
        savePendingColors()
        library.invalidate()
        let titles = library.store.titles()
        let light = lightTitle, dark = darkTitle
        for popup in [lightPopup, darkPopup] {
            popup.removeAllItems()
            popup.addItems(withTitles: titles)
        }
        select(light: light, dark: dark)
        if let editing = editingTitle, !titles.contains(editing) { editingTitle = nil }
        reloadList()
        // A theme in use may have been changed in its file meanwhile (another copy of TeX2img, an editor, a repair): the
        // editors compare it with the colors they were given last (once, at the end, when TeX2img is active again).
        if !readingAfterActivation { colorsMayHaveChanged?() }
    }

    /// Selects the themes of a profile, as TeXShop chooses them (TSPreferences-Color, TSColorSupport): a theme renamed
    /// elsewhere only in case is chosen under the name it has now, and a missing theme of TeX2img's is put back first.
    /// A theme that is not there gives way to TeX2img's default of the mode, but stays chosen while whose it is cannot
    /// be told (the record of the folder cannot be read), while it cannot be looked at, and while a theme of TeX2img's
    /// cannot be put back: the default is drawn meanwhile, and the name is saved with the profile.
    func select(light: String, dark: String) {
        heldLight = choose(light, in: lightPopup, otherwise: ThemeStore.defaultLightTitle)
        heldDark = choose(dark, in: darkPopup, otherwise: ThemeStore.defaultDarkTitle)
        reloadListMarks()
    }

    /// Selects a theme in a menu, or the default; returns the name to hold when the theme stays chosen.
    private func choose(_ title: String, in popup: NSPopUpButton, otherwise fallback: String) -> String? {
        let store = library.store
        if popup.item(withTitle: title) != nil {
            popup.selectItem(withTitle: title)
            return nil
        }
        if let existing = store.existingTitle(for: title)?.precomposedStringWithCanonicalMapping, popup.item(withTitle: existing) != nil {
            popup.selectItem(withTitle: existing)
            return nil
        }
        // In any case, as the record compares names; put back under TeX2img's name.
        let bundledName = ThemeStore.bundledTitle(for: title, in: library.bundledDirectory)
        let bundled = bundledName != nil
        if let bundledName, store.restoreMissingBundledTheme(title, from: library.bundledDirectory) {
            library.invalidate(title: title)
            refillThemeMenus()
            if popup.item(withTitle: bundledName) != nil {
                popup.selectItem(withTitle: bundledName)
                return nil
            }
        }
        popup.selectItem(withTitle: fallback)
        guard !title.isEmpty, let url = store.url(forTitle: title) else { return nil }
        let held = store.bundledRecordIsUnreadable || !ThemeStore.pathIsMissing(url) || (bundled && !store.isUsersOwn(title))
        return held ? title : nil
    }

    /// The menus with the themes of the folder, each keeping the theme it has selected.
    private func refillThemeMenus() {
        let titles = library.store.titles()
        for popup in [lightPopup, darkPopup] {
            let selected = popup.titleOfSelectedItem
            popup.removeAllItems()
            popup.addItems(withTitles: titles)
            if let selected { popup.selectItem(withTitle: selected) }
        }
    }

    /// Shows the theme of the current appearance in the editor, as TeXShop does when Settings opens.
    func prepareForDisplay(dark: Bool) {
        reloadThemeMenus()
        let title = dark ? darkTitle : lightTitle
        chooseTheme(listTitles.contains(title) ? title : (dark ? darkPopup : lightPopup).titleOfSelectedItem)
    }

    @objc private func themeSelectionChanged(_ sender: NSPopUpButton) {
        if sender === lightPopup { heldLight = nil } else { heldDark = nil }
        reloadListMarks()
        colorsChanged?()
    }

    /// Edits the colors of a theme of the list (nil: none).
    func chooseTheme(_ title: String?) {
        savePendingColors()
        editingTitle = title.flatMap { listTitles.contains($0) ? $0 : nil }
        selectListRow(editingTitle)
        loadEditingTheme()
    }

    private var editingIsDark: Bool {
        guard let title = editingTitle else { return false }
        if title == darkTitle && title != lightTitle { return true }
        if title == lightTitle { return false }
        // Themes not in use: judge by the background.
        let background = ThemePalette.color(editingColors, key: ThemeRole.background.key)?.usingColorSpace(.sRGB)
        return (background?.brightnessComponent ?? 1) < 0.5
    }

    private func loadEditingTheme() {
        savePendingColors()
        editingColors = editingTitle.flatMap { library.store.read(title: $0) }
        let enabled = editingColors != nil
        let dark = editingIsDark
        for (role, well) in wells {
            well.color = ThemePalette.color(role, in: editingColors, dark: dark)
            well.isEnabled = enabled
        }
        for label in colorLabels { label.isEnabled = enabled }
        refreshSystemColorControls()
        updateListButtons()
    }

    /// The switches of the edited theme, and their wells: a well whose switch is on cannot be changed and shows the
    /// system's color as the Settings window draws it; the theme's color stays in the theme.
    private func refreshSystemColorControls() {
        let enabled = editingColors != nil
        for role in ThemeSystemColor.roles {
            guard let box = systemColorSwitches[role], let well = wells[role] else { continue }
            let on = ThemeSystemColor.uses(role, in: editingColors)
            box.state = on ? .on : .off
            box.isEnabled = enabled
            well.isEnabled = enabled && !on
            if on, let system = ThemeSystemColor.systemColor(role) {
                well.color = settingsWindowColor(system)
            } else {
                well.color = ThemePalette.color(role, in: editingColors, dark: editingIsDark)
            }
        }
    }

    /// A system color as the Settings window draws it.
    private func settingsWindowColor(_ color: NSColor) -> NSColor {
        let appearance = window?.effectiveAppearance ?? NSApp.effectiveAppearance
        var resolved = color
        appearance.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.sRGB) ?? color }
        return resolved
    }

    /// Whether Settings is open (the tests, which show no window, say so here).
    var settingsShown: (() -> Bool)?
    private var settingsAreOpen: Bool { settingsShown?() ?? window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    /// Coming back to TeX2img: theme files may have been changed, added or deleted outside it, as in the Finder (TeXShop
    /// 6.00). A missing theme of Light or Dark Mode that comes with TeX2img is put back, and the sources are recolored when
    /// what they draw may have changed (ThemeLibrary.refreshAfterActivation). With Settings open, the menus and the list
    /// follow the folder; the theme being edited is read again when its file is not what was last saved here, and another
    /// is edited when it is gone (the theme of the window's appearance, as when Settings opens); in both cases no color
    /// well stays active for the color panel.
    @objc func themesMayHaveChangedOutside() {
        // The colors waiting to be saved are saved first; the editors compare once, at the end.
        readingAfterActivation = true
        defer { readingAfterActivation = false }
        savePendingColors()
        _ = library.refreshAfterActivation(using: [lightTitle, darkTitle])
        if heldLight != nil || heldDark != nil {
            // A theme that stayed chosen is looked for again, with Settings open or not; the names chosen are taken
            // before the menus are made again, so that the other theme, renamed meanwhile in case only, is followed.
            let light = lightTitle, dark = darkTitle
            refillThemeMenus()
            select(light: light, dark: dark)
        }
        if settingsAreOpen {
            let titles = library.store.titles()
            if titles != listTitles || lightPopup.itemTitles != titles || darkPopup.itemTitles != titles {
                // A theme of Light or Dark Mode that is gone gives way to TeX2img's default of the mode.
                reloadThemeMenus()
            } else {
                reloadListMarks()
                updateListButtons()
            }
            if let editing = editingTitle, titles.contains(editing) {
                if library.store.read(title: editing).map({ !ThemePalette.sameColors($0, editingColors ?? [:]) }) ?? true {
                    deactivateWells()
                    loadEditingTheme()
                }
            } else {
                deactivateWells()
                let dark = (window?.effectiveAppearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                chooseTheme(listTitles.contains(dark ? darkTitle : lightTitle) ? (dark ? darkTitle : lightTitle) : listTitles.first)
            }
        }
        // Once, whatever was read again: the editors recolor only when the colors of the themes in use changed.
        readingAfterActivation = false
        colorsMayHaveChanged?()
    }

    /// Only the active well is told, so that the color panel is not made for nothing.
    private func deactivateWells() {
        for well in wells.values where well.isActive { well.deactivate() }
    }

    @objc private func systemColorsChanged(_ notification: Notification) {
        if editingColors != nil { refreshSystemColorControls() }
    }

    /// Turns a switch on or off; the theme's color stays. A theme without a selection color turned off gets one, so
    /// that what is drawn does not change at once: the color of the bundled theme of the same name, or else the
    /// system's as it is drawn now.
    @objc private func systemColorSwitchChanged(_ sender: NSButton) {
        guard let role = systemColorSwitches.first(where: { $0.value === sender })?.key, let key = ThemeSystemColor.key(role) else { return }
        // The state clicked, taken before the colors still waiting are saved: saving them shows the switches as the
        // file has them.
        let on = sender.state == .on
        savePendingColors()
        guard let title = editingTitle, var colors = library.store.read(title: title) ?? editingColors else {
            refreshSystemColorControls()
            return
        }
        colors[key] = on
        if !on, role == .selection, ThemePalette.color(colors, key: role.key) == nil {
            if let bundled = bundledColors(title: title), let color = ThemePalette.components(bundled, key: role.key) {
                colors[role.key] = [color[0], color[1], color[2], 1].map { NSNumber(value: $0) }
            } else if let system = ThemeSystemColor.systemColor(role) {
                ThemePalette.set(settingsWindowColor(system).withAlphaComponent(1), for: role.key, in: &colors)
            }
        }
        library.invalidate(title: title)
        save(colors, title: title)
        refreshSystemColorControls()
    }

    /// The colors of the theme of TeX2img with the title; nil also when the name stands for a theme of the user's own
    /// (ThemeStore.deliverBundledThemes): such a theme is listed as the user's.
    private func bundledColors(title: String) -> ThemeColors? {
        guard let directory = ThemeStore.bundledDirectory, !library.store.isUsersOwn(title) else { return nil }
        return ThemeStore(directory: directory).read(title: title)
    }

    /// The theme comes with TeX2img.
    func isBundled(_ title: String) -> Bool { bundledColors(title: title) != nil }

    /// The theme comes with TeX2img and its colors differ from TeX2img's copy: it can be restored.
    func isChanged(_ title: String) -> Bool {
        guard let original = bundledColors(title: title), let colors = library.store.read(title: title) else { return false }
        return !ThemePalette.sameSharedColors(colors, original)
    }

    // MARK: Editing

    @objc private func colorChanged(_ sender: NSColorWell) {
        guard let role = wells.first(where: { $0.value === sender })?.key else { return }
        // A color panel left open for another window must not change a theme.
        let panelIsKey = NSColorPanel.sharedColorPanelExists && NSColorPanel.shared.isKeyWindow
        guard var colors = editingColors, let title = editingTitle, window?.isKeyWindow == true || panelIsKey else {
            sender.deactivate()
            sender.color = ThemePalette.color(role, in: editingColors, dark: editingIsDark)
            return
        }
        if pendingTitle != title { savePendingColors() }
        let color = role.usesOpacity ? sender.color : sender.color.withAlphaComponent(1)
        ThemePalette.set(color, for: role.key, in: &colors)
        editingColors = colors
        pendingTitle = title
        pendingColors[role] = color
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(savePendingColors), object: nil)
        perform(#selector(savePendingColors), with: nil, afterDelay: Self.saveDelay)
    }

    /// Writes the changed colors into the theme file as it is now: the file may have changed since it was read
    /// (another TeX2img, the one-time update of the bundled colors), and only the changed colors replace its own.
    @objc private func savePendingColors() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(savePendingColors), object: nil)
        guard let title = pendingTitle, !pendingColors.isEmpty else { return }
        let changed = pendingColors
        pendingColors = [:]
        pendingTitle = nil
        library.invalidate(title: title)
        guard var colors = library.store.read(title: title) ?? (title == editingTitle ? editingColors : nil) else { return }
        // A theme renamed or deleted elsewhere meanwhile is not made again (save tells it is missing).
        for (role, color) in changed {
            ThemePalette.set(color, for: role.key, in: &colors)
        }
        save(colors, title: title)
        if title == editingTitle {
            for (role, well) in wells where changed[role] == nil {
                well.color = ThemePalette.color(role, in: colors, dark: editingIsDark)
            }
            refreshSystemColorControls()
        }
    }

    private func save(_ colors: ThemeColors, title: String) {
        do {
            // Only over the theme's own file: a theme renamed or deleted elsewhere is not made again under its old name.
            try library.store.write(colors, title: title, existing: true)
            editingColors = colors
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            library.invalidate(title: title)
            themeWentMissing(title)
            return
        } catch {
            library.invalidate(title: title)
            loadEditingTheme()
            showError(NSLocalizedString("The theme could not be saved.", comment: ""))
            return
        }
        library.invalidate(title: title)
        refreshListRow(title)
        if title == lightTitle || title == darkTitle { tellColorsChanged() }
    }

    // MARK: List

    private func buildList() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 40
        column.width = 40
        themeTable.addTableColumn(column)
        themeTable.headerView = nil
        if #available(macOS 11.0, *) { themeTable.style = .inset }
        themeTable.rowHeight = Self.rowHeight
        themeTable.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        themeTable.allowsEmptySelection = false
        themeTable.backgroundColor = .clear
        themeTable.dataSource = self
        themeTable.delegate = self
        themeTable.themes = self
        themeTable.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.table")
        themeTable.setAccessibilityLabel(NSLocalizedString("Editing Themes", comment: ""))
        themeTable.registerForDraggedTypes([.fileURL])
        themeTable.setDraggingSourceOperationMask(.copy, forLocal: false)
        contextMenu.delegate = self
        themeTable.menu = contextMenu

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.horizontalScrollElasticity = .none
        scroll.documentView = themeTable
        // The names take the visible width of the list, never more: the list never scrolls sideways.
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(fitListColumn), name: NSView.frameDidChangeNotification, object: scroll.contentView)
        // The sample of a theme stands beside its row: it moves with the row when the list scrolls.
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(listDidScroll(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)

        func barButton(_ symbol: String, _ toolTip: String, _ action: Selector) -> NSButton {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip) ?? NSImage()
            let button = NSButton(image: image, target: self, action: action)
            button.isBordered = false
            button.imageScaling = .scaleProportionallyDown
            button.toolTip = toolTip
            button.widthAnchor.constraint(equalToConstant: 24).isActive = true
            button.heightAnchor.constraint(equalToConstant: 22).isActive = true
            return button
        }
        addButton = barButton("plus", NSLocalizedString("New Theme", comment: ""), #selector(addTheme(_:)))
        removeButton = barButton("minus", NSLocalizedString("Move the Theme to the Trash", comment: ""), #selector(deleteTheme(_:)))
        addButton.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.add")
        removeButton.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.remove")
        let left = NSStackView(views: [addButton, removeButton])
        left.spacing = 4
        left.alignment = .centerY
        left.translatesAutoresizingMaskIntoConstraints = false
        actionsButton.isBordered = false
        actionsButton.toolTip = NSLocalizedString("Theme Actions", comment: "")
        actionsButton.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.actions")
        let icon = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        icon.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: actionsButton.toolTip)
        actionsButton.menu?.addItem(icon)
        actionsButton.menu?.delegate = self
        actionsButton.translatesAutoresizingMaskIntoConstraints = false
        actionsButton.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        for child in [separator, left, actionsButton] { bar.addSubview(child) }

        let frame = ThemeListFrame()
        frame.themes = self
        frame.translatesAutoresizingMaskIntoConstraints = false
        frame.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.frame")
        frame.addSubview(scroll)
        frame.addSubview(bar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: frame.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: CGFloat(Self.visibleRows) * Self.rowHeight + 12),
            bar.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: frame.bottomAnchor),
            separator.topAnchor.constraint(equalTo: bar.topAnchor),
            separator.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: left.topAnchor, constant: -6),
            left.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            left.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -8),
            actionsButton.centerYAnchor.constraint(equalTo: left.centerYAnchor),
            actionsButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            actionsButton.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 8),
        ])
        listView = frame
    }

    @objc private func fitListColumn() {
        guard let column = themeTable.tableColumns.first, let clip = themeTable.enclosingScrollView?.contentView else { return }
        let visible = clip.bounds.width
        var inset: CGFloat = 0
        if #available(macOS 11.0, *), themeTable.effectiveStyle == .inset { inset = 10 }
        let width = max(column.minWidth, visible - themeTable.intercellSpacing.width - 2 * inset)
        if abs(column.width - width) > 0.5 { column.width = width }
        if abs(themeTable.frame.width - visible) > 0.5 { themeTable.setFrameSize(NSSize(width: visible, height: themeTable.frame.height)) }
    }

    /// Reads the folder again and selects the theme being edited.
    private func reloadList() {
        preview.close()
        reloadingList = true
        listTitles = library.store.titles()
        themeTable.reloadData()
        selectListRow(editingTitle)
        reloadingList = false
        updateListButtons()
    }

    private func reloadListMarks() {
        guard !listTitles.isEmpty else { return }
        themeTable.reloadData(forRowIndexes: IndexSet(integersIn: 0..<listTitles.count), columnIndexes: IndexSet(integer: 0))
    }

    private func refreshListRow(_ title: String) {
        guard let row = listTitles.firstIndex(of: title) else { return }
        // Its sample shows the colors as they were.
        if preview.shownTitle == title { preview.close() }
        themeTable.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        updateListButtons()
    }

    private func selectListRow(_ title: String?) {
        let wasReloading = reloadingList
        reloadingList = true
        if let title, let row = listTitles.firstIndex(of: title) {
            themeTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            themeTable.scrollRowToVisible(row)
        } else {
            themeTable.deselectAll(nil)
        }
        reloadingList = wasReloading
    }

    private var selectedListTitle: String? {
        let row = themeTable.selectedRow
        return listTitles.indices.contains(row) ? listTitles[row] : nil
    }

    /// The row of the contextual menu, else the selected row.
    private var targetListTitle: String? {
        let row = themeTable.clickedRow
        return listTitles.indices.contains(row) ? listTitles[row] : selectedListTitle
    }

    private func updateListButtons() {
        removeButton?.isEnabled = selectedListTitle.map { !isBundled($0) } ?? false
    }

    /// The popups and the list learn of a theme added (old nil), renamed, or moved to the Trash (new nil): the themes of
    /// Light and Dark Mode follow a rename, and fall back to TeX2img's defaults when theirs is deleted.
    private func themeListChanged(from old: String?, to new: String?, choose: String?) {
        savePendingColors()
        var light = lightTitle, dark = darkTitle
        if let old, old == light { light = new ?? ThemeStore.defaultLightTitle }
        if let old, old == dark { dark = new ?? ThemeStore.defaultDarkTitle }
        let usedChanged = light != lightTitle || dark != darkTitle || (old != nil && (old == lightTitle || old == darkTitle))
        library.invalidate()
        if let old, old == editingTitle { editingTitle = nil }
        let titles = library.store.titles()
        for popup in [lightPopup, darkPopup] {
            popup.removeAllItems()
            popup.addItems(withTitles: titles)
        }
        select(light: light, dark: dark)
        reloadList()
        chooseTheme(choose.flatMap { listTitles.contains($0) ? $0 : nil } ?? editingTitle ?? (listTitles.contains(light) ? light : listTitles.first))
        if usedChanged { tellColorsChanged() }
    }

    /// The theme being edited is no longer in the folder (renamed or deleted elsewhere): says so, and edits another.
    private func themeWentMissing(_ title: String) {
        showError(String(format: NSLocalizedString("“%@” is no longer in the Themes folder.", comment: ""), title))
        themeListChanged(from: title, to: nil, choose: nil)
    }

    private func showListError(_ error: Error, title: String) {
        let code = (error as? CocoaError)?.code
        let format: String?
        switch code {
        case .fileWriteFileExists?: format = NSLocalizedString("A theme named “%@” already exists.", comment: "")
        case .fileWriteInvalidFileName?: format = NSLocalizedString("“%@” cannot be the name of a theme.", comment: "")
        case .fileReadCorruptFile?: format = NSLocalizedString("“%@” is not a theme.", comment: "")
        case .fileNoSuchFile?, .fileReadNoSuchFile?:
            format = errorIsAboutTheme(error, title: title) ? NSLocalizedString("“%@” is no longer in the Themes folder.", comment: "") : nil
        default: format = nil
        }
        showError(format.map { String(format: $0, title) } ?? error.localizedDescription)
    }

    /// The error is about the theme's own file in the Themes folder, not a file elsewhere (where it was to be exported, or a
    /// file to import).
    private func errorIsAboutTheme(_ error: Error, title: String) -> Bool {
        let info = (error as NSError).userInfo
        guard let path = info[NSFilePathErrorKey] as? String ?? (info[NSURLErrorKey] as? URL)?.path else { return false }
        if path == title { return true }
        return library.store.url(forTitle: title).map { $0.standardizedFileURL.path == (path as NSString).standardizingPath } ?? false
    }

    // MARK: List actions

    /// A new theme has the colors of TeX2img's theme for the appearance of the Settings window.
    @objc func addTheme(_ sender: Any?) {
        let dark = (window?.effectiveAppearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let colors = bundledColors(title: dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle)
                ?? library.store.read(title: dark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle) else { return }
        let untitled = NSLocalizedString("Untitled", comment: "")
        do {
            let title = try library.store.add(colors, title: untitled)
            themeListChanged(from: nil, to: title, choose: title)
            beginEditingName(title)
        } catch {
            showListError(error, title: untitled)
        }
    }

    /// The theme an action is for, taken before the colors waiting are written: writing them can find the theme gone (renamed
    /// or deleted elsewhere), which says so and edits another; the action then stops instead of acting on that one.
    private func listActionTitle() -> String? {
        guard let title = targetListTitle else { return nil }
        savePendingColors()
        guard listTitles.contains(title), library.store.contains(title: title) else {
            if listTitles.contains(title) { themeWentMissing(title) }
            return nil
        }
        return title
    }

    @objc func duplicateTheme(_ sender: Any?) {
        // A color changed a moment ago is in the theme before it is copied.
        guard let title = listActionTitle(), let colors = library.store.read(title: title) else { return }
        let proposed = String(format: NSLocalizedString("%@ copy", comment: ""), title)
        do {
            let copy = try library.store.add(colors, title: proposed)
            themeListChanged(from: nil, to: copy, choose: copy)
        } catch {
            showListError(error, title: proposed)
        }
    }

    @objc func renameTheme(_ sender: Any?) {
        guard let title = targetListTitle, !isBundled(title) else { return }
        chooseTheme(title)
        beginEditingName(title)
    }

    /// Renames a theme's file; the themes of Light and Dark Mode follow it. Says why when it cannot.
    @discardableResult
    func renameTheme(_ old: String, to new: String) -> Bool {
        savePendingColors()
        do {
            try library.store.rename(old, to: new, keeps: { [weak self] in self?.isBundled($0) ?? false })
        } catch {
            showListError(error, title: new)
            return false
        }
        themeListChanged(from: old, to: new, choose: new)
        themeRenamed?(old, new)
        return true
    }

    private func beginEditingName(_ title: String) {
        guard let row = listTitles.firstIndex(of: title), themeTable.window != nil else { return }
        // The sample is of a theme under its name: it does not stay while the name is typed.
        preview.close()
        themeTable.editColumn(0, row: row, with: nil, select: true)
    }

    /// Puts back the colors of the theme that comes with TeX2img, after asking.
    @objc func restoreTheme(_ sender: Any?) {
        guard let title = listActionTitle(), let original = bundledColors(title: title), let window else { return }
        let alert = NSAlert()
        alert.messageText = String(format: NSLocalizedString("Restore the original colors of “%@”?", comment: ""), title)
        alert.addButton(withTitle: NSLocalizedString("Restore", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
        alert.beginSheetModal(for: window) { [weak self] response in
            alert.window.orderOut(nil)  // not behind an error
            guard response == .alertFirstButtonReturn, let self else { return }
            self.save(original, title: title)
            if title == self.editingTitle { self.loadEditingTheme() }
            self.refreshListRow(title)
        }
    }

    @objc func deleteTheme(_ sender: Any?) {
        guard let title = targetListTitle, !isBundled(title), let window, window.attachedSheet == nil else { return }
        let alert = deleteAlert(title: title)
        alert.beginSheetModal(for: window) { [weak self] response in
            alert.window.orderOut(nil)  // not behind an error
            guard response == .alertFirstButtonReturn else { return }
            self?.trashTheme(title)
        }
    }

    /// The user chose to delete: Move to Trash is the default button, not red (Human Interface Guidelines, Alerts), and
    /// Cancel has Escape.
    func deleteAlert(title: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(format: NSLocalizedString("Move “%@” to the Trash?", comment: ""), title)
        alert.addButton(withTitle: NSLocalizedString("Move to Trash", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "")).keyEquivalent = "\u{1b}"
        return alert
    }

    func trashTheme(_ title: String) {
        savePendingColors()
        let row = listTitles.firstIndex(of: title)
        do {
            try library.store.trash(title, keeps: { [weak self] in self?.isBundled($0) ?? false })
        } catch {
            showListError(error, title: title)
            return
        }
        // The theme after it takes its place, or the one before it at the end of the list.
        let remaining = library.store.titles()
        let next = row.flatMap { remaining.isEmpty ? nil : remaining[min($0, remaining.count - 1)] }
        themeListChanged(from: title, to: nil, choose: editingTitle == title ? next : editingTitle)
    }

    /// Exported is what can be imported again: a theme that is gone, cannot be opened, or is not one is not offered, and
    /// the reason is told.
    @objc func exportTheme(_ sender: Any?) {
        guard let title = listActionTitle(), let window else { return }
        guard let colors = library.store.read(title: title), ThemeStore.isTheme(colors) else {
            if library.store.contains(title: title) {
                showError(String(format: NSLocalizedString("“%@” is not a theme.", comment: ""), title))
            } else {
                showError(String(format: NSLocalizedString("“%@” is no longer in the Themes folder.", comment: ""), title))
            }
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + ".plist"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            // An error waits until the panel has gone: it is still on screen here, and orderOut does not take it away.
            do { try self.library.store.export(title, to: url) } catch {
                DispatchQueue.main.async { self.showListError(error, title: title) }
            }
        }
    }

    @objc func importThemes(_ sender: Any?) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] response in
            // After the panel has gone, as in exportTheme: a question or an error would show it behind.
            if response == .OK { DispatchQueue.main.async { _ = self?.importURLs(panel.urls) } }
        }
    }

    /// Adds the theme files under their names (with a number when a name is taken); returns the titles given.
    @discardableResult
    func importURLs(_ urls: [URL]) -> [String] {
        var imported: [String] = []
        for url in urls {
            do {
                imported.append(try library.store.importFile(at: url))
            } catch {
                showListError(error, title: url.lastPathComponent)
            }
        }
        if let last = imported.last { themeListChanged(from: nil, to: last, choose: last) }
        return imported
    }

    @objc func showThemeInFinder(_ sender: Any?) {
        guard let title = targetListTitle, let url = library.store.url(forTitle: title) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Copies a TeXShop theme, asking before a theme of the same name is replaced.
    private func store(_ colors: ThemeColors, as title: String) {
        savePendingColors()
        guard library.store.url(forTitle: title) != nil else {
            DispatchQueue.main.async {
                self.showError(NSLocalizedString("Choose another theme name. Names beginning with a dot, path separators, control characters, and symbolic links are not allowed.", comment: ""))
            }
            return
        }
        // A theme there is written over; a new one is made as an imported theme is (ThemeStore.add): recorded as the
        // user's under the name of a theme of TeX2img's that was removed, and not made while the record cannot be read.
        let write = { [weak self] in
            guard let self else { return }
            var saved = title
            do {
                do {
                    try self.library.store.write(colors, title: title, existing: true)
                } catch let error as CocoaError where error.code == .fileNoSuchFile {
                    saved = try self.library.store.add(colors, title: title)
                }
            } catch {
                self.showError(NSLocalizedString("The new theme could not be saved.", comment: ""))
                return
            }
            self.library.invalidate(title: saved)
            self.themeListChanged(from: nil, to: saved, choose: saved)
            if saved == self.lightTitle || saved == self.darkTitle { self.tellColorsChanged() }
        }
        guard library.store.contains(title: title), let window else { write(); return }
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = String(format: NSLocalizedString("The theme “%@” already exists. Replace it?", comment: ""), title)
            alert.addButton(withTitle: NSLocalizedString("Replace", comment: "")).hasDestructiveAction = true
            alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
            alert.beginSheetModal(for: window) { response in
                alert.window.orderOut(nil)  // not behind an error
                if response == .alertFirstButtonReturn { write() }
            }
        }
    }

    // MARK: Quick Look

    private var offersQuickLook: Bool { sampleSettings != nil }

    /// The inset of the rows of the list.
    private var listInset: CGFloat {
        if #available(macOS 11.0, *), themeTable.effectiveStyle == .inset { return 10 }
        return 0
    }

    /// Whether the name of a theme is being edited in the list.
    private var isEditingName: Bool {
        guard let editor = themeTable.window?.firstResponder as? NSTextView, editor.isFieldEditor,
              let field = editor.delegate as? NSView else { return false }
        return field.isDescendant(of: themeTable)
    }

    /// The colors to show the sample of a theme with: those its file has now, read when the sample is opened. Nil when the
    /// folder has no file of that very name now, as the list reads it (renamed elsewhere, in case only too, or with another
    /// extension: the list shows the new name when it is read again), or when the file is not a theme Settings shows
    /// (ThemeStore.showsSample).
    private func sampleColors(of title: String) -> ThemeColors? {
        guard library.store.hasFile(exactlyNamed: title), let colors = library.store.read(title: title),
              ThemeStore.showsSample(colors, reference: sampleReference) else { return nil }
        return colors
    }

    /// The colors of LiteTheme as TeX2img has it: the keys of colors a theme may have.
    private lazy var sampleReference: ThemeColors? = ThemeStore.bundledDirectory.flatMap { ThemeStore(directory: $0).read(title: "LiteTheme") }

    /// Shows the sample of a theme beside the part of its row that is in view, in the colors its file has now. A theme
    /// that cannot be shown (see sampleColors(of:)), or a row out of view, shows none.
    private func showPreview(of title: String, bringingRowIntoView scrolls: Bool) {
        guard listTitles.contains(title), offersQuickLook, let colors = sampleColors(of: title) else {
            preview.close()
            return
        }
        placePreview(of: title, colors: colors, bringingRowIntoView: scrolls)
    }

    /// The part of the row of a theme that is in view; empty when none is.
    private func visibleRect(ofRow row: Int) -> NSRect {
        themeTable.rect(ofRow: row).insetBy(dx: listInset, dy: 0).intersection(themeTable.visibleRect)
    }

    /// Shows the sample of a theme in the colors given (read from its file) beside the part of its row that is in view,
    /// after bringing the row into view if asked to. A row out of view shows none.
    private func placePreview(of title: String, colors: ThemeColors, bringingRowIntoView scrolls: Bool) {
        guard let row = listTitles.firstIndex(of: title), let settings = sampleSettings?() ?? nil, themeTable.window != nil else {
            preview.close()
            return
        }
        if scrolls { bringRowIntoView(row) }
        let rect = visibleRect(ofRow: row)
        guard !rect.isEmpty else {
            preview.close()
            return
        }
        previewScrollOrigin = themeTable.enclosingScrollView?.contentView.bounds.origin ?? .zero
        observeOuterScrolling()
        outerOriginsAtPreview = outerScrollOrigins()
        preview.show(title: title, colors: colors, settings: settings, relativeTo: rect, of: themeTable)
    }

    /// Brings a row into view as far as needed: in the list, then in each view around it that scrolls (the pane of
    /// Settings). The sample is placed again after it: these scrolls do not close it.
    private func bringRowIntoView(_ row: Int) {
        placingSample = true
        defer { placingSample = false }
        themeTable.scrollRowToVisible(row)
        let rect = themeTable.rect(ofRow: row)
        var outer = themeTable.enclosingScrollView?.enclosingScrollView
        while let scroll = outer, let document = scroll.documentView {
            document.scrollToVisible(document.convert(rect, from: themeTable))
            outer = scroll.enclosingScrollView
        }
    }

    /// While a sample is shown, it is the selected theme's, beside its row, in the colors its file has now; a row that a
    /// key selected is brought into view for it. It does not stay while a name is edited.
    private func previewFollowsSelection(bringingRowIntoView scrolls: Bool) {
        guard preview.shownTitle != nil else { return }
        guard let title = selectedListTitle, !isEditingName else {
            preview.close()
            return
        }
        showPreview(of: title, bringingRowIntoView: scrolls)
    }

    fileprivate func tableWillHandleKey(_ event: NSEvent) {
        handlingKey = true
        typedNameTookSpace = false
        rowBeforeKey = themeTable.selectedRow
        scrollOriginBeforeKey = themeTable.enclosingScrollView?.contentView.bounds.origin ?? .zero
    }

    fileprivate func tableDidHandleKey(_ event: NSEvent) {
        handlingKey = false
        let space = spaceBeingHandled === event
        spaceBeingHandled = nil
        // The Space bar pressed alone shows the sample of the selected theme or closes it; held down it does so once.
        if space && !typedNameTookSpace {
            if !event.isARepeat { toggleQuickLook(themeTable) }
            return
        }
        guard preview.shownTitle != nil else {
            // A key that selected another row brings it into view in the pane around the list too (Settings scrolls its
            // pane), as the list itself does: a held arrow key would otherwise go on selecting rows the pane hides.
            let selected = themeTable.selectedRow
            if selected >= 0 && selected != rowBeforeKey && !isEditingName { bringRowIntoView(selected) }
            return
        }
        // The key scrolled the list and left the selection where it was (Page Down, End): the sample moves with its row,
        // as it is, and closes when the row has left the view. A key that moved the selection may have scrolled the list
        // for it: the sample follows the selection.
        let origin = themeTable.enclosingScrollView?.contentView.bounds.origin ?? .zero
        if themeTable.selectedRow == rowBeforeKey && origin != scrollOriginBeforeKey {
            previewMovesWithRow()
            return
        }
        // The key left the same row selected at the same place (the down arrow on the last row): the sample stays as it is.
        let moved = themeTable.selectedRow != rowBeforeKey
        if !moved && !isEditingName && preview.shownTitle == selectedListTitle { return }
        // Return begins the editing of the name: the sample closes. A row the key selected may be out of view, in the list
        // or in the pane around it: it is brought into view for the sample.
        previewFollowsSelection(bringingRowIntoView: moved)
    }

    /// The list scrolls by itself after a key too: a key that selects a row beyond the edge of the view scrolls the list
    /// with an animation that goes on after the key. The sample moves with its row, as it is, wherever the list scrolls
    /// to, and closes only when its row has left the view.
    @objc private func listDidScroll(_ notification: Notification) {
        guard !handlingKey, !placingSample, preview.shownTitle != nil else { return }
        if themeTable.enclosingScrollView?.contentView.bounds.origin != previewScrollOrigin { previewMovesWithRow() }
    }

    /// Moves the sample shown, as it is, beside the part of its row that is in view; closes it when none is.
    private func previewMovesWithRow() {
        guard let title = preview.shownTitle else { return }
        let rect = listTitles.firstIndex(of: title).map(visibleRect(ofRow:)) ?? .zero
        guard !rect.isEmpty, themeTable.window != nil else {
            preview.close()
            return
        }
        previewScrollOrigin = themeTable.enclosingScrollView?.contentView.bounds.origin ?? .zero
        outerOriginsAtPreview = outerScrollOrigins()
        preview.move(relativeTo: rect, of: themeTable)
    }

    /// The row moves also when a view around the list scrolls (the pane of Settings): those clip views are looked up
    /// again each time a sample is placed, wherever the list stands then.
    private func observeOuterScrolling() {
        for clip in outerClips {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
        }
        var clips: [NSClipView] = []
        let inner = themeTable.enclosingScrollView?.contentView
        var view = listView.superview
        while let current = view {
            if let clip = current as? NSClipView, clip !== inner {
                clip.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(outerDidScroll(_:)), name: NSView.boundsDidChangeNotification, object: clip)
                clips.append(clip)
            }
            view = current.superview
        }
        outerClips = clips
    }

    private func outerScrollOrigins() -> [NSPoint] { outerClips.map(\.bounds.origin) }

    @objc private func outerDidScroll(_ notification: Notification) {
        // A key the table handles may scroll the pane to bring a row into view, and so may the list for the sample: the
        // sample is placed again after it. Any other scroll of the pane moves the sample with its row.
        guard preview.shownTitle != nil, !handlingKey, !placingSample else { return }
        if outerScrollOrigins() != outerOriginsAtPreview { previewMovesWithRow() }
    }

    /// Shows the sample of the selected theme, or closes it when it is the one shown.
    @objc func toggleQuickLook(_ sender: Any?) {
        guard let title = selectedListTitle, preview.shownTitle != title else {
            preview.close()
            return
        }
        showPreview(of: title, bringingRowIntoView: true)
    }

    /// The eye of a row: selects the row, and shows its sample or closes it.
    @objc func quickLookRow(_ sender: NSButton) {
        var row = themeTable.row(for: sender)
        guard listTitles.indices.contains(row) else { return }
        var title = listTitles[row]
        // The press on the eye of the theme shown has closed the sample already, being a press outside the popover: the
        // click leaves it closed.
        let shown = preview.shownTitle == title || preview.closed(title: title, atPressOf: NSApp.currentEvent)
        // A name being edited is taken first. The list is read again when it has changed: the theme is then looked up by
        // its name, the new one when it is the theme that was being renamed, and the click does no more when that name is
        // gone.
        if isEditingName {
            renamedFrom = nil
            renamedTo = nil
            renameFailed = false
            // A name that could not be taken has been told about: the click does no more.
            guard themeTable.window?.makeFirstResponder(themeTable) == true, !renameFailed else { return }
            if let new = renamedTo, renamedFrom == title { title = new }
            guard let found = listTitles.firstIndex(of: title) else { return }
            row = found
        }
        // The click is in the list, as a click on a row is: the list takes the keyboard, so that the arrow keys then
        // choose themes and the Space bar is the eye of the selected one, not the sidebar or what had the keyboard before.
        if themeTable.window?.firstResponder !== themeTable { themeTable.window?.makeFirstResponder(themeTable) }
        if shown {
            preview.close()
            return
        }
        // The row is selected only for a sample that can be shown: a click on the eye of a theme whose file has another
        // name now, or cannot be read, changes nothing.
        guard offersQuickLook, let colors = sampleColors(of: title) else { return }
        preview.close()
        if themeTable.selectedRow != row { themeTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        guard selectedListTitle == title else { return }
        placePreview(of: title, colors: colors, bringingRowIntoView: true)
    }

    private func quickLookButton(for title: String) -> NSButton {
        let label = NSLocalizedString("Quick Look", comment: "")
        var image = NSImage(systemSymbolName: "eye", accessibilityDescription: label) ?? NSImage()
        image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)) ?? image
        let button = NSButton(image: image, target: self, action: #selector(quickLookRow(_:)))
        button.title = ""
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = .secondaryLabelColor
        // The table keeps the keyboard: the arrow keys go on choosing themes, and the Space bar is the eye of the selected one.
        button.refusesFirstResponder = true
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.quicklook." + title)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    // MARK: TeXShop

    /// TeXShop themes that TeX2img does not have, or has with other colors.
    func importableTeXShopThemes() -> [String] {
        let texShop = ThemeStore(directory: ThemeStore.texShopDirectory)
        return texShop.titles().filter { title in
            guard let colors = texShop.read(title: title) else { return false }
            guard let own = library.store.read(title: title) else { return true }
            return !ThemePalette.sameUsedColors(ThemePalette.withBundledUpdateDigits(colors, theme: title),
                                                ThemePalette.withBundledUpdateDigits(own, theme: title), bundled: bundledColors(title: title))
        }
    }

    @objc private func importTeXShopTheme(_ sender: NSMenuItem) {
        let title = sender.title
        guard let colors = ThemeStore(directory: ThemeStore.texShopDirectory).read(title: title) else { return }
        store(colors, as: title)
    }

    /// Where messages go instead of an alert (the tests, which show no window).
    var presentMessage: ((String) -> Void)?

    private func showError(_ message: String) {
        if let presentMessage { presentMessage(message); return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        if let window, window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

extension ThemeSettingsController: NSMenuDelegate, NSMenuItemValidation {
    /// The actions menu names the selected theme; the contextual menu names none, as in Finder and CotEditor. The TeXShop
    /// themes that TeX2img does not have, or has with other colors, are offered in a submenu of the actions menu.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.identifier?.rawValue == "settings.theme-list.texshop" {
            menu.removeAllItems()
            let titles = importableTeXShopThemes()
            if titles.isEmpty {
                let item = NSMenuItem(title: NSLocalizedString("No TeXShop Themes to Import", comment: ""), action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
            for title in titles {
                let item = NSMenuItem(title: title, action: #selector(importTeXShopTheme(_:)), keyEquivalent: "")
                item.target = self
                menu.addItem(item)
            }
            return
        }
        let context = menu === contextMenu
        let title = context ? targetListTitle : selectedListTitle
        let icon = context ? nil : menu.items.first
        menu.removeAllItems()
        if let icon { menu.addItem(icon) }
        if context && themeTable.clickedRow < 0 { return }
        func named(_ plain: String, _ format: String) -> String {
            context ? NSLocalizedString(plain, comment: "") : String(format: NSLocalizedString(format, comment: ""), title ?? "")
        }
        func add(_ text: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: text, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        if title != nil {
            _ = add(named("Duplicate", "Duplicate “%@”"), #selector(duplicateTheme(_:)))
            _ = add(named("Rename", "Rename “%@”"), #selector(renameTheme(_:)))
            _ = add(named("Restore", "Restore “%@”"), #selector(restoreTheme(_:)))
            if context { _ = add(NSLocalizedString("Delete", comment: ""), #selector(deleteTheme(_:))) }
            _ = add(named("Export…", "Export “%@”…"), #selector(exportTheme(_:)))
            let finder = add(named("Show in Finder", "Show “%@” in Finder"), #selector(showThemeInFinder(_:)))
            finder.isAlternate = true
            finder.keyEquivalentModifierMask = .option
        }
        if !context {
            if title != nil { menu.addItem(.separator()) }
            _ = add(NSLocalizedString("Import…", comment: ""), #selector(importThemes(_:)))
            let texShop = menu.addItem(withTitle: NSLocalizedString("Import from TeXShop", comment: ""), action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: texShop.title)
            submenu.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.texshop")
            submenu.delegate = self
            texShop.submenu = submenu
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let title = item.menu === contextMenu ? targetListTitle : selectedListTitle
        switch item.action {
        case #selector(importThemes(_:)), #selector(importTeXShopTheme(_:)): return true
        case #selector(renameTheme(_:)), #selector(deleteTheme(_:)): return title.map { !isBundled($0) } ?? false
        case #selector(restoreTheme(_:)): return title.map(isChanged) ?? false
        default: return title != nil
        }
    }
}

extension ThemeSettingsController: NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { listTitles.count }

    private func mark(_ symbol: String, _ description: String, pointSize: CGFloat) -> NSImageView {
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: description) ?? NSImage()
        image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)) ?? image
        let view = NSImageView(image: image)
        view.contentTintColor = .secondaryLabelColor
        view.toolTip = description
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard listTitles.indices.contains(row) else { return nil }
        let title = listTitles[row]
        let bundled = isBundled(title)
        let cell = NSTableCellView()
        let field = NSTextField(string: title)
        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = !bundled
        field.delegate = self
        field.lineBreakMode = .byTruncatingTail
        field.allowsExpansionToolTips = true
        field.translatesAutoresizingMaskIntoConstraints = false
        // A theme's name is the user's own: Settings search does not index it.
        field.setAccessibilityIdentifier("settings.user-data")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.textField = field
        cell.addSubview(field)
        var marks: [NSView] = []
        if bundled && isChanged(title) { marks.append(mark("circle.fill", NSLocalizedString("Customized", comment: ""), pointSize: 6)) }
        if title == lightTitle { marks.append(mark("sun.max", NSLocalizedString("Theme in Light Mode", comment: ""), pointSize: 12)) }
        if title == darkTitle { marks.append(mark("moon", NSLocalizedString("Theme in Dark Mode", comment: ""), pointSize: 12)) }
        let stack = NSStackView(views: marks)
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setContentHuggingPriority(.required, for: .horizontal)
        cell.addSubview(stack)
        // The eye stands after the marks, at the end of the row.
        var end = cell.trailingAnchor
        var gap: CGFloat = -2
        if offersQuickLook {
            let eye = quickLookButton(for: title)
            cell.addSubview(eye)
            NSLayoutConstraint.activate([
                eye.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                eye.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            end = eye.leadingAnchor
            gap = -6
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: field.trailingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: end, constant: gap),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.row." + title)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateListButtons()
        guard !reloadingList else { return }
        // The theme selected is edited whether a sample is shown or not; the sample follows only to a theme it can show.
        if let title = selectedListTitle, title != editingTitle { chooseTheme(title) }
        if !handlingKey { previewFollowsSelection(bringingRowIntoView: false) }
    }

    /// Renaming in the list renames the theme's file.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let row = themeTable.row(for: field)
        guard listTitles.indices.contains(row) else { return }
        let old = listTitles[row]
        // Composed, as the names of the list.
        let new = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !new.isEmpty, new != old else { field.stringValue = old; return }
        if renameTheme(old, to: new) {
            renamedFrom = old
            renamedTo = new
        } else {
            renameFailed = true
            field.stringValue = old
        }
    }

    /// AppKit asks this with each key that may go into a name typed to select its row, and gives the name typed so far:
    /// nil when none is being typed, which is also when the pause after the last character has ended the name. AppKit ends
    /// it itself, so the list keeps no clock of its own to tell a Space bar inside a name from one pressed alone, and the
    /// two agree whatever that pause becomes. The table never begins a name with a space: it leaves that press to the next
    /// responder (ThemeListFrame), and the list shows or closes the sample.
    func tableView(_ tableView: NSTableView, shouldTypeSelectFor event: NSEvent, withCurrentSearch searchString: String?) -> Bool {
        guard event === spaceBeingHandled else { return true }
        guard let typed = searchString, !typed.isEmpty else { return false }
        typedNameTookSpace = true
        return true
    }

    /// Theme files dropped on the list are added; a row dragged out is a copy of its file.
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        if info.draggingSource as? NSTableView === tableView { return [] }
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard urls.contains(where: { $0.pathExtension.lowercased() == "plist" }) else { return [] }
        tableView.setDropRow(-1, dropOperation: .on)
        return .copy
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return !importURLs(urls.filter { $0.pathExtension.lowercased() == "plist" }).isEmpty
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard listTitles.indices.contains(row) else { return nil }
        return library.store.url(forTitle: listTitles[row]) as NSURL?
    }
}

/// The list of themes. The Space bar and Escape are the list's, for the sample of the selected theme.
final class ThemeListTable: NSTableView {
    weak var themes: ThemeSettingsController?

    override func keyDown(with event: NSEvent) {
        guard let themes else {
            super.keyDown(with: event)
            return
        }
        let modifiers = event.modifierFlags.intersection([.shift, .control, .option, .command])
        let characters = event.charactersIgnoringModifiers ?? ""
        if modifiers.isEmpty, characters == "\u{1b}", themes.preview.shownTitle != nil {
            themes.preview.close()
            return
        }
        // The Space bar goes to the table first, as every other key: it belongs to a name while one is being typed to
        // select its row. The list learns from the table whether it did, and shows or closes the sample when it did not.
        themes.spaceBeingHandled = modifiers.isEmpty && characters == " " ? event : nil
        themes.tableWillHandleKey(event)
        super.keyDown(with: event)
        themes.tableDidHandleKey(event)
    }

    /// The list scrolls at once, as Finder's list view does. With the system's scroll animation, a held arrow key moved
    /// the selection faster than the animated scroll followed it: the selected row went out of sight, and the list could
    /// stop with it out of sight (TeXShop d9e3d7c0f).
    override func scrollRowToVisible(_ row: Int) {
        guard let scrollView = enclosingScrollView, row >= 0, row < numberOfRows else {
            super.scrollRowToVisible(row)
            return
        }
        let clip = scrollView.contentView
        let rowRect = rect(ofRow: row)
        var bounds = clip.bounds
        let insets = clip.contentInsets
        let top = bounds.minY + insets.top, bottom = bounds.maxY - insets.bottom
        if rowRect.minY < top {
            bounds.origin.y = rowRect.minY - insets.top
        } else if rowRect.maxY > bottom {
            bounds.origin.y = rowRect.maxY - bounds.height + insets.bottom
        }
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { themes?.preview.close() }
    }

    override func viewDidHide() {
        super.viewDidHide()
        themes?.preview.close()
    }
}

/// The rounded frame around the list and its bar, drawn in the separator color of the current appearance.
final class ThemeListFrame: NSView {
    weak var themes: ThemeSettingsController?

    /// A press of the Space bar that the table left to the next responder ends here: the list has shown or closed the
    /// sample for it.
    override func keyDown(with event: NSEvent) {
        if let themes, themes.spaceBeingHandled === event { return }
        super.keyDown(with: event)
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 6
        layer.borderWidth = 1
        layer.masksToBounds = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = NSColor.separatorColor.cgColor
            layer.backgroundColor = NSColor.controlBackgroundColor.cgColor
        }
    }
}
