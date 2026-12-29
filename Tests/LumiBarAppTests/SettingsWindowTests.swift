import XCTest
import LumiBarCore
@testable import LumiBar

final class SettingsWindowTests: XCTestCase {
    private func makeIsolatedStore() -> (BarSettingsStore, String) {
        let suiteName = "com.pikecode.LumiBar.SettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (BarSettingsStore(userDefaults: defaults), suiteName)
    }

    func testSettingsWindowHasThreeTabsAndSupportsLiveLanguageSwitch() {
        let (store, suiteName) = makeIsolatedStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        var settings = BarSettings()
        settings.language = .en
        store.save(settings)

        let window = SettingsWindow(
            settingsStore: store,
            permissionManager: PermissionManager(),
            spacingManager: SpacingManager(),
            launchAtLoginManager: LaunchAtLoginManager(),
            updateChecker: UpdateChecker()
        )

        XCTAssertEqual(window.tabView.tabViewItems.count, 3)
        XCTAssertEqual(window.tabView.tabViewItems[0].label, "General")
        XCTAssertEqual(window.tabView.tabViewItems[1].label, "Menu Bar Layout")
        XCTAssertEqual(window.tabView.tabViewItems[2].label, "Shortcuts & Privacy")

        settings.language = .zhHans
        store.save(settings)
        window.reloadFromState()

        XCTAssertEqual(window.tabView.tabViewItems[0].label, "通用设置")
        XCTAssertEqual(window.tabView.tabViewItems[1].label, "菜单栏布局")
        XCTAssertEqual(window.tabView.tabViewItems[2].label, "快捷键与权限")
    }

    func testSearchPaletteWindowInitializesAndFiltersItems() {
        let palette = SearchPaletteWindow()
        let items = [
            BarItemDescriptor(
                id: "1",
                ownerName: "Raycast",
                bundleIdentifier: "com.raycast.macos",
                windowID: 201,
                frameX: 500,
                frameY: 0,
                frameWidth: 24,
                frameHeight: 24,
                section: .hidden
            ),
            BarItemDescriptor(
                id: "2",
                ownerName: "Bartender",
                bundleIdentifier: "com.surteesstudios.Bartender",
                windowID: 202,
                frameX: 300,
                frameY: 0,
                frameWidth: 24,
                frameHeight: 24,
                section: .alwaysHidden
            )
        ]

        palette.show(items: items, icons: [:], language: .en, screen: nil)
        XCTAssertEqual(palette.numberOfRows(in: NSTableView()), 2)
        palette.dismissPalette()
    }

    func testSearchPaletteResignKeyInvokesOnCloseExactlyOnce() {
        let palette = SearchPaletteWindow()
        var closeCount = 0
        palette.onClose = { closeCount += 1 }

        palette.show(items: [], icons: [:], language: .en, screen: nil)
        palette.resignKey()
        XCTAssertEqual(closeCount, 1)

        // Subsequent resignKey or dismissPalette must not double-fire onClose
        palette.resignKey()
        palette.dismissPalette()
        XCTAssertEqual(closeCount, 1)
    }
}
