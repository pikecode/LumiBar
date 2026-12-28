import AppKit
import LumiBarCore

/// Manages the three native NSStatusItem controls (main toggle + hidden & always-hidden dividers).
final class MenuBarController: NSObject {
    private let engine: BarLayoutEngine
    private let permissionManager: PermissionManager
    private let settingsProvider: () -> BarSettings

    private let mainControlItem: NSStatusItem
    private let hiddenDividerItem: NSStatusItem
    private let alwaysHiddenDividerItem: NSStatusItem

    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var autoCollapseTimer: Timer?
    private var screenObserver: NSObjectProtocol?

    var onPhaseChanged: ((BarPhase) -> Void)?
    var onOpenSearchRequested: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?
    var onCheckUpdatesRequested: (() -> Void)?

    override init() {
        fatalError("Use init(engine:permissionManager:settingsProvider:)")
    }

    init(
        engine: BarLayoutEngine,
        permissionManager: PermissionManager,
        settingsProvider: @escaping () -> BarSettings
    ) {
        self.engine = engine
        self.permissionManager = permissionManager
        self.settingsProvider = settingsProvider

        let statusBar = NSStatusBar.system
        self.mainControlItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        self.hiddenDividerItem = statusBar.statusItem(withLength: CGFloat(BarLayoutEngine.expandedDividerLength))
        self.alwaysHiddenDividerItem = statusBar.statusItem(withLength: CGFloat(BarLayoutEngine.expandedDividerLength))

        super.init()

        configureStatusItems()
        installMonitors()
        updateMainIcon()

        // Allow macOS to lay out the three items right-to-left before collapsing dividers,
        // so mainControlItem is guaranteed to remain visible on the right.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.ensureMainControlIsRightmost()
            self?.applyCurrentEngineState()
        }
    }

    deinit {
        autoCollapseTimer?.invalidate()
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    // MARK: - Public Controls

    func toggleExpand() {
        engine.toggleExpand(
            hasNotch: currentScreenHasNotch(),
            permissions: permissionManager.currentSnapshot(),
            settings: settingsProvider()
        )
        applyCurrentEngineState()
    }

    func toggleAlwaysHidden() {
        engine.toggleAlwaysHidden()
        applyCurrentEngineState()
    }

    func expandInlineForEditing() {
        engine.expandInlineForEditing()
        applyCurrentEngineState()
    }

    func toggleArrangeMode() {
        if engine.state.phase == .expandedAlwaysHidden {
            engine.collapse()
        } else {
            engine.expandInlineForEditing()
        }
        applyCurrentEngineState()
    }

    func collapse() {
        engine.collapse()
        applyCurrentEngineState()
    }

    func setHovering(_ hovering: Bool) {
        engine.setHovering(hovering)
    }

    func refreshScreenConfiguration() {
        engine.screenConfigurationChanged(
            hasNotch: currentScreenHasNotch(),
            permissions: permissionManager.currentSnapshot(),
            settings: settingsProvider()
        )
        applyCurrentEngineState()
    }

    /// Temporarily reveals hidden or always-hidden sections (used for click forwarding).
    func temporarilyReveal(section: BarSection) {
        switch section {
        case .visible:
            break
        case .hidden:
            hiddenDividerItem.length = CGFloat(BarLayoutEngine.expandedDividerLength)
        case .alwaysHidden:
            hiddenDividerItem.length = CGFloat(BarLayoutEngine.expandedDividerLength)
            alwaysHiddenDividerItem.length = CGFloat(BarLayoutEngine.expandedDividerLength)
        }
    }

    func syncDividerWidths() {
        let widths = engine.dividerWidths
        hiddenDividerItem.length = CGFloat(widths.hiddenDividerLength)
        alwaysHiddenDividerItem.length = CGFloat(widths.alwaysHiddenDividerLength)
    }

    func currentScreenHasNotch() -> Bool {
        let screen = mainControlItem.button?.window?.screen ?? NSScreen.main
        guard let screen else { return false }
        return screen.safeAreaInsets.top > 0 || screen.auxiliaryTopLeftArea != nil
    }

    func activeScreen() -> NSScreen? {
        mainControlItem.button?.window?.screen ?? NSScreen.main
    }

    func mainControlButtonFrameOnScreen() -> NSRect? {
        guard let button = mainControlItem.button,
              let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func dividerFramesOnScreen() -> (hiddenFrame: NSRect?, alwaysHiddenFrame: NSRect?) {
        let hiddenFrame = hiddenDividerItem.button?.window?.frame
        let alwaysFrame = alwaysHiddenDividerItem.button?.window?.frame
        return (hiddenFrame, alwaysFrame)
    }

    /// Returns `minX` of both dividers in screen coordinates.
    /// Using `minX` works identically across collapsed, expandedInline, and expandedAlwaysHidden phases
    /// because `alwaysHiddenDivider` stays compact (22pt) when collapsed.
    func dividerPositionsOnScreen() -> (hiddenX: Double?, alwaysHiddenX: Double?) {
        let hiddenX = hiddenDividerItem.button?.window.map { Double($0.frame.minX) }
        let alwaysX = alwaysHiddenDividerItem.button?.window.map { Double($0.frame.minX) }
        return (hiddenX, alwaysX)
    }

    // MARK: - Private Setup

    private func configureStatusItems() {
        // Keep autosaveName only on mainControlItem; dividers must not persist Preferred Position
        // because expanding their length to 10000 causes macOS to invert saved ordering on relaunch.
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.hiddenDivider")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.alwaysHiddenDivider")
        mainControlItem.autosaveName = "com.pikecode.LumiBar.main"

        if let button = mainControlItem.button {
            button.target = self
            button.action = #selector(handleMainButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "LumiBar"
        }

        configureDividerButton(hiddenDividerItem.button, symbol: "|", tooltip: "LumiBar Hidden Divider (⌘-drag icons)")
        configureDividerButton(alwaysHiddenDividerItem.button, symbol: "•", tooltip: "LumiBar Always-Hidden Divider (⌘-drag icons)")
    }

    private func ensureMainControlIsRightmost() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.hiddenDivider")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.alwaysHiddenDivider")

        guard let mainX = mainControlItem.button?.window?.frame.minX,
              let hiddenX = hiddenDividerItem.button?.window?.frame.minX else {
            return
        }
        if mainX < hiddenX || mainX < 0 {
            defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.main")
        }
    }

    private func configureDividerButton(_ button: NSStatusBarButton?, symbol: String, tooltip: String) {
        guard let button else { return }
        button.title = symbol
        button.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        button.appearsDisabled = true
        button.toolTip = tooltip
    }

    private func installMonitors() {
        let handleFlags: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            let optionPressed = event.modifierFlags.contains(.option)
            let previousPhase = self.engine.state.phase
            self.engine.optionKeyChanged(isPressed: optionPressed, settings: self.settingsProvider())
            if self.engine.state.phase != previousPhase {
                self.applyCurrentEngineState()
            }
        }

        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handleFlags)
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handleFlags(event)
            return event
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshScreenConfiguration()
        }
    }

    @objc private func handleMainButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleExpand()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
            return
        }

        if event.modifierFlags.contains(.option) {
            toggleAlwaysHidden()
        } else {
            toggleExpand()
        }
    }

    private func applyCurrentEngineState() {
        syncDividerWidths()
        updateMainIcon()
        updateAutoCollapseTimer()
        onPhaseChanged?(engine.state.phase)
    }

    private func updateMainIcon() {
        guard let button = mainControlItem.button else { return }
        let symbolName: String
        switch engine.state.phase {
        case .collapsed:
            symbolName = "chevron.left.circle"
        case .expandedInline, .expandedFloatingBar, .expandedAlwaysHidden:
            symbolName = "chevron.right.circle.fill"
        }
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "LumiBar")
        image?.isTemplate = true
        button.image = image
    }

    private func updateAutoCollapseTimer() {
        if engine.state.phase == .collapsed {
            autoCollapseTimer?.invalidate()
            autoCollapseTimer = nil
            return
        }

        if autoCollapseTimer == nil {
            autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                guard let self else { return }
                let previousPhase = self.engine.state.phase
                self.engine.tick(elapsed: 0.5, settings: self.settingsProvider())
                if self.engine.state.phase != previousPhase {
                    self.applyCurrentEngineState()
                }
            }
        }
    }

    // MARK: - Context Menu

    private func showContextMenu() {
        let settings = settingsProvider()
        let lang = settings.language
        let menu = NSMenu()

        let isCollapsed = engine.state.phase == .collapsed
        let toggleTitle = isCollapsed
            ? L10n.text(zh: "展开隐藏图标", en: "Show Hidden Items", language: lang)
            : L10n.text(zh: "收起隐藏图标", en: "Hide Menu Bar Items", language: lang)
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleExpand), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let alwaysHiddenTitle = L10n.text(zh: "切换永久隐藏区 (⌥点击)", en: "Toggle Always-Hidden (⌥-Click)", language: lang)
        let alwaysItem = NSMenuItem(title: alwaysHiddenTitle, action: #selector(menuToggleAlwaysHidden), keyEquivalent: "")
        alwaysItem.target = self
        menu.addItem(alwaysItem)

        let arrangeTitle = L10n.text(zh: "调整图标分区（显示 | • 分隔符）", en: "Arrange Icons (Show | • Dividers)", language: lang)
        let arrangeItem = NSMenuItem(title: arrangeTitle, action: #selector(menuArrangeIcons), keyEquivalent: "")
        arrangeItem.target = self
        menu.addItem(arrangeItem)

        let searchTitle = L10n.text(zh: "搜索隐藏图标...", en: "Search Hidden Items...", language: lang)
        let searchItem = NSMenuItem(title: searchTitle, action: #selector(menuOpenSearch), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)

        menu.addItem(.separator())

        let settingsTitle = L10n.text(zh: "设置...", en: "Settings...", language: lang)
        let settingsItem = NSMenuItem(title: settingsTitle, action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateTitle = L10n.text(zh: "检查更新...", en: "Check for Updates...", language: lang)
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(menuCheckUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let quitTitle = L10n.text(zh: "退出 LumiBar", en: "Quit LumiBar", language: lang)
        let quitItem = NSMenuItem(title: quitTitle, action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        mainControlItem.menu = menu
        mainControlItem.button?.performClick(nil)
        mainControlItem.menu = nil
    }

    @objc private func menuToggleExpand() { toggleExpand() }
    @objc private func menuToggleAlwaysHidden() { toggleAlwaysHidden() }
    @objc private func menuArrangeIcons() { toggleArrangeMode() }
    @objc private func menuOpenSearch() { onOpenSearchRequested?() }
    @objc private func menuOpenSettings() { onOpenSettingsRequested?() }
    @objc private func menuCheckUpdates() { onCheckUpdatesRequested?() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
