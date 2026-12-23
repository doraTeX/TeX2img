import AppKit

/// Rows whose availability follows another setting.
enum SettingsDependentRow: Hashable {
    case pageBox, animationDelay, animationLoop, autoPaste, ungroup
}

extension ControllerG {
    /// Creates the controls of the settings window. ControllerG reads and writes profiles through them.
    func buildSettingsWindow() {
        func label(_ key: String) -> String { NSLocalizedString(key, comment: "") }
        let changed = #selector(preferencesChanged(_:))
        let refresh = #selector(refreshTextView(_:))

        func makeSwitch(_ action: Selector? = nil) -> NSSwitch {
            SettingsUI.makeSwitch(target: action == nil ? nil : self, action: action)
        }
        // The name is shown when the value is invalid at generation.
        func numberPair(_ name: String, min: Double, max: Double, fraction: Int = 0, increment: Double = 1) -> (NSTextField, NSStepper) {
            let field = SettingsUI.makeNumberField(minimum: min, maximum: max, fractionDigits: fraction)
            field.toolTip = name
            let stepper = SettingsUI.makeStepper(minimum: min, maximum: max, increment: increment)
            let integer = fraction == 0
            stepper.target = field
            stepper.action = integer ? #selector(NSControl.takeIntValueFrom(_:)) : #selector(NSControl.takeFloatValueFrom(_:))
            field.target = stepper
            field.action = integer ? #selector(NSControl.takeIntValueFrom(_:)) : #selector(NSControl.takeFloatValueFrom(_:))
            return (field, stepper)
        }

        // MARK: General
        autoRestoreCheckBox = makeSwitch()
        updateCheckSwitch = makeSwitch(#selector(automaticUpdateCheckChanged(_:)))
        updateCheckSwitch.state = settingsDefaults.bool(forKey: "SUEnableAutomaticChecks") ? .on : .off
        cuiToolStatusView = NSImageView()
        cuiToolStatusView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([cuiToolStatusView.widthAnchor.constraint(equalToConstant: 14), cuiToolStatusView.heightAnchor.constraint(equalToConstant: 14)])
        cuiToolStatusTextField = NSTextField(labelWithString: "")
        cuiToolStatusTextField.textColor = .secondaryLabelColor
        cuiToolStatusTextField.lineBreakMode = .byTruncatingMiddle
        cuiToolStatusTextField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)
        cuiToolInstallButton = SettingsUI.makeButton(label("Install..."), target: self, action: #selector(installCUITool(_:)))
        let general = SettingsUI.pane(header: header("General"), groups: [
            SettingsUI.group(label("Launch"), [SettingsUI.row(label("Restore the source of the last session"), autoRestoreCheckBox)]),
            SettingsUI.group(label("Software Update"), [SettingsUI.row(label("Automatically check for updates"), updateCheckSwitch)]),
            SettingsUI.group(label("Command Line Tool"), [
                SettingsUI.row("tex2img", SettingsUI.hstack([cuiToolStatusView, cuiToolStatusTextField, cuiToolInstallButton], spacing: 6)),
            ]),
            SettingsUI.group(label("Presets"), [
                SettingsUI.row(label("Saved presets"),
                               SettingsUI.makeButton(label("Presets…"), target: self, action: #selector(showProfilesWindow(_:)))),
            ]),
        ])

        // MARK: Image
        unitPopUp = SettingsUI.makePopUp([("px", 1), ("bp", 2)])
        var marginRows = [SettingsUI.row(label("Unit"), note: label("Vector images always use bp (big point)."), unitPopUp)]
        (topMarginTextField, topMarginStepper) = numberPair(label("Margins") + " (" + label("Top") + ")", min: 0, max: 1000)
        (bottomMarginTextField, bottomMarginStepper) = numberPair(label("Margins") + " (" + label("Bottom") + ")", min: 0, max: 1000)
        (leftMarginTextField, leftMarginStepper) = numberPair(label("Margins") + " (" + label("Left") + ")", min: 0, max: 1000)
        (rightMarginTextField, rightMarginStepper) = numberPair(label("Margins") + " (" + label("Right") + ")", min: 0, max: 1000)
        for (title, field, stepper) in [("Top", topMarginTextField!, topMarginStepper!), ("Bottom", bottomMarginTextField!, bottomMarginStepper!),
                                        ("Left", leftMarginTextField!, leftMarginStepper!), ("Right", rightMarginTextField!, rightMarginStepper!)] {
            marginRows.append(SettingsUI.row(label(title), SettingsUI.numberAccessory(field: field, stepper: stepper, unit: nil)))
        }
        marginRatioLock = MarginRatioLock(fields: [topMarginTextField, bottomMarginTextField, leftMarginTextField, rightMarginTextField],
                                          steppers: [topMarginStepper, bottomMarginStepper, leftMarginStepper, rightMarginStepper],
                                          maximum: 1000, title: label("Keep the ratio of the margins"))
        marginRows.append(SettingsUI.row(label("Keep the ratio of the margins"), marginRatioLock.button))
        keepPageSizeCheckBox = makeSwitch(changed)
        pageBoxPopUp = SettingsUI.makePopUp([("MediaBox", 0), ("CropBox", 1), ("BleedBox", 2), ("TrimBox", 3), ("ArtBox", 4)])
        let pageBoxRow = SettingsUI.row(label("Page box"), pageBoxPopUp, indent: 1)
        (resolutionTextField, resolutionStepper) = numberPair(label("Resolution level"), min: 1, max: 100, fraction: 3)
        (dpiTextField, dpiStepper) = numberPair(label("Resolution"), min: 1, max: 10000, fraction: 3)
        fillColorWell = SettingsUI.makeColorWell(target: self, action: #selector(colorSettingChanged(_:)))
        transparentCheckBox = makeSwitch()
        textPdfCheckBox = makeSwitch()
        deleteDisplaySizeCheckBox = makeSwitch()
        plainTextCheckBox = makeSwitch()
        mergeOutputsCheckBox = makeSwitch(changed)
        (delayTextField, delayStepper) = numberPair(label("Delay between frames"), min: 0, max: 9999, fraction: 3, increment: 0.1)
        (loopCountTextField, loopCountStepper) = numberPair(label("Loop count"), min: 0, max: 9999)
        let delayRow = SettingsUI.row(label("Delay between frames"), SettingsUI.numberAccessory(field: delayTextField, stepper: delayStepper, unit: label("sec")), indent: 1)
        let loopRow = SettingsUI.row(label("Loop count"), note: label("0 = forever"), SettingsUI.numberAccessory(field: loopCountTextField, stepper: loopCountStepper, unit: nil), indent: 1)
        // The level scales vector images too, margins included (bitmaps: their pixels): above the margins, not under the
        // bitmap images. Words for its other uses, and the old heading, still find it.
        let resolutionLevelRow = SettingsUI.row(label("Resolution level"), note: "1–100",
                                                SettingsUI.numberAccessory(field: resolutionTextField, stepper: resolutionStepper, unit: nil))
        resolutionLevelRow.searchKeywords = [label("Resolution level keywords"), label("Bitmap Images")].joined(separator: " ")
        let image = SettingsUI.pane(header: header("Image"), groups: [
            SettingsUI.group(label("Scale"), [resolutionLevelRow]),
            SettingsUI.group(label("Margins"), marginRows),
            SettingsUI.group(label("Page Size"), [SettingsUI.row(label("Keep the original page size"), keepPageSizeCheckBox), pageBoxRow]),
            SettingsUI.group(label("Bitmap Images"), [
                SettingsUI.row(label("Resolution"), SettingsUI.numberAccessory(field: dpiTextField, stepper: dpiStepper, unit: "dpi")),
            ]),
            SettingsUI.group(label("Background"), [
                SettingsUI.row(label("Background color"), fillColorWell),
                SettingsUI.row(label("Transparent background (if possible)"), transparentCheckBox),
            ]),
            SettingsUI.group(label("Format-specific Settings"), [
                SettingsUI.row(label("Keep text"), note: "PDF / SVG / SVGZ", textPdfCheckBox),
                SettingsUI.row(label("Remove width and height attributes"), note: "SVG / SVGZ", deleteDisplaySizeCheckBox),
                SettingsUI.row(label("Output as plain text"), note: "EPS", plainTextCheckBox),
                SettingsUI.row(label("Make a single file or an animation"), note: "PDF / TIFF / GIF / SVG / SVGZ", mergeOutputsCheckBox),
                delayRow, loopRow,
            ]),
        ])

        // MARK: Conversion
        latexPathTextField = pathField()
        dviDriverPathTextField = pathField()
        gsPathTextField = pathField()
        autoDetectionTargetPopUp = SettingsUI.makePopUp(["pdfLaTeX", "pLaTeX + dvipdfmx", "upLaTeX + dvipdfmx", "XeLaTeX (Japanese)", "LuaLaTeX (Japanese)",
                                                         "LaTeX + dvips + gs", "pLaTeX + dvips + gs", "upLaTeX + dvips + gs"].enumerated().map { ($1, $0 + 1) })
        let detectButton = SettingsUI.makeButton(label("Detect…"), target: self, action: #selector(searchPrograms(_:)))
        (numberOfCompilationTextField, numberOfCompilationStepper) = numberPair(label("Maximum number of compilations"), min: 1, max: 10)
        guessCompilationButton = makeSwitch()
        ignoreErrorCheckBox = makeSwitch()
        encodingPopUpButton = SettingsUI.makePopUp([(label("Not specified"), 0), ("UTF-8", 1), ("Shift_JIS", 2), ("JIS", 3), ("EUC-JP", 4)])
        utfExportCheckBox = makeSwitch()
        priorityPopUp = SettingsUI.makePopUp([(label("Quality (recommended)"), 1), (label("Speed"), 2)])
        workInInputFileDirectoryCheckBox = makeSwitch()
        let conversion = SettingsUI.pane(header: header("Conversion"), groups: [
            SettingsUI.group(label("Programs"), [
                SettingsUI.row("LaTeX", latexPathTextField, wide: true),
                SettingsUI.row(label("DVI driver"), dviDriverPathTextField, wide: true),
                SettingsUI.row("Ghostscript", gsPathTextField, wide: true),
                SettingsUI.row(label("Detect programs for"), SettingsUI.hstack([autoDetectionTargetPopUp, detectButton])),
            ]),
            SettingsUI.group(label("Compilation"), [
                SettingsUI.row(label("Maximum number of compilations"), SettingsUI.numberAccessory(field: numberOfCompilationTextField, stepper: numberOfCompilationStepper, unit: nil)),
                SettingsUI.row(label("Guess the number of compilations"), guessCompilationButton),
                SettingsUI.row(label("Force conversion by ignoring minor compilation errors"), note: label("Not recommended."), ignoreErrorCheckBox),
            ]),
            SettingsUI.group(label("Characters"), [
                SettingsUI.row(label("Kanji encoding"), encodingPopUpButton),
                SettingsUI.row(label("Substitute \\UTF / \\CID for characters outside JIS X 0208"), utfExportCheckBox),
            ]),
            SettingsUI.group(label("Processing"), [
                SettingsUI.row(label("Priority in conversion"), priorityPopUp),
                SettingsUI.row(label("Work in the folder of the input file"), note: label("When a source file is used as input."), workInInputFileDirectoryCheckBox),
            ]),
        ])

        // MARK: After Generation
        sendNotificationCheckBox = makeSwitch()
        showOutputWindowCheckBox = makeSwitch()
        previewCheckBox = makeSwitch()
        deleteTmpFileCheckBox = makeSwitch()
        embedSourceCheckBox = makeSwitch()
        toClipboardCheckBox = makeSwitch(changed)
        autoPasteCheckBox = makeSwitch(changed)
        autoPasteDestinationPopUpButton = SettingsUI.makePopUp(["Microsoft Word", "Microsoft PowerPoint", "Pages", "Numbers", "Keynote"].enumerated().map { ($1, $0 + 1) },
                                                               target: self, action: changed)
        automationStatusLamps = PrivacyPermission.automationApplications.map { _ in statusLamp() }
        // Until the first answer.
        automationStatusLamps.forEach { show(.unknown, lamp: $0.view, text: $0.text) }
        automationRequestButtons = PrivacyPermission.automationApplications.enumerated().map { index, application in
            let button = SettingsUI.makeButton(label("Request Permission…"), target: self, action: #selector(requestAutomationPermission(_:)))
            button.tag = index
            button.isHidden = true
            button.setAccessibilityLabel("\(application.name): \(button.title)")
            return button
        }
        (accessibilityStatusView, accessibilityStatusTextField) = statusLamp()
        accessibilityRequestButton = SettingsUI.makeButton(label("Request Permission…"), target: self, action: #selector(requestAccessibilityPermission(_:)))
        accessibilityRequestButton.isHidden = true
        accessibilityRequestButton.setAccessibilityLabel("\(label("Permission to send keystrokes")): \(accessibilityRequestButton.title)")
        embedInIllustratorCheckBox = makeSwitch(changed)
        ungroupCheckBox = makeSwitch()
        let autoPasteRow = SettingsUI.row(label("Paste automatically into"), note: label("PDF is recommended."),
                                          SettingsUI.hstack([autoPasteDestinationPopUpButton, autoPasteCheckBox]), indent: 1)
        let ungroupRow = SettingsUI.row(label("Ungroup after placing"), ungroupCheckBox, indent: 1)
        let afterGeneration = SettingsUI.pane(header: header("After Generation"), groups: [
            SettingsUI.group(label("Results"), [
                SettingsUI.row(label("Send a notification"), sendNotificationCheckBox),
                SettingsUI.row(label("Show the output window"), showOutputWindowCheckBox),
                SettingsUI.row(label("Preview generated files"), previewCheckBox),
            ]),
            SettingsUI.group(label("Generated Files"), [
                SettingsUI.row(label("Embed the source to restore it from generated files"), embedSourceCheckBox),
                SettingsUI.row(label("Delete temporary files"), deleteTmpFileCheckBox),
                SettingsUI.row(label("Temporary folder"), SettingsUI.makeButton(label("Open in Finder"), target: self, action: #selector(openTempDir(_:)))),
            ]),
            SettingsUI.group(label("Other Applications"), [
                SettingsUI.row(label("Copy generated files to the clipboard"), toClipboardCheckBox),
                autoPasteRow,
                SettingsUI.row(label("Place generated files in Illustrator"), note: label("EPS is recommended."), embedInIllustratorCheckBox),
                ungroupRow,
                SettingsUI.row(label("Permission to control other applications"), note: label("Pasting and placing need this permission."),
                               SettingsUI.makeButton(label("Open System Settings…"), target: self, action: #selector(openSystemPreferencePane(_:)))),
            ] + PrivacyPermission.automationApplications.enumerated().map { index, application in
                SettingsUI.row(application.name, SettingsUI.hstack([automationStatusLamps[index].view, automationStatusLamps[index].text,
                                                                    automationRequestButtons[index]], spacing: 6), indent: 1)
            } + [
                SettingsUI.row(label("Permission to send keystrokes"), note: label("Pasting needs this permission too."),
                               SettingsUI.hstack([accessibilityStatusView, accessibilityStatusTextField, accessibilityRequestButton,
                                                  SettingsUI.makeButton(label("Open System Settings…"), target: self, action: #selector(openAccessibilityPreferencePane(_:)))], spacing: 6)),
            ]),
        ])

        // MARK: Editor
        fontTextField = NSTextField(labelWithString: "")
        fontTextField.textColor = .secondaryLabelColor
        fontTextField.lineBreakMode = .byTruncatingTail
        fontTextField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)
        // A long font name is shortened at its end, and shown whole on hover, so that the row's title keeps its room
        // (TeXShop 6.01).
        fontTextField.allowsExpansionToolTips = true
        fontTextField.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        let fontButton = SettingsUI.makeButton(label("Select…"), target: self, action: #selector(showFontPanelOfSource(_:)))
        fontDefaultButton = SettingsUI.makeButton(label("Restore Default"), target: self, action: #selector(restoreDefaultSourceFont(_:)))
        wrapLineCheckBox = makeSwitch(refresh)
        tabWidthTextField = SettingsUI.makeNumberField(minimum: 1, maximum: 100)
        tabWidthTextField.toolTip = label("Tab width")
        tabWidthStepper = SettingsUI.makeStepper(minimum: 1, maximum: 100)
        tabWidthStepper.target = self
        tabWidthStepper.action = #selector(tabWidthStepperPressed(_:))
        tabIndentCheckBox = makeSwitch()
        commandCompletionKeyPopUp = SettingsUI.makePopUp([("Escape", ESCAPE_KEY), ("Tab", TAB_KEY), (label("Command completion key: None"), NO_COMPLETION_KEY)])
        makeatletterEnabledCheckBox = makeSwitch(refresh)
        highlightFullwidthCharactersCheckBox = makeSwitch(#selector(fullwidthHighlightChanged(_:)))
        checkBraceCheckBox = SettingsUI.makeCheckbox("{ }", target: self, action: refresh)
        checkParenCheckBox = SettingsUI.makeCheckbox("( )", target: self, action: refresh)
        checkSquareCheckBox = SettingsUI.makeCheckbox("[ ]", target: self, action: refresh)
        checkBracketCheckBox = SettingsUI.makeCheckbox("< >", target: self, action: refresh)
        flashInMovingCheckBox = makeSwitch(refresh)
        highlightContentCheckBox = makeSwitch(refresh)
        beepCheckBox = makeSwitch(refresh)
        flashBackgroundCheckBox = makeSwitch(refresh)
        func invisible(_ glyphs: [String]) -> NSPopUpButton {
            SettingsUI.makePopUp(glyphs.enumerated().map { ($1, $0 + 1) }, target: self, action: #selector(invisibleCharacterKindChanged(_:)))
        }
        spaceCharacterKindPopUp = invisible(["␣", "·", "°", "ː"])
        fullwidthSpaceCharacterKindPopUp = invisible(["□", "■", "•", "⊠"])
        returnCharacterKindPopUp = invisible(["↵", "↩", "⏎", "¶"])
        tabCharacterKindPopUp = invisible(["‣", "▹", "⇥", "¬"])
        // The four menus share the width of the widest one (TeXShop 5.60).
        let invisibleMenus = [spaceCharacterKindPopUp!, fullwidthSpaceCharacterKindPopUp!, returnCharacterKindPopUp!, tabCharacterKindPopUp!]
        let menuWidth = invisibleMenus.map { $0.fittingSize.width }.max() ?? 0
        for menu in invisibleMenus {
            menu.translatesAutoresizingMaskIntoConstraints = false
            menu.widthAnchor.constraint(equalToConstant: ceil(menuWidth)).isActive = true
        }
        showSpaceCharacterCheckBox = makeSwitch(refresh)
        showFullwidthSpaceCharacterCheckBox = makeSwitch(refresh)
        showNewLineCharacterCheckBox = makeSwitch(refresh)
        showTabCharacterCheckBox = makeSwitch(refresh)
        let fontRow = SettingsUI.row(label("Font"), SettingsUI.hstack([fontTextField, fontDefaultButton, fontButton]))
        // The row is found by its buttons too, as in TeXShop's search of Settings.
        fontRow.searchKeywords = [label("Select…"), label("Restore Default")].joined(separator: " ")
        let editor = SettingsUI.pane(header: header("Editor"), groups: [
            SettingsUI.group(label("Display"), [
                fontRow,
                SettingsUI.row(label("Wrap lines"), wrapLineCheckBox),
            ]),
            SettingsUI.group(label("Formatting"), [
                SettingsUI.row(label("Tab width"), SettingsUI.numberAccessory(field: tabWidthTextField, stepper: tabWidthStepper, unit: label("characters"))),
                SettingsUI.row(label("Indent with tabs"), tabIndentCheckBox),
            ]),
            SettingsUI.group(label("Syntax Highlighting"), [
                SettingsUI.row(label("Treat @ as part of command names"), note: label("As after \\makeatletter."), makeatletterEnabledCheckBox),
                SettingsUI.row(label("Highlight fullwidth letters and symbols"), highlightFullwidthCharactersCheckBox),
            ]),
            SettingsUI.group(label("Matching Brackets"), [
                SettingsUI.row(label("Brackets to match"), SettingsUI.hstack([checkBraceCheckBox, checkParenCheckBox, checkSquareCheckBox, checkBracketCheckBox], spacing: 14)),
                SettingsUI.row(label("Highlight while moving the cursor"), flashInMovingCheckBox),
                SettingsUI.row(label("Highlight enclosed contents"), highlightContentCheckBox),
                SettingsUI.row(label("Beep for unmatched brackets"), beepCheckBox),
                SettingsUI.row(label("Flash the background for unmatched brackets"), flashBackgroundCheckBox),
            ]),
            SettingsUI.group(label("Invisible Characters"), [
                SettingsUI.row(label("Space"), SettingsUI.hstack([spaceCharacterKindPopUp, showSpaceCharacterCheckBox])),
                SettingsUI.row(label("Fullwidth space"), SettingsUI.hstack([fullwidthSpaceCharacterKindPopUp, showFullwidthSpaceCharacterCheckBox])),
                SettingsUI.row(label("Line break"), SettingsUI.hstack([returnCharacterKindPopUp, showNewLineCharacterCheckBox])),
                SettingsUI.row(label("Tab"), SettingsUI.hstack([tabCharacterKindPopUp, showTabCharacterCheckBox])),
            ]),
        ])

        // MARK: Keyboard
        shortcutPane = ShortcutPaneController()
        shortcutPane.completionUsesTab = { [weak self] in self?.commandCompletionKeyPopUp.selectedTag() == 2 }
        let completionKeyRow = SettingsUI.row(label("Command completion key"), commandCompletionKeyPopUp)
        // Words for turning command completion off, as the choice None does, also find the row (TeXShop 6.00).
        completionKeyRow.searchKeywords = [label("Command completion key: None"), label("Command completion key keywords")].joined(separator: " ")
        let keyboard = SettingsUI.pane(header: header("Keyboard"), groups: [
            SettingsUI.group(label("Command Completion"), [completionKeyRow]),
            SettingsUI.group(label("Menu Shortcuts"), [SettingsUI.fillRow(shortcutPane.view, searchTitle: [
                label("Search by Function"), label("Search by Key"), label("Restore All…")].joined(separator: "\n"))]),
        ])

        // MARK: Appearance
        themeSettings = ThemeSettingsController(library: ThemeLibrary.shared)
        themeSettings.colorsChanged = { [weak self] in self?.themeColorsChanged() }
        themeSettings.colorsMayHaveChanged = { [weak self] in self?.themeColorsMayHaveChanged() }
        themeSettings.themeRenamed = { [weak self] old, new in self?.themeWasRenamed(from: old, to: new) }
        // The sample of a theme in the list is shown as the source shows text with it.
        themeSettings.sampleSettings = { [weak self] in self?.themeSampleSettings() }
        let appearance = SettingsUI.pane(header: header("Appearance"), groups: themeSettings.groups())

        settingsDependentRows = [.pageBox: pageBoxRow, .animationDelay: delayRow, .animationLoop: loopRow, .autoPaste: autoPasteRow, .ungroup: ungroupRow]
        let views: [String: NSView] = ["General": general, "Image": image, "Conversion": conversion, "After Generation": afterGeneration,
                                       "Editor": editor, "Appearance": appearance, "Keyboard": keyboard]
        settingsWindowController = SettingsWindowController(categories: Self.settingsCategoryDesign.map { design in
            SettingsCategory(identifier: design.identifier, title: label(design.identifier),
                             symbol: design.symbol, color: SettingsCategory.rgb(design.color), startsGroup: design.startsGroup,
                             view: views[design.identifier]!)
        }, minimumContentWidth: themeSettings.minimumPaneWidth, defaults: settingsDefaults, frameAutosaveName: settingsFrameAutosaveName)
        themeSettings.window = settingsWindowController.window
        shortcutPane.window = settingsWindowController.window
        settingsWindowController.keyEventHandler = { [weak self] event in
            guard let self, self.settingsWindowController.currentIdentifier == "Keyboard" else { return false }
            return self.shortcutPane.handleKeySearchEvent(event)
        }
        settingsWindowController.willDisplayCategory = { [weak self] identifier in
            self?.shortcutPane.endRecording()
            self?.shortcutPane.stopKeySearch()
            // Settings shows the shortcuts of macOS as they are when it opens.
            if identifier == "Keyboard" { self?.shortcutPane.store?.refreshForSystemShortcuts() }
        }
        settingsWindowController.firstResponderChanged = { [weak self] responder in
            guard let self, self.settingsWindowController.currentIdentifier == "Keyboard" else { return }
            self.shortcutPane.windowFirstResponderChanged(responder)
        }
        settingsWindowController.commandSearch = ("Keyboard", { [weak self] in self?.shortcutPane.commandPaths() ?? [] },
                                                  { [weak self] path in self?.shortcutPane.showCommand(path) })
        applyDefaultSettingValues()
    }

    /// The values that the settings window of TeX2img 2.x (MainMenu.xib) started with. A fresh installation uses
    /// them, and so does a saved profile for any setting it does not have.
    func applyDefaultSettingValues() {
        for control in [autoRestoreCheckBox, previewCheckBox, sendNotificationCheckBox, deleteTmpFileCheckBox, embedSourceCheckBox,
                        showOutputWindowCheckBox, transparentCheckBox, guessCompilationButton, flashInMovingCheckBox,
                        highlightContentCheckBox, beepCheckBox, flashBackgroundCheckBox, makeatletterEnabledCheckBox, highlightFullwidthCharactersCheckBox,
                        tabIndentCheckBox, wrapLineCheckBox, showSpaceCharacterCheckBox, showFullwidthSpaceCharacterCheckBox,
                        showNewLineCharacterCheckBox, showTabCharacterCheckBox] as [NSSwitch?] {
            control?.state = .on
        }
        for control in [checkBraceCheckBox, checkBracketCheckBox, checkParenCheckBox, checkSquareCheckBox] {
            control?.state = .on
        }
        for control in [toClipboardCheckBox, autoPasteCheckBox, embedInIllustratorCheckBox, ungroupCheckBox, plainTextCheckBox,
                        textPdfCheckBox, deleteDisplaySizeCheckBox, mergeOutputsCheckBox, keepPageSizeCheckBox, ignoreErrorCheckBox,
                        utfExportCheckBox, workInInputFileDirectoryCheckBox] as [NSSwitch?] {
            control?.state = .off
        }
        let numbers: [(NSTextField?, NSStepper?, Double)] = [
            (resolutionTextField, resolutionStepper, 5), (dpiTextField, dpiStepper, 72), (numberOfCompilationTextField, numberOfCompilationStepper, 3),
            (tabWidthTextField, tabWidthStepper, 4), (delayTextField, delayStepper, 1), (loopCountTextField, loopCountStepper, 0),
            (topMarginTextField, topMarginStepper, 0), (bottomMarginTextField, bottomMarginStepper, 0),
            (leftMarginTextField, leftMarginStepper, 0), (rightMarginTextField, rightMarginStepper, 0),
        ]
        for (field, stepper, value) in numbers {
            field?.doubleValue = value
            stepper?.doubleValue = value
        }
        let tags: [(NSPopUpButton?, Int)] = [
            (unitPopUp, Int(PX_UNIT_TAG)), (pageBoxPopUp, Int(CGPDFBox.cropBox.rawValue)), (priorityPopUp, Int(QUALITY_PRIORITY_TAG)),
            (autoDetectionTargetPopUp, 2), (encodingPopUpButton, 0), (autoPasteDestinationPopUpButton, 1), (commandCompletionKeyPopUp, 1),
            (spaceCharacterKindPopUp, 1), (fullwidthSpaceCharacterKindPopUp, 1), (returnCharacterKindPopUp, 1), (tabCharacterKindPopUp, 1),
        ]
        for (popup, tag) in tags {
            popup?.selectItem(withTag: tag)
        }
        marginRatioLock?.isLocked = false
        fillColorWell?.color = NSColor(calibratedRed: 1, green: 1, blue: 1, alpha: 1)
    }

    /// Applies the saved menu shortcuts once the main menu is in place.
    func startKeyboardShortcuts() {
        guard shortcutPane.store == nil, let menu = NSApp.mainMenu else { return }
        // Enter Full Screen takes Globe-F, the macOS key; Control-Command-F stays Next Mark's.
        ShortcutKeys.giveFullScreenGlobeKey(menu)
        // The menu leaves out a key that a shortcut of macOS takes first (TeXShop 6.00).
        SystemShortcuts.useSystemShortcuts()
        shortcutPane.store = ShortcutStore(menu: menu, defaults: settingsDefaults)
        // A key the menu leaves out only to keep an item one line with its Option alternate still does the command.
        // Settings records keys of its own.
        heldKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.settingsWindowController?.window?.isKeyWindow != true,
                  self.shortcutPane.store?.performHeldKey(event) == true else { return event }
            return nil
        }
    }

    /// Sidebar order, symbols and colors; the palette is TeXShop's.
    static let settingsCategoryDesign: [(identifier: String, symbol: String, color: Int, startsGroup: Bool)] = [
        ("General", "gearshape", 0x888780, false),
        ("Image", "photo", 0x378ADD, true),
        ("Conversion", "hammer", 0x534AB7, false),
        ("After Generation", "square.and.arrow.up", 0x1D9E75, false),
        ("Editor", "character.cursor.ibeam", 0xBA7517, true),
        ("Keyboard", "keyboard", 0x5F5E5A, false),
        ("Appearance", "paintpalette", 0x7F77DD, false),
    ]

    private func header(_ identifier: String) -> NSView {
        let design = Self.settingsCategoryDesign.first { $0.identifier == identifier }!
        return SettingsUI.header(title: NSLocalizedString(identifier, comment: ""),
                                 symbol: design.symbol, color: SettingsCategory.rgb(design.color))
    }

    private func pathField() -> NSTextField {
        let field = NSTextField(string: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.isScrollable = true
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        return field
    }

    /// Dims rows that have no effect with the current values.
    func updateSettingsDependencies() {
        settingsDependentRows[.pageBox]?.isEnabled = keepPageSizeCheckBox.state == .on
        settingsDependentRows[.animationDelay]?.isEnabled = mergeOutputsCheckBox.state == .on
        settingsDependentRows[.animationLoop]?.isEnabled = mergeOutputsCheckBox.state == .on
        settingsDependentRows[.ungroup]?.isEnabled = embedInIllustratorCheckBox.state == .on
        let autoPaste = settingsDependentRows[.autoPaste]
        autoPaste?.isEnabled = toClipboardCheckBox.state == .on
        if toClipboardCheckBox.state == .on {
            autoPasteDestinationPopUpButton.isEnabled = autoPasteCheckBox.state == .on
        }
        updatePermissionStatus()
    }

    // MARK: Permissions

    /// A lamp and its label, as the command-line tool has.
    private func statusLamp() -> (view: NSImageView, text: NSTextField) {
        let lamp = NSImageView()
        lamp.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([lamp.widthAnchor.constraint(equalToConstant: 14), lamp.heightAnchor.constraint(equalToConstant: 14)])
        let text = NSTextField(labelWithString: "")
        text.textColor = .secondaryLabelColor
        return (lamp, text)
    }

    private func show(_ status: PermissionStatus?, lamp: NSImageView, text: NSTextField) {
        lamp.isHidden = status == nil
        text.isHidden = status == nil
        switch status {
        case .allowed:
            lamp.image = NSImage(named: NSImage.statusAvailableName)
            text.stringValue = NSLocalizedString("Permission Allowed", comment: "")
        case .notAllowed:
            lamp.image = NSImage(named: NSImage.statusUnavailableName)
            text.stringValue = NSLocalizedString("Permission Not Allowed", comment: "")
        case .notRequested:
            lamp.image = NSImage(named: NSImage.statusPartiallyAvailableName)
            text.stringValue = NSLocalizedString("Permission Not Requested", comment: "")
        case .notRunning:
            lamp.image = NSImage(named: NSImage.statusNoneName)
            text.stringValue = NSLocalizedString("Permission Not Running", comment: "")
        case .unknown:
            lamp.image = NSImage(named: NSImage.statusNoneName)
            text.stringValue = NSLocalizedString("Permission Not Checked", comment: "")
        case nil:
            break
        }
    }

    /// Sending keystrokes is always known. Controlling each application is known only while it runs; with
    /// launchingSystemEvents, System Events, which has no window, is opened in the background to be asked while Settings
    /// is shown (the others are not opened).
    func updatePermissionStatus(launchingSystemEvents: Bool = false) {
        guard let accessibilityStatusView, let accessibilityStatusTextField,
              automationStatusLamps.count == PrivacyPermission.automationApplications.count else { return }
        let accessibility = accessibilityStatus
        show(accessibility, lamp: accessibilityStatusView, text: accessibilityStatusTextField)
        accessibilityRequestButton?.isHidden = accessibility == .allowed
        // Asked for here, on the main thread, so that Settings closed in the meantime opens nothing.
        if launchingSystemEvents && settingsWindowController?.window?.isVisible == true && Self.processes(bundleID: PrivacyPermission.systemEventsBundleID).isEmpty {
            openSystemEventsInBackground()
        }
        if automationStatusReader == nil {
            automationStatusReader = AutomationStatusReader(applications: PrivacyPermission.automationApplications.map(\.bundleIDs), processes: Self.processes(bundleID:),
                                                            ask: { Self.automationPermission(process: $0, asksUser: false) }) { [weak self] index, status in
                guard let self, self.automationStatusLamps.indices.contains(index) else { return }
                self.show(status, lamp: self.automationStatusLamps[index].view, text: self.automationStatusLamps[index].text)
                self.automationRequestButtons[index].isHidden = status != .notRequested
            }
        }
        automationStatusReader?.read()
    }

    private static func processes(bundleID: String) -> [Int32] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier)
    }

    /// Opens System Events without activating or showing it, and reads the lamps when it has opened.
    private func openSystemEventsInBackground() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: PrivacyPermission.systemEventsBundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updatePermissionStatus() }
        }
    }

    /// Has macOS ask the user to allow TeX2img to control the application of the row.
    @objc func requestAutomationPermission(_ sender: NSButton) {
        for process in automationStatusReader?.notRequestedProcesses(at: sender.tag) ?? [] where automationRequests.insert(process).inserted {
            // It answers when the user has. Asked first without the user, as the permission may have changed since it was read.
            Thread.detachNewThread { [weak self] in
                if Self.automationPermission(process: process, asksUser: false) == -1744 {
                    _ = Self.automationPermission(process: process, asksUser: true)
                }
                DispatchQueue.main.async {
                    self?.automationRequests.remove(process)
                    self?.updatePermissionStatus()
                }
            }
        }
        updatePermissionStatus()
    }

    /// Has macOS ask the user to allow TeX2img to send keystrokes. macOS 27.3 and later show nothing, and list TeX2img in
    /// the menu of + of the page of System Settings: a panel says so, with a button that opens the page.
    @objc func requestAccessibilityPermission(_ sender: Any) {
        if #available(macOS 27.3, *) {
            showPermissionError(.accessibility, appName: pasteDestinationName)
        } else {
            requestAccessibility(appName: nil)
        }
    }

    /// appName: the application to paste into.
    func requestAccessibility(appName: String?) {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *), let appName {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = Self.bundleIDs(of: appName)
        }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// The application that TeX2img pastes into with the current settings.
    private var pasteDestinationName: String? {
        guard let destination = autoPasteDestinationPopUpButton?.selectedTag(),
              PrivacyPermission.automationApplications.indices.contains(destination - 1) else { return nil }
        return PrivacyPermission.automationApplications[destination - 1].name
    }

    private static func bundleIDs(of appName: String) -> [String] {
        PrivacyPermission.bundleIDs(of: appName, isRunning: { !processes(bundleID: $0).isEmpty },
                                    isInstalled: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
    }

    /// Whether TeX2img may send keystrokes to the application that it pastes into: macOS 27.3 and later allow it for each.
    private var accessibilityStatus: PermissionStatus {
        if #available(macOS 27.3, *), let pasteDestinationName {
            return Self.bundleIDs(of: pasteDestinationName).allSatisfy {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: $0] as CFDictionary)
            } ? .allowed : .notAllowed
        }
        return AXIsProcessTrusted() ? .allowed : .notAllowed
    }

    /// Whether TeX2img may control the application; only with asksUser may macOS ask the user. The process is asked, not
    /// the bundle identifier: asked by that, Word never answers on macOS 27 even while it runs.
    private static func automationPermission(process: Int32, asksUser: Bool) -> Int32 {
        guard var target = PrivacyPermission.address(of: process) else { return -600 }
        defer { AEDisposeDesc(&target) }
        return AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), asksUser)
    }

    @objc func automaticUpdateCheckChanged(_ sender: NSSwitch) {
        settingsDefaults.set(sender.state == .on, forKey: "SUEnableAutomaticChecks")
    }
}

extension ControllerG {
    /// Earlier versions kept the editor colors in the profile. Customized colors become themes.
    func migrateLegacyColors(from profile: Profile) {
        let lightKeys: [(String, ThemeRole)] = [
            (ForegroundColorForLightModeKey, .text), (BackgroundColorForLightModeKey, .background), (CursorColorForLightModeKey, .cursor),
            (BraceColorForLightModeKey, .marker), (CommentColorForLightModeKey, .comment), (CommandColorForLightModeKey, .command),
            (InvisibleColorForLightModeKey, .invisible), (HighlightedBraceColorForLightModeKey, .highlightedBrace),
            (EnclosedContentBackgroundColorForLightModeKey, .enclosedContent), (FlashingBackgroundColorForLightModeKey, .flash),
            (ConsoleForegroundColorForLightModeKey, .consoleText), (ConsoleBackgroundColorForLightModeKey, .consoleBackground),
        ]
        let darkKeys: [(String, ThemeRole)] = [
            (ForegroundColorForDarkModeKey, .text), (BackgroundColorForDarkModeKey, .background), (CursorColorForDarkModeKey, .cursor),
            (BraceColorForDarkModeKey, .marker), (CommentColorForDarkModeKey, .comment), (CommandColorForDarkModeKey, .command),
            (InvisibleColorForDarkModeKey, .invisible), (HighlightedBraceColorForDarkModeKey, .highlightedBrace),
            (EnclosedContentBackgroundColorForDarkModeKey, .enclosedContent), (FlashingBackgroundColorForDarkModeKey, .flash),
            (ConsoleForegroundColorForDarkModeKey, .consoleText), (ConsoleBackgroundColorForDarkModeKey, .consoleBackground),
        ]
        let library = ThemeLibrary.shared
        func migrate(_ keys: [(String, ThemeRole)], base: String, title: String) -> String {
            guard var colors = library.store.read(title: base) else { return base }
            var changed = false
            for (key, role) in keys {
                // Untouched colors were saved as the device RGB form of the defaults.
                guard let color = profile.colorForKey(key)?.usingColorSpace(.deviceRGB),
                      let original = ThemePalette.defaultColor(role, dark: keys.first?.0 == ForegroundColorForDarkModeKey).usingColorSpace(.deviceRGB) else { continue }
                if abs(color.redComponent - original.redComponent) < 0.004, abs(color.greenComponent - original.greenComponent) < 0.004,
                   abs(color.blueComponent - original.blueComponent) < 0.004 { continue }
                ThemePalette.set(color.withAlphaComponent(1), for: role.key, in: &colors)
                if role == .marker { ThemePalette.set(color.withAlphaComponent(1), for: "SyntaxMarker", in: &colors) }
                changed = true
            }
            guard changed else { return base }
            if let existing = library.store.read(title: title), ThemePalette.sameColors(existing, colors) { return title }
            var unique = title, number = 2
            while library.store.contains(title: unique) {
                unique = "\(title) \(number)"
                number += 1
            }
            guard (try? library.store.write(colors, title: unique)) != nil else { return base }
            return unique
        }
        let light = migrate(lightKeys, base: ThemeStore.defaultLightTitle, title: NSLocalizedString("Previous Light Mode Colors", comment: ""))
        let dark = migrate(darkKeys, base: ThemeStore.defaultDarkTitle, title: NSLocalizedString("Previous Dark Mode Colors", comment: ""))
        themeSettings.reloadThemeMenus()
        themeSettings.select(light: light, dark: dark)
        themeColorsChanged()
    }
}
