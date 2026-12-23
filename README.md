<p align="center"><img src="docs/icon.png" width="128" alt="Taskline icon" /></p>

<h1 align="center">Taskline</h1>
<p align="center"><b>A Windows-style taskbar for macOS.</b><br/>One button per window, a Start menu, a system tray and Show Desktop: all in a tiny native app.</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Download</b></a> ·
  <a href="https://tikacrazy.github.io/taskline/">🌐 Website</a> ·
  <a href="../../issues">🐛 Report a bug</a> ·
  <a href="../../issues">💡 Request a feature</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.1.2-4F46E5?style=flat-square" alt="version 1.1.2" />
  <img src="https://img.shields.io/badge/macOS-12%2B-111827?style=flat-square&logo=apple" alt="macOS 12+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-0EA5E9?style=flat-square" alt="universal binary" />
  <img src="https://img.shields.io/badge/license-MIT-22C55E?style=flat-square" alt="MIT license" />
</p>

<p align="center"><img src="docs/screenshot.png" width="760" alt="Taskline taskbar: Start button, one button per window, system tray and Trash" /></p>

## Why Taskline?

The macOS Dock groups every window of an app behind one icon. If you came from Windows, or just juggle many browser and editor windows, that gets in the way. Taskline adds a taskbar along the bottom of each display where **every window gets its own button**, so switching is one click.

It is written in plain Objective-C and Cocoa: no Electron, no web views. It reacts to macOS window events instead of polling, so it stays at well under 1% CPU when idle.

## ✨ Features

- **One button per window**: each window of Chrome, VS Code, Finder and others gets its own button with the app icon and window title.
- **One-click switching**: click a button to bring that exact window to the front, even if it was minimized.
- **Window switcher**: hold `⌥` and press `⇥` to flip through all your windows with thumbnails, search and one-key actions. See [below](#window-switcher).
- **Live previews**: hover over a button to see a thumbnail of the window, with a button to close it.
- **Pin apps**: pin your favorite apps to the taskbar and drag buttons to reorder them. The order is remembered.
- **Start menu with search**: type to find any app, or pick from a grid of favorites you can customize (right-click to add, remove or reorder). Power menu with Lock, Sleep, Restart and Shut Down, which ask before acting.
- **Group by app** *(optional)*: one button per app instead of per window; click to cycle through its windows.
- **Auto-hide** *(optional)*: the taskbar slides away and comes back when the pointer touches the bottom edge.
- **Keyboard shortcuts**: ⌃⌥1…9 to switch windows, ⌃⌥S for Start, ⌃⌥D for the desktop, ⌃⌥T to hide the taskbar.
- **System tray**: hide apps you don't need to see (for example Docker Desktop) in a tray flyout.
- **Overflow menu**: when the taskbar is full, extra windows move to a "More Windows" flyout.
- **Trash**: drop files on the Trash button to delete them; right-click to empty the Trash.
- **Show Desktop**: the thin button at the far right hides all windows, and a second click brings them back.
- **Multiple displays**: each display gets its own taskbar showing only the windows on that display.
- **Two button styles**: large icons only, or icons with short titles.
- **Dock integration**: optionally auto-hide the macOS Dock and keep it from popping up on hover. The Dock goes back to normal when you quit Taskline.
- **Settings window**, launch at login and a menu bar icon.
- **Update check**: once a day Taskline tells you when a new version is on GitHub.
- **7 languages**: English, Vietnamese, Spanish, French, German, Japanese and Simplified Chinese. The UI follows your macOS language, or pick one in Settings.

## 📋 Requirements

- macOS 12 Monterey or later (launch at login works best on macOS 13 Ventura or later)
- Apple Silicon or Intel Mac
- **Accessibility** permission, used to list, focus, minimize and close windows
- **Screen Recording** permission *(optional)*, only for window thumbnails; without it the switcher shows app icons
- To build from source: Xcode Command Line Tools (`xcode-select --install`)

## 🚀 Installation

### Download (recommended)

1. Download `Taskline-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Taskline.app** to your **Applications** folder.
3. Open it. Taskline is free and not notarized by Apple, so the first time macOS may say it can't verify the developer. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Taskline.app
   ```
   Stuck? The [step-by-step guide](https://github.com/tikacrazy/tikacrazy/blob/main/help/install-mac-apps.md) ([Tiếng Việt](https://github.com/tikacrazy/tikacrazy/blob/main/help/install-mac-apps.vi.md)) explains every message macOS shows, and why it may ask for your password.
4. When asked, turn on Taskline in **System Settings → Privacy & Security → Accessibility**. Your windows appear on the taskbar right away.

### Homebrew

```bash
brew tap tikacrazy/tap
brew trust tikacrazy/tap        # newer Homebrew versions ask you to trust third-party taps once
brew install --cask taskline
```

### Build from source

```bash
git clone https://github.com/tikacrazy/taskline.git
cd taskline
make install      # builds a universal app and installs it to /Applications
```

Other commands:

| Command | What it does |
|---|---|
| `make` | Build `build/Taskline.app` |
| `make run` | Build and launch from the build folder |
| `make install` / `make uninstall` | Install to or remove from `/Applications` |
| `make dist` | Build a release zip in `dist/` |
| `make version` | Print the current version |

## 🧭 Usage

- **Left-click** a window button to bring that window to the front.
- **Right-click** a window button to switch, minimize, close, pin or unpin, hide to tray, or quit the app.
- **Click Start** to open the Start menu and type to search; **right-click Start** (or the empty taskbar) for taskbar settings.
- **Drag** buttons to reorder them.
- Open **Taskline Settings** from the menu bar icon, the Start menu or the taskbar's right-click menu.

### ⌨️ Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌥1 … ⌃⌥9 | Switch to taskbar button 1 to 9 (on the display under the pointer) |
| ⌃⌥S | Open or close the Start menu |
| ⌃⌥D | Show the desktop |
| ⌃⌥T | Show or hide the taskbar |
| ⌥⇥ | Window switcher (or ⌘⇥ / ⌃⇥, see Settings) |
| ⌥\` | Switch between windows of the current app |

In the Start menu, use the arrow keys and Return to open an item, and Escape to clear the search or close the menu. Shortcuts can be turned off in Settings.

### Window switcher

<p align="center"><img src="docs/switcher.png" width="732" alt="Taskline window switcher with window thumbnails, one of them selected" /></p>

Hold **⌥** and press **⇥**. Windows are listed with the most recently used first, so a quick ⌥⇥ jumps back to the previous window. Let go of ⌥ to switch.

| While it is open | |
|---|---|
| `⇥` / `⇧⇥`, arrow keys, or the mouse | Move |
| `S` or `/` | Search by app name or title (accents don't matter), then `↩` to switch |
| `W` / `M` / `F` | Close, minimize or restore, full screen |
| `H` / `Q` | Hide or quit the app; a second `Q` offers to force-quit |
| Middle click | Close a window |
| `Esc` or click outside | Cancel |

**Settings → Window Switcher → Customize…** has everything else:

- **Shortcuts**: up to 9, with any keys. Each one has its own windows (by app, Space, display, minimized, hidden, full screen, apps without windows), order and style, and can stay open after you let go.
- **Appearance**: light or dark, high contrast, size, text size, titles, badges and buttons.
- **Behavior**: which display it opens on, the delay, a real-size preview, macOS tabs as separate windows, moving the pointer along, and Vim keys (`H` `J` `K` `L`).
- **Exceptions**: leave out windows by app or title, or let an app such as a virtual machine or remote desktop use the shortcuts itself.

Only want the switcher? Turn off **Show the taskbar** and the Dock comes back.

Every feature is free. One limit: macOS gives apps little control over windows on Spaces you haven't visited since Taskline started. Such a window is listed when all of its app's windows are on that one Space; otherwise it appears after you have visited the Space.

Space numbers and those windows come from read-only functions Apple doesn't document. If a macOS update changes them, Taskline just leaves that information out.

### About the Dock

On first launch Taskline turns on Dock auto-hide and keeps the Dock from appearing on hover, so it doesn't cover the taskbar. You can change both at any time in **Settings**. Taskline only does this once; after that it leaves your choice alone.

When you quit Taskline, the Dock goes back to how it was before Taskline changed it, and it is hidden again the next time Taskline starts. You can turn this off in Settings. (It is skipped when the Mac is shutting down, so the Dock doesn't flash on screen.)

## 🗑 Uninstall

1. Choose **Quit Taskline** from the menu bar icon, then delete `/Applications/Taskline.app`.
2. Quitting Taskline puts the Dock back to normal. If you turned that off, run:
   ```bash
   defaults delete com.apple.dock autohide-delay; defaults write com.apple.dock autohide -bool false; killall Dock
   ```
3. Optionally remove Taskline from **System Settings → Privacy & Security → Accessibility**.

## 🔒 Privacy

Taskline runs entirely on your Mac and collects no data. Its only network request is the update check: once a day it asks `api.github.com` for the latest Taskline release, without sending anything about you or your Mac. You can turn it off in Settings. The Accessibility permission is used only to read and control your windows, and to catch ⌘⇥ if you choose that shortcut (no other key is looked at or stored). Screen Recording is used only for window thumbnails, which stay in memory and are never saved or sent; Finder automation is used only when you choose **Empty Trash**. Logs are written to `~/Library/Logs/Taskline.log`.

## 🛠 Project structure

```
src/                  Objective-C sources
  AppDelegate.m       App lifecycle, menu bar menu, keyboard shortcuts
  WindowManager.m     Window scanning (Accessibility), pinning, Dock and login settings
  AXEventObserver.m   Listens for window events so the taskbar updates without polling
  Switcher*.m         The window switcher: shortcuts, panel, filters, tabs, preview, settings
  TaskbarPanel.m      One taskbar: layout, buttons, context menu, auto-hide
  TaskbarButton.m     A single window (or app group) button
  TaskbarControls.m   Start, tray, overflow, Trash and Show Desktop buttons
  StartMenuPanel.m    The Start menu and app search
  SettingsWindowController.m  The Settings window
  TasklinePrefs.m     Settings storage
  UpdateChecker.m     Daily check for a new GitHub release
Resources/            App icon and localizations
tests/                Tests for the switcher's logic (make test)
scripts/              Icon generation and release scripts
build.sh, Makefile    Build without Xcode
```

## 🤝 Contributing

Issues and pull requests are welcome. The non-English translations other than Vietnamese were machine-assisted, so corrections from native speakers are very welcome. To add a language, copy `Resources/vi.lproj` to `Resources/<code>.lproj`, translate the strings and add the code to `CFBundleLocalizations` in `Info.plist`.

To release a new version, add a section to `CHANGELOG.md` and run `scripts/release.sh 1.2.0 --publish`. It builds the app on your Mac, then pushes and creates the GitHub release (with the [GitHub CLI](https://cli.github.com)).

## 🧠 How it was built

Taskline was designed and tested by me, with an AI assistant (Claude) writing much of the code.

## ⭐ Support

Taskline is free. If it saves you time, give the repo a ⭐, report bugs or share it with a friend. It really helps.

## 📄 License

[MIT](LICENSE) © 2026 Tika Crazy

<sub>Windows is a trademark of Microsoft Corporation. Taskline is an independent project and is not affiliated with or endorsed by Microsoft or Apple.</sub>
