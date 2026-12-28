# LumiBar

English | [简体中文](README.md)

A free, open-source (MIT), 100% offline native macOS menu bar icon manager and notch-aware floating aggregator. Part of the **Lumi** open-source productivity suite alongside `pikecode/LumiShot` and `pikecode/LumiRest`.

## Features

- **3-Section Menu Bar Partitioning**: **Visible**, **Hidden** (left of `|`), and **Always Hidden** (left of `•`). Hold `⌘` and drag any menu bar icon across dividers to organize natively.
- **Notch-Adaptive Floating Bar**: Automatically detects notched displays via `NSScreen.safeAreaInsets.top` / `auxiliaryTopLeftArea` and presents a native frosted-glass floating bar below the menu bar, forwarding clicks via `AXPress` (with coordinate fallback). Switches smoothly to inline expansion on external monitors.
- **Global Fuzzy Search (`⌥⇧B`)**: Spotlight-style keyboard-first palette matching app names, titles, bundle IDs, and initials—hit Return to open any hidden item's menu.
- **Menu Bar Spacing Compression**: One-click presets for `System Default`, `Compact (6pt)`, and `Ultra-Compact (2pt)` via `NSStatusItemSpacing` & `NSStatusItemSelectionPadding`, freeing room for 4–5 extra icons on notched MacBooks.
- **Progressive Permissions & Graceful Degradation**: Zero background polling and zero nag dialogs. Without Accessibility or Screen Recording permissions, LumiBar gracefully falls back to native divider expand/collapse.
- **Lightweight Native Stack**: Pure Swift + AppKit with zero third-party dependencies, `< 0.1%` idle CPU, `< 20 MB` resident memory, and Apple Silicon + Intel Universal Binary support.

## Requirements

- macOS 14.0 (Sonoma) or later

## Build & Test

```bash
# Run core self-tests and XCTest suite
swift run LumiBarSelfTest
swift test

# Build Universal .app and .dmg into dist/
bash scripts/bundle.sh
```

## Default Shortcuts

| Action | Default Shortcut | Notes |
| --- | --- | --- |
| Toggle Hidden Items | `⌥⇧L` | Or left-click the LumiBar icon |
| Search Menu Bar Items | `⌥⇧B` | Fuzzy search and trigger menu |
| Toggle Always-Hidden | `⌥⇧H` | Or hold `⌥` / `⌥`-click main icon |

## License

[MIT License](LICENSE) © 2026 pikecode
