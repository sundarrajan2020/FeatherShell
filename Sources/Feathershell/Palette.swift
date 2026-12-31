import AppKit

/// ⌘K: type part of a name, folder or command, then Return.
final class Palette: NSView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let field = NSTextField()
    private let box = NSView(), scroll = NSScrollView(), table = QuietTable()
    private let empty = label("No session matches that search.", color: Theme.dim)
    private let sessions: [Session]
    private(set) var matches: [Session]
    var onPick: ((Session) -> Void)?
    var onCancel: (() -> Void)?

    init(sessions: [Session]) {
        self.sessions = sessions
        matches = sessions
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        box.wantsLayer = true
        box.layer?.cornerRadius = 20
        addSubview(box)

        field.placeholderString = "Session name, folder or command"
        field.font = uiFont(16)
        field.textColor = Theme.text
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        box.addSubview(field)

        table.addTableColumn(NSTableColumn(identifier: .init("c")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.rowHeight = u(40)
        table.intercellSpacing = .zero
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        box.addSubview(scroll)
        box.addSubview(empty)
        filter()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        box.layer?.backgroundColor = Theme.panel.cgColor
    }
    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        let w = min(u(560), bounds.width - 32), rows = CGFloat(min(max(matches.count, 1), 8)) * u(40)
        let h = rows + u(62)
        box.frame = NSRect(x: (bounds.width - w) / 2, y: max(16, bounds.height - u(90) - h), width: w, height: h)
        field.frame = NSRect(x: u(20), y: h - u(40), width: w - u(40), height: u(24))
        scroll.frame = NSRect(x: u(8), y: u(8), width: w - u(16), height: rows)
        table.tableColumns[0].width = w - u(16)
        empty.frame = NSRect(x: u(20), y: u(18), width: w - u(40), height: u(20))
    }

    override func mouseDown(with event: NSEvent) {
        if !box.frame.contains(convert(event.locationInWindow, from: nil)) { onCancel?() }
    }

    func filter() {
        let words = field.stringValue.lowercased().split(separator: " ")
        matches = sessions.filter { s in
            let text = "\(s.name) \(shortPath(s.directory)) \(s.command)".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        table.reloadData()
        empty.isHidden = !matches.isEmpty
        if !matches.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
        needsLayout = true
    }

    func controlTextDidChange(_ obj: Notification) { filter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(moveUp(_:)): move(-1)
        case #selector(moveDown(_:)): move(1)
        case #selector(insertNewline(_:)): pick(table.selectedRow)
        case #selector(cancelOperation(_:)): onCancel?()
        default: return false
        }
        return true
    }

    private func move(_ step: Int) {
        guard !matches.isEmpty else { return }
        let row = (table.selectedRow + step + matches.count) % matches.count
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }
    private func pick(_ row: Int) { if matches.indices.contains(row) { onPick?(matches[row]) } }
    @objc private func clicked() { pick(table.clickedRow) }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { RoundedRow() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let name = label(matches[row].name, weight: .semibold)
        let path = label(shortPath(matches[row].directory), size: 12, color: Theme.dim)
        path.alignment = .right
        path.lineBreakMode = .byTruncatingHead
        let cell = NSTableCellView()
        let stack = NSStackView(views: [name, path])
        stack.distribution = .fillEqually
        stack.frame = NSRect(x: 12, y: 0, width: 100, height: 40)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = true
        stack.autoresizingMask = [.width, .height]
        stack.frame = cell.bounds
        cell.addSubview(stack)
        return cell
    }
}
