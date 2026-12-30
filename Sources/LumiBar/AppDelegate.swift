import AppKit
import LumiBarCore

/// Application coordinator wiring core state, dividers, permissions, hotkeys, and UI panels.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = BarSettingsStore()
    private let engine = BarLayoutEngine()
    private let permissionManager = PermissionManager()
    private let hotkeyManager = GlobalHotkeyManager()
    private let toast = FloatingHUDToast()
    private let scanner = MenuBarItemScanner()
    private let capturer = MenuBarIconCapturer()
    private let clickForwarder = ClickForwarder()
    private let floatingBarPanel = FloatingBarPanel()
    private let searchPalette = SearchPaletteWindow()
    private let spacingManager = SpacingManager()
    private let launchAtLoginManager = LaunchAtLoginManager()
    private let updateChecker = UpdateChecker()
    private let layoutMover = MenuBarLayoutMover()
    private let dockBadgeMonitor = DockBadgeMonitor()

    private var menuBarController: MenuBarController?
    private var settingsWindow: SettingsWindow?
    private var needsAXCacheRefresh = false
    private var lastExpandedAXScanDate: Date = .distantPast
    private var appLaunchObserver: NSObjectProtocol?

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

        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 {
            appLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.needsAXCacheRefresh = true
            }
        }

        wireCallbacks(controller: controller)
        registerHotkeys()

        dockBadgeMonitor.hiddenItemsProvider = { [weak self] in
            self?.scanner.currentHiddenItemsSnapshot() ?? []
        }
        dockBadgeMonitor.onSummaryChanged = { [weak self] summary in
            self?.menuBarController?.updateNotificationBadge(summary.menuBarBadgeText)
        }
        syncDockBadgeMonitoring()
    }

    private func syncDockBadgeMonitoring() {
        if settingsStore.load().monitorHiddenAppBadges {
            dockBadgeMonitor.start()
        } else {
            dockBadgeMonitor.stop()
            menuBarController?.updateNotificationBadge(nil)
        }
    }

    deinit {
        dockBadgeMonitor.stop()
        if let appLaunchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appLaunchObserver)
        }
    }

    private func wireCallbacks(controller: MenuBarController) {
        controller.onPhaseChanged = { [weak self] phase in
            self?.handlePhaseChange(phase)
        }

        controller.onBeforeInitialCollapse = { [weak self] in
            guard let self else { return }
            let dividers = controller.dividerPositionsOnScreen()
            _ = self.scanner.scanItems(
                hiddenDividerX: dividers.hiddenX,
                alwaysHiddenDividerX: dividers.alwaysHiddenX,
                screen: controller.activeScreen(),
                isExpandedLayout: true
            )
            self.needsAXCacheRefresh = false
            self.lastExpandedAXScanDate = Date()
            if self.settingsStore.load().monitorHiddenAppBadges {
                self.dockBadgeMonitor.refreshNow()
            }
        }

        controller.floatingBarFrameProvider = { [weak self] in
            guard let self, self.floatingBarPanel.isVisible else { return nil }
            return self.floatingBarPanel.frame
        }

        floatingBarPanel.onHoverChanged = { [weak self] hovering in
            self?.menuBarController?.setHovering(hovering)
        }

        floatingBarPanel.onOpenLayoutSettings = { [weak self] in
            self?.menuBarController?.collapse()
            self?.presentSettingsWindow(selectingPane: 1)
        }

        floatingBarPanel.onOpenSearch = { [weak self] in
            self?.menuBarController?.collapse()
            self?.presentSearchPalette()
        }

        floatingBarPanel.onMoveToVisible = { [weak self] item in
            guard let self else { return }
            self.moveMenuBarItem(item, to: .visible) { _ in }
        }

        floatingBarPanel.onItemClicked = { [weak self] item in
            guard let self, let controller = self.menuBarController else { return }
            controller.collapse()
            let screenMinX = Double(controller.activeScreen()?.frame.minX ?? 0)
            self.clickForwarder.triggerItem(
                item,
                screenMinX: screenMinX,
                temporarilyReveal: { section in
                    controller.temporarilyReveal(section: section)
                },
                restoreDividers: { [weak self] in
                    guard self?.engine.state.phase == .collapsed else { return }
                    controller.syncDividerWidths()
                }
            )
        }

        controller.onOpenSearchRequested = { [weak self] in
            self?.presentSearchPalette()
        }

        controller.onOpenSettingsRequested = { [weak self] in
            self?.presentSettingsWindow()
        }

        searchPalette.onSelectItem = { [weak self] item in
            guard let self, let controller = self.menuBarController else { return }
            self.engine.closeSearch()
            let screenMinX = Double(controller.activeScreen()?.frame.minX ?? 0)
            self.clickForwarder.triggerItem(
                item,
                screenMinX: screenMinX,
                temporarilyReveal: { section in
                    controller.temporarilyReveal(section: section)
                },
                restoreDividers: { [weak self] in
                    guard self?.engine.state.phase == .collapsed else { return }
                    controller.syncDividerWidths()
                }
            )
        }

        searchPalette.onClose = { [weak self] in
            self?.engine.closeSearch()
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

    private func handlePhaseChange(_ phase: BarPhase) {
        if phase == .expandedFloatingBar {
            presentFloatingBar()
        } else {
            floatingBarPanel.hideBar()
        }
    }

    private func scanItemsRefreshingIfNeeded(
        forceReveal: Bool,
        completion: @escaping ([BarItemDescriptor]) -> Void
    ) {
        guard let controller = menuBarController else {
            completion([])
            return
        }
        let screen = controller.activeScreen()
        let isMacOS26Plus = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        let recentlyScanned = Date().timeIntervalSince(lastExpandedAXScanDate) < 0.8 && !needsAXCacheRefresh
        let shouldBriefReveal = isMacOS26Plus
            && permissionManager.isAccessibilityGranted()
            && !controller.isHiddenDividerExpanded
            && ((forceReveal && !recentlyScanned) || needsAXCacheRefresh || !scanner.hasCachedHiddenAXItems)

        if shouldBriefReveal {
            controller.temporarilyReveal(section: .alwaysHidden)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self else {
                    completion([])
                    return
                }
                controller.recordExpandedDividerPositions()
                let dividers = controller.dividerPositionsOnScreen()
                let items = self.scanner.scanItems(
                    hiddenDividerX: dividers.hiddenX,
                    alwaysHiddenDividerX: dividers.alwaysHiddenX,
                    screen: screen,
                    isExpandedLayout: true
                )
                self.needsAXCacheRefresh = false
                self.lastExpandedAXScanDate = Date()
                controller.syncDividerWidths()
                completion(items)
            }
        } else {
            let expanded = controller.isHiddenDividerExpanded
            let dividers = controller.dividerPositionsOnScreen()
            let items = scanner.scanItems(
                hiddenDividerX: dividers.hiddenX,
                alwaysHiddenDividerX: dividers.alwaysHiddenX,
                screen: screen,
                isExpandedLayout: expanded
            )
            if expanded {
                needsAXCacheRefresh = false
                lastExpandedAXScanDate = Date()
            }
            completion(items)
        }
    }

    private func presentFloatingBar() {
        guard let controller = menuBarController else { return }
        let screen = controller.activeScreen()
        let anchorRect = controller.mainControlButtonFrameOnScreen()
        let settings = settingsStore.load()
        let language = settings.language
        let style = settings.floatingBarStyle
        let canCapture = permissionManager.isScreenRecordingGranted()

        scanItemsRefreshingIfNeeded(forceReveal: false) { [weak self] allItems in
            guard let self, self.engine.state.phase == .expandedFloatingBar else { return }
            let hiddenItems = allItems.filter { $0.section == .hidden }
            let badgeMap: [String: String] = settings.monitorHiddenAppBadges
                ? self.dockBadgeMonitor.refreshNow().perItemID
                : [:]
            Task { @MainActor [weak self] in
                guard let self else { return }
                let icons = canCapture ? await self.capturer.captureIcons(for: hiddenItems) : [:]
                guard self.engine.state.phase == .expandedFloatingBar else { return }
                self.floatingBarPanel.show(
                    items: hiddenItems,
                    icons: icons,
                    screen: screen,
                    anchorRect: anchorRect,
                    language: language,
                    style: style,
                    badges: badgeMap
                )
            }
        }
    }

    private func presentSearchPalette() {
        guard let controller = menuBarController else { return }
        if engine.state.isSearchOpen && searchPalette.isVisible {
            searchPalette.dismissPalette()
            return
        }
        engine.openSearch()
        let screen = controller.activeScreen()
        let language = settingsStore.load().language
        let canCapture = permissionManager.isScreenRecordingGranted()

        scanItemsRefreshingIfNeeded(forceReveal: false) { [weak self] allItems in
            guard let self, self.engine.state.isSearchOpen else { return }
            Task { @MainActor [weak self] in
                guard let self, self.engine.state.isSearchOpen else { return }
                let icons = canCapture ? await self.capturer.captureIcons(for: allItems) : [:]
                self.searchPalette.show(items: allItems, icons: icons, language: language, screen: screen)
            }
        }
    }

    private func presentSettingsWindow(selectingPane: Int? = nil) {
        if settingsWindow == nil {
            let window = SettingsWindow(
                settingsStore: settingsStore,
                permissionManager: permissionManager,
                spacingManager: spacingManager,
                launchAtLoginManager: launchAtLoginManager,
                updateChecker: updateChecker
            )
            window.onSettingsChanged = { [weak self] settings in
                self?.hotkeyManager.register(settings: settings)
                self?.menuBarController?.refreshScreenConfiguration()
                self?.syncDockBadgeMonitoring()
            }
            window.onSpacingApplied = { [weak self] _ in
                guard let self else { return }
                let lang = self.settingsStore.load().language
                let msg = L10n.text(
                    zh: "已应用间距预设（重新登录或重启菜单栏应用后全面生效）",
                    en: "Spacing applied (takes full effect for new apps or after re-login)",
                    language: lang
                )
                self.toast.show(message: msg, duration: 2.5)
            }
            window.onStatusMessage = { [weak self] msg in
                self?.toast.show(message: msg)
            }
            window.onToggleArrangeMode = { [weak self] in
                self?.menuBarController?.toggleArrangeMode()
            }
            window.onRequestMenuBarItems = { [weak self] completion in
                guard let self else {
                    completion([], [:])
                    return
                }
                self.scanItemsRefreshingIfNeeded(forceReveal: true) { [weak self] items in
                    guard let self else {
                        completion([], [:])
                        return
                    }
                    let canCapture = self.permissionManager.isScreenRecordingGranted()
                    Task { @MainActor in
                        let icons = canCapture ? await self.capturer.captureIcons(for: items) : [:]
                        completion(items, icons)
                    }
                }
            }
            window.onMoveMenuBarItem = { [weak self] item, targetSection, completion in
                self?.moveMenuBarItem(item, to: targetSection, completion: completion)
            }
            window.onReorderMenuBarItem = { [weak self] sourceItem, anchorItem, placeBefore, completion in
                self?.reorderMenuBarItem(
                    sourceItem,
                    relativeTo: anchorItem,
                    placeBefore: placeBefore,
                    completion: completion
                )
            }
            self.settingsWindow = window
        }
        settingsWindow?.present(selectingPane: selectingPane)
    }

    private func moveMenuBarItem(
        _ item: BarItemDescriptor,
        to targetSection: BarSection,
        completion: @escaping (Bool) -> Void
    ) {
        guard let controller = menuBarController else {
            completion(false)
            return
        }
        let lang = settingsStore.load().language
        if !permissionManager.isAccessibilityGranted() {
            toast.show(
                message: L10n.text(
                    zh: "尚未授权「辅助功能」，无法自动移动图标（请点击上方授权按钮）",
                    en: "Grant Accessibility first to move icons automatically",
                    language: lang
                ),
                duration: 2.8
            )
            completion(false)
            return
        }
        if targetSection == .alwaysHidden {
            var settings = settingsStore.load()
            if !settings.alwaysHiddenEnabled {
                settings.alwaysHiddenEnabled = true
                settingsStore.save(settings)
            }
        }
        controller.expandInlineForEditing()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            let frames = controller.dividerFramesOnScreen()
            guard let hiddenFrame = frames.hiddenFrame else {
                controller.collapse()
                completion(false)
                return
            }
            self.layoutMover.moveItem(
                windowID: item.windowID,
                to: targetSection,
                hiddenDividerFrame: hiddenFrame,
                alwaysHiddenDividerFrame: frames.alwaysHiddenFrame,
                mainControlFrame: controller.mainControlButtonFrameOnScreen(),
                screenFrame: controller.activeScreen()?.frame
            ) { success in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    controller.recordExpandedDividerPositions()
                    let updatedDividers = controller.dividerPositionsOnScreen()
                    _ = self.scanner.scanItems(
                        hiddenDividerX: updatedDividers.hiddenX,
                        alwaysHiddenDividerX: updatedDividers.alwaysHiddenX,
                        screen: controller.activeScreen(),
                        isExpandedLayout: true
                    )
                    self.needsAXCacheRefresh = false
                    self.lastExpandedAXScanDate = Date()
                    if self.settingsStore.load().monitorHiddenAppBadges {
                        self.dockBadgeMonitor.refreshNow()
                    }
                    controller.collapse()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        completion(success)
                    }
                }
            }
        }
    }

    private func reorderMenuBarItem(
        _ sourceItem: BarItemDescriptor,
        relativeTo anchorItem: BarItemDescriptor,
        placeBefore: Bool,
        completion: @escaping (Bool) -> Void
    ) {
        guard let controller = menuBarController else {
            completion(false)
            return
        }
        let lang = settingsStore.load().language
        if !permissionManager.isAccessibilityGranted() {
            toast.show(
                message: L10n.text(
                    zh: "尚未授权「辅助功能」，无法拖拽排序（请点击上方授权按钮）",
                    en: "Grant Accessibility first to reorder icons by dragging",
                    language: lang
                ),
                duration: 2.8
            )
            completion(false)
            return
        }
        controller.expandInlineForEditing()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            self.layoutMover.reorderItem(
                windowID: sourceItem.windowID,
                relativeTo: anchorItem.windowID,
                placeBefore: placeBefore,
                screenFrame: controller.activeScreen()?.frame
            ) { success in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    controller.recordExpandedDividerPositions()
                    let updatedDividers = controller.dividerPositionsOnScreen()
                    _ = self.scanner.scanItems(
                        hiddenDividerX: updatedDividers.hiddenX,
                        alwaysHiddenDividerX: updatedDividers.alwaysHiddenX,
                        screen: controller.activeScreen(),
                        isExpandedLayout: true
                    )
                    self.needsAXCacheRefresh = false
                    self.lastExpandedAXScanDate = Date()
                    if self.settingsStore.load().monitorHiddenAppBadges {
                        self.dockBadgeMonitor.refreshNow()
                    }
                    controller.collapse()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if !success {
                            let name = sourceItem.displayName(language: lang)
                            self.toast.show(
                                message: L10n.text(
                                    zh: "未能移动「\(name)」（菜单栏空间不足时可先调为紧凑间距或按住 ⌘ 手动拖动）",
                                    en: "Could not reorder \"\(name)\" (try Compact spacing or ⌘-drag in the menu bar)",
                                    language: lang
                                ),
                                duration: 3.0
                            )
                        }
                        completion(success)
                    }
                }
            }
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
