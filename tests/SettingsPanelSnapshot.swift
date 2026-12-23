import AppKit
import Carbon.HIToolbox
import ObjectiveC

// Builds the settings window with the product code and a stand-in for ControllerG,
// checks its structure, and renders every category off screen. No window is shown.
// Run through tests/test_settings_panel.py.

final class ControllerG: NSObject {
    /// The settings code keeps its values here, in memory, and does not save the window frame.
    let settingsDefaults: UserDefaults = MemoryDefaults()
    let settingsFrameAutosaveName = ""
    var flashInMovingCheckBox: NSSwitch!
    var highlightContentCheckBox: NSSwitch!
    var beepCheckBox: NSSwitch!
    var flashBackgroundCheckBox: NSSwitch!
    var checkBraceCheckBox: NSButton!
    var checkBracketCheckBox: NSButton!
    var checkSquareCheckBox: NSButton!
    var checkParenCheckBox: NSButton!
    var fontTextField: NSTextField!
    var fontDefaultButton: NSButton!
    var tabWidthTextField: NSTextField!
    var tabWidthStepper: NSStepper!
    var tabIndentCheckBox: NSSwitch!
    var wrapLineCheckBox: NSSwitch!
    var showTabCharacterCheckBox: NSSwitch!
    var showSpaceCharacterCheckBox: NSSwitch!
    var showNewLineCharacterCheckBox: NSSwitch!
    var showFullwidthSpaceCharacterCheckBox: NSSwitch!
    var commandCompletionKeyPopUp: NSPopUpButton!
    var autoRestoreCheckBox: NSSwitch!
    var transparentCheckBox: NSSwitch!
    var plainTextCheckBox: NSSwitch!
    var deleteDisplaySizeCheckBox: NSSwitch!
    var mergeOutputsCheckBox: NSSwitch!
    var keepPageSizeCheckBox: NSSwitch!
    var showOutputWindowCheckBox: NSSwitch!
    var sendNotificationCheckBox: NSSwitch!
    var previewCheckBox: NSSwitch!
    var deleteTmpFileCheckBox: NSSwitch!
    var toClipboardCheckBox: NSSwitch!
    var embedSourceCheckBox: NSSwitch!
    var autoPasteCheckBox: NSSwitch!
    var autoPasteDestinationPopUpButton: NSPopUpButton!
    var embedInIllustratorCheckBox: NSSwitch!
    var ungroupCheckBox: NSSwitch!
    var resolutionTextField: NSTextField!
    var dpiTextField: NSTextField!
    var leftMarginTextField: NSTextField!
    var rightMarginTextField: NSTextField!
    var topMarginTextField: NSTextField!
    var bottomMarginTextField: NSTextField!
    var resolutionStepper: NSStepper!
    var dpiStepper: NSStepper!
    var leftMarginStepper: NSStepper!
    var rightMarginStepper: NSStepper!
    var topMarginStepper: NSStepper!
    var bottomMarginStepper: NSStepper!
    var marginRatioLock: MarginRatioLock!
    var latexPathTextField: NSTextField!
    var dviDriverPathTextField: NSTextField!
    var gsPathTextField: NSTextField!
    var guessCompilationButton: NSSwitch!
    var numberOfCompilationTextField: NSTextField!
    var numberOfCompilationStepper: NSStepper!
    var textPdfCheckBox: NSSwitch!
    var ignoreErrorCheckBox: NSSwitch!
    var utfExportCheckBox: NSSwitch!
    var encodingPopUpButton: NSPopUpButton!
    var unitPopUp: NSPopUpButton!
    var priorityPopUp: NSPopUpButton!
    var workInInputFileDirectoryCheckBox: NSSwitch!
    var fillColorWell: NSColorWell!
    var makeatletterEnabledCheckBox: NSSwitch!
    var highlightFullwidthCharactersCheckBox: NSSwitch!
    var autoDetectionTargetPopUp: NSPopUpButton!
    var spaceCharacterKindPopUp: NSPopUpButton!
    var fullwidthSpaceCharacterKindPopUp: NSPopUpButton!
    var returnCharacterKindPopUp: NSPopUpButton!
    var tabCharacterKindPopUp: NSPopUpButton!
    var pageBoxPopUp: NSPopUpButton!
    var delayTextField: NSTextField!
    var delayStepper: NSStepper!
    var loopCountTextField: NSTextField!
    var loopCountStepper: NSStepper!
    var settingsWindowController: SettingsWindowController!
    var themeSettings: ThemeSettingsController!
    var updateCheckSwitch: NSSwitch!
    var settingsDependentRows: [SettingsDependentRow: SettingsRowView] = [:]
    var shortcutPane: ShortcutPaneController!
    var heldKeyMonitor: Any?
    var cuiToolInstallButton: NSButton!
    var cuiToolStatusView: NSImageView!
    var cuiToolStatusTextField: NSTextField!
    var automationStatusLamps: [(view: NSImageView, text: NSTextField)] = []
    var automationRequestButtons: [NSButton] = []
    var automationRequests: Set<Int32> = []
    var accessibilityStatusView: NSImageView!
    var accessibilityStatusTextField: NSTextField!
    var accessibilityRequestButton: NSButton!
    var automationStatusReader: AutomationStatusReader?
    var themeChanges = 0

    @objc func preferencesChanged(_ sender: Any) { updateSettingsDependencies() }
    @objc func refreshTextView(_ sender: Any) {}
    @objc func colorSettingChanged(_ sender: Any) {}
    @objc func installCUITool(_ sender: Any) {}
    @objc func showProfilesWindow(_ sender: Any) {}
    @objc func searchPrograms(_ sender: Any) {}
    @objc func openTempDir(_ sender: Any) {}
    @objc func openSystemPreferencePane(_ sender: Any) {}
    @objc func openAccessibilityPreferencePane(_ sender: Any) {}
    func showPermissionError(_ permission: PrivacyPermission, appName: String?) {}
    @objc func showFontPanelOfSource(_ sender: Any) {}
    @objc func restoreDefaultSourceFont(_ sender: Any) {}
    @objc func tabWidthStepperPressed(_ sender: Any) {}
    @objc func invisibleCharacterKindChanged(_ sender: Any?) {}
    @objc func fullwidthHighlightChanged(_ sender: Any?) {}
    // As the product's editors: the colors of the themes in use, last given, are compared with those read again.
    var appliedThemeColors: [NSObject]?
    func themeColorsInUse() -> [NSObject] {
        [false, true].flatMap { dark in
            ThemeRole.allCases.map { ThemeLibrary.shared.color($0, lightTitle: themeSettings.lightTitle, darkTitle: themeSettings.darkTitle, dark: dark) }
        }
    }
    func themeColorsChanged() {
        themeChanges += 1
        appliedThemeColors = themeColorsInUse()
    }
    func themeColorsMayHaveChanged() {
        if appliedThemeColors != themeColorsInUse() { themeColorsChanged() }
    }
    func themeSampleSettings() -> ThemeSampleSettings {
        ThemeSampleSettings(font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), atIsLetter: false, tabMarker: "‣")
    }
    var themeRenames: [String] = []
    func themeWasRenamed(from old: String, to new: String) { themeRenames.append("\(old) → \(new)") }
}

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

func all<T>(_ type: T.Type, in view: NSView) -> [T] {
    ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
}

/// Lays a view out by its constraints at a width and its fitting height, as the settings window does.
func layOut(_ view: NSView, width: CGFloat) -> NSView {
    let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
    view.removeFromSuperview()
    view.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(view)
    NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        view.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    host.layoutSubtreeIfNeeded()
    let height = ceil(view.fittingSize.height)
    host.setFrameSize(NSSize(width: width, height: height))
    host.layoutSubtreeIfNeeded()
    return host
}

func render(_ view: NSView, width: CGFloat, appearance: NSAppearance.Name, to url: URL) {
    let host = layOut(view, width: width)
    host.appearance = NSAppearance(named: appearance)
    host.wantsLayer = true
    host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.appearance!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (appearance == .darkAqua ? NSColor(white: 0.12, alpha: 1) : NSColor.white).setFill()
        host.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        host.cacheDisplay(in: host.bounds, to: rep)
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    view.removeFromSuperview()
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let language = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "en"
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
check(ThemeStore.userDirectory.path.hasPrefix(NSTemporaryDirectory()) || ThemeStore.userDirectory.path.contains("/settings-home/"),
      "the theme directory must be inside the test home: \(ThemeStore.userDirectory.path)")
ThemeLibrary.shared.prepare(defaults: MemoryDefaults())
let controller = ControllerG()
controller.buildSettingsWindow()
let settings = controller.settingsWindowController!

// A fresh installation starts with the values of the settings window of TeX2img 2.x (its MainMenu.xib).
let defaultFields: [NSTextField] = [controller.resolutionTextField, controller.dpiTextField, controller.numberOfCompilationTextField,
    controller.tabWidthTextField, controller.delayTextField, controller.loopCountTextField, controller.topMarginTextField, controller.leftMarginTextField]
let defaultNumbers: [Double] = defaultFields.map { $0.doubleValue }
check(defaultNumbers == [5, 72, 3, 4, 1, 0, 0, 0], "default numbers: \(defaultNumbers)")
check(controller.resolutionStepper.doubleValue == 5 && controller.numberOfCompilationStepper.doubleValue == 3, "default stepper values")
check(controller.autoDetectionTargetPopUp.titleOfSelectedItem == "pLaTeX + dvipdfmx", "default compiler")
check(controller.pageBoxPopUp.titleOfSelectedItem == "CropBox", "default page box")
check(controller.unitPopUp.titleOfSelectedItem == "px" && controller.priorityPopUp.selectedTag() == 1, "default unit and priority")
let defaultOn: [NSSwitch] = [controller.transparentCheckBox, controller.previewCheckBox, controller.sendNotificationCheckBox,
    controller.deleteTmpFileCheckBox, controller.embedSourceCheckBox, controller.showOutputWindowCheckBox, controller.guessCompilationButton,
    controller.autoRestoreCheckBox, controller.wrapLineCheckBox, controller.tabIndentCheckBox, controller.showSpaceCharacterCheckBox,
    controller.showTabCharacterCheckBox, controller.showNewLineCharacterCheckBox, controller.showFullwidthSpaceCharacterCheckBox,
    controller.makeatletterEnabledCheckBox, controller.highlightFullwidthCharactersCheckBox, controller.flashInMovingCheckBox, controller.highlightContentCheckBox, controller.beepCheckBox,
    controller.flashBackgroundCheckBox]
check(defaultOn.allSatisfy { $0.state == .on }, "switches on by default")
let defaultBrackets: [NSButton] = [controller.checkBraceCheckBox, controller.checkBracketCheckBox, controller.checkParenCheckBox,
    controller.checkSquareCheckBox]
check(defaultBrackets.allSatisfy { $0.state == .on }, "brackets to match by default")
let defaultOff: [NSSwitch] = [controller.toClipboardCheckBox, controller.mergeOutputsCheckBox, controller.textPdfCheckBox,
    controller.ignoreErrorCheckBox, controller.utfExportCheckBox, controller.keepPageSizeCheckBox]
check(defaultOff.allSatisfy { $0.state == .off }, "switches off by default")
check(controller.fillColorWell.color.usingColorSpace(.sRGB).map { $0.redComponent > 0.99 && $0.greenComponent > 0.99 && $0.blueComponent > 0.99 } == true,
      "white fill by default")
check(settings.window?.isVisible == false, "the settings window stays hidden")
// The lock of the ratio of the margins (issue #107) is a row of its own in Margins, open by default.
let marginLock = controller.marginRatioLock!
check(!marginLock.isLocked && marginLock.button.image != nil && marginLock.button.alternateImage != nil, "the margin lock is open by default")
check(all(NSButton.self, in: settings.category("Image")!.view).contains { $0 === marginLock.button }, "the margin lock is in Image")
check([controller.topMarginStepper, controller.bottomMarginStepper, controller.leftMarginStepper, controller.rightMarginStepper]
      .allSatisfy { $0!.target === marginLock }, "the margin steppers go through the lock")
check(settings.categories.map(\.identifier) == ["General", "Image", "Conversion", "After Generation", "Editor", "Keyboard", "Appearance"],
      "category order: Keyboard after Editor, as in TeXShop 6.00")

controller.themeSettings.prepareForDisplay(dark: false)
// The font row as a new user sees it (SourceFont.displayName).
controller.fontTextField.stringValue = "SF Mono Regular - 13.0pt"
// The theme colors stand three to a row, in columns that line up from group to group (TeXShop 6.00); the window is
// never too narrow for them.
let colorGrids = all(NSGridView.self, in: settings.category("Appearance")!.view).filter { $0.identifier?.rawValue == "settings.color-grid" }
check(colorGrids.count == 4 && colorGrids.allSatisfy { $0.numberOfColumns == 3 }, "four color groups of three columns")
check(Set(colorGrids.map { $0.column(at: 0).width }).count == 1, "the columns line up from group to group")
let paneWidth = max(640, settings.minimumContentWidth)
check(settings.minimumContentWidth >= SettingsUI.colorGridWidth(columnWidth: colorGrids[0].column(at: 0).width) + SettingsUI.paneContentInsets,
      "the narrowest pane holds three columns: \(settings.minimumContentWidth)")
check(settings.window!.contentMinSize.width >= settings.minimumContentWidth + SettingsWindowController.sidebarMinimumWidth,
      "the window is wide enough for the narrowest sidebar and pane: \(settings.window!.contentMinSize.width)")
print("Narrowest pane: \(settings.minimumContentWidth), window: \(settings.window!.contentMinSize.width)")

// Structure: a header card in each pane, every group has a heading and a card, toggles are switches.
var report: [String] = []
for category in settings.categories {
    let pane = category.view
    let headers = all(NSView.self, in: pane).filter { $0.identifier?.rawValue == "category.header" }
    check(headers.count == 1, "\(category.identifier): one header card")
    let groups = all(NSView.self, in: pane).filter { $0.identifier?.rawValue == "group" }
    let headings = all(NSTextField.self, in: pane).filter { $0.identifier?.rawValue == "group.heading" }
    check(groups.count == headings.count && !groups.isEmpty, "\(category.identifier): every group has a heading")
    let switches = all(NSSwitch.self, in: pane)
    check(switches.allSatisfy { $0.controlSize == .small }, "\(category.identifier): small switches")
    let rows = all(SettingsRowView.self, in: pane)
    report.append("\(category.identifier): groups=\(groups.count) rows=\(rows.count) switches=\(switches.count)")
    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
        if category.identifier == "Appearance" { controller.themeSettings.prepareForDisplay(dark: appearance == .darkAqua) }
        let name = "\(language)-\(category.identifier.replacingOccurrences(of: " ", with: "_"))-\(appearance == .aqua ? "light" : "dark").png"
        render(pane, width: paneWidth, appearance: appearance, to: output.appendingPathComponent(name))
    }
}
// Other Applications: a row for each permission that pasting and placing need, each opening its own page of System
// Settings (Automation, and Accessibility for the keystroke that pastes).
let afterGeneration = settings.category("After Generation")!.view
func permissionRow(_ action: Selector) -> (buttons: Int, texts: [String]) {
    let buttons = all(NSButton.self, in: afterGeneration).filter { $0.action == action && $0.target === controller }
    var ancestor = buttons.first?.superview
    while let view = ancestor, !(view is SettingsRowView) { ancestor = view.superview }
    return (buttons.count, ancestor.map { all(NSTextField.self, in: $0).map(\.stringValue) } ?? [])
}
let automationRow = permissionRow(#selector(ControllerG.openSystemPreferencePane(_:)))
let accessibilityRow = permissionRow(#selector(ControllerG.openAccessibilityPreferencePane(_:)))
check(automationRow.buttons == 1 && automationRow.texts.contains(NSLocalizedString("Permission to control other applications", comment: ""))
      && automationRow.texts.contains(NSLocalizedString("Pasting and placing need this permission.", comment: "")),
      "the Automation row: \(automationRow)")
check(accessibilityRow.buttons == 1 && accessibilityRow.texts.contains(NSLocalizedString("Permission to send keystrokes", comment: ""))
      && accessibilityRow.texts.contains(NSLocalizedString("Pasting needs this permission too.", comment: "")),
      "the Accessibility row: \(accessibilityRow)")

// A long font name is cut at its end, and leaves the title of the row and both buttons whole (TeXShop 6.01).
controller.fontTextField.stringValue = "Hiragino Kaku Gothic StdN W8 Extra Long Name For Testing - 13.0pt"
do {
    let editor = settings.category("Editor")!.view
    _ = layOut(editor, width: settings.minimumContentWidth)
    let buttons = all(NSButton.self, in: editor).filter { $0.target === controller &&
        ($0.action == #selector(ControllerG.restoreDefaultSourceFont(_:)) || $0.action == #selector(ControllerG.showFontPanelOfSource(_:))) }
    check(buttons.count == 2, "the font row has Restore Default and Select…")
    for button in buttons {
        check(button.frame.width >= button.fittingSize.width - 1, "“\(button.title)” is whole beside a long font name: \(button.frame.width) for \(button.fittingSize.width)")
    }
    let name = controller.fontTextField!.convert(controller.fontTextField.bounds, to: editor)
    let restore = buttons.first { $0.action == #selector(ControllerG.restoreDefaultSourceFont(_:)) }.map { $0.convert($0.bounds, to: editor) }
    let select = buttons.first { $0.action == #selector(ControllerG.showFontPanelOfSource(_:)) }.map { $0.convert($0.bounds, to: editor) }
    check(restore != nil && select != nil && name.maxX <= restore!.minX + 0.5 && restore!.maxX <= select!.minX + 0.5,
          "the font row reads name, Restore Default, Select…")
    check(name.width > 40, "the font name keeps some room: \(name.width)")
    // At the default width too, a long name stops at 240 points, and the title of the row is whole (TeXShop 6.01).
    _ = layOut(editor, width: settings.minimumContentWidth + SettingsWindowController.sidebarWidth - SettingsWindowController.sidebarMinimumWidth)
    // Measured as the constraint is, by the alignment rectangle (a label's frame is a little wider).
    let wideName = controller.fontTextField.alignmentRect(forFrame: controller.fontTextField.frame)
    check(wideName.width <= 240.5 && wideName.width > 200, "a long font name is at most 240 points wide: \(wideName.width)")
    let fontRow = all(SettingsRowView.self, in: editor).first { $0.searchTitle == NSLocalizedString("Font", comment: "") }
    if let title = fontRow?.titleLabel {
        check(title.frame.width >= title.fittingSize.width - 1, "the title of the font row is whole: \(title.frame.width) for \(title.fittingSize.width)")
    } else {
        check(false, "the font row has its title")
    }
    // The search of Settings finds the row by its buttons (TeXShop 6.01).
    let entries = SettingsWindowController.searchEntries(in: editor).filter { $0.row === fontRow }
    check(entries.contains { $0.note.contains(NSLocalizedString("Restore Default", comment: "")) && $0.note.contains(NSLocalizedString("Select…", comment: "")) },
          "the font row is found by Restore Default and Select…: \(entries.map(\.note))")
    editor.removeFromSuperview()
}

// Every label of the cards and the title of each category show their whole text, at the default width and at the
// narrowest the window allows (TeXShop 6.00): a one-line label is as wide as its text, a wrapping one as tall. Labels that are meant to truncate, and the lists, are left out.
for width in [settings.minimumContentWidth + SettingsWindowController.sidebarWidth - SettingsWindowController.sidebarMinimumWidth,
              settings.minimumContentWidth] {
    for category in settings.categories {
        if category.identifier == "Appearance" { controller.themeSettings.prepareForDisplay(dark: false) }
        _ = layOut(category.view, width: width)
        for label in all(NSTextField.self, in: category.view) where !label.isEditable && !label.isBezeled && !label.isHiddenOrHasHiddenAncestor {
            var ancestor = label.superview
            while let view = ancestor, !(view is NSTableView) { ancestor = view.superview }
            guard ancestor == nil, label.lineBreakMode != .byTruncatingTail, label.lineBreakMode != .byTruncatingMiddle,
                  let cell = label.cell, !label.stringValue.isEmpty else { continue }
            let place = "\(category.identifier) at \(width): “\(label.stringValue)”"
            if cell.wraps {
                // Measured as the same text wraps in a label of its own, so that a label cut to fewer lines is found
                // (TeXShop 6.00).
                let measure = NSTextField(wrappingLabelWithString: label.stringValue)
                measure.font = label.font
                let needed = measure.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: .greatestFiniteMagnitude)).height
                check(label.frame.height >= needed - 1, "\(place) is \(label.frame.height) high for \(needed)")
            } else {
                check(label.frame.width >= cell.cellSize.width - 1, "\(place) is \(label.frame.width) wide for \(cell.cellSize.width)")
            }
            let frame = label.convert(label.bounds, to: category.view)
            check(category.view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(place) stays inside its pane")
        }
        category.view.removeFromSuperview()
    }
}

let invisibleWidths = Set([controller.spaceCharacterKindPopUp, controller.fullwidthSpaceCharacterKindPopUp,
                            controller.returnCharacterKindPopUp, controller.tabCharacterKindPopUp].map { $0!.frame.width })
check(invisibleWidths.count == 1, "the invisible-character menus share one width")
// Check boxes remain only for the brackets to match, as in TeXShop.
let editorBoxes = all(NSButton.self, in: settings.category("Editor")!.view).filter { ["{ }", "( )", "[ ]", "< >"].contains($0.title) }
check(editorBoxes.count == 4, "bracket check boxes")

// Dependencies dim the child rows.
controller.keepPageSizeCheckBox.state = .off
controller.mergeOutputsCheckBox.state = .on
controller.toClipboardCheckBox.state = .off
controller.embedInIllustratorCheckBox.state = .off
controller.updateSettingsDependencies()
check(controller.settingsDependentRows[.pageBox]?.isEnabled == false && !controller.pageBoxPopUp.isEnabled, "page box follows keep page size")
check(controller.settingsDependentRows[.animationDelay]?.isEnabled == true && controller.delayTextField.isEnabled, "animation follows merge")
check(controller.settingsDependentRows[.autoPaste]?.isEnabled == false && !controller.autoPasteCheckBox.isEnabled, "auto paste follows clipboard")
check(controller.settingsDependentRows[.ungroup]?.isEnabled == false, "ungroup follows Illustrator")

// The rows of the permissions have lamps: sending keystrokes one, controlling other applications one for each
// application, whatever is turned on.
func spinUntil(seconds: TimeInterval = 5, _ done: () -> Bool) {
    let limit = Date(timeIntervalSinceNow: seconds)
    while !done() && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
}
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
check(!controller.accessibilityStatusView.isHidden && controller.accessibilityStatusView.image != nil
      && !controller.accessibilityStatusTextField.stringValue.isEmpty, "a lamp for sending keystrokes")
check(controller.accessibilityRequestButton.isHidden == (controller.accessibilityStatusTextField.stringValue == NSLocalizedString("Permission Allowed", comment: "")),
      "the button that requests sending keystrokes is shown only without the permission")
// Each lamp says it is not checked until the first answer, then what the application answered: what the test is told
// when it asks macOS the same, without asking the user.
let notChecked = NSLocalizedString("Permission Not Checked", comment: "")
check(controller.automationStatusLamps.allSatisfy { $0.view.image != nil && !$0.text.stringValue.isEmpty }, "a lamp before the first answer")
func answer(_ bundleID: String) -> Int32 {
    PrivacyPermission.alternativesResult(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map { application in
        // One that does not answer in time is not known, as in the lamps.
        let answered = DispatchSemaphore(value: 0)
        var result: Int32 = -50
        let process = application.processIdentifier
        Thread.detachNewThread {
            if var target = PrivacyPermission.address(of: process) {
                let answer = AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)
                result = answer
                AEDisposeDesc(&target)
            }
            answered.signal()
        }
        return answered.wait(timeout: .now() + 3) == .success ? result : -50
    })
}
let expectedLamps = PrivacyPermission.automationApplications.map { application -> String in
    switch PrivacyPermission.automationStatus(PrivacyPermission.alternativesResult(application.bundleIDs.map(answer))) {
    case .allowed: return NSLocalizedString("Permission Allowed", comment: "")
    case .notAllowed: return NSLocalizedString("Permission Not Allowed", comment: "")
    case .notRequested: return NSLocalizedString("Permission Not Requested", comment: "")
    case .notRunning: return NSLocalizedString("Permission Not Running", comment: "")
    case .unknown: return notChecked
    }
}
controller.updatePermissionStatus()
spinUntil(seconds: 20) { controller.automationStatusLamps.map(\.text.stringValue) == expectedLamps }
check(controller.automationStatusLamps.map(\.text.stringValue) == expectedLamps,
      "the lamps show the answers: \(controller.automationStatusLamps.map(\.text.stringValue)) for \(expectedLamps)")
let applicationRows = all(SettingsRowView.self, in: afterGeneration).compactMap { row -> (String, String)? in
    guard let lamp = controller.automationStatusLamps.first(where: { $0.view.isDescendant(of: row) }) else { return nil }
    return (all(NSTextField.self, in: row).map(\.stringValue).first { !$0.isEmpty && $0 != lamp.text.stringValue } ?? "", lamp.text.stringValue)
}
check(controller.automationRequestButtons.enumerated().allSatisfy { !$1.isHidden == (expectedLamps[$0] == NSLocalizedString("Permission Not Requested", comment: "")) },
      "the button to request the permission is shown only where macOS has not asked yet")
let lampWords = ["Permission Allowed", "Permission Not Allowed", "Permission Not Requested", "Permission Not Running", "Permission Not Checked"].map { NSLocalizedString($0, comment: "") }
check(applicationRows.map(\.0) == ["Microsoft Word", "Microsoft PowerPoint", "Pages", "Numbers", "Keynote", "Adobe Illustrator", "System Events"]
      && applicationRows.allSatisfy { lampWords.contains($0.1) }, "a lamp for each application to control: \(applicationRows)")
// System Events is opened to be asked only while Settings is shown: not here, where it is hidden.
func systemEventsRuns() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systemevents").isEmpty }
let systemEventsRanBefore = systemEventsRuns()
controller.updatePermissionStatus(launchingSystemEvents: true)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
check(controller.settingsWindowController.window?.isVisible == false && (systemEventsRanBefore || !systemEventsRuns()),
      "System Events is not opened while Settings is hidden")
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    render(afterGeneration, width: paneWidth, appearance: appearance,
           to: output.appendingPathComponent("permissions-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
}
// Search finds rows by name, note, group and category, across width and kana differences.
settings.setSearchQuery(language == "ja" ? "ゴースト" : "ghostscript")
let entries = settings.categories.flatMap { SettingsWindowController.searchEntries(in: $0.view) }
check(entries.contains { $0.title == "Ghostscript" }, "search entries include Ghostscript")
let hits = { (query: String) -> [String] in
    let tokens = SettingsWindowController.tokens(query)
    return settings.categories.flatMap { category in
        SettingsWindowController.searchEntries(in: category.view).filter { entry in
            let text = SettingsWindowController.normalized([entry.title, entry.note, entry.group, category.title].joined(separator: " "))
            return tokens.allSatisfy { text.contains($0) }
        }.map(\.title)
    }
}
check(hits("ＧＨＯＳＴＳＣＲＩＰＴ") == ["Ghostscript"], "width-insensitive search")
check(hits("svgz").count >= 3, "notes are searchable")
// The command completion key can be None, and words meaning off find it (TeXShop 6.00).
check(controller.commandCompletionKeyPopUp.itemArray.map(\.tag) == [ESCAPE_KEY, TAB_KEY, NO_COMPLETION_KEY]
      && controller.commandCompletionKeyPopUp.lastItem?.title == NSLocalizedString("Command completion key: None", comment: ""),
      "the command completion key offers None: \(controller.commandCompletionKeyPopUp.itemTitles)")
for query in language == "ja" ? ["無効", "オフ", "なし"] : ["turn off", "disable", "none"] {
    check(hits(query).contains(NSLocalizedString("Command completion key", comment: "")), "searching for \(query) finds the command completion key: \(hits(query))")
}
// The resolution level scales vector images too: it stands alone under Scale, above the margins, and the bitmap images
// keep only the dpi. Words for the scale and for the bitmap images, the old heading in full included, find it.
let imageEntries = SettingsWindowController.searchEntries(in: settings.category("Image")!.view)
let levelTitle = NSLocalizedString("Resolution level", comment: "")
let scaleHeading = NSLocalizedString("Scale", comment: "")
check(imageEntries.filter { $0.group == scaleHeading }.map(\.title) == [levelTitle], "the resolution level alone under Scale: \(imageEntries.map { ($0.group, $0.title) })")
check(imageEntries.filter { $0.group == NSLocalizedString("Bitmap Images", comment: "") }.map(\.title) == [NSLocalizedString("Resolution", comment: "")],
      "only the dpi under the bitmap images")
let imageHeadings = all(NSTextField.self, in: settings.category("Image")!.view).filter { $0.identifier?.rawValue == "group.heading" }.map(\.stringValue)
check(imageHeadings.prefix(2) == [scaleHeading, NSLocalizedString("Margins", comment: "")], "Scale comes first, then the margins: \(imageHeadings)")
for query in (language == "ja" ? ["倍率", "拡大", "ビットマップ", "ベクター"] : ["scale", "zoom", "bitmap", "vector"]) + [NSLocalizedString("Bitmap Images", comment: "")] {
    check(hits(query).contains(levelTitle), "searching for \(query) finds the resolution level: \(hits(query))")
}
// The actions of the list of themes are found, the names of the menus included.
for query in language == "ja" ? ["ゴミ箱", "Finder", "複製", "書き出す"] : ["Trash", "Finder", "Duplicate", "Export"] {
    check(SettingsWindowController.searchEntries(in: settings.category("Appearance")!.view).contains { entry in
        SettingsWindowController.tokens(query).allSatisfy { SettingsWindowController.normalized([entry.title, entry.note].joined(separator: " ")).contains($0) }
    }, "searching for \(query) finds the list of themes")
}

// Navigation history.
check(settings.select("Editor") && settings.currentIdentifier == "Editor", "select a category")
settings.select("Appearance")
settings.goBack(nil)
check(settings.currentIdentifier == "Editor", "back")
settings.goForward(nil)
check(settings.currentIdentifier == "Appearance", "forward")

// Themes: bundled themes are installed, defaults are selected, and editing writes the file.
let store = ThemeLibrary.shared.store
check(store.titles().contains(ThemeStore.defaultLightTitle) && store.titles().contains("SolarizedDark"), "bundled themes installed")
let themes = controller.themeSettings!
themes.prepareForDisplay(dark: false)
check(themes.lightTitle == ThemeStore.defaultLightTitle && themes.darkTitle == ThemeStore.defaultDarkTitle, "default themes selected")
check(themes.editingTitle == ThemeStore.defaultLightTitle && themes.themeTable.selectedRow == themes.listTitles.firstIndex(of: ThemeStore.defaultLightTitle),
      "the light theme is edited in light mode, and selected in the list")
let blackText = ThemePalette.color(.text, in: store.read(title: ThemeStore.defaultLightTitle), dark: false).usingColorSpace(.sRGB)!
check(blackText.redComponent < 0.01 && blackText.greenComponent < 0.01, "TeX2img Lite keeps black text")
check(!themes.isChanged(ThemeStore.defaultLightTitle), "nothing to restore before editing")
check(ThemePalette.components(["SyntaxMarker": [0.1, 0.2, 0.3, 1]], key: "SyntaxMarkerCurly") == [0.1, 0.2, 0.3, 1], "brace color inherits SyntaxMarker")
check(ThemePalette.components(["EditorInvisibleChar": [1.235, 0.013, 0.011, 1]], key: "EditorInvisibleChar")?.first == 1, "out-of-range components are clamped")
check(ThemePalette.components(["EditorText": [Double.nan, 0, 0]], key: "EditorText") == nil, "invalid components are ignored")
let solarized = store.read(title: "SolarizedDark") ?? [:]
var withExpl = solarized
withExpl["explFunction"] = [0.1, 0.2, 0.3, 1]
check(ThemePalette.sameUsedColors(solarized, withExpl) && !ThemePalette.sameColors(solarized, withExpl), "colors TeX2img does not draw are ignored")
var otherComment = solarized
otherComment["SyntaxComment"] = [0.9, 0.1, 0.1, 1]
check(!ThemePalette.sameUsedColors(solarized, otherComment), "a different comment color counts")
// TeXShop's themes with expl3 colors are not offered again when TeX2img draws them the same.
let texShopThemes = ThemeStore(directory: ThemeStore.texShopDirectory)
try? FileManager.default.createDirectory(at: ThemeStore.texShopDirectory, withIntermediateDirectories: true)
check(ThemeStore.texShopDirectory.path.contains("/settings-home/"), "the TeXShop theme folder is in the test home")
try? texShopThemes.write(withExpl, title: "SolarizedDark")
try? texShopThemes.write(otherComment, title: "Solarized Comment")
check(themes.importableTeXShopThemes() == ["Solarized Comment"], "importable TeXShop themes: \(themes.importableTeXShopThemes())")
// An earlier copy of SolarizedLite, without the selection color and the switches: TeXShop's bundled SolarizedLite (the
// same colors, with the selection color) is not offered, but one with a selection color of its own is.
do {
    let ownLite = store.read(title: "SolarizedLite")!
    var earlier = ownLite
    for key in ThemePalette.keysAddedWithSelection { earlier[key] = nil }
    try! store.write(earlier, title: "SolarizedLite")
    try! texShopThemes.write(ThemeStore(directory: ThemeStore.bundledDirectory!).read(title: "SolarizedLite")!, title: "SolarizedLite")
    check(!themes.importableTeXShopThemes().contains("SolarizedLite"), "TeXShop's unchanged SolarizedLite is not offered for an earlier copy")
    var red = ThemeStore(directory: ThemeStore.bundledDirectory!).read(title: "SolarizedLite")!
    red["EditorSelection"] = [1, 0, 0, 1]
    try! texShopThemes.write(red, title: "SolarizedLite")
    check(themes.importableTeXShopThemes().contains("SolarizedLite"), "a TeXShop SolarizedLite with its own selection color is offered")
    try! store.write(ownLite, title: "SolarizedLite")
    try? FileManager.default.removeItem(at: texShopThemes.url(forTitle: "SolarizedLite")!)
    check(themes.importableTeXShopThemes() == ["Solarized Comment"], "the TeXShop themes as before")
    // TeXShop's update of its bundled colors writes the brackets of SolarizedDark in fewer digits ([0.165, 0.63, 0.596]):
    // a copy TeXShop updated so is TeX2img's SolarizedDark and is not offered.
    var updatedByTeXShop = withExpl
    for key in ["SyntaxMarkerParen", "SyntaxMarkerCurly", "SyntaxMarkerSquare"] { updatedByTeXShop[key] = [0.165, 0.63, 0.596, 1.0] }
    try! texShopThemes.write(updatedByTeXShop, title: "SolarizedDark")
    check(!ThemePalette.sameUsedColors(updatedByTeXShop, solarized) && !themes.importableTeXShopThemes().contains("SolarizedDark"),
          "TeXShop's updated SolarizedDark is not offered: \(themes.importableTeXShopThemes())")
    // Other colors count however near: the brackets a little further off, and a theme of the user's own whose comment
    // color is 0.4995 here and 0.5005 in TeXShop (127 and 128 in 8 bits), or apart by half a step of 8 bits.
    for red in [0.166, 0.1653] {
        updatedByTeXShop["SyntaxMarkerCurly"] = [red, 0.63, 0.596, 1.0]
        try! texShopThemes.write(updatedByTeXShop, title: "SolarizedDark")
        check(themes.importableTeXShopThemes().contains("SolarizedDark"), "brackets of another color (\(red)) are offered")
    }
    // A color of a bundled theme the user changed a little is offered too (LiteTheme's invisible characters, green 0.5
    // to 0.4996: 128 to 127 in 8 bits).
    var lite = store.read(title: "LiteTheme")!
    lite["EditorInvisibleChar"] = [1.0, 0.4996, 0.0, 1.0]
    try! texShopThemes.write(lite, title: "LiteTheme")
    check((store.read(title: "LiteTheme")!["EditorInvisibleChar"] as? [Double])?[1] == 0.5 && themes.importableTeXShopThemes().contains("LiteTheme"),
          "a bundled color changed a little is offered")
    try? FileManager.default.removeItem(at: texShopThemes.url(forTitle: "LiteTheme")!)
    try! texShopThemes.write(withExpl, title: "SolarizedDark")
    var near = otherComment
    near["SyntaxComment"] = [0.4995, 0.1, 0.1, 1]
    try! store.write(near, title: "Own Near")
    near["SyntaxComment"] = [0.5005, 0.1, 0.1, 1]
    try! texShopThemes.write(near, title: "Own Near")
    check(themes.importableTeXShopThemes().contains("Own Near"), "a color of the user's own across 8 bits is offered")
    near["SyntaxComment"] = [0.4995 + 0.5 / 255, 0.1, 0.1, 1]
    try! texShopThemes.write(near, title: "Own Near")
    check(themes.importableTeXShopThemes().contains("Own Near"), "a color of the user's own half a step of 8 bits apart is offered")
    try? FileManager.default.removeItem(at: texShopThemes.url(forTitle: "Own Near")!)
    try? FileManager.default.removeItem(at: store.url(forTitle: "Own Near")!)
    check(themes.importableTeXShopThemes() == ["Solarized Comment"], "the TeXShop themes as before, again")
}
// A theme of the user's own with the name of one of TeX2img's (ThemeStore.deliverBundledThemes, recorded in the folder) is
// listed as the user's: it can be renamed and moved to the Trash, and has nothing of TeX2img's to restore.
do {
    let record = store.directory.appendingPathComponent(ThemeStore.bundledRecordName)
    let savedRecord = try? Data(contentsOf: record)
    let savedOwn = try! Data(contentsOf: store.url(forTitle: "TransparentTheme")!)
    check(savedRecord != nil && themes.isBundled("TransparentTheme") && !themes.isChanged("TransparentTheme"), "TeX2img's TransparentTheme is TeX2img's, with a record of the folder")
    try! PropertyListSerialization.data(fromPropertyList: ["Delivered": ThemeStore.themesBeforeDelivery, "UsersOwn": ["transparenttheme"]], format: .xml, options: 0).write(to: record)
    var own = store.read(title: "TransparentTheme")!
    own["EditorText"] = [0.5, 0.5, 0.5, 1]
    try! store.write(own, title: "TransparentTheme")
    check(!themes.isBundled("TransparentTheme") && !themes.isChanged("TransparentTheme") && themes.isBundled("DarkTheme"), "a theme of the user's own with the name of TeX2img's is the user's")
    themes.reloadThemeMenus()
    themes.chooseTheme("TransparentTheme")
    let trash = themes.deleteAlert(title: "TransparentTheme").buttons
    check(trash.count == 2 && !trash[0].hasDestructiveAction && trash[0].keyEquivalent == "\r" && trash[1].keyEquivalent == "\u{1b}",
          "Move to Trash, which the user chose, is the default button and not red, and Cancel has Escape")
    check(themes.removeButton.isEnabled && themes.validateMenuItem(NSMenuItem(title: "", action: #selector(ThemeSettingsController.renameTheme(_:)), keyEquivalent: "")),
          "the user's TransparentTheme can be moved to the Trash and renamed")
    try! savedOwn.write(to: store.url(forTitle: "TransparentTheme")!)
    if let savedRecord { try! savedRecord.write(to: record) }
    check(themes.isBundled("TransparentTheme"), "TransparentTheme is TeX2img's again")
}
// Coming back to TeX2img (TeXShop 6.00): theme files changed, added or deleted outside it, as in the Finder, are noticed.
// The theme files are changed here as another application would, past the library.
do {
    let library = ThemeLibrary.shared
    let bundledThemes = ThemeStore(directory: ThemeStore.bundledDirectory!)
    func text(_ title: String) -> [Int] {
        let c = library.color(.text, lightTitle: title, darkTitle: nil, dark: false).usingColorSpace(.sRGB)!
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }
    func colored(_ title: String, _ value: Double) -> ThemeColors {
        var colors = bundledThemes.read(title: title)!
        colors["EditorText"] = [value, value, value, 1]
        return colors
    }
    let savedInUse = try! Data(contentsOf: store.url(forTitle: "PreTeXt-Dark")!)
    let savedEdited = try! Data(contentsOf: store.url(forTitle: "SolarizedDark")!)
    let savedUnused = try! Data(contentsOf: store.url(forTitle: "LiteTheme")!)
    // Settings closed: the themes of Light and Dark Mode.
    themes.settingsShown = { false }
    themes.prepareForDisplay(dark: false)
    themes.select(light: "PreTeXt-Dark", dark: ThemeStore.defaultDarkTitle)
    let inUseText = text("PreTeXt-Dark")
    themes.themesMayHaveChangedOutside()
    var changes = controller.themeChanges
    try! store.write(colored("PreTeXt-Dark", 0.5), title: "PreTeXt-Dark")
    check(text("PreTeXt-Dark") == inUseText, "the colors read before are kept until TeX2img is active again")
    themes.themesMayHaveChangedOutside()
    check(text("PreTeXt-Dark") == [128, 128, 128] && controller.themeChanges == changes + 1, "a theme in use changed outside is read again, and the sources recolored")
    changes = controller.themeChanges
    themes.themesMayHaveChangedOutside()
    check(controller.themeChanges == changes, "nothing changed: nothing is recolored")
    // A theme in use that comes with TeX2img and was deleted outside is put back from TeX2img's copy; one not in use is not.
    try! FileManager.default.removeItem(at: store.url(forTitle: "PreTeXt-Dark")!)
    try! FileManager.default.removeItem(at: store.url(forTitle: "LiteTheme")!)
    themes.themesMayHaveChangedOutside()
    check((try? Data(contentsOf: store.url(forTitle: "PreTeXt-Dark")!)) == (try! Data(contentsOf: ThemeStore.bundledDirectory!.appendingPathComponent("PreTeXt-Dark.plist")))
          && text("PreTeXt-Dark") == inUseText && controller.themeChanges == changes + 1, "a theme of TeX2img's in use deleted outside is put back")
    check(!store.contains(title: "LiteTheme"), "a theme of TeX2img's not in use deleted outside stays deleted")
    try! savedUnused.write(to: store.url(forTitle: "LiteTheme")!)
    // A file made unusable after it was read gives way to TeX2img's copy once, and is not read again after that.
    try! store.write(colored("PreTeXt-Dark", 0.25), title: "PreTeXt-Dark")
    themes.themesMayHaveChangedOutside()
    check(text("PreTeXt-Dark") == [64, 64, 64], "PreTeXt-Dark as changed outside")
    try! Data("not a theme".utf8).write(to: store.url(forTitle: "PreTeXt-Dark")!)
    changes = controller.themeChanges
    themes.themesMayHaveChangedOutside()
    check(text("PreTeXt-Dark") == inUseText && controller.themeChanges == changes + 1, "a damaged theme in use is read from TeX2img's copy")
    themes.themesMayHaveChangedOutside()
    check(controller.themeChanges == changes + 1 && (try? Data(contentsOf: store.url(forTitle: "PreTeXt-Dark")!)) == Data("not a theme".utf8),
          "a damaged theme counts as changed once, and is left for the next launch")
    // A name that stands for a theme of the user's own is not put back from TeX2img's copy.
    let record = store.directory.appendingPathComponent(ThemeStore.bundledRecordName)
    let savedRecord = try! Data(contentsOf: record)
    try! PropertyListSerialization.data(fromPropertyList: ["Delivered": [String](), "UsersOwn": ["PreTeXt-Dark"]], format: .xml, options: 0).write(to: record)
    try! FileManager.default.removeItem(at: store.url(forTitle: "PreTeXt-Dark")!)
    themes.themesMayHaveChangedOutside()
    check(!store.contains(title: "PreTeXt-Dark"), "a deleted theme of the user's own with a name of TeX2img's is not put back")
    check(text("PreTeXt-Dark") == text(ThemeStore.defaultLightTitle), "a missing theme gives way to the default theme")
    try! savedRecord.write(to: record)
    try! savedInUse.write(to: store.url(forTitle: "PreTeXt-Dark")!)
    changes = controller.themeChanges
    themes.themesMayHaveChangedOutside()
    check(text("PreTeXt-Dark") == inUseText && controller.themeChanges == changes + 1, "a missing theme in use that is back is read again")

    // Settings open: the menus, the list and the theme being edited follow.
    themes.settingsShown = { true }
    themes.prepareForDisplay(dark: false)
    themes.chooseTheme("SolarizedDark")
    try! store.write(colored("SolarizedDark", 0.75), title: "SolarizedDark")
    try! store.write(colored("SolarizedDark", 0.1), title: "Outside")
    themes.themesMayHaveChangedOutside()
    check(themes.listTitles.contains("Outside") && themes.lightPopup.itemTitles.contains("Outside") && themes.darkPopup.itemTitles.contains("Outside"),
          "a theme added outside is listed")
    let editedWell = themes.wells[.text]!.color.usingColorSpace(.sRGB)!
    check(themes.editingTitle == "SolarizedDark" && Int((editedWell.redComponent * 255).rounded()) == 191, "the theme being edited is read again when changed outside")
    // A theme in use changed and another added outside at once: the sources are recolored once (12-10).
    do {
        let before = controller.themeChanges
        try! store.write(colored("PreTeXt-Dark", 0.6), title: "PreTeXt-Dark")
        try! store.write(colored("SolarizedDark", 0.2), title: "Outside Too")
        themes.themesMayHaveChangedOutside()
        check(themes.lightTitle == "PreTeXt-Dark" && text("PreTeXt-Dark") == [153, 153, 153] && controller.themeChanges == before + 1,
              "a theme in use changed and one added outside recolor once: \(controller.themeChanges - before) times")
        try! savedInUse.write(to: store.url(forTitle: "PreTeXt-Dark")!)
        try! FileManager.default.removeItem(at: store.url(forTitle: "Outside Too")!)
        themes.themesMayHaveChangedOutside()
        check(controller.themeChanges == before + 2, "put back: recolored once more")
    }
    themes.select(light: "Outside", dark: ThemeStore.defaultDarkTitle)
    themes.chooseTheme("Outside")
    _ = text("Outside")
    changes = controller.themeChanges
    try! FileManager.default.removeItem(at: store.url(forTitle: "Outside")!)
    themes.themesMayHaveChangedOutside()
    check(!themes.listTitles.contains("Outside") && !themes.lightPopup.itemTitles.contains("Outside"), "a theme deleted outside leaves the list")
    check(themes.lightTitle == ThemeStore.defaultLightTitle && controller.themeChanges == changes + 1,
          "the theme of Light Mode deleted outside gives way to TeX2img's default, and the sources are recolored")
    let windowIsDark = (themes.window?.effectiveAppearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    check(themes.editingTitle == (windowIsDark ? themes.darkTitle : themes.lightTitle),
          "the theme of the window's appearance is edited instead of one deleted outside: \(String(describing: themes.editingTitle))")
    themes.settingsShown = nil
    try! savedEdited.write(to: store.url(forTitle: "SolarizedDark")!)
    themes.reloadThemeMenus()
}
// Fullwidth letters and symbols are colored only by themes that define them.
check(ThemeLibrary.isHighlightedFullwidthCharacter(0xFF21) && ThemeLibrary.isHighlightedFullwidthCharacter(0x2212)
      && !ThemeLibrary.isHighlightedFullwidthCharacter(0xFF0C) && !ThemeLibrary.isHighlightedFullwidthCharacter(0x3042), "fullwidth characters")
check(ThemeLibrary.shared.fullwidthAttributes(lightTitle: ThemeStore.defaultLightTitle, darkTitle: nil, dark: false)?[.backgroundColor] != nil,
      "TeX2img Lite colors fullwidth characters")
try! store.write(["EditorText": [0, 0, 0, 1]], title: "No Fullwidth")
check(ThemeLibrary.shared.fullwidthAttributes(lightTitle: "No Fullwidth", darkTitle: nil, dark: false) == nil, "a theme without the keys colors nothing")
// The switch of fullwidth letters and symbols is a row of Syntax Highlighting, on by default, and the theme keeps both colors.
do {
    let fullwidthSwitch = controller.highlightFullwidthCharactersCheckBox!
    let row = all(SettingsRowView.self, in: settings.category("Editor")!.view).first { all(NSSwitch.self, in: $0).contains(fullwidthSwitch) }
    let expectedLabel = language == "ja" ? "全角英数記号を強調" : "Highlight fullwidth letters and symbols"
    check(row?.titleLabel?.stringValue == expectedLabel && row?.noteLabel == nil,
          "the fullwidth switch row: \(String(describing: row?.titleLabel?.stringValue)) \(String(describing: row?.noteLabel?.stringValue))")
    check(fullwidthSwitch.target === controller && fullwidthSwitch.action == #selector(ControllerG.fullwidthHighlightChanged(_:)),
          "the fullwidth switch colors the text again")
    var ancestor: NSView? = row
    while let view = ancestor, view.identifier?.rawValue != "group" { ancestor = view.superview }
    let heading = ancestor.flatMap { group in all(NSTextField.self, in: group).first { $0.identifier?.rawValue == "group.heading" } }
    check(heading?.stringValue == (language == "ja" ? "シンタックスハイライト" : "Syntax Highlighting"), "the fullwidth switch is in Syntax Highlighting: \(String(describing: heading?.stringValue))")
    for role in [ThemeRole.fullwidthSymbol, .fullwidthBackground] {
        check(themes.wells[role]?.isEnabled == true, "the theme keeps the well of \(role)")
    }
}
// A color changed and then a system color switch clicked before the color is written (it waits 0.2 s): the color and
// the switch are both saved, the switch as it was clicked, turned off and turned on. The window is taken for the key
// window, as it is when the user clicks; a theme of its own is edited.
do {
    let keyWindow = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.isKeyWindow))!
    let original = method_getImplementation(keyWindow)
    let alwaysKey: @convention(block) (NSWindow) -> Bool = { _ in true }
    method_setImplementation(keyWindow, imp_implementationWithBlock(alwaysKey))
    defer { method_setImplementation(keyWindow, original) }
    try! store.write(store.read(title: ThemeStore.defaultLightTitle)!, title: "Switch Probe")
    themes.reloadThemeMenus()
    themes.chooseTheme("Switch Probe")
    check(themes.editingTitle == "Switch Probe", "a theme of its own chosen in the list")
    check(themes.window != nil, "the theme settings know their window")
    for (index, (role, turnOn)) in [(ThemeRole.selection, false), (.cursor, true)].enumerated() {
        let well = themes.wells[.text]!
        let color = NSColor(srgbRed: 0.1 * Double(index + 1), green: 0.2, blue: 0.3, alpha: 1)
        well.color = color
        NSApp.sendAction(well.action!, to: well.target, from: well)
        let box = themes.systemColorSwitches[role]!
        box.state = turnOn ? .on : .off
        NSApp.sendAction(box.action!, to: box.target, from: box)
        let saved = store.read(title: "Switch Probe") ?? [:]
        let text = ThemePalette.components(saved, key: "EditorText") ?? []
        check(ThemeSystemColor.uses(role, in: saved) == turnOn && box.state == (turnOn ? .on : .off),
              "the switch of \(role) clicked right after a color change is kept: \(String(describing: saved[ThemeSystemColor.key(role)!]))")
        check(text.count == 4 && abs(text[0] - 0.1 * Double(index + 1)) < 0.001 && abs(text[1] - 0.2) < 0.001, "the color changed before is kept: \(text)")
        check(themes.wells[role]?.isEnabled == !turnOn, "the well of \(role) follows its switch")
    }
    try? FileManager.default.removeItem(at: store.url(forTitle: "Switch Probe")!)
    themes.reloadThemeMenus()
    themes.prepareForDisplay(dark: false)
}
// The list of themes (TeXShop 6.00): add, duplicate, rename, delete, export and import; the themes of Light and Dark Mode
// follow a rename and fall back to TeX2img's own when theirs is deleted; the themes that come with TeX2img cannot be
// renamed or deleted, and show a mark once changed. No sheet or panel is shown: the actions after a question are run as
// the answer runs them.
do {
    var messages: [String] = []
    themes.presentMessage = { messages.append($0) }
    defer { themes.presentMessage = nil }
    themes.prepareForDisplay(dark: false)
    check(themes.listTitles == store.titles() && themes.themeTable.numberOfRows == themes.listTitles.count, "the list shows the themes")
    check(themes.listView.identifier?.rawValue == "settings.theme-list.frame" && themes.listView.window != nil, "the list is in the Themes pane")
    let rowOf = { (title: String) in themes.listTitles.firstIndex(of: title) ?? -1 }
    func cellMarks(_ title: String) -> [String] {
        guard rowOf(title) >= 0, let cell = themes.themeTable.view(atColumn: 0, row: rowOf(title), makeIfNecessary: true) else { return [] }
        return all(NSImageView.self, in: cell).compactMap(\.toolTip)
    }
    let lightMark = NSLocalizedString("Theme in Light Mode", comment: ""), darkMark = NSLocalizedString("Theme in Dark Mode", comment: "")
    check(cellMarks(ThemeStore.defaultLightTitle) == [lightMark] && cellMarks(ThemeStore.defaultDarkTitle) == [darkMark],
          "the themes in use are marked: \(cellMarks(ThemeStore.defaultLightTitle)) \(cellMarks(ThemeStore.defaultDarkTitle))")
    // ＋ adds a theme with the colors of TeX2img Lite (the window is light), under a free name.
    let before = Set(store.titles())
    themes.addTheme(nil)
    let added = Set(store.titles()).subtracting(before)
    check(added.count == 1, "＋ adds one theme: \(added)")
    let untitled = added.first ?? ""
    let windowIsDark = themes.window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let expectedNew = windowIsDark ? ThemeStore.defaultDarkTitle : ThemeStore.defaultLightTitle
    check(ThemePalette.sameColors(store.read(title: untitled) ?? [:], ThemeStore(directory: ThemeStore.bundledDirectory!).read(title: expectedNew)!),
          "the new theme has the colors of \(expectedNew) (window dark: \(windowIsDark)), keys \(Set((store.read(title: untitled) ?? [:]).keys).symmetricDifference(Set(ThemeStore(directory: ThemeStore.bundledDirectory!).read(title: expectedNew)!.keys)))")
    check(themes.editingTitle == untitled && (store.read(title: untitled)?["Title"] as? String) == untitled, "the new theme is edited, titled as its file")
    themes.addTheme(nil)
    check(store.titles().contains("\(untitled) 2"), "a second new theme gets a number: \(store.titles())")
    // Duplicate: the colors of the selected theme, named after it.
    themes.chooseTheme("SolarizedDark")
    themes.duplicateTheme(nil)
    let copyName = String(format: NSLocalizedString("%@ copy", comment: ""), "SolarizedDark")
    check(themes.editingTitle == copyName && ThemePalette.sameUsedColors(store.read(title: copyName) ?? [:], store.read(title: "SolarizedDark")!),
          "duplicate copies the theme: \(String(describing: themes.editingTitle))")
    // A theme in use renamed: Light Mode follows it; the bundled themes cannot be renamed or deleted.
    themes.select(light: copyName, dark: ThemeStore.defaultDarkTitle)
    check(themes.renameTheme(copyName, to: "Renamed Copy"), "renaming a theme")
    check(themes.lightTitle == "Renamed Copy" && store.contains(title: "Renamed Copy") && !store.contains(title: copyName)
          && (store.read(title: "Renamed Copy")?["Title"] as? String) == "Renamed Copy", "Light Mode follows the rename: \(themes.lightTitle)")
    // The saved profiles follow it too (ProfileController.renameTheme with this function).
    check(controller.themeRenames == ["\(copyName) → Renamed Copy"], "the rename reaches the profiles: \(controller.themeRenames)")
    let profiles: [[String: Any]] = [["lightTheme": copyName, "darkTheme": "TeX2img Dark"], ["lightTheme": "SolarizedLite", "darkTheme": copyName], ["x": 1]]
    let renamedProfiles = ThemeStore.profiles(profiles, renamingTheme: copyName, to: "Renamed Copy")
    check(renamedProfiles?[0]["lightTheme"] as? String == "Renamed Copy" && renamedProfiles?[0]["darkTheme"] as? String == "TeX2img Dark"
          && renamedProfiles?[1]["darkTheme"] as? String == "Renamed Copy" && renamedProfiles?[1]["lightTheme"] as? String == "SolarizedLite"
          && renamedProfiles?.count == 3, "saved profiles name the theme by its new name")
    check(ThemeStore.profiles(profiles, renamingTheme: "Other", to: "New") == nil, "profiles without the theme are not saved again")
    messages.removeAll()
    check(!themes.renameTheme("Renamed Copy", to: untitled) && store.contains(title: "Renamed Copy"), "a name in use is refused")
    check(!themes.renameTheme("Renamed Copy", to: untitled.uppercased()) && store.contains(title: "Renamed Copy"), "a name in use in another case is refused")
    check(!themes.renameTheme("Renamed Copy", to: "a/b") && store.contains(title: "Renamed Copy"), "a name with a slash is refused")
    check(messages == [String(format: NSLocalizedString("A theme named “%@” already exists.", comment: ""), untitled),
                       String(format: NSLocalizedString("A theme named “%@” already exists.", comment: ""), untitled.uppercased()),
                       String(format: NSLocalizedString("“%@” cannot be the name of a theme.", comment: ""), "a/b")], "the reasons told: \(messages)")
    themes.chooseTheme(ThemeStore.defaultLightTitle)
    let menu = themes.actionsButton.menu!
    themes.menuNeedsUpdate(menu)
    let renameItem = menu.items.first { $0.action == #selector(ThemeSettingsController.renameTheme(_:)) }
    check(renameItem.map { !themes.validateMenuItem($0) } == true, "a bundled theme cannot be renamed")
    check(!themes.removeButton.isEnabled, "a bundled theme cannot be deleted")
    check(menu.items.contains { $0.title == NSLocalizedString("Import from TeXShop", comment: "") && $0.submenu != nil }, "TeXShop's themes are offered in the actions menu")
    // A changed bundled theme shows a mark and can be restored.
    var changed = store.read(title: "SolarizedLite")!
    let original = changed
    changed["SyntaxComment"] = [0.9, 0.1, 0.1, 1]
    try! store.write(changed, title: "SolarizedLite")
    themes.reloadThemeMenus()
    check(themes.isChanged("SolarizedLite") && cellMarks("SolarizedLite").contains(NSLocalizedString("Customized", comment: "")), "a changed bundled theme is marked")
    try! store.write(original, title: "SolarizedLite")
    themes.reloadThemeMenus()
    // The theme in use moved to the Trash: Light Mode falls back to TeX2img Lite, and the next theme is edited.
    themes.chooseTheme("Renamed Copy")
    themes.trashTheme("Renamed Copy")
    check(!store.contains(title: "Renamed Copy") && themes.lightTitle == ThemeStore.defaultLightTitle, "Light Mode falls back after a delete: \(themes.lightTitle)")
    check(themes.editingTitle != nil && themes.editingTitle != "Renamed Copy", "another theme is edited after a delete")
    // Export and import: what is exported is imported again under a free name; a file without a color is refused.
    let exchange = FileManager.default.temporaryDirectory.appendingPathComponent("theme-exchange-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: exchange, withIntermediateDirectories: true)
    let exported = exchange.appendingPathComponent("SolarizedDark.plist")
    try! store.export("SolarizedDark", to: exported)
    let imported = themes.importURLs([exported])
    check(imported == ["SolarizedDark 2"] && ThemePalette.sameUsedColors(store.read(title: "SolarizedDark 2") ?? [:], store.read(title: "SolarizedDark")!),
          "an exported theme comes back under a free name: \(imported)")
    let empty = exchange.appendingPathComponent("Empty.plist")
    try! PropertyListSerialization.data(fromPropertyList: ["Title": "Empty"], format: .xml, options: 0).write(to: empty)
    messages.removeAll()
    check(themes.importURLs([empty]).isEmpty && !store.contains(title: "Empty"), "a file without a color is not imported")
    check(messages == [String(format: NSLocalizedString("“%@” is not a theme.", comment: ""), "Empty.plist")], "the reason told: \(messages)")
    check((try? store.add([:], title: "x")) != nil, "an empty theme can be added (edited) but not exported")
    check((try? store.export("x", to: exchange.appendingPathComponent("x.plist"))) == nil
          && !FileManager.default.fileExists(atPath: exchange.appendingPathComponent("x.plist").path), "an empty theme is not exported")
    // A theme renamed elsewhere while it is edited is not made again under its old name: a color changed then is not
    // saved, the user is told, and another theme is edited. The window is taken for the key window, as when the user
    // clicks.
    do {
        let keyWindow = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.isKeyWindow))!
        let original = method_getImplementation(keyWindow)
        let alwaysKey: @convention(block) (NSWindow) -> Bool = { _ in true }
        method_setImplementation(keyWindow, imp_implementationWithBlock(alwaysKey))
        defer { method_setImplementation(keyWindow, original) }
        // A color changed and the theme duplicated at once, before the color is written (it waits 0.2 s): the copy has it.
        themes.chooseTheme(untitled)
        let commentWell = themes.wells[.comment]!
        commentWell.color = NSColor(srgbRed: 0.2, green: 0.6, blue: 0.4, alpha: 1)
        NSApp.sendAction(commentWell.action!, to: commentWell.target, from: commentWell)
        themes.duplicateTheme(nil)
        let duplicated = String(format: NSLocalizedString("%@ copy", comment: ""), untitled)
        let copiedComment = ThemePalette.components(store.read(title: duplicated) ?? [:], key: "SyntaxComment") ?? []
        check(copiedComment.count == 4 && abs(copiedComment[0] - 0.2) < 0.001 && abs(copiedComment[1] - 0.6) < 0.001,
              "a color changed just before is in the copy: \(copiedComment)")
        if let url = store.url(forTitle: duplicated) { try? FileManager.default.removeItem(at: url) }
        themes.reloadThemeMenus()
        // The same, but the theme renamed elsewhere meanwhile: the user is told, and no theme is duplicated (not the one
        // edited next either).
        themes.chooseTheme("\(untitled) 2")
        try! FileManager.default.moveItem(at: store.url(forTitle: "\(untitled) 2")!, to: store.url(forTitle: "Renamed Away")!)
        commentWell.color = NSColor(srgbRed: 0.3, green: 0.3, blue: 0.7, alpha: 1)
        NSApp.sendAction(commentWell.action!, to: commentWell.target, from: commentWell)
        let titlesBefore = Set(store.titles())
        messages.removeAll()
        themes.duplicateTheme(nil)
        check(Set(store.titles()) == titlesBefore && !store.contains(title: "\(untitled) 2"),
              "nothing is duplicated when the theme is gone: \(Set(store.titles()).subtracting(titlesBefore))")
        check(messages == [String(format: NSLocalizedString("“%@” is no longer in the Themes folder.", comment: ""), "\(untitled) 2")],
              "the user is told once: \(messages)")
        if let url = store.url(forTitle: "Renamed Away") { try? FileManager.default.removeItem(at: url) }
        themes.reloadThemeMenus()
        themes.chooseTheme(untitled)
        try! FileManager.default.moveItem(at: store.url(forTitle: untitled)!, to: store.url(forTitle: "Moved Elsewhere")!)
        let well = themes.wells[.comment]!
        well.color = .red
        messages.removeAll()
        NSApp.sendAction(well.action!, to: well.target, from: well)
        themes.reloadThemeMenus() // saves the color waiting
        check(!store.contains(title: untitled) && store.contains(title: "Moved Elsewhere"), "a theme gone elsewhere is not written again")
        check(messages == [String(format: NSLocalizedString("“%@” is no longer in the Themes folder.", comment: ""), untitled)]
              && themes.editingTitle != untitled, "the user is told, and another theme is edited: \(messages) \(String(describing: themes.editingTitle))")

        // A color of a theme in use waiting to be saved, and the other theme in use changed outside with a theme added,
        // when TeX2img is active again: both are drawn, and the sources are recolored once (12-10).
        let savedLight = try! Data(contentsOf: store.url(forTitle: "PreTeXt-Dark")!)
        let savedDark = try! Data(contentsOf: store.url(forTitle: "SolarizedDark")!)
        themes.reloadThemeMenus()
        themes.select(light: "PreTeXt-Dark", dark: "SolarizedDark")
        themes.chooseTheme("PreTeXt-Dark")
        controller.themeColorsChanged()
        let before = controller.themeChanges
        let textWell = themes.wells[.text]!
        textWell.color = NSColor(srgbRed: 0.4, green: 0.5, blue: 0.6, alpha: 1)
        NSApp.sendAction(textWell.action!, to: textWell.target, from: textWell)
        var outside = store.read(title: "SolarizedDark")!
        outside["EditorText"] = [0.7, 0.7, 0.7, 1]
        try! store.write(outside, title: "SolarizedDark")
        try! store.write(outside, title: "Outside Three")
        themes.themesMayHaveChangedOutside()
        let drawnLight = ThemeLibrary.shared.color(.text, lightTitle: "PreTeXt-Dark", darkTitle: nil, dark: false).usingColorSpace(.sRGB)!
        let drawnDark = ThemeLibrary.shared.color(.text, lightTitle: nil, darkTitle: "SolarizedDark", dark: true).usingColorSpace(.sRGB)!
        check(abs(drawnLight.blueComponent - 0.6) < 0.002 && abs(drawnDark.redComponent - 0.7) < 0.002,
              "the color waiting and the theme changed outside are both drawn: \(drawnLight) \(drawnDark)")
        check(controller.themeChanges == before + 1, "a color waiting and a theme in use changed outside recolor once: \(controller.themeChanges - before) times")
        try! savedLight.write(to: store.url(forTitle: "PreTeXt-Dark")!)
        try! savedDark.write(to: store.url(forTitle: "SolarizedDark")!)
        try! FileManager.default.removeItem(at: store.url(forTitle: "Outside Three")!)
        themes.themesMayHaveChangedOutside()
    }
    for title in [untitled, "\(untitled) 2", "SolarizedDark 2", "Moved Elsewhere", "x"] {
        if let url = store.url(forTitle: title) { try? FileManager.default.removeItem(at: url) }
    }
    try? FileManager.default.removeItem(at: exchange)
    themes.prepareForDisplay(dark: false)
}
let translucent: ThemeColors = ["EditorText": [1, 0, 0, 0.5], "EditorFlash": [0, 0, 1, 0.5]]
check(ThemePalette.color(.text, in: translucent, dark: false).alphaComponent == 1, "opaque colors are drawn opaque")
check(abs(ThemePalette.color(.flash, in: translucent, dark: false).alphaComponent - 0.5) < 0.001, "the flash keeps its opacity")
if #available(macOS 14.0, *) {
    check(themes.wells.allSatisfy { $0.value.supportsAlpha == $0.key.usesOpacity }, "only the flash well offers opacity")
}
check(store.url(forTitle: "../evil") == nil && store.url(forTitle: ".hidden") == nil && store.url(forTitle: "a:b") == nil, "unsafe theme names are refused")

// The bundled themes have the colors of TeXShop 6.00, and earlier copies get them once (TeXShop's updateBundledThemeColors).
let bundledStore = ThemeStore(directory: ThemeStore.bundledDirectory!)
func near(_ value: Any?, _ expected: [Double]) -> Bool {
    guard let array = value as? [NSNumber], array.count >= 3 else { return false }
    return (0..<3).allSatisfy { abs(array[$0].doubleValue - expected[$0]) < 0.0005 }
}
// The last change of each color is the color of the bundled theme (a color can change in more than one update).
var lastChanges: [String: BundledThemeColorChange] = [:]
for change in ThemeStore.bundledColorChanges { lastChanges[change.theme + "/" + change.key] = change }
for change in lastChanges.values {
    check(near(bundledStore.read(title: change.theme)?[change.key], change.to), "bundled \(change.theme) has the new \(change.key)")
}
// Every color TeX2img draws as text is readable on its background (contrast 4.5 or more, as in TeXShop 6.00), in all the
// bundled themes; in TeX2img's own themes, the matching braces too.
func luminance(_ value: Any?) -> Double {
    let c = (value as! [NSNumber]).prefix(3).map { min(max($0.doubleValue, 0), 1) }.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}
func contrast(_ a: Any?, _ b: Any?) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
for title in bundledStore.titles() {
    let theme = bundledStore.read(title: title)!
    var keys = ["EditorText", "SyntaxComment", "SyntaxCommand", "SyntaxMarkerCurly"]
    if title == ThemeStore.defaultLightTitle || title == ThemeStore.defaultDarkTitle { keys.append("EditorHighlightBraces") }
    for key in keys {
        let value = ThemePalette.components(theme, key: key)
        check(contrast(value, theme["EditorBackground"]) >= 4.5, "\(title) \(key) contrast \(contrast(value, theme["EditorBackground"]))")
    }
    check(contrast(theme["ConsoleText"], theme["ConsoleBackground"]) >= 4.5, "\(title) console contrast")
}
check(near(bundledStore.read(title: "Dracula")?["SyntaxMarkerCurly"], [0.9725490196078431, 0.9725490196078431, 0.9490196078431372]),
      "Dracula's braces are in its text color")
// Copies as earlier versions installed them: the old colors, one of them changed by the user.
// The earliest color wins when a color changed in more than one update.
func earlierCopy(_ theme: String, before update: Int = 1) -> ThemeColors {
    var colors = bundledStore.read(title: theme)!
    for change in ThemeStore.bundledColorChanges.reversed() where change.theme == theme && change.update >= update {
        var color = colors[change.key] as! [Any]
        for index in 0..<3 { color[index] = NSNumber(value: change.from[index]) }
        colors[change.key] = color
    }
    return colors
}
var oldDracula = earlierCopy("Dracula")
oldDracula["SyntaxMarkerParen"] = [0.5, 0.25, 0.125, 1.0]
try! store.write(oldDracula, title: "Dracula")
try! store.write(earlierCopy("Dracula"), title: "My Dracula")
try! store.write(earlierCopy("Manteuffel"), title: "Manteuffel")
check(store.updateBundledThemeColors(after: 0) == 4, "the updates are done")
let updatedDracula = store.read(title: "Dracula")!
check(near(updatedDracula["SyntaxMarkerCurly"], [0.9725490196078431, 0.9725490196078431, 0.9490196078431372])
      && near(updatedDracula["EditorHighlightContent"], [0.25098, 0.243137, 0.172549]), "a copy gets the new colors")
check(near(updatedDracula["SyntaxMarkerParen"], [0.5, 0.25, 0.125]), "a color the user chose stays")
check(near(store.read(title: "My Dracula")?["SyntaxMarkerCurly"], [0, 0, 0]), "a renamed copy stays")
check(near(store.read(title: "Manteuffel")?["SyntaxCommand"], [0.039216, 0.466667, 0.623529]), "Manteuffel's commands: both updates in turn")
check(near(store.read(title: "Manteuffel")?["SyntaxComment"], [0.243137, 0.490196, 0.243137]), "Manteuffel's comments are readable")
check(ThemeStore.applyBundledColorChanges(to: &oldDracula, theme: "Dracula", after: 4) == false, "nothing after the last update")
// Copies that the first update (TeX2img 3.0.x of 11-16) left: the second update gives them the readable colors once.
var afterFirst = earlierCopy("SolarizedLite", before: 2)
afterFirst["SyntaxCommand"] = [0.25, 0.5, 0.75, 1.0]
try! store.write(afterFirst, title: "SolarizedLite")
try! store.write(earlierCopy(ThemeStore.defaultLightTitle, before: 2), title: ThemeStore.defaultLightTitle)
check(store.updateBundledThemeColors(after: 1) == 4, "the second update is done")
let updatedSolarized = store.read(title: "SolarizedLite")!
check(near(updatedSolarized["EditorText"], [0.372549, 0.447059, 0.478431]) && near(updatedSolarized["SyntaxComment"], [0.376471, 0.396078, 0.74902]),
      "a copy of the first update gets the second")
check(near(updatedSolarized["SyntaxCommand"], [0.25, 0.5, 0.75]), "a color the user chose stays in the second update")
let updatedLite = store.read(title: ThemeStore.defaultLightTitle)!
check(near(updatedLite["SyntaxComment"], [0.921569, 0, 0]) && near(updatedLite["EditorHighlightBraces"], [0.752941, 0, 0.752941]),
      "TeX2img Lite's comments and braces become readable")
check(ThemePalette.sameColors(updatedLite, bundledStore.read(title: ThemeStore.defaultLightTitle)!), "the updated TeX2img Lite is the bundled one")
// Copies that the second update left (TeXShop 6.00 RC 6): the third gives them the colors chosen after RC 6 once, and they
// are the bundled themes again, not marked as customized; a color the user chose stays.
for theme in Set(ThemeStore.bundledColorChanges.filter { $0.update >= 3 }.map(\.theme)).sorted() {
    try! store.write(earlierCopy(theme, before: 3), title: theme)
}
var chosenFootnote = earlierCopy("SolarizedLite", before: 3)
chosenFootnote["FootnoteColor"] = [0.25, 0.5, 0.75, 1.0]
try! store.write(chosenFootnote, title: "SolarizedLite")
check(store.updateBundledThemeColors(after: 2) == 4, "the third and fourth updates are done")
for theme in Set(ThemeStore.bundledColorChanges.filter { $0.update >= 3 }.map(\.theme)).sorted() where theme != "SolarizedLite" {
    check(ThemePalette.sameColors(store.read(title: theme)!, bundledStore.read(title: theme)!) && !themes.isChanged(theme),
          "the third update makes \(theme) the bundled one")
}
let updatedSolarizedLite = store.read(title: "SolarizedLite")!
check(near(updatedSolarizedLite["FootnoteColor"], [0.25, 0.5, 0.75]), "a footnote color the user chose stays in the third update")
check(near(store.read(title: "SolarizedDark")?["SyntaxMarkerCurly"], [0.165, 0.63, 0.596])
      && near(store.read(title: "LiteTheme")?["EditorHighlightContent"], [1, 1, 0]), "SolarizedDark's braces and LiteTheme's content")
check((store.read(title: "LiteTheme")?["EditorInvisibleChar"] as? [NSNumber])?.last?.doubleValue == 1, "the opacity stays")
// The marks of invisible characters of copies of RC 6 (TeXShop fc5611fc2): they show on the background, and are told from
// comments. The fourth update gives them also to a folder whose third update a TeX2img before them has done.
for (theme, before, after) in [("DarkTheme", [0.5, 0.5, 0.5], [0.631373, 0.631373, 0.631373]), ("Dracula", [0.5, 0.5, 0.5], [0.6, 0.6, 0.6]),
                               ("PreTeXt-Dark", [0.5, 0.5, 0.5], [0.694118, 0.576471, 0.470588]),
                               ("TransparentTheme", [1.0, 0.2591806980749561, 0.08802808622434433], [0.458824, 0.517647, 0.529412])] {
    var copy = bundledStore.read(title: theme)!
    copy["EditorInvisibleChar"] = before.map { NSNumber(value: $0) } + [NSNumber(value: 1)]
    try! store.write(copy, title: theme)
    check(store.updateBundledThemeColors(after: 3) == 4 && near(store.read(title: theme)?["EditorInvisibleChar"], after)
          && near(bundledStore.read(title: theme)?["EditorInvisibleChar"], after), "\(theme): the marks of invisible characters of RC 6 are updated")
    try! store.write(bundledStore.read(title: theme)!, title: theme)
}
try! store.write(bundledStore.read(title: "SolarizedLite")!, title: "SolarizedLite")
// Footnotes are told from commands (color difference CIE76 at least 20) in the bundled themes TeX2img shares with
// TeXShop, which colors them; TeX2img's own themes are TeX2img's alone, and TeX2img does not color footnotes.
func lab(_ value: Any?) -> [Double] {
    let c = (value as! [NSNumber]).prefix(3).map { min(max($0.doubleValue, 0), 1) }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    let xyz = [(0.4124 * c[0] + 0.3576 * c[1] + 0.1805 * c[2]) / 0.95047, 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2],
               (0.0193 * c[0] + 0.1192 * c[1] + 0.9505 * c[2]) / 1.08883]
    let f = xyz.map { $0 > 216.0 / 24389.0 ? cbrt($0) : (24389.0 / 27.0 * $0 + 16) / 116 }
    return [116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])]
}
for title in bundledStore.titles() where title != ThemeStore.defaultLightTitle && title != ThemeStore.defaultDarkTitle {
    let theme = bundledStore.read(title: title)!
    guard theme["FootnoteColor"] != nil, theme["SyntaxCommand"] != nil else { continue }
    let (a, b) = (lab(theme["FootnoteColor"]), lab(theme["SyntaxCommand"]))
    let difference = sqrt((0..<3).map { pow(a[$0] - b[$0], 2) }.reduce(0, +))
    check(difference >= 20, "\(title): the footnotes are told from the commands (\(difference))")
}
// A theme that is there but cannot be read leaves the update for the next launch.
try! Data("not a property list".utf8).write(to: store.url(forTitle: "LiteTheme")!)
check(store.updateBundledThemeColors(after: 0) == 0, "an unreadable theme keeps the update pending")
try! FileManager.default.removeItem(at: store.url(forTitle: "LiteTheme")!)
// A damaged copy of a bundled theme (not a property list, or a folder) is read from the bundled theme while TeX2img
// runs, and is put back at the next launch; the damaged file goes to the backups. A theme of the user's own and a copy
// that is fine stay as they are (TeXShop's repair of ~/Library/TeXShop).
try! Data("not a property list".utf8).write(to: store.url(forTitle: "Dracula")!)
try? FileManager.default.removeItem(at: store.url(forTitle: "GLG-Lite")!)
try! FileManager.default.createDirectory(at: store.url(forTitle: "GLG-Lite")!, withIntermediateDirectories: false)
try! Data("garbage".utf8).write(to: store.url(forTitle: "Mine Damaged")!)
let fineManteuffel = store.read(title: "Manteuffel")!
let library = ThemeLibrary(store: store)
let themeBackups = store.directory.deletingLastPathComponent().appendingPathComponent("Backups/Themes", isDirectory: true)
check(store.read(title: "Dracula") == nil && store.read(title: "GLG-Lite") == nil, "damaged themes")
check(ThemePalette.sameColors(library.colors(title: "Dracula") ?? [:], bundledStore.read(title: "Dracula")!), "a damaged copy is read from the bundled theme")
check((try? Data(contentsOf: store.url(forTitle: "Dracula")!)) == Data("not a property list".utf8), "reading does not change the file")
store.installBundledThemes(from: ThemeStore.bundledDirectory)
check(ThemePalette.sameColors(store.read(title: "Dracula") ?? [:], bundledStore.read(title: "Dracula")!), "a damaged copy is put back at launch")
check(ThemePalette.sameColors(store.read(title: "GLG-Lite") ?? [:], bundledStore.read(title: "GLG-Lite")!), "a folder in place of a copy is put back")
check((try? Data(contentsOf: themeBackups.appendingPathComponent("Dracula.plist"))) == Data("not a property list".utf8),
      "the damaged copy is in the backups")
check(FileManager.default.fileExists(atPath: themeBackups.appendingPathComponent("GLG-Lite.plist").path), "the folder is in the backups")
check(themeBackups.path.contains("/settings-home/"), "the backups are in the test home")
check(store.read(title: "Mine Damaged") == nil && (try? Data(contentsOf: store.url(forTitle: "Mine Damaged")!)) == Data("garbage".utf8),
      "a damaged theme of the user's own stays")
check(store.read(title: "Manteuffel").map { ThemePalette.sameColors($0, fineManteuffel) } == true, "a copy that is fine stays")
try! Data("damaged again".utf8).write(to: store.url(forTitle: "Dracula")!)
store.installBundledThemes(from: ThemeStore.bundledDirectory)
check((try? Data(contentsOf: themeBackups.appendingPathComponent("Dracula 2.plist"))) == Data("damaged again".utf8)
      && (try? Data(contentsOf: themeBackups.appendingPathComponent("Dracula.plist"))) == Data("not a property list".utf8),
      "an earlier backup is kept")
try! FileManager.default.removeItem(at: store.url(forTitle: "Mine Damaged")!)
// A repair that cannot copy the bundled theme leaves the damaged file where it is, and the next launch repairs it
// (the damaged file had gone to the backups and nothing came in its place).
let unreadableBundle = store.directory.deletingLastPathComponent().appendingPathComponent("unreadable-bundle", isDirectory: true)
try? FileManager.default.removeItem(at: unreadableBundle)
try! FileManager.default.copyItem(at: ThemeStore.bundledDirectory!, to: unreadableBundle)
let unreadableDracula = unreadableBundle.appendingPathComponent("Dracula.plist")
try! FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadableDracula.path)
try! Data("damaged once more".utf8).write(to: store.url(forTitle: "Dracula")!)
store.installBundledThemes(from: unreadableBundle)
check((try? Data(contentsOf: store.url(forTitle: "Dracula")!)) == Data("damaged once more".utf8),
      "a failed repair leaves the damaged file in place")
check(!FileManager.default.fileExists(atPath: themeBackups.appendingPathComponent("Dracula 3.plist").path), "a failed repair makes no backup")
check(!store.titles().contains { $0.hasPrefix(".") } && (try! FileManager.default.contentsOfDirectory(atPath: store.directory.path)).allSatisfy { !$0.hasPrefix(".Dracula") },
      "a failed repair leaves no hidden copy")
try! FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadableDracula.path)
store.installBundledThemes(from: unreadableBundle)
check(ThemePalette.sameColors(store.read(title: "Dracula") ?? [:], bundledStore.read(title: "Dracula")!), "the next launch repairs it")
check((try? Data(contentsOf: themeBackups.appendingPathComponent("Dracula 3.plist"))) == Data("damaged once more".utf8), "and keeps it in the backups")
try! FileManager.default.removeItem(at: unreadableBundle)
let themeDefaults = MemoryDefaults()
themeDefaults.removeObject(forKey: ThemeStore.bundledColorsUpdateKey)
try! store.write(earlierCopy("SolarizedDark"), title: "SolarizedDark")
ThemeLibrary.shared.prepare(defaults: themeDefaults)
check(themeDefaults.integer(forKey: ThemeStore.bundledColorsUpdateKey) == 4
      && near(store.read(title: "SolarizedDark")?["EditorHighlightContent"], [0.227451, 0.219608, 0.039216]), "launch updates the copies once")
themeDefaults.removeObject(forKey: ThemeStore.bundledColorsUpdateKey)

// Migration of customized colors from an earlier profile.
var legacy: Profile = [:]
legacy[CommentColorForLightModeKey] = NSColor(deviceRed: 0, green: 0.5, blue: 0, alpha: 1).serializedString
legacy[CommandColorForLightModeKey] = NSColor.defaultCommandColorForLightMode.serializedString
legacy[CommentColorForDarkModeKey] = NSColor.defaultCommentColorForDarkMode.serializedString
controller.migrateLegacyColors(from: legacy)
check(themes.darkTitle == ThemeStore.defaultDarkTitle, "untouched dark colors keep the default theme")
check(themes.lightTitle != ThemeStore.defaultLightTitle, "customized light colors become a theme")
let migrated = store.read(title: themes.lightTitle)
let comment = ThemePalette.color(.comment, in: migrated, dark: false).usingColorSpace(.deviceRGB)!
check(comment.greenComponent > 0.4 && comment.redComponent < 0.1, "migrated comment color")
controller.migrateLegacyColors(from: legacy)
check(store.titles().filter { $0.hasPrefix(themes.lightTitle) }.count == 1, "migration does not duplicate themes")

// The whole window (sidebar, toolbar area and the selected category), drawn off screen.
settings.setSearchQuery("")
settings.select("Editor")
if let content = settings.window?.contentView {
    // Only light: off screen, the window background of dark mode is not drawn.
    for appearance in [NSAppearance.Name.aqua] {
        settings.window?.appearance = NSAppearance(named: appearance)
        content.layoutSubtreeIfNeeded()
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(language)-window-\(appearance == .aqua ? "light" : "dark").png"))
    }
}

// The sidebar list fits its column at every sidebar width and cannot be scrolled sideways
// (as in TeXShop: a narrow sidebar used to leave the list wider than its column).
if let window = settings.window, let split = window.contentViewController as? NSSplitViewController,
   let table = all(NSTableView.self, in: split.splitViewItems[0].viewController.view).first,
   let listScroll = table.enclosingScrollView {
    let listClip = listScroll.contentView
    // Resizing must not be saved as the window's frame: the next run would start at that size.
    let autosaveName = window.frameAutosaveName
    window.setFrameAutosaveName("")
    let originalFrame = window.frame
    defer { window.setFrame(originalFrame, display: false); window.setFrameAutosaveName(autosaveName) }
    for windowWidth in [window.contentMinSize.width, 1040.0] {
        for sidebarWidth in [190.0, 300.0, 190.0, 250.0] {
            window.setContentSize(NSSize(width: windowWidth, height: 700))
            split.splitView.setPosition(sidebarWidth, ofDividerAt: 0)
            window.contentView?.layoutSubtreeIfNeeded()
            let place = "sidebar \(sidebarWidth), window \(windowWidth)"
            check(table.frame.width <= listClip.bounds.width + 0.5,
                  "sidebar list \(table.frame.width) fits its \(listClip.bounds.width)-point column, \(place)")
            check(!listScroll.hasHorizontalScroller && listScroll.horizontalScrollElasticity == .none,
                  "sidebar list has no horizontal scroller or horizontal bounce")
            var shifted = listClip.bounds
            shifted.origin.x = 60
            check(abs(listClip.constrainBoundsRect(shifted).origin.x) < 0.5,
                  "sidebar list cannot be scrolled sideways (\(listClip.constrainBoundsRect(shifted).origin.x)), \(place)")
        }
    }
} else {
    check(false, "the sidebar list is found")
}

// Menu shortcuts: a menu that is never shown, and defaults in the test home.
let menu = NSMenu(title: "Main")
func add(_ title: String, _ submenu: NSMenu) -> NSMenu {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    submenu.title = title
    menu.addItem(item)
    return submenu
}
let file = add("File", NSMenu())
let save = file.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
let open = file.addItem(withTitle: "Open", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
let edit = add("Edit", NSMenu())
let copy = edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
let print_ = file.addItem(withTitle: "Print", action: #selector(NSView.printView(_:)), keyEquivalent: "P")
let defaults = MemoryDefaults()
defaults.removeObject(forKey: ShortcutStore.overridesKey)
// A new store reads the defaults from the menu, as at launch.
func relaunch() -> ShortcutStore {
    for (item, key) in [(save, "s"), (open, "o"), (copy, "c")] {
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = .command
    }
    return ShortcutStore(menu: menu, defaults: defaults)
}
var shortcutStore = relaunch()
check(shortcutStore.commands.count == 4, "customizable commands")
check(save.identifier?.rawValue == "TSShortcut.saveDocument:.0", "TeXShop's identifier scheme")
check(shortcutStore.commands.first { $0.item === print_ }.map { ShortcutBinding($0.defaultKey, $0.defaultModifiers) } == ShortcutBinding("p", [.command, .shift]),
      "an upper-case key is Shift and the letter")
let saveCommand = shortcutStore.commands.first { $0.item === save }!
check(shortcutStore.setKey("o", modifiers: .command, for: saveCommand) != nil && save.keyEquivalent == "s", "a key used by another command is refused")
check(shortcutStore.setKey("x", modifiers: [], for: saveCommand) != nil, "a plain key is refused")
check(ShortcutKeys.isAllowed(key: String(UnicodeScalar(UInt8(0))), modifiers: .command) == false, "control characters are refused")
check(shortcutStore.setKey("k", modifiers: [.command, .option], for: saveCommand) == nil && save.keyEquivalent == "k"
      && save.keyEquivalentModifierMask == [.command, .option], "a new key is applied to the menu")
check(defaults.dictionary(forKey: ShortcutStore.overridesKey)?["TSShortcut.saveDocument:.0"] != nil, "the assignment is saved")
shortcutStore = relaunch()
check(save.keyEquivalent == "k", "a saved assignment is applied at launch")
check(ShortcutKeys.display(key: "k", modifiers: [.command, .option]) == "⌥⌘K" && ShortcutKeys.display(key: "P", modifiers: .command) == "⇧⌘P",
      "displayed keys")
// A saved key that a menu item now uses stays inactive and is listed as unavailable.
for (item, key) in [(save, "s"), (open, "o")] { item.keyEquivalent = key; item.keyEquivalentModifierMask = .command }
copy.keyEquivalent = "k"
copy.keyEquivalentModifierMask = [.command, .option]
shortcutStore = ShortcutStore(menu: menu, defaults: defaults)
check(save.keyEquivalent == "s" && shortcutStore.unavailableCommands == ["File › Save"], "a colliding saved key is inactive")
shortcutStore = relaunch()
let restored = shortcutStore.commands.first { $0.item === save }!
check(shortcutStore.restore(restored) == nil && save.keyEquivalent == "s" && defaults.object(forKey: ShortcutStore.overridesKey) == nil,
      "restore the default")
_ = shortcutStore.setKey("", modifiers: [], for: shortcutStore.commands.first { $0.item === open }!)
check(open.keyEquivalent == "" && shortcutStore.hasCustomShortcuts, "remove a shortcut")
shortcutStore.restoreAll()
check(open.keyEquivalent == "o" && !shortcutStore.hasCustomShortcuts, "restore all")
let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                             characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
check(shortcutStore.matches(for: event).map(\.path) == ["Edit › Copy"] && shortcutStore.matches(for: event).first?.winner == true, "search by key")
// A match that does not run for the key shows its path and, below it, the reason as a settings warning.
let copyAgain = edit.addItem(withTitle: "Copy Again", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
let pane = ShortcutPaneController()
pane.store = shortcutStore
let paneWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
paneWindow.contentView = pane.view
pane.window = paneWindow
pane.view.frame = paneWindow.contentView!.bounds
paneWindow.contentView!.layoutSubtreeIfNeeded()
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(pane.searchingByKey && pane.handleKeySearchEvent(event), "start a key search")
let keyTable = all(NSTableView.self, in: pane.view).first!
check(keyTable.numberOfRows == 2, "two matches for the key: \(keyTable.numberOfRows)")
let winnerCell = pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: 0) as? NSTextField
check(winnerCell?.stringValue.hasPrefix("Edit › Copy — ") == true && pane.tableView(keyTable, heightOfRow: 0) == keyTable.rowHeight,
      "the match that runs keeps one line")
let loserCell = pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: 1)
check(loserCell?.identifier?.rawValue == "shortcut.inactive-command", "the inactive match is a warning cell")
let loserTexts = loserCell.map { all(NSTextField.self, in: $0).map(\.stringValue) } ?? []
check(loserTexts.first == "Edit › Copy Again" && loserTexts.last?.contains("Edit › Copy") == true && loserTexts.count == 2,
      "path above the reason: \(loserTexts)")
check(loserCell.map { !all(NSImageView.self, in: $0).isEmpty } == true, "the warning has the triangle")
let wideHeight = pane.tableView(keyTable, heightOfRow: 1)
keyTable.tableColumns[0].width = 120
let narrowHeight = pane.tableView(keyTable, heightOfRow: 1)
check(wideHeight > keyTable.rowHeight && narrowHeight > wideHeight, "the row grows with the wrapped reason: \(wideHeight) \(narrowHeight)")
keyTable.tableColumns[0].width = 330
keyTable.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<keyTable.numberOfRows))
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    render(pane.view, width: 560, appearance: appearance, to: output.appendingPathComponent("key-search-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
}
edit.removeItem(copyAgain)

// Recording in the list, as in Xcode and TeXShop 6.00: no sheet, the key goes into the row.
// render() took the pane out of its window.
func putPaneInWindow() {
    paneWindow.contentView = pane.view
    pane.view.frame = paneWindow.contentView!.bounds
    paneWindow.contentView!.layoutSubtreeIfNeeded()
}
putPaneInWindow()
pane.stopKeySearch()
pane.reloadCommands()
check(!all(NSButton.self, in: pane.view).contains { ["Change…", "Remove Shortcut", "変更…"].contains($0.title) }, "the recording sheet's buttons are gone")
check(keyTable.usesAlternatingRowBackgroundColors, "the list has striped rows")
func key(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: paneWindow.windowNumber, context: nil,
                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}
func statusText() -> String {
    (all(NSTextField.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.status-text" })?.stringValue ?? "<missing>"
}
func statusWarns() -> Bool {
    (all(NSStackView.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.status" })?.arrangedSubviews.first?.isHidden == false
}
func rowOf(_ item: NSMenuItem) -> Int {
    (0..<keyTable.numberOfRows).first { (pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: $0) as? NSTextField)?.stringValue.hasSuffix(item.title) == true } ?? -1
}
let saveRow = rowOf(save)
check(saveRow >= 0, "Save is listed")
keyTable.selectRowIndexes(IndexSet(integer: saveRow), byExtendingSelection: false)
check(statusText() == String(format: NSLocalizedString("Default shortcut: %@", comment: ""), "⌘S") && !statusWarns(),
      "the line under the list shows the default shortcut: \(statusText())")
pane.beginRecording(at: saveRow)
check(pane.isRecording && paneWindow.firstResponder?.isKind(of: NSView.self) == true
      && (paneWindow.firstResponder as? NSView)?.identifier?.rawValue == "shortcut.recorder", "recording starts in the row")
check(pane.tableView(keyTable, viewFor: keyTable.tableColumns[1], row: saveRow)?.identifier?.rawValue == "shortcut.recording",
      "the shortcut cell is the recording field")
// A selected row of the list with the focus is drawn for a dark background, and AppKit has its controls drawn white. The
// key and the remove button stand on the white field: they keep the normal background style, also when told they stand on
// a selected row (TeXShop 6.00).
if let recorder = all(NSView.self, in: pane.view).first(where: { $0.identifier?.rawValue == "shortcut.recorder" }),
   let removeButton = all(NSButton.self, in: recorder).first(where: { $0.identifier?.rawValue == "shortcut.recorder-remove" }),
   let removeCell = removeButton.cell,
   let keyCell = all(NSTextField.self, in: recorder).first(where: { $0.identifier?.rawValue == "shortcut.recorder-text" })?.cell {
    removeCell.backgroundStyle = .emphasized
    keyCell.backgroundStyle = .emphasized
    check(removeCell.backgroundStyle == .normal && removeCell.interiorBackgroundStyle == .normal,
          "the remove button keeps its own colors in a selected row: \(removeCell.backgroundStyle.rawValue)")
    check(keyCell.backgroundStyle == .normal && keyCell.interiorBackgroundStyle == .normal,
          "the key keeps its own color in a selected row: \(keyCell.backgroundStyle.rawValue)")
    check(!removeButton.isHidden && recorder.subviews.last === removeButton, "the remove button is in front of the field")
    // The field is the one element with the key; the key's text is not a second one, the remove button is.
    let children = NSAccessibility.unignoredChildren(from: recorder.accessibilityChildren() ?? []).map { $0 as AnyObject }
    let keyText = all(NSTextField.self, in: recorder).first { $0.identifier?.rawValue == "shortcut.recorder-text" }
    check(recorder.isAccessibilityElement() && !children.contains { $0 === keyText || $0 === keyCell }
          && children.contains { $0 === removeButton || $0 === removeCell },
          "the field's accessibility children are the remove button without the key's text: \(children)")
} else {
    check(false, "the recording field, its key and its remove button")
}
// The keys AppKit shows change (another keyboard layout) while recording: recording goes on, and the line under the list
// still shows the default (as the layout shows it).
NotificationCenter.default.post(name: ShortcutStore.shownKeysChangedNotification, object: pane.store)
check(pane.isRecording && (paneWindow.firstResponder as? NSView)?.identifier?.rawValue == "shortcut.recorder"
      && statusText() == String(format: NSLocalizedString("Default shortcut: %@", comment: ""), "⌘S"),
      "recording goes on when the shown keys change: \(statusText())")
// A key used by another command is refused; recording goes on with the reason under the list and the triangle in the row.
check(pane.handleKeySearchEvent(key("o", .command, code: 31)) && pane.isRecording && save.keyEquivalent == "s", "a used key is refused")
check(statusText().contains("File › Open") && statusWarns(), "the refusal names the command: \(statusText())")
// Laid out by its constraints, as in the settings window, the line keeps its whole text.
let statusPaneFrame = pane.view.frame
_ = layOut(pane.view, width: 560)
let statusField = all(NSTextField.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.status-text" }!
check(statusField.frame.width >= ceil(statusField.attributedStringValue.size().width) - 1,
      "the refusal shows its whole text: \(statusField.frame.width) for \(statusField.attributedStringValue.size().width)")
pane.view.removeFromSuperview()
paneWindow.contentView = pane.view
pane.view.frame = statusPaneFrame
paneWindow.makeFirstResponder(all(NSView.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.recorder" })
let recordingWarning = all(NSImageView.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.recording-warning" }
check(recordingWarning?.isHidden == false, "the row shows the triangle while a key is refused")
check(pane.handleKeySearchEvent(key("x", code: 7)) && pane.isRecording && statusText().contains("F1"), "a plain key is refused")
// The Globe key, which AppKit would drop from the key, is refused with a character key, a fullwidth one too (TeXShop 6.00).
let globeRefusal = NSLocalizedString("Shortcuts with the Globe key (fn) can't be assigned to TeX2img commands.", comment: "")
check(globeRefusal.contains("TeX2img"), "the Globe refusal is localized: \(globeRefusal)")
check(pane.handleKeySearchEvent(key("b", [.control, .command, .function], code: 11)) && pane.isRecording && save.keyEquivalent == "s"
      && statusText() == globeRefusal && statusWarns(), "a key with the Globe key is refused: \(statusText())")
check(pane.handleKeySearchEvent(key("\u{FF0C}", [.command, .function], code: 43)) && pane.isRecording && save.keyEquivalent == "s"
      && statusText() == globeRefusal, "a fullwidth key with the Globe key is refused: \(statusText())")
// A free key is assigned at once and ends recording.
check(pane.handleKeySearchEvent(key("j", [.command, .option], code: 38)) && !pane.isRecording, "a free key ends recording")
check(save.keyEquivalent == "j" && save.keyEquivalentModifierMask == [.command, .option], "a free key is assigned at once")
check(!statusWarns() && statusText().contains("⌘S"), "the line shows the default again: \(statusText())")
// Escape keeps the shortcut; Delete removes it.
pane.beginRecording(at: rowOf(save))
check(pane.handleKeySearchEvent(key("\u{1b}", code: 53)) && !pane.isRecording && save.keyEquivalent == "j", "Escape ends recording")
pane.beginRecording(at: rowOf(save))
check(pane.handleKeySearchEvent(key("\u{7f}", code: 51)) && !pane.isRecording && save.keyEquivalent == "", "Delete removes the shortcut")
pane.beginRecording(at: rowOf(save))
check(recordingWarning?.superview.flatMap { all(NSButton.self, in: $0).first { $0.identifier?.rawValue == "shortcut.recorder-remove" } }?.isHidden == true,
      "no remove button for a command without a shortcut")
// A click elsewhere ends recording.
paneWindow.makeFirstResponder(keyTable)
check(!pane.isRecording, "moving the focus ends recording")
// An arrow carries the Globe flag of its own: Control-Right Arrow is recorded.
pane.beginRecording(at: rowOf(save))
check(pane.handleKeySearchEvent(key("\u{F703}", [.control, .function], code: 124)) && !pane.isRecording
      && save.keyEquivalent == "\u{F703}" && save.keyEquivalentModifierMask.intersection(ShortcutBinding.modifierMask) == .control,
      "an arrow with its own Globe flag is recorded: \(statusText())")
_ = shortcutStore.restore(shortcutStore.commands.first { $0.item === save }!)
check(save.keyEquivalent == "s", "restored for the next checks")

// Key search ends when the focus leaves the menu shortcut controls, and the field's cancel button forgets the key.
let keyView = all(NSView.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.key" }!
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(pane.handleKeySearchEvent(event) && keyTable.numberOfRows == 1, "a key is searched")
check(keyView.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityPerformCancel)) && keyView.accessibilityPerformCancel(),
      "the cancel button is offered while a key is shown")
check(pane.searchingByKey && keyTable.numberOfRows == keyTable.numberOfRows && !keyView.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityPerformCancel)),
      "clearing forgets the key and stays in key search")
pane.windowFirstResponderChanged(keyTable)
check(pane.searchingByKey, "the list keeps key search")
// The settings search field of the sidebar, outside the pane.
pane.windowFirstResponderChanged(NSSearchField())
check(!pane.searchingByKey, "another control ends key search")
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    putPaneInWindow()
    keyTable.selectRowIndexes(IndexSet(integer: rowOf(save)), byExtendingSelection: false)
    pane.beginRecording(at: rowOf(save))
    _ = pane.handleKeySearchEvent(key("o", .command, code: 31))
    render(pane.view, width: 560, appearance: appearance, to: output.appendingPathComponent("recording-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
    pane.endRecording()
    putPaneInWindow()
}
// View › Enter Full Screen has Globe-F, which macOS keeps; Control-Command-F stays Next Mark's (TeXShop 6.00).
pane.endRecording()
pane.stopKeySearch()
let view = add("View", NSMenu())
let fullScreen = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
// The hidden copy AppKit adds for an item that has a key in the nib.
let hiddenFullScreen = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
hiddenFullScreen.keyEquivalentModifierMask = [.control, .command]
hiddenFullScreen.isHidden = true
hiddenFullScreen.allowsKeyEquivalentWhenHidden = true
let nextMark = edit.addItem(withTitle: "Next Mark", action: NSSelectorFromString("doNextMark:"), keyEquivalent: "f")
nextMark.keyEquivalentModifierMask = [.control, .command]
ShortcutKeys.giveFullScreenGlobeKey(menu)
check(fullScreen.keyEquivalent == "f" && fullScreen.keyEquivalentModifierMask == .function, "Enter Full Screen has Globe-F: \(fullScreen.keyEquivalentModifierMask)")
check(hiddenFullScreen.keyEquivalent == "", "the hidden copy keeps no key")
// A key saved for Enter Full Screen before is left out.
defaults.set([ShortcutStore.fullScreenCommandID: ShortcutBinding("g", [.command, .option]).propertyList], forKey: ShortcutStore.overridesKey)
shortcutStore = relaunch()
let fullScreenCommand = shortcutStore.commands.first { $0.item === fullScreen }
check(fullScreenCommand?.managedBySystem == true && fullScreen.keyEquivalent == "f" && fullScreen.keyEquivalentModifierMask == .function
      && !shortcutStore.hasCustomShortcuts, "a saved key for Enter Full Screen is not applied")
defaults.removeObject(forKey: ShortcutStore.overridesKey)
shortcutStore = relaunch()
if let fullScreenCommand = shortcutStore.commands.first(where: { $0.item === fullScreen }) {
    check(shortcutStore.setKey("g", modifiers: [.command, .option], for: fullScreenCommand) != nil && fullScreen.keyEquivalent == "f"
          && !shortcutStore.isCustomized(fullScreenCommand) && shortcutStore.restore(fullScreenCommand) == nil
          && fullScreen.keyEquivalentModifierMask == .function, "Enter Full Screen cannot be changed")
    check(shortcutStore.displayKey(for: fullScreenCommand) == "\u{1F310}\u{FE0E}F" && shortcutStore.displayDefaultKey(for: fullScreenCommand) == "\u{1F310}\u{FE0E}F",
          "Globe-F is shown: \(shortcutStore.displayKey(for: fullScreenCommand))")
} else {
    check(false, "Enter Full Screen is listed")
}
let nextMarkCommand = shortcutStore.commands.first { $0.item === nextMark }!
check(shortcutStore.restore(nextMarkCommand) == nil && nextMark.keyEquivalent == "f" && nextMark.keyEquivalentModifierMask == [.control, .command],
      "Next Mark keeps Control-Command-F")
// Key search tells Globe-F from Control-Command-F.
let globeF = key("f", .function, code: 3)
let controlCommandF = key("f", [.control, .command], code: 3)
check(shortcutStore.matches(for: globeF).map(\.path) == ["View › Enter Full Screen"], "Globe-F finds Enter Full Screen: \(shortcutStore.matches(for: globeF).map(\.path))")
check(shortcutStore.matches(for: key("f", code: 3)).isEmpty, "a bare F does not find Enter Full Screen: \(shortcutStore.matches(for: key("f", code: 3)).map(\.path))")
check(shortcutStore.matches(for: controlCommandF).map(\.path) == ["Edit › Next Mark"], "Control-Command-F finds Next Mark only: \(shortcutStore.matches(for: controlCommandF).map(\.path))")
pane.store = shortcutStore
putPaneInWindow()
pane.reloadCommands()
let fullScreenRow = rowOf(fullScreen)
check(fullScreenRow >= 0, "Enter Full Screen is listed in the pane")
let fullScreenKeyCell = pane.tableView(keyTable, viewFor: keyTable.tableColumns[1], row: fullScreenRow) as? NSTextField
check(fullScreenKeyCell?.stringValue == "\u{1F310}\u{FE0E}F" && fullScreenKeyCell?.textColor == .disabledControlTextColor,
      "the row shows Globe-F dimmed: \(fullScreenKeyCell?.stringValue ?? "<none>")")
keyTable.selectRowIndexes(IndexSet(integer: fullScreenRow), byExtendingSelection: false)
let restoreButton = all(NSButton.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.restore" }
check(statusText() == NSLocalizedString("Cannot Be Changed", comment: "") && restoreButton?.isEnabled == false,
      "the line under the list says it cannot be changed: \(statusText())")
pane.beginRecording(at: fullScreenRow)
check(!pane.isRecording, "Enter Full Screen is not recorded")
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(pane.handleKeySearchEvent(globeF) && keyTable.numberOfRows == 1
      && (pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: 0) as? NSTextField)?.stringValue
         == "View › Enter Full Screen — \(NSLocalizedString("Cannot Be Changed", comment: ""))",
      "key search says Enter Full Screen cannot be changed")
pane.stopKeySearch()
keyTable.selectRowIndexes(IndexSet(integer: rowOf(save)), byExtendingSelection: false)
check(restoreButton?.isEnabled == true && statusText().contains("⌘S"), "another command can be changed: \(statusText())")

// Function search lists, in gray, a menu item with a shortcut and no command, such as one AppKit adds; an item with
// neither is left out. Such a row, like Enter Full Screen, links to App Shortcuts of System Settings (TeXShop 6.00).
let windowMenu = add("Window", NSMenu())
let minimizeAll = windowMenu.addItem(withTitle: "Minimize All", action: NSSelectorFromString("_minimizeAll:"), keyEquivalent: "m")
minimizeAll.keyEquivalentModifierMask = [.option, .command]
let bringAll = windowMenu.addItem(withTitle: "Bring All to Front", action: NSSelectorFromString("_bringAllToFront:"), keyEquivalent: "")
shortcutStore = relaunch()
pane.store = shortcutStore
putPaneInWindow()
pane.reloadCommands()
check(shortcutStore.commands.allSatisfy { $0.item !== minimizeAll }, "Minimize All is not a command")
let minimizeRow = rowOf(minimizeAll)
check(minimizeRow >= 0 && rowOf(bringAll) < 0, "the item with a key is listed, the item without one is not")
check(minimizeRow == keyTable.numberOfRows - 1 && rowOf(fullScreen) < minimizeRow, "rows in menu order")
let minimizeCells = [0, 1].map { pane.tableView(keyTable, viewFor: keyTable.tableColumns[$0], row: minimizeRow) as? NSTextField }
check(minimizeCells[0]?.stringValue == "Window › Minimize All" && minimizeCells[1]?.stringValue == "⌥⌘M"
      && minimizeCells.allSatisfy { $0?.textColor == .disabledControlTextColor }, "the row is gray: \(minimizeCells.map { $0?.stringValue ?? "" })")
func systemSettingsField(_ name: String) -> NSTextField? {
    all(NSTextField.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.system-settings\(name)" }
}
func systemSettingsShown() -> [Bool] { ["-arrow", "", "-guide"].map { systemSettingsField($0)?.isHidden == false } }
keyTable.selectRowIndexes(IndexSet(integer: minimizeRow), byExtendingSelection: false)
check(statusText() == NSLocalizedString("Cannot Be Changed", comment: "") && restoreButton?.isEnabled == false
      && systemSettingsShown() == [true, true, true], "a gray row cannot be changed and links to System Settings: \(statusText()) \(systemSettingsShown())")
pane.beginRecording(at: minimizeRow)
check(!pane.isRecording, "a gray row is not recorded")
let linkField = systemSettingsField("")
let linkURL = linkField.flatMap { $0.attributedStringValue.attribute(.link, at: 0, effectiveRange: nil) as? URL }
check(linkURL?.absoluteString == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts"
      && linkField?.stringValue == NSLocalizedString("Change in System Settings…", comment: "")
      && linkField?.stringValue.hasPrefix("Change") == (language == "en"), "the link opens Keyboard Shortcuts: \(linkURL?.absoluteString ?? "none")")
check(systemSettingsField("-arrow")?.cell?.isAccessibilityElement() == false, "the arrow is not read out")
check(systemSettingsField("-guide")?.stringValue.contains(language == "ja" ? "アプリのショートカット" : "App Shortcuts") == true, "the guide names App Shortcuts")
keyTable.selectRowIndexes(IndexSet(integer: rowOf(fullScreen)), byExtendingSelection: false)
check(systemSettingsShown() == [true, true, true], "Enter Full Screen links to System Settings")
keyTable.selectRowIndexes(IndexSet(integer: rowOf(save)), byExtendingSelection: false)
check(systemSettingsShown() == [false, false, false] && statusText().contains("⌘S"), "a command that can be changed has no link")
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    putPaneInWindow()
    keyTable.selectRowIndexes(IndexSet(integer: rowOf(minimizeAll)), byExtendingSelection: false)
    keyTable.scrollRowToVisible(rowOf(minimizeAll))
    render(pane.view, width: 560, appearance: appearance, to: output.appendingPathComponent("system-settings-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
}
putPaneInWindow()
// Words of the function search find the gray row.
let searchField = all(NSSearchField.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.function" }!
searchField.stringValue = "minimize"
pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchField))
check(keyTable.numberOfRows == 1 && rowOf(minimizeAll) == 0, "the search finds the gray row: \(keyTable.numberOfRows)")
searchField.stringValue = ""
pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchField))
// Key search: the selected match that cannot be changed links to System Settings too.
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(pane.handleKeySearchEvent(key("m", [.option, .command], code: 46)) && keyTable.numberOfRows == 1
      && systemSettingsShown() == [true, true, true], "key search links a match that cannot be changed")
// The key-search field spells the key as the shortcut column of the command it runs: Shift-2 is compared as @ and
// shown as ⇧⌘2; JIS Shift-¥ is | and ⇧⌘¥ alike (TeXShop 6.00).
let digit = windowMenu.addItem(withTitle: "Digit", action: NSSelectorFromString("_digit:"), keyEquivalent: "2")
digit.keyEquivalentModifierMask = [.command, .shift]
check(pane.handleKeySearchEvent(key("@", [.command, .shift], code: 19)) && searchField.stringValue == "⇧⌘2"
      && (pane.tableView(keyTable, viewFor: keyTable.tableColumns[1], row: 0) as? NSTextField)?.stringValue == "⇧⌘2",
      "the field shows the menu's spelling: \(searchField.stringValue)")
windowMenu.removeItem(digit)
check(pane.handleKeySearchEvent(key("f", .function, code: 3)) && searchField.stringValue == "\u{1F310}\u{FE0E}F", "Globe-F in the field: \(searchField.stringValue)")
check(pane.handleKeySearchEvent(key("g", .function, code: 5)) && keyTable.numberOfRows == 0 && searchField.stringValue == "\u{1F310}\u{FE0E}G",
      "a key with no match keeps the Globe key: \(searchField.stringValue)")
pane.stopKeySearch()

// #76: a custom shortcut is bold with its command's name, and the filter button keeps All, Assigned, Unassigned or
// Changed commands in the function list (TeXShop 6.00).
let noDefault = edit.addItem(withTitle: "No Default", action: NSSelectorFromString("doNoDefault:"), keyEquivalent: "")
shortcutStore = relaunch()
pane.store = shortcutStore
putPaneInWindow()
pane.reloadCommands()
func cellsOf(_ item: NSMenuItem) -> [NSTextField?] {
    let row = rowOf(item)
    return row < 0 ? [] : [0, 1].map { pane.tableView(keyTable, viewFor: keyTable.tableColumns[$0], row: row) as? NSTextField }
}
func isBold(_ field: NSTextField?) -> Bool { field?.font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false }
let saveCmd = shortcutStore.commands.first { $0.item === save }!
let noDefaultCmd = shortcutStore.commands.first { $0.item === noDefault }!
check(cellsOf(save).count == 2 && !cellsOf(save).contains(where: isBold), "a default shortcut is not bold")
check(shortcutStore.setKey("k", modifiers: [.command, .option], for: saveCmd) == nil && shortcutStore.isCustomized(saveCmd), "a changed key is custom")
pane.reloadCommands()
check(cellsOf(save).count == 2 && cellsOf(save).allSatisfy(isBold) && !cellsOf(open).contains(where: isBold), "the custom shortcut and its command are bold")
// A removed key of a command with no default shows what the default shows, and is not custom.
check(shortcutStore.setKey("", modifiers: [], for: noDefaultCmd) == nil && !shortcutStore.isCustomized(noDefaultCmd), "no key for a command with none is not custom")
let filterButton = all(NSButton.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.filter" }!
check(filterButton.toolTip == String(format: NSLocalizedString("Filter Shortcuts: %@", comment: ""), NSLocalizedString("Shortcut Filter: All", comment: ""))
      && filterButton.contentTintColor == nil, "the filter button names the filter: \(filterButton.toolTip ?? "")")
let filterMenu = pane.filterMenu()
check(filterMenu.items.map(\.isSeparatorItem) == [false, true, false, false, false] && filterMenu.items.first?.state == .on,
      "the filter menu: All, a separator, then three filters")
pane.setFilter(.changed)
let hintField = all(NSTextField.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.hint" }!
check(keyTable.numberOfRows == 1 && rowOf(save) == 0, "Changed lists the changed command: \(keyTable.numberOfRows)")
check(filterButton.contentTintColor == .controlAccentColor && filterButton.toolTip?.hasSuffix(NSLocalizedString("Shortcut Filter: Changed", comment: "")) == true,
      "the button shows that a filter is on")
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    render(pane.view, width: 560, appearance: appearance, to: output.appendingPathComponent("filter-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
    putPaneInWindow()
}
// Restored while the list is filtered, the command stays until the filter or the search changes.
_ = shortcutStore.restore(saveCmd)
pane.reloadCommands()
check(rowOf(save) == 0 && !cellsOf(save).contains(where: isBold), "a restored command stays in the filtered list, not bold")
pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchField))
check(keyTable.numberOfRows == 0 && hintField.stringValue == NSLocalizedString("No changed shortcuts.", comment: ""),
      "a new search works the list out again: \(hintField.stringValue)")
pane.setFilter(.unassigned)
check(keyTable.numberOfRows == 1 && rowOf(noDefault) == 0, "Unassigned lists the command with no key")
check(shortcutStore.setKey("l", modifiers: [.command, .option], for: noDefaultCmd) == nil, "the command gets a key")
pane.setFilter(.unassigned)
check(keyTable.numberOfRows == 0 && hintField.stringValue == NSLocalizedString("Every command has a shortcut.", comment: ""), "every command has a key")
pane.setFilter(.assigned)
check(rowOf(minimizeAll) >= 0 && rowOf(save) >= 0 && keyTable.numberOfRows == shortcutStore.commands.count + 1, "Assigned lists the rows with a key, gray ones too")
// A saved key another item has leaves the default shown: not custom, not bold.
_ = shortcutStore.restore(noDefaultCmd)
check(shortcutStore.setKey("k", modifiers: [.command, .option], for: saveCmd) == nil, "a key for Save")
save.keyEquivalent = "s"
save.keyEquivalentModifierMask = .command
copy.keyEquivalent = "k"
copy.keyEquivalentModifierMask = [.command, .option]
shortcutStore = ShortcutStore(menu: menu, defaults: defaults)
check(shortcutStore.commands.first { $0.item === save }.map { !shortcutStore.isCustomized($0) } == true && save.keyEquivalent == "s",
      "an inactive saved key is not custom")
shortcutStore = relaunch()
shortcutStore.restoreAll()
pane.store = shortcutStore
pane.setFilter(.changed)
check(keyTable.numberOfRows == 0, "nothing is changed after Restore All")
// Restore All, which the user chose, is the default button on the trailing side and not red; Cancel has Escape
// (TeXShop 6.00).
func chosenActionAlert(_ alert: NSAlert, _ action: String) -> Bool {
    let buttons = alert.buttons
    return buttons.count == 2 && buttons[0].title == NSLocalizedString(action, comment: "") && !buttons[0].hasDestructiveAction
        && buttons[0].keyEquivalent == "\r" && buttons[1].title == NSLocalizedString("Cancel", comment: "") && buttons[1].keyEquivalent == "\u{1b}"
}
check(chosenActionAlert(pane.restoreAllAlert(), "Restore All"), "Restore All: \(pane.restoreAllAlert().buttons.map { ($0.title, $0.keyEquivalent, $0.hasDestructiveAction) })")
// Key search is not filtered; the button is off meanwhile.
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(!filterButton.isEnabled && pane.handleKeySearchEvent(key("o", .command, code: 31)) && keyTable.numberOfRows == 1, "key search is not filtered")
pane.stopKeySearch()
check(filterButton.isEnabled && pane.filter == .changed, "the filter is back after key search")
// Search Settings shows the command it found, whatever the filter.
pane.showCommand("File › Open")
check(pane.filter == .all && rowOf(open) >= 0 && filterButton.contentTintColor == nil, "Search Settings turns the filter off")
searchField.stringValue = ""
pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchField))
edit.removeItem(noDefault)

// The selected row stays selected when the list is made again, and a row in sight that moved stays in sight; key search
// keeps its selected match while the key is the same (TeXShop 6.00).
let manyHolder = NSMenuItem(title: "Many", action: nil, keyEquivalent: "")
manyHolder.submenu = NSMenu(title: "Many")
menu.insertItem(manyHolder, at: 0)
for index in 1...40 { manyHolder.submenu!.addItem(withTitle: "Item \(index)", action: NSSelectorFromString("doItem\(index):"), keyEquivalent: "") }
shortcutStore = relaunch()
pane.store = shortcutStore
putPaneInWindow()
check(shortcutStore.setKey("k", modifiers: [.command, .option], for: shortcutStore.commands.first { $0.item === save }!) == nil, "Save is changed")
pane.setFilter(.changed)
keyTable.selectRowIndexes(IndexSet(integer: rowOf(save)), byExtendingSelection: false)
// Off screen the list does not take its shorter height back by itself.
keyTable.scrollRowToVisible(0)
check(keyTable.selectedRow == 0 && keyTable.visibleRect.intersects(keyTable.rect(ofRow: 0)), "Save is the only row, in sight")
pane.setFilter(.all)
let movedRow = rowOf(save)
check(movedRow > 30 && keyTable.selectedRow == movedRow, "the selected row stays selected: \(keyTable.selectedRow) of \(movedRow)")
check(keyTable.visibleRect.intersects(keyTable.rect(ofRow: movedRow)), "the moved row is in sight: \(keyTable.visibleRect)")
// Scrolled out of sight, it stays out of sight.
keyTable.scrollRowToVisible(0)
check(keyTable.visibleRect.intersects(keyTable.rect(ofRow: 0)), "the list scrolls at once")
NotificationCenter.default.post(name: ShortcutStore.shownKeysChangedNotification, object: pane.store)
check(keyTable.selectedRow == movedRow && !keyTable.visibleRect.intersects(keyTable.rect(ofRow: movedRow)), "a row out of sight stays out of sight")
_ = shortcutStore.restore(shortcutStore.commands.first { $0.item === save }!)
menu.removeItem(manyHolder)
shortcutStore = relaunch()
pane.store = shortcutStore
putPaneInWindow()
let copyTwice = edit.addItem(withTitle: "Copy Twice", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
let commandC = key("c", .command, code: 8)
check(pane.handleKeySearchEvent(commandC) && keyTable.numberOfRows == 2 && keyTable.selectedRow == 0, "a key selects its first match")
keyTable.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
NotificationCenter.default.post(name: ShortcutStore.shownKeysChangedNotification, object: pane.store)
check(keyTable.selectedRow == 1, "the same key keeps the selected match: \(keyTable.selectedRow)")
check(pane.handleKeySearchEvent(key("c", .command, code: 8)) && keyTable.selectedRow == 0, "the key pressed again selects the first match")
pane.stopKeySearch()
edit.removeItem(copyTwice)

// A key a shortcut of macOS takes first: the command keeps it in the list with a warning that names the shortcut, and
// the line under the list says it, with the group of System Settings before the link (TeXShop 6.00).
SystemShortcuts.layoutProvider = {
    let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.US"] as CFDictionary
    let source = (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
    let data = source.flatMap { TISGetInputSourceProperty($0, kTISPropertyUnicodeKeyLayoutData).map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() } }
    return ("com.apple.keylayout.US", data, UInt32(LMGetKbdType()))
}
SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 31, modifiers: UInt32(cmdKey), name: "Test Shortcut", category: "Mission Control")] }
shortcutStore.refreshForSystemShortcuts()
pane.reloadCommands()
putPaneInWindow()
let systemReason = String(format: NSLocalizedString("This shortcut does not reach TeX2img because macOS uses it for “%@”.", comment: ""), "Test Shortcut")
check(systemReason.contains("TeX2img") && systemReason.contains("Test Shortcut"), "the warning is localized: \(systemReason)")
check(open.keyEquivalent == "" && rowOf(open) < 0, "the menu leaves out Command-O")
let openRow = (0..<keyTable.numberOfRows).first { (pane.tableView(keyTable, viewFor: keyTable.tableColumns[1], row: $0) as? NSTextField)?.toolTip == "File › Open" } ?? -1
let openCell = openRow < 0 ? nil : pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: openRow)
check(openCell?.identifier?.rawValue == "shortcut.inactive-command" && openCell.map { all(NSTextField.self, in: $0).map(\.stringValue) } == ["File › Open", systemReason]
      && (pane.tableView(keyTable, viewFor: keyTable.tableColumns[1], row: openRow) as? NSTextField)?.stringValue == "⌘O"
      && pane.tableView(keyTable, heightOfRow: openRow) > keyTable.rowHeight, "the command keeps its key, with the warning under it")
keyTable.selectRowIndexes(IndexSet(integer: openRow), byExtendingSelection: false)
let guideLineView = all(NSStackView.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.system-settings-guide-line" }
check(statusText() == systemReason && statusWarns() && systemSettingsShown() == [true, true, true]
      && systemSettingsField("-guide")?.stringValue == String(format: NSLocalizedString("Choose “%@” in the sidebar.", comment: ""), "Mission Control")
      && systemSettingsField("")?.superview === guideLineView, "the line under the list names the shortcut and the group: \(statusText())")
// Recording shows the key and offers to remove it.
pane.beginRecording(at: openRow)
let removeKey = all(NSButton.self, in: pane.view).first { $0.identifier?.rawValue == "shortcut.recorder-remove" }
check(pane.isRecording && removeKey?.isHidden == false, "the key macOS takes can be removed while recording")
_ = pane.handleKeySearchEvent(key("\u{1b}", code: 53))
check(!pane.isRecording && keyTable.selectedRow == openRow, "Escape keeps it")
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    render(pane.view, width: 560, appearance: appearance, to: output.appendingPathComponent("macos-shortcut-\(language)-\(appearance == .aqua ? "light" : "dark").png"))
    putPaneInWindow()
    keyTable.selectRowIndexes(IndexSet(integer: openRow), byExtendingSelection: false)
}
// Without a group, no guide: the link follows the warning.
SystemShortcuts.entriesProvider = { [SystemShortcuts.Entry(code: 31, modifiers: UInt32(cmdKey), name: nil, category: nil)] }
shortcutStore.refreshForSystemShortcuts()
pane.reloadCommands()
check(keyTable.selectedRow == openRow && statusText() == NSLocalizedString("This shortcut does not reach TeX2img because macOS uses it.", comment: "")
      && systemSettingsShown() == [true, true, false] && systemSettingsField("")?.superview?.identifier?.rawValue == "shortcut.status",
      "an unnamed shortcut of macOS: \(statusText()) \(systemSettingsShown())")
// Key search shows the warning under the match.
_ = all(NSSegmentedControl.self, in: pane.view).first.map { control in
    control.selectedSegment = 1
    _ = control.target?.perform(control.action, with: control)
}
check(pane.handleKeySearchEvent(key("o", .command, code: 31)) && keyTable.numberOfRows == 1
      && pane.tableView(keyTable, viewFor: keyTable.tableColumns[0], row: 0)?.identifier?.rawValue == "shortcut.inactive-command", "key search warns too")
pane.stopKeySearch()
// A command that can be changed and has no shortcut of macOS: the link goes back beside the words and hides.
SystemShortcuts.entriesProvider = { [] }
shortcutStore.refreshForSystemShortcuts()
pane.reloadCommands()
keyTable.selectRowIndexes(IndexSet(integer: rowOf(open)), byExtendingSelection: false)
check(open.keyEquivalent == "o" && systemSettingsShown() == [false, false, false] && !statusWarns() && statusText().contains("⌘O"), "the key comes back: \(statusText())")
keyTable.selectRowIndexes(IndexSet(integer: rowOf(minimizeAll)), byExtendingSelection: false)
check(systemSettingsShown() == [true, true, true] && systemSettingsField("")?.superview?.identifier?.rawValue == "shortcut.status"
      && systemSettingsField("-guide")?.stringValue.contains(language == "ja" ? "アプリのショートカット" : "App Shortcuts") == true,
      "a gray row has the link beside the words again")
SystemShortcuts.entriesProvider = nil
SystemShortcuts.layoutProvider = nil

// The themes of Light and Dark Mode in a folder of their own, with a Settings of its own that shows no window.
do {
    let fm = FileManager.default
    let bundled = ThemeStore.bundledDirectory!
    let folder = store.directory.deletingLastPathComponent().appendingPathComponent("selection-\(UUID().uuidString)", isDirectory: true)
    check(folder.path.contains("/settings-home/"), "the folder of the selection checks is in the test home")
    let own = ThemeStore(directory: folder.appendingPathComponent("Themes", isDirectory: true))
    own.installBundledThemes(from: bundled)
    func settings() -> ThemeSettingsController {
        let made = ThemeSettingsController(library: ThemeLibrary(store: own, bundledDirectory: bundled))
        made.presentMessage = { _ in }
        made.settingsShown = { false }
        return made
    }
    // A theme renamed elsewhere only in case stays chosen under the name it has now, as TeXShop takes it
    // (TSPreferences-Color's PrepareColorPane).
    let ink = try! own.add(own.read(title: "Dracula")!, title: "My Ink")
    var ui = settings()
    ui.select(light: ink, dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == "My Ink", "a theme of the user's own chosen")
    try! fm.moveItem(at: own.url(forTitle: "My Ink")!, to: own.url(forTitle: "MY INK")!)
    ui.prepareForDisplay(dark: false)
    check(ui.lightTitle == "MY INK", "a theme renamed elsewhere only in case stays chosen: \(ui.lightTitle)")
    ui = settings()
    ui.select(light: "my ink", dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == "MY INK", "a profile naming the theme in another case chooses it: \(ui.lightTitle)")
    // A theme of the user's own that cannot be seen at launch, while the record cannot be read: whose it is cannot be
    // told, and the name stays chosen (TeXShop's initializeColors); the default theme is drawn meanwhile. Once the file
    // and the record are back, the list chooses it again.
    let away = folder.appendingPathComponent("away.plist")
    try! fm.moveItem(at: own.url(forTitle: "MY INK")!, to: away)
    let savedRecord = try! Data(contentsOf: own.bundledRecordURL)
    try! Data("damaged record".utf8).write(to: own.bundledRecordURL)
    own.installBundledThemes(from: bundled)
    ui = settings()
    ui.select(light: "MY INK", dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == "MY INK", "a theme not seen while the record cannot be read stays chosen: \(ui.lightTitle)")
    let drawn = ui.library.color(.background, lightTitle: ui.lightTitle, darkTitle: ui.darkTitle, dark: false)
    check(drawn == ui.library.color(.background, lightTitle: ThemeStore.defaultLightTitle, darkTitle: nil, dark: false), "the default theme is drawn meanwhile")
    ui.reloadThemeMenus()
    check(ui.lightTitle == "MY INK", "the name stays chosen when the menus are read again")
    try! fm.moveItem(at: away, to: own.url(forTitle: "MY INK")!)
    try! savedRecord.write(to: own.bundledRecordURL)
    ui.reloadThemeMenus()
    check(ui.lightTitle == "MY INK" && ui.lightPopup.titleOfSelectedItem == "MY INK", "the theme is chosen in the menu once it is back: \(ui.lightTitle)")
    // One that is gone, with a record that can be read, gives way to TeX2img's default, as in TeXShop.
    try! fm.moveItem(at: own.url(forTitle: "MY INK")!, to: away)
    ui = settings()
    ui.select(light: "MY INK", dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == ThemeStore.defaultLightTitle, "a theme of the user's own that is gone gives way: \(ui.lightTitle)")
    try! fm.moveItem(at: away, to: own.url(forTitle: "MY INK")!)
    // A theme of TeX2img's chosen and missing at launch is put back before it is chosen, as TeXShop puts it back first.
    try! fm.removeItem(at: own.url(forTitle: "Blueprint")!)
    own.installBundledThemes(from: bundled)
    ui = settings()
    ui.select(light: "Blueprint", dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == "Blueprint" && own.contains(title: "Blueprint"), "a missing theme of TeX2img's chosen at launch is put back: \(ui.lightTitle)")
    // One that cannot be put back now (the folder cannot be written) stays chosen, and is drawn from TeX2img's copy, as
    // TeXShop reads its own copy.
    try! fm.removeItem(at: own.url(forTitle: "Blueprint")!)
    try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: own.directory.path)
    ui = settings()
    ui.select(light: "Blueprint", dark: ThemeStore.defaultDarkTitle)
    let blueprint = ThemePalette.color(.background, in: ThemeStore(directory: bundled).read(title: "Blueprint"), dark: false)
    check(ui.lightTitle == "Blueprint" && !own.contains(title: "Blueprint")
          && ui.library.color(.background, lightTitle: ui.lightTitle, darkTitle: ui.darkTitle, dark: false) == blueprint,
          "a theme of TeX2img's that cannot be put back is drawn from TeX2img's copy: \(ui.lightTitle)")
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: own.directory.path)
    own.installBundledThemes(from: bundled)
    _ = own.restoreMissingBundledTheme("Blueprint", from: bundled)
    // With Settings open, a theme held while the record could not be read gives way once the record is back and the
    // theme is still gone, in the menu and in the name saved, as with Settings closed.
    try! fm.moveItem(at: own.url(forTitle: "MY INK")!, to: away)
    let goodRecord = try! Data(contentsOf: own.bundledRecordURL)
    try! Data("damaged record".utf8).write(to: own.bundledRecordURL)
    for open in [true, false] {
        ui = settings()
        ui.settingsShown = { open }
        ui.select(light: "MY INK", dark: ThemeStore.defaultDarkTitle)
        check(ui.lightTitle == "MY INK", "held with Settings open \(open)")
        try! goodRecord.write(to: own.bundledRecordURL)
        ui.themesMayHaveChangedOutside()
        check(ui.lightTitle == ThemeStore.defaultLightTitle && ui.lightPopup.titleOfSelectedItem == ThemeStore.defaultLightTitle,
              "Settings open \(open): the name saved and the menu agree once the record is back: \(ui.lightTitle) / \(ui.lightPopup.titleOfSelectedItem ?? "-")")
        try! Data("damaged record".utf8).write(to: own.bundledRecordURL)
    }
    try! goodRecord.write(to: own.bundledRecordURL)
    try! fm.moveItem(at: away, to: own.url(forTitle: "MY INK")!)
    // While one theme is held, the other, renamed elsewhere only in case, is followed when the held one is looked for
    // again.
    let myDark = try! own.add(own.read(title: "DarkTheme")!, title: "My Dark")
    try! fm.removeItem(at: own.url(forTitle: "Blueprint")!)
    try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: own.directory.path)
    ui = settings()
    ui.settingsShown = { true }
    ui.select(light: "Blueprint", dark: myDark)
    check(ui.lightTitle == "Blueprint" && ui.darkTitle == "My Dark", "Blueprint held, My Dark chosen")
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: own.directory.path)
    try! fm.moveItem(at: own.url(forTitle: "My Dark")!, to: own.url(forTitle: "MY DARK")!)
    ui.themesMayHaveChangedOutside()
    check(ui.darkTitle == "MY DARK" && ui.darkPopup.titleOfSelectedItem == "MY DARK" && ui.lightTitle == "Blueprint",
          "the other theme renamed in case is followed while one is held: \(ui.lightTitle) / \(ui.darkTitle)")
    try! fm.removeItem(at: own.url(forTitle: "MY DARK")!)
    // A theme of TeX2img's renamed elsewhere in case and then gone is put back under TeX2img's name, as the record
    // compares names in any case.
    try! fm.moveItem(at: own.url(forTitle: "Blueprint")!, to: own.url(forTitle: "BLUEPRINT")!)
    check(!own.isUsersOwn("BLUEPRINT"), "BLUEPRINT is TeX2img's")
    try! fm.removeItem(at: own.url(forTitle: "BLUEPRINT")!)
    ui = settings()
    ui.select(light: "BLUEPRINT", dark: ThemeStore.defaultDarkTitle)
    check(ui.lightTitle == "Blueprint" && own.existingTitle(for: "Blueprint") == "Blueprint",
          "a theme of TeX2img's chosen in another case is put back under its name: \(ui.lightTitle) / \(own.existingTitle(for: "Blueprint") ?? "none")")
    // "Import from TeXShop" records the theme as "Import" does: a theme imported under the name of a theme of TeX2img's
    // that was removed is the user's, and with a record that cannot be read nothing is made.
    let texShop = ThemeStore(directory: ThemeStore.texShopDirectory)
    check(texShop.directory.path.contains("/settings-home/"), "the TeXShop theme folder is in the test home")
    var custom = own.read(title: "Dracula")!
    custom["SyntaxComment"] = [0.7, 0.1, 0.3, 1]
    try! texShop.write(custom, title: "Dracula")
    try! texShop.write(custom, title: "My Custom Theme")
    try! fm.removeItem(at: own.url(forTitle: "Dracula")!)
    ui = settings()
    func importFromTeXShop(_ title: String) -> Bool {
        let menu = NSMenu()
        menu.identifier = NSUserInterfaceItemIdentifier("settings.theme-list.texshop")
        ui.menuNeedsUpdate(menu)
        guard let item = menu.item(withTitle: title), let action = item.action else { return false }
        return NSApp.sendAction(action, to: item.target, from: item)
    }
    check(importFromTeXShop("Dracula"), "Dracula is offered from TeXShop")
    ui.chooseTheme("Dracula")
    check(ThemePalette.sameColors(own.read(title: "Dracula") ?? [:], custom) && own.isUsersOwn("Dracula") && !ui.isBundled("Dracula")
          && ui.removeButton.isEnabled, "a theme imported from TeXShop under a removed name is the user's: \(String(describing: own.bundledRecord))")
    try! Data("damaged record".utf8).write(to: own.bundledRecordURL)
    _ = importFromTeXShop("My Custom Theme")
    check(!own.contains(title: "My Custom Theme"), "nothing is imported from TeXShop while the record cannot be read")
    try! savedRecord.write(to: own.bundledRecordURL)
    try? fm.removeItem(at: texShop.url(forTitle: "Dracula")!)
    try? fm.removeItem(at: texShop.url(forTitle: "My Custom Theme")!)
    try? fm.removeItem(at: folder)
}

// Nothing is written to the standard user defaults: the settings code and the themes are given MemoryDefaults, and the
// window does not save its frame. test_settings_panel.py checks that the domain of this tool was never made.

print(report.joined(separator: "\n"))
print("Settings panel checks passed")
