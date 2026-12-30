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
    private var lastExpandedHiddenX: Double?
    private var lastExpandedAlwaysHiddenX: Double?
    private var notificationBadgeText: String?
    private let notificationDotView = NSView()

    var onPhaseChanged: ((BarPhase) -> Void)?
    var onOpenSearchRequested: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?
    var onBeforeInitialCollapse: (() -> Void)?
    var floatingBarFrameProvider: (() -> NSRect?)?

    var isHiddenDividerExpanded: Bool {
        hiddenDividerItem.length <= CGFloat(BarLayoutEngine.expandedDividerLength + 10.0)
    }

    override init() {
        fatalError("Use init(engine:permissionManager:settingsProvider:)")
    }

    private static let mainAutosaveName = "com.pikecode.LumiBar.main"
    private static let hiddenAutosaveName = "com.pikecode.LumiBar.hiddenDivider"
    private static let alwaysHiddenAutosaveName = "com.pikecode.LumiBar.alwaysHiddenDivider"

    /// On macOS 26+ (MenuBarAgent), status items wider than ~50% of screen width are dropped from layout
    /// instead of pushing left-side items off-screen. Cap collapsed divider length to 45% of screen width.
    static func effectiveDividerLength(
        requested: Double,
        screenWidth: Double?,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> CGFloat {
        guard osMajorVersion >= 26, requested >= BarLayoutEngine.collapsedDividerLength else {
            return CGFloat(requested)
        }
        let width = screenWidth ?? 1440.0
        return CGFloat(max(240.0, floor(width * 0.45)))
    }

    /// Resolves the logical divider boundary X-coordinate used for section partitioning.
    /// On macOS 26+, collapsing a divider keeps hidden items at their cached pre-collapse AX X-coordinates
    /// while the divider's own window frame shifts left or off-screen, so we use the expanded boundary.
    static func resolvedDividerX(
        windowFrame: NSRect?,
        isCollapsed: Bool,
        lastExpandedX: Double?,
        mainControlMinX: Double?,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> Double? {
        if !isCollapsed, let frame = windowFrame, frame.origin.y >= 0 {
            return Double(frame.minX)
        }
        if osMajorVersion >= 26 {
            if let mainX = mainControlMinX {
                if let expandedX = lastExpandedX, expandedX < mainX - 42.0 {
                    return expandedX
                }
                return mainX
            }
            return lastExpandedX
        }
        return windowFrame.map { Double($0.minX) }
    }

    /// Pure helper aligning saved `NSStatusItem Preferred Position` values (distance from right screen edge)
    /// so `hiddenDivider` (`|`) always stays immediately to the left of `mainControl` (`<`) with no apps wedged between them.
    static func alignedDividerPositions(mainPos: Double?, hiddenPos: Double?) -> (main: Double, hidden: Double)? {
        switch (mainPos, hiddenPos) {
        case let (m?, h?):
            if h > m + 42.0 {
                // One or more apps got wedged between `|` and `[<]`: pull `[<]` left to hug `|`
                // so visible apps stay visible on the right of `[<]`.
                return (main: max(0.0, h - 1.0), hidden: h)
            } else if h <= m {
                // `|` drifted right of `[<]`: place `|` immediately left of `[<]`.
                return (main: m, hidden: m + 1.0)
            }
            return (main: m, hidden: h)
        case let (m?, nil):
            return (main: m, hidden: m + 1.0)
        case let (nil, h?):
            return (main: max(0.0, h - 1.0), hidden: h)
        case (nil, nil):
            return nil
        }
    }

    init(
        engine: BarLayoutEngine,
        permissionManager: PermissionManager,
        settingsProvider: @escaping () -> BarSettings
    ) {
        self.engine = engine
        self.permissionManager = permissionManager
        self.settingsProvider = settingsProvider

        Self.prepareAlignedPreferredPositions()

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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.ensureMainControlIsRightmost()
            self?.recordExpandedDividerPositions()
            self?.onBeforeInitialCollapse?()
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

    func recordExpandedDividerPositions() {
        let expandedThreshold = CGFloat(BarLayoutEngine.expandedDividerLength + 10.0)
        if hiddenDividerItem.length <= expandedThreshold,
           let frame = hiddenDividerItem.button?.window?.frame,
           frame.origin.y >= 0 {
            lastExpandedHiddenX = Double(frame.minX)
        }
        if alwaysHiddenDividerItem.isVisible,
           alwaysHiddenDividerItem.length <= expandedThreshold,
           let frame = alwaysHiddenDividerItem.button?.window?.frame,
           frame.origin.y >= 0 {
            lastExpandedAlwaysHiddenX = Double(frame.minX)
        }
    }

    func syncDividerWidths() {
        recordExpandedDividerPositions()
        let settings = settingsProvider()
        let widths = engine.dividerWidths
        let screenWidth = activeScreen().map { Double($0.frame.width) }
        hiddenDividerItem.length = Self.effectiveDividerLength(
            requested: widths.hiddenDividerLength,
            screenWidth: screenWidth
        )

        if settings.alwaysHiddenEnabled {
            alwaysHiddenDividerItem.isVisible = true
            alwaysHiddenDividerItem.length = Self.effectiveDividerLength(
                requested: widths.alwaysHiddenDividerLength,
                screenWidth: screenWidth
            )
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
        recordExpandedDividerPositions()
        let expandedThreshold = CGFloat(BarLayoutEngine.expandedDividerLength + 10.0)
        let mainMinX = mainControlItem.button?.window.flatMap { window -> Double? in
            window.frame.origin.y >= 0 ? Double(window.frame.minX) : nil
        }

        let hiddenX = Self.resolvedDividerX(
            windowFrame: hiddenDividerItem.button?.window?.frame,
            isCollapsed: hiddenDividerItem.length > expandedThreshold,
            lastExpandedX: lastExpandedHiddenX,
            mainControlMinX: mainMinX
        )
        let alwaysX: Double?
        if alwaysHiddenDividerItem.isVisible {
            alwaysX = Self.resolvedDividerX(
                windowFrame: alwaysHiddenDividerItem.button?.window?.frame,
                isCollapsed: alwaysHiddenDividerItem.length > expandedThreshold,
                lastExpandedX: lastExpandedAlwaysHiddenX,
                mainControlMinX: nil
            )
        } else {
            alwaysX = nil
        }
        return (hiddenX, alwaysX)
    }

    // MARK: - Private Setup

    private static func prepareAlignedPreferredPositions() {
        let defaults = UserDefaults.standard
        let mainKey = "NSStatusItem Preferred Position \(mainAutosaveName)"
        let hiddenKey = "NSStatusItem Preferred Position \(hiddenAutosaveName)"
        let legacyHiddenKey = "NSStatusItem Preferred Position Item-1"
        let legacyAlwaysKey = "NSStatusItem Preferred Position Item-2"

        let mainPos = (defaults.object(forKey: mainKey) as? NSNumber)?.doubleValue
        let hiddenPos = (defaults.object(forKey: hiddenKey) as? NSNumber)?.doubleValue
            ?? (defaults.object(forKey: legacyHiddenKey) as? NSNumber)?.doubleValue

        if let aligned = alignedDividerPositions(mainPos: mainPos, hiddenPos: hiddenPos) {
            defaults.set(aligned.main, forKey: mainKey)
            defaults.set(aligned.hidden, forKey: hiddenKey)
        }
        defaults.removeObject(forKey: legacyHiddenKey)
        defaults.removeObject(forKey: legacyAlwaysKey)
    }

    private func configureStatusItems() {
        mainControlItem.autosaveName = Self.mainAutosaveName
        hiddenDividerItem.autosaveName = Self.hiddenAutosaveName
        alwaysHiddenDividerItem.autosaveName = Self.alwaysHiddenAutosaveName
        alwaysHiddenDividerItem.isVisible = settingsProvider().alwaysHiddenEnabled

        if let button = mainControlItem.button {
            button.target = self
            button.action = #selector(handleMainButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "LumiBar"
            button.imagePosition = .imageLeading

            notificationDotView.wantsLayer = true
            notificationDotView.layer?.backgroundColor = NSColor.systemRed.cgColor
            notificationDotView.layer?.cornerRadius = 3
            notificationDotView.isHidden = true
            notificationDotView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(notificationDotView)
            NSLayoutConstraint.activate([
                notificationDotView.widthAnchor.constraint(equalToConstant: 6),
                notificationDotView.heightAnchor.constraint(equalToConstant: 6),
                notificationDotView.topAnchor.constraint(equalTo: button.topAnchor, constant: 4),
                notificationDotView.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -4)
            ])
        }

        configureDividerButton(hiddenDividerItem.button, symbol: "│", tooltip: "LumiBar Hidden Divider")
        configureDividerButton(alwaysHiddenDividerItem.button, symbol: "·", tooltip: "LumiBar Always-Hidden Divider")
    }

    private func ensureMainControlIsRightmost() {
        let defaults = UserDefaults.standard
        guard let mainX = mainControlItem.button?.window?.frame.minX,
              let hiddenX = hiddenDividerItem.button?.window?.frame.minX else {
            return
        }
        if mainX < hiddenX || mainX < 0 {
            defaults.removeObject(forKey: "NSStatusItem Preferred Position \(Self.mainAutosaveName)")
            defaults.removeObject(forKey: "NSStatusItem Preferred Position \(Self.hiddenAutosaveName)")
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

    func updateNotificationBadge(_ badgeText: String?) {
        guard notificationBadgeText != badgeText else { return }
        notificationBadgeText = badgeText
        updateMainIcon()
    }

    /// Renders LumiBar's custom vector template menu bar icon (a sleek capsule pill with three status dots
    /// matching LumiBar's app icon: outlined when collapsed, filled with knocked-out dots when expanded).
    static func makeMenuBarIcon(isExpanded: Bool) -> NSImage {
        let canvasSize = NSSize(width: 21, height: 16)
        let image = NSImage(size: canvasSize, flipped: false) { rect in
            let pillWidth: CGFloat = 18.0
            let pillHeight: CGFloat = 11.0
            let pillRect = NSRect(
                x: (rect.width - pillWidth) / 2.0,
                y: (rect.height - pillHeight) / 2.0,
                width: pillWidth,
                height: pillHeight
            )
            let pillPath = NSBezierPath(
                roundedRect: pillRect,
                xRadius: pillHeight / 2.0,
                yRadius: pillHeight / 2.0
            )

            let dotDiameter: CGFloat = 2.2
            let dotSpacing: CGFloat = 4.3
            let dotRects: [NSRect] = (-1...1).map { idx in
                let cx = pillRect.midX + CGFloat(idx) * dotSpacing
                let cy = pillRect.midY
                return NSRect(
                    x: cx - dotDiameter / 2.0,
                    y: cy - dotDiameter / 2.0,
                    width: dotDiameter,
                    height: dotDiameter
                )
            }

            if isExpanded {
                // Solid capsule with punched-out dots (using even-odd winding rule for crisp vector transparency)
                let combined = NSBezierPath()
                combined.append(pillPath)
                for dotRect in dotRects {
                    combined.append(NSBezierPath(ovalIn: dotRect))
                }
                combined.windingRule = .evenOdd
                NSColor.black.setFill()
                combined.fill()
            } else {
                // Crisp outlined capsule with three solid status dots inside
                NSColor.black.setStroke()
                pillPath.lineWidth = 1.35
                pillPath.stroke()

                NSColor.black.setFill()
                for dotRect in dotRects {
                    NSBezierPath(ovalIn: dotRect).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LumiBar"
        return image
    }

    private func updateMainIcon() {
        guard let button = mainControlItem.button else { return }
        let isExpanded = engine.state.phase != .collapsed
        button.image = Self.makeMenuBarIcon(isExpanded: isExpanded)

        if let badge = notificationBadgeText, !badge.isEmpty {
            notificationDotView.isHidden = false
            if badge == "•" {
                button.title = ""
            } else {
                button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
                button.title = " \(badge)"
            }
        } else {
            notificationDotView.isHidden = true
            button.title = ""
        }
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
                let loc = NSEvent.mouseLocation
                let hoveringFloatingBar = self.floatingBarFrameProvider?()
                    .map { NSMouseInRect(loc, $0, false) } ?? false
                let hoveringActiveArea = self.isCursorInMenuBar() || hoveringFloatingBar
                if hoveringActiveArea != self.engine.state.isHovering {
                    self.engine.setHovering(hoveringActiveArea)
                }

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

        // Group 2: Settings & Quit
        let settingsItem = makeMenuItem(
            title: L10n.text(zh: "设置...", en: "Settings...", language: lang),
            symbol: "gearshape",
            action: #selector(menuOpenSettings),
            keyEquivalent: ",",
            modifiers: [.command]
        )
        menu.addItem(settingsItem)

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
            item.keyEquivalent = shortcut.menuKeyEquivalent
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
    @objc private func menuToggleAlwaysHidden() { toggleAlwaysHidden() }
    @objc private func menuOpenSearch() { onOpenSearchRequested?() }
    @objc private func menuOpenSettings() { onOpenSettingsRequested?() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
