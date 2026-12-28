import AppKit
import LumiBarCore

/// Refined macOS Sonoma/Sequoia-style Settings window with vibrancy sidebar,
/// inset grouped cards, native NSSwitches, keycap badges, and searchable layout manager.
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
    var onToggleArrangeMode: (() -> Void)?

    let tabView = NSTabView()
    private var activationObserver: NSObjectProtocol?
    private var permissionPollTimer: Timer?

    // Sidebar controls
    private let sidebarButtons: [SidebarNavButton]
    private let sidebarVersionPill = NSTextField(labelWithString: "")
    private let sidebarUpdateButton = NSButton(title: "", target: nil, action: nil)

    // Pane 0: General
    private let generalHeaderLabel = NSTextField(labelWithString: "")
    private let generalSubheaderLabel = NSTextField(labelWithString: "")
    private let behaviorSectionTitle = NSTextField(labelWithString: "")
    private let launchTitleLabel = NSTextField(labelWithString: "")
    private let launchSubtitleLabel = NSTextField(labelWithString: "")
    private let launchSwitch = NSSwitch()

    private let displayModeTitleLabel = NSTextField(labelWithString: "")
    private let displayModeSubtitleLabel = NSTextField(labelWithString: "")
    private let displayModeSegment = NSSegmentedControl()

    private let hoverTitleLabel = NSTextField(labelWithString: "")
    private let hoverSubtitleLabel = NSTextField(labelWithString: "")
    private let hoverSwitch = NSSwitch()

    private let autoCollapseTitleLabel = NSTextField(labelWithString: "")
    private let autoCollapsePopup = NSPopUpButton()

    private let optionPeekTitleLabel = NSTextField(labelWithString: "")
    private let optionPeekSubtitleLabel = NSTextField(labelWithString: "")
    private let optionPeekSwitch = NSSwitch()

    private let appearanceSectionTitle = NSTextField(labelWithString: "")
    private let spacingTitleLabel = NSTextField(labelWithString: "")
    private let spacingSubtitleLabel = NSTextField(labelWithString: "")
    private let spacingSegment = NSSegmentedControl()
    private let languageTitleLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton()

    // Pane 1: Menu Bar Layout
    private let layoutHeaderLabel = NSTextField(labelWithString: "")
    private let layoutSubheaderLabel = NSTextField(labelWithString: "")
    private let layoutSearchField = NSSearchField()
    private let layoutBannerBox = NSView()
    private let layoutBannerLabel = NSTextField(wrappingLabelWithString: "")
    private let layoutBannerButton = NSButton(title: "", target: nil, action: nil)
    private var layoutBannerHeightConstraint: NSLayoutConstraint?
    private let layoutTableView = NSTableView()
    private let layoutScrollView = NSScrollView()
    private let layoutCountLabel = NSTextField(labelWithString: "")
    private let arrangeDividersButton = NSButton(title: "", target: nil, action: nil)
    private let refreshLayoutButton = NSButton(title: "", target: nil, action: nil)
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
    private let accessibilityButton = NSButton(title: "", target: nil, action: nil)

    private let screenRecordingRowLabel = NSTextField(labelWithString: "")
    private let screenRecordingDescLabel = NSTextField(wrappingLabelWithString: "")
    private let screenRecordingStatusPill = StatusPillView()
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
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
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
        let base: [BarItemDescriptor]
        if q.isEmpty {
            base = allDiscoveredItems
        } else {
            base = BarItemMatcher.search(query: q, in: allDiscoveredItems).map(\.item)
        }
        // Keep movable items at the top and macOS system-locked items neatly at the bottom.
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

    // MARK: - Window Skeleton

    private func setupLayout() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 540))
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
            sidebar.widthAnchor.constraint(equalToConstant: 204),

            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            tabView.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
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
            s.shadowOffset = NSSize(width: 0, height: -2)
            s.shadowBlurRadius = 8
            s.shadowColor = NSColor.black.withAlphaComponent(0.22)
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
        titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        sidebarVersionPill.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)
        sidebarVersionPill.textColor = .secondaryLabelColor
        sidebarVersionPill.alignment = .center
        sidebarVersionPill.wantsLayer = true
        sidebarVersionPill.layer?.cornerRadius = 9
        sidebarVersionPill.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        sidebarVersionPill.translatesAutoresizingMaskIntoConstraints = false

        let navStack = NSStackView()
        navStack.orientation = .vertical
        navStack.spacing = 4
        navStack.alignment = .leading
        navStack.translatesAutoresizingMaskIntoConstraints = false

        for btn in sidebarButtons {
            btn.target = self
            btn.action = #selector(sidebarNavClicked(_:))
            navStack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalToConstant: 176).isActive = true
        }

        let footerDivider = NSBox()
        footerDivider.boxType = .separator
        footerDivider.translatesAutoresizingMaskIntoConstraints = false

        sidebarUpdateButton.bezelStyle = .rounded
        sidebarUpdateButton.controlSize = .small
        sidebarUpdateButton.target = self
        sidebarUpdateButton.action = #selector(checkUpdatesClicked)
        sidebarUpdateButton.translatesAutoresizingMaskIntoConstraints = false

        vfx.addSubview(iconContainer)
        vfx.addSubview(titleLabel)
        vfx.addSubview(sidebarVersionPill)
        vfx.addSubview(navStack)
        vfx.addSubview(footerDivider)
        vfx.addSubview(sidebarUpdateButton)

        NSLayoutConstraint.activate([
            iconContainer.topAnchor.constraint(equalTo: vfx.topAnchor, constant: 42),
            iconContainer.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            iconContainer.widthAnchor.constraint(equalToConstant: 56),
            iconContainer.heightAnchor.constraint(equalToConstant: 56),

            titleLabel.topAnchor.constraint(equalTo: iconContainer.bottomAnchor, constant: 10),
            titleLabel.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            sidebarVersionPill.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            sidebarVersionPill.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            sidebarVersionPill.widthAnchor.constraint(greaterThanOrEqualToConstant: 86),
            sidebarVersionPill.heightAnchor.constraint(equalToConstant: 18),

            navStack.topAnchor.constraint(equalTo: sidebarVersionPill.bottomAnchor, constant: 24),
            navStack.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: vfx.leadingAnchor, constant: 16),
            footerDivider.trailingAnchor.constraint(equalTo: vfx.trailingAnchor, constant: -16),
            footerDivider.bottomAnchor.constraint(equalTo: sidebarUpdateButton.topAnchor, constant: -12),

            sidebarUpdateButton.centerXAnchor.constraint(equalTo: vfx.centerXAnchor),
            sidebarUpdateButton.bottomAnchor.constraint(equalTo: vfx.bottomAnchor, constant: -16)
        ])

        return vfx
    }

    // MARK: - Pane 0: General (Inset Grouped Rows + NSSwitch)

    private func makeGeneralPane() -> NSTabViewItem {
        let item = NSTabViewItem(identifier: "general")
        let container = NSView()

        let headerStack = makeHeaderStack(title: generalHeaderLabel, subtitle: generalSubheaderLabel)

        launchSwitch.controlSize = .small
        launchSwitch.target = self
        launchSwitch.action = #selector(launchAtLoginChanged)

        displayModeSegment.segmentCount = 3
        displayModeSegment.trackingMode = .selectOne
        displayModeSegment.segmentStyle = .rounded
        displayModeSegment.controlSize = .small
        displayModeSegment.target = self
        displayModeSegment.action = #selector(displayModeSegmentChanged)

        hoverSwitch.controlSize = .small
        hoverSwitch.target = self
        hoverSwitch.action = #selector(expandOnHoverChanged)

        autoCollapsePopup.controlSize = .small
        autoCollapsePopup.target = self
        autoCollapsePopup.action = #selector(autoCollapseChanged)

        optionPeekSwitch.controlSize = .small
        optionPeekSwitch.target = self
        optionPeekSwitch.action = #selector(optionPeekChanged)

        let behaviorCard = makeGroupedCard(rows: [
            makeSettingRow(title: launchTitleLabel, subtitle: launchSubtitleLabel, control: launchSwitch),
            makeSettingRow(title: displayModeTitleLabel, subtitle: displayModeSubtitleLabel, control: displayModeSegment),
            makeSettingRow(title: hoverTitleLabel, subtitle: hoverSubtitleLabel, control: hoverSwitch),
            makeSettingRow(title: autoCollapseTitleLabel, subtitle: nil, control: autoCollapsePopup),
            makeSettingRow(title: optionPeekTitleLabel, subtitle: optionPeekSubtitleLabel, control: optionPeekSwitch)
        ])

        spacingSegment.segmentCount = 3
        spacingSegment.trackingMode = .selectOne
        spacingSegment.segmentStyle = .rounded
        spacingSegment.controlSize = .small
        spacingSegment.target = self
        spacingSegment.action = #selector(spacingSegmentChanged)

        languagePopup.controlSize = .small
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        let appearanceCard = makeGroupedCard(rows: [
            makeSettingRow(title: spacingTitleLabel, subtitle: spacingSubtitleLabel, control: spacingSegment),
            makeSettingRow(title: languageTitleLabel, subtitle: nil, control: languagePopup)
        ])

        styleSectionTitle(behaviorSectionTitle)
        styleSectionTitle(appearanceSectionTitle)

        container.addSubview(headerStack)
        container.addSubview(behaviorSectionTitle)
        container.addSubview(behaviorCard)
        container.addSubview(appearanceSectionTitle)
        container.addSubview(appearanceCard)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            headerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            behaviorSectionTitle.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 16),
            behaviorSectionTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            behaviorCard.topAnchor.constraint(equalTo: behaviorSectionTitle.bottomAnchor, constant: 6),
            behaviorCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            behaviorCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            appearanceSectionTitle.topAnchor.constraint(equalTo: behaviorCard.bottomAnchor, constant: 18),
            appearanceSectionTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            appearanceCard.topAnchor.constraint(equalTo: appearanceSectionTitle.bottomAnchor, constant: 6),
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

        let headerStack = makeHeaderStack(title: layoutHeaderLabel, subtitle: layoutSubheaderLabel)

        layoutSearchField.controlSize = .small
        layoutSearchField.delegate = self
        layoutSearchField.translatesAutoresizingMaskIntoConstraints = false

        // Permission banner
        layoutBannerBox.wantsLayer = true
        layoutBannerBox.layer?.cornerRadius = 10
        layoutBannerBox.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.10).cgColor
        layoutBannerBox.layer?.borderWidth = 0.5
        layoutBannerBox.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.35).cgColor
        layoutBannerBox.translatesAutoresizingMaskIntoConstraints = false

        let bannerIcon = NSImageView()
        bannerIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        bannerIcon.contentTintColor = .systemOrange
        bannerIcon.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerLabel.font = NSFont.systemFont(ofSize: 11.5)
        layoutBannerLabel.textColor = .labelColor
        layoutBannerLabel.preferredMaxLayoutWidth = 340
        layoutBannerLabel.translatesAutoresizingMaskIntoConstraints = false

        layoutBannerButton.bezelStyle = .rounded
        layoutBannerButton.controlSize = .small
        layoutBannerButton.target = self
        layoutBannerButton.action = #selector(grantAccessibilityClicked)
        layoutBannerButton.translatesAutoresizingMaskIntoConstraints = false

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

        // Rounded card container around table view (no legacy beveled border)
        let tableCard = NSView()
        tableCard.wantsLayer = true
        tableCard.layer?.cornerRadius = 12
        tableCard.layer?.masksToBounds = true
        tableCard.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        tableCard.layer?.borderWidth = 0.5
        tableCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.3).cgColor
        tableCard.translatesAutoresizingMaskIntoConstraints = false

        let appCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        appCol.width = 270
        appCol.minWidth = 160
        let zoneCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("zone"))
        zoneCol.width = 200
        zoneCol.minWidth = 185
        zoneCol.maxWidth = 215

        layoutTableView.addTableColumn(appCol)
        layoutTableView.addTableColumn(zoneCol)
        layoutTableView.headerView = nil
        layoutTableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        layoutTableView.rowHeight = 44
        layoutTableView.intercellSpacing = NSSize(width: 0, height: 1)
        layoutTableView.gridStyleMask = [.solidHorizontalGridLineMask]
        layoutTableView.gridColor = NSColor.separatorColor.withAlphaComponent(0.18)
        layoutTableView.backgroundColor = .clear
        layoutTableView.selectionHighlightStyle = .none
        layoutTableView.dataSource = self
        layoutTableView.delegate = self

        layoutScrollView.documentView = layoutTableView
        layoutScrollView.hasVerticalScroller = true
        layoutScrollView.drawsBackground = false
        layoutScrollView.borderType = .noBorder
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

        container.addSubview(headerStack)
        container.addSubview(layoutSearchField)
        container.addSubview(layoutBannerBox)
        container.addSubview(tableCard)
        container.addSubview(layoutCountLabel)
        container.addSubview(arrangeDividersButton)
        container.addSubview(refreshLayoutButton)

        let bannerHeight = layoutBannerBox.heightAnchor.constraint(equalToConstant: 44)
        self.layoutBannerHeightConstraint = bannerHeight

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            headerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: layoutSearchField.leadingAnchor, constant: -12),

            layoutSearchField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            layoutSearchField.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor),
            layoutSearchField.widthAnchor.constraint(equalToConstant: 165),

            layoutBannerBox.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 12),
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
        let container = NSView()

        let headerStack = makeHeaderStack(title: privacyHeaderLabel, subtitle: privacySubheaderLabel)

        styleSectionTitle(shortcutsSectionTitle)
        styleSectionTitle(permissionsSectionTitle)

        for stack in [toggleShortcutCaps, searchShortcutCaps, alwaysHiddenShortcutCaps] {
            stack.orientation = .horizontal
            stack.spacing = 4
            stack.alignment = .centerY
        }

        let shortcutsCard = makeGroupedCard(rows: [
            makeSettingRow(title: toggleShortcutRowLabel, subtitle: nil, control: toggleShortcutCaps),
            makeSettingRow(title: searchShortcutRowLabel, subtitle: nil, control: searchShortcutCaps),
            makeSettingRow(title: alwaysHiddenShortcutRowLabel, subtitle: nil, control: alwaysHiddenShortcutCaps)
        ])

        accessibilityButton.bezelStyle = .rounded
        accessibilityButton.controlSize = .small
        accessibilityButton.target = self
        accessibilityButton.action = #selector(grantAccessibilityClicked)

        screenRecordingButton.bezelStyle = .rounded
        screenRecordingButton.controlSize = .small
        screenRecordingButton.target = self
        screenRecordingButton.action = #selector(grantScreenRecordingClicked)

        let accTrailing = NSStackView(views: [accessibilityStatusPill, accessibilityButton])
        accTrailing.spacing = 8
        accTrailing.alignment = .centerY

        let scrTrailing = NSStackView(views: [screenRecordingStatusPill, screenRecordingButton])
        scrTrailing.spacing = 8
        scrTrailing.alignment = .centerY

        let permissionsCard = makeGroupedCard(rows: [
            makeSettingRow(title: accessibilityRowLabel, subtitle: accessibilityDescLabel, control: accTrailing),
            makeSettingRow(title: screenRecordingRowLabel, subtitle: screenRecordingDescLabel, control: scrTrailing)
        ])

        container.addSubview(headerStack)
        container.addSubview(shortcutsSectionTitle)
        container.addSubview(shortcutsCard)
        container.addSubview(permissionsSectionTitle)
        container.addSubview(permissionsCard)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            headerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            headerStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            shortcutsSectionTitle.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 16),
            shortcutsSectionTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            shortcutsCard.topAnchor.constraint(equalTo: shortcutsSectionTitle.bottomAnchor, constant: 6),
            shortcutsCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            shortcutsCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            permissionsSectionTitle.topAnchor.constraint(equalTo: shortcutsCard.bottomAnchor, constant: 18),
            permissionsSectionTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 28),

            permissionsCard.topAnchor.constraint(equalTo: permissionsSectionTitle.bottomAnchor, constant: 6),
            permissionsCard.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            permissionsCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24)
        ])

        item.view = container
        return item
    }

    // MARK: - Reusable Craft Components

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
        label.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
    }

    private func makeSettingRow(title: NSTextField, subtitle: NSTextField?, control: NSView) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        title.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        title.textColor = .labelColor

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(title)

        if let subtitle {
            subtitle.font = NSFont.systemFont(ofSize: 11)
            subtitle.textColor = .secondaryLabelColor
            subtitle.preferredMaxLayoutWidth = 280
            textStack.addArrangedSubview(subtitle)
        }

        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)

        row.addSubview(textStack)
        row.addSubview(control)

        NSLayoutConstraint.activate([
            textStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 10),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -10),
            textStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -14),

            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }

    private func makeGroupedCard(rows: [NSView]) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.3).cgColor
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
                    sep.leadingAnchor.constraint(equalTo: sepWrap.leadingAnchor, constant: 14),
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
            let cap = KeycapBadge(text: String(char))
            stack.addArrangedSubview(cap)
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
            sidebarButtons[idx].title = text
        }

        sidebarVersionPill.stringValue = "v\(updateChecker.currentVersion) · MIT"
        sidebarUpdateButton.title = L10n.text(zh: "检查更新", en: "Check Updates", language: lang)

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
        displayModeSubtitleLabel.stringValue = L10n.text(zh: "刘海屏推荐「自动」或「聚合悬浮条」", en: "Auto uses floating bar on notched screens", language: lang)
        displayModeSegment.setLabel(L10n.text(zh: "自动", en: "Auto", language: lang), forSegment: 0)
        displayModeSegment.setLabel(L10n.text(zh: "原位展开", en: "Inline", language: lang), forSegment: 1)
        displayModeSegment.setLabel(L10n.text(zh: "悬浮条", en: "Floating", language: lang), forSegment: 2)
        displayModeSegment.selectedSegment = BarDisplayMode.allCases.firstIndex(of: settings.displayMode) ?? 0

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

        appearanceSectionTitle.stringValue = L10n.text(zh: "外观与语言", en: "APPEARANCE & LANGUAGE", language: lang)
        spacingTitleLabel.stringValue = L10n.text(zh: "菜单栏图标间距", en: "Icon Spacing", language: lang)
        spacingSubtitleLabel.stringValue = L10n.text(zh: "紧凑模式可为刘海屏多腾出 4–5 个图标空间", en: "Compact spacing frees room for 4–5 extra icons", language: lang)
        spacingSegment.setLabel(L10n.text(zh: "默认", en: "Default", language: lang), forSegment: 0)
        spacingSegment.setLabel(L10n.text(zh: "紧凑", en: "Compact", language: lang), forSegment: 1)
        spacingSegment.setLabel(L10n.text(zh: "超紧", en: "Ultra", language: lang), forSegment: 2)
        spacingSegment.selectedSegment = MenuBarSpacingPreset.allCases.firstIndex(of: settings.spacingPreset) ?? 0

        languageTitleLabel.stringValue = L10n.text(zh: "界面语言", en: "Interface Language", language: lang)
        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: settings.language) ?? 0)

        // Pane 1: Menu Bar Layout
        layoutHeaderLabel.stringValue = tabLabels[1]
        layoutSubheaderLabel.stringValue = L10n.text(
            zh: "一键管理每个图标的显示分区（常驻 / 隐藏 / 永久隐藏）",
            en: "Assign each menu bar icon to Visible, Hidden, or Always-Hidden",
            language: lang
        )
        layoutSearchField.placeholderString = L10n.text(zh: "筛选应用...", en: "Filter apps...", language: lang)
        layoutBannerBox.isHidden = perms.accessibilityGranted
        layoutBannerHeightConstraint?.constant = perms.accessibilityGranted ? 0 : 44
        layoutBannerLabel.stringValue = L10n.text(
            zh: "授予「辅助功能」权限后即可一键切换分组（或按住 ⌘ 在菜单栏手动拖动）",
            en: "Grant Accessibility for one-click moving (or ⌘-drag in the menu bar).",
            language: lang
        )
        layoutBannerButton.title = L10n.text(zh: "前往授权", en: "Grant", language: lang)
        arrangeDividersButton.title = L10n.text(zh: "展开分隔符", en: "Show Dividers", language: lang)
        refreshLayoutButton.title = L10n.text(zh: "刷新列表", en: "Refresh", language: lang)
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
        accessibilityButton.title = L10n.text(zh: "打开设置", en: "Open", language: lang)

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
        screenRecordingButton.title = L10n.text(zh: "打开设置", en: "Open", language: lang)
    }

    private func updateLayoutCountLabel() {
        let lang = settingsStore.load().language
        let hiddenCount = allDiscoveredItems.filter { $0.section == .hidden }.count
        let alwaysCount = allDiscoveredItems.filter { $0.section == .alwaysHidden }.count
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

    @objc private func sidebarNavClicked(_ sender: NSButton) {
        selectPane(sender.tag)
    }

    @objc private func displayModeSegmentChanged() {
        var settings = settingsStore.load()
        let idx = displayModeSegment.selectedSegment
        if idx >= 0, idx < BarDisplayMode.allCases.count {
            settings.displayMode = BarDisplayMode.allCases[idx]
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

    @objc private func spacingSegmentChanged() {
        let idx = spacingSegment.selectedSegment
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

    @objc private func sectionSegmentChanged(_ sender: NSSegmentedControl) {
        let row = sender.tag
        guard row >= 0, row < filteredItems.count else { return }
        let item = filteredItems[row]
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
        filteredItems.count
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
            seg.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(seg)
            NSLayoutConstraint.activate([
                seg.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                seg.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -12),
                seg.leadingAnchor.constraint(greaterThanOrEqualTo: wrapper.leadingAnchor, constant: 4)
            ])
            return wrapper
        }

        let cell = NSTableCellView()

        // Soft rounded icon well
        let iconWell = NSView()
        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 7
        iconWell.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        iconWell.translatesAutoresizingMaskIntoConstraints = false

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
        iconWell.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: item.displayName)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let stateLabel = NSTextField(labelWithString: item.isSystemLocked
            ? L10n.text(zh: "macOS 固定项（可在系统设置 → 控制中心调整）", en: "Locked by macOS (adjust in System Settings)", language: lang)
            : sectionSubtitle(item.section, lang: lang))
        stateLabel.font = NSFont.systemFont(ofSize: 10.5)
        stateLabel.textColor = item.isSystemLocked ? .tertiaryLabelColor : sectionTint(item.section)
        stateLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, stateLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(iconWell)
        cell.addSubview(textStack)
        NSLayoutConstraint.activate([
            iconWell.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
            iconWell.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 28),
            iconWell.heightAnchor.constraint(equalToConstant: 28),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            textStack.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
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

private final class SidebarNavButton: NSButton {
    var isSelectedNav: Bool = false {
        didSet { updateAppearance() }
    }
    private var isHovered: Bool = false {
        didSet { updateAppearance() }
    }

    init(symbolName: String, tag: Int) {
        super.init(frame: .zero)
        self.tag = tag
        self.isBordered = false
        self.imagePosition = .imageLeading
        self.alignment = .left
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32)
        ])

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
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

    private func updateAppearance() {
        let cleanTitle = title.trimmingCharacters(in: .whitespaces)
        if isSelectedNav {
            layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            contentTintColor = .white
            attributedTitle = NSAttributedString(
                string: "  \(cleanTitle)",
                attributes: [
                    .foregroundColor: NSColor.white,
                    .font: NSFont.systemFont(ofSize: 13, weight: .medium)
                ]
            )
        } else {
            layer?.backgroundColor = isHovered
                ? NSColor.labelColor.withAlphaComponent(0.06).cgColor
                : NSColor.clear.cgColor
            contentTintColor = .secondaryLabelColor
            attributedTitle = NSAttributedString(
                string: "  \(cleanTitle)",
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

private final class KeycapBadge: NSView {
    init(text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: 24),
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
}

private final class StatusPillView: NSView {
    private let label = NSTextField(labelWithString: "")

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
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, tint: NSColor) {
        label.stringValue = text
        label.textColor = tint
        layer?.backgroundColor = tint.withAlphaComponent(0.13).cgColor
    }
}
