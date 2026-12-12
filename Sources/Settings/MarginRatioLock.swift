import AppKit

/// The lock of the ratio of the margins (Settings › Image › Margins), as Preview keeps the ratio of width and height.
/// While it is locked, a margin changed (typed or stepped) changes the others by the ratio of the margins when it was
/// locked (the reference). The reference is kept, so rounding does not add up: a margin changed and changed back gives
/// the others back.
final class MarginRatioLock: NSObject {
    /// The lock: closed while the ratio is kept.
    let button: NSButton
    /// The margins when the lock was closed or a profile was taken; the ratio kept.
    private(set) var reference: [Int]
    private let fields: [NSTextField]
    private let steppers: [NSStepper]
    private let maximum: Int
    private var observers: [NSObjectProtocol] = []
    /// A margin whose reference was 0 and that changes alone (the others had a ratio): the margins shown then are the
    /// reference, and this margin's follows it until another margin changes.
    private var marginChangedAlone: Int?
    /// The margins as last taken or set while locked: a change to the same number (a field emptied or out of range
    /// gives the number it holds, or the same number typed again) changes nothing.
    private var lastValues: [Int]

    /// fields and steppers are those of the margins, in the same order. Each field keeps its stepper as target (its
    /// action gives the stepper its number); the steppers come here and give their field the number.
    init(fields: [NSTextField], steppers: [NSStepper], maximum: Int, title: String) {
        precondition(fields.count == steppers.count)
        self.fields = fields
        self.steppers = steppers
        self.maximum = maximum
        reference = fields.map(\.integerValue)
        lastValues = reference
        let open = NSImage(systemSymbolName: "lock.open", accessibilityDescription: title)
        let closed = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: title)
        button = NSButton(title: "", image: open ?? NSImage(), target: nil, action: nil)
        super.init()
        button.setButtonType(.toggle)
        button.alternateImage = closed
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.state = .off
        button.target = self
        button.action = #selector(lockChanged(_:))
        for stepper in steppers {
            stepper.target = self
            stepper.action = #selector(stepperChanged(_:))
        }
        for (index, field) in fields.enumerated() {
            observers.append(NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: field,
                                                                    queue: nil) { [weak self] _ in
                self?.marginChanged(at: index)
            })
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// Whether the ratio is kept. Locking takes the margins shown as the reference.
    var isLocked: Bool {
        get { button.state == .on }
        set {
            button.state = newValue ? .on : .off
            if newValue { takeReference() }
        }
    }

    /// Takes the margins shown as the reference (a profile taken while locked).
    func takeReference() {
        reference = fields.map(\.integerValue)
        lastValues = reference
        marginChangedAlone = nil
    }

    @objc private func lockChanged(_ sender: NSButton) {
        if isLocked { takeReference() }
    }

    @objc private func stepperChanged(_ sender: NSStepper) {
        guard let index = steppers.firstIndex(where: { $0 === sender }) else { return }
        fields[index].takeIntValueFrom(sender)
        marginChanged(at: index)
    }

    /// A margin was changed in Settings: while locked, the others follow the reference.
    func marginChanged(at index: Int) {
        guard isLocked else { return }
        // The number the field shows (a NumberField gives it while typed, without rewriting the text).
        let value = min(max(fields[index].integerValue, 0), maximum)
        if value == lastValues[index] { return }
        lastValues[index] = value
        if marginChangedAlone == index {
            reference[index] = value
            return
        }
        let base = reference[index]
        let noRatioYet = reference.allSatisfy { $0 == 0 }
        marginChangedAlone = nil
        if base > 0 {
            for other in fields.indices where other != index {
                let scaled = (Double(reference[other]) * Double(value) / Double(base)).rounded(.toNearestOrAwayFromZero)
                set(Int(min(max(scaled, 0), Double(maximum))), at: other)
            }
        } else if noRatioYet {
            // No ratio yet (all 0): the margins change together.
            for other in fields.indices where other != index { set(value, at: other) }
        } else {
            // No number times 0 gives this margin: it changes alone, and the ratio becomes that of the margins shown
            // (with the old reference for the others, it would mix the margins of two ratios).
            takeReference()
            reference[index] = value
            marginChangedAlone = index
        }
    }

    private func set(_ value: Int, at index: Int) {
        lastValues[index] = value
        if fields[index].integerValue != value { fields[index].integerValue = value }
        steppers[index].integerValue = value
    }
}
