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

runL10nTests()
runBarModelAndMatcherTests()
runSpacingConfigTests()
runSettingsStoreTests()
runShortcutAndVersionTests()

print("LumiBarSelfTest: \(passedCount) passed, \(failedCount) failed")
if failedCount > 0 {
    exit(1)
}
