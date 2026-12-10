import Cocoa

class AutoSelectTextField: NSTextField {
    override func mouseDown(with theEvent: NSEvent) {
        super.mouseDown(with: theEvent)
        if let textEditor = currentEditor() {
            textEditor.selectAll(self)
        }
    }
}

/// A number field of the settings. It keeps the number it holds, which may have more digits than it shows (1.23456 shown
/// as 1.235), so that the settings can be read for saving while it is edited without asking it for its value: asking
/// (even its cell) validates the edit and rewrites it under the typing ("1." becoming "1"). Text showing the number held
/// (not typed in, undone, or put in by a preset) stands for the number held, not for the rounded number it shows.
final class NumberField: AutoSelectTextField {
    /// The number set in the field (by TeX2img, its stepper, a preset) or confirmed by the end of its editing.
    private(set) var heldNumber: NSNumber?

    override var objectValue: Any? {
        get { super.objectValue }
        set {
            super.objectValue = newValue
            if let number = newValue as? NSNumber { heldNumber = number } else { holdCurrentNumber() }
        }
    }
    override var stringValue: String {
        get { super.stringValue }
        set { super.stringValue = newValue; holdCurrentNumber() }
    }
    override var integerValue: Int {
        get { super.integerValue }
        set { super.integerValue = newValue; heldNumber = NSNumber(value: newValue) }
    }
    override var intValue: Int32 {
        get { super.intValue }
        set { super.intValue = newValue; heldNumber = NSNumber(value: newValue) }
    }
    override var floatValue: Float {
        get { super.floatValue }
        set { super.floatValue = newValue; heldNumber = NSNumber(value: newValue) }
    }
    override var doubleValue: Double {
        get { super.doubleValue }
        set { super.doubleValue = newValue; heldNumber = NSNumber(value: newValue) }
    }

    override func textDidEndEditing(_ notification: Notification) {
        let text = currentEditor()?.string
        super.textDidEndEditing(notification)
        if let text, let heldNumber, showsHeldNumber(text) {
            // The editing confirms the text shown, rounding the number held: the field keeps the number, and gives it
            // to its stepper again (the action sent meanwhile gave the rounded one).
            super.objectValue = heldNumber
            if let action { sendAction(action, to: target) }
        } else {
            holdCurrentNumber()
        }
    }

    /// The number while the field is edited (nil when it is not): the number held while the text shows it, else the
    /// number the text shows as its formatter reads it, or the number held when the text shows no number ("", "-", out
    /// of range). The field and its editor are not touched.
    var numberWhileEdited: NSNumber? {
        guard let text = currentEditor()?.string else { return nil }
        if showsHeldNumber(text) { return heldNumber }
        return number(in: text) ?? heldNumber
    }

    /// Whether a text is the one the field shows for the number held.
    private func showsHeldNumber(_ text: String) -> Bool {
        guard let heldNumber else { return false }
        guard let formatter else { return number(in: text) == heldNumber }
        return formatter.string(for: heldNumber) == text
    }

    /// The number in a text, as the formatter reads it (without one, as a decimal number).
    private func number(in text: String) -> NSNumber? {
        guard let formatter else { return Double(text.trimmingCharacters(in: .whitespaces)).map { NSNumber(value: $0) } }
        var value: AnyObject?
        guard formatter.getObjectValue(&value, for: text, errorDescription: nil) else { return nil }
        return value as? NSNumber
    }

    /// Holds the field's number after it was set or confirmed.
    private func holdCurrentNumber() {
        if let text = currentEditor()?.string {
            // Set while edited (a preset taken meanwhile): the editor shows the new number.
            if let number = number(in: text) { heldNumber = number }
            return
        }
        heldNumber = super.objectValue as? NSNumber ?? number(in: super.stringValue) ?? heldNumber
    }
}
