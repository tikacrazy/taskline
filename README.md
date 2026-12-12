<p align="center"><img src="docs/icon.png" width="128" alt="Taskline icon" /></p>

<h1 align="center">Taskline</h1>
<p align="center"><b>A Windows-style taskbar for macOS.</b><br/>One button per window, a Start menu, a system tray and Show Desktop: all in a tiny native app.</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Download</b></a> ·
  <a href="../../issues">🐛 Report a bug</a> ·
  <a href="../../issues">💡 Request a feature</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.0.0-4F46E5?style=flat-square" alt="version 1.0.0" />
  <img src="https://img.shields.io/badge/macOS-12%2B-111827?style=flat-square&logo=apple" alt="macOS 12+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-0EA5E9?style=flat-square" alt="universal binary" />
  <img src="https://img.shields.io/badge/license-MIT-22C55E?style=flat-square" alt="MIT license" />
</p>

<!-- SCREENSHOT PLACEHOLDER: save a screenshot or short GIF of the taskbar as docs/screenshot.png,
     then remove these comment markers so the image shows up.
<p align="center"><img src="docs/screenshot.png" width="760" alt="Taskline screenshot" /></p>
-->

## Why Taskline?

The macOS Dock groups every window of an app behind one icon. If you came from Windows, or just juggle many browser and editor windows, that gets in the way. Taskline adds a taskbar along the bottom of each display where **every window gets its own button**, so switching is one click.

It is written in plain Objective-C and Cocoa: no Electron, no web views, no network access. It uses only a few MB of memory.

## ✨ Features

- **One button per window**: each window of Chrome, VS Code, Finder and others gets its own button with the app icon and window title.
- **One-click switching**: click a button to bring that exact window to the front, even if it was minimized.
- **Live previews**: hover over a button to see a thumbnail of the window, with a button to close it.
- **Pin apps**: pin your favorite apps to the taskbar and drag buttons to reorder them. The order is remembered.
- **Start menu**: quick access to Applications, Downloads, System Settings, Trash, plus Lock, Sleep, Restart and Shut Down.
- **System tray**: hide apps you don't need to see (for example Docker Desktop) in a tray flyout.
- **Overflow menu**: when the taskbar is full, extra windows move to a "More Windows" flyout.
- **Trash**: drop files on the Trash button to delete them; right-click to empty the Trash.
- **Show Desktop**: the thin button at the far right hides all windows, and a second click brings them back.
- **Multiple displays**: each display gets its own taskbar showing only the windows on that display.
- **Two button styles**: large icons only, or icons with short titles.
- **Dock integration**: optionally auto-hide the macOS Dock and keep it from popping up on hover.
- **Launch at login**, plus a menu bar icon for settings.
- **English and Vietnamese**: the UI follows your macOS language.

## 📋 Requirements

- macOS 12 Monterey or later (launch at login works best on macOS 13 Ventura or later)
- Apple Silicon or Intel Mac
- **Accessibility** permission, used to list, focus, minimize and close windows
- To build from source: Xcode Command Line Tools (`xcode-select --install`)

## 🚀 Installation

### Download (recommended)

1. Download `Taskline-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Taskline.app** to your **Applications** folder.
3. Open it. Taskline is free and not notarized by Apple, so the first time macOS may say it can't verify the developer. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Taskline.app
   ```
4. When asked, turn on Taskline in **System Settings → Privacy & Security → Accessibility**. Your windows appear on the taskbar right away.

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
- **Right-click the Start button** (or use the menu bar icon) for taskbar settings.
- **Drag** buttons to reorder them.

### About the Dock

On first launch Taskline turns on Dock auto-hide and keeps the Dock from appearing on hover, so it doesn't cover the taskbar. You can change both at any time in the menu bar icon menu or under **Start → Taskbar Settings**. Taskline only does this once; after that it leaves your choice alone.

## 🗑 Uninstall

1. Choose **Quit Taskline** from the menu bar icon, then delete `/Applications/Taskline.app`.
2. To get the Dock back to normal, run:
   ```bash
   defaults delete com.apple.dock autohide-delay; defaults write com.apple.dock autohide -bool false; killall Dock
   ```
3. Optionally remove Taskline from **System Settings → Privacy & Security → Accessibility**.

## 🔒 Privacy

Taskline runs entirely on your Mac. It makes no network connections and collects no data. The Accessibility permission is used only to read and control your windows; Finder automation is used only when you choose **Empty Trash**. Logs are written to `~/Library/Logs/Taskline.log`.

## 🛠 Project structure

```
src/                  Objective-C sources
  AppDelegate.m       App lifecycle and menu bar menu
  WindowManager.m     Window scanning (Accessibility), pinning, Dock and login settings
  TaskbarPanel.m      The taskbar, Start menu, tray, overflow, previews, Trash
  TaskbarButton.m     A single window button
Resources/            App icon and localizations (en, vi)
scripts/              Icon generation scripts
build.sh, Makefile    Build without Xcode
```

## 🤝 Contributing

Issues and pull requests are welcome. To add a language, copy `Resources/vi.lproj` to `Resources/<code>.lproj`, translate the strings and add the code to `CFBundleLocalizations` in `Info.plist`.

## 🧠 How it was built

Taskline was designed and tested by me, with an AI assistant (Claude) writing much of the code.

## ☕ Support

Taskline is free. If it saves you time, consider [supporting my work](https://github.com/tikacrazy) ❤️, or just give the repo a ⭐.

## 📄 License

[MIT](LICENSE) © 2026 Tika Crazy

<sub>Windows is a trademark of Microsoft Corporation. Taskline is an independent project and is not affiliated with or endorsed by Microsoft or Apple.</sub>
