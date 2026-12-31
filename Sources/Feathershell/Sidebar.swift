import AppKit

/// Button drawn as a flat row: a title, and a shortcut on the right.
final class FlatButton: NSButton {
    var fill: NSColor? { didSet { needsDisplay = true } }
    var spread = true
    private let shortcut: String

    init(_ title: String, _ shortcut: String, fill: NSColor? = nil, target: AnyObject, action: Selector) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        self.title = title
        self.fill = fill
        self.target = target
        self.action = action
        isBordered = false
        refusesFirstResponder = true
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func text(_ s: String, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: uiFont(13), .foregroundColor: color])
    }
    var naturalWidth: CGFloat { text(title + "  " + shortcut, Theme.text).size().width + u(20) }

    override func draw(_ dirtyRect: NSRect) {
        if let color = isHighlighted ? Theme.selected : fill {
            color.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
        let a = text(title, Theme.text), b = text(shortcut, Theme.dim)
        let y = (bounds.height - a.size().height) / 2
        a.draw(at: NSPoint(x: u(10), y: y))
        b.draw(at: NSPoint(x: bounds.width - b.size().width - u(10), y: y))
    }
}

/// Small square button showing a system icon.
final class IconButton: NSButton {
    private var symbolName = ""

    func rescale() {
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15 * Zoom.scale, weight: .medium))
    }

    init(symbol: String, label: String, tip: String, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        symbolName = symbol
        rescale()
        imagePosition = .imageOnly
        isBordered = false
        refusesFirstResponder = true
        contentTintColor = Theme.icon
        toolTip = tip
        self.target = target
        self.action = action
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            Theme.selected.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
        super.draw(dirtyRect)
    }
}

/// Clicking the list must not take the keyboard away from the terminal.
final class QuietTable: NSTableView {
    override var acceptsFirstResponder: Bool { false }
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return nil }
        menu?.items.forEach { $0.tag = row }
        return menu
    }
}

final class RoundedRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        Theme.selected.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: u(10), yRadius: u(10)).fill()
    }
    override var isSelected: Bool { didSet { tellCell() } }
    override func didAddSubview(_ subview: NSView) { super.didAddSubview(subview); tellCell() }
    private func tellCell() { for case let cell as SessionCell in subviews { cell.isActive = isSelected } }
    override var isEmphasized: Bool { get { false } set {} }
}

final class StatusDot: NSView {
    var status = Session.Status.idle { didSet { if status != oldValue { needsDisplay = true } } }
    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor, mark: String
        switch status {
        case .idle: (color, mark) = (Theme.idle, "")
        case .running: (color, mark) = (Theme.accent, "")
        case .done: (color, mark) = (Theme.green, "✓")
        case .failed: (color, mark) = (Theme.orange, "!")
        }
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        if status == .idle {
            color.setStroke(); circle.lineWidth = 1.5; circle.stroke()
        } else {
            color.setFill(); circle.fill()
        }
        let s = NSAttributedString(string: mark, attributes: [.font: uiFont(11, .bold),
                                                              .foregroundColor: Theme.background])
        s.draw(at: NSPoint(x: (bounds.width - s.size().width) / 2, y: (bounds.height - s.size().height) / 2))
    }
}

/// Rounded field background shown behind a name while it is edited.
final class EditBox: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        Theme.background.setFill()
        path.fill()
        Theme.accent.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

final class SessionCell: NSTableCellView, NSTextFieldDelegate {
    let name = label("", weight: .semibold)
    private let dot = StatusDot(), box = EditBox()
    /// Set only while the name is being edited. Text is nil when cancelled; the flag says whether a key ended it.
    private var onRename: ((String?, Bool) -> Void)?
    private let detail = label("", size: 11.5, color: Theme.dim), key = label("", size: 11.5, color: Theme.dim)

    override init(frame: NSRect) {
        super.init(frame: frame)
        box.isHidden = true
        [dot, box, name, detail, key].forEach(addSubview)
        key.alignment = .right
        name.delegate = self
        name.focusRingType = .none
        name.usesSingleLineMode = true
    }
    required init?(coder: NSCoder) { fatalError() }

    var isActive = false { didSet { if isActive != oldValue { colorName() } } }
    private var unseen = false
    private func colorName() {
        if onRename == nil { name.textColor = unseen ? Theme.attention : isActive ? Theme.selectedText : Theme.text }
    }

    func editName(_ done: @escaping (String?, Bool) -> Void) {
        guard onRename == nil else { return }
        onRename = done
        name.isEditable = true
        showEditing(true)
        name.textColor = Theme.text
        name.lineBreakMode = .byClipping
        name.cell?.isScrollable = true
        window?.makeFirstResponder(name)
        (name.currentEditor() as? NSTextView)?.drawsBackground = false   // EditBox is the background
        name.currentEditor()?.selectAll(nil)
    }

    private func showEditing(_ on: Bool) {
        box.isHidden = !on
        detail.isHidden = on
        key.isHidden = on
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func finishEditing(_ text: String?, byKey: Bool) {
        guard let done = onRename else { return }
        onRename = nil
        name.isEditable = false
        showEditing(false)
        name.cell?.isScrollable = false
        name.lineBreakMode = .byTruncatingTail
        done(text, byKey)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)), #selector(insertTab(_:)): finishEditing(textView.string, byKey: true)
        case #selector(cancelOperation(_:)): finishEditing(nil, byKey: true)
        default: return false
        }
        return true
    }
    func controlTextDidEndEditing(_ obj: Notification) { finishEditing(name.stringValue, byKey: false) }

    func update(_ s: Session, index: Int) {
        name.font = uiFont(13, .medium)
        detail.font = uiFont(11.5)
        key.font = uiFont(11.5)
        needsLayout = true
        detail.textColor = Theme.dim
        key.textColor = Theme.dim
        dot.needsDisplay = true
        dot.status = s.status
        if onRename == nil {   // a status change must not overwrite what is being typed
            name.stringValue = s.name
            unseen = s.unseen
            colorName()
        }
        detail.stringValue = s.detail
        key.stringValue = index < 9 ? "⌘\(index + 1)" : ""
        toolTip = shortPath(s.directory)
        let word = [.idle: "ready", .running: "running", .done: "finished", .failed: "failed"][s.status] ?? ""
        setAccessibilityLabel("\(s.name), \(word), \(s.detail)")
    }

    override func layout() {
        super.layout()
        let h = bounds.height, w = bounds.width
        dot.frame = NSRect(x: u(10), y: ((h - u(17)) / 2).rounded(), width: u(17), height: u(17))
        box.frame = NSRect(x: u(34), y: (h - u(32)) / 2, width: w - u(42), height: u(32))
        name.frame = box.isHidden ? NSRect(x: u(36), y: h / 2 - u(1), width: w - u(74), height: u(18))
                                  : NSRect(x: u(41), y: (h - u(17)) / 2, width: w - u(56), height: u(17))
        detail.frame = NSRect(x: u(36), y: h / 2 - u(18), width: w - u(74), height: u(16))
        key.frame = NSRect(x: w - u(38), y: h / 2 - u(8), width: u(30), height: u(16))
    }
}
