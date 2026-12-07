import AppKit
import Carbon.HIToolbox

/// The view that has focus while searching by key; every key press is a query.
/// It lies over the search field, so it also handles the field's cancel button (TeXShop 6.00).
private final class KeySearchView: NSView {
    var handleEvent: ((NSEvent) -> Bool)?
    var clearKey: (() -> Void)?
    weak var searchField: NSSearchField?
    private var pressingCancelButton = false

    override var acceptsFirstResponder: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { NSLocalizedString("Search by Key", comment: "") }
    override func keyDown(with event: NSEvent) { _ = performKeyEquivalent(with: event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { handleEvent?(event) ?? false }

    /// The search field shows its cancel button only while it shows a key.
    private var showsCancelButton: Bool { clearKey != nil && !(searchField?.stringValue.isEmpty ?? true) }

    private func cancelButtonContains(_ event: NSEvent) -> Bool {
        guard let field = searchField, showsCancelButton, let cell = field.cell as? NSSearchFieldCell else { return false }
        let button = field.convert(cell.cancelButtonRect(forBounds: field.bounds), to: self)
        return isMousePoint(convert(event.locationInWindow, from: nil), in: button)
    }

    override func mouseDown(with event: NSEvent) {
        pressingCancelButton = cancelButtonContains(event)
        if !pressingCancelButton { super.mouseDown(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        let clear = pressingCancelButton && cancelButtonContains(event)
        pressingCancelButton = false
        if clear { clearKey?() } else { super.mouseUp(with: event) }
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(accessibilityPerformCancel) { return showsCancelButton }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityPerformCancel() -> Bool {
        guard showsCancelButton else { return false }
        clearKey?()
        return true
    }
}

/// The menu shortcut list. As in Xcode's key bindings, a click on the shortcut of the selected row,
/// a double click, or Return records a new shortcut in the row.
private final class ShortcutTableView: NSTableView {
    var beginRecording: ((Int) -> Void)?
    private(set) var rowSelectedAtMouseDown = -1

    override func mouseDown(with event: NSEvent) {
        rowSelectedAtMouseDown = selectedRow
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers
        if event.modifierFlags.intersection(ShortcutBinding.modifierMask).isEmpty, key == "\r" || key == "\u{3}",
           selectedRow >= 0, let beginRecording {
            beginRecording(selectedRow)
            return
        }
        super.keyDown(with: event)
    }

    /// The list scrolls at once, as Finder's list view does. With the system's scroll animation, a held arrow key moved
    /// the selection faster than the animated scroll followed it, and the selected row went out of sight (TeXShop 6.00).
    override func scrollRowToVisible(_ row: Int) {
        guard let scroll = enclosingScrollView, row >= 0, row < numberOfRows else { super.scrollRowToVisible(row); return }
        let clip = scroll.contentView
        let rowRect = rect(ofRow: row)
        var bounds = clip.bounds
        let insets = clip.contentInsets
        if rowRect.minY < bounds.minY + insets.top {
            bounds.origin.y = rowRect.minY - insets.top
        } else if rowRect.maxY > bounds.maxY - insets.bottom {
            bounds.origin.y = rowRect.maxY - bounds.height + insets.bottom
        }
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }
}

/// A shortcut in the list; assistive technologies press it to record a new one.
private final class ShortcutKeyLabel: NSTextField {
    var press: ((NSTextField) -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(accessibilityPerformPress) { return press != nil }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        press(self)
        return true
    }
}

/// The key and the remove button stand on the field's own background, not on the row's: a selected row in a list that has
/// the focus would have them drawn white on the white field.
private final class ShortcutFieldTextCell: NSTextFieldCell {
    override var backgroundStyle: NSView.BackgroundStyle {
        get { .normal }
        set { super.backgroundStyle = .normal }
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

private final class ShortcutFieldText: NSTextField {
    override class var cellClass: AnyClass? {
        get { ShortcutFieldTextCell.self }
        set {}
    }
}

private final class ShortcutRemoveButtonCell: NSButtonCell {
    override var backgroundStyle: NSView.BackgroundStyle {
        get { .normal }
        set { super.backgroundStyle = .normal }
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

private final class ShortcutRemoveButton: NSButton {
    override class var cellClass: AnyClass? {
        get { ShortcutRemoveButtonCell.self }
        set {}
    }
}

/// The shortcut cell while it records: a field with the key, selected, and a button that removes
/// the shortcut. The pane receives the keys through the settings window.
private final class ShortcutKeyRecorder: NSView {
    // The text 4 points from the leading edge and 2 before the remove button, which is 14 points wide, 3 from the trailing edge.
    static let textInset: CGFloat = 4, textGap: CGFloat = 2, removeSize: CGFloat = 14, removeInset: CGFloat = 3

    let label: NSTextField = ShortcutFieldText(labelWithString: "")
    let removeButton: NSButton
    var resigned: (() -> Void)?
    var shortcut = "" {
        didSet {
            let centered = NSMutableParagraphStyle()
            centered.alignment = .center
            centered.lineBreakMode = .byTruncatingMiddle
            let text = NSMutableAttributedString(string: shortcut, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: centered,
            ])
            // The key is selected, as text in a field that waits for a replacement.
            if !shortcut.isEmpty { text.addAttribute(.backgroundColor, value: NSColor.selectedTextBackgroundColor, range: NSRange(location: 0, length: text.length)) }
            label.attributedStringValue = text
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    override init(frame: NSRect) {
        let remove = NSLocalizedString("Remove Shortcut", comment: "")
        removeButton = ShortcutRemoveButton(image: NSImage(systemSymbolName: "minus.circle.fill", accessibilityDescription: remove) ?? NSImage(),
                                            target: nil, action: nil)
        super.init(frame: frame)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        // The field itself is the element and has the key as its value. The label's cell is an element of its own, whatever
        // the view's flag says.
        label.setAccessibilityElement(false)
        label.cell?.setAccessibilityElement(false)
        label.identifier = NSUserInterfaceItemIdentifier("shortcut.recorder-text")
        label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(249), for: .horizontal)
        removeButton.isBordered = false
        removeButton.imageScaling = .scaleProportionallyDown
        removeButton.contentTintColor = .secondaryLabelColor
        removeButton.refusesFirstResponder = true
        removeButton.toolTip = remove
        removeButton.identifier = NSUserInterfaceItemIdentifier("shortcut.recorder-remove")
        for view in [label, removeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.textInset),
            label.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor, constant: -Self.textGap),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            removeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.removeInset),
            removeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: Self.removeSize),
            removeButton.heightAnchor.constraint(equalToConstant: Self.removeSize),
        ])
        focusRingType = .exterior
        identifier = NSUserInterfaceItemIdentifier("shortcut.recorder")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill() }
    override var acceptsFirstResponder: Bool { true }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        resigned?()
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === removeButton ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { NSLocalizedString("Change Shortcut", comment: "") }
    override func accessibilityValue() -> Any? { shortcut.isEmpty ? NSLocalizedString("Press a key", comment: "") : shortcut }
    override func accessibilityHelp() -> String? { NSLocalizedString("Press a key", comment: "") }
}

/// What a recording row shows in its shortcut cell: the field, and at the cell's trailing edge the room
/// for the warning triangle, which shows while a key is refused.
private final class ShortcutRecordingCell: NSView {
    // The field 18 points high in the middle of the cell, 20 points of the cell after it for the triangle.
    static let warningRoom: CGFloat = 20, warningInset: CGFloat = 2, fieldHeight: CGFloat = 18

    let recorder = ShortcutKeyRecorder(frame: NSRect(x: 0, y: 0, width: 120, height: 20))
    let warning = ShortcutPaneController.warningSymbol()

    override init(frame: NSRect) {
        super.init(frame: frame)
        warning.identifier = NSUserInterfaceItemIdentifier("shortcut.recording-warning")
        identifier = NSUserInterfaceItemIdentifier("shortcut.recording")
        for view in [recorder, warning] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            recorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            recorder.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.warningRoom),
            recorder.centerYAnchor.constraint(equalTo: centerYAnchor),
            recorder.heightAnchor.constraint(equalToConstant: Self.fieldHeight),
            warning.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.warningInset),
            warning.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// The menu shortcuts group of the Keyboard category (TeXShop's TSShortcutPaneController without macros).
final class ShortcutPaneController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// What the filter button keeps in the function list (TeXShop 6.00).
    enum Filter: Int, CaseIterable {
        case all, assigned, unassigned, changed

        var title: String {
            switch self {
            case .all: NSLocalizedString("Shortcut Filter: All", comment: "")
            case .assigned: NSLocalizedString("Shortcut Filter: Assigned", comment: "")
            case .unassigned: NSLocalizedString("Shortcut Filter: Unassigned", comment: "")
            case .changed: NSLocalizedString("Shortcut Filter: Changed", comment: "")
            }
        }
    }

    var store: ShortcutStore? {
        didSet {
            if let observer = shownKeysObserver { NotificationCenter.default.removeObserver(observer) }
            // The keys AppKit shows change a little after an assignment or a change of keyboard layout.
            shownKeysObserver = store.map { store in
                NotificationCenter.default.addObserver(forName: ShortcutStore.shownKeysChangedNotification, object: store, queue: .main) { [weak self] _ in
                    self?.shownKeysChanged()
                }
            }
            reloadCommands()
        }
    }
    private var shownKeysObserver: NSObjectProtocol?

    /// The keys AppKit shows changed (another keyboard layout): the list, the recording field and the default under the
    /// list show them, and recording goes on.
    private func shownKeysChanged() {
        guard let editing = editingCommand else { reloadCommands(); return }
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier("shortcut"))
        let rows = IndexSet((0..<table.numberOfRows).filter { command(at: $0) !== editing })
        if column >= 0, !rows.isEmpty { table.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: column)) }
        updateRecorder()
        updateStatus()
    }

    /// A key as the list shows it: for a command, its key as AppKit shows it on the current keyboard layout; for another
    /// item, its key as the menu shows it, with the Globe key.
    private func shownKey(_ item: NSMenuItem, command: ShortcutCommand?) -> String {
        if let command, let store { return store.displayKey(for: command) }
        let shown = ShortcutKeys.shownBinding(item)
        return ShortcutKeys.display(key: shown.key, modifiers: shown.modifiers.union(item.keyEquivalentModifierMask.intersection(.function)))
    }
    /// Tab is reserved when it completes commands.
    var completionUsesTab: () -> Bool = { false }
    weak var window: NSWindow?

    let view = NSView()
    private(set) var searchingByKey = false
    private let search = NSSearchField()
    private let searchMode: NSSegmentedControl
    /// Opens the menu that filters the function list; function search only.
    private let filterButton = NSButton()
    private(set) var filter = Filter.all
    /// Commands the filtered list shows. A command that no longer matches stays until the filter or the search changes.
    private var shownFilteredCommandIDs: Set<String> = []
    private let keySearchView = KeySearchView()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let table = ShortcutTableView()
    private var selectionButtons: [NSButton] = []
    private var textQuery = ""
    private var searchEvent: NSEvent?
    /// The key the key-search list was last made for; a list made again for it keeps its selected match.
    private var listedSearchEvent: NSEvent?
    /// The menu item of the selected row and the list it is in, kept across a reload of the list.
    private var selectedRowItem: (item: NSMenuItem, inKeySearch: Bool)?
    private var searchMatches: [ShortcutMatch] = []
    /// One row of the function list, in menu order: a command Settings lists, or a menu item with a shortcut and no
    /// command, such as one AppKit adds (TeXShop 6.00).
    private struct FunctionRow {
        let command: ShortcutCommand?
        let item: NSMenuItem
        let path: String
    }
    private var functionRows: [FunctionRow] = []
    // Recording in the list.
    private let recordingCell = ShortcutRecordingCell()
    private var recorder: ShortcutKeyRecorder { recordingCell.recorder }
    private(set) var editingCommand: ShortcutCommand?
    private var recordingError: String?
    private var endingRecording = false
    private var capturedBindings: [ShortcutBinding] = []
    private var capturedBinding: ShortcutBinding?
    // Under the list, as in Xcode: the selected command's default shortcut, or why a recorded key was refused.
    private var status: NSStackView!
    private var statusText: NSTextField!
    // Shown with "Cannot Be Changed": an arrow, a link into Keyboard Shortcuts of System Settings, and where to go next.
    private let systemSettingsArrow = ShortcutPaneController.systemSettingsArrowField()
    private let systemSettingsLink = ShortcutPaneController.systemSettingsLinkField()
    private let systemSettingsGuide = ShortcutPaneController.systemSettingsGuideField()
    /// The guide's line. For a key macOS takes, the arrow and the link follow the guide, so that the warning has its line
    /// to itself.
    private let guideLine = NSStackView()
    private var linkFollowsGuide = false

    override init() {
        searchMode = NSSegmentedControl(labels: [NSLocalizedString("Search by Function", comment: ""), NSLocalizedString("Search by Key", comment: "")],
                                        trackingMode: .selectOne, target: nil, action: nil)
        super.init()
        buildView()
    }

    private func buildView() {
        search.placeholderString = NSLocalizedString("Search commands", comment: "")
        search.delegate = self
        search.identifier = NSUserInterfaceItemIdentifier("shortcut.function")
        searchMode.target = self
        searchMode.action = #selector(changeSearchMode(_:))
        searchMode.selectedSegment = 0
        searchMode.identifier = NSUserInterfaceItemIdentifier("shortcut.mode")
        searchMode.setContentHuggingPriority(.required, for: .horizontal)
        searchMode.setContentCompressionResistancePriority(.required, for: .horizontal)
        let filterTitle = NSLocalizedString("Filter Shortcuts", comment: "")
        filterButton.image = NSImage(systemSymbolName: "line.3.horizontal.decrease.circle", accessibilityDescription: filterTitle)
        filterButton.setButtonType(.momentaryChange)
        filterButton.isBordered = false
        filterButton.imageScaling = .scaleProportionallyUpOrDown
        filterButton.symbolConfiguration = NSImage.SymbolConfiguration(scale: .large)
        filterButton.identifier = NSUserInterfaceItemIdentifier("shortcut.filter")
        filterButton.target = self
        filterButton.action = #selector(showFilterMenu(_:))
        filterButton.setContentHuggingPriority(.required, for: .horizontal)
        filterButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        keySearchView.isHidden = true
        keySearchView.identifier = NSUserInterfaceItemIdentifier("shortcut.key")
        keySearchView.handleEvent = { [weak self] event in self?.handleKeySearchEvent(event) ?? false }
        keySearchView.searchField = search
        keySearchView.clearKey = { [weak self] in self?.clearKeySearch() }
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.identifier = NSUserInterfaceItemIdentifier("shortcut.hint")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        table.delegate = self
        table.dataSource = self
        table.rowHeight = 22
        table.style = .inset
        // Striped, as the lists of TeXShop's Settings › Keyboard.
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(editShortcut(_:))
        table.action = #selector(tableClicked(_:))
        table.beginRecording = { [weak self] row in self?.beginRecording(at: row) }
        let command = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("command"))
        command.title = NSLocalizedString("Command", comment: "")
        command.width = 300
        command.minWidth = 200
        let shortcut = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shortcut"))
        shortcut.title = NSLocalizedString("Shortcut", comment: "")
        shortcut.width = 150
        shortcut.minWidth = 130
        table.addTableColumn(command)
        table.addTableColumn(shortcut)
        scroll.documentView = table
        let restore = smallButton("Restore Default", #selector(restoreShortcut(_:)))
        restore.identifier = NSUserInterfaceItemIdentifier("shortcut.restore")
        let all = smallButton("Restore All…", #selector(restoreAll(_:)))
        all.identifier = NSUserInterfaceItemIdentifier("shortcut.restore-all")
        selectionButtons = [restore]
        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(249), for: .horizontal)
        let buttons = NSStackView(views: [restore, spacer, all])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        recorder.removeButton.target = self
        recorder.removeButton.action = #selector(removeShortcut(_:))
        // A click elsewhere ends the recording and keeps the shortcut; the focus goes where it was going.
        recorder.resigned = { [weak self] in self?.finishRecording(focusingList: false) }
        status = Self.warningLine(" ")
        status.identifier = NSUserInterfaceItemIdentifier("shortcut.status")
        statusText = status.arrangedSubviews.last as? NSTextField
        statusText.identifier = NSUserInterfaceItemIdentifier("shortcut.status-text")
        statusText.alignment = .center
        // The line takes the width of its text, up to the width of the pane, and wraps beyond it.
        statusText.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        status.arrangedSubviews[0].isHidden = true
        // The words, the arrow and the link are centered as one group.
        let mark = status.arrangedSubviews[0]
        for subview in [mark, statusText!] { status.removeArrangedSubview(subview) }
        for subview in [mark, statusText!, systemSettingsArrow, systemSettingsLink] { status.addView(subview, in: .center) }
        // A short gap on each side of the arrow; alignment insets take about 4pt of this spacing.
        status.setCustomSpacing(8, after: statusText)
        status.setCustomSpacing(8, after: systemSettingsArrow)
        status.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        statusText.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        // The words are no wider than the pane allows (updateStatus); the hugging line must not squeeze them further.
        statusText.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultHigh.rawValue + 1), for: .horizontal)
        guideLine.orientation = .horizontal
        guideLine.alignment = .firstBaseline
        guideLine.identifier = NSUserInterfaceItemIdentifier("shortcut.system-settings-guide-line")
        guideLine.addView(systemSettingsGuide, in: .center)
        guideLine.isHidden = true
        // Hidden, the guide leaves the column the height of the status line alone.
        let statusColumn = NSStackView(views: [status, guideLine])
        statusColumn.orientation = .vertical
        statusColumn.alignment = .centerX
        statusColumn.spacing = 2
        statusColumn.identifier = NSUserInterfaceItemIdentifier("shortcut.status-column")
        for subview in [search, filterButton, searchMode, keySearchView, hint, scroll, statusColumn, buttons] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        view.identifier = NSUserInterfaceItemIdentifier("shortcut.commands")
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: filterButton.leadingAnchor, constant: -6),
            filterButton.trailingAnchor.constraint(equalTo: searchMode.leadingAnchor, constant: -8),
            filterButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            search.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            searchMode.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            searchMode.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            keySearchView.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            keySearchView.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            keySearchView.topAnchor.constraint(equalTo: search.topAnchor),
            keySearchView.bottomAnchor.constraint(equalTo: search.bottomAnchor),
            hint.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            scroll.heightAnchor.constraint(equalToConstant: 320),
            statusColumn.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 4),
            statusColumn.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusColumn.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            statusColumn.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            buttons.topAnchor.constraint(equalTo: statusColumn.bottomAnchor, constant: 6),
            buttons.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            buttons.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            buttons.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
        ])
        // The stack's own centering is only priority 250, so a wide guide would keep the status line on the left.
        let statusCenter = status.centerXAnchor.constraint(equalTo: statusColumn.centerXAnchor)
        statusCenter.priority = .defaultHigh
        statusCenter.isActive = true
        updateFilterButton()
        reloadCommands()
    }

    private func smallButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: NSLocalizedString(title, comment: ""), target: self, action: action)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        return button
    }

    // MARK: Listing

    /// The list is made again when the shown keys change, after an assignment and with another filter. The selected row
    /// stays selected: the arrow keys go on from it, and a row in sight that moved stays in sight (TeXShop 6.00).
    private func reloadTable() {
        if editingCommand != nil { endRecording() }
        let selected = selectedRowItem
        let before = table.selectedRow
        // A selected row scrolled out of sight stays out of sight.
        let beforeShown = before >= 0 && before < table.numberOfRows && table.visibleRect.intersects(table.rect(ofRow: before))
        table.reloadData()
        if let selected, selected.inKeySearch == showsKeyResults,
           let row = (0..<table.numberOfRows).first(where: { rowItem(at: $0) === selected.item }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if row != before && beforeShown { table.scrollRowToVisible(row) }
        }
        noteSelectedRow()
        updateStatus()
    }

    private func rowItem(at row: Int) -> NSMenuItem? {
        if showsKeyResults { return searchMatches.indices.contains(row) ? searchMatches[row].item : nil }
        return functionRow(at: row)?.item
    }

    private func noteSelectedRow() {
        selectedRowItem = rowItem(at: table.selectedRow).map { ($0, showsKeyResults) }
    }

    private func reloadFunctionCommands() {
        if let unavailable = store?.unavailableCommands, !unavailable.isEmpty {
            hint.stringValue = "\(NSLocalizedString("Shortcut Unavailable", comment: "")): \(unavailable.joined(separator: ", "))"
        } else {
            hint.stringValue = ""
        }
        let tokens = SettingsWindowController.tokens(search.stringValue)
        // In menu order. A menu item AppKit adds, such as Minimize All, has a shortcut and no command: key search shows
        // it as unchangeable, and so does this list (TeXShop 6.00).
        var byItem: [ObjectIdentifier: ShortcutCommand] = [:]
        for command in store?.commands ?? [] { byItem[ObjectIdentifier(command.item)] = command }
        var rows: [FunctionRow] = []
        let filter = activeFilter
        let shownFiltered = shownFilteredCommandIDs
        var anyMatch = false
        ShortcutKeys.visit(store?.menu) { item, path in
            guard item.submenu == nil, !item.isSeparatorItem, !item.isHidden || item.allowsKeyEquivalentWhenHidden else { return }
            let command = byItem[ObjectIdentifier(item)]
            // An item with no command and no shortcut is not a row of this list.
            if command == nil && item.keyEquivalent.isEmpty { return }
            let matches = self.command(command, matches: filter)
            if matches { anyMatch = true }
            if !matches && !(command.map { shownFiltered.contains($0.commandID) } ?? false) { return }
            let name = command?.path ?? path
            let text = SettingsWindowController.normalized(name)
            guard tokens.allSatisfy({ text.contains($0) }) else { return }
            rows.append(FunctionRow(command: command, item: item, path: name))
        }
        functionRows = rows
        if filter != .all {
            shownFilteredCommandIDs.formUnion(rows.compactMap { $0.command?.commandID })
            // Only when no row matches the filter at all; a search that matches none of them leaves the list empty, as
            // without the filter.
            if !anyMatch && rows.isEmpty {
                hint.stringValue = filter == .changed ? NSLocalizedString("No changed shortcuts.", comment: "")
                    : filter == .assigned ? NSLocalizedString("No command has a shortcut.", comment: "")
                    : NSLocalizedString("Every command has a shortcut.", comment: "")
            }
        }
        reloadTable()
        updateSelectionButtons()
    }

    func reloadCommands() {
        if searchingByKey { updateKeyResults() } else { reloadFunctionCommands() }
    }

    private var activeFilter: Filter { searchingByKey ? .all : filter }

    /// A row's shortcut as the list shows it decides Assigned and Unassigned. A menu item with no command has a shortcut,
    /// or it would not be a row, and it is never changed.
    private func command(_ command: ShortcutCommand?, matches filter: Filter) -> Bool {
        guard filter != .all else { return true }
        guard let command, let store else { return filter == .assigned }
        if filter == .changed { return store.isCustomized(command) }
        return store.shownBinding(for: command).key.isEmpty == (filter == .unassigned)
    }

    /// The filtered list is worked out again from the shortcuts there are now.
    private func forgetShownFilteredCommands() { shownFilteredCommandIDs.removeAll() }

    private func updateFilterButton() {
        let on = filter != .all
        filterButton.isEnabled = !searchingByKey
        // VoiceOver reads the button cell, which names the button after its image, so the image names the filter in use.
        let title = String(format: NSLocalizedString("Filter Shortcuts: %@", comment: ""), filter.title)
        filterButton.image = NSImage(systemSymbolName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
                                     accessibilityDescription: title)
        filterButton.contentTintColor = on ? .controlAccentColor : nil
        filterButton.toolTip = title
        filterButton.setAccessibilityLabel(title)
    }

    func filterMenu() -> NSMenu {
        let menu = NSMenu(title: NSLocalizedString("Filter Shortcuts", comment: ""))
        for choice in Filter.allCases {
            let item = menu.addItem(withTitle: choice.title, action: #selector(chooseFilter(_:)), keyEquivalent: "")
            item.target = self
            item.tag = choice.rawValue
            item.state = choice == filter ? .on : .off
            if choice == .all { menu.addItem(.separator()) }
        }
        return menu
    }

    @objc private func showFilterMenu(_ sender: NSButton) {
        endRecording()
        let bounds = sender.bounds
        filterMenu().popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: sender.isFlipped ? bounds.maxY + 4 : bounds.minY - 4), in: sender)
    }

    @objc private func chooseFilter(_ sender: NSMenuItem) {
        if let choice = Filter(rawValue: sender.tag) { setFilter(choice) }
    }

    func setFilter(_ choice: Filter) {
        endRecording()
        filter = choice
        forgetShownFilteredCommands()
        updateFilterButton()
        reloadCommands()
    }

    /// Shows the commands matching a settings search, as TeXShop does for menu command names.
    func showCommand(_ path: String) {
        stopKeySearch()
        // The command Search Settings found is shown, whatever the filter.
        filter = .all
        updateFilterButton()
        forgetShownFilteredCommands()
        search.stringValue = path
        reloadFunctionCommands()
        if let index = functionRows.firstIndex(where: { $0.command != nil && $0.path == path }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
    }

    func commandPaths() -> [String] {
        (store?.commands ?? []).filter { !$0.item.isHidden || $0.item.allowsKeyEquivalentWhenHidden }.map(\.path)
    }

    func controlTextDidChange(_ notification: Notification) {
        if !searchingByKey { forgetShownFilteredCommands(); reloadCommands() }
    }

    // MARK: Search by key

    @objc private func changeSearchMode(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 0 || searchingByKey { stopKeySearch(); return }
        textQuery = search.stringValue
        searchingByKey = true
        forgetShownFilteredCommands()
        updateFilterButton()
        search.isEditable = false
        searchEvent = nil
        keySearchView.isHidden = false
        search.stringValue = ""
        reloadFunctionCommands()
        search.placeholderString = NSLocalizedString("Press a key", comment: "")
        updateKeyResults()
        window?.makeFirstResponder(keySearchView)
    }

    func stopKeySearch() {
        guard searchingByKey else { return }
        searchingByKey = false
        forgetShownFilteredCommands()
        updateFilterButton()
        searchMode.selectedSegment = 0
        searchEvent = nil
        searchMatches = []
        keySearchView.isHidden = true
        search.isEditable = true
        search.stringValue = textQuery
        search.placeholderString = NSLocalizedString("Search commands", comment: "")
        reloadCommands()
    }

    /// Key search lasts while the focus stays in the menu shortcut controls; the button there acts on the selected match.
    /// Clicking the settings search field or another control ends it, so that typing there edits again (TeXShop 6.00).
    func windowFirstResponderChanged(_ responder: NSResponder?) {
        guard searchingByKey else { return }
        var view = responder as? NSView
        if let text = view as? NSTextView, text.isFieldEditor, let owner = text.delegate as? NSView { view = owner }
        guard let view, !view.isDescendant(of: self.view) else { return }
        stopKeySearch()
    }

    /// Forgets the searched key and waits for the next one, as on entering key search.
    private func clearKeySearch() {
        guard searchingByKey else { return }
        searchEvent = nil
        search.stringValue = ""
        table.deselectAll(nil)
        reloadFunctionCommands()
        updateKeyResults()
        window?.makeFirstResponder(keySearchView)
    }

    /// The settings window passes every key press of the Keyboard category here first:
    /// to the shortcut being recorded, or to the key search.
    func handleKeySearchEvent(_ event: NSEvent) -> Bool {
        if editingCommand != nil, window?.firstResponder === recorder { return handleRecordingEvent(event) }
        guard searchingByKey else { return false }
        guard event.type == .keyDown else { return true }
        if event.modifierFlags.intersection(ShortcutBinding.modifierMask).isEmpty && event.charactersIgnoringModifiers == "\u{1b}" {
            stopKeySearch()
            if window?.isKeyWindow == true { window?.makeFirstResponder(search) }
            return true
        }
        searchEvent = event
        updateKeyResults()
        return true
    }

    private func updateKeyResults() {
        // A new key selects its first match; the same key again keeps the selected match.
        let sameKey = searchEvent != nil && searchEvent === listedSearchEvent
        listedSearchEvent = searchEvent
        searchMatches = []
        var message = NSLocalizedString("Press a key", comment: "")
        if let store, let event = searchEvent {
            let binding = ShortcutKeys.recordedBinding(event, unshifted: event.characters(byApplyingModifiers: []))
            searchMatches = store.matches(for: event)
            // The field shows the key as the shortcut column of the command it runs: comparison keeps the shifted
            // punctuation (| for JIS Shift-¥), the menu spells it ⇧⌘¥. With no match, the recorded key, with the Globe
            // key as the list shows Enter Full Screen's 🌐︎F (TeXShop 6.00).
            if let winner = searchMatches.first(where: \.winner) {
                search.stringValue = shownKey(winner.item, command: winner.command)
            } else {
                search.stringValue = ShortcutKeys.display(key: binding.key, modifiers: binding.modifiers.union(ShortcutKeys.eventGlobeModifier(event)))
            }
            if binding.modifiers.isEmpty && binding.key == "\t" && completionUsesTab() {
                searchMatches = []
                message = NSLocalizedString("This key is reserved for command completion.", comment: "")
            } else if binding.key.isEmpty || !ShortcutKeys.isAllowed(key: binding.key, modifiers: binding.modifiers) {
                message = searchMatches.isEmpty
                    ? NSLocalizedString("This key cannot be used as a shortcut. Use Command or Control with a key, or F1–F20.", comment: "")
                    : NSLocalizedString("This key cannot be assigned to a new shortcut.", comment: "")
            } else {
                message = searchMatches.isEmpty ? NSLocalizedString("No command uses this key.", comment: "") : ""
            }
        }
        hint.stringValue = message
        var value = search.stringValue.isEmpty ? message : "\(search.stringValue). \(message)"
        if searchEvent != nil {
            value += ". " + String.localizedStringWithFormat(NSLocalizedString("Matches: %ld", comment: ""), searchMatches.count)
        }
        keySearchView.setAccessibilityValue(value)
        NSAccessibility.post(element: keySearchView, notification: .valueChanged)
        if window?.isKeyWindow == true {
            NSAccessibility.post(element: keySearchView, notification: .announcementRequested,
                                 userInfo: [.announcement: value, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        reloadTable()
        if !searchMatches.isEmpty && !(sameKey && table.selectedRow >= 0) {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        updateSelectionButtons()
    }

    // MARK: Table

    private var showsKeyResults: Bool { searchingByKey && searchEvent != nil }

    func numberOfRows(in tableView: NSTableView) -> Int {
        showsKeyResults ? searchMatches.count : functionRows.count
    }

    /// Why a key-search match does not run for the searched key; nil for the match that runs.
    private func inactiveReason(for match: ShortcutMatch) -> String? {
        guard !match.winner, let owner = searchMatches.first(where: \.winner) else { return nil }
        return String(format: NSLocalizedString("This shortcut is inactive because it conflicts with “%@” (%@).", comment: ""),
                      owner.path, shownKey(owner.item, command: owner.command))
    }

    /// Why a command's key never reaches TeX2img: a turned-on shortcut of macOS has it. nil when none does (TeXShop 6.00).
    private func systemReason(for command: ShortcutCommand?) -> String? {
        guard let command, let shortcut = store?.systemShortcut(taking: command) else { return nil }
        if let name = shortcut.name, !name.isEmpty {
            return String(format: NSLocalizedString("This shortcut does not reach TeX2img because macOS uses it for “%@”.", comment: ""), name)
        }
        return NSLocalizedString("This shortcut does not reach TeX2img because macOS uses it.", comment: "")
    }

    /// The warning under a row: why a key-search match does not run, or which shortcut of macOS takes a command's key.
    private func warning(at row: Int) -> String? {
        if showsKeyResults {
            guard searchMatches.indices.contains(row) else { return nil }
            return inactiveReason(for: searchMatches[row]) ?? systemReason(for: searchMatches[row].command)
        }
        return systemReason(for: functionRow(at: row)?.command)
    }

    // Ordinary rows draw their text 2pt inside the cell; the warning row lines up with them.
    private static let warningIndent: CGFloat = 2, warningGap: CGFloat = 2, warningBottom: CGFloat = 4, warningSpacing: CGFloat = 4

    /// The yellow triangle of the warnings in the settings, at the size of small text.
    static func warningSymbol() -> NSImageView {
        let configuration = NSImage.SymbolConfiguration(pointSize: NSFont.smallSystemFontSize, weight: .regular)
            .applying(.preferringMulticolor())
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        icon.setAccessibilityElement(false)
        return icon
    }

    /// The warning line used elsewhere in the settings: yellow triangle, small label-colored text.
    static func warningLine(_ text: String) -> NSStackView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .labelColor
        label.identifier = NSUserInterfaceItemIdentifier("shortcut.inactive-reason")
        label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(249), for: .horizontal)
        let warning = NSStackView(views: [warningSymbol(), label])
        warning.orientation = .horizontal
        warning.alignment = .firstBaseline
        warning.spacing = warningSpacing
        warning.translatesAutoresizingMaskIntoConstraints = false
        warning.identifier = NSUserInterfaceItemIdentifier("shortcut.inactive-warning")
        return warning
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard let reason = warning(at: row) else { return tableView.rowHeight }
        let warning = Self.warningLine(reason)
        guard let note = warning.arrangedSubviews.last as? NSTextField, let cell = note.cell else { return tableView.rowHeight }
        let path = NSTextField(labelWithString: " ")
        // The command cell is as wide as its column; the note's frame adds its own alignment insets.
        let insets = note.alignmentRectInsets
        let width = (tableView.tableColumns.first?.width ?? 0) - Self.warningIndent
            - warning.arrangedSubviews[0].intrinsicContentSize.width - Self.warningSpacing + insets.left + insets.right
        let height = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: max(width, 1), height: .greatestFiniteMagnitude)).height
        return ceil(path.intrinsicContentSize.height + Self.warningGap + height + Self.warningBottom + tableView.intercellSpacing.height)
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        guard table.numberOfRows > 0 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let isCommand = tableColumn?.identifier.rawValue == "command"
        let text: String
        var reason: String?
        let command: ShortcutCommand?
        if showsKeyResults {
            guard searchMatches.indices.contains(row) else { return nil }
            let match = searchMatches[row]
            command = match.command
            reason = warning(at: row)
            // The row that runs: a command Settings can change says Assigned; a command macOS keeps, and a menu item
            // with no command, say they cannot be changed (TeXShop 6.00).
            let status = Self.cannotChange(command) ? NSLocalizedString("Cannot Be Changed", comment: "") : NSLocalizedString("Assigned", comment: "")
            text = !isCommand ? shownKey(match.item, command: match.command)
                : reason == nil ? "\(match.path) — \(status)" : match.path
        } else {
            guard let functionRow = functionRow(at: row) else { return nil }
            command = functionRow.command
            text = isCommand ? functionRow.path : shownKey(functionRow.item, command: command)
            reason = isCommand ? systemReason(for: command) : nil
        }
        if !isCommand, let command, command === editingCommand { return recordingCell }
        let unchangeable = Self.cannotChange(command)
        let label = !isCommand && !unchangeable ? shortcutLabel(text) : NSTextField(labelWithString: text)
        // A command whose shortcut macOS keeps, and a menu item with no command, are dimmed and not recorded.
        if unchangeable { label.textColor = .disabledControlTextColor }
        // A custom shortcut is bold with the name of its command, in the full list and in key search (TeXShop 6.00).
        if let command, store?.isCustomized(command) == true, let size = label.font?.pointSize {
            label.font = .boldSystemFont(ofSize: size)
        }
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = isCommand ? text : command?.path ?? text
        guard isCommand, let reason else { return label }
        return cell(with: label, warning: reason)
    }

    /// A command's name with the warning line under it.
    private func cell(with label: NSTextField, warning reason: String) -> NSView {
        let cell = NSView()
        cell.identifier = NSUserInterfaceItemIdentifier("shortcut.inactive-command")
        let warning = Self.warningLine(reason)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(249), for: .horizontal)
        cell.addSubview(label)
        cell.addSubview(warning)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: cell.topAnchor),
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.warningIndent),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            warning.topAnchor.constraint(equalTo: label.bottomAnchor, constant: Self.warningGap),
            warning.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.warningIndent),
            warning.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
        ])
        return cell
    }

    private func shortcutLabel(_ text: String) -> NSTextField {
        let label = ShortcutKeyLabel(labelWithString: text)
        label.press = { [weak self] pressed in
            guard let self else { return }
            self.beginRecording(at: self.table.row(for: pressed))
        }
        return label
    }

    private func command(at row: Int) -> ShortcutCommand? {
        if showsKeyResults { return searchMatches.indices.contains(row) ? searchMatches[row].command : nil }
        return functionRow(at: row)?.command
    }

    private func functionRow(at row: Int) -> FunctionRow? {
        functionRows.indices.contains(row) ? functionRows[row] : nil
    }

    private var selectedCommand: ShortcutCommand? { command(at: table.selectedRow) }

    /// A row whose shortcut Settings cannot record: a command whose key macOS keeps, or a menu item with no command.
    private static func cannotChange(_ command: ShortcutCommand?) -> Bool { command?.managedBySystem ?? true }

    /// The selected row cannot be changed.
    private var selectedRowCannotChange: Bool { table.selectedRow >= 0 && Self.cannotChange(selectedCommand) }

    func tableViewSelectionDidChange(_ notification: Notification) {
        noteSelectedRow()
        updateSelectionButtons()
    }

    private func updateSelectionButtons() {
        for button in selectionButtons { button.isEnabled = selectedCommand.map { !$0.managedBySystem } ?? false }
        updateStatus()
    }

    // MARK: Changing

    private func showError(_ error: String?) {
        guard let error, let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Shortcut Unavailable", comment: "")
        alert.informativeText = error
        alert.beginSheetModal(for: window)
    }

    @objc private func removeShortcut(_ sender: Any?) {
        guard let command = editingCommand ?? selectedCommand, !command.managedBySystem, let store else { return }
        endRecording()
        showError(store.setKey("", modifiers: [], for: command))
        reloadCommands()
    }

    @objc private func restoreShortcut(_ sender: Any?) {
        endRecording()
        guard let command = selectedCommand, !command.managedBySystem, let store else { return }
        // Right after a change of keyboard layout, the keys it shows are worked out first (TeXShop 6.00).
        store.whenKeysOfCurrentLayoutAreKnown { [weak self] in
            guard let self, store.commands.contains(where: { $0 === command }) else { return }
            self.showError(store.restore(command))
            self.reloadCommands()
        }
    }

    /// The user chose Restore All: it is the default button, not red (Human Interface Guidelines, Alerts), and Cancel has
    /// Escape.
    func restoreAllAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Restore all keyboard shortcuts?", comment: "")
        alert.informativeText = NSLocalizedString("Custom menu shortcuts will be removed.", comment: "")
        alert.addButton(withTitle: NSLocalizedString("Restore All", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "")).keyEquivalent = "\u{1b}"
        return alert
    }

    @objc private func restoreAll(_ sender: Any?) {
        endRecording()
        guard let window, window.attachedSheet == nil, let store else { return }
        restoreAllAlert().beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            // After Restore All the filtered list is worked out again.
            self?.forgetShownFilteredCommands()
            store.restoreAll()
            self?.reloadCommands()
        }
    }

    // MARK: Recording in the list

    private func row(for command: ShortcutCommand?) -> Int {
        guard let command else { return -1 }
        return (0..<table.numberOfRows).first { self.command(at: $0) === command } ?? -1
    }

    private func reloadShortcutCell(at row: Int) {
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier("shortcut"))
        guard row >= 0, row < table.numberOfRows, column >= 0 else { return }
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
    }

    /// The double action, and Return in the list.
    @objc private func editShortcut(_ sender: Any?) {
        beginRecording(at: (sender as AnyObject?) === table ? table.clickedRow : table.selectedRow)
    }

    /// A single click on the shortcut of the row that was already selected.
    @objc private func tableClicked(_ sender: Any?) {
        let row = table.clickedRow
        guard row >= 0, row == table.rowSelectedAtMouseDown,
              table.clickedColumn == table.column(withIdentifier: NSUserInterfaceItemIdentifier("shortcut")) else { return }
        beginRecording(at: row)
    }

    func beginRecording(at row: Int) {
        guard let command = command(at: row), !command.managedBySystem, let window, window.attachedSheet == nil else { return }
        if editingCommand !== command {
            endRecording()
            // A row whose recording ended by a click elsewhere may still hold the field.
            let stale = table.row(for: recordingCell)
            if stale >= 0 && stale != row { reloadShortcutCell(at: stale) }
            if table.selectedRow != row { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
            editingCommand = command
            capturedBinding = nil
            capturedBindings = []
            recordingError = nil
            updateRecorder()
            reloadShortcutCell(at: row)
            table.scrollRowToVisible(row)
        }
        // The field is in the row before it takes the keys.
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier("shortcut"))
        if recorder.window !== window && column >= 0 { _ = table.view(atColumn: column, row: row, makeIfNecessary: true) }
        if recorder.window !== window { endRecording(); return }
        window.makeFirstResponder(recorder)
        updateStatus()
    }

    /// Ends recording and keeps the shortcut as it is now; the list takes the focus the recorder had.
    func endRecording() { finishRecording(focusingList: true) }

    private func finishRecording(focusingList: Bool) {
        guard let command = editingCommand, !endingRecording else { return }
        endingRecording = true
        defer { endingRecording = false }
        editingCommand = nil
        capturedBinding = nil
        capturedBindings = []
        recordingError = nil
        if focusingList {
            if let window, window.firstResponder === recorder { window.makeFirstResponder(table) }
            reloadShortcutCell(at: row(for: command))
            recordingCell.removeFromSuperview()
        } else {
            // The recorder is resigning: the row shows its shortcut again once the focus has moved.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.editingCommand !== command else { return }
                self.reloadShortcutCell(at: self.row(for: command))
                if self.editingCommand == nil { self.recordingCell.removeFromSuperview() }
            }
        }
        updateStatus()
    }

    var isRecording: Bool { editingCommand != nil }

    /// Escape and Return end recording, Tab moves on, Delete removes the shortcut; any other key may become it.
    private func handleRecordingEvent(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return true }
        let key = event.charactersIgnoringModifiers ?? ""
        let c = key.utf16.count == 1 ? Int(key.utf16.first!) : 0
        let flags = event.modifierFlags.intersection(ShortcutBinding.modifierMask)
        if flags.isEmpty && (c == 27 || c == 13 || c == 3) { endRecording(); return true }
        if (c == 9 || c == 25) && flags.subtracting(.shift).isEmpty {
            let window = self.window
            endRecording()
            if c == 25 || flags.contains(.shift) { window?.selectPreviousKeyView(nil) } else { window?.selectNextKeyView(nil) }
            return true
        }
        if flags.isEmpty && (c == 127 || c == 8 || c == NSDeleteFunctionKey) { removeShortcut(nil); return true }
        record(event)
        return true
    }

    private func updateRecorder() {
        guard let command = editingCommand else { return }
        // An empty field, as in Xcode, for a command without a shortcut (the list shows a dash).
        // A key macOS takes first is still the command's, though the menu does not show it.
        let hasKey = !(store?.shownBinding(for: command).key.isEmpty ?? command.item.keyEquivalent.isEmpty)
        let current = hasKey ? shownKey(command.item, command: command) : ""
        recorder.shortcut = capturedBinding.map { ShortcutKeys.display(key: $0.key, modifiers: $0.modifiers) } ?? current
        recorder.removeButton.isHidden = !hasKey
        recordingCell.warning.isHidden = recordingError == nil
    }

    /// The line under the list: why a recorded key was refused, that the selected row cannot be changed, or otherwise
    /// the selected command's default.
    private func updateStatus() {
        guard let statusText else { return }
        var error = editingCommand != nil ? recordingError : nil
        let command = editingCommand ?? selectedCommand
        // The key of the selected command, or the key just recorded, that a shortcut of macOS takes first (TeXShop 6.00).
        let system = error == nil ? command.flatMap { store?.systemShortcut(taking: $0) } : nil
        if system != nil { error = systemReason(for: command) }
        var text = error
        if text == nil, editingCommand == nil, selectedRowCannotChange { text = NSLocalizedString("Cannot Be Changed", comment: "") }
        if text == nil, let command {
            // The default as the current keyboard layout shows it (on a French layout, Command-& for Command-1).
            let shown = store?.displayDefaultKey(for: command)
                ?? ShortcutKeys.display(key: command.defaultKey, modifiers: command.defaultModifiers)
            text = command.defaultKey.isEmpty ? NSLocalizedString("Default shortcut: None", comment: "")
                : String(format: NSLocalizedString("Default shortcut: %@", comment: ""), shown)
        }
        // A blank line keeps the list and the buttons where they are.
        statusText.stringValue = text?.isEmpty == false ? text! : " "
        status.arrangedSubviews[0].isHidden = error == nil
        // A row that cannot be changed here may be changed in App Shortcuts of System Settings (TeXShop 6.00); a key
        // macOS takes, in the group of System Settings that has it.
        let showSystemSettings = system != nil || (error == nil && editingCommand == nil && selectedRowCannotChange)
        let guide = system == nil ? NSLocalizedString("To change it in System Settings, choose “App Shortcuts” in the sidebar.", comment: "")
            : system?.category.flatMap { $0.isEmpty ? nil : String(format: NSLocalizedString("Choose “%@” in the sidebar.", comment: ""), $0) }
        if let guide, systemSettingsGuide.stringValue != guide { systemSettingsGuide.stringValue = guide }
        let showGuide = showSystemSettings && guide != nil
        systemSettingsArrow.isHidden = !showSystemSettings
        systemSettingsLink.isHidden = !showSystemSettings
        systemSettingsGuide.isHidden = !showGuide
        guideLine.isHidden = !showGuide
        placeSystemSettingsLink(afterGuide: system != nil && showGuide)
        // Each line is as wide as the pane allows: the words wrap only when that is not enough, not because the arrow and
        // the link sit beside them.
        let width = view.bounds.width - 24
        let link = 8 + systemSettingsArrow.intrinsicContentSize.width + 8 + systemSettingsLink.intrinsicContentSize.width
        let room = width - (error == nil ? 0 : status.arrangedSubviews[0].fittingSize.width + status.spacing)
            - (systemSettingsLink.isHidden || linkFollowsGuide ? 0 : link)
        statusText.preferredMaxLayoutWidth = max(room, 120)
        systemSettingsGuide.preferredMaxLayoutWidth = max(width - (linkFollowsGuide ? link : 0), 120)
    }

    /// The arrow and the link follow the status words, or the guide.
    private func placeSystemSettingsLink(afterGuide: Bool) {
        guard linkFollowsGuide != afterGuide else { return }
        linkFollowsGuide = afterGuide
        let from = afterGuide ? status! : guideLine, to = afterGuide ? guideLine : status!
        for field in [systemSettingsArrow, systemSettingsLink] { from.removeView(field) }
        for field in [systemSettingsArrow, systemSettingsLink] { to.addView(field, in: .center) }
        to.setCustomSpacing(8, after: afterGuide ? systemSettingsGuide : statusText)
        to.setCustomSpacing(8, after: systemSettingsArrow)
    }

    /// Keyboard Shortcuts of System Settings opens from this anchor. App Shortcuts, a section of it, has no anchor of its
    /// own (an unknown anchor stays on the Keyboard page), so the guide names it.
    static let systemShortcutSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")!

    private static func systemSettingsArrowField() -> NSTextField {
        let arrow = NSTextField(labelWithString: "→")
        arrow.identifier = NSUserInterfaceItemIdentifier("shortcut.system-settings-arrow")
        // The label's cell is the accessibility element.
        arrow.cell?.setAccessibilityElement(false)
        arrow.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        arrow.textColor = .labelColor
        arrow.isHidden = true
        arrow.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        return arrow
    }

    private static func systemSettingsLinkField() -> NSTextField {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let link = NSTextField(labelWithString: NSLocalizedString("Change in System Settings…", comment: ""))
        link.identifier = NSUserInterfaceItemIdentifier("shortcut.system-settings")
        link.font = font
        link.alignment = .natural
        link.isSelectable = true
        link.isEditable = false
        link.allowsEditingTextAttributes = true
        link.drawsBackground = false
        link.isBordered = false
        link.isHidden = true
        link.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        link.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        let styled = NSMutableAttributedString(attributedString: link.attributedStringValue)
        let whole = NSRange(location: 0, length: styled.length)
        styled.addAttribute(.font, value: font, range: whole)
        // A foreground color would replace the link color. NSWorkspace opens this URL with no permission prompt.
        styled.removeAttribute(.foregroundColor, range: whole)
        styled.addAttribute(.link, value: systemShortcutSettingsURL, range: whole)
        styled.addAttribute(.underlineStyle, value: 0, range: whole)
        link.attributedStringValue = styled
        return link
    }

    private static func systemSettingsGuideField() -> NSTextField {
        // Conditional, so it describes the link rather than telling everyone to change the shortcut.
        let guide = NSTextField(wrappingLabelWithString: NSLocalizedString("To change it in System Settings, choose “App Shortcuts” in the sidebar.", comment: ""))
        guide.identifier = NSUserInterfaceItemIdentifier("shortcut.system-settings-guide")
        guide.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        guide.textColor = .secondaryLabelColor
        guide.alignment = .center
        guide.isHidden = true
        guide.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultHigh.rawValue + 1), for: .horizontal)
        return guide
    }

    private func showRecordingError(_ error: String) {
        recordingError = error
        updateRecorder()
        updateStatus()
        if window?.isKeyWindow == true {
            NSAccessibility.post(element: recorder, notification: .announcementRequested,
                                 userInfo: [.announcement: error, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    /// A key pressed while recording becomes the shortcut at once when it can; otherwise the reason shows under the list.
    private func record(_ event: NSEvent) {
        let key = ShortcutKeys.character(for: event)
        let flags = event.modifierFlags.intersection(ShortcutBinding.modifierMask)
        if let globe = ShortcutKeys.globeRecordingRefusal(event) {
            capturedBinding = nil
            capturedBindings = []
            showRecordingError(globe)
            return
        }
        guard !key.isEmpty, ShortcutKeys.isAllowed(key: key, modifiers: flags) else {
            capturedBinding = nil
            capturedBindings = []
            showRecordingError(NSLocalizedString("This key cannot be used as a shortcut. Use Command or Control with a key, or F1–F20.", comment: ""))
            return
        }
        capturedBindings = ShortcutKeys.eventBindings(event, unshifted: event.characters(byApplyingModifiers: []))
        capturedBinding = capturedBindings.first
        recordingError = nil
        updateRecorder()
        applyCapturedShortcut()
    }

    private func conflictForCapturedShortcut() -> String? {
        guard let store, let binding = capturedBinding else { return nil }
        var conflicts: [String] = []
        for spelling in capturedBindings.isEmpty ? [binding] : capturedBindings {
            if let path = store.conflict(for: spelling, except: editingCommand?.item), !conflicts.contains(path) { conflicts.append(path) }
        }
        if conflicts.isEmpty { return nil }
        if conflicts.count == 1 { return String(format: NSLocalizedString("This shortcut is already used by “%@”.", comment: ""), conflicts[0]) }
        return String(format: NSLocalizedString("This shortcut is already used by:\n%@", comment: ""), conflicts.joined(separator: "\n"))
    }

    /// A key in use by another command is refused and recording goes on.
    private func applyCapturedShortcut() {
        guard let store, let binding = capturedBinding, let command = editingCommand else { return }
        // Right after a change of keyboard layout, the keys it shows are worked out first (TeXShop 6.00): the key is then
        // judged as the menu shows the other keys.
        guard store.knowsKeysOfCurrentLayout else {
            store.whenKeysOfCurrentLayoutAreKnown { [weak self] in
                guard let self, self.editingCommand === command, self.capturedBinding == binding else { return }
                self.assignCapturedShortcut()
            }
            return
        }
        assignCapturedShortcut()
    }

    private func assignCapturedShortcut() {
        guard let store, let binding = capturedBinding, let command = editingCommand else { return }
        if let conflict = conflictForCapturedShortcut() {
            showRecordingError(conflict)
            return
        }
        if let error = store.setKey(binding.key, modifiers: binding.modifiers, for: command) {
            showRecordingError(error)
            return
        }
        endRecording()
        reloadCommands()
    }
}
