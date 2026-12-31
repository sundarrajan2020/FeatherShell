import AppKit

/// One visible terminal.
final class PaneView: NSView {
    var session: Session?

    var terminalFrame: NSRect {
        NSRect(x: 12, y: 8, width: max(80, bounds.width - 16), height: max(40, bounds.height - 18))
    }

    func show(_ s: Session, font: NSFont) {
        if session !== s { clear() }
        session = s
        let v = s.start(frame: terminalFrame, font: font)
        if v.superview !== self { addSubview(v); v.needsDisplay = true }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// Hidden terminals keep running but give up their drawn image, several MB each.
    func clear() {
        if let v = session?.view, v.superview === self {
            v.removeFromSuperview()
            v.layer?.contents = nil
        }
        session = nil
    }

    override func layout() {
        super.layout()
        if let v = session?.view, v.superview === self, v.frame != terminalFrame { v.frame = terminalFrame }
    }
}

final class Toast: NSView {
    private let title: NSTextField, sub: NSTextField
    let session: Session
    var onClick: (() -> Void)?

    init(_ text: String, session: Session) {
        self.session = session
        title = label(text, weight: .semibold, color: Theme.toastText)
        sub = label("Click to open that session", size: 12, color: Theme.toastDim)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 16
        let s = NSShadow()
        s.shadowColor = .black.withAlphaComponent(0.3)
        s.shadowBlurRadius = 12
        s.shadowOffset = NSSize(width: 0, height: -3)
        shadow = s
        addSubview(title)
        addSubview(sub)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(text + ". Open session")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = Theme.toast.cgColor
        layer?.borderColor = Theme.line.cgColor
        layer?.borderWidth = 1
    }
    var message: String { title.stringValue }
    var size: NSSize { NSSize(width: min(u(340), max(u(200), title.intrinsicContentSize.width + u(32))), height: u(54)) }
    override func layout() {
        super.layout()
        title.frame = NSRect(x: u(14), y: u(28), width: bounds.width - u(28), height: u(18))
        sub.frame = NSRect(x: u(14), y: u(10), width: bounds.width - u(28), height: u(16))
    }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
}

/// Rounded surface floating above the window, like Finder's sidebar and toolbar buttons.
final class Panel: NSView {
    private final class Cover: NSView {
        var radius: CGFloat = 0, seeThrough = false
        override func draw(_ dirtyRect: NSRect) {
            let r = min(radius, bounds.height / 2)
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
            (seeThrough ? Theme.sidebar : Theme.panel).setFill()
            path.fill()
            Theme.edge.setStroke()
            path.stroke()
        }
    }
    private let cover = Cover()
    private let material: NSVisualEffectView?
    var radius: CGFloat = 18 { didSet { if radius != oldValue { needsLayout = true } } }

    init(seeThrough: Bool) {
        material = seeThrough ? NSVisualEffectView() : nil
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        layer?.shadowRadius = 10
        if let material {
            material.material = .sidebar
            material.blendingMode = .behindWindow
            material.state = .followsWindowActiveState
            addSubview(material)
        }
        cover.seeThrough = seeThrough
        addSubview(cover)
    }
    required init?(coder: NSCoder) { fatalError() }

    func restyle() {
        material?.isHidden = Theme.style != .finder
        layer?.shadowOpacity = Theme.colors.isDark ? 0.35 : 0.12
        cover.needsDisplay = true
    }

    override func layout() {
        super.layout()
        let r = min(radius, bounds.height / 2)
        cover.radius = r
        cover.frame = bounds
        cover.needsDisplay = true
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: r, cornerHeight: r, transform: nil)
        if let material {
            material.frame = bounds
            let mask = NSImage(size: NSSize(width: 2 * r + 1, height: 2 * r + 1), flipped: false) { rect in
                NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
                return true
            }
            mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
            mask.resizingMode = .stretch
            material.maskImage = mask
        }
    }
}

/// Invisible strip on the sidebar's edge: drag to resize, double-click for the normal width.
final class SidebarHandle: NSView {
    /// Pointer position in the window; nil means reset.
    var onDrag: ((CGFloat?) -> Void)?
    var onEnd: (() -> Void)?
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { onDrag?(nil); onEnd?() } }
    override func mouseDragged(with event: NSEvent) { onDrag?(event.locationInWindow.x) }
    override func mouseUp(with event: NSEvent) { onEnd?() }
}

final class RootView: NSView {
    let table = QuietTable(), scroll = NSScrollView()
    let left = PaneView(), right = PaneView()
    let new: IconButton, toggle: IconButton
    let handle = SidebarHandle()
    private let sidebar = Panel(seeThrough: true)
    /// Behind the buttons on the right, and behind the two icons when the sidebar is hidden.
    private let capsule = Panel(seeThrough: false), iconCapsule = Panel(seeThrough: false)
    let find: FlatButton, last: FlatButton, split: FlatButton, theme: FlatButton
    var sidebarVisible = true { didSet { needsLayout = true } }
    static let normalWidth: CGFloat = 230
    /// Chosen sidebar width at normal zoom.
    var sidebarBase = RootView.normalWidth { didSet { needsLayout = true } }
    var isSplit = false { didSet { needsLayout = true } }
    var palette: Palette? { didSet { oldValue?.removeFromSuperview(); if let palette { addSubview(palette) }; needsLayout = true } }
    var toast: Toast? { didSet { oldValue?.removeFromSuperview(); if let toast { addSubview(toast) }; needsLayout = true } }

    /// Room for the window buttons and the two icons.
    private var minSidebar: CGFloat { max(u(160), 88 + u(68) + 20) }
    /// The terminal always keeps at least half the window.
    var sidebarWidth: CGFloat { max(minSidebar, min(u(sidebarBase), (bounds.width / 2).rounded())) }

    /// Follows the pointer; dragging well past the smallest width hides the sidebar.
    func dragSidebar(to x: CGFloat?) {
        guard let x else { sidebarBase = Self.normalWidth; return }
        sidebarVisible = x > minSidebar * 0.6
        if sidebarVisible { sidebarBase = min(max(x, minSidebar), bounds.width / 2) / Zoom.scale }
    }
    private var bar: CGFloat { max(u(52), 52) }

    init(target: AppController) {
        toggle = IconButton(symbol: "sidebar.left", label: "Show or hide sidebar", tip: "Show or hide sidebar (⌘B)", target: target, action: #selector(AppController.toggleSidebar))
        find = FlatButton("Find a session", "⌘K", fill: Theme.control, target: target, action: #selector(AppController.findSession))
        new = IconButton(symbol: "plus", label: "New session", tip: "New session (⌘T)", target: target, action: #selector(AppController.newSession))
        last = FlatButton("Last session", "⌃Tab", target: target, action: #selector(AppController.lastSession))
        split = FlatButton("Split view", "⌘D", target: target, action: #selector(AppController.toggleSplit))
        theme = FlatButton("Light theme", "⇧⌘L", target: target, action: #selector(AppController.toggleTheme))
        super.init(frame: .zero)
        table.addTableColumn(NSTableColumn(identifier: .init("c")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.rowHeight = 48
        table.intercellSpacing = NSSize(width: 0, height: 1)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        [left, right, sidebar, capsule, iconCapsule, scroll, find, new, toggle, last, split, theme, handle].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    func restyle() {
        [sidebar, capsule, iconCapsule].forEach { $0.restyle() }
        new.rescale()
        toggle.rescale()
        toggle.contentTintColor = Theme.icon
        toggle.needsDisplay = true
        table.rowHeight = u(48)
        new.contentTintColor = Theme.icon
        [new, find, last, split, theme, left, right].forEach { $0.needsDisplay = true }
        find.fill = Theme.control
        toast = nil
        needsLayout = true
        needsDisplay = true
    }

    private var contentX: CGFloat { sidebarVisible ? sidebarWidth : 0 }

    override func draw(_ dirtyRect: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        Theme.line.setFill()
        if isSplit { NSRect(x: left.frame.maxX, y: 0, width: 1, height: bounds.height - bar).fill() }
    }

    override func layout() {
        super.layout()
        let W = bounds.width, H = bounds.height, S = sidebarWidth
        let gap: CGFloat = 8
        sidebar.isHidden = !sidebarVisible
        sidebar.frame = NSRect(x: gap, y: gap, width: S - 2 * gap, height: H - 2 * gap)
        [scroll, find].forEach { $0.isHidden = !sidebarVisible }
        let pad = gap + u(10), ch = u(36), mid = H - bar / 2, by = (mid - ch / 2).rounded(), iw = u(34)
        find.frame = NSRect(x: pad, y: H - bar - u(38), width: S - 2 * pad, height: u(32))
        // In the sidebar's top corner, or beside the window buttons when it is hidden.
        toggle.frame = NSRect(x: sidebarVisible ? S - gap - u(6) - 2 * iw : 96, y: by, width: iw, height: ch)
        new.frame = NSRect(x: toggle.frame.maxX, y: by, width: iw, height: ch)
        iconCapsule.isHidden = sidebarVisible
        iconCapsule.frame = toggle.frame.union(new.frame).insetBy(dx: -u(4), dy: 0)
        scroll.frame = NSRect(x: pad, y: pad, width: S - 2 * pad, height: max(0, H - bar - u(46) - pad))
        table.tableColumns[0].width = S - 2 * pad

        split.title = isSplit ? "Close split" : "Split view"
        theme.title = Theme.colors.isDark ? "Light theme" : "Dark theme"
        // Placed from the right; whatever does not fit is hidden (the menu and shortcuts still work).
        var edge = W - 12 - u(4), first = edge
        let limit = sidebarVisible ? S : iconCapsule.frame.maxX
        for b in [split, last, theme] {
            edge -= b.naturalWidth
            b.isHidden = edge < limit + 16
            b.frame = NSRect(x: edge, y: by + u(4), width: b.naturalWidth, height: ch - u(8))
            if !b.isHidden { first = edge }
        }
        capsule.radius = ch / 2
        iconCapsule.radius = ch / 2
        capsule.isHidden = split.isHidden
        capsule.frame = NSRect(x: first - u(4), y: by, width: W - 12 - first + u(4), height: ch)
        // Hidden, the strip stays at the window edge so the sidebar can be dragged back out.
        handle.frame = NSRect(x: sidebarVisible ? S - 12 : 0, y: 0, width: sidebarVisible ? 10 : 5, height: H - bar)
        window?.invalidateCursorRects(for: handle)

        let x = contentX, w = W - x, h = H - bar
        right.isHidden = !isSplit
        let half = (w / 2).rounded(.down)
        left.frame = NSRect(x: x, y: 0, width: isSplit ? half : w, height: h)
        if isSplit { right.frame = NSRect(x: x + half + 1, y: 0, width: w - half - 1, height: h) }
        palette?.frame = bounds
        if let toast { toast.frame = NSRect(origin: NSPoint(x: W - toast.size.width - 20, y: 20), size: toast.size) }
        needsDisplay = true
    }
}
