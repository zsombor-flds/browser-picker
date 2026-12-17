# Browser Picker

[![Build](https://github.com/zsombor-flds/browser-picker/actions/workflows/build.yml/badge.svg)](https://github.com/zsombor-flds/browser-picker/actions/workflows/build.yml)

A small native macOS menu bar app. When you open a link, a menu appears at the
mouse pointer and you choose where the link opens: Safari, Firefox, or a
specific Chrome profile.

```
 github.com/jpsim/Yams
 ─────────────────────
 🧭 Safari             1
 🦊 Firefox            2
 (●) Chrome · Work     3
 (●) Chrome · Personal 4
 ─────────────────────
 Copy Link            ⌘C
```

## Ways to open the picker

| How | Setup |
|---|---|
| **Click any link** (Slack, Mail, Notes, terminal, …) | Menu bar globe → *Set as Default Browser* |
| **⌘-click a link**, while plain clicks go straight to your usual browser | Also set `show_menu: command` and `default_browser` (see Config) |
| **Right-click selected link/text → Services → Open in Browser Picker** | Works after install. If it is missing, enable it in System Settings → Keyboard → Keyboard Shortcuts → Services → Text. |
| **Link on the clipboard** | Menu bar globe → *Open Link from Clipboard* |

In the menu: click a row, use ↑/↓ + Return, or press the row's key (`1`–`9` by default).
Esc cancels and returns focus to the app you came from.

## Download

Every push to `main` builds a universal (Apple Silicon + Intel) app: open the latest
[Build run](https://github.com/zsombor-flds/browser-picker/actions/workflows/build.yml) and download
the `BrowserPicker` artifact. Tags `v*` also publish it on the
[Releases](https://github.com/zsombor-flds/browser-picker/releases) page.

The app is not notarized, so macOS blocks it on first open. Unzip, move it to
`~/Applications`, then either run

```sh
xattr -dr com.apple.quarantine ~/Applications/"Browser Picker.app"
```

or try to open it once and allow it in System Settings → Privacy & Security → *Open Anyway*.

## Build and install

Requires macOS 13+ and the Swift toolchain (Xcode or Command Line Tools).

```sh
./build.sh            # → build/Browser Picker.app
./build.sh install    # → ~/Applications, registers the link handler + Services, launches it
```

Then: menu bar globe → **Set as Default Browser** (macOS asks you to confirm).

To start it at login: System Settings → General → Login Items → add *Browser Picker*.

## Config

`~/.config/browser-picker/config.yaml` (or `$BROWSER_PICKER_CONFIG`). On first launch it is
created with the browsers and Chrome profiles found on your Mac. The config is read
every time the menu opens, so changes apply to the next link with no restart.

```yaml
settings:
  show_menu: command                 # menu only on ⌘-click (default: always)
  default_browser: com.google.Chrome # where plain clicks go: a row name or an app
  show_url: true                     # link at the top of the menu
  menu_bar_icon: false               # hide the globe; open the app again to get its menu

browsers:
  - name: Safari
    app: com.apple.Safari          # bundle id, app name ("Firefox") or path

  - name: Firefox
    app: Firefox
    key: f                         # shortcut while the menu is open (default 1–9)

  - name: Chrome · Work
    app: com.google.Chrome
    profile: Work                  # name shown in Chrome, or folder: "Profile 1"

  - name: Chrome
    app: com.google.Chrome
    profile: "*"                   # one row per Chrome profile

  - name: Firefox (private)
    app: org.mozilla.firefox
    args: ["--private-window", "{url}"]
```

| Setting | |
|---|---|
| `show_menu` | `always` (default), or `command` / `option` / `shift` / `control`: the menu only appears when that key is held as the link arrives, e.g. ⌘-click. Other links open in `default_browser` without a menu. Services and *Open Link from Clipboard* always show the menu. |
| `default_browser` | A row's `name` (`Chrome · Work`) or an app (`com.google.Chrome`, `Safari`). An app opens the link the normal way, e.g. Chrome's last-used profile. Default: the first row. |
| `show_url` | Show the link at the top of the menu. Default `true`. |
| `menu_bar_icon` | Show the globe in the menu bar. Default `true`. When `false`, open Browser Picker again (Spotlight, Finder) to get its menu at the pointer. |

| Browser entry key | |
|---|---|
| `name` | Menu label. Default: app name (+ profile name). |
| `app` | **Required.** Bundle id, app name or path to the `.app`. |
| `profile` | Chromium browsers (Chrome, Chrome Beta/Canary, Brave, Edge, Vivaldi, Chromium). Profile display name or folder, case-insensitive, or `"*"` for all. Signed-in profiles show their picture as the menu icon. |
| `key` | One character. Entries without one get `1`–`9` in order. |
| `args` | Extra command-line arguments. `{url}` is replaced by the link; without it the link is appended. |

Profile names are matched against Chrome's `Local State` file. If you rename a profile in
Chrome, update the config (or use the folder name, which never changes).

Check the config:

```sh
"build/Browser Picker.app/Contents/MacOS/BrowserPicker" --check
```

or menu bar globe → **Check Config**. Unknown keys (typos), missing apps and unknown
profiles are reported as warnings.

## How it works

- `Info.plist` declares the app as an `http`/`https` handler (so it can be the default
  browser) and declares an `NSServices` entry for the right-click Services menu.
- The picker is a native `NSMenu` popped up at the mouse location.
- A plain entry opens the link with `NSWorkspace.open(_:withApplicationAt:)`.
- An entry with `profile` or `args` starts a new app instance with arguments, the same as
  `open -na "Google Chrome" --args --profile-directory="Profile 3" <url>`. A running Chrome
  passes the link to the right profile window.

## Development

```sh
swift build                                   # debug build
BROWSER_PICKER_DRY_RUN=1 \
  "build/Browser Picker.app/Contents/MacOS/BrowserPicker" https://example.com
                                              # opens the menu, logs the choice instead of launching
./scripts/make-icon.sh                        # regenerate Resources/AppIcon.icns
```

| File | |
|---|---|
| `Sources/BrowserPicker/Config.swift` | YAML model, loading, typo warnings |
| `Sources/BrowserPicker/Chromium.swift` | Chrome/Brave/Edge profile discovery |
| `Sources/BrowserPicker/Browsers.swift` | Config → menu rows, launching, link parsing |
| `Sources/BrowserPicker/Picker.swift` | The popup menu |
| `Sources/BrowserPicker/AppDelegate.swift` | Menu bar item, URL events, Services provider |
| `Sources/BrowserPicker/DefaultConfig.swift` | Starter config from installed browsers |
