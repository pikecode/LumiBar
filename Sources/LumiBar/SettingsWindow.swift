import AppKit
import LumiBarCore

/// Modern macOS sidebar + grouped-card Settings window (General / Menu Bar Layout / Shortcuts & Privacy).
final class SettingsWindow: NSWindow, NSTableViewDataSource, NSTableViewDelegate {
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
    var onToggleArrangeMode: (() -> Void)?

    let tabView = NSTabView()
    private var activationObserver: NSObjectProtocol?
    private var permissionPollTimer: Timer?

    // Sidebar controls
    private let sidebarButtons: [SidebarNavButton]
    private let sidebarVersionLabel = NSTextField(labelWithString: "")
    private let sidebarUpdateButton = NSButton(title: "", target: nil, action: nil)

    // Pane 0: General (Card 1: Behavior, Card 2: Appearance)
    private let generalHeaderLabel = NSTextField(labelWithString: "")
    private let behaviorCardTitle = NSTextField(labelWithString: "")
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let displayModeRowLabel = NSTextField(labelWithString: "")
    private let displayModePopup = NSPopUpButton()
    private let expandOnHoverCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let autoCollapseRowLabel = NSTextField(labelWithString: "")
    private let autoCollapsePopup = NSPopUpButton()
    private let optionPeekCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    private let appearanceCardTitle = NSTextField(labelWithString: "")
    private let spacingRowLabel = NSTextField(labelWithString: "")
    private let spacingPopup = NSPopUpButton()
    private let restoreSpacingButton = NSButton(title: "", target: nil, action: nil)
    private let spacingHintLabel = NSTextField(wrappingLabelWithString: "")
    private let languageRowLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton()

    // Pane 1: Menu Bar Layout
    private let layoutHeaderLabel = NSTextField(labelWithString: "")
    private let layoutBannerBox = NSView()
    private let layoutBannerLabel = NSTextField(wrappingLabelWithString: "")
    private let layoutBannerButton = NSButton(title: "", target: nil, action: nil)
    private var layoutBannerHeightConstraint: NSLayoutConstraint?
    private let layoutTableView = NSTableView()
    private let layoutScrollView = NSScrollView()
    private let layoutCountLabel = NSTextField(labelWithString: "")
    private let arrangeDividersButton = NSButton(title: "", target: nil, action: nil)
    private let refreshLayoutButton = NSButton(title: "", target: nil, action: nil)
    private var discoveredItems: [BarItemDescriptor] = []
    private var discoveredIcons: [String: NSImage] = [:]
    private var isMovingItem = false

    // Pane 2: Shortcuts & Privacy
    private let privacyHeaderLabel = NSTextField(labelWithString: "")
    private let shortcutsCardTitle = NSTextField(labelWithString: "")
    private let toggleShortcutRowLabel = NSTextField(labelWithString: "")
    private let toggleShortcutBadge = NSTextField(labelWithString: "")
    private let searchShortcutRowLabel = NSTextField(labelWithString: "")
    private let searchShortcutBadge = NSTextField(labelWithString: "")
    private let alwaysHiddenShortcutRowLabel = NSTextField(labelWithString: "")
    private let alwaysHiddenShortcutBadge = NSTextField(labelWithString: "")

    private let permissionsCardTitle = NSTextField(labelWithString: "")
    private let accessibilityRowLabel = NSTextField(labelWithString: "")
    private let accessibilityDescLabel = NSTextField(wrappingLabelWithString: "")
    private let accessibilityStatusBadge = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton(title: "", target: nil, action: nil)

    private let screenRecordingRowLabel = NSTextField(labelWithString: "")
    private let screenRecordingDescLabel = NSTextField(wrappingLabelWithString: "")
    private let screenRecordingStatusBadge = NSTextField(labelWithString: "")
    private let screenRecordingButton = NSButton(title: "", target: nil, action: nil)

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
            SidebarNavButton(symbolName: "gearshape.fill", tag: 0),
            SidebarNavButton(symbolName: "menubar.rectangle", tag: 1),
            SidebarNavButton(symbolName: "lock.shield.fill", tag: 2)
        ]

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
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

    private func startPermissionWatcherIfNeeded() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        let perms = permissionManager.currentSnapshot()
        guard !perms.accessibilityGranted || !perms.screenRecordingGranted else { return }

        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self, self.isVisible else {
                timer.invalidate()
                self?.permissionPollTimer = nil
                return
            }
            let current = self.permissionManager.currentSnapshot()
            let wasHidden = self.layoutBannerBox.isHidden
            if current.accessibilityGranted != wasHidden {
                self.reloadFromState()
            }
            if current.accessibilityGranted && current.screenRecordingGranted {
                timer.invalidate()
                self.permissionPollTimer = nil
            }
        }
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
                self?.discoveredItems = items
                self?.discoveredIcons = icons
                self?.layoutTableView.reloadData()
                self?.updateLayoutCountLabel()
            }
        }
    }

    // MARK: - Window Skeleton

    private func setupLayout() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 500))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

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
            sidebar.widthAnchor.constraint(equalToConstant: 196),

            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            tabView.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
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

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "LumiBar")
        titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        sidebarVersionLabel.font = NSFont.systemFont(ofSize: 11)
        sidebarVersionLabel.textColor = .secondaryLabelColor
        sidebarVersionLabel.alignment = .center
        sidebarVersionLabel.translatesAutoresizingMaskIntoConstraints = false

        let navStack = NSStackView()
        navStack.orientation = .vertical
        navStack.spacing = 4
        navStack.alignment = .leading
        navStack.translatesAutoresizingMaskIntoConstraints = false

        for btn in sidebarButtons {
            btn.target = self
            btn.action = #selector(sidebarNavClicked(_:))
            navStack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalToConstant: 172).isActive = true
        }

        sidebarUpdateButton.bezelStyle = .rounded
        sidebarUpdateButton.controlSize = .small
        sidebarUpdateButton.target = self
        sidebarUpdateButton.action = #selector(checkUpdatesClicked)
        sidebarUpdateButton.translatesAutoresizingMaskIntoConstraints = false

        vfx.addSubview(iconView)
        vfx.addSubview(titleLabel)
        vfx.addSubview(sidebarVersionLabel)
        vfx.addSubview(navStack)
        vfx.addSubview(sidebarUpdateButton)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: vfx.topAnchor, constant: 42),
            iconView.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 52),
            iconView.heightAnchor.constraint(equalToConstant: 52),

            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8),
            titleLabel.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            sidebarVersionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            sidebarVersionLabel.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            navStack.topAnchor.constraint(equalTo: sidebarVersionLabel.bottomAnchor, constant: 24),
            navStack.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            sidebarUpdateButton.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            sidebarUpdateButton.bottomAnchor.constraint(equalTo: vfx.bottomAnchor, constant: -18)
        ])

        return vfx
    }

    // MARK: - Pane 0: General

    private func makeGeneralPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "general")
        let container = NSView()

        generalHeaderLabel.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        generalHeaderLabel.translatesAutoresizingMaskIntoConstraints = false

        // Card 1: Behavior
        behaviorCardTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        behaviorCardTitle.textColor = .secondaryLabelColor
        behaviorCardTitle.translatesAutoresizingMaskIntoConstraints = false

        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginChanged)

        displayModePopup.target = self
        displayModePopup.action = #selector(displayModeChanged)

        expandOnHoverCheckbox.target = self
        expandOnHoverCheckbox.action = #selector(expandOnHoverChanged)

        autoCollapsePopup.target = self
        autoCollapsePopup.action = #selector(autoCollapseChanged)

        optionPeekCheckbox.target = self
        optionPeekCheckbox.action = #selector(optionPeekChanged)

        let behaviorGrid = NSGridView(views: [
            [NSGridCell.emptyContentView, launchAtLoginCheckbox],
            [displayModeRowLabel, displayModePopup],
            [NSGridCell.emptyContentView, expandOnHoverCheckbox],
            [autoCollapseRowLabel, autoCollapsePopup],
            [NSGridCell.emptyContentView, optionPeekCheckbox]
        ])
        behaviorGrid.rowSpacing = 11
        behaviorGrid.columnSpacing = 12
        behaviorGrid.column(at: 0).xPlacement = .trailing
        let behaviorCard = makeCard(containing: behaviorGrid)

        // Card 2: Appearance
        appearanceCardTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        appearanceCardTitle.textColor = .secondaryLabelColor
        appearanceCardTitle.translatesAutoresizingMaskIntoConstraints = false

        spacingPopup.target = self
        spacingPopup.action = #selector(spacingChanged)
        restoreSpacingButton.bezelStyle = .rounded
        restoreSpacingButton.controlSize = .small
        restoreSpacingButton.target = self
        restoreSpacingButton.action = #selector(restoreSpacingClicked)

        let spacingControls = NSStackView(views: [spacingPopup, restoreSpacingButton])
        spacingControls.spacing = 8

        spacingHintLabel.font = NSFont.systemFont(ofSize: 11)
        spacingHintLabel.textColor = .secondaryLabelColor
        spacingHintLabel.maximumNumberOfLines = 2
        spacingHintLabel.preferredMaxLayoutWidth = 320

        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        let appearanceGrid = NSGridView(views: [
            [spacingRowLabel, spacingControls],
            [NSGridCell.emptyContentView, spacingHintLabel],
            [languageRowLabel, languagePopup]
        ])
        appearanceGrid.rowSpacing = 10
        appearanceGrid.columnSpacing = 12
        appearanceGrid.column(at: 0).xPlacement = .trailing
        let appearanceCard = makeCard(containing: appearanceGrid)

        container.addSubview(generalHeaderLabel)
        container.addSubview(behaviorCardTitle)
        container.addSubview(behaviorCard)
        container.addSubview(appearanceCardTitle)
        container.addSubview(appearanceCard)

        NSLayoutConstraint.activate([
            generalHeaderLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            generalHeaderLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),

            behaviorCardTitle.topAnchor.constraint(equalTo: generalHeaderLabel.bottomAnchor, constant: 16),
            behaviorCardTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            behaviorCard.topAnchor.constraint(equalTo: behaviorCardTitle.bottomAnchor, constant: 6),
            behaviorCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            behaviorCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            appearanceCardTitle.topAnchor.constraint(equalTo: behaviorCard.bottomAnchor, constant: 18),
            appearanceCardTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            appearanceCard.topAnchor.constraint(equalTo: appearanceCardTitle.bottomAnchor, constant: 6),
            appearanceCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            appearanceCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24)
        ])

        item.view = container
        return item
    }

    // MARK: - Pane 1: Menu Bar Layout

    private func makeMenuBarLayoutPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "menuBarLayout")
        let container = NSView()

        layoutHeaderLabel.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        layoutHeaderLabel.translatesAutoresizingMaskIntoConstraints = false

        // Permission banner (auto-hidden when granted)
        layoutBannerBox.wantsLayer = true
        layoutBannerBox.layer?.cornerRadius = 10
        layoutBannerBox.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.12).cgColor
        layoutBannerBox.layer?.borderWidth = 0.5
        layoutBannerBox.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.4).cgColor
        layoutBannerBox.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerLabel.font = NSFont.systemFont(ofSize: 12)
        layoutBannerLabel.textColor = .labelColor
        layoutBannerLabel.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerButton.bezelStyle = .rounded
        layoutBannerButton.controlSize = .small
        layoutBannerButton.target = self
        layoutBannerButton.action = #selector(grantAccessibilityClicked)
        layoutBannerButton.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerBox.addSubview(layoutBannerLabel)
        layoutBannerBox.addSubview(layoutBannerButton)

        NSLayoutConstraint.activate([
            layoutBannerLabel.leadingAnchor.constraint(equalTo: layoutBannerBox.leadingAnchor, constant: 12),
            layoutBannerLabel.centerYAnchor.constraint(equalTo: layoutBannerBox.centerYAnchor),
            layoutBannerLabel.trailingAnchor.constraint(lessThanOrEqualTo: layoutBannerButton.leadingAnchor, constant: -10),
            layoutBannerButton.trailingAnchor.constraint(equalTo: layoutBannerBox.trailingAnchor, constant: -10),
            layoutBannerButton.centerYAnchor.constraint(equalTo: layoutBannerBox.centerYAnchor)
        ])

        let appCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        appCol.width = 250
        appCol.minWidth = 140
        let zoneCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("zone"))
        zoneCol.width = 190
        zoneCol.minWidth = 180
        zoneCol.maxWidth = 210

        layoutTableView.addTableColumn(appCol)
        layoutTableView.addTableColumn(zoneCol)
        layoutTableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        layoutTableView.rowHeight = 36
        layoutTableView.usesAlternatingRowBackgroundColors = true
        layoutTableView.selectionHighlightStyle = .none
        layoutTableView.dataSource = self
        layoutTableView.delegate = self

        layoutScrollView.documentView = layoutTableView
        layoutScrollView.hasVerticalScroller = true
        layoutScrollView.borderType = .bezelBorder
        layoutScrollView.wantsLayer = true
        layoutScrollView.layer?.cornerRadius = 8
        layoutScrollView.translatesAutoresizingMaskIntoConstraints = false

        layoutCountLabel.font = NSFont.systemFont(ofSize: 11.5)
        layoutCountLabel.textColor = .secondaryLabelColor
        layoutCountLabel.translatesAutoresizingMaskIntoConstraints = false

        arrangeDividersButton.bezelStyle = .rounded
        arrangeDividersButton.controlSize = .small
        arrangeDividersButton.target = self
        arrangeDividersButton.action = #selector(arrangeDividersClicked)
        arrangeDividersButton.translatesAutoresizingMaskIntoConstraints = false

        refreshLayoutButton.bezelStyle = .rounded
        refreshLayoutButton.controlSize = .small
        refreshLayoutButton.target = self
        refreshLayoutButton.action = #selector(refreshLayoutClicked)
        refreshLayoutButton.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(layoutHeaderLabel)
        container.addSubview(layoutBannerBox)
        container.addSubview(layoutScrollView)
        container.addSubview(layoutCountLabel)
        container.addSubview(arrangeDividersButton)
        container.addSubview(refreshLayoutButton)

        let bannerHeight = layoutBannerBox.heightAnchor.constraint(equalToConstant: 42)
        self.layoutBannerHeightConstraint = bannerHeight

        NSLayoutConstraint.activate([
            layoutHeaderLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            layoutHeaderLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),

            layoutBannerBox.topAnchor.constraint(equalTo: layoutHeaderLabel.bottomAnchor, constant: 10),
            layoutBannerBox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            layoutBannerBox.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            bannerHeight,

            layoutScrollView.topAnchor.constraint(equalTo: layoutBannerBox.bottomAnchor, constant: 10),
            layoutScrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            layoutScrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            layoutScrollView.bottomAnchor.constraint(equalTo: refreshLayoutButton.topAnchor, constant: -12),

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
        let container = NSView()

        privacyHeaderLabel.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        privacyHeaderLabel.translatesAutoresizingMaskIntoConstraints = false

        shortcutsCardTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        shortcutsCardTitle.textColor = .secondaryLabelColor
        shortcutsCardTitle.translatesAutoresizingMaskIntoConstraints = false

        for badge in [toggleShortcutBadge, searchShortcutBadge, alwaysHiddenShortcutBadge] {
            styleShortcutBadge(badge)
        }

        let shortcutGrid = NSGridView(views: [
            [toggleShortcutRowLabel, toggleShortcutBadge],
            [searchShortcutRowLabel, searchShortcutBadge],
            [alwaysHiddenShortcutRowLabel, alwaysHiddenShortcutBadge]
        ])
        shortcutGrid.rowSpacing = 12
        shortcutGrid.columnSpacing = 16
        shortcutGrid.column(at: 0).xPlacement = .leading
        shortcutGrid.column(at: 1).xPlacement = .trailing
        let shortcutsCard = makeCard(containing: shortcutGrid)

        permissionsCardTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        permissionsCardTitle.textColor = .secondaryLabelColor
        permissionsCardTitle.translatesAutoresizingMaskIntoConstraints = false

        accessibilityRowLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        accessibilityDescLabel.font = NSFont.systemFont(ofSize: 11)
        accessibilityDescLabel.textColor = .secondaryLabelColor
        accessibilityDescLabel.preferredMaxLayoutWidth = 250
        accessibilityButton.bezelStyle = .rounded
        accessibilityButton.controlSize = .small
        accessibilityButton.target = self
        accessibilityButton.action = #selector(grantAccessibilityClicked)

        screenRecordingRowLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        screenRecordingDescLabel.font = NSFont.systemFont(ofSize: 11)
        screenRecordingDescLabel.textColor = .secondaryLabelColor
        screenRecordingDescLabel.preferredMaxLayoutWidth = 250
        screenRecordingButton.bezelStyle = .rounded
        screenRecordingButton.controlSize = .small
        screenRecordingButton.target = self
        screenRecordingButton.action = #selector(grantScreenRecordingClicked)

        let accInfo = NSStackView(views: [accessibilityRowLabel, accessibilityDescLabel])
        accInfo.orientation = .vertical
        accInfo.alignment = .leading
        accInfo.spacing = 2
        let accTrailing = NSStackView(views: [accessibilityStatusBadge, accessibilityButton])
        accTrailing.spacing = 8

        let scrInfo = NSStackView(views: [screenRecordingRowLabel, screenRecordingDescLabel])
        scrInfo.orientation = .vertical
        scrInfo.alignment = .leading
        scrInfo.spacing = 2
        let scrTrailing = NSStackView(views: [screenRecordingStatusBadge, screenRecordingButton])
        scrTrailing.spacing = 8

        let permGrid = NSGridView(views: [
            [accInfo, accTrailing],
            [scrInfo, scrTrailing]
        ])
        permGrid.rowSpacing = 16
        permGrid.columnSpacing = 12
        permGrid.column(at: 1).xPlacement = .trailing
        let permissionsCard = makeCard(containing: permGrid)

        container.addSubview(privacyHeaderLabel)
        container.addSubview(shortcutsCardTitle)
        container.addSubview(shortcutsCard)
        container.addSubview(permissionsCardTitle)
        container.addSubview(permissionsCard)

        NSLayoutConstraint.activate([
            privacyHeaderLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            privacyHeaderLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),

            shortcutsCardTitle.topAnchor.constraint(equalTo: privacyHeaderLabel.bottomAnchor, constant: 16),
            shortcutsCardTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            shortcutsCard.topAnchor.constraint(equalTo: shortcutsCardTitle.bottomAnchor, constant: 6),
            shortcutsCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            shortcutsCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            permissionsCardTitle.topAnchor.constraint(equalTo: shortcutsCard.bottomAnchor, constant: 18),
            permissionsCardTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            permissionsCard.topAnchor.constraint(equalTo: permissionsCardTitle.bottomAnchor, constant: 6),
            permissionsCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            permissionsCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24)
        ])

        item.view = container
        return item
    }

    private func makeCard(containing inner: NSView) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func styleShortcutBadge(_ label: NSTextField) {
        label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.wantsLayer = true
        label.layer?.cornerRadius = 6
        label.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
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
            sidebarButtons[idx].title = text
        }

        sidebarVersionLabel.stringValue = "v\(updateChecker.currentVersion) • MIT"
        sidebarUpdateButton.title = L10n.text(zh: "检查更新", en: "Check Updates", language: lang)

        // Pane 0: General
        generalHeaderLabel.stringValue = tabLabels[0]
        behaviorCardTitle.stringValue = L10n.text(zh: "行为与展开方式", en: "Behavior & Triggers", language: lang)
        launchAtLoginCheckbox.title = L10n.text(zh: "开机自动启动 LumiBar", en: "Launch LumiBar at Login", language: lang)
        launchAtLoginCheckbox.state = launchAtLoginManager.isEnabled ? .on : .off

        displayModeRowLabel.stringValue = L10n.text(zh: "展示模式：", en: "Display Mode:", language: lang)
        displayModePopup.removeAllItems()
        displayModePopup.addItems(withTitles: [
            L10n.text(zh: "自动（刘海屏悬浮条 / 外接屏原位展开）", en: "Auto (Floating on Notch / Inline External)", language: lang),
            L10n.text(zh: "普通模式（原位展开）", en: "Inline Expansion", language: lang),
            L10n.text(zh: "聚合模式（悬浮毛玻璃条）", en: "Floating Bar (Fusion Mode)", language: lang)
        ])
        displayModePopup.selectItem(at: BarDisplayMode.allCases.firstIndex(of: settings.displayMode) ?? 0)

        expandOnHoverCheckbox.title = L10n.text(
            zh: "光标移入菜单栏停留 0.3 秒自动展开",
            en: "Auto-expand when hovering menu bar (0.3s)",
            language: lang
        )
        expandOnHoverCheckbox.state = settings.expandOnHover ? .on : .off

        autoCollapseRowLabel.stringValue = L10n.text(zh: "自动收起：", en: "Auto-Collapse:", language: lang)
        autoCollapsePopup.removeAllItems()
        autoCollapsePopup.addItems(withTitles: [
            L10n.text(zh: "3 秒后自动收起", en: "After 3 seconds", language: lang),
            L10n.text(zh: "5 秒后自动收起", en: "After 5 seconds", language: lang),
            L10n.text(zh: "10 秒后自动收起", en: "After 10 seconds", language: lang),
            L10n.text(zh: "仅手动收起", en: "Manual only", language: lang)
        ])
        autoCollapsePopup.selectItem(at: AutoCollapseDelay.allCases.firstIndex(of: settings.autoCollapseDelay) ?? 1)

        optionPeekCheckbox.title = L10n.text(
            zh: "光标位于菜单栏时按住 ⌥ 临时展开永久隐藏区",
            en: "Hold ⌥ while cursor is in menu bar to peek Always-Hidden",
            language: lang
        )
        optionPeekCheckbox.state = settings.showAlwaysHiddenWithOptionKey ? .on : .off

        appearanceCardTitle.stringValue = L10n.text(zh: "菜单栏间距与语言", en: "Spacing & Language", language: lang)
        spacingRowLabel.stringValue = L10n.text(zh: "图标间隙：", en: "Icon Spacing:", language: lang)
        spacingPopup.removeAllItems()
        spacingPopup.addItems(withTitles: [
            L10n.text(zh: "系统默认", en: "System Default", language: lang),
            L10n.text(zh: "紧凑 (6pt)", en: "Compact (6pt)", language: lang),
            L10n.text(zh: "极简超紧 (2pt)", en: "Ultra-Compact (2pt)", language: lang)
        ])
        spacingPopup.selectItem(at: MenuBarSpacingPreset.allCases.firstIndex(of: settings.spacingPreset) ?? 0)
        restoreSpacingButton.title = L10n.text(zh: "恢复默认", en: "Restore", language: lang)
        spacingHintLabel.stringValue = L10n.text(
            zh: "写入系统 NSStatusItemSpacing，新启动应用或重新登录后全面生效。",
            en: "Writes global NSStatusItemSpacing; applies to newly launched apps or after re-login.",
            language: lang
        )

        languageRowLabel.stringValue = L10n.text(zh: "界面语言：", en: "Language:", language: lang)
        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: settings.language) ?? 0)

        // Pane 1: Menu Bar Layout
        layoutHeaderLabel.stringValue = tabLabels[1]
        layoutBannerBox.isHidden = perms.accessibilityGranted
        layoutBannerHeightConstraint?.constant = perms.accessibilityGranted ? 0 : 42
        layoutBannerLabel.stringValue = L10n.text(
            zh: "需要「辅助功能」权限才能点击切换图标分组（也可直接按住 ⌘ 手动拖动）",
            en: "Grant Accessibility to move items with one click (or ⌘-drag in the menu bar).",
            language: lang
        )
        layoutBannerButton.title = L10n.text(zh: "前往授权", en: "Grant", language: lang)

        if layoutTableView.tableColumns.count == 2 {
            layoutTableView.tableColumns[0].title = L10n.text(zh: "应用图标", en: "Menu Bar Item", language: lang)
            layoutTableView.tableColumns[1].title = L10n.text(zh: "显示位置（常驻 / 隐藏 / 永久）", en: "Section (Visible / Hidden / Always)", language: lang)
        }
        arrangeDividersButton.title = L10n.text(zh: "展开分隔符", en: "Show Dividers", language: lang)
        refreshLayoutButton.title = L10n.text(zh: "刷新列表", en: "Refresh", language: lang)
        updateLayoutCountLabel()

        // Pane 2: Shortcuts & Privacy
        privacyHeaderLabel.stringValue = tabLabels[2]
        shortcutsCardTitle.stringValue = L10n.text(zh: "全局快捷键", en: "Global Shortcuts", language: lang)
        toggleShortcutRowLabel.stringValue = L10n.text(zh: "展开 / 收起隐藏区", en: "Toggle Hidden Items", language: lang)
        toggleShortcutBadge.stringValue = " \(settings.toggleShortcut.displayString) "
        searchShortcutRowLabel.stringValue = L10n.text(zh: "全局搜索菜单栏图标", en: "Search Menu Bar Items", language: lang)
        searchShortcutBadge.stringValue = " \(settings.searchShortcut.displayString) "
        alwaysHiddenShortcutRowLabel.stringValue = L10n.text(zh: "切换永久隐藏区", en: "Toggle Always-Hidden", language: lang)
        alwaysHiddenShortcutBadge.stringValue = " \(settings.alwaysHiddenShortcut.displayString) "

        permissionsCardTitle.stringValue = L10n.text(zh: "系统隐私权限", en: "macOS Privacy Permissions", language: lang)
        accessibilityRowLabel.stringValue = L10n.text(zh: "辅助功能（Accessibility）", en: "Accessibility", language: lang)
        accessibilityDescLabel.stringValue = L10n.text(
            zh: "用于在「菜单栏布局」中一键移动图标，以及悬浮条无闪烁转发点击。",
            en: "Enables one-click item moving in Layout and zero-flicker click forwarding.",
            language: lang
        )
        accessibilityStatusBadge.stringValue = perms.accessibilityGranted
            ? L10n.text(zh: "● 已授权", en: "● Granted", language: lang)
            : L10n.text(zh: "○ 未授权", en: "○ Not Granted", language: lang)
        accessibilityStatusBadge.textColor = perms.accessibilityGranted ? .systemGreen : .systemOrange
        accessibilityButton.title = L10n.text(zh: "打开设置", en: "Open Settings", language: lang)

        screenRecordingRowLabel.stringValue = L10n.text(zh: "屏幕录制（Screen Recording）", en: "Screen Recording", language: lang)
        screenRecordingDescLabel.stringValue = L10n.text(
            zh: "仅在打开聚合悬浮条时按需截取实时状态图标（未授权时自动用应用图标代替）。",
            en: "Captures live status icons on demand for the floating bar (falls back to app icons).",
            language: lang
        )
        screenRecordingStatusBadge.stringValue = perms.screenRecordingGranted
            ? L10n.text(zh: "● 已授权", en: "● Granted", language: lang)
            : L10n.text(zh: "○ 未授权", en: "○ Optional", language: lang)
        screenRecordingStatusBadge.textColor = perms.screenRecordingGranted ? .systemGreen : .secondaryLabelColor
        screenRecordingButton.title = L10n.text(zh: "打开设置", en: "Open Settings", language: lang)
    }

    private func updateLayoutCountLabel() {
        let lang = settingsStore.load().language
        let hiddenCount = discoveredItems.filter { $0.section == .hidden }.count
        let alwaysCount = discoveredItems.filter { $0.section == .alwaysHidden }.count
        layoutCountLabel.stringValue = L10n.text(
            zh: "共 \(discoveredItems.count) 项 · 隐藏 \(hiddenCount) · 永久隐藏 \(alwaysCount)",
            en: "\(discoveredItems.count) items · \(hiddenCount) hidden · \(alwaysCount) always-hidden",
            language: lang
        )
    }

    // MARK: - Actions

    @objc private func sidebarNavClicked(_ sender: NSButton) {
        selectPane(sender.tag)
    }

    @objc private func displayModeChanged() {
        var settings = settingsStore.load()
        let idx = displayModePopup.indexOfSelectedItem
        if idx >= 0, idx < BarDisplayMode.allCases.count {
            settings.displayMode = BarDisplayMode.allCases[idx]
            settingsStore.save(settings)
            onSettingsChanged?(settings)
        }
    }

    @objc private func expandOnHoverChanged() {
        var settings = settingsStore.load()
        settings.expandOnHover = expandOnHoverCheckbox.state == .on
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
        settings.showAlwaysHiddenWithOptionKey = optionPeekCheckbox.state == .on
        settingsStore.save(settings)
        onSettingsChanged?(settings)
    }

    @objc private func spacingChanged() {
        let idx = spacingPopup.indexOfSelectedItem
        guard idx >= 0, idx < MenuBarSpacingPreset.allCases.count else { return }
        applySpacingPreset(MenuBarSpacingPreset.allCases[idx])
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
            layoutTableView.reloadData()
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

    @objc private func arrangeDividersClicked() {
        onToggleArrangeMode?()
    }

    @objc private func refreshLayoutClicked() {
        refreshDiscoveredItems()
    }

    @objc private func sectionSegmentChanged(_ sender: NSSegmentedControl) {
        let row = sender.tag
        guard row >= 0, row < discoveredItems.count else { return }
        let item = discoveredItems[row]
        let target: BarSection
        switch sender.selectedSegment {
        case 1: target = .hidden
        case 2: target = .alwaysHidden
        default: target = .visible
        }
        guard target != item.section else { return }
        applySectionChange(item: item, to: target)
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
                    self.onStatusMessage?(L10n.text(
                        zh: "「\(item.displayName)」属于 macOS 固定系统项，无法拖动移动",
                        en: "\"\(item.displayName)\" is locked by macOS and cannot be moved",
                        language: lang
                    ))
                }
                self.reloadFromState()
                self.refreshDiscoveredItems()
            }
        }
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        discoveredItems.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < discoveredItems.count, let colID = tableColumn?.identifier.rawValue else { return nil }
        let item = discoveredItems[row]
        let lang = settingsStore.load().language

        if colID == "zone" {
            let labels = [
                L10n.text(zh: "常驻", en: "Visible", language: lang),
                L10n.text(zh: "隐藏", en: "Hidden", language: lang),
                L10n.text(zh: "永久", en: "Always", language: lang)
            ]
            let seg = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: self, action: #selector(sectionSegmentChanged(_:)))
            seg.segmentStyle = .rounded
            seg.controlSize = .small
            seg.tag = row
            switch item.section {
            case .visible: seg.selectedSegment = 0
            case .hidden: seg.selectedSegment = 1
            case .alwaysHidden: seg.selectedSegment = 2
            }
            let wrapper = NSView()
            seg.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(seg)
            NSLayoutConstraint.activate([
                seg.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                seg.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -6),
                seg.leadingAnchor.constraint(greaterThanOrEqualTo: wrapper.leadingAnchor, constant: 4)
            ])
            return wrapper
        }

        let cell = NSTableCellView()
        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyDown
        if let captured = discoveredIcons[item.id] {
            iconView.image = captured
        } else if let bundleID = item.bundleIdentifier,
                  let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            iconView.image = NSWorkspace.shared.icon(forFile: appURL.path)
        } else {
            iconView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName)
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: item.displayName)
        label.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(iconView)
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}

private final class SidebarNavButton: NSButton {
    var isSelectedNav: Bool = false {
        didSet { updateAppearance() }
    }

    init(symbolName: String, tag: Int) {
        super.init(frame: .zero)
        self.tag = tag
        self.isBordered = false
        self.imagePosition = .imageLeading
        self.alignment = .left
        self.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32)
        ])
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateAppearance() {
        if isSelectedNav {
            layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            contentTintColor = .white
            attributedTitle = NSAttributedString(
                string: "  \(title.trimmingCharacters(in: .whitespaces))",
                attributes: [
                    .foregroundColor: NSColor.white,
                    .font: NSFont.systemFont(ofSize: 13, weight: .medium)
                ]
            )
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            contentTintColor = .secondaryLabelColor
            attributedTitle = NSAttributedString(
                string: "  \(title.trimmingCharacters(in: .whitespaces))",
                attributes: [
                    .foregroundColor: NSColor.labelColor,
                    .font: NSFont.systemFont(ofSize: 13, weight: .regular)
                ]
            )
        }
    }

    override var title: String {
        didSet { updateAppearance() }
    }
}
