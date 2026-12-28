import AppKit
import LumiBarCore

/// Manages the three native NSStatusItem controls, click-outside dismissal, and optional hover-to-expand.
final class MenuBarController: NSObject {
    private let engine: BarLayoutEngine
    private let permissionManager: PermissionManager
    private let settingsProvider: () -> BarSettings

    private let mainControlItem: NSStatusItem
    private let hiddenDividerItem: NSStatusItem
    private let alwaysHiddenDividerItem: NSStatusItem

    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var outsideClickMonitor: Any?
    private var hoverMonitor: Any?
    private var hoverDwellWorkItem: DispatchWorkItem?
    private var autoCollapseTimer: Timer?
    private var screenObserver: NSObjectProtocol?

    var onPhaseChanged: ((BarPhase) -> Void)?
    var onOpenSearchRequested: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?
    var onOpenLayoutSettingsRequested: (() -> Void)?
    var onToggleDisplayModeRequested: (() -> Void)?
    var onCheckUpdatesRequested: (() -> Void)?
    var floatingBarFrameProvider: (() -> NSRect?)?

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
        updateHoverMonitor()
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
        hoverDwellWorkItem?.cancel()
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor) }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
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
        updateHoverMonitor()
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
        let settings = settingsProvider()
        let widths = engine.dividerWidths
        hiddenDividerItem.length = CGFloat(widths.hiddenDividerLength)

        if settings.alwaysHiddenEnabled {
            alwaysHiddenDividerItem.isVisible = true
            alwaysHiddenDividerItem.length = CGFloat(widths.alwaysHiddenDividerLength)
        } else {
            // Keep alwaysHiddenDivider disabled by default so icons left of hiddenDivider
            // are in `.hidden` (immediately revealed on left-click) instead of trapped in `.alwaysHidden`.
            alwaysHiddenDividerItem.isVisible = false
            alwaysHiddenDividerItem.length = CGFloat(BarLayoutEngine.expandedDividerLength)
        }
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
        let alwaysFrame = alwaysHiddenDividerItem.isVisible ? alwaysHiddenDividerItem.button?.window?.frame : nil
        return (hiddenFrame, alwaysFrame)
    }

    /// Returns `minX` of active dividers in screen coordinates.
    func dividerPositionsOnScreen() -> (hiddenX: Double?, alwaysHiddenX: Double?) {
        let hiddenX = hiddenDividerItem.button?.window.map { Double($0.frame.minX) }
        let alwaysX = alwaysHiddenDividerItem.isVisible
            ? alwaysHiddenDividerItem.button?.window.map { Double($0.frame.minX) }
            : nil
        return (hiddenX, alwaysX)
    }

    // MARK: - Private Setup

    private func configureStatusItems() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.hiddenDivider")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position com.pikecode.LumiBar.alwaysHiddenDivider")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position Item-1")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position Item-2")
        mainControlItem.autosaveName = "com.pikecode.LumiBar.main"
        alwaysHiddenDividerItem.isVisible = settingsProvider().alwaysHiddenEnabled

        if let button = mainControlItem.button {
            button.target = self
            button.action = #selector(handleMainButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "LumiBar"
        }

        configureDividerButton(hiddenDividerItem.button, symbol: "│", tooltip: "LumiBar Hidden Divider")
        configureDividerButton(alwaysHiddenDividerItem.button, symbol: "·", tooltip: "LumiBar Always-Hidden Divider")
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
        button.font = NSFont.systemFont(ofSize: 12, weight: .light)
        button.appearsDisabled = true
        button.toolTip = tooltip
        button.target = self
        button.action = #selector(handleDividerClick(_:))
        button.sendAction(on: [.rightMouseUp])
    }

    private func installMonitors() {
        let handleFlags: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            let optionPressed = event.modifierFlags.contains(.option)
            // Only trigger Option-key peek when cursor is in the top menu bar strip,
            // so normal Option typing in editors/terminals never flashes the menu bar.
            if optionPressed && !self.isCursorInMenuBar() {
                return
            }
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

    private func updateHoverMonitor() {
        let enabled = settingsProvider().expandOnHover
        if !enabled {
            hoverDwellWorkItem?.cancel()
            hoverDwellWorkItem = nil
            if let hoverMonitor {
                NSEvent.removeMonitor(hoverMonitor)
                self.hoverMonitor = nil
            }
            return
        }

        guard hoverMonitor == nil else { return }
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.handleHoverMouseMoved()
        }
    }

    private func handleHoverMouseMoved() {
        guard engine.state.phase == .collapsed else { return }
        if isCursorInMenuBar() {
            if hoverDwellWorkItem == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.engine.state.phase == .collapsed, self.isCursorInMenuBar() else { return }
                    self.hoverDwellWorkItem = nil
                    self.toggleExpand()
                }
                hoverDwellWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
            }
        } else {
            hoverDwellWorkItem?.cancel()
            hoverDwellWorkItem = nil
        }
    }

    private func isCursorInMenuBar() -> Bool {
        let loc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(loc, $0.frame, false) }) ?? NSScreen.main else {
            return false
        }
        let menuBarHeight = max(28.0, screen.frame.maxY - screen.visibleFrame.maxY + 4.0)
        return loc.y >= screen.frame.maxY - menuBarHeight
    }

    private func updateOutsideClickMonitor() {
        let shouldMonitor = engine.state.phase != .collapsed && !engine.state.isEditingDividers
        if !shouldMonitor {
            if let outsideClickMonitor {
                NSEvent.removeMonitor(outsideClickMonitor)
                self.outsideClickMonitor = nil
            }
            return
        }

        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            let loc = NSEvent.mouseLocation
            if self.isCursorInMenuBar() { return }
            if let floatingFrame = self.floatingBarFrameProvider?(),
               NSMouseInRect(loc, floatingFrame, false) {
                return
            }
            self.collapse()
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

    @objc private func handleDividerClick(_ sender: NSStatusBarButton) {
        showContextMenu()
    }

    private func applyCurrentEngineState() {
        syncDividerWidths()
        updateMainIcon()
        updateAutoCollapseTimer()
        updateOutsideClickMonitor()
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
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "LumiBar")?
            .withSymbolConfiguration(config)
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
            ? L10n.text(zh: "展开隐藏图标 (\(settings.toggleShortcut.displayString))", en: "Show Hidden Items (\(settings.toggleShortcut.displayString))", language: lang)
            : L10n.text(zh: "收起隐藏图标 (\(settings.toggleShortcut.displayString))", en: "Hide Menu Bar Items (\(settings.toggleShortcut.displayString))", language: lang)
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleExpand), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let modeTitle = settings.displayMode == .floatingBar
            ? L10n.text(zh: "切换为：普通模式（原位展开）", en: "Switch to Inline Expansion", language: lang)
            : L10n.text(zh: "切换为：聚合模式（悬浮毛玻璃条）", en: "Switch to Floating Bar Mode", language: lang)
        let modeItem = NSMenuItem(title: modeTitle, action: #selector(menuToggleDisplayMode), keyEquivalent: "")
        modeItem.target = self
        menu.addItem(modeItem)

        if settings.alwaysHiddenEnabled {
            let alwaysHiddenTitle = L10n.text(zh: "切换永久隐藏区 (⌥点击)", en: "Toggle Always-Hidden (⌥-Click)", language: lang)
            let alwaysItem = NSMenuItem(title: alwaysHiddenTitle, action: #selector(menuToggleAlwaysHidden), keyEquivalent: "")
            alwaysItem.target = self
            menu.addItem(alwaysItem)
        }

        let searchTitle = L10n.text(zh: "搜索菜单栏图标 (\(settings.searchShortcut.displayString))", en: "Search Menu Bar (\(settings.searchShortcut.displayString))", language: lang)
        let searchItem = NSMenuItem(title: searchTitle, action: #selector(menuOpenSearch), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)

        menu.addItem(.separator())

        let layoutTitle = L10n.text(zh: "菜单栏布局...", en: "Menu Bar Layout...", language: lang)
        let layoutItem = NSMenuItem(title: layoutTitle, action: #selector(menuOpenLayoutSettings), keyEquivalent: "")
        layoutItem.target = self
        menu.addItem(layoutItem)

        let settingsTitle = L10n.text(zh: "通用设置...", en: "Settings...", language: lang)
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
    @objc private func menuToggleDisplayMode() { onToggleDisplayModeRequested?() }
    @objc private func menuToggleAlwaysHidden() { toggleAlwaysHidden() }
    @objc private func menuArrangeIcons() { toggleArrangeMode() }
    @objc private func menuOpenSearch() { onOpenSearchRequested?() }
    @objc private func menuOpenLayoutSettings() { onOpenLayoutSettingsRequested?() }
    @objc private func menuOpenSettings() { onOpenSettingsRequested?() }
    @objc private func menuCheckUpdates() { onCheckUpdatesRequested?() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
