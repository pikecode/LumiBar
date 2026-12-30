# Changelog

All notable changes to LumiBar will be documented in this file.

## [1.1.0] - 2026-12-30

### Added
- **Pure-Black Floating Dynamic Island Pill Style**: Redesigned floating bar with a pure-black Dynamic Island capsule aesthetic floating cleanly below the menu bar button (never overlapping the hardware notch or Live Activity pills), with spring morph animation, dark tooltips, and a `Dynamic Island / Classic Glass` style switcher in General Settings.
- **Custom Vector Capsule Menu Bar Icon**: Replaced the generic chevron symbol with LumiBar's signature vector template capsule-and-dots icon (outlined when collapsed, filled with knocked-out dots when expanded), natively adapting to Light and Dark menu bars.
- **Hidden-App Notification Badge Indicator (Opt-In)**: Added `DockBadgeMonitor` to silently read Dock `AXStatusLabel` unread counts for hidden apps without menu bar flicker, displaying a red dot + total count on LumiBar's menu bar icon and per-app badges inside the floating pill, controlled by an opt-in switch in General Settings.
- **Homebrew Cask Support**: Added `Casks/lumibar.rb` (`livecheck`, `caveats`, `depends_on macos: :sonoma`), Homebrew installation docs, and automated `pikecode/homebrew-tap` release sync.

### Fixed
- **Full macOS 26/27 (`MenuBarAgent`) Compatibility** (while preserving 100% backwards compatibility with macOS 14/15):
  - Added `AXExtrasMenuBar` fallback scanning & live coordinate resolution when `CGWindowListCopyWindowInfo` no longer exposes individual `layer == 25` status item windows.
  - Capped collapsed divider width to 45% of screen width on macOS 26+ so `MenuBarAgent` reliably hides left-side icons instead of dropping oversized dividers, and resolved logical partition boundaries from expanded divider positions.
  - Cached hidden items while expanded and automatically refreshed on new app launch or layout refresh; parsed `com.apple.MenuBarAgent` sub-elements into localized names (`Battery`, `Wi-Fi`, `Control Center`, `Clock`) and filtered transient `live-activity-pill-*` / `menu-bar-overflow-indicator` system widgets.
- **Divider Alignment & Settings Window Focus**: Kept the hidden divider adjacent to the main control button, ensured `.visible` drops land right of the main button, refined `Command`-drag event timing, and re-activated `SettingsWindow` after layout moves/reorders.

## [1.0.0] - 2026-12-29

### Added
- **Menu Bar Divider Engine & Streamlined Context Menu**: Native `NSStatusItem` management supporting `Visible`, `Hidden`, and opt-in `Always Hidden` sections, click-outside instant dismissal, optional 0.3s hover-to-expand, cursor-scoped `⌥` peek, hover-paused auto-collapse for both inline and floating modes, and a streamlined native right-click menu with brand status header, SF Symbols, and unified `Settings... (⌘,)` entry remembering the last active tab.
- **Visual Menu Bar Layout Manager with Drag-and-Drop Reordering**: macOS Sonoma/Sequoia-style sidebar & inset-card `SettingsWindow` with dynamic Light/Dark appearance updates, custom `ModernSegmentedTabs`, `ActionPillButton`, `NSSwitch` rows, live search & section filter tabs, 3-way colored `SectionPillSwitcher` (`Visible | Hidden | Always`), native table-row drag-and-drop reordering synced to the real system menu bar, and live Accessibility/Screen Recording status watcher.
- **Smart System Item Recognition & Multi-Display Support**: Automatically normalizes macOS Control Center modules (`Sound`, `Wi-Fi`, `Bluetooth`, `Battery`, `Clock`, `Input Source`) with bilingual localized names & SF Symbols, falls back to `AXExtrasMenuBar` when Screen Recording is off, labels macOS-locked items (`Control Center` & `Clock`) as `System Locked`, and filters status items accurately per display across multi-monitor setups.
- **Notch-Adaptive Floating Bar**: Animated frosted-glass `FloatingBarPanel` with horizontal scrolling for overflowing icons, pinned Search/Layout buttons, Dock-style screen-clamped instant hover captions, concurrent on-demand `ScreenCaptureKit` thumbnails (with graceful app-icon fallback), `AXPress` + live-coordinate `CGEvent` click forwarding with cursor restoration, and right-click "Move Back to Visible".
- **Raycast-Style Global Search (`⌥⇧B`)**: Borderless `SearchPaletteWindow` with bilingual fuzzy matching on app name, localized display name, title, bundle ID, and initials, focus-loss state sync, accent selection & hover pills, single-click and Return triggering, keycap footer hints, live match counter, and empty state.
- **Menu Bar Spacing Compression**: One-click `Default` / `Compact (6pt)` / `Ultra-Compact (2pt)` presets via native `CFPreferences` global `NSStatusItemSpacing` & `NSStatusItemSelectionPadding`.
- **Packaging & CI/CD**: Universal Binary (`arm64` + `x86_64`) `.app` / `.dmg` / `.sha256` bundle script with auto-certificate detection and revoked-cert ad-hoc fallback, plus GitHub Actions CI & Release workflows on `macos-15`.
