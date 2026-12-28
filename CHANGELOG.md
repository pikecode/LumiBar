# Changelog

All notable changes to LumiBar will be documented in this file.

## [1.0.0] - 2026-12-28

### Added
- 3-section native `NSStatusItem` divider management (`Visible`, `Hidden`, `Always Hidden`) with persistent `autosaveName`.
- Notch-aware frosted-glass `FloatingBarPanel` with on-demand `ScreenCaptureKit` icon capture and `AXPress` / `CGEvent` click forwarding.
- Global keyboard-first `SearchPaletteWindow` (`⌥⇧B`) with fuzzy matching on app name, title, bundle ID, and initials.
- One-click menu bar item spacing compression (`System Default`, `Compact`, `Ultra-Compact`).
- Minimal 3-tab `SettingsWindow` with live Simplified Chinese / English switching, `SMAppService` + LaunchAgent login item, and GitHub Releases update checker.
- Universal Binary (`arm64` + `x86_64`) `.app` and `.dmg` packaging script and GitHub Actions CI/Release workflows.
