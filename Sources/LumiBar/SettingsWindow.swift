import AppKit
import LumiBarCore

/// Minimal 3-tab native Settings window (Layout & Floating Bar / Appearance & Spacing / General & Permissions).
final class SettingsWindow: NSWindow {
    private let settingsStore: BarSettingsStore
    private let permissionManager: PermissionManager
    private let spacingManager: SpacingManager
    private let launchAtLoginManager: LaunchAtLoginManager
    private let updateChecker: UpdateChecker

    var onSettingsChanged: ((BarSettings) -> Void)?
    var onSpacingApplied: ((MenuBarSpacingPreset) -> Void)?
    var onStatusMessage: ((String) -> Void)?

    let tabView = NSTabView()

    // Tab 1 controls
    private let displayModePopup = NSPopUpButton()
    private let autoCollapsePopup = NSPopUpButton()
    private let optionPeekCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let shortcutInfoLabel = NSTextField(labelWithString: "")

    // Tab 2 controls
    private let spacingPopup = NSPopUpButton()
    private let restoreSpacingButton = NSButton(title: "", target: nil, action: nil)
    private let spacingHintLabel = NSTextField(wrappingLabelWithString: "")

    // Tab 3 controls
    private let languagePopup = NSPopUpButton()
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let accessibilityStatusLabel = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton(title: "", target: nil, action: nil)
    private let screenRecordingStatusLabel = NSTextField(labelWithString: "")
    private let screenRecordingButton = NSButton(title: "", target: nil, action: nil)
    private let checkUpdatesButton = NSButton(title: "", target: nil, action: nil)
    private let versionLabel = NSTextField(labelWithString: "")

    init(
        settingsStore: BarSettingsStore,
        permissionManager: PermissionManager,
        spacingManager: SpacingManager,
        launchAtLoginManager: LaunchAtLoginManager,
        updateChecker: UpdateChecker
    ) {
        self.settingsStore = settingsStore
        self.permissionManager = permissionManager
        self.spacingManager = spacingManager
        self.launchAtLoginManager = launchAtLoginManager
        self.updateChecker = updateChecker

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 360),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        isReleasedWhenClosed = false
        center()
        setupTabs()
        reloadFromState()
    }

    func present() {
        reloadFromState()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    private func setupTabs() {
        tabView.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 360))
        root.addSubview(tabView)
        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            tabView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            tabView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            tabView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])
        contentView = root

        tabView.addTabViewItem(makeLayoutTab())
        tabView.addTabViewItem(makeSpacingTab())
        tabView.addTabViewItem(makeGeneralTab())
    }

    private func makeLayoutTab() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "layout")
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Display Mode"), displayModePopup],
            [NSTextField(labelWithString: "Auto-Collapse"), autoCollapsePopup],
            [NSGridCell.emptyContentView, optionPeekCheckbox],
            [NSTextField(labelWithString: "Shortcuts"), shortcutInfoLabel]
        ])
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        displayModePopup.target = self
        displayModePopup.action = #selector(displayModeChanged)
        autoCollapsePopup.target = self
        autoCollapsePopup.action = #selector(autoCollapseChanged)
        optionPeekCheckbox.target = self
        optionPeekCheckbox.action = #selector(optionPeekChanged)

        shortcutInfoLabel.textColor = .secondaryLabelColor
        shortcutInfoLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        item.view = wrapInContainer(grid)
        return item
    }

    private func makeSpacingTab() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "spacing")
        spacingHintLabel.textColor = .secondaryLabelColor
        spacingHintLabel.font = NSFont.systemFont(ofSize: 12)

        spacingPopup.target = self
        spacingPopup.action = #selector(spacingChanged)
        restoreSpacingButton.target = self
        restoreSpacingButton.action = #selector(restoreSpacingClicked)

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Spacing Preset"), spacingPopup],
            [NSGridCell.emptyContentView, restoreSpacingButton],
            [NSGridCell.emptyContentView, spacingHintLabel]
        ])
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        item.view = wrapInContainer(grid)
        return item
    }

    private func makeGeneralTab() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "general")

        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginChanged)
        accessibilityButton.target = self
        accessibilityButton.action = #selector(grantAccessibilityClicked)
        screenRecordingButton.target = self
        screenRecordingButton.action = #selector(grantScreenRecordingClicked)
        checkUpdatesButton.target = self
        checkUpdatesButton.action = #selector(checkUpdatesClicked)

        versionLabel.textColor = .secondaryLabelColor
        versionLabel.font = NSFont.systemFont(ofSize: 11)

        let accRow = NSStackView(views: [accessibilityStatusLabel, accessibilityButton])
        accRow.spacing = 10
        let scrRow = NSStackView(views: [screenRecordingStatusLabel, screenRecordingButton])
        scrRow.spacing = 10

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Language"), languagePopup],
            [NSGridCell.emptyContentView, launchAtLoginCheckbox],
            [NSTextField(labelWithString: "Accessibility"), accRow],
            [NSTextField(labelWithString: "Screen Recording"), scrRow],
            [NSGridCell.emptyContentView, checkUpdatesButton],
            [NSGridCell.emptyContentView, versionLabel]
        ])
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        item.view = wrapInContainer(grid)
        return item
    }

    private func wrapInContainer(_ view: NSView) -> NSView {
        let container = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            view.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20)
        ])
        return container
    }

    func reloadFromState() {
        let settings = settingsStore.load()
        let lang = settings.language
        let perms = permissionManager.currentSnapshot()

        title = L10n.text(zh: "LumiBar 设置", en: "LumiBar Settings", language: lang)

        if tabView.tabViewItems.count == 3 {
            tabView.tabViewItems[0].label = L10n.text(zh: "收纳与悬浮条", en: "Layout & Bar", language: lang)
            tabView.tabViewItems[1].label = L10n.text(zh: "外观与间距", en: "Spacing", language: lang)
            tabView.tabViewItems[2].label = L10n.text(zh: "通用与权限", en: "General", language: lang)
        }

        // Tab 1
        displayModePopup.removeAllItems()
        displayModePopup.addItems(withTitles: [
            L10n.text(zh: "自动（刘海屏悬浮条 / 外接屏原位展开）", en: "Auto (Floating on Notch / Inline on External)", language: lang),
            L10n.text(zh: "始终原位展开", en: "Always Expand Inline", language: lang),
            L10n.text(zh: "始终使用聚合悬浮条", en: "Always Use Floating Bar", language: lang)
        ])
        displayModePopup.selectItem(at: BarDisplayMode.allCases.firstIndex(of: settings.displayMode) ?? 0)

        autoCollapsePopup.removeAllItems()
        autoCollapsePopup.addItems(withTitles: [
            L10n.text(zh: "3 秒后自动收起", en: "3 seconds", language: lang),
            L10n.text(zh: "5 秒后自动收起", en: "5 seconds", language: lang),
            L10n.text(zh: "10 秒后自动收起", en: "10 seconds", language: lang),
            L10n.text(zh: "手动收起", en: "Manual only", language: lang)
        ])
        autoCollapsePopup.selectItem(at: AutoCollapseDelay.allCases.firstIndex(of: settings.autoCollapseDelay) ?? 1)

        optionPeekCheckbox.title = L10n.text(
            zh: "按住 ⌥ (Option) 临时展开永久隐藏区",
            en: "Hold ⌥ (Option) to peek Always-Hidden items",
            language: lang
        )
        optionPeekCheckbox.state = settings.showAlwaysHiddenWithOptionKey ? .on : .off

        shortcutInfoLabel.stringValue = "\(settings.toggleShortcut.displayString) Toggle  •  \(settings.searchShortcut.displayString) Search  •  \(settings.alwaysHiddenShortcut.displayString) Always-Hidden"

        // Tab 2
        spacingPopup.removeAllItems()
        spacingPopup.addItems(withTitles: [
            L10n.text(zh: "系统默认", en: "System Default", language: lang),
            L10n.text(zh: "紧凑 (6pt)", en: "Compact (6pt)", language: lang),
            L10n.text(zh: "极简超紧 (2pt)", en: "Ultra-Compact (2pt)", language: lang)
        ])
        spacingPopup.selectItem(at: MenuBarSpacingPreset.allCases.firstIndex(of: settings.spacingPreset) ?? 0)
        restoreSpacingButton.title = L10n.text(zh: "恢复系统默认间距", en: "Restore System Default", language: lang)
        spacingHintLabel.stringValue = L10n.text(
            zh: "提示：写入 NSStatusItemSpacing 后，新启动应用或重新登录系统即可全面生效，可让刘海屏多容纳 4–5 个图标。",
            en: "Note: Writes global NSStatusItemSpacing. Takes effect for newly launched apps or after re-login, freeing space for 4–5 extra icons.",
            language: lang
        )

        // Tab 3
        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: settings.language) ?? 0)

        launchAtLoginCheckbox.title = L10n.text(zh: "开机自动启动 LumiBar", en: "Launch LumiBar at Login", language: lang)
        launchAtLoginCheckbox.state = launchAtLoginManager.isEnabled ? .on : .off

        accessibilityStatusLabel.stringValue = perms.accessibilityGranted
            ? L10n.text(zh: "已授权", en: "Granted", language: lang)
            : L10n.text(zh: "未授权（可选）", en: "Not Granted (Optional)", language: lang)
        accessibilityStatusLabel.textColor = perms.accessibilityGranted ? .systemGreen : .secondaryLabelColor
        accessibilityButton.title = L10n.text(zh: "打开辅助功能设置", en: "Open Settings", language: lang)

        screenRecordingStatusLabel.stringValue = perms.screenRecordingGranted
            ? L10n.text(zh: "已授权", en: "Granted", language: lang)
            : L10n.text(zh: "未授权（悬浮条缩略图需要）", en: "Not Granted (Needed for Floating Bar)", language: lang)
        screenRecordingStatusLabel.textColor = perms.screenRecordingGranted ? .systemGreen : .secondaryLabelColor
        screenRecordingButton.title = L10n.text(zh: "授权屏幕录制", en: "Grant Access", language: lang)

        checkUpdatesButton.title = L10n.text(zh: "检查更新...", en: "Check for Updates...", language: lang)
        versionLabel.stringValue = "LumiBar v\(updateChecker.currentVersion) • MIT Open Source • pikecode/LumiBar"
    }

    // MARK: - Actions

    @objc private func displayModeChanged() {
        var settings = settingsStore.load()
        let idx = displayModePopup.indexOfSelectedItem
        if idx >= 0, idx < BarDisplayMode.allCases.count {
            settings.displayMode = BarDisplayMode.allCases[idx]
            settingsStore.save(settings)
            onSettingsChanged?(settings)
        }
    }

    @objc private func autoCollapseChanged() {
        var settings = settingsStore.load()
        let idx = autoCollapsePopup.indexOfSelectedItem
        if idx >= 0, idx < AutoCollapseDelay.allCases.count {
            settings.autoCollapseDelay = AutoCollapseDelay.allCases[idx]
            settingsStore.save(settings)
            onSettingsChanged?(settings)
        }
    }

    @objc private func optionPeekChanged() {
        var settings = settingsStore.load()
        settings.showAlwaysHiddenWithOptionKey = optionPeekCheckbox.state == .on
        settingsStore.save(settings)
        onSettingsChanged?(settings)
    }

    @objc private func spacingChanged() {
        let idx = spacingPopup.indexOfSelectedItem
        guard idx >= 0, idx < MenuBarSpacingPreset.allCases.count else { return }
        let preset = MenuBarSpacingPreset.allCases[idx]
        applySpacingPreset(preset)
    }

    @objc private func restoreSpacingClicked() {
        applySpacingPreset(.systemDefault)
        reloadFromState()
    }

    private func applySpacingPreset(_ preset: MenuBarSpacingPreset) {
        var settings = settingsStore.load()
        settings.spacingPreset = preset
        settingsStore.save(settings)
        _ = spacingManager.apply(preset: preset)
        onSettingsChanged?(settings)
        onSpacingApplied?(preset)
    }

    @objc private func languageChanged() {
        var settings = settingsStore.load()
        let idx = languagePopup.indexOfSelectedItem
        if idx >= 0, idx < AppLanguage.allCases.count {
            settings.language = AppLanguage.allCases[idx]
            settingsStore.save(settings)
            reloadFromState()
            onSettingsChanged?(settings)
        }
    }

    @objc private func launchAtLoginChanged() {
        let enabled = launchAtLoginCheckbox.state == .on
        _ = launchAtLoginManager.setEnabled(enabled)
        var settings = settingsStore.load()
        settings.launchAtLogin = enabled
        settingsStore.save(settings)
        onSettingsChanged?(settings)
    }

    @objc private func grantAccessibilityClicked() {
        _ = permissionManager.requestAccessibilityPrompt()
        permissionManager.openAccessibilitySettings()
    }

    @objc private func grantScreenRecordingClicked() {
        _ = permissionManager.requestScreenRecordingPrompt()
        permissionManager.openScreenRecordingSettings()
    }

    @objc private func checkUpdatesClicked() {
        let lang = settingsStore.load().language
        updateChecker.checkForUpdates(language: lang) { [weak self] msg in
            self?.onStatusMessage?(msg)
        }
    }
}
