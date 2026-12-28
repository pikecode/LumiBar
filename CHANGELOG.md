# Changelog

All notable changes to LumiBar will be documented in this file.

## [1.0.0] - 2026-12-28

### Added
- **Menu Bar Divider Engine**: Native `NSStatusItem` management supporting `Visible`, `Hidden`, and opt-in `Always Hidden` sections, click-outside instant dismissal, optional 0.3s hover-to-expand, and cursor-scoped `⌥` peek.
- **Visual Menu Bar Layout Manager**: macOS Sonoma-style sidebar & inset-card `SettingsWindow` with custom `ModernSegmentedTabs`, `ActionPillButton`, `NSSwitch` rows, Apple-style SF Symbol badges, live search & section filter tabs, 3-way colored `SectionPillSwitcher` (`Visible | Hidden | Always`), and live Accessibility/Screen Recording status watcher.
- **Smart System Item Recognition**: Automatically normalizes macOS Control Center modules (`Sound`, `Wi-Fi`, `Bluetooth`, `Battery`, `Clock`, `Input Source`) with friendly names & SF Symbols, and labels macOS-locked items (`Control Center` & `Clock`) as `System Locked`.
- **Notch-Adaptive Floating Bar**: Animated frosted-glass `FloatingBarPanel` with Dock-style instant hover captions, on-demand `ScreenCaptureKit` thumbnails (with graceful app-icon fallback), `AXPress` + live-coordinate `CGEvent` click forwarding, and right-click "Move Back to Visible".
- **Raycast-Style Global Search (`⌥⇧B`)**: Borderless keyboard-first `SearchPaletteWindow` with fuzzy matching on app name, title, bundle ID, and initials.
- **Menu Bar Spacing Compression**: One-click `Default` / `Compact (6pt)` / `Ultra-Compact (2pt)` presets via global `NSStatusItemSpacing` & `NSStatusItemSelectionPadding`.
- **Packaging & CI/CD**: Universal Binary (`arm64` + `x86_64`) `.app` / `.dmg` / `.sha256` bundle script with auto-certificate detection and revoked-cert ad-hoc fallback, plus GitHub Actions CI & Release workflows.
