import AppKit
import LumiBarCore

/// Craft-grade macOS Sonoma/Sequoia Settings window with custom-padded vibrancy sidebar,
/// Apple-style 24x24 SF Symbol row badges, inset grouped cards, and filterable layout manager.
final class SettingsWindow: NSWindow, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let settingsStore: BarSettingsStore
    private let permissionManager: PermissionManager
    private let spacingManager: SpacingManager
    private let launchAtLoginManager: LaunchAtLoginManager
    private let updateChecker: UpdateChecker

    var onSettingsChanged: ((BarSettings) -> Void)?
    var onSpacingApplied: ((MenuBarSpacingPreset) -> Void)?
    var onStatusMessage: ((String) -> Void)?
    var onRequestMenuBarItems: ((@escaping ([BarItemDescriptor], [String: NSImage]) -> Void) -> Void)?
    var onMoveMenuBarItem: ((BarItemDescriptor, BarSection, @escaping (Bool) -> Void) -> Void)?
    var onReorderMenuBarItem: ((BarItemDescriptor, BarItemDescriptor, Bool, @escaping (Bool) -> Void) -> Void)?
    var onToggleArrangeMode: (() -> Void)?

    private static let layoutRowPasteboardType = NSPasteboard.PasteboardType("com.pikecode.LumiBar.layoutRow")

    let tabView = NSTabView()
    private var activationObserver: NSObjectProtocol?
    private var permissionPollTimer: Timer?
    private var lastPermissionSnapshot: PermissionSnapshot?

    // Sidebar controls
    private let sidebarButtons: [SidebarRowButton]
    private let sidebarVersionPill = NSTextField(labelWithString: "")
    private let sidebarUpdateButton = ActionPillButton(symbolName: "arrow.triangle.2.circlepath", style: .subtle, height: 30)

    // Pane 0: General
    private let generalHeaderLabel = NSTextField(labelWithString: "")
    private let generalSubheaderLabel = NSTextField(labelWithString: "")
    private let behaviorSectionTitle = NSTextField(labelWithString: "")
    private let launchTitleLabel = NSTextField(labelWithString: "")
    private let launchSubtitleLabel = NSTextField(labelWithString: "")
    private let launchSwitch = NSSwitch()

    private let displayModeTitleLabel = NSTextField(labelWithString: "")
    private let displayModeSubtitleLabel = NSTextField(labelWithString: "")
    private let displayModeTabs = ModernSegmentedTabs(count: 3, height: 28)

    private let floatingStyleTitleLabel = NSTextField(labelWithString: "")
    private let floatingStyleSubtitleLabel = NSTextField(labelWithString: "")
    private let floatingStyleTabs = ModernSegmentedTabs(count: 2, height: 28)

    private let hoverTitleLabel = NSTextField(labelWithString: "")
    private let hoverSubtitleLabel = NSTextField(labelWithString: "")
    private let hoverSwitch = NSSwitch()

    private let autoCollapseTitleLabel = NSTextField(labelWithString: "")
    private let autoCollapsePopup = NSPopUpButton()

    private let optionPeekTitleLabel = NSTextField(labelWithString: "")
    private let optionPeekSubtitleLabel = NSTextField(labelWithString: "")
    private let optionPeekSwitch = NSSwitch()

    private let badgeMonitorTitleLabel = NSTextField(labelWithString: "")
    private let badgeMonitorSubtitleLabel = NSTextField(labelWithString: "")
    private let badgeMonitorSwitch = NSSwitch()

    private let appearanceSectionTitle = NSTextField(labelWithString: "")
    private let spacingTitleLabel = NSTextField(labelWithString: "")
    private let spacingSubtitleLabel = NSTextField(labelWithString: "")
    private let spacingTabs = ModernSegmentedTabs(count: 3, height: 28)
    private let languageTitleLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton()

    // Pane 1: Menu Bar Layout
    private let layoutHeaderLabel = NSTextField(labelWithString: "")
    private let layoutSubheaderLabel = NSTextField(labelWithString: "")
    private let layoutSearchField = NSSearchField()
    private let layoutFilterTabs = ModernSegmentedTabs(count: 4, height: 30)
    private let layoutBannerBox = AppearanceSurfaceView()
    private let layoutBannerLabel = NSTextField(wrappingLabelWithString: "")
    private let layoutBannerButton = ActionPillButton(symbolName: "lock.open.fill", style: .warning, height: 26)
    private var layoutBannerHeightConstraint: NSLayoutConstraint?
    private var layoutBannerTopConstraint: NSLayoutConstraint?
    private let layoutTableView = NSTableView()
    private let layoutScrollView = NSScrollView()
    private let layoutCountLabel = NSTextField(labelWithString: "")
    private let arrangeDividersButton = ActionPillButton(symbolName: "rectangle.split.3x1", style: .secondary, height: 28)
    private let refreshLayoutButton = ActionPillButton(symbolName: "arrow.clockwise", style: .accent, height: 28)
    private var allDiscoveredItems: [BarItemDescriptor] = []
    private var filteredItems: [BarItemDescriptor] = []
    private var discoveredIcons: [String: NSImage] = [:]
    private var isMovingItem = false

    // Pane 2: Shortcuts & Privacy
    private let privacyHeaderLabel = NSTextField(labelWithString: "")
    private let privacySubheaderLabel = NSTextField(labelWithString: "")
    private let shortcutsSectionTitle = NSTextField(labelWithString: "")
    private let toggleShortcutRowLabel = NSTextField(labelWithString: "")
    private let toggleShortcutCaps = NSStackView()
    private let searchShortcutRowLabel = NSTextField(labelWithString: "")
    private let searchShortcutCaps = NSStackView()
    private let alwaysHiddenShortcutRowLabel = NSTextField(labelWithString: "")
    private let alwaysHiddenShortcutCaps = NSStackView()

    private let permissionsSectionTitle = NSTextField(labelWithString: "")
    private let accessibilityRowLabel = NSTextField(labelWithString: "")
    private let accessibilityDescLabel = NSTextField(wrappingLabelWithString: "")
    private let accessibilityStatusPill = StatusPillView()
    private let accessibilityButton = ActionPillButton(symbolName: "arrow.up.right", style: .secondary, height: 26)

    private let screenRecordingRowLabel = NSTextField(labelWithString: "")
    private let screenRecordingDescLabel = NSTextField(wrappingLabelWithString: "")
    private let screenRecordingStatusPill = StatusPillView()
    private let screenRecordingButton = ActionPillButton(symbolName: "arrow.up.right", style: .secondary, height: 26)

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
        self.sidebarButtons = [
            SidebarRowButton(symbolName: "gearshape.fill", tag: 0),
            SidebarRowButton(symbolName: "menubar.rectangle", tag: 1),
            SidebarRowButton(symbolName: "lock.shield.fill", tag: 2)
        ]

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        center()
        setupLayout()
        selectPane(0)
        reloadFromState()

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isVisible else { return }
            self.reloadFromState()
            self.refreshDiscoveredItems()
        }
    }

    deinit {
        permissionPollTimer?.invalidate()
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    override func orderOut(_ sender: Any?) {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        super.orderOut(sender)
    }

    func present(selectingPane index: Int? = nil) {
        if let index {
            selectPane(index)
        }
        reloadFromState()
        refreshDiscoveredItems()
        startPermissionWatcherIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    func selectPane(_ index: Int) {
        guard index >= 0, index < tabView.tabViewItems.count else { return }
        tabView.selectTabViewItem(at: index)
        for (idx, btn) in sidebarButtons.enumerated() {
            btn.isSelectedNav = (idx == index)
        }
        if index == 1 {
            refreshDiscoveredItems()
        }
    }

    func refreshDiscoveredItems() {
        onRequestMenuBarItems? { [weak self] items, icons in
            DispatchQueue.main.async {
                guard let self else { return }
                self.allDiscoveredItems = items
                self.discoveredIcons = icons
                self.applyLayoutFilter()
            }
        }
    }

    private func applyLayoutFilter() {
        let q = layoutSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: [BarItemDescriptor] = q.isEmpty
            ? allDiscoveredItems
            : BarItemMatcher.search(query: q, in: allDiscoveredItems).map(\.item)

        switch layoutFilterTabs.selectedIndex {
        case 1:
            base = base.filter { $0.section == .visible && !$0.isSystemLocked }
        case 2:
            base = base.filter { $0.section == .hidden }
        case 3:
            base = base.filter { $0.section == .alwaysHidden }
        default:
            break
        }

        filteredItems = base.sorted { lhs, rhs in
            if lhs.isSystemLocked != rhs.isSystemLocked {
                return !lhs.isSystemLocked
            }
            return false
        }
        layoutTableView.reloadData()
        updateLayoutCountLabel()
    }

    private func startPermissionWatcherIfNeeded() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        let perms = permissionManager.currentSnapshot()
        lastPermissionSnapshot = perms
        guard !perms.accessibilityGranted || !perms.screenRecordingGranted else { return }

        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self, self.isVisible else {
                timer.invalidate()
                self?.permissionPollTimer = nil
                return
            }
            let current = self.permissionManager.currentSnapshot()
            if current != self.lastPermissionSnapshot {
                self.lastPermissionSnapshot = current
                self.reloadFromState()
                self.refreshDiscoveredItems()
            }
            if current.accessibilityGranted && current.screenRecordingGranted {
                timer.invalidate()
                self.permissionPollTimer = nil
            }
        }
    }

    // MARK: - Window Skeleton

    private func setupLayout() {
        let root = AppearanceSurfaceView(frame: NSRect(x: 0, y: 0, width: 780, height: 560))
        root.wantsLayer = true
        root.onAppearanceUpdate = { [weak self] view in
            view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            self?.layoutTableView.reloadData()
        }
        root.applyAppearance()

        let sidebar = makeSidebar()
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        tabView.tabViewType = .noTabsNoBorder
        tabView.drawsBackground = false
        tabView.translatesAutoresizingMaskIntoConstraints = false
        tabView.addTabViewItem(makeGeneralPane())
        tabView.addTabViewItem(makeMenuBarLayoutPane())
        tabView.addTabViewItem(makeShortcutsPrivacyPane())

        root.addSubview(sidebar)
        root.addSubview(divider)
        root.addSubview(tabView)

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 210),

            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            tabView.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            tabView.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            tabView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            tabView.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        contentView = root
    }

    private func makeSidebar() -> NSView {
        let vfx = NSVisualEffectView()
        vfx.material = .sidebar
        vfx.blendingMode = .behindWindow
        vfx.state = .active

        let iconContainer = NSView()
        iconContainer.wantsLayer = true
        iconContainer.shadow = {
            let s = NSShadow()
            s.shadowOffset = NSSize(width: 0, height: -3)
            s.shadowBlurRadius = 10
            s.shadowColor = NSColor.black.withAlphaComponent(0.24)
            return s
        }()
        iconContainer.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: iconContainer.topAnchor),
            iconView.leadingAnchor.constraint(equalTo: iconContainer.leadingAnchor),
            iconView.trailingAnchor.constraint(equalTo: iconContainer.trailingAnchor),
            iconView.bottomAnchor.constraint(equalTo: iconContainer.bottomAnchor)
        ])

        let titleLabel = NSTextField(labelWithString: "LumiBar")
        titleLabel.font = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        sidebarVersionPill.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)
        sidebarVersionPill.textColor = .secondaryLabelColor
        sidebarVersionPill.alignment = .center
        sidebarVersionPill.translatesAutoresizingMaskIntoConstraints = false

        let versionWrap = AppearanceSurfaceView()
        versionWrap.wantsLayer = true
        versionWrap.layer?.cornerRadius = 10
        versionWrap.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        }
        versionWrap.applyAppearance()
        versionWrap.translatesAutoresizingMaskIntoConstraints = false
        versionWrap.addSubview(sidebarVersionPill)
        NSLayoutConstraint.activate([
            sidebarVersionPill.leadingAnchor.constraint(equalTo: versionWrap.leadingAnchor, constant: 10),
            sidebarVersionPill.trailingAnchor.constraint(equalTo: versionWrap.trailingAnchor, constant: -10),
            sidebarVersionPill.centerYAnchor.constraint(equalTo: versionWrap.centerYAnchor)
        ])

        let navStack = NSStackView()
        navStack.orientation = .vertical
        navStack.spacing = 4
        navStack.alignment = .leading
        navStack.translatesAutoresizingMaskIntoConstraints = false

        for btn in sidebarButtons {
            btn.onClick = { [weak self] tag in
                self?.selectPane(tag)
            }
            navStack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalToConstant: 182).isActive = true
        }

        let footerDivider = NSBox()
        footerDivider.boxType = .separator
        footerDivider.translatesAutoresizingMaskIntoConstraints = false

        sidebarUpdateButton.onClick = { [weak self] in
            self?.checkUpdatesClicked()
        }

        vfx.addSubview(iconContainer)
        vfx.addSubview(titleLabel)
        vfx.addSubview(versionWrap)
        vfx.addSubview(navStack)
        vfx.addSubview(footerDivider)
        vfx.addSubview(sidebarUpdateButton)

        NSLayoutConstraint.activate([
            iconContainer.topAnchor.constraint(equalTo: vfx.topAnchor, constant: 44),
            iconContainer.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            iconContainer.widthAnchor.constraint(equalToConstant: 58),
            iconContainer.heightAnchor.constraint(equalToConstant: 58),

            titleLabel.topAnchor.constraint(equalTo: iconContainer.bottomAnchor, constant: 10),
            titleLabel.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            versionWrap.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            versionWrap.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            versionWrap.heightAnchor.constraint(equalToConstant: 20),

            navStack.topAnchor.constraint(equalTo: versionWrap.bottomAnchor, constant: 24),
            navStack.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: vfx.leadingAnchor, constant: 16),
            footerDivider.trailingAnchor.constraint(equalTo: vfx.trailingAnchor, constant: -16),
            footerDivider.bottomAnchor.constraint(equalTo: sidebarUpdateButton.topAnchor, constant: -12),

            sidebarUpdateButton.leadingAnchor.constraint(equalTo: vfx.leadingAnchor, constant: 16),
            sidebarUpdateButton.trailingAnchor.constraint(equalTo: vfx.trailingAnchor, constant: -16),
            sidebarUpdateButton.bottomAnchor.constraint(equalTo: vfx.bottomAnchor, constant: -16)
        ])

        return vfx
    }

    // MARK: - Pane 0: General (Scrollable + Apple SF Symbol Row Badges)

    private func makeGeneralPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "general")
        let (scrollView, content) = makeScrollablePane()

        let headerStack = makeHeaderStack(title: generalHeaderLabel, subtitle: generalSubheaderLabel)

        launchSwitch.controlSize = .small
        launchSwitch.target = self
        launchSwitch.action = #selector(launchAtLoginChanged)

        displayModeTabs.onSelect = { [weak self] idx in
            self?.displayModeIndexChanged(idx)
        }

        hoverSwitch.controlSize = .small
        hoverSwitch.target = self
        hoverSwitch.action = #selector(expandOnHoverChanged)

        autoCollapsePopup.controlSize = .small
        autoCollapsePopup.target = self
        autoCollapsePopup.action = #selector(autoCollapseChanged)

        optionPeekSwitch.controlSize = .small
        optionPeekSwitch.target = self
        optionPeekSwitch.action = #selector(optionPeekChanged)

        badgeMonitorSwitch.controlSize = .small
        badgeMonitorSwitch.target = self
        badgeMonitorSwitch.action = #selector(badgeMonitorChanged)

        let behaviorCard = makeGroupedCard(rows: [
            makeSettingRow(symbol: "power", tint: .systemBlue, title: launchTitleLabel, subtitle: launchSubtitleLabel, control: launchSwitch),
            makeSettingRow(symbol: "macwindow.on.rectangle", tint: .systemIndigo, title: displayModeTitleLabel, subtitle: displayModeSubtitleLabel, control: displayModeTabs),
            makeSettingRow(symbol: "cursorarrow.motionlines", tint: .systemTeal, title: hoverTitleLabel, subtitle: hoverSubtitleLabel, control: hoverSwitch),
            makeSettingRow(symbol: "timer", tint: .systemOrange, title: autoCollapseTitleLabel, subtitle: nil, control: autoCollapsePopup),
            makeSettingRow(symbol: "option", tint: .systemPurple, title: optionPeekTitleLabel, subtitle: optionPeekSubtitleLabel, control: optionPeekSwitch),
            makeSettingRow(symbol: "app.badge.fill", tint: .systemRed, title: badgeMonitorTitleLabel, subtitle: badgeMonitorSubtitleLabel, control: badgeMonitorSwitch)
        ])

        spacingTabs.onSelect = { [weak self] idx in
            self?.spacingIndexChanged(idx)
        }

        floatingStyleTabs.onSelect = { [weak self] idx in
            self?.floatingStyleIndexChanged(idx)
        }

        languagePopup.controlSize = .small
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        let appearanceCard = makeGroupedCard(rows: [
            makeSettingRow(symbol: "sparkles.rectangle.stack.fill", tint: .labelColor, title: floatingStyleTitleLabel, subtitle: floatingStyleSubtitleLabel, control: floatingStyleTabs),
            makeSettingRow(symbol: "arrow.left.and.right.square.fill", tint: .systemCyan, title: spacingTitleLabel, subtitle: spacingSubtitleLabel, control: spacingTabs),
            makeSettingRow(symbol: "globe", tint: .systemGreen, title: languageTitleLabel, subtitle: nil, control: languagePopup)
        ])

        styleSectionTitle(behaviorSectionTitle)
        styleSectionTitle(appearanceSectionTitle)

        content.addSubview(headerStack)
        content.addSubview(behaviorSectionTitle)
        content.addSubview(behaviorCard)
        content.addSubview(appearanceSectionTitle)
        content.addSubview(appearanceCard)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            headerStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            behaviorSectionTitle.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 16),
            behaviorSectionTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),

            behaviorCard.topAnchor.constraint(equalTo: behaviorSectionTitle.bottomAnchor, constant: 6),
            behaviorCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            behaviorCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            appearanceSectionTitle.topAnchor.constraint(equalTo: behaviorCard.bottomAnchor, constant: 18),
            appearanceSectionTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),

            appearanceCard.topAnchor.constraint(equalTo: appearanceSectionTitle.bottomAnchor, constant: 6),
            appearanceCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            appearanceCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            appearanceCard.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])

        item.view = scrollView
        return item
    }

    // MARK: - Pane 1: Menu Bar Layout

    private func makeMenuBarLayoutPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "menuBarLayout")
        let container = NSView()

        let headerStack = makeHeaderStack(title: layoutHeaderLabel, subtitle: layoutSubheaderLabel)

        layoutSearchField.controlSize = .small
        layoutSearchField.delegate = self
        layoutSearchField.translatesAutoresizingMaskIntoConstraints = false

        layoutFilterTabs.onSelect = { [weak self] _ in
            self?.applyLayoutFilter()
        }

        // Permission banner
        layoutBannerBox.wantsLayer = true
        layoutBannerBox.layer?.cornerRadius = 10
        layoutBannerBox.layer?.borderWidth = 0.5
        layoutBannerBox.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.10).cgColor
            view.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.35).cgColor
        }
        layoutBannerBox.applyAppearance()
        layoutBannerBox.translatesAutoresizingMaskIntoConstraints = false

        let bannerIcon = NSImageView()
        bannerIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        bannerIcon.contentTintColor = .systemOrange
        bannerIcon.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerLabel.font = NSFont.systemFont(ofSize: 11.5)
        layoutBannerLabel.textColor = .labelColor
        layoutBannerLabel.preferredMaxLayoutWidth = 340
        layoutBannerLabel.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerButton.onClick = { [weak self] in
            self?.grantAccessibilityClicked()
        }

        layoutBannerBox.addSubview(bannerIcon)
        layoutBannerBox.addSubview(layoutBannerLabel)
        layoutBannerBox.addSubview(layoutBannerButton)

        NSLayoutConstraint.activate([
            bannerIcon.leadingAnchor.constraint(equalTo: layoutBannerBox.leadingAnchor, constant: 12),
            bannerIcon.centerYAnchor.constraint(equalTo: layoutBannerBox.centerYAnchor),
            bannerIcon.widthAnchor.constraint(equalToConstant: 16),
            bannerIcon.heightAnchor.constraint(equalToConstant: 16),

            layoutBannerLabel.leadingAnchor.constraint(equalTo: bannerIcon.trailingAnchor, constant: 8),
            layoutBannerLabel.centerYAnchor.constraint(equalTo: layoutBannerBox.centerYAnchor),
            layoutBannerLabel.trailingAnchor.constraint(lessThanOrEqualTo: layoutBannerButton.leadingAnchor, constant: -10),

            layoutBannerButton.trailingAnchor.constraint(equalTo: layoutBannerBox.trailingAnchor, constant: -10),
            layoutBannerButton.centerYAnchor.constraint(equalTo: layoutBannerBox.centerYAnchor)
        ])

        let tableCard = AppearanceSurfaceView()
        tableCard.wantsLayer = true
        tableCard.layer?.cornerRadius = 12
        tableCard.layer?.masksToBounds = true
        tableCard.layer?.borderWidth = 0.5
        tableCard.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            view.layer?.borderColor = Self.dynamicCardBorderColor.cgColor
        }
        tableCard.applyAppearance()
        tableCard.translatesAutoresizingMaskIntoConstraints = false

        let appCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        appCol.width = 290
        appCol.minWidth = 170
        let zoneCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("zone"))
        zoneCol.width = 186
        zoneCol.minWidth = 176
        zoneCol.maxWidth = 196

        layoutTableView.addTableColumn(appCol)
        layoutTableView.addTableColumn(zoneCol)
        layoutTableView.headerView = nil
        layoutTableView.style = .plain
        layoutTableView.usesAlternatingRowBackgroundColors = false
        layoutTableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        layoutTableView.rowHeight = 54
        layoutTableView.intercellSpacing = .zero
        layoutTableView.gridStyleMask = []
        layoutTableView.backgroundColor = .clear
        layoutTableView.selectionHighlightStyle = .none
        layoutTableView.dataSource = self
        layoutTableView.delegate = self
        layoutTableView.registerForDraggedTypes([Self.layoutRowPasteboardType])
        layoutTableView.setDraggingSourceOperationMask(.move, forLocal: true)

        layoutScrollView.documentView = layoutTableView
        layoutScrollView.hasVerticalScroller = true
        layoutScrollView.autohidesScrollers = true
        layoutScrollView.drawsBackground = false
        layoutScrollView.borderType = .noBorder
        layoutScrollView.automaticallyAdjustsContentInsets = false
        layoutScrollView.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        layoutScrollView.translatesAutoresizingMaskIntoConstraints = false
        tableCard.addSubview(layoutScrollView)

        NSLayoutConstraint.activate([
            layoutScrollView.topAnchor.constraint(equalTo: tableCard.topAnchor),
            layoutScrollView.leadingAnchor.constraint(equalTo: tableCard.leadingAnchor),
            layoutScrollView.trailingAnchor.constraint(equalTo: tableCard.trailingAnchor),
            layoutScrollView.bottomAnchor.constraint(equalTo: tableCard.bottomAnchor)
        ])

        layoutCountLabel.font = NSFont.systemFont(ofSize: 11.5)
        layoutCountLabel.textColor = .secondaryLabelColor
        layoutCountLabel.translatesAutoresizingMaskIntoConstraints = false

        arrangeDividersButton.onClick = { [weak self] in
            self?.arrangeDividersClicked()
        }

        refreshLayoutButton.onClick = { [weak self] in
            self?.refreshLayoutClicked()
        }

        container.addSubview(headerStack)
        container.addSubview(layoutSearchField)
        container.addSubview(layoutFilterTabs)
        container.addSubview(layoutBannerBox)
        container.addSubview(tableCard)
        container.addSubview(layoutCountLabel)
        container.addSubview(arrangeDividersButton)
        container.addSubview(refreshLayoutButton)

        let bannerHeight = layoutBannerBox.heightAnchor.constraint(equalToConstant: 44)
        let bannerTop = layoutBannerBox.topAnchor.constraint(equalTo: layoutFilterTabs.bottomAnchor, constant: 10)
        self.layoutBannerHeightConstraint = bannerHeight
        self.layoutBannerTopConstraint = bannerTop

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            headerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: layoutSearchField.leadingAnchor, constant: -12),

            layoutSearchField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            layoutSearchField.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor),
            layoutSearchField.widthAnchor.constraint(equalToConstant: 170),

            layoutFilterTabs.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 12),
            layoutFilterTabs.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),

            bannerTop,
            layoutBannerBox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            layoutBannerBox.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            bannerHeight,

            tableCard.topAnchor.constraint(equalTo: layoutBannerBox.bottomAnchor, constant: 10),
            tableCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            tableCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            tableCard.bottomAnchor.constraint(equalTo: refreshLayoutButton.topAnchor, constant: -12),

            layoutCountLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            layoutCountLabel.centerYAnchor.constraint(equalTo: refreshLayoutButton.centerYAnchor),

            refreshLayoutButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            refreshLayoutButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),

            arrangeDividersButton.trailingAnchor.constraint(equalTo: refreshLayoutButton.leadingAnchor, constant: -8),
            arrangeDividersButton.centerYAnchor.constraint(equalTo: refreshLayoutButton.centerYAnchor)
        ])

        item.view = container
        return item
    }

    // MARK: - Pane 2: Shortcuts & Privacy

    private func makeShortcutsPrivacyPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "privacy")
        let (scrollView, content) = makeScrollablePane()

        let headerStack = makeHeaderStack(title: privacyHeaderLabel, subtitle: privacySubheaderLabel)

        styleSectionTitle(shortcutsSectionTitle)
        styleSectionTitle(permissionsSectionTitle)

        for stack in [toggleShortcutCaps, searchShortcutCaps, alwaysHiddenShortcutCaps] {
            stack.orientation = .horizontal
            stack.spacing = 4
            stack.alignment = .centerY
        }

        let shortcutsCard = makeGroupedCard(rows: [
            makeSettingRow(symbol: "chevron.left.circle.fill", tint: .systemBlue, title: toggleShortcutRowLabel, subtitle: nil, control: toggleShortcutCaps),
            makeSettingRow(symbol: "magnifyingglass", tint: .systemIndigo, title: searchShortcutRowLabel, subtitle: nil, control: searchShortcutCaps),
            makeSettingRow(symbol: "eye.slash.fill", tint: .systemOrange, title: alwaysHiddenShortcutRowLabel, subtitle: nil, control: alwaysHiddenShortcutCaps)
        ])

        accessibilityButton.onClick = { [weak self] in
            self?.grantAccessibilityClicked()
        }

        screenRecordingButton.onClick = { [weak self] in
            self?.grantScreenRecordingClicked()
        }

        let accTrailing = NSStackView(views: [accessibilityStatusPill, accessibilityButton])
        accTrailing.spacing = 8
        accTrailing.alignment = .centerY

        let scrTrailing = NSStackView(views: [screenRecordingStatusPill, screenRecordingButton])
        scrTrailing.spacing = 8
        scrTrailing.alignment = .centerY

        let permissionsCard = makeGroupedCard(rows: [
            makeSettingRow(symbol: "accessibility", tint: .systemBlue, title: accessibilityRowLabel, subtitle: accessibilityDescLabel, control: accTrailing),
            makeSettingRow(symbol: "rectangle.dashed.badge.record", tint: .systemPurple, title: screenRecordingRowLabel, subtitle: screenRecordingDescLabel, control: scrTrailing)
        ])

        content.addSubview(headerStack)
        content.addSubview(shortcutsSectionTitle)
        content.addSubview(shortcutsCard)
        content.addSubview(permissionsSectionTitle)
        content.addSubview(permissionsCard)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            headerStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            shortcutsSectionTitle.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 16),
            shortcutsSectionTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),

            shortcutsCard.topAnchor.constraint(equalTo: shortcutsSectionTitle.bottomAnchor, constant: 6),
            shortcutsCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            shortcutsCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            permissionsSectionTitle.topAnchor.constraint(equalTo: shortcutsCard.bottomAnchor, constant: 18),
            permissionsSectionTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),

            permissionsCard.topAnchor.constraint(equalTo: permissionsSectionTitle.bottomAnchor, constant: 6),
            permissionsCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            permissionsCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            permissionsCard.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])

        item.view = scrollView
        return item
    }

    // MARK: - Reusable Craft Components

    private static var dynamicCardBorderColor: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.09)
        }
    }

    private func makeScrollablePane() -> (NSScrollView, NSView) {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        let doc = FlippedDocumentView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc

        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        return (scroll, doc)
    }

    private func makeHeaderStack(title: NSTextField, subtitle: NSTextField) -> NSStackView {
        title.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        subtitle.font = NSFont.systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [title, subtitle])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func styleSectionTitle(_ label: NSTextField) {
        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
    }

    private func makeSettingRow(
        symbol: String,
        tint: NSColor,
        title: NSTextField,
        subtitle: NSTextField?,
        control: NSView
    ) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let badge = AppearanceSurfaceView()
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 6
        badge.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = tint.withAlphaComponent(0.15).cgColor
        }
        badge.applyAppearance()
        badge.translatesAutoresizingMaskIntoConstraints = false

        let symView = NSImageView()
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        symView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        symView.contentTintColor = tint
        symView.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(symView)

        title.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        title.textColor = .labelColor

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1.5
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(title)

        if let subtitle {
            subtitle.font = NSFont.systemFont(ofSize: 11)
            subtitle.textColor = .secondaryLabelColor
            subtitle.preferredMaxLayoutWidth = 265
            textStack.addArrangedSubview(subtitle)
        }

        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)

        row.addSubview(badge)
        row.addSubview(textStack)
        row.addSubview(control)

        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            badge.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 26),
            badge.heightAnchor.constraint(equalToConstant: 26),

            symView.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            symView.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            textStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 10),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -10),
            textStack.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 11),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),

            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }

    private func makeGroupedCard(rows: [NSView]) -> NSView {
        let card = AppearanceSurfaceView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.borderWidth = 0.5
        card.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            view.layer?.borderColor = Self.dynamicCardBorderColor.cgColor
        }
        card.applyAppearance()
        card.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (idx, row) in rows.enumerated() {
            stack.addArrangedSubview(row)
            if idx < rows.count - 1 {
                let sepWrap = NSView()
                sepWrap.translatesAutoresizingMaskIntoConstraints = false
                let sep = NSBox()
                sep.boxType = .separator
                sep.translatesAutoresizingMaskIntoConstraints = false
                sepWrap.addSubview(sep)
                NSLayoutConstraint.activate([
                    sepWrap.heightAnchor.constraint(equalToConstant: 1),
                    sep.leadingAnchor.constraint(equalTo: sepWrap.leadingAnchor, constant: 51),
                    sep.trailingAnchor.constraint(equalTo: sepWrap.trailingAnchor, constant: -14),
                    sep.centerYAnchor.constraint(equalTo: sepWrap.centerYAnchor)
                ])
                stack.addArrangedSubview(sepWrap)
            }
        }

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return card
    }

    private func populateKeycaps(_ stack: NSStackView, for shortcut: ShortcutModel) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for char in shortcut.displayString {
            stack.addArrangedSubview(KeycapBadge(text: String(char)))
        }
    }

    // MARK: - Bilingual Reload

    func reloadFromState() {
        let settings = settingsStore.load()
        let lang = settings.language
        let perms = permissionManager.currentSnapshot()

        title = L10n.text(zh: "LumiBar 设置", en: "LumiBar Settings", language: lang)

        let tabLabels = [
            L10n.text(zh: "通用设置", en: "General", language: lang),
            L10n.text(zh: "菜单栏布局", en: "Menu Bar Layout", language: lang),
            L10n.text(zh: "快捷键与权限", en: "Shortcuts & Privacy", language: lang)
        ]
        for (idx, text) in tabLabels.enumerated() where idx < tabView.tabViewItems.count {
            tabView.tabViewItems[idx].label = text
            sidebarButtons[idx].labelText = text
        }

        sidebarVersionPill.stringValue = "v\(updateChecker.currentVersion) · MIT"
        sidebarUpdateButton.labelText = L10n.text(zh: "检查更新", en: "Check Updates", language: lang)

        // Pane 0: General
        generalHeaderLabel.stringValue = tabLabels[0]
        generalSubheaderLabel.stringValue = L10n.text(
            zh: "自定义菜单栏展开方式、自动收起与图标间距",
            en: "Customize expansion behavior, auto-collapse, and icon spacing",
            language: lang
        )
        behaviorSectionTitle.stringValue = L10n.text(zh: "行为与展开", en: "BEHAVIOR & TRIGGERS", language: lang)

        launchTitleLabel.stringValue = L10n.text(zh: "开机自动启动", en: "Launch at Login", language: lang)
        launchSubtitleLabel.stringValue = L10n.text(zh: "登录 macOS 时静默在菜单栏启动 LumiBar", en: "Start LumiBar quietly in the menu bar at login", language: lang)
        launchSwitch.state = launchAtLoginManager.isEnabled ? .on : .off

        displayModeTitleLabel.stringValue = L10n.text(zh: "展开模式", en: "Display Mode", language: lang)
        displayModeSubtitleLabel.stringValue = L10n.text(zh: "刘海屏推荐「自动」或「悬浮条」", en: "Auto uses floating bar on notched screens", language: lang)
        displayModeTabs.setLabels([
            L10n.text(zh: "自动", en: "Auto", language: lang),
            L10n.text(zh: "原位展开", en: "Inline", language: lang),
            L10n.text(zh: "悬浮条", en: "Floating", language: lang)
        ])
        displayModeTabs.selectedIndex = BarDisplayMode.allCases.firstIndex(of: settings.displayMode) ?? 0

        floatingStyleTitleLabel.stringValue = L10n.text(zh: "悬浮外观", en: "Floating Style", language: lang)
        floatingStyleSubtitleLabel.stringValue = L10n.text(zh: "纯黑灵动胶囊悬浮在菜单栏下方展开，也可切换毛玻璃", en: "Pure black Dynamic Island pill floating below the menu bar", language: lang)
        floatingStyleTabs.setLabels([
            L10n.text(zh: "灵动岛", en: "Dynamic Island", language: lang),
            L10n.text(zh: "毛玻璃", en: "Classic Glass", language: lang)
        ])
        floatingStyleTabs.selectedIndex = FloatingBarStyle.allCases.firstIndex(of: settings.floatingBarStyle) ?? 0

        hoverTitleLabel.stringValue = L10n.text(zh: "悬停菜单栏自动展开", en: "Hover Menu Bar to Expand", language: lang)
        hoverSubtitleLabel.stringValue = L10n.text(zh: "光标移入顶部菜单栏停留 0.3 秒自动展开", en: "Dwell 0.3s in the top menu bar to reveal items", language: lang)
        hoverSwitch.state = settings.expandOnHover ? .on : .off

        autoCollapseTitleLabel.stringValue = L10n.text(zh: "自动收起延迟", en: "Auto-Collapse Delay", language: lang)
        autoCollapsePopup.removeAllItems()
        autoCollapsePopup.addItems(withTitles: [
            L10n.text(zh: "3 秒后收起", en: "3 seconds", language: lang),
            L10n.text(zh: "5 秒后收起", en: "5 seconds", language: lang),
            L10n.text(zh: "10 秒后收起", en: "10 seconds", language: lang),
            L10n.text(zh: "仅手动收起", en: "Manual only", language: lang)
        ])
        autoCollapsePopup.selectItem(at: AutoCollapseDelay.allCases.firstIndex(of: settings.autoCollapseDelay) ?? 1)

        optionPeekTitleLabel.stringValue = L10n.text(zh: "按住 ⌥ 窥视永久隐藏区", en: "Hold ⌥ to Peek Always-Hidden", language: lang)
        optionPeekSubtitleLabel.stringValue = L10n.text(zh: "仅当光标位于菜单栏区域时触发，不干扰打字", en: "Only triggers while cursor is over the menu bar", language: lang)
        optionPeekSwitch.state = settings.showAlwaysHiddenWithOptionKey ? .on : .off

        badgeMonitorTitleLabel.stringValue = L10n.text(zh: "监听折叠应用未读角标", en: "Show Hidden App Badges", language: lang)
        badgeMonitorSubtitleLabel.stringValue = L10n.text(zh: "后台读取 Dock 未读角标并显示红点（macOS 27 会持续显示系统保护提示）", en: "Poll Dock badges for hidden apps (keeps macOS 27 override indicator active)", language: lang)
        badgeMonitorSwitch.state = settings.monitorHiddenAppBadges ? .on : .off

        appearanceSectionTitle.stringValue = L10n.text(zh: "外观与语言", en: "APPEARANCE & LANGUAGE", language: lang)
        spacingTitleLabel.stringValue = L10n.text(zh: "菜单栏图标间距", en: "Icon Spacing", language: lang)
        spacingSubtitleLabel.stringValue = L10n.text(zh: "紧凑模式可为刘海屏多腾出 4–5 个图标空间", en: "Compact spacing frees room for 4–5 extra icons", language: lang)
        spacingTabs.setLabels([
            L10n.text(zh: "默认", en: "Default", language: lang),
            L10n.text(zh: "紧凑", en: "Compact", language: lang),
            L10n.text(zh: "超紧", en: "Ultra", language: lang)
        ])
        spacingTabs.selectedIndex = MenuBarSpacingPreset.allCases.firstIndex(of: settings.spacingPreset) ?? 0

        languageTitleLabel.stringValue = L10n.text(zh: "界面语言", en: "Interface Language", language: lang)
        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: settings.language) ?? 0)

        // Pane 1: Menu Bar Layout
        layoutHeaderLabel.stringValue = tabLabels[1]
        layoutSubheaderLabel.stringValue = L10n.text(
            zh: "拖拽行调整左右顺序，或一键切换显示分区（常驻 / 隐藏 / 永久隐藏）",
            en: "Drag rows to reorder left-to-right, or switch Visible / Hidden / Always",
            language: lang
        )
        layoutSearchField.placeholderString = L10n.text(zh: "筛选应用...", en: "Filter apps...", language: lang)

        layoutBannerBox.isHidden = perms.accessibilityGranted
        layoutBannerHeightConstraint?.constant = perms.accessibilityGranted ? 0 : 44
        layoutBannerTopConstraint?.constant = perms.accessibilityGranted ? 0 : 10
        layoutBannerLabel.stringValue = L10n.text(
            zh: "授予「辅助功能」权限后即可一键切换分组（或按住 ⌘ 手动拖动）",
            en: "Grant Accessibility for one-click moving (or ⌘-drag manually).",
            language: lang
        )
        layoutBannerButton.labelText = L10n.text(zh: "前往授权", en: "Grant", language: lang)
        arrangeDividersButton.labelText = L10n.text(zh: "展开分隔符", en: "Show Dividers", language: lang)
        refreshLayoutButton.labelText = L10n.text(zh: "刷新列表", en: "Refresh", language: lang)
        updateLayoutCountLabel()

        // Pane 2: Shortcuts & Privacy
        privacyHeaderLabel.stringValue = tabLabels[2]
        privacySubheaderLabel.stringValue = L10n.text(
            zh: "全局快捷键与 macOS 隐私权限状态（100% 本地离线）",
            en: "Global hotkeys and macOS privacy permissions (100% offline)",
            language: lang
        )
        shortcutsSectionTitle.stringValue = L10n.text(zh: "全局快捷键", en: "GLOBAL SHORTCUTS", language: lang)
        toggleShortcutRowLabel.stringValue = L10n.text(zh: "展开 / 收起隐藏区", en: "Toggle Hidden Items", language: lang)
        searchShortcutRowLabel.stringValue = L10n.text(zh: "全局搜索菜单栏图标", en: "Search Menu Bar Items", language: lang)
        alwaysHiddenShortcutRowLabel.stringValue = L10n.text(zh: "切换永久隐藏区", en: "Toggle Always-Hidden", language: lang)
        populateKeycaps(toggleShortcutCaps, for: settings.toggleShortcut)
        populateKeycaps(searchShortcutCaps, for: settings.searchShortcut)
        populateKeycaps(alwaysHiddenShortcutCaps, for: settings.alwaysHiddenShortcut)

        permissionsSectionTitle.stringValue = L10n.text(zh: "系统权限", en: "PRIVACY PERMISSIONS", language: lang)
        accessibilityRowLabel.stringValue = L10n.text(zh: "辅助功能", en: "Accessibility", language: lang)
        accessibilityDescLabel.stringValue = L10n.text(
            zh: "用于一键移动图标分组及悬浮条无闪烁转发点击",
            en: "Required for one-click icon moving & AXPress click forwarding",
            language: lang
        )
        accessibilityStatusPill.configure(
            text: perms.accessibilityGranted
                ? L10n.text(zh: "已授权", en: "Granted", language: lang)
                : L10n.text(zh: "未授权", en: "Not Set", language: lang),
            tint: perms.accessibilityGranted ? .systemGreen : .systemOrange
        )
        accessibilityButton.labelText = L10n.text(zh: "打开设置", en: "Open", language: lang)

        screenRecordingRowLabel.stringValue = L10n.text(zh: "屏幕录制", en: "Screen Recording", language: lang)
        screenRecordingDescLabel.stringValue = L10n.text(
            zh: "按需截取悬浮条实时缩略图（未授权时自动使用应用图标）",
            en: "On-demand thumbnails for Floating Bar (falls back to app icons)",
            language: lang
        )
        screenRecordingStatusPill.configure(
            text: perms.screenRecordingGranted
                ? L10n.text(zh: "已授权", en: "Granted", language: lang)
                : L10n.text(zh: "可选", en: "Optional", language: lang),
            tint: perms.screenRecordingGranted ? .systemGreen : .secondaryLabelColor
        )
        screenRecordingButton.labelText = L10n.text(zh: "打开设置", en: "Open", language: lang)
    }

    private func updateLayoutCountLabel() {
        let lang = settingsStore.load().language
        let visibleCount = allDiscoveredItems.filter { $0.section == .visible && !$0.isSystemLocked }.count
        let hiddenCount = allDiscoveredItems.filter { $0.section == .hidden }.count
        let alwaysCount = allDiscoveredItems.filter { $0.section == .alwaysHidden }.count

        layoutFilterTabs.setLabels([
            L10n.text(zh: "全部 \(allDiscoveredItems.count)", en: "All \(allDiscoveredItems.count)", language: lang),
            L10n.text(zh: "常驻 \(visibleCount)", en: "Visible \(visibleCount)", language: lang),
            L10n.text(zh: "隐藏 \(hiddenCount)", en: "Hidden \(hiddenCount)", language: lang),
            L10n.text(zh: "永久 \(alwaysCount)", en: "Always \(alwaysCount)", language: lang)
        ])

        layoutCountLabel.stringValue = L10n.text(
            zh: "共 \(allDiscoveredItems.count) 项 · 隐藏 \(hiddenCount) · 永久 \(alwaysCount)",
            en: "\(allDiscoveredItems.count) items · \(hiddenCount) hidden · \(alwaysCount) always",
            language: lang
        )
    }

    // MARK: - Actions

    func controlTextDidChange(_ obj: Notification) {
        applyLayoutFilter()
    }

    private func displayModeIndexChanged(_ idx: Int) {
        var settings = settingsStore.load()
        if idx >= 0, idx < BarDisplayMode.allCases.count {
            settings.displayMode = BarDisplayMode.allCases[idx]
            settingsStore.save(settings)
            onSettingsChanged?(settings)
        }
    }

    private func floatingStyleIndexChanged(_ idx: Int) {
        var settings = settingsStore.load()
        if idx >= 0, idx < FloatingBarStyle.allCases.count {
            settings.floatingBarStyle = FloatingBarStyle.allCases[idx]
            settingsStore.save(settings)
            onSettingsChanged?(settings)
        }
    }

    @objc private func expandOnHoverChanged() {
        var settings = settingsStore.load()
        settings.expandOnHover = hoverSwitch.state == .on
        settingsStore.save(settings)
        onSettingsChanged?(settings)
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
        settings.showAlwaysHiddenWithOptionKey = optionPeekSwitch.state == .on
        settingsStore.save(settings)
        onSettingsChanged?(settings)
    }

    @objc private func badgeMonitorChanged() {
        var settings = settingsStore.load()
        settings.monitorHiddenAppBadges = badgeMonitorSwitch.state == .on
        settingsStore.save(settings)
        onSettingsChanged?(settings)
    }

    private func spacingIndexChanged(_ idx: Int) {
        guard idx >= 0, idx < MenuBarSpacingPreset.allCases.count else { return }
        let preset = MenuBarSpacingPreset.allCases[idx]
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
            layoutTableView.reloadData()
            onSettingsChanged?(settings)
        }
    }

    @objc private func launchAtLoginChanged() {
        let enabled = launchSwitch.state == .on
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

    @objc private func arrangeDividersClicked() {
        onToggleArrangeMode?()
    }

    @objc private func refreshLayoutClicked() {
        refreshDiscoveredItems()
    }

    private func applySectionChange(item: BarItemDescriptor, to target: BarSection) {
        guard !isMovingItem else {
            layoutTableView.reloadData()
            return
        }
        isMovingItem = true
        let lang = settingsStore.load().language
        onMoveMenuBarItem?(item, target) { [weak self] moved in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMovingItem = false
                if !moved && self.permissionManager.isAccessibilityGranted() {
                    let localizedName = item.displayName(language: lang)
                    self.onStatusMessage?(L10n.text(
                        zh: "「\(localizedName)」属于 macOS 固定系统项，无法拖动移动",
                        en: "\"\(localizedName)\" is locked by macOS and cannot be moved",
                        language: lang
                    ))
                }
                self.reloadFromState()
                self.refreshDiscoveredItems()
                if self.isVisible {
                    NSApp.activate(ignoringOtherApps: true)
                    self.makeKeyAndOrderFront(nil)
                }
            }
        }
    }

    private func applyReorder(sourceRow: Int, dropRow: Int) {
        guard !isMovingItem else { return }
        guard sourceRow >= 0, sourceRow < filteredItems.count else { return }
        let movableCount = filteredItems.filter { !$0.isSystemLocked }.count
        guard dropRow >= 0, dropRow <= movableCount else { return }
        guard dropRow != sourceRow && dropRow != sourceRow + 1 else { return }

        let sourceItem = filteredItems[sourceRow]
        guard !sourceItem.isSystemLocked else { return }

        // Moving up (leftward in menu bar): place before filteredItems[dropRow].
        // Moving down (rightward in menu bar): place after filteredItems[dropRow - 1].
        let placeBefore = dropRow < sourceRow
        let anchorIndex = placeBefore ? dropRow : (dropRow - 1)
        guard anchorIndex >= 0, anchorIndex < filteredItems.count else { return }
        let anchorItem = filteredItems[anchorIndex]
        guard !anchorItem.isSystemLocked, anchorItem.windowID != sourceItem.windowID else { return }

        isMovingItem = true
        onReorderMenuBarItem?(sourceItem, anchorItem, placeBefore) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMovingItem = false
                self.reloadFromState()
                self.refreshDiscoveredItems()
                if self.isVisible {
                    NSApp.activate(ignoringOtherApps: true)
                    self.makeKeyAndOrderFront(nil)
                }
            }
        }
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredItems.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard !isMovingItem, row >= 0, row < filteredItems.count else { return nil }
        // Disable drag-reorder while keyword filtering is active to prevent ambiguous insertion slots.
        let searchText = layoutSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard searchText.isEmpty else { return nil }
        guard !filteredItems[row].isSystemLocked else { return nil }

        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.layoutRowPasteboardType)
        return item
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard !isMovingItem, dropOperation == .above else { return [] }
        guard let str = info.draggingPasteboard.string(forType: Self.layoutRowPasteboardType),
              let sourceRow = Int(str) else {
            return []
        }
        let movableCount = filteredItems.filter { !$0.isSystemLocked }.count
        guard row >= 0, row <= movableCount else { return [] }
        guard row != sourceRow && row != sourceRow + 1 else { return [] }
        return .move
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard dropOperation == .above,
              let str = info.draggingPasteboard.string(forType: Self.layoutRowPasteboardType),
              let sourceRow = Int(str) else {
            return false
        }
        applyReorder(sourceRow: sourceRow, dropRow: row)
        return true
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        HoverTableRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < filteredItems.count, let colID = tableColumn?.identifier.rawValue else { return nil }
        let item = filteredItems[row]
        let lang = settingsStore.load().language

        if colID == "zone" {
            let wrapper = NSView()
            if item.isSystemLocked {
                let lockPill = StatusPillView()
                lockPill.configure(
                    text: L10n.text(zh: "系统固定", en: "System Locked", language: lang),
                    tint: .secondaryLabelColor
                )
                wrapper.addSubview(lockPill)
                NSLayoutConstraint.activate([
                    lockPill.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                    lockPill.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -14)
                ])
                return wrapper
            }

            let switcher = SectionPillSwitcher(
                selectedSection: item.section,
                language: lang
            ) { [weak self] target in
                guard target != item.section else { return }
                self?.applySectionChange(item: item, to: target)
            }
            wrapper.addSubview(switcher)
            NSLayoutConstraint.activate([
                switcher.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                switcher.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -14)
            ])
            return wrapper
        }

        let cell = NSTableCellView()

        let handleView = NSImageView()
        let handleSymbol = item.isSystemLocked ? "lock.fill" : "line.3.horizontal"
        let handleConfig = NSImage.SymbolConfiguration(pointSize: item.isSystemLocked ? 9.5 : 11, weight: .medium)
        handleView.image = NSImage(systemSymbolName: handleSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(handleConfig)
        handleView.contentTintColor = .tertiaryLabelColor
        handleView.translatesAutoresizingMaskIntoConstraints = false

        let iconWell = AppearanceSurfaceView()
        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 8
        iconWell.onAppearanceUpdate = { view in
            view.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        }
        iconWell.applyAppearance()
        iconWell.translatesAutoresizingMaskIntoConstraints = false

        let localizedName = item.displayName(language: lang)
        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyDown
        if let captured = discoveredIcons[item.id] {
            iconView.image = captured
        } else if let symbolName = item.systemSymbolName {
            let symConfig = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: localizedName)?
                .withSymbolConfiguration(symConfig)
            iconView.contentTintColor = item.isSystemLocked ? .secondaryLabelColor : .controlAccentColor
        } else if let bundleID = item.bundleIdentifier,
                  let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            iconView.image = NSWorkspace.shared.icon(forFile: appURL.path)
        } else {
            iconView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: localizedName)
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: localizedName)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let stateLabel = NSTextField(labelWithString: item.isSystemLocked
            ? L10n.text(zh: "macOS 固定项（可在系统设置 → 控制中心调整）", en: "Locked by macOS (adjust in System Settings)", language: lang)
            : sectionSubtitle(item.section, lang: lang))
        stateLabel.font = NSFont.systemFont(ofSize: 11)
        stateLabel.textColor = item.isSystemLocked ? .tertiaryLabelColor : sectionTint(item.section)
        stateLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, stateLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(handleView)
        cell.addSubview(iconWell)
        cell.addSubview(textStack)
        NSLayoutConstraint.activate([
            handleView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10),
            handleView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            handleView.widthAnchor.constraint(equalToConstant: 14),
            handleView.heightAnchor.constraint(equalToConstant: 14),

            iconWell.leadingAnchor.constraint(equalTo: handleView.trailingAnchor, constant: 8),
            iconWell.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 32),
            iconWell.heightAnchor.constraint(equalToConstant: 32),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            textStack.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 11),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8),
            textStack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    private func sectionSubtitle(_ section: BarSection, lang: AppLanguage) -> String {
        switch section {
        case .visible: return L10n.text(zh: "● 常驻显示", en: "● Visible", language: lang)
        case .hidden: return L10n.text(zh: "● 隐藏区（点击展开）", en: "● Hidden", language: lang)
        case .alwaysHidden: return L10n.text(zh: "● 永久隐藏", en: "● Always Hidden", language: lang)
        }
    }

    private func sectionTint(_ section: BarSection) -> NSColor {
        switch section {
        case .visible: return .secondaryLabelColor
        case .hidden: return .controlAccentColor
        case .alwaysHidden: return .systemOrange
        }
    }
}

// MARK: - Helper Subviews

private final class AppearanceSurfaceView: NSView {
    var onAppearanceUpdate: ((NSView) -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            onAppearanceUpdate?(self)
        }
    }
}

private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class HoverTableRowView: NSTableRowView {
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isHovered = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if isHovered {
            NSColor.labelColor.withAlphaComponent(0.035).setFill()
            bounds.fill()
        }
        // Subtle inset bottom separator aligned with text start
        NSColor.separatorColor.withAlphaComponent(0.18).setFill()
        NSRect(x: 72, y: bounds.height - 0.5, width: max(0, bounds.width - 86), height: 0.5).fill()
    }
}

/// Tactile 3-way pill switcher (Visible / Hidden / Always) with distinct active color pills.
private final class SectionPillSwitcher: NSView {
    private let sections: [BarSection] = [.visible, .hidden, .alwaysHidden]
    private var selectedSection: BarSection
    private let onSelect: (BarSection) -> Void
    private var buttons: [NSButton] = []

    init(selectedSection: BarSection, language: AppLanguage, onSelect: @escaping (BarSection) -> Void) {
        self.selectedSection = selectedSection
        self.onSelect = onSelect
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let titles = [
            L10n.text(zh: "常驻", en: "Visible", language: language),
            L10n.text(zh: "隐藏", en: "Hidden", language: language),
            L10n.text(zh: "永久", en: "Always", language: language)
        ]

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (idx, title) in titles.enumerated() {
            let btn = NSButton(title: title, target: self, action: #selector(segmentTapped(_:)))
            btn.tag = idx
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 6
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 48),
                btn.heightAnchor.constraint(equalToConstant: 22)
            ])
            buttons.append(btn)
            stack.addArrangedSubview(btn)
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)
        ])

        updateStyles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func segmentTapped(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0, idx < sections.count else { return }
        let target = sections[idx]
        selectedSection = target
        updateStyles()
        onSelect(target)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyles()
    }

    private func updateStyles() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
            for (idx, btn) in buttons.enumerated() {
                let section = sections[idx]
                let isSelected = (section == selectedSection)
                if isSelected {
                    switch section {
                    case .visible:
                        btn.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
                        btn.attributedTitle = NSAttributedString(
                            string: btn.title,
                            attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)]
                        )
                    case .hidden:
                        btn.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                        btn.attributedTitle = NSAttributedString(
                            string: btn.title,
                            attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)]
                        )
                    case .alwaysHidden:
                        btn.layer?.backgroundColor = NSColor.systemOrange.cgColor
                        btn.attributedTitle = NSAttributedString(
                            string: btn.title,
                            attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)]
                        )
                    }
                } else {
                    btn.layer?.backgroundColor = NSColor.clear.cgColor
                    btn.attributedTitle = NSAttributedString(
                        string: btn.title,
                        attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 11.5, weight: .regular)]
                    )
                }
            }
        }
    }
}

private final class SidebarRowButton: NSView {
    let navTag: Int
    var onClick: ((Int) -> Void)?

    var labelText: String = "" {
        didSet { titleLabel.stringValue = labelText }
    }

    var isSelectedNav: Bool = false {
        didSet { updateAppearance() }
    }

    private var isHovered: Bool = false {
        didSet { updateAppearance() }
    }

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")

    init(symbolName: String, tag: Int) {
        self.navTag = tag
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        translatesAutoresizingMaskIntoConstraints = false

        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 9),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.contains(loc) {
            onClick?(navTag)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelectedNav {
                layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                iconView.contentTintColor = .white
                titleLabel.textColor = .white
                titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            } else {
                layer?.backgroundColor = isHovered
                    ? NSColor.labelColor.withAlphaComponent(0.065).cgColor
                    : NSColor.clear.cgColor
                iconView.contentTintColor = .secondaryLabelColor
                titleLabel.textColor = .labelColor
                titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
            }
        }
    }
}

private final class KeycapBadge: NSView {
    init(text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: 25),
            heightAnchor.constraint(equalToConstant: 24),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
        }
    }
}

private final class StatusPillView: NSView {
    private let label = NSTextField(labelWithString: "")
    private var currentTint: NSColor = .secondaryLabelColor

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        translatesAutoresizingMaskIntoConstraints = false

        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshTint()
    }

    func configure(text: String, tint: NSColor) {
        label.stringValue = text
        currentTint = tint
        refreshTint()
    }

    private func refreshTint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            label.textColor = currentTint
            layer?.backgroundColor = currentTint.withAlphaComponent(0.13).cgColor
        }
    }
}

/// Modern capsule segmented tab bar matching the craft aesthetic across General & Menu Bar Layout.
private final class ModernSegmentedTabs: NSView {
    var onSelect: ((Int) -> Void)?
    var selectedIndex: Int = 0 {
        didSet { updateStyles() }
    }

    private let stack = NSStackView()
    private var tabButtons: [TabItemButton] = []

    init(count: Int, height: CGFloat = 30) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.065).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .horizontal
        stack.spacing = 3
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        for idx in 0..<count {
            let btn = TabItemButton(index: idx, height: height - 6)
            btn.onTap = { [weak self] tapped in
                guard let self, tapped != self.selectedIndex else { return }
                self.selectedIndex = tapped
                self.onSelect?(tapped)
            }
            tabButtons.append(btn)
            stack.addArrangedSubview(btn)
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3)
        ])
        updateStyles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setLabels(_ labels: [String]) {
        for (idx, text) in labels.enumerated() where idx < tabButtons.count {
            tabButtons[idx].text = text
        }
        updateStyles()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyles()
    }

    private func updateStyles() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.065).cgColor
        }
        for (idx, btn) in tabButtons.enumerated() {
            btn.isActiveTab = (idx == selectedIndex)
        }
    }
}

private final class TabItemButton: NSView {
    let index: Int
    var onTap: ((Int) -> Void)?
    var text: String = "" {
        didSet { label.stringValue = text }
    }
    var isActiveTab: Bool = false {
        didSet { updateStyle() }
    }
    private var isHovered: Bool = false {
        didSet { updateStyle() }
    }

    private let label = NSTextField(labelWithString: "")

    init(index: Int, height: CGFloat) {
        self.index = index
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6.5
        translatesAutoresizingMaskIntoConstraints = false

        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        updateStyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onTap?(index)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyle()
    }

    private func updateStyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isActiveTab {
                layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
                layer?.borderWidth = 0.5
                layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.3).cgColor
                shadow = {
                    let s = NSShadow()
                    s.shadowOffset = NSSize(width: 0, height: -1)
                    s.shadowBlurRadius = 2.5
                    s.shadowColor = NSColor.black.withAlphaComponent(0.10)
                    return s
                }()
                label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
                label.textColor = .labelColor
            } else {
                layer?.backgroundColor = isHovered
                    ? NSColor.labelColor.withAlphaComponent(0.05).cgColor
                    : NSColor.clear.cgColor
                layer?.borderWidth = 0
                shadow = nil
                label.font = NSFont.systemFont(ofSize: 12, weight: .regular)
                label.textColor = isHovered ? .labelColor : .secondaryLabelColor
            }
        }
    }
}

/// Unified modern macOS action pill button with centered icon + label, crisp border, and hover/press feedback.
private final class ActionPillButton: NSView {
    enum Style {
        case secondary
        case subtle
        case accent
        case warning
    }

    var onClick: (() -> Void)?
    var labelText: String = "" {
        didSet { label.stringValue = labelText }
    }

    private let style: Style
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isHovered = false { didSet { updateStyle() } }
    private var isPressed = false { didSet { updateStyle() } }

    init(symbolName: String?, style: Style, height: CGFloat = 28) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let symbolName {
            let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            iconView.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(iconView)
        }

        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(label)

        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12)
        ])

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        updateStyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        isPressed = false
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside {
            onClick?()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyle()
    }

    private func updateStyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch style {
            case .secondary:
                let bgAlpha: CGFloat = isPressed ? 0.14 : (isHovered ? 0.08 : 1.0)
                layer?.backgroundColor = (isHovered || isPressed)
                    ? NSColor.labelColor.withAlphaComponent(bgAlpha).cgColor
                    : NSColor.controlBackgroundColor.cgColor
                layer?.borderWidth = 0.5
                layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.42).cgColor
                shadow = {
                    let s = NSShadow()
                    s.shadowOffset = NSSize(width: 0, height: -1)
                    s.shadowBlurRadius = 2
                    s.shadowColor = NSColor.black.withAlphaComponent(0.06)
                    return s
                }()
                iconView.contentTintColor = .secondaryLabelColor
                label.textColor = .labelColor

            case .subtle:
                let alpha: CGFloat = isPressed ? 0.14 : (isHovered ? 0.10 : 0.06)
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
                layer?.borderWidth = 0.5
                layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.28).cgColor
                shadow = nil
                iconView.contentTintColor = .secondaryLabelColor
                label.textColor = .labelColor

            case .accent:
                let tint = NSColor.controlAccentColor
                let alpha: CGFloat = isPressed ? 0.82 : (isHovered ? 0.92 : 1.0)
                layer?.backgroundColor = tint.withAlphaComponent(alpha).cgColor
                layer?.borderWidth = 0
                shadow = {
                    let s = NSShadow()
                    s.shadowOffset = NSSize(width: 0, height: -1)
                    s.shadowBlurRadius = 3
                    s.shadowColor = tint.withAlphaComponent(0.28)
                    return s
                }()
                iconView.contentTintColor = .white
                label.textColor = .white

            case .warning:
                let tint = NSColor.systemOrange
                let alpha: CGFloat = isPressed ? 0.85 : (isHovered ? 0.94 : 1.0)
                layer?.backgroundColor = tint.withAlphaComponent(alpha).cgColor
                layer?.borderWidth = 0
                shadow = nil
                iconView.contentTintColor = .white
                label.textColor = .white
            }
        }
    }
}
