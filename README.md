<div align="center">
<img src="docs/icon.png" width="128" alt="Feathershell icon: a mint prompt and a white feather on dark grey">
<h1>Feathershell</h1>
<p>Every terminal session, light as a feather.</p>
</div>

Feathershell is a small native terminal for Apple Silicon Macs. It keeps all your sessions in one window, shows what each one is doing, and lets you switch between them instantly.

![Feathershell with five sessions in the sidebar](docs/light.png)

## Features

- **All sessions in one sidebar**, each marked as running, finished or failed
- **Fast switching** with `⌘1`–`⌘9`, `⌃Tab` for the last used session, or `⌘K` to search
- **Background alerts** when a command of 10 seconds or more finishes, or a program rings the bell
- **Split view** for two sessions side by side
- **Drag and drop** files or folders onto a terminal to type their paths
- **Picks up where you left off**: session names and folders return on the next launch
- **Light and dark**, following macOS and your accent colour
- **Zoom** the whole app with `⌘+` and `⌘-`
- **Private**: no account and no telemetry, and the app makes no network requests of its own

| Split view | Find a session |
|---|---|
| ![Two sessions side by side in dark mode](docs/dark-split.png) | ![The session search box](docs/find.png) |

## How light is it?

Measured on an M1 MacBook with 8 GB of memory:

| | |
|---|---|
| App size | about 4 MB (2.4 MB download) |
| Memory, one session | about 30–60 MB |
| Memory, ten sessions | about 110–180 MB, or 300–420 MB with every scrollback full |
| Switching sessions | under 5 ms |
| Idle CPU | about 0–3% |

These figures leave out your shells and the programs you run in them.

## Install

Requires macOS 14 or later on Apple Silicon.

1. Download the `.dmg` from the [latest release](https://github.com/sundarrajan2020/feathershell/releases/latest), open it, and drag **Feathershell** onto **Applications**.
2. Open Feathershell from Applications. The app is not notarized by Apple yet, so macOS will block it the first time.
3. Go to **System Settings → Privacy & Security** and choose **Open Anyway**.

### Build it yourself

You need Swift 6.1 or later. Xcode's Command Line Tools are enough: `xcode-select --install`.

```sh
git clone https://github.com/sundarrajan2020/feathershell.git
cd feathershell
./scripts/build-app.sh
open build/Feathershell.app
```

## Keyboard shortcuts

| Keys | Action |
|---|---|
| `⌘T` / `⌘W` | New / close session |
| `⌘1`–`⌘9` | Go to a session |
| `⌃Tab` | Last used session |
| `⇧⌘]` / `⇧⌘[` | Next / previous session |
| `⌘K` | Find a session |
| `⌘D` | Split view |
| `⇧⌘R` | Rename (or double-click the name) |
| `⇧⌘↑` / `⇧⌘↓` | Reorder sessions |
| `⌘B` | Show or hide the sidebar (drag its edge to resize) |
| `⇧⌘L` | Light / dark |
| `⌘F` | Find in output |
| `⇧⌘K` | Clear |
| `⌘+` / `⌘-` / `⌘0` | Zoom in / out / actual size |

## Good to know

- **Command status needs zsh**, the macOS default. Other shells work, but sessions stay marked as ready. Feathershell adds two small hooks when it starts zsh and never edits your own shell files.
- **Clipboard:** programs in the terminal can copy to your clipboard but cannot read it.
- **Scrollback** is limited to 5,000 lines per session to save memory.
- **Quitting** stops running programs, and asks first.
- **Coming from Warp?** If you have Warp installed, Feathershell uses its font and text size. **View → Theme: Warp Colors** uses its theme too. Warp's settings are only read, never changed.

Settings are stored in `~/Library/Application Support/Feathershell`.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Terminal emulation by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). Bundled font: [Hack](https://github.com/source-foundry/Hack). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Released under the [MIT License](LICENSE). Not affiliated with Warp or Apple.
# FeatherShell
