# Contributing

Keep Feathershell small: before adding a feature, open an issue to talk it through.

```sh
./scripts/build-app.sh   # build/Feathershell.app
./scripts/run-tests.sh   # self-test, under a minute after the first build
```

The self-test drives the real app with real shells, so it opens a window and needs a logged-in Mac. It uses a temporary
settings folder and leaves your shell history alone. Please run it before opening a pull request.

| File | Contents |
|---|---|
| `AppController.swift` | Window, menus, session list, alerts, saved state |
| `Session.swift` | One shell and its status |
| `ShellIntegration.swift` | The zsh hooks |
| `RootView.swift`, `Sidebar.swift`, `Palette.swift` | Interface |
| `Theme.swift`, `WarpSettings.swift`, `WarpThemes.swift` | Colours, fonts, zoom |
| `SelfTest.swift` | The self-test, left out of normal builds |

## Releasing

1. Update `VERSION` and `CHANGELOG.md`, and commit.
2. Tag it: `git tag v1.2.3 && git push --tags`. GitHub Actions builds the DMG and creates a draft release.

To sign and notarize with an Apple Developer account, run `scripts/release.sh` on a Mac with `SIGN_ID` and
`NOTARY_PROFILE` set, and upload that DMG instead.
