# Changelog

All notable changes to Taskline are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/tikacrazy/taskline/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/tikacrazy/taskline/releases/tag/v1.0.0
