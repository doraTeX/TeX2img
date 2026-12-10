import Cocoa

class AutoSelectTextField: NSTextField {
    override func mouseDown(with theEvent: NSEvent) {
        super.mouseDown(with: theEvent)
        if let textEditor = currentEditor() {
            textEditor.selectAll(self)
        }
    }
}

/// A number field of the settings. A number set in it is rounded to the digits it shows (its formatter's), so that the
/// number it holds is always the one it shows; it keeps that number, so that the settings can be read for saving while
/// it is edited without asking it for its value: asking (even its cell) validates the edit and rewrites it under the
/// typing ("1." becoming "1").
final class NumberField: AutoSelectTextField {
    /// The number set in the field (by TeX2img, its stepper, a preset) or confirmed by the end of its editing.
    private(set) var heldNumber: NSNumber?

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
        set { hold(NSNumber(value: newValue)) }
    }
    override var intValue: Int32 {
        get { super.intValue }
        set { hold(NSNumber(value: newValue)) }
    }
    override var floatValue: Float {
        get { super.floatValue }
        set { hold(NSNumber(value: newValue)) }
    }
    override var doubleValue: Double {
        get { super.doubleValue }
        set { hold(NSNumber(value: newValue)) }
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        holdCurrentNumber()
    }

    /// The number while the field is edited (nil when it is not): the number its text shows as its formatter reads it,
    /// or the number held when the text shows no number ("", "-", out of range). The field and its editor are not
    /// touched.
    var numberWhileEdited: NSNumber? {
        guard let text = currentEditor()?.string else { return nil }
        return number(in: text) ?? heldNumber
    }

    /// The number in a text, as the formatter reads it (without one, as a decimal number).
    private func number(in text: String) -> NSNumber? {
        guard let formatter else { return Double(text.trimmingCharacters(in: .whitespaces)).map { NSNumber(value: $0) } }
        var value: AnyObject?
        guard formatter.getObjectValue(&value, for: text, errorDescription: nil) else { return nil }
        return value as? NSNumber
    }

    /// A number rounded to the digits the field shows (unchanged if the formatter does not read what it writes, as a
    /// number out of range).
    private func shown(_ number: NSNumber) -> NSNumber {
        guard let formatter, let text = formatter.string(for: number), let rounded = self.number(in: text) else { return number }
        return rounded
    }

    /// Sets a number in the field, rounded to the digits it shows, and holds it.
    private func hold(_ number: NSNumber) {
        let rounded = shown(number)
        super.objectValue = rounded
        heldNumber = rounded
    }

    /// Holds the field's number after it was set or confirmed (rounded to the digits it shows).
    private func holdCurrentNumber() {
        if let text = currentEditor()?.string {
            // Set while edited (a preset taken meanwhile): the editor shows the new number.
            if let number = number(in: text) { heldNumber = number }
            return
        }
        guard let value = super.objectValue as? NSNumber else {
            heldNumber = number(in: super.stringValue) ?? heldNumber
            return
        }
        let rounded = shown(value)
        if rounded != value { super.objectValue = rounded }
        heldNumber = rounded
    }
}
