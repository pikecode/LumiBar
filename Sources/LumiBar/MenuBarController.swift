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
    var onSelectDisplayModeRequested: ((BarDisplayMode) -> Void)?
    var onSelectSpacingPresetRequested: ((MenuBarSpacingPreset) -> Void)?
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
        menu.minimumWidth = 236

        // Compact brand & live status header
        let headerItem = NSMenuItem()
        headerItem.view = makeMenuHeaderView(settings: settings, lang: lang)
        menu.addItem(headerItem)
        menu.addItem(.separator())

        // Group 1: Primary Actions
        let isCollapsed = engine.state.phase == .collapsed
        let toggleTitle = isCollapsed
            ? L10n.text(zh: "展开隐藏图标", en: "Show Hidden Items", language: lang)
            : L10n.text(zh: "收起隐藏图标", en: "Hide Menu Bar Items", language: lang)
        let toggleItem = makeMenuItem(
            title: toggleTitle,
            symbol: isCollapsed ? "chevron.left.circle" : "chevron.right.circle.fill",
            action: #selector(menuToggleExpand),
            shortcut: settings.toggleShortcut
        )
        menu.addItem(toggleItem)

        let searchItem = makeMenuItem(
            title: L10n.text(zh: "搜索菜单栏图标...", en: "Search Menu Bar...", language: lang),
            symbol: "magnifyingglass",
            action: #selector(menuOpenSearch),
            shortcut: settings.searchShortcut
        )
        menu.addItem(searchItem)

        if settings.alwaysHiddenEnabled {
            let alwaysItem = makeMenuItem(
                title: L10n.text(zh: "切换永久隐藏区", en: "Toggle Always-Hidden", language: lang),
                symbol: "eye.slash",
                action: #selector(menuToggleAlwaysHidden),
                shortcut: settings.alwaysHiddenShortcut
            )
            menu.addItem(alwaysItem)
        }

        menu.addItem(.separator())

        // Group 2: Display Mode & Spacing Submenus
        let modeParent = makeMenuItem(
            title: L10n.text(zh: "展开模式", en: "Display Mode", language: lang),
            symbol: "macwindow.on.rectangle",
            action: nil
        )
        let modeSubmenu = NSMenu()
        let modeSpecs: [(BarDisplayMode, String, String, String)] = [
            (.auto, "sparkles", "自动（刘海屏悬浮条）", "Auto (Notch Floating)"),
            (.inline, "menubar.rectangle", "原位展开", "Inline Expansion"),
            (.floatingBar, "rectangle.topthird.inset.filled", "聚合悬浮条", "Floating Bar")
        ]
        for (idx, spec) in modeSpecs.enumerated() {
            let sub = makeMenuItem(
                title: L10n.text(zh: spec.2, en: spec.3, language: lang),
                symbol: spec.1,
                action: #selector(menuSelectDisplayMode(_:))
            )
            sub.tag = idx
            sub.state = (settings.displayMode == spec.0) ? .on : .off
            modeSubmenu.addItem(sub)
        }
        modeParent.submenu = modeSubmenu
        menu.addItem(modeParent)

        let spacingParent = makeMenuItem(
            title: L10n.text(zh: "图标间距", en: "Icon Spacing", language: lang),
            symbol: "arrow.left.and.right.square",
            action: nil
        )
        let spacingSubmenu = NSMenu()
        let spacingSpecs: [(MenuBarSpacingPreset, String, String)] = [
            (.systemDefault, "系统默认", "System Default"),
            (.compact, "紧凑 (6pt)", "Compact (6pt)"),
            (.ultraCompact, "极简超紧 (2pt)", "Ultra-Compact (2pt)")
        ]
        for (idx, spec) in spacingSpecs.enumerated() {
            let sub = makeMenuItem(
                title: L10n.text(zh: spec.1, en: spec.2, language: lang),
                symbol: nil,
                action: #selector(menuSelectSpacingPreset(_:))
            )
            sub.tag = idx
            sub.state = (settings.spacingPreset == spec.0) ? .on : .off
            spacingSubmenu.addItem(sub)
        }
        spacingParent.submenu = spacingSubmenu
        menu.addItem(spacingParent)

        menu.addItem(.separator())

        // Group 3: Layout, Preferences & Updates
        menu.addItem(makeMenuItem(
            title: L10n.text(zh: "菜单栏布局...", en: "Menu Bar Layout...", language: lang),
            symbol: "slider.horizontal.3",
            action: #selector(menuOpenLayoutSettings)
        ))

        let settingsItem = makeMenuItem(
            title: L10n.text(zh: "通用设置...", en: "Settings...", language: lang),
            symbol: "gearshape",
            action: #selector(menuOpenSettings),
            keyEquivalent: ",",
            modifiers: [.command]
        )
        menu.addItem(settingsItem)

        menu.addItem(makeMenuItem(
            title: L10n.text(zh: "检查更新...", en: "Check for Updates...", language: lang),
            symbol: "arrow.triangle.2.circlepath",
            action: #selector(menuCheckUpdates)
        ))

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(
            title: L10n.text(zh: "退出 LumiBar", en: "Quit LumiBar", language: lang),
            symbol: "power",
            action: #selector(menuQuit),
            keyEquivalent: "q",
            modifiers: [.command]
        ))

        mainControlItem.menu = menu
        mainControlItem.button?.performClick(nil)
        mainControlItem.menu = nil
    }

    private func makeMenuHeaderView(settings: BarSettings, lang: AppLanguage) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 236, height: 34))

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "LumiBar")
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let statusText: String
        let statusTint: NSColor
        switch engine.state.phase {
        case .collapsed:
            statusText = L10n.text(zh: "已收起", en: "Hidden", language: lang)
            statusTint = .secondaryLabelColor
        case .expandedFloatingBar:
            statusText = L10n.text(zh: "悬浮条", en: "Floating", language: lang)
            statusTint = .controlAccentColor
        case .expandedInline:
            statusText = L10n.text(zh: "已展开", en: "Expanded", language: lang)
            statusTint = .controlAccentColor
        case .expandedAlwaysHidden:
            statusText = L10n.text(zh: "全部展开", en: "All Shown", language: lang)
            statusTint = .systemOrange
        }

        let badge = NSView()
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 8
        badge.layer?.backgroundColor = statusTint.withAlphaComponent(0.14).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        let badgeLabel = NSTextField(labelWithString: statusText)
        badgeLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        badgeLabel.textColor = statusTint
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(badgeLabel)

        container.addSubview(iconView)
        container.addSubview(titleLabel)
        container.addSubview(badge)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            badge.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            badge.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            badge.heightAnchor.constraint(equalToConstant: 18),

            badgeLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 7),
            badgeLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -7),
            badgeLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])

        return container
    }

    private func makeMenuItem(
        title: String,
        symbol: String?,
        action: Selector?,
        shortcut: ShortcutModel? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        if !modifiers.isEmpty {
            item.keyEquivalentModifierMask = modifiers
        }
        if let shortcut {
            item.keyEquivalent = ShortcutModel.keyLabel(for: shortcut.keyCode).lowercased()
            var flags: NSEvent.ModifierFlags = []
            if (shortcut.modifiers & ShortcutModel.cmdKeyMask) != 0 { flags.insert(.command) }
            if (shortcut.modifiers & ShortcutModel.shiftKeyMask) != 0 { flags.insert(.shift) }
            if (shortcut.modifiers & ShortcutModel.optionKeyMask) != 0 { flags.insert(.option) }
            if (shortcut.modifiers & ShortcutModel.controlKeyMask) != 0 { flags.insert(.control) }
            item.keyEquivalentModifierMask = flags
        }
        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            img?.isTemplate = true
            item.image = img
        }
        return item
    }

    @objc private func menuToggleExpand() { toggleExpand() }
    @objc private func menuSelectDisplayMode(_ sender: NSMenuItem) {
        let modes = BarDisplayMode.allCases
        if sender.tag >= 0, sender.tag < modes.count {
            onSelectDisplayModeRequested?(modes[sender.tag])
        }
    }
    @objc private func menuSelectSpacingPreset(_ sender: NSMenuItem) {
        let presets = MenuBarSpacingPreset.allCases
        if sender.tag >= 0, sender.tag < presets.count {
            onSelectSpacingPresetRequested?(presets[sender.tag])
        }
    }
    @objc private func menuToggleAlwaysHidden() { toggleAlwaysHidden() }
    @objc private func menuArrangeIcons() { toggleArrangeMode() }
    @objc private func menuOpenSearch() { onOpenSearchRequested?() }
    @objc private func menuOpenLayoutSettings() { onOpenLayoutSettingsRequested?() }
    @objc private func menuOpenSettings() { onOpenSettingsRequested?() }
    @objc private func menuCheckUpdates() { onCheckUpdatesRequested?() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
