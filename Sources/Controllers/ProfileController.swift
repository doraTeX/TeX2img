import AppKit
import Foundation

private let movedRowsPasteboardType = NSPasteboard.PasteboardType("TeX2imgMovedRowsType")
private let profileNamesKey = "profileNames"
private let profilesKey = "profiles"

class ProfileController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var profiles = [Profile]()
    private var profileNames = [String]()
    /// Where the profiles are kept (the tests give in-memory defaults).
    var defaults: UserDefaults = .standard

    @IBOutlet private var profilesWindow: NSWindow!
    @IBOutlet private var profilesTableView: NSTableView!
    @IBOutlet private var saveAsTextField: NSTextField!
    @IBOutlet private var controllerG: ControllerG!

    func profileForName(_ profileName: String) -> Profile? {
        guard let targetIndex = profileNames.firstIndex(of: profileName),
              profiles.indices.contains(targetIndex) else { return nil }
        return profiles[targetIndex]
    }

    func loadProfilesFromPlist() {
        // Entry by entry: one malformed name or profile drops that pair, not all the profiles (as? [String] of the
        // whole array was nil for one wrong element, and the empty list was saved at quit).
        let names: [Any] = defaults.array(forKey: profileNamesKey) ?? profileNames
        let storedProfiles: [Any] = defaults.array(forKey: profilesKey) ?? profiles
        var validNames = [String]()
        var validProfiles = [Profile]()
        for (name, profile) in zip(names, storedProfiles) {
            guard let name = name as? String, let profile = profile as? Profile else { continue }
            validNames.append(name)
            validProfiles.append(profile)
        }
        profileNames = validNames
        profiles = validProfiles
    }

    func removeProfileForName(_ profileName: String) {
        guard let targetIndex = profileNames.firstIndex(of: profileName),
              profiles.indices.contains(targetIndex) else { return }
        profileNames.remove(at: targetIndex)
        profiles.remove(at: targetIndex)
    }

    func updateProfile(_ aProfile: Profile, forName profileName: String) {
        if let targetIndex = profileNames.firstIndex(of: profileName) {
            guard profiles.indices.contains(targetIndex) else { return }
            profileNames[targetIndex] = profileName
            profiles[targetIndex] = aProfile
        } else {
            profileNames.append(profileName)
            profiles.append(aProfile)
        }
    }

    /// The profiles that name a renamed theme for Light or Dark Mode name it by its new name, and are saved.
    func renameTheme(from old: String, to new: String) {
        guard let renamed = ThemeStore.profiles(profiles, renamingTheme: old, to: new) else { return }
        profiles = renamed
        controllerG.saveSettings()
    }

    /// Saves the presets, and after them the current settings (if given) under the name of the profile saved
    /// automatically, which the next launch restores; that profile stays out of the list of presets while TeX2img runs.
    func saveProfiles(withCurrentSettings current: Profile?, named autoSavedName: String) {
        var names = profileNames, saved = profiles
        while let index = names.firstIndex(of: autoSavedName) {
            names.remove(at: index)
            if saved.indices.contains(index) { saved.remove(at: index) }
        }
        if let current {
            names.append(autoSavedName)
            saved.append(current)
        }
        write([profileNamesKey: names, profilesKey: saved])
    }

    /// The names and the profiles are written together, in one change of the preferences: they are read as pairs, and
    /// TeX2img stopped between two writes would pair new names with old profiles.
    private func write(_ values: [String: Any]) {
        if defaults === UserDefaults.standard {
            CFPreferencesSetMultiple(values as CFDictionary, nil, kCFPreferencesCurrentApplication,
                                     kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        } else {
            values.forEach { defaults.set($1, forKey: $0) }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        profileNames.count
    }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row rowIndex: Int) -> Any? {
        guard profileNames.indices.contains(rowIndex) else { return nil }
        return profileNames[rowIndex]
    }

    @IBAction func addProfile(_ sender: Any) {
        let newProfileName = saveAsTextField.stringValue

        if newProfileName.isEmpty {
            NSSound.beep()
            UtilityG.runErrorPanel(message: NSLocalizedString("emptyProfileNameErrMsg", comment: ""))
            return
        }

        if profileNames.contains(newProfileName) {
            if UtilityG.runConfirmPanel(message: NSLocalizedString("profileOverwriteMsg", comment: "")) {
                updateProfile(controllerG.currentProfile(), forName: newProfileName)
                saveAsTextField.stringValue = ""
            } else {
                profilesWindow.makeFirstResponder(saveAsTextField)
                return
            }
        } else {
            updateProfile(controllerG.currentProfile(), forName: newProfileName)
            saveAsTextField.stringValue = ""
            profilesWindow.makeFirstResponder(saveAsTextField)
        }
        profilesTableView.reloadData()
        controllerG.saveSettings()
    }

    @IBAction func loadProfile(_ sender: Any) {
        let selectedIndex = profilesTableView.selectedRow
        guard profiles.indices.contains(selectedIndex) else { return }

        controllerG.adoptProfile(profiles[selectedIndex])
        profilesWindow.close()
    }

    @IBAction func removeProfile(_ sender: Any) {
        let selectedIndex = profilesTableView.selectedRow
        guard profileNames.indices.contains(selectedIndex),
              profiles.indices.contains(selectedIndex) else { return }

        profileNames.remove(at: selectedIndex)
        profiles.remove(at: selectedIndex)
        profilesTableView.reloadData()
        controllerG.saveSettings()
    }

    override func awakeFromNib() {
        profilesTableView.target = self
        profilesTableView.action = #selector(setSelectedProfileName(_:))
        profilesTableView.doubleAction = #selector(loadProfile(_:))

        profilesTableView.setDraggingSourceOperationMask(.move, forLocal: true)
        profilesTableView.registerForDraggedTypes([movedRowsPasteboardType])
    }

    @IBAction func setSelectedProfileName(_ sender: Any) {
        let selectedIndex = profilesTableView.selectedRow
        guard profileNames.indices.contains(selectedIndex) else { return }

        saveAsTextField.stringValue = profileNames[selectedIndex]
    }

    func showProfileWindow() {
        profilesWindow.makeKeyAndOrderFront(nil)
    }

    func tableView(_ tableView: NSTableView,
                   writeRowsWith rowIndexes: IndexSet,
                   to pboard: NSPasteboard) -> Bool {
        pboard.declareTypes([movedRowsPasteboardType], owner: self)
        if let rowIndexesArchive = try? NSKeyedArchiver.archivedData(withRootObject: rowIndexes,
                                                                     requiringSecureCoding: true) {
            pboard.setData(rowIndexesArchive, forType: movedRowsPasteboardType)
        }
        return true
    }

    func tableView(_ tableView: NSTableView,
                   validateDrop info: NSDraggingInfo,
                   proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(row, dropOperation: .above)

        if info.draggingSource as? NSTableView === profilesTableView {
            return .move
        }
        return []
    }

    private func moveObjects<T>(in array: inout [T],
                                fromIndexes: IndexSet,
                                toIndex insertIndex: Int) -> IndexSet {
        guard fromIndexes.allSatisfy(array.indices.contains),
              insertIndex >= 0,
              insertIndex <= array.count else { return [] }
        let adjustedInsertIndex = insertIndex - fromIndexes.count(in: 0..<insertIndex)
        let objectsToMove = fromIndexes.map { array[$0] }
        for index in fromIndexes.reversed() {
            array.remove(at: index)
        }
        for (offset, object) in objectsToMove.enumerated() {
            array.insert(object, at: adjustedInsertIndex + offset)
        }
        return IndexSet(integersIn: adjustedInsertIndex..<(adjustedInsertIndex + objectsToMove.count))
    }

    func tableView(_ tableView: NSTableView,
                   acceptDrop info: NSDraggingInfo,
                   row insertionRow: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        var row = insertionRow
        if row < 0 {
            row = 0
        }

        if info.draggingSource as? NSTableView === profilesTableView {
            let optionKeyPressed = NSApp.currentEvent?.modifierFlags.contains(.option) == true
            if !optionKeyPressed,
               let rowsData = info.draggingPasteboard.data(forType: movedRowsPasteboardType),
               let indexSet = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSIndexSet.self, from: rowsData) as IndexSet? {
                let newIndexes = moveObjects(in: &profileNames, fromIndexes: indexSet, toIndex: row)
                _ = moveObjects(in: &profiles, fromIndexes: indexSet, toIndex: row)
                tableView.selectRowIndexes(newIndexes, byExtendingSelection: false)
                tableView.reloadData()
                controllerG.saveSettings()
                return true
            }
        }

        return false
    }
}
