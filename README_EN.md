# LumiBar

English | [简体中文](README.md)

A free, open-source (MIT), 100% offline native macOS menu bar icon manager and notch-aware floating aggregator. Part of the **Lumi** open-source productivity suite alongside [`pikecode/LumiShot`](https://github.com/pikecode/LumiShot) and [`pikecode/LumiRest`](https://github.com/pikecode/LumiRest).

## Features

- **Visual Menu Bar Layout Manager**:
  - Modern macOS sidebar & inset-card Settings window listing all active menu bar items with clean names and icons (normalizing macOS system modules like Sound, Wi-Fi, and Input Source).
  - One-click **`Visible | Hidden | Always`** colored pill switcher per item, real-time section filter tabs, live search filtering, and automatic detection of macOS-locked items (Control Center & Clock).
  - Native `⌘`-drag directly in the macOS menu bar is also supported at any time.
- **Notch-Adaptive Frosted Glass Floating Bar (Fusion Mode)**:
  - Automatically detects notched MacBook displays via `NSScreen.safeAreaInsets.top` / `auxiliaryTopLeftArea` and presents an animated frosted-glass floating bar with **instant Dock-style hover captions**, zero-flicker `AXPress` click forwarding (with live-coordinate fallback), and right-click "Move Back to Visible".
  - Switches smoothly to inline expansion on external monitors, or toggle modes anytime in Settings.
  - Instant click-outside dismissal plus optional 0.3s hover-menu-bar auto-expand.
- **Raycast-Style Global Search (`⌥⇧B`)**:
  - Keyboard- and mouse-first frosted-glass search palette matching app names, titles, bundle IDs, and initials—featuring accent selection pills, single-click or Return triggering, keycap hints, live result counts, and empty states.
- **Streamlined Native Context Menu**:
  - Compact brand & live status header with uniform SF Symbols and right-aligned shortcuts—keeping only high-frequency actions (`Show/Hide`, `Search`, `Settings... ⌘,`, `Quit ⌘Q`), while Settings remembers your last active tab.
- **One-Click Menu Bar Spacing Compression**:
  - Switch between `Default`, `Compact (6pt)`, and `Ultra-Compact (2pt)` via global `NSStatusItemSpacing` & `NSStatusItemSelectionPadding`, freeing room for 4–5 extra icons on notched MacBooks.
- **Ultra-Lightweight & Progressive Permissions**:
  - Pure Swift + AppKit with zero third-party dependencies, `0.0%` idle CPU, `~17 MB` resident memory, and Universal Binary (`arm64` + `x86_64`) support.
  - Graceful degradation: works with crisp app icons even without Screen Recording, and native divider expand/collapse works without Accessibility.

## Three Sections Explained

| Section | Default State | Left-Click LumiBar (`⌥⇧L`) | Best For |
| --- | --- | --- | --- |
| **Visible** | Always shown | Always shown | Messaging, input source, status indicators |
| **Hidden** | Collapsed | **Revealed** (inline or floating bar) | Utilities you open occasionally (VPN, screenshots, remote) |
| **Always Hidden** | Completely hidden | **Stays hidden** (peek with `⌥`-click, `⌥⇧H`, or `⌥⇧B`) | Background icons you rarely click |

> **Note**: macOS locks the main Control Center icon and Clock on the far right (cannot be dragged left of third-party items). Avoid running two menu bar managers simultaneously (e.g. LumiBar + iBar/Bartender/Ice).

## Requirements

- macOS 14.0 (Sonoma) or later (Apple Silicon & Intel Universal)

## Installation & Build

### Option 1: Homebrew (Recommended)
```bash
brew tap pikecode/tap
brew trust pikecode/tap
brew install --cask --no-quarantine pikecode/tap/lumibar

# Upgrade
brew upgrade --cask --no-quarantine pikecode/tap/lumibar
```
> Note: `--no-quarantine` skips macOS Gatekeeper quarantine for this free, ad-hoc signed open-source build.

### Option 2: Download Release DMG
Download `LumiBar-<version>-universal.dmg` from [GitHub Releases](https://github.com/pikecode/LumiBar/releases) and drag `LumiBar.app` into `/Applications`.

### Option 3: Build & Test from Source

```bash
# Run core self-tests (76 assertions) and XCTest suite
swift run LumiBarSelfTest
swift test

# Build Universal .app, .dmg, and .sha256 into dist/
bash scripts/bundle.sh
```

## Default Shortcuts

| Action | Default Shortcut | Notes |
| --- | --- | --- |
| Toggle Hidden Items | `⌥⇧L` | Or left-click the LumiBar icon |
| Search Menu Bar Items | `⌥⇧B` | Fuzzy search and trigger menu |
| Toggle Always-Hidden | `⌥⇧H` | Or `⌥`-click main icon / hold `⌥` over menu bar |

## License

[MIT License](LICENSE) © 2026 pikecode
