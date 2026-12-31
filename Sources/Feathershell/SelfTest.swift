#if SELFTEST
import AppKit

/// A drag from Finder, as AppKit describes it to the view under the pointer.
private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    init(_ paths: [String]) { draggingPasteboard.writeObjects(paths.map { NSURL(fileURLWithPath: $0) }) }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .every }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

/// Drives the real app with real shells and prints PASS/FAIL. Build with FEATHERSHELL_SELFTEST=1.
@MainActor
final class SelfTest {
    let c: AppController
    var failures = 0
    let out = ProcessInfo.processInfo.environment["FEATHERSHELL_SHOTS"] ?? NSTemporaryDirectory()

    init(_ c: AppController) { self.c = c }

    func check(_ name: String, _ ok: Bool, _ info: String = "") {
        if !ok { failures += 1 }
        print("\(ok ? "PASS" : "FAIL")  \(name)\(info.isEmpty ? "" : "  [\(info)]")")
    }
    func wait(_ limit: TimeInterval = 8, _ test: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(limit)
        while Date() < end { if test() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
        return test()
    }
    func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    func screen(_ s: Session) -> String { s.view.map { String(decoding: $0.terminal.getBufferAsData(), as: UTF8.self) } ?? "" }
    /// Captures this app's own window as macOS draws it.
    func shot(_ name: String) {
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print("INFO  no capture"); return }
        guard let img = unsafeBitCast(sym, to: F.self)(.null, 8, UInt32(c.window.windowNumber), 1)?.takeRetainedValue() else { print("INFO  capture failed"); return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }
    func ready(_ s: Session) async -> Bool { await wait { self.screen(s).trimmingCharacters(in: .whitespacesAndNewlines).count > 1 } }

    func run() {
        Task { ProcessInfo.processInfo.environment["FEATHERSHELL_DEMO"] == nil ? await go() : await demo() }
    }

    /// Takes the README pictures, using made-up sessions from scripts/screenshots.sh.
    func demo() async {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { _ in nil }
        c.alertAfter = 60
        c.window.setContentSize(NSSize(width: 1080, height: 660))
        for s in c.sessions { c.select(s); _ = await ready(s); await pause(0.3) }
        for (s, line) in zip(c.sessions, ["npm run dev", "python server.py", "pytest", "./deploy.sh staging", "git log --oneline"]) {
            s.send(line + "\r")
        }
        await pause(2.5)
        c.select(c.sessions[1]); c.select(c.sessions[0])
        c.setStyle(.finder); c.setMode(.light)
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.8); shot("light")
        c.setMode(.dark); c.toggleSplit(); await pause(0.8); shot("dark-split")
        c.toggleSplit(); c.setMode(.light); c.findSession(); await pause(0.6); shot("find")
        exit(0)
    }

    func go() async {
        setbuf(stdout, nil)
        // The window takes focus while the user may be typing: ignore the real keyboard.
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { _ in nil }
        c.alertAfter = 0.8
        let a = c.sessions[0]
        let sysDark = NSApp.effectiveAppearance.isDark
        check("starts with Finder's look", c.style == .finder && Theme.colors == (sysDark ? .finderDark : .finderLight))
        func light(_ c: NSColor) -> Double {
            let c = c.usingColorSpace(.sRGB)!
            func f(_ v: CGFloat) -> Double { v <= 0.03928 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent)
        }
        for (m, grey) in [(ThemeMode.dark, 0x5C5D5F), (.light, 0xC8C9C9)] {   // selection colours as captured
            c.setMode(m)
            let x = light(Theme.selectedText), y = light(NSColor(hex: grey))
            let ratio = (max(x, y) + 0.05) / (min(x, y) + 0.05)
            check("selected name readable, \(m.rawValue)", ratio >= 3, String(format: "contrast %.1f", ratio))
        }
        c.setMode(.system)
        c.setStyle(.warp)
        check("Warp's look", Theme.colors == ColorSet(warp: sysDark ? "dracula" : "light"))
        c.setStyle(.finder)
        check("Warp's font and size", a.view!.font.familyName == "Hack" && a.view!.font.pointSize == 13, "\(a.view!.font.fontName) \(a.view!.font.pointSize)")
        check("all built-in themes load", WarpThemes.table.keys.allSatisfy { ColorSet(warp: $0) != nil }, "\(WarpThemes.table.count)")
        let yaml = "background:\n  top: \"#102030\"\n  bottom: \"#000000\"\naccent: \"#abcdef\"\nforeground: '#ffffff'\nterminal_colors:\n"
            + ["normal", "bright"].map { g in "  \(g):\n" + ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"].map { "    \($0): '#112233'\n" }.joined() }.joined()
        check("custom theme file", ColorSet(yaml: yaml).map { $0.background == 0x102030 && $0.accent == 0xABCDEF } == true)
        c.setMode(.dark)
        check("first shell starts", await ready(a))
        await pause(1)
        a.send("cd /private/tmp && echo mark-$((40+2))\r")
        check("command output appears", await wait { self.screen(a).contains("mark-42") }, screen(a).trimmingCharacters(in: .whitespacesAndNewlines).suffix(300).debugDescription)
        check("folder and name follow cd", await wait { a.directory == "/private/tmp" && a.name == "tmp" }, a.directory)
        check("finished status", await wait { a.status == .done }, a.detail)
        a.send("false\r")
        check("failed status", await wait { a.status == .failed }, a.detail)
        a.send("echo Z=${ZDOTDIR:-none} I=${+functions[_feathershell_precmd]} O=$FEATHERSHELL_TEST_RC\r")
        check("user's zsh setup loaded", await wait { self.screen(a).contains("I=1 O=loaded") })
        a.send("sleep 30\r")
        check("running status", await wait { a.status == .running && a.detail == "sleep 30" }, a.detail)
        a.send("\u{03}")
        check("ctrl-C returns to ready", await wait { a.status == .idle })

        let clipboard = NSPasteboard.general.string(forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("private-text", forType: .string)
        a.send("printf '\\e]52;c;?\\a'; echo done-read\r")
        _ = await wait { self.screen(a).contains("\ndone-read") }
        await pause(0.4)
        check("programs cannot read clipboard", !screen(a).contains("cHJpdmF0ZS10ZXh0"))
        a.send("printf '\\e]52;c;aGVsbG8=\\a'\r")
        check("programs can copy", await wait { NSPasteboard.general.string(forType: .string) == "hello" })
        NSPasteboard.general.clearContents()
        if let clipboard { NSPasteboard.general.setString(clipboard, forType: .string) }

        c.root.new.performClick(nil)
        let b = c.active!
        check("new session opens in same folder", b !== a && b.directory == "/private/tmp")
        _ = await ready(b)
        await pause(1)
        a.send("sleep 1\r")
        check("alert when a background command finishes", await wait { self.c.root.toast?.session === a }, c.root.toast?.message ?? "none")
        check("unseen marker", a.unseen)
        await pause(0.2)
        shot("real-1-alert")
        c.root.toast?.onClick?()
        check("clicking alert switches", c.active === a && c.root.toast == nil)
        c.lastSession()
        check("last session flips back", c.active === b)
        c.lastSession()
        check("and forth", c.active === a)
        b.send("printf '\\a'\r")
        check("bell in background alerts", await wait { self.c.root.toast?.message.contains("attention") == true })

        c.findSession()
        let p = c.root.palette!
        p.field.stringValue = "zzz"; p.filter()
        check("search with no match", p.matches.isEmpty)
        p.field.stringValue = ""; p.filter()
        check("search lists last-used first", p.matches.first === b)
        await pause(0.2)
        shot("real-2-find")
        _ = p.control(p.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        check("return opens match", c.active === b && c.root.palette == nil)

        func editing() -> (SessionCell, NSTextView)? {
            c.renameSession()
            guard let i = c.sessions.firstIndex(where: { $0 === c.active }),
                  let cell = c.root.table.view(atColumn: 0, row: i, makeIfNecessary: false) as? SessionCell,
                  let e = cell.name.currentEditor() as? NSTextView else { return nil }
            return (cell, e)
        }
        func press(_ e: (SessionCell, NSTextView), _ s: Selector) { _ = e.0.control(e.0.name, textView: e.1, doCommandBy: s) }
        let enter = #selector(NSResponder.insertNewline(_:)), esc = #selector(NSResponder.cancelOperation(_:))
        if let e = editing() {
            e.1.string = "api server"
            b.send("true\r"); await pause(0.5)
            check("typing survives a status change", e.1.string == "api server")
            shot("real-8-rename")
            c.setMode(.light); await pause(0.4); shot("real-9-rename-light"); c.setMode(.dark)
            press(e, enter)
        }
        check("inline rename", b.name == "api server" && c.window.firstResponder === b.view, b.name)
        if let e = editing() { e.1.string = "nope"; press(e, esc) }
        check("escape cancels rename", b.name == "api server")
        if let e = editing() { e.1.string = "clicked"; c.window.makeFirstResponder(b.view); _ = e }
        check("clicking away saves", b.name == "clicked", b.name)
        if let e = editing() { e.1.string = ""; press(e, enter) }
        check("empty restores folder name", b.name == "tmp" && b.customName == nil, b.name)

        c.toggleSplit()
        check("split shows two", c.root.isSplit && c.isVisible(a) && c.isVisible(b))
        c.window.makeFirstResponder(a.view)
        check("focus follows pane", c.active === a)
        a.send("clear; ls -G /\r"); b.send("clear; date\r")
        await pause(0.8)
        shot("real-3-split")

        let dropDir = NSTemporaryDirectory() + "feathershell-drop-\(getpid())"
        let names = ["it's a $HOME; echo `x` & (1) \"q\" !~*#\\.txt", "日本 é", "-plain"]
        let dropped = names.map { dropDir + "/" + $0 }
        for p in dropped { try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }
        let files = FakeDrag(dropped), v = b.view!
        check("terminal accepts files", v.registeredDraggedTypes.contains(.fileURL) && v.draggingEntered(files) == .copy)
        check("dragging over draws no highlight", (v.layer?.borderWidth ?? 0) == 0)
        b.send("clear; for f in ")
        check("drop goes to the pane under the pointer", v.performDragOperation(files) && c.active === b && c.window.firstResponder === v)
        await pause(0.3)
        check("drop does not run anything", b.status != .running)
        b.send("; do [[ -d $f ]] && echo is-dir-$((++n)); done\r")
        check("dropped names reach the shell intact", await wait { self.screen(b).contains("is-dir-3") }, screen(b).trimmingCharacters(in: .whitespacesAndNewlines).suffix(300).debugDescription)
        let bad = FakeDrag(["/tmp/a\nb"])
        check("names with control characters are refused", v.draggingEntered(bad) == [] && !v.performDragOperation(bad))
        try? FileManager.default.removeItem(atPath: dropDir)
        c.window.makeFirstResponder(a.view)
        c.toggleSplit()
        check("closing split keeps the focused one", !c.root.isSplit && c.active === a && !c.isVisible(b))

        a.send("vi -u NONE /private/tmp/none\r")
        check("full-screen program", await wait { a.view!.terminal.isCurrentBufferAlternate })
        a.send(":q!\r")
        check("returns to normal screen", await wait { !a.view!.terminal.isCurrentBufferAlternate })
        a.send("echo $COLUMNS-end\r")
        check("window size reaches shell", await wait { self.screen(a).contains("\n\(a.view!.terminal.cols)-end") })
        a.send("clear; printf 'snow ❄ 日本 é 🎉\\n'\r")
        check("unicode", await wait { self.screen(a).contains("日") }, screen(a).trimmingCharacters(in: .whitespacesAndNewlines).suffix(200).debugDescription)
        a.send("for i in {0..7}; do print -Pn \"%F{$i}color$i%f \"; done; echo; ls -G /\r")
        await pause(0.6)
        shot("real-4-dark")
        c.setMode(.light)
        await pause(0.6)
        check("light theme", !Theme.colors.isDark && a.view!.nativeBackgroundColor.redComponent > 0.9)
        shot("real-5-light")
        func reaches(_ v: NSView) -> Bool {
            let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
            return c.window.contentView!.superview!.hitTest(p) === v
        }
        let bar: [NSView] = [c.root.new, c.root.toggle, c.root.theme, c.root.last, c.root.split, c.root.find]
        check("clicks reach the top buttons", bar.allSatisfy(reaches), bar.map { reaches($0) ? "y" : "n" }.joined())
        c.root.toggle.performClick(nil); await pause(0.3)
        check("clicks reach them without the sidebar", reaches(c.root.new) && reaches(c.root.toggle))
        check("button hides sidebar", !c.root.sidebarVisible && c.root.left.frame.minX == 0)
        shot("real-7-no-sidebar")
        c.root.toggle.performClick(nil); await pause(0.1)
        check("button shows sidebar", c.root.sidebarVisible && c.root.left.frame.minX == 230)
        func drag(_ x: CGFloat) {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
                let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: t == .leftMouseDown ? c.root.handle.frame.midX : x, y: 300), modifierFlags: [], timestamp: 0,
                                           windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                c.window.sendEvent(e)
            }
            c.root.layoutSubtreeIfNeeded()
        }
        let hit = c.root.hitTest(NSPoint(x: c.root.handle.frame.midX, y: 300))
        print("INFO  under pointer: \(hit.map { String(describing: type(of: $0)) } ?? "nil"), key \(c.window.isKeyWindow), handle \(c.root.handle.frame), last \(type(of: c.root.subviews.last!))")
        drag(360); check("drag expands", c.root.left.frame.minX == 360, "\(c.root.left.frame.minX)")
        await pause(0.3); shot("real-13-wide")
        drag(180); check("drag shrinks", c.root.left.frame.minX == 180, "\(c.root.left.frame.minX)")
        await pause(0.3); shot("real-14-narrow")
        drag(1000); check("terminal keeps half", c.root.left.frame.minX == 550, "\(c.root.left.frame.minX)")
        drag(40); check("dragging to the edge hides", !c.root.sidebarVisible)
        c.toggleSidebar(); c.root.dragSidebar(to: nil); c.root.layoutSubtreeIfNeeded()
        check("double-click width resets", c.root.left.frame.minX == 230)
        c.save()
        c.findSession(); await pause(0.4); shot("real-6-light-find"); c.findSession()
        c.setMode(.dark)
        check("dark theme", await wait { a.view!.nativeBackgroundColor.redComponent < 0.2 && b.view!.nativeBackgroundColor.redComponent < 0.2 })

        let original = try! String(contentsOf: WarpSettings.file, encoding: .utf8)
        c.setStyle(.warp); c.setMode(.system)
        try! "[appearance.themes]\nsystem_theme = false\ntheme = \"solarized_light\"\n[appearance.text]\nfont_name = \"Menlo\"\nfont_size = 15.0\n"
            .write(to: WarpSettings.file, atomically: true, encoding: .utf8)
        c.reloadWarpSettings()
        check("follows changes made in Warp", Theme.colors.background == 0xFDF6E3 && a.view!.font.familyName == "Menlo" && a.view!.font.pointSize == 15, a.view!.font.fontName)
        await pause(0.4); shot("real-10-solarized")
        /// Sends a key through the real menu, as AppKit does.
        func key(_ chars: String, _ plain: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags) -> Bool {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: c.window.windowNumber,
                                     context: nil, characters: chars, charactersIgnoringModifiers: plain, isARepeat: false, keyCode: code)!
            return NSApp.mainMenu!.performKeyEquivalent(with: e)
        }
        let cols = a.view!.terminal.cols
        check("cmd shift + zooms in", key("+", "+", 24, [.command, .shift]) && Zoom.scale == 1.1 && a.view!.font.pointSize == 16.5, "\(a.view!.font.pointSize)")
        check("cmd = zooms in", key("=", "=", 24, .command) && Zoom.scale == 1.25)
        check("terminal refits", a.view!.terminal.cols < cols, "\(cols) to \(a.view!.terminal.cols) columns")
        for _ in 0..<4 { _ = key("=", "=", 24, .command) }
        await pause(0.4); shot("real-11-zoom-max")
        for _ in 0..<12 { _ = key("-", "-", 27, .command) }
        check("cmd - stops at the smallest size", Zoom.scale == 0.7)
        await pause(0.4); shot("real-12-zoom-min")
        check("cmd 0 resets", key("0", "0", 29, .command) && Zoom.scale == 1 && a.view!.terminal.cols == cols)
        check("cmd 2 and cmd 1 switch", key("2", "2", 19, .command) && c.active === b && key("1", "1", 18, .command) && c.active === a)
        try! original.write(to: WarpSettings.file, atomically: true, encoding: .utf8)
        c.reloadWarpSettings()
        check("and back", a.view!.font.familyName == "Hack" && a.view!.font.pointSize == 13)
        c.setMode(.dark)

        // Performance
        func mb(_ pid: Int32) -> Double {
            var u = rusage_info_current()
            let r = withUnsafeMutablePointer(to: &u) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0) }
            }
            return r == 0 ? Double(u.ri_phys_footprint) / 1_048_576 : 0
        }
        print("INFO  window \(Int(c.window.frame.width))x\(Int(c.window.frame.height))")
        print("INFO  app memory, 2 sessions: \(Int(mb(getpid()))) MB")
        let t0 = Date()
        a.send("clear; seq 1 200000; echo seq-over\r")
        let seqDone = await wait(40) { a.status == .done && self.screen(a).contains("\nseq-over") }
        check("200,000 lines", seqDone, String(format: "%.2fs", Date().timeIntervalSince(t0)))
        while c.sessions.count < 10 { c.newSession() }
        for s in c.sessions { _ = await ready(s) }
        await pause(1.5)
        var worst = 0.0
        for _ in 0..<5 { for s in c.sessions {
            let t = CACurrentMediaTime()
            c.select(s)
            c.window.contentView?.layoutSubtreeIfNeeded()
            c.window.displayIfNeeded()
            worst = max(worst, CACurrentMediaTime() - t)
        } }
        check("switching under 50 ms", worst < 0.05, String(format: "worst %.1f ms", worst * 1000))
        print("INFO  app memory, 10 sessions: \(Int(mb(getpid()))) MB; shells: \(Int(c.sessions.reduce(0) { $0 + mb($1.view!.process.shellPid) })) MB")
        c.save(); for s in c.sessions where s !== a { s.send("seq 1 6000\r") }
        _ = await wait(15) { self.c.sessions.allSatisfy { $0.status == .done } }
        await pause(0.5)
        print("INFO  app memory, 10 sessions with full scrollback: \(Int(mb(getpid()))) MB")
        func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r)
            return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        await pause(9)   // let the alert fade
        NSApp.activate(ignoringOtherApps: true); await pause(1); print("IDLE active=\(NSApp.isActive)"); let c0 = cpu(); await pause(6)
        print(String(format: "INFO  idle CPU, 10 sessions: %.2f%%", (cpu() - c0) / 6 * 100))

        let gone = c.sessions[9], pid = gone.view!.process.shellPid
        gone.send("exit\r")
        check("typing exit closes the session", await wait { self.c.sessions.count == 9 })
        let k = c.sessions[8], kp = k.view!.process.shellPid
        c.requestClose(k)
        check("closing stops the shell", await wait(4) { kill(kp, 0) != 0 && kill(pid, 0) != 0 })
        c.save()
        let saved = (try? Data(contentsOf: ShellIntegration.supportDir.appendingPathComponent("sessions.json")))
            .flatMap { try? JSONDecoder().decode(SavedState.self, from: $0) }
        check("sessions saved", saved?.sessions.count == 8 && saved?.sessions[0].directory == "/private/tmp" && saved?.style == "Warp Colors" && saved?.mode == "Dark" && saved?.zoom == 1 && saved?.sidebarWidth == 230 && saved?.sidebarHidden == false)
        print("PIDS \(c.sessions.compactMap { $0.view?.process.shellPid }.map(String.init).joined(separator: " "))")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        NSApp.terminate(nil)
    }
}
#endif
