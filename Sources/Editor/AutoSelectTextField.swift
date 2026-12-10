import Cocoa

class AutoSelectTextField: NSTextField {
    override func mouseDown(with theEvent: NSEvent) {
        super.mouseDown(with: theEvent)
        if let textEditor = currentEditor() {
            textEditor.selectAll(self)
        }
    }
}

/// A number field of the settings. It keeps the number it holds, so that the settings can be read for saving while it
/// is edited without asking it for its value: asking (even its cell) validates the edit and rewrites it under the typing
/// ("1." becoming "1").
final class NumberField: AutoSelectTextField {
    /// The number set in the field (by TeX2img, its stepper, a preset) or confirmed by the end of its editing.
    private(set) var heldNumber: NSNumber?
    /// Whether the text has been changed since the editing began (typing, pasting, dropping, undoing).
    private var textChangedInEditing = false

    override var objectValue: Any? {
        get { super.objectValue }
        set { super.objectValue = newValue; holdCurrentNumber() }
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

    override func textDidBeginEditing(_ notification: Notification) {
        // Sent at the first change of the text.
        textChangedInEditing = true
        super.textDidBeginEditing(notification)
    }

    override func textDidEndEditing(_ notification: Notification) {
        let changed = textChangedInEditing
        textChangedInEditing = false
        super.textDidEndEditing(notification)
        // An editing without a change confirms the text as shown, which may round the number held (1.23456 shown as
        // 1.235): the field keeps the number it held.
        if !changed, let heldNumber {
            super.objectValue = heldNumber
        } else {
            holdCurrentNumber()
        }
    }

    /// The number while the field is edited (nil when it is not): the number held while the text is unchanged (the text
    /// may round it), else the number the text shows as its formatter reads it, or the number held when the text shows
    /// no number ("", "-", out of range). The field and its editor are not touched.
    var numberWhileEdited: NSNumber? {
        guard let text = currentEditor()?.string else { return nil }
        if !textChangedInEditing, let heldNumber { return heldNumber }
        guard let formatter else {
            return Double(text.trimmingCharacters(in: .whitespaces)).map { NSNumber(value: $0) } ?? heldNumber
        }
        var value: AnyObject?
        guard formatter.getObjectValue(&value, for: text, errorDescription: nil), let number = value as? NSNumber else {
            return heldNumber
        }
        return number
    }

    /// Holds the field's number, when no editing is under way (reading it then changes nothing).
    private func holdCurrentNumber() {
        guard currentEditor() == nil else {
            // Set while edited (a preset taken meanwhile): the editor shows the new number, as the formatter writes it.
            if let text = currentEditor()?.string, let formatter {
                var value: AnyObject?
                if formatter.getObjectValue(&value, for: text, errorDescription: nil), let number = value as? NSNumber {
                    heldNumber = number
                }
            }
            return
        }
        heldNumber = super.objectValue as? NSNumber ?? NSNumber(value: super.doubleValue)
    }
}
