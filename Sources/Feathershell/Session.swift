import AppKit
import SwiftTerm

final class TermView: LocalProcessTerminalView {
    var onExit: ((Int32?) -> Void)?
    var onBell: (() -> Void)?

    override func processTerminated(_ source: LocalProcess, exitCode: Int32?) { onExit?(exitCode) }
    override func bell(source: Terminal) { onBell?() }

    // MARK: Dropped files: types their paths, like a paste, and never opens or reads them.

    var onDrop: (() -> Void)?

    /// The shell-ready paths of a drag, or nil if there are none or one can't be typed safely.
    private func paths(_ drag: NSDraggingInfo) -> String? {
        guard process.running,
              let urls = drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return nil }
        let quoted = urls.compactMap { shellQuoted($0.path) }
        return quoted.count == urls.count ? quoted.joined(separator: " ") + " " : nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSourceOperationMask.contains(.copy), paths(sender) != nil else { return [] }
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = paths(sender) else { return false }
        onDrop?()
        let paste = terminal.bracketedPasteMode
        send(txt: paste ? "\u{1b}[200~" + text + "\u{1b}[201~" : text)
        return true
    }
}

/// Escapes a path for the shell. Nil if it holds control characters, which a program could take as key presses.
func shellQuoted(_ path: String) -> String? {
    var out = ""
    for c in path.unicodeScalars {
        if c.properties.generalCategory == .control { return nil }
        if c.isASCII, !c.properties.isAlphabetic, !("0"..."9").contains(c), !"/._-+,:@%".unicodeScalars.contains(c) { out += "\\" }
        out.unicodeScalars.append(c)
    }
    return out
}

@MainActor
final class Session {
    enum Status { case idle, running, done, failed }

    let id = UUID()
    var customName: String?
    private(set) var directory: String
    private(set) var status = Status.idle
    private(set) var command = ""
    private(set) var detail = "Ready"
    private(set) var view: TermView?
    private(set) var ended = false
    var unseen = false

    /// Sidebar text changed.
    var onChange: ((Session) -> Void)?
    /// A command finished: succeeded, seconds taken.
    var onFinish: ((Session, Bool, TimeInterval) -> Void)?
    var onBell: ((Session) -> Void)?
    var onExit: ((Session) -> Void)?
    /// Files were dropped on the terminal.
    var onDrop: ((Session) -> Void)?

    private var commandStart = Date()
    private var launched = Date()

    static let scrollback = 5000

    init(directory: String, name: String? = nil) {
        self.directory = directory
        customName = name
    }

    var name: String {
        if let customName { return customName }
        return directory == NSHomeDirectory() ? "home" : directory == "/" ? "/" : (directory as NSString).lastPathComponent
    }

    /// The shell starts the first time a session is shown, so restored sessions cost almost nothing until used.
    func start(frame: NSRect, font: NSFont) -> TermView {
        if let view { return view }
        var options = TerminalOptions()
        options.scrollback = Self.scrollback
        options.cursorStyle = .steadyBlock
        let v = TermView(frame: frame, font: font, options: options)
        v.terminal.registerOscHandler(code: ShellIntegration.osc) { [weak self] in self?.shellEvent($0) }
        v.terminal.registerOscHandler(code: 52) { Self.clipboardWrite($0) }
        v.onBell = { [weak self] in self.map { $0.onBell?($0) } }
        v.onExit = { [weak self] code in self?.shellExited(code) }
        v.onDrop = { [weak self] in self.map { $0.onDrop?($0) } }
        v.registerForDraggedTypes([.fileURL])
        view = v
        applyTheme()

        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: directory, isDirectory: &isDir) || !isDir.boolValue {
            directory = NSHomeDirectory()
        }
        let shell = ShellIntegration.shell
        launched = Date()
        v.startProcess(executable: shell, environment: ShellIntegration.environment(),
                       execName: "-" + (shell as NSString).lastPathComponent, currentDirectory: directory)
        return v
    }

    func applyTheme() {
        guard let view else { return }
        view.nativeBackgroundColor = Theme.background
        view.nativeForegroundColor = Theme.terminalText
        view.caretColor = Theme.terminalText
        view.caretTextColor = Theme.background
        view.installColors(Theme.ansi)
        view.needsDisplay = true
    }

    private func shellEvent(_ data: ArraySlice<UInt8>) {
        let parts = String(decoding: data, as: UTF8.self).split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return }
        let value = String(parts[1])
        switch parts[0] {
        case "C":
            command = value
            commandStart = Date()
            status = .running
            detail = value
        case "D":
            guard status == .running else { return }
            let time = Date().timeIntervalSince(commandStart), code = Int(value) ?? 0
            if code == 0 {
                status = .done
                detail = "Finished in \(durationText(time))"
            } else if code == 130 || code == 146 {   // stopped by the user with ⌃C or ⌃Z
                status = .idle
                detail = "Ready"
            } else {
                status = .failed
                detail = "Failed after \(durationText(time))"
            }
            if status != .idle { onFinish?(self, code == 0, time) }
        case "P":
            directory = value
        default:
            return
        }
        onChange?(self)
    }

    private func shellExited(_ code: Int32?) {
        ended = true
        // A shell that dies at once has a setup problem: keep its output on screen.
        if code != 0, Date().timeIntervalSince(launched) < 2 {
            status = .failed
            detail = "Shell could not start"
            onChange?(self)
        } else {
            onExit?(self)
        }
    }

    /// Programs may copy to the clipboard, but never read it: a remote server could otherwise see its contents.
    private static func clipboardWrite(_ data: ArraySlice<UInt8>) {
        guard let sep = data.firstIndex(of: UInt8(ascii: ";")),
              let content = Data(base64Encoded: Data(data[(sep + 1)...])), !content.isEmpty,
              let text = String(data: content, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func send(_ text: String) { view?.send(txt: text) }

    func clear() {
        view?.feed(text: "\u{1b}[3J")
        send("\u{0c}")
    }

    /// Hang up like a closing terminal window. Interactive zsh ignores the library's SIGTERM.
    func close() {
        guard let view, !ended else { return }
        ended = true
        view.onExit = nil
        let pid = view.process.shellPid
        guard pid > 0 else { return }
        kill(pid, SIGHUP)
        view.terminate()
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            for _ in 0..<20 {
                if waitpid(pid, &status, WNOHANG) != 0 { return }
                usleep(100_000)
            }
            kill(pid, SIGKILL)
            waitpid(pid, &status, 0)
        }
    }
}
