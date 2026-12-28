import AppKit
import LumiBarCore

/// Application coordinator wiring core state, dividers, permissions, hotkeys, and UI panels.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = BarSettingsStore()
    private let engine = BarLayoutEngine()
    private let permissionManager = PermissionManager()
    private let hotkeyManager = GlobalHotkeyManager()
    private let toast = FloatingHUDToast()

    private var menuBarController: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfDuplicateInstance() {
            return
        }

        NSApp.setActivationPolicy(.accessory)

        let controller = MenuBarController(
            engine: engine,
            permissionManager: permissionManager,
            settingsProvider: { [weak self] in
                self?.settingsStore.load() ?? BarSettings()
            }
        )
        self.menuBarController = controller

        wireCallbacks(controller: controller)
        registerHotkeys()
    }

    private func wireCallbacks(controller: MenuBarController) {
        controller.onOpenSearchRequested = { [weak self] in
            guard let self else { return }
            let lang = self.settingsStore.load().language
            self.toast.show(message: L10n.text(zh: "搜索面板将在 Batch 5 启用", en: "Search palette coming in Batch 5", language: lang))
        }

        controller.onOpenSettingsRequested = { [weak self] in
            guard let self else { return }
            let lang = self.settingsStore.load().language
            self.toast.show(message: L10n.text(zh: "设置窗口将在 Batch 5 启用", en: "Settings window coming in Batch 5", language: lang))
        }

        controller.onCheckUpdatesRequested = { [weak self] in
            guard let self else { return }
            let lang = self.settingsStore.load().language
            self.toast.show(message: L10n.text(zh: "更新检查将在 Batch 5 启用", en: "Update checker coming in Batch 5", language: lang))
        }

        hotkeyManager.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleExpand:
                self.menuBarController?.toggleExpand()
            case .openSearch:
                self.menuBarController?.onOpenSearchRequested?()
            case .toggleAlwaysHidden:
                self.menuBarController?.toggleAlwaysHidden()
            }
        }

        hotkeyManager.onConflict = { [weak self] _, shortcut in
            guard let self else { return }
            let lang = self.settingsStore.load().language
            let msg = L10n.text(
                zh: "快捷键 \(shortcut.displayString) 已被其他应用占用",
                en: "Shortcut \(shortcut.displayString) is already in use",
                language: lang
            )
            self.toast.show(message: msg)
        }
    }

    private func registerHotkeys() {
        hotkeyManager.register(settings: settingsStore.load())
    }

    private func terminateIfDuplicateInstance() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        let currentPID = ProcessInfo.processInfo.processIdentifier
        if let existing = running.first(where: { $0.processIdentifier != currentPID }) {
            existing.activate(options: [])
            NSApp.terminate(nil)
            return true
        }
        return false
    }
}
