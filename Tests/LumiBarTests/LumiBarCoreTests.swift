import Foundation
import LumiBarCore

private var passedCount = 0
private var failedCount = 0

private func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if condition() {
        passedCount += 1
    } else {
        failedCount += 1
        print("FAIL [\(file):\(line)] \(message)")
    }
}

private func assertFalse(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    assertTrue(!condition(), message, file: file, line: line)
}

private func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: String = #fileID, line: Int = #line) {
    if actual == expected {
        passedCount += 1
    } else {
        failedCount += 1
        print("FAIL [\(file):\(line)] \(message) — expected: \(expected), actual: \(actual)")
    }
}

private func runL10nTests() {
    assertEqual(L10n.resolve(.zhHans, preferredLanguages: ["en-US"]), .zhHans, "Explicit zh-Hans overrides system")
    assertEqual(L10n.resolve(.en, preferredLanguages: ["zh-Hans-CN"]), .en, "Explicit en overrides system")
    assertEqual(L10n.resolve(.system, preferredLanguages: ["zh-Hans-CN"]), .zhHans, "System resolves zh-Hans")
    assertEqual(L10n.resolve(.system, preferredLanguages: ["en-US"]), .en, "System resolves en")
    assertEqual(
        L10n.text(zh: "隐藏区", en: "Hidden", language: .zhHans),
        "隐藏区",
        "L10n returns zh text"
    )
    assertEqual(
        L10n.text(zh: "隐藏区", en: "Hidden", language: .en),
        "Hidden",
        "L10n returns en text"
    )
}

private func runBarModelAndMatcherTests() {
    let items: [BarItemDescriptor] = [
        BarItemDescriptor(
            id: "1",
            ownerName: "WeChat",
            bundleIdentifier: "com.tencent.xinWeChat",
            title: nil,
            windowID: 101,
            frameX: 900,
            frameY: 0,
            frameWidth: 24,
            frameHeight: 24,
            section: .hidden
        ),
        BarItemDescriptor(
            id: "2",
            ownerName: "Dropbox",
            bundleIdentifier: "com.getdropbox.dropbox",
            title: "Syncing",
            windowID: 102,
            frameX: 950,
            frameY: 0,
            frameWidth: 24,
            frameHeight: 24,
            section: .alwaysHidden
        ),
        BarItemDescriptor(
            id: "3",
            ownerName: "Control Center",
            bundleIdentifier: "com.apple.controlcenter",
            title: "Wi-Fi",
            windowID: 103,
            frameX: 1200,
            frameY: 0,
            frameWidth: 24,
            frameHeight: 24,
            section: .visible,
            isSystemItem: true
        )
    ]

    let emptyResults = BarItemMatcher.search(query: "  ", in: items)
    assertEqual(emptyResults.map(\.item.id), ["1", "2", "3"], "Empty query orders hidden -> alwaysHidden -> visible")

    let prefixResults = BarItemMatcher.search(query: "we", in: items)
    assertEqual(prefixResults.first?.item.ownerName, "WeChat", "Prefix match finds WeChat")

    let acronymResults = BarItemMatcher.search(query: "wc", in: items)
    assertEqual(acronymResults.first?.item.ownerName, "WeChat", "Acronym match wc finds WeChat")

    let bundleResults = BarItemMatcher.search(query: "getdropbox", in: items)
    assertEqual(bundleResults.first?.item.ownerName, "Dropbox", "Bundle ID match finds Dropbox")

    let titleResults = BarItemMatcher.search(query: "wi-fi", in: items)
    assertEqual(titleResults.first?.item.ownerName, "Control Center", "Title match finds Control Center")

    let noMatch = BarItemMatcher.search(query: "zzzznotfound", in: items)
    assertTrue(noMatch.isEmpty, "Unmatched query returns empty list")

    let genericTitleItem = BarItemDescriptor(
        id: "4",
        ownerName: "微信",
        bundleIdentifier: "com.tencent.xinWeChat",
        title: "Item-0",
        windowID: 104,
        frameX: 1500,
        frameY: 0,
        frameWidth: 38,
        frameHeight: 24,
        section: .visible
    )
    assertEqual(genericTitleItem.displayName, "微信", "Generic Item-0 window title is stripped from displayName")
    assertFalse(genericTitleItem.isSystemLocked, "Third-party item is not system-locked")

    let bentoBox = BarItemDescriptor(
        id: "5",
        ownerName: "控制中心",
        bundleIdentifier: "com.apple.controlcenter",
        title: "BentoBox",
        windowID: 105,
        frameX: 1835,
        frameY: 0,
        frameWidth: 34,
        frameHeight: 24,
        section: .visible,
        isSystemItem: true
    )
    let soundItem = BarItemDescriptor(
        id: "6",
        ownerName: "控制中心",
        bundleIdentifier: "com.apple.controlcenter",
        title: "Sound",
        windowID: 106,
        frameX: 1700,
        frameY: 0,
        frameWidth: 38,
        frameHeight: 24,
        section: .hidden,
        isSystemItem: true
    )
    assertTrue(bentoBox.isSystemLocked, "Control Center BentoBox is system-locked")
    assertEqual(bentoBox.displayName(language: .zhHans), "控制中心", "BentoBox displays Chinese Control Center name")
    assertEqual(bentoBox.displayName(language: .en), "Control Center", "BentoBox displays English Control Center name")
    assertFalse(soundItem.isSystemLocked, "Control Center Sound sub-item remains movable")
    assertEqual(soundItem.displayName(language: .zhHans), "声音", "Sound displays Chinese name")
    assertEqual(soundItem.displayName(language: .en), "Sound", "Sound displays English name")

    let axFallbackClock = BarItemDescriptor(
        id: "7",
        ownerName: "ControlCenter",
        bundleIdentifier: "com.apple.controlcenter",
        title: "时钟",
        windowID: 107,
        frameX: 1860,
        frameY: 0,
        frameWidth: 44,
        frameHeight: 24,
        section: .visible,
        isSystemItem: true
    )
    assertTrue(axFallbackClock.isSystemLocked, "AX-fallback Clock title is recognized as system-locked")
    assertEqual(axFallbackClock.displayName(language: .en), "Clock", "AX-fallback Clock localizes to English")

    let inputSource = BarItemDescriptor(
        id: "8",
        ownerName: "TextInputMenuAgent",
        bundleIdentifier: "com.apple.TextInputMenuAgent",
        title: nil,
        windowID: 108,
        frameX: 1740,
        frameY: 0,
        frameWidth: 28,
        frameHeight: 24,
        section: .visible,
        isSystemItem: true
    )
    assertEqual(inputSource.displayName(language: .zhHans), "输入法", "Input source localizes to Chinese")
    assertEqual(inputSource.displayName(language: .en), "Input Source", "Input source localizes to English")

    let localizedSearchItems = [bentoBox, soundItem, axFallbackClock, inputSource]
    assertEqual(
        BarItemMatcher.search(query: "声音", in: localizedSearchItems).first?.item.id,
        "6",
        "Localized Chinese query '声音' matches Control Center Sound"
    )
    assertEqual(
        BarItemMatcher.search(query: "输入法", in: localizedSearchItems).first?.item.id,
        "8",
        "Localized Chinese query '输入法' matches TextInputMenuAgent"
    )
    assertEqual(
        BarItemMatcher.search(query: "control center", in: localizedSearchItems).first?.item.id,
        "5",
        "Localized English query 'control center' matches BentoBox"
    )
}

private func runSpacingConfigTests() {
    assertEqual(MenuBarSpacingPreset.systemDefault.spacingValue, nil, "Default preset has nil spacing")
    assertEqual(MenuBarSpacingPreset.compact.spacingValue, 6, "Compact preset has 6pt spacing")
    assertEqual(MenuBarSpacingPreset.ultraCompact.spacingValue, 2, "Ultra-compact preset has 2pt spacing")
    assertEqual(MenuBarSpacingPreset.detect(spacing: nil, padding: nil), .systemDefault, "Detect system default")
    assertEqual(MenuBarSpacingPreset.detect(spacing: 6, padding: 6), .compact, "Detect compact")
    assertEqual(MenuBarSpacingPreset.detect(spacing: 2, padding: 2), .ultraCompact, "Detect ultra-compact")
}

private func runSettingsStoreTests() {
    let suiteName = "com.pikecode.LumiBar.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
        assertTrue(false, "Failed to create isolated UserDefaults suite")
        return
    }
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = BarSettingsStore(userDefaults: defaults)
    let initial = store.load()
    assertEqual(initial, BarSettings(), "Fresh store returns default BarSettings")

    var updated = initial
    updated.language = .zhHans
    updated.displayMode = .floatingBar
    updated.autoCollapseDelay = .seconds10
    updated.expandOnHover = true
    updated.spacingPreset = .compact
    store.save(updated)

    let reloaded = store.load()
    assertEqual(reloaded, updated, "Saved BarSettings round-trips through UserDefaults")

    store.reset()
    assertEqual(store.load(), BarSettings(), "Reset restores default BarSettings")
}

private func runShortcutAndVersionTests() {
    assertEqual(ShortcutModel.defaultSearch.displayString, "⌥⇧B", "Default search shortcut is ⌥⇧B")
    assertEqual(ShortcutModel.defaultSearch.menuKeyEquivalent, "b", "Letter shortcut maps to lowercase menu keyEquivalent")
    assertEqual(ShortcutModel(keyCode: 49, modifiers: ShortcutModel.optionKeyMask).menuKeyEquivalent, " ", "Space maps to space keyEquivalent")
    assertEqual(ShortcutModel(keyCode: 999, modifiers: ShortcutModel.optionKeyMask).menuKeyEquivalent, "", "Unknown keyCode maps to empty keyEquivalent")
    assertTrue(ShortcutModel.defaultSearch.isValid, "Default search shortcut is valid")
    assertFalse(ShortcutModel(keyCode: ShortcutModel.keyCodeB, modifiers: 0).isValid, "Unmodified key is invalid")

    assertTrue(VersionComparator.isNewerVersion(remote: "v1.1.0", current: "1.0.0"), "1.1.0 > 1.0.0")
    assertFalse(VersionComparator.isNewerVersion(remote: "1.0.0", current: "1.0.0"), "1.0.0 == 1.0.0")
    assertFalse(VersionComparator.isNewerVersion(remote: "0.9.9", current: "1.0.0"), "0.9.9 < 1.0.0")

    assertTrue(
        VersionComparator.isAllowedReleaseURL("https://api.github.com/repos/pikecode/LumiBar/releases/latest"),
        "GitHub API HTTPS URL is allowed"
    )
    assertFalse(
        VersionComparator.isAllowedReleaseURL("http://github.com/pikecode/LumiBar/releases"),
        "Non-HTTPS URL is rejected"
    )
    assertFalse(
        VersionComparator.isAllowedReleaseURL("https://evil.example.com/LumiBar.dmg"),
        "Untrusted host is rejected"
    )
}

private func runLayoutEngineTests() {
    let fullPerms = PermissionSnapshot(accessibilityGranted: true, screenRecordingGranted: true)
    let noPerms = PermissionSnapshot(accessibilityGranted: false, screenRecordingGranted: false)

    // 1. Initial state
    let engine = BarLayoutEngine()
    assertEqual(engine.state.phase, .collapsed, "Initial phase is collapsed")
    assertEqual(engine.dividerWidths.hiddenDividerLength, BarLayoutEngine.collapsedDividerLength, "Hidden divider starts collapsed")
    assertEqual(engine.dividerWidths.alwaysHiddenDividerLength, BarLayoutEngine.expandedDividerLength, "Always-hidden divider stays compact while collapsed to preserve partition")

    // 2. Auto mode on notched screen -> floating bar
    engine.toggleExpand(hasNotch: true, permissions: fullPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .expandedFloatingBar, "Notched + auto opens floating bar")
    assertEqual(engine.dividerWidths.hiddenDividerLength, BarLayoutEngine.collapsedDividerLength, "Floating bar keeps menu bar hidden divider collapsed")

    // Toggle again collapses
    engine.toggleExpand(hasNotch: true, permissions: fullPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .collapsed, "Second toggle collapses floating bar")

    // 3. Without screen recording, floating bar still opens (falls back to app icons)
    engine.toggleExpand(hasNotch: true, permissions: noPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .expandedFloatingBar, "Without screen recording, notched auto still opens floating bar with app icons")
    assertFalse(noPerms.canCaptureThumbnails, "Thumbnail capture reports false without screen recording")

    // 4. Unnotched screen with auto -> inline
    engine.collapse()
    engine.toggleExpand(hasNotch: false, permissions: fullPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .expandedInline, "Unnotched + auto expands inline")
    assertEqual(engine.dividerWidths.hiddenDividerLength, BarLayoutEngine.expandedDividerLength, "Inline expansion shrinks hidden divider")
    assertEqual(engine.dividerWidths.alwaysHiddenDividerLength, BarLayoutEngine.collapsedDividerLength, "Inline expansion keeps always-hidden collapsed")

    // 5. Explicit floatingBar mode on unnotched screen
    engine.collapse()
    engine.toggleExpand(hasNotch: false, permissions: fullPerms, settings: BarSettings(displayMode: .floatingBar))
    assertEqual(engine.state.phase, .expandedFloatingBar, "Explicit floatingBar mode works on unnotched screen")

    // 6. Always-hidden toggle
    engine.collapse()
    engine.toggleAlwaysHidden()
    assertEqual(engine.state.phase, .expandedAlwaysHidden, "toggleAlwaysHidden enters expandedAlwaysHidden")
    assertEqual(engine.dividerWidths.hiddenDividerLength, BarLayoutEngine.expandedDividerLength, "Always-hidden also expands hidden divider")
    assertEqual(engine.dividerWidths.alwaysHiddenDividerLength, BarLayoutEngine.expandedDividerLength, "Always-hidden shrinks alwaysHidden divider")
    engine.toggleAlwaysHidden()
    assertEqual(engine.state.phase, .collapsed, "Second toggleAlwaysHidden collapses")

    // 7. Option key peek
    var optSettings = BarSettings(showAlwaysHiddenWithOptionKey: true)
    engine.optionKeyChanged(isPressed: true, settings: optSettings)
    assertEqual(engine.state.phase, .expandedAlwaysHidden, "Option key press expands always-hidden")
    engine.optionKeyChanged(isPressed: false, settings: optSettings)
    assertEqual(engine.state.phase, .collapsed, "Option key release collapses back")

    optSettings.showAlwaysHiddenWithOptionKey = false
    engine.optionKeyChanged(isPressed: true, settings: optSettings)
    assertEqual(engine.state.phase, .collapsed, "Option key ignored when disabled")

    // 8. Auto-collapse timer and hover pause
    let timerSettings = BarSettings(displayMode: .inline, autoCollapseDelay: .seconds5)
    engine.toggleExpand(hasNotch: false, permissions: fullPerms, settings: timerSettings)
    assertEqual(engine.state.phase, .expandedInline, "Expanded inline for timer test")
    engine.tick(elapsed: 3.0, settings: timerSettings)
    assertEqual(engine.state.phase, .expandedInline, "3s < 5s stays expanded")
    engine.setHovering(true)
    engine.tick(elapsed: 10.0, settings: timerSettings)
    assertEqual(engine.state.phase, .expandedInline, "Hovering pauses auto-collapse")
    engine.setHovering(false)
    engine.tick(elapsed: 4.9, settings: timerSettings)
    assertEqual(engine.state.phase, .expandedInline, "Unhover resets elapsed timer")
    engine.tick(elapsed: 0.2, settings: timerSettings)
    assertEqual(engine.state.phase, .collapsed, "Exceeding 5s after unhover collapses")

    // 9. Manual auto-collapse never collapses on tick
    let manualSettings = BarSettings(displayMode: .inline, autoCollapseDelay: .manual)
    engine.toggleExpand(hasNotch: false, permissions: fullPerms, settings: manualSettings)
    engine.tick(elapsed: 120.0, settings: manualSettings)
    assertEqual(engine.state.phase, .expandedInline, "Manual delay does not auto-collapse")

    // 10. Screen configuration change
    engine.collapse()
    engine.toggleExpand(hasNotch: true, permissions: fullPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .expandedFloatingBar, "Starts in floating bar")
    engine.screenConfigurationChanged(hasNotch: false, permissions: fullPerms, settings: BarSettings(displayMode: .auto))
    assertEqual(engine.state.phase, .expandedInline, "Switching to unnotched screen in auto mode transitions to inline")
    engine.screenConfigurationChanged(hasNotch: true, permissions: noPerms, settings: BarSettings(displayMode: .floatingBar))
    assertEqual(engine.state.phase, .expandedFloatingBar, "Explicit floatingBar mode stays in floating bar using app icons")
}

@main
struct LumiBarSelfTestMain {
    static func main() {
        runL10nTests()
        runBarModelAndMatcherTests()
        runSpacingConfigTests()
        runSettingsStoreTests()
        runShortcutAndVersionTests()
        runLayoutEngineTests()

        print("LumiBarSelfTest: \(passedCount) passed, \(failedCount) failed")
        if failedCount > 0 {
            exit(1)
        }
    }
}
