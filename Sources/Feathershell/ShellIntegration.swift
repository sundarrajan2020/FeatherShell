import Foundation

/// Loads a tiny zsh hook that reports when commands start and finish, without editing the user's own files.
/// zsh reads our .zshenv first; it immediately restores ZDOTDIR and then loads the user's normal setup.
enum ShellIntegration {
    static let osc = 7717

    static let supportDir: URL = {
        #if SELFTEST
        if let p = ProcessInfo.processInfo.environment["FEATHERSHELL_STATE_DIR"] { return URL(fileURLWithPath: p) }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Feathershell")
    }()

    private static let zshenv = #"""
    # Written by Feathershell at launch; edits here are overwritten.
    if [[ -n "${FEATHERSHELL_ZDOTDIR:-}" ]]; then
      export ZDOTDIR="$FEATHERSHELL_ZDOTDIR"
    else
      unset ZDOTDIR
    fi
    unset FEATHERSHELL_ZDOTDIR
    [[ -r "${ZDOTDIR:-$HOME}/.zshenv" ]] && source "${ZDOTDIR:-$HOME}/.zshenv"
    if [[ -o interactive ]]; then
      _feathershell_preexec() { builtin printf '\e]7717;C;%s\a' "${(V)1[1,200]}" }
      _feathershell_precmd() {
        local code=$?
        builtin printf '\e]7717;D;%s\a\e]7717;P;%s\a' "$code" "${(V)PWD}"
      }
      typeset -ga precmd_functions preexec_functions
      precmd_functions=(_feathershell_precmd $precmd_functions)
      preexec_functions=(_feathershell_preexec $preexec_functions)
    fi
    """#

    static func install() {
        let dir = supportDir.appendingPathComponent("zsh")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? zshenv.write(to: dir.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)
    }

    static var shell: String {
        let s = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        return FileManager.default.isExecutableFile(atPath: s) ? s : "/bin/zsh"
    }

    static func environment() -> [String] {
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "Feathershell"
        env["TERM_PROGRAM_VERSION"] = nil
        env["TERM_SESSION_ID"] = nil
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        if shell.hasSuffix("/zsh"),
           FileManager.default.fileExists(atPath: supportDir.appendingPathComponent("zsh/.zshenv").path) {
            env["FEATHERSHELL_ZDOTDIR"] = env["ZDOTDIR"]
            env["ZDOTDIR"] = supportDir.appendingPathComponent("zsh").path
        }
        return env.map { "\($0.key)=\($0.value)" }
    }
}
