# Changelog

All notable changes to Taskline are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.3.0] - 2026-12-23

### Added
- **Customize the window switcher** (Settings → Window Switcher → Customize…):
  - Up to 9 shortcuts with any keys. Each has its own filters (apps, Spaces, displays, minimized, hidden, full screen, apps without windows), order, style, and can keep the switcher open after you let go. Settings tells you when keys are already taken.
  - Press another shortcut while the switcher is open to change to its list.
  - Appearance: theme, high contrast, size, greatest width and height, text size, how titles are shortened and aligned, badges, marks and buttons.
  - Behavior: which display it opens on, how long it waits, fade in, a real-size preview of the selected window, standard macOS tabs as separate windows, moving the pointer to the window, and H, J, K, L to move.
  - Exceptions by app, by the start of an app ID or by words in a window title: leave windows out, or let an app use the shortcuts itself. Virtual machines and remote desktops get them in full screen from the start.
- Notification badges and, if you turn them on, Space numbers in the switcher.
- Windows on Spaces you haven't visited since Taskline started, when all of their app's windows are on that one Space.

### Changed
- The switcher settings from 1.2.0 are kept and now live under Customize….

### Fixed
- With an input method that sends keys again, such as EVKey, holding ⌘ and pressing ⇥ switched at once instead of showing the switcher.

## [1.2.0] - 2026-12-23

### Added
- **Window switcher**: hold ⌥, press ⇥ to move through your windows, let go to switch. It covers every window of every app, most recently used first, including minimized windows, hidden apps and windows on other Spaces that Taskline has seen.
  - Three styles: thumbnails that size themselves to the number of windows, app icons, or a list of titles. Thumbnails need Screen Recording access, which is optional.
  - ⌥\` switches between the windows of the current app.
  - **S** searches by app name or title, with or without accents.
  - **W** closes, **M** minimizes, **F** makes full screen, **H** hides and **Q** quits, right in the switcher. The mouse works too: click, middle-click to close, or use the buttons on a window.
  - Settings: use ⌘⇥ or ⌃⇥ instead, show only the current display, leave out minimized windows and hidden apps, or skip chosen apps.
  - If AltTab is running, Taskline leaves ⌥⇥ to it.
- **Show the taskbar** setting: turn it off to use only the window switcher. The Dock comes back.
- Start menu: pin folders and Finder tags, browse a folder without leaving the menu, and drag items to reorder them.
- Setting to hide the app instead of minimizing the window when you click its active taskbar button.
- Setting to force-quit background apps that block Shut Down or Restart.

### Changed
- Clicking the button of the window you are using minimizes it.

### Fixed
- Taskbar buttons react at once when you click quickly.
- The Shut Down and Restart question appears in the middle of the display with the pointer.
- Spanish, French, German, Japanese and Chinese were missing translations for the Finder tag, folder and shut-down options.

## [1.1.4] - 2026-12-15

### Fixed
- Settings: when the window is scrolled, rows no longer slide under the close and minimize buttons, and the window opens at the top.

### Changed
- The Settings window shows only the close button; minimize and zoom did nothing useful there.

## [1.1.3] - 2026-12-15

### Changed
- The Settings window scrolls when it is taller than the screen allows, and can be resized.

## [1.1.2] - 2026-12-15

### Added
- Language setting: pick any of the 7 languages in Settings, or keep following the macOS language. Taskline restarts to apply it.

## [1.1.1] - 2026-12-14

### Changed
- Redesigned Settings window in the style of macOS System Settings: grouped cards, switches and keycap-style shortcuts.

### Fixed
- Show Desktop (⌃⌥D and the Show Desktop button) now also hides the app that is in front, and brings it back afterwards.

## [1.1.0] - 2026-12-14

### Added
- New Start menu: search all your apps as you type, a grid of favorite apps and folders, and a power menu. Right-click to add, remove or reorder items, open them or show them in Finder.
- Settings window (from the menu bar icon, the Start menu or by right-clicking the taskbar).
- Keyboard shortcuts: ⌃⌥1 … ⌃⌥9 to switch to a taskbar button, ⌃⌥S for the Start menu, ⌃⌥D to show the desktop, ⌃⌥T to show or hide the taskbar. They can be turned off in Settings.
- Optional grouping of windows by app: one button per app, a click cycles through its windows, right-click lists them.
- Optional auto-hide for the taskbar: it slides away and comes back when the pointer touches the bottom of the screen.
- Restart and Shut Down now ask for confirmation first.
- The Dock goes back to how it was when you quit Taskline (can be turned off in Settings), and is hidden again the next time Taskline starts.
- Update check: Taskline asks GitHub once a day whether a new release is out and offers to open the download page. Can be turned off in Settings.
- Spanish, French, German, Japanese and Simplified Chinese localizations (machine-assisted; corrections are welcome).

### Changed
- Windows are now tracked from macOS accessibility events instead of being scanned every 0.4 seconds. Idle CPU use dropped from about 2.4% to about 0.3% on the test Mac.
- The taskbar code is split into smaller files, which makes it easier to work on.

### Removed
- Per-window debug lines in the log file.

## [1.0.0] - 2026-12-12

First public release.

### Added
- Taskbar along the bottom of every display, with one button per window (app icon and title).
- Click a button to bring that window to the front; right-click for Switch, Minimize, Close, Pin/Unpin, Hide in System Tray and Quit.
- Live window previews on hover, with a close button.
- Pinned apps and drag-to-reorder buttons; the order is saved across restarts.
- Start menu with Applications, Downloads, System Settings, Trash, other apps, Lock Screen, Sleep, Restart and Shut Down.
- System tray flyout for apps you want to keep out of the way.
- Overflow flyout when there are more windows than fit on the taskbar.
- Trash button: drop files to delete, click to open, right-click to empty.
- Show Desktop button at the far right.
- Two button styles: large icons only, or icons with short titles.
- Menu bar icon with settings, version number and About panel.
- Options to auto-hide the Dock, keep it from appearing on hover, and launch at login.
- English and Vietnamese localization (follows the macOS language).
- Universal binary for Apple Silicon and Intel; `make dist` packages a release zip.

### Changed (compared with the private TikaTaskbar builds)
- Renamed to Taskline, with a new app icon and bundle identifier `io.github.tikacrazy.taskline`.
- The Dock auto-hide settings are applied only on first launch instead of on every launch.
- Logs moved from `/tmp` to `~/Library/Logs/Taskline.log`.

[Unreleased]: https://github.com/tikacrazy/taskline/compare/v1.3.0...HEAD
[1.3.0]: https://github.com/tikacrazy/taskline/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/tikacrazy/taskline/compare/v1.1.4...v1.2.0
[1.1.1]: https://github.com/tikacrazy/taskline/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/tikacrazy/taskline/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/tikacrazy/taskline/releases/tag/v1.0.0
