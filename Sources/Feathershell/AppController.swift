import AppKit

struct SavedState: Codable {
    struct Item: Codable { var name: String?; var directory: String }
    var sessions: [Item]
    var active: Int
    var style: String?
    var mode: String?
    var zoom: Double?
    var sidebarWidth: Double?
    var sidebarHidden: Bool?
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation {
    private(set) var sessions: [Session] = []
    /// Most recently used first.
    private var recent: [Session] = []
    private(set) var focusRight = false
    private(set) var window: NSWindow!
    private(set) var root: RootView!
    private var fontSize: CGFloat { (CGFloat(min(max(warp?.fontSize ?? 13, 8), 32)) * Zoom.scale * 2).rounded() / 2 }
    var font: NSFont { Fonts.terminal(name: warp?.fontName, size: fontSize) }
    private(set) var style = ThemeStyle.finder
    private(set) var mode = ThemeMode.system
    private var accentWatch: Any?
    private(set) var warp: WarpSettings?
    private var themeWatch: NSKeyValueObservation?
    private var focusWatch: NSKeyValueObservation?
    private var keyWatch: Any?
    private var saveTimer: Timer?, toastTimer: Timer?
    /// Commands shorter than this finish silently.
    var alertAfter: TimeInterval = 10

    private var stateFile: URL { ShellIntegration.supportDir.appendingPathComponent("sessions.json") }
    private var focusedPane: PaneView { root.isSplit && focusRight ? root.right : root.left }
    var active: Session? { focusedPane.session }
    func isVisible(_ s: Session) -> Bool { root.left.session === s || (root.isSplit && root.right.session === s) }

    // MARK: Launch and quit

    func applicationDidFinishLaunching(_ note: Notification) {
        ShellIntegration.install()
        Fonts.registerBundled()
        warp = WarpSettings.load()
        loadLook()
        NSApp.mainMenu = makeMenu()
        root = RootView(target: self)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Feathershell"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.tabbingMode = .disallowed
        // An empty toolbar gives the taller title bar and rounder corners Finder has.
        let toolbar = NSToolbar(identifier: "main")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 360)
        window.contentView = root
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("main")

        let table = root.table
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.doubleAction = #selector(rowDoubleClicked)
        let menu = NSMenu()
        for (title, action) in [("Rename", #selector(renameRow)), ("Close session", #selector(closeRow))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        table.menu = menu

        // A click inside a split pane makes it the active one.
        focusWatch = window.observe(\.firstResponder) { [weak self] window, _ in
            MainActor.assumeIsolated {
                guard let self, let v = window.firstResponder as? TermView, self.root.isSplit else { return }
                let isRight = self.root.right.session?.view === v
                if isRight != self.focusRight { self.focusRight = isRight; self.activeChanged() }
            }
        }
        // AppKit can claim ⌃Tab for itself before the menu sees it.
        keyWatch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let mods = event.modifierFlags.intersection([.control, .command, .option, .shift])
            guard event.keyCode == 48, mods == .control, let self, self.root.palette == nil,
                  self.window.attachedSheet == nil, self.window.isKeyWindow else { return event }
            self.lastSession()
            return nil
        }

        restore()
        themeWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.applyLook() }
        }
        // The accent colour can change in System Settings.
        accentWatch = NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyLook() }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        #if SELFTEST
        SelfTest(self).run()
        #endif
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let busy = sessions.filter { $0.status == .running && !$0.ended }
        if !busy.isEmpty {
            let names = busy.prefix(5).map(\.name).joined(separator: ", ")
            guard confirm("Quit Feathershell?", "Still running in: \(names). Quitting stops them.", button: "Quit") else { return .terminateCancel }
        }
        save()
        sessions.forEach { $0.close() }
        return .terminateNow
    }

    func applicationDidBecomeActive(_ note: Notification) {
        markSeen()
        reloadWarpSettings()
    }

    private func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: button)
        a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }

    // MARK: Saved sessions (names and folders only)

    private func readState() -> SavedState? {
        (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(SavedState.self, from: $0) }
    }

    private func loadLook() {
        let saved = readState()
        style = saved?.style.flatMap(ThemeStyle.init(rawValue:)) ?? .finder
        mode = saved?.mode.flatMap(ThemeMode.init(rawValue:)) ?? .system
        Zoom.scale = min(max(CGFloat(saved?.zoom ?? 1), 0.7), 2)
        Theme.style = style
        Theme.colors = mode.colors(style, warp, systemDark: NSApp.effectiveAppearance.isDark)
    }

    private func restore() {
        applyLook()
        let saved = readState()
        if let w = saved?.sidebarWidth, w > 0 { root.sidebarBase = CGFloat(w) }
        root.sidebarVisible = !(saved?.sidebarHidden ?? false)
        root.handle.onDrag = { [weak self] in self?.root.dragSidebar(to: $0) }
        root.handle.onEnd = { [weak self] in self?.saveSoon() }
        for item in saved?.sessions ?? [] { add(directory: item.directory, name: item.name) }
        if sessions.isEmpty { add(directory: NSHomeDirectory()) }
        recent = sessions
        select(sessions[min(max(saved?.active ?? 0, 0), sessions.count - 1)])
    }

    func save() {
        saveTimer?.invalidate()
        saveTimer = nil
        let state = SavedState(sessions: sessions.map { .init(name: $0.customName, directory: $0.directory) },
                               active: sessions.firstIndex { $0 === active } ?? 0, style: style.rawValue, mode: mode.rawValue, zoom: Double(Zoom.scale),
                               sidebarWidth: Double(root.sidebarBase), sidebarHidden: !root.sidebarVisible)
        do { try JSONEncoder().encode(state).write(to: stateFile, options: .atomic) }
        catch { NSLog("Feathershell could not save sessions: \(error.localizedDescription)") }
    }

    private func saveSoon() {
        guard saveTimer == nil else { return }
        saveTimer = .scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    // MARK: Sessions

    @discardableResult
    private func add(directory: String, name: String? = nil) -> Session {
        let s = Session(directory: directory, name: name)
        s.onChange = { [weak self] s in self?.changed(s) }
        s.onFinish = { [weak self] s, ok, time in
            guard let self, time >= self.alertAfter else { return }
            self.alert(s, "\(s.name) \(ok ? "finished in" : "failed after") \(durationText(time))")
        }
        s.onBell = { [weak self] s in
            guard let self else { return }
            if self.isVisible(s) && NSApp.isActive { NSSound.beep() } else { self.alert(s, "\(s.name) needs your attention") }
        }
        s.onExit = { [weak self] s in self?.remove(s) }
        s.onDrop = { [weak self] s in
            NSApp.activate(ignoringOtherApps: true)
            self?.select(s)
        }
        sessions.append(s)
        root.table.reloadData()
        return s
    }

    func select(_ s: Session) {
        closePalette(refocus: false)
        if root.isSplit, root.left.session === s { focusRight = false }
        else if root.isSplit, root.right.session === s { focusRight = true }
        else { focusedPane.show(s, font: font) }
        s.unseen = false
        if root.toast?.session === s { root.toast = nil }
        activeChanged()
        if let v = s.view { window.makeFirstResponder(v) }
    }

    private func activeChanged() {
        guard let s = active else { return }
        recent.removeAll { $0 === s }
        recent.insert(s, at: 0)
        if let i = sessions.firstIndex(where: { $0 === s }) {
            root.table.selectRowIndexes([i], byExtendingSelection: false)
            root.table.scrollRowToVisible(i)
        }
        markSeen()
        refreshPanes()
        saveSoon()
    }

    private func refreshPanes() {
        window.title = active?.name ?? "Feathershell"
    }

    private func changed(_ s: Session) {
        if let i = sessions.firstIndex(where: { $0 === s }) { refreshRow(i) }
        if isVisible(s) { refreshPanes() }
        saveSoon()
    }

    private func refreshRow(_ i: Int) {
        (root.table.view(atColumn: 0, row: i, makeIfNecessary: false) as? SessionCell)?.update(sessions[i], index: i)
    }

    private func remove(_ s: Session) {
        guard let i = sessions.firstIndex(where: { $0 === s }) else { return }
        s.close()
        sessions.remove(at: i)
        recent.removeAll { $0 === s }
        if root.toast?.session === s { root.toast = nil }
        if sessions.isEmpty {
            // Closing the last session quits; the next launch starts fresh.
            NSApp.terminate(nil)
            return
        }
        root.table.reloadData()
        if isVisible(s) {
            if root.isSplit {
                let keep = root.left.session === s ? root.right.session! : root.left.session!
                endSplit(keeping: keep)
            } else {
                select(recent.first ?? sessions[min(i, sessions.count - 1)])
            }
        } else {
            activeChanged()
        }
        updateBadge()
        saveSoon()
    }

    func requestClose(_ s: Session) {
        if s.status == .running && !s.ended {
            guard confirm("Close \(s.name)?", "“\(s.command)” is still running and will be stopped.", button: "Close") else { return }
        }
        remove(s)
    }

    private func endSplit(keeping s: Session) {
        root.right.clear()
        root.isSplit = false
        focusRight = false
        root.layoutSubtreeIfNeeded()
        root.left.show(s, font: font)
        select(s)
    }

    // MARK: Alerts

    private func alert(_ s: Session, _ text: String) {
        if isVisible(s) && NSApp.isActive { return }
        s.unseen = true
        if let i = sessions.firstIndex(where: { $0 === s }) { refreshRow(i) }
        updateBadge()
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        if isVisible(s) { return }
        let toast = Toast(text, session: s)
        toast.onClick = { [weak self] in self?.select(s) }
        root.toast = toast
        toastTimer?.invalidate()
        toastTimer = .scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.root.toast = nil }
        }
    }

    private func markSeen() {
        guard root != nil, NSApp.isActive else { return }
        for (i, s) in sessions.enumerated() where s.unseen && isVisible(s) { s.unseen = false; refreshRow(i) }
        if let t = root.toast, isVisible(t.session) { root.toast = nil }
        updateBadge()
    }

    private func updateBadge() {
        let n = sessions.filter(\.unseen).count
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }

    // MARK: Commands

    @objc func newSession() { select(add(directory: active?.directory ?? NSHomeDirectory())) }
    @objc func closeSession() { active.map(requestClose) }
    @objc func lastSession() { if recent.count > 1 { select(recent[1]) } }
    @objc func nextSession() { step(1) }
    @objc func previousSession() { step(-1) }
    private func step(_ d: Int) {
        guard let i = sessions.firstIndex(where: { $0 === active }) else { return }
        select(sessions[(i + d + sessions.count) % sessions.count])
    }
    @objc func jump(_ item: NSMenuItem) { if sessions.indices.contains(item.tag) { select(sessions[item.tag]) } }

    @objc func toggleSplit() {
        guard let current = active else { return }
        if root.isSplit { endSplit(keeping: current); return }
        let other = recent.first { $0 !== current } ?? add(directory: current.directory)
        root.isSplit = true
        root.layoutSubtreeIfNeeded()
        root.right.show(other, font: font)
        if recent.firstIndex(where: { $0 === other }) == nil { recent.append(other) }
        select(current)
    }

    @objc func findSession() {
        if root.palette != nil { closePalette(refocus: true); return }
        // Last used first after the current one, so ⌘K Return flips back.
        let p = Palette(sessions: Array(recent.dropFirst()) + recent.prefix(1))
        p.onPick = { [weak self] in self?.select($0) }
        p.onCancel = { [weak self] in self?.closePalette(refocus: true) }
        root.palette = p
        root.layoutSubtreeIfNeeded()
        window.makeFirstResponder(p.field)
    }

    private func closePalette(refocus: Bool) {
        guard root.palette != nil else { return }
        root.palette = nil
        if refocus, let v = active?.view { window.makeFirstResponder(v) }
    }

    @objc func renameSession() { if let s = active { rename(s) } }
    /// Edits the name in place in the sidebar.
    private func rename(_ s: Session) {
        guard let i = sessions.firstIndex(where: { $0 === s }) else { return }
        closePalette(refocus: false)
        root.sidebarVisible = true
        root.layoutSubtreeIfNeeded()
        root.table.scrollRowToVisible(i)
        guard let cell = root.table.view(atColumn: 0, row: i, makeIfNecessary: true) as? SessionCell else { return }
        cell.editName { [weak self, weak s] text, byKey in
            guard let self, let s else { return }
            if let name = text?.trimmingCharacters(in: .whitespacesAndNewlines), name != s.name {
                s.customName = name.isEmpty ? nil : name   // empty goes back to the folder name
            }
            self.changed(s)
            if byKey, let v = self.active?.view { self.window.makeFirstResponder(v) }
        }
    }

    @objc func moveUp() { move(-1) }
    @objc func moveDown() { move(1) }
    private func move(_ d: Int) {
        guard let i = sessions.firstIndex(where: { $0 === active }), sessions.indices.contains(i + d) else { return }
        sessions.swapAt(i, i + d)
        root.table.reloadData()
        activeChanged()
    }

    @objc func clearSession() { active?.clear() }
    @objc func toggleSidebar() { root.sidebarVisible.toggle(); saveSoon() }
    @objc func zoomIn() { setZoom(Zoom.next(1)) }
    @objc func zoomOut() { setZoom(Zoom.next(-1)) }
    @objc func actualSize() { setZoom(1) }
    private func setZoom(_ scale: CGFloat) {
        guard scale != Zoom.scale else { return }
        Zoom.scale = scale
        applyLook()
        applyFont()
        root.layoutSubtreeIfNeeded()
        saveSoon()
    }
    private func applyFont() {
        let f = font
        for s in sessions where s.view != nil && s.view?.font != f { s.view?.font = f }
    }

    // MARK: Theme

    @objc func toggleTheme() { setMode(Theme.colors.isDark ? .light : .dark) }
    @objc func chooseStyle(_ item: NSMenuItem) { setStyle(ThemeStyle.allCases[item.tag]) }
    @objc func chooseMode(_ item: NSMenuItem) { setMode(ThemeMode.allCases[item.tag]) }
    func setStyle(_ s: ThemeStyle) {
        style = s
        applyLook()
        saveSoon()
    }
    func setMode(_ m: ThemeMode) {
        mode = m
        applyLook()
        saveSoon()
    }

    /// Recolours everything from the chosen theme.
    private func applyLook() {
        Theme.style = style
        Theme.colors = mode.colors(style, warp, systemDark: NSApp.effectiveAppearance.isDark)
        window.appearance = NSAppearance(named: Theme.colors.isDark ? .darkAqua : .aqua)
        window.backgroundColor = Theme.background
        closePalette(refocus: true)
        root.restyle()
        sessions.forEach { $0.applyTheme() }
        for i in sessions.indices { refreshRow(i) }
        root.table.enumerateAvailableRowViews { row, _ in row.needsDisplay = true }
    }

    /// Picks up theme and font changes made in Warp.
    func reloadWarpSettings() {
        guard root != nil, let new = WarpSettings.load(), new != warp else { return }
        warp = new
        applyLook()
        applyFont()
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseStyle(_:)) { item.state = ThemeStyle.allCases[item.tag] == style ? .on : .off }
        if item.action == #selector(chooseStyle(_:)), ThemeStyle.allCases[item.tag] == .warp { return warp != nil }
        if item.action == #selector(chooseMode(_:)) { item.state = ThemeMode.allCases[item.tag] == mode ? .on : .off }
        return true
    }

    // MARK: Sidebar

    @objc private func rowClicked() {
        let r = root.table.clickedRow
        if sessions.indices.contains(r) { select(sessions[r]) } else { activeChanged() }
    }
    @objc private func rowDoubleClicked() {
        let r = root.table.clickedRow
        if sessions.indices.contains(r) { rename(sessions[r]) }
    }
    @objc private func renameRow(_ item: NSMenuItem) { if sessions.indices.contains(item.tag) { rename(sessions[item.tag]) } }
    @objc private func closeRow(_ item: NSMenuItem) { if sessions.indices.contains(item.tag) { requestClose(sessions[item.tag]) } }

    func numberOfRows(in tableView: NSTableView) -> Int { sessions.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { RoundedRow() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = t.makeView(withIdentifier: id, owner: nil) as? SessionCell ?? SessionCell(frame: .zero)
        cell.identifier = id
        cell.update(sessions[row], index: row)
        return cell
    }

    // MARK: Menu

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ build: (NSMenu) -> Void) {
            let item = NSMenuItem(), m = NSMenu(title: title)
            build(m)
            item.submenu = m
            bar.addItem(item)
        }
        func add(_ m: NSMenu, _ title: String, _ action: Selector, _ key: String,
                 _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0, mine: Bool = true) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            if mine { i.target = self }
            m.addItem(i)
        }
        menu("Feathershell") { m in
            add(m, "About Feathershell", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", mine: false)
            m.addItem(.separator())
            add(m, "Hide Feathershell", #selector(NSApplication.hide(_:)), "h", mine: false)
            add(m, "Quit Feathershell", #selector(NSApplication.terminate(_:)), "q", mine: false)
        }
        menu("Session") { m in
            add(m, "New Session", #selector(newSession), "t")
            add(m, "Find Session…", #selector(findSession), "k")
            add(m, "Rename Session", #selector(renameSession), "r", [.command, .shift])
            add(m, "Clear", #selector(clearSession), "k", [.command, .shift])
            m.addItem(.separator())
            add(m, "Last Session", #selector(lastSession), "\t", .control)
            add(m, "Next Session", #selector(nextSession), "]", [.command, .shift])
            add(m, "Previous Session", #selector(previousSession), "[", [.command, .shift])
            add(m, "Move Up", #selector(moveUp), "\u{F700}", [.command, .shift])
            add(m, "Move Down", #selector(moveDown), "\u{F701}", [.command, .shift])
            m.addItem(.separator())
            add(m, "Close Session", #selector(closeSession), "w")
            for n in 1...9 {
                add(m, "Session \(n)", #selector(jump(_:)), "\(n)", tag: n - 1)
                m.items.last?.isHidden = true
                m.items.last?.allowsKeyEquivalentWhenHidden = true
            }
        }
        menu("Edit") { m in
            add(m, "Cut", #selector(NSText.cut(_:)), "x", mine: false)
            add(m, "Copy", #selector(NSText.copy(_:)), "c", mine: false)
            add(m, "Paste", #selector(NSText.paste(_:)), "v", mine: false)
            add(m, "Select All", #selector(NSText.selectAll(_:)), "a", mine: false)
            m.addItem(.separator())
            let find = #selector(NSTextView.performFindPanelAction(_:))
            add(m, "Find in Output…", find, "f", tag: Int(NSFindPanelAction.showFindPanel.rawValue), mine: false)
            add(m, "Find Next", find, "g", tag: Int(NSFindPanelAction.next.rawValue), mine: false)
            add(m, "Find Previous", find, "g", [.command, .shift], tag: Int(NSFindPanelAction.previous.rawValue), mine: false)
        }
        menu("View") { m in
            add(m, "Split View", #selector(toggleSplit), "d")
            add(m, "Show or Hide Sidebar", #selector(toggleSidebar), "b")
            m.addItem(.separator())
            add(m, "Zoom In", #selector(zoomIn), "+")
            // ⌘+ without holding Shift.
            add(m, "Zoom In", #selector(zoomIn), "=")
            m.items.last?.isHidden = true
            m.items.last?.allowsKeyEquivalentWhenHidden = true
            add(m, "Zoom Out", #selector(zoomOut), "-")
            add(m, "Actual Size", #selector(actualSize), "0")
        }
        if let view = bar.items.last?.submenu {
            view.addItem(.separator())
            for (n, t) in ThemeStyle.allCases.enumerated() { add(view, "Theme: \(t.rawValue)", #selector(chooseStyle(_:)), "", tag: n) }
            view.addItem(.separator())
            for (n, t) in ThemeMode.allCases.enumerated() { add(view, "Appearance: \(t.rawValue)", #selector(chooseMode(_:)), "", tag: n) }
            add(view, "Switch Light/Dark", #selector(toggleTheme), "l", [.command, .shift])
        }
        menu("Window") { m in
            add(m, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", mine: false)
            add(m, "Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], mine: false)
        }
        return bar
    }
}
