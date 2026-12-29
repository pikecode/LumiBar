import AppKit
import LumiBarCore

/// Raycast/Spotlight-grade keyboard-first search palette for hidden and visible menu bar items.
final class SearchPaletteWindow: NSPanel, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onSelectItem: ((BarItemDescriptor) -> Void)?
    var onClose: (() -> Void)?

    private let visualEffect = PaletteVisualEffectView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let emptyStateView = NSView()
    private let emptyStateLabel = NSTextField(labelWithString: "")
    private let footerLeftStack = NSStackView()
    private let footerCountLabel = NSTextField(labelWithString: "")

    private var allItems: [BarItemDescriptor] = []
    private var matches: [BarItemMatch] = []
    private var icons: [String: NSImage] = [:]
    private var language: AppLanguage = .system
    private var isPaletteOpen = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 396),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configureUI()
    }

    private func configureUI() {
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = true

        visualEffect.material = .hudWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 16
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.75
        visualEffect.onAppearanceChanged = { [weak self] in
            self?.tableView.reloadData()
        }
        visualEffect.refreshBorderColor()

        // Top search header
        let searchIcon = NSImageView()
        let iconConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(iconConfig)
        searchIcon.contentTintColor = .secondaryLabelColor
        searchIcon.translatesAutoresizingMaskIntoConstraints = false

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 16.5, weight: .regular)
        searchField.textColor = .labelColor
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let escCap = makeKeycap("ESC", minWidth: 36, height: 22)

        let topSeparator = NSBox()
        topSeparator.boxType = .separator
        topSeparator.translatesAutoresizingMaskIntoConstraints = false

        // Results table (auto-resizing column so right pill never clips!)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ItemColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.backgroundColor = .clear
        tableView.rowHeight = 46
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.action = #selector(rowSingleClicked)
        tableView.doubleAction = #selector(confirmSelection)
        tableView.target = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        // Empty state
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.isHidden = true
        let emptyIcon = NSImageView()
        let emptyCfg = NSImage.SymbolConfiguration(pointSize: 24, weight: .light)
        emptyIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(emptyCfg)
        emptyIcon.contentTintColor = .tertiaryLabelColor
        emptyIcon.translatesAutoresizingMaskIntoConstraints = false

        emptyStateLabel.font = NSFont.systemFont(ofSize: 13)
        emptyStateLabel.textColor = .secondaryLabelColor
        emptyStateLabel.alignment = .center
        emptyStateLabel.translatesAutoresizingMaskIntoConstraints = false

        emptyStateView.addSubview(emptyIcon)
        emptyStateView.addSubview(emptyStateLabel)
        NSLayoutConstraint.activate([
            emptyIcon.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor),
            emptyIcon.centerYAnchor.constraint(equalTo: emptyStateView.centerYAnchor, constant: -14),
            emptyStateLabel.topAnchor.constraint(equalTo: emptyIcon.bottomAnchor, constant: 8),
            emptyStateLabel.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor)
        ])

        // Bottom footer
        let bottomSeparator = NSBox()
        bottomSeparator.boxType = .separator
        bottomSeparator.translatesAutoresizingMaskIntoConstraints = false

        footerLeftStack.orientation = .horizontal
        footerLeftStack.spacing = 6
        footerLeftStack.alignment = .centerY
        footerLeftStack.translatesAutoresizingMaskIntoConstraints = false

        footerCountLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        footerCountLabel.textColor = .tertiaryLabelColor
        footerCountLabel.alignment = .right
        footerCountLabel.translatesAutoresizingMaskIntoConstraints = false

        visualEffect.addSubview(searchIcon)
        visualEffect.addSubview(searchField)
        visualEffect.addSubview(escCap)
        visualEffect.addSubview(topSeparator)
        visualEffect.addSubview(scrollView)
        visualEffect.addSubview(emptyStateView)
        visualEffect.addSubview(bottomSeparator)
        visualEffect.addSubview(footerLeftStack)
        visualEffect.addSubview(footerCountLabel)

        NSLayoutConstraint.activate([
            searchIcon.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 18),
            searchIcon.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: 18),
            searchIcon.widthAnchor.constraint(equalToConstant: 20),
            searchIcon.heightAnchor.constraint(equalToConstant: 20),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.centerYAnchor.constraint(equalTo: searchIcon.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: escCap.leadingAnchor, constant: -12),

            escCap.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -16),
            escCap.centerYAnchor.constraint(equalTo: searchIcon.centerYAnchor),

            topSeparator.topAnchor.constraint(equalTo: searchIcon.bottomAnchor, constant: 16),
            topSeparator.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),

            emptyStateView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),

            bottomSeparator.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            bottomSeparator.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            bottomSeparator.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -36),

            footerLeftStack.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 16),
            footerLeftStack.centerYAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -18),

            footerCountLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -16),
            footerCountLabel.centerYAnchor.constraint(equalTo: footerLeftStack.centerYAnchor)
        ])

        contentView = visualEffect
    }

    func show(
        items: [BarItemDescriptor],
        icons: [String: NSImage],
        language: AppLanguage,
        screen: NSScreen?
    ) {
        self.allItems = items
        self.icons = icons
        self.language = language
        self.isPaletteOpen = true

        searchField.placeholderString = L10n.text(
            zh: "搜索菜单栏图标（名称 / 首字母 / Bundle ID）...",
            en: "Search menu bar items (name, initials, bundle ID)...",
            language: language
        )
        emptyStateLabel.stringValue = L10n.text(
            zh: "没有匹配的菜单栏图标",
            en: "No matching menu bar items",
            language: language
        )
        rebuildFooterHints(language: language)

        searchField.stringValue = ""
        reloadMatches(query: "")

        let targetScreen = screen ?? NSScreen.main
        if let targetScreen {
            let visible = targetScreen.visibleFrame
            let x = visible.midX - frame.width / 2
            let y = visible.maxY - frame.height - 110
            setFrameOrigin(NSPoint(x: x, y: y))
        }

        NSApp.activate(ignoringOtherApps: true)
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        makeFirstResponder(searchField)
        tableView.sizeLastColumnToFit()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            animator().alphaValue = 1
        }
    }

    func dismissPalette() {
        let wasOpen = isPaletteOpen
        isPaletteOpen = false
        orderOut(nil)
        if wasOpen {
            onClose?()
        }
    }

    override func resignKey() {
        super.resignKey()
        if isPaletteOpen {
            dismissPalette()
        }
    }

    private func rebuildFooterHints(language: AppLanguage) {
        footerLeftStack.arrangedSubviews.forEach {
            footerLeftStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let navHint = makeHintPair(keys: ["↑", "↓"], text: L10n.text(zh: "选择", en: "Navigate", language: language))
        let enterHint = makeHintPair(keys: ["↩"], text: L10n.text(zh: "打开菜单", en: "Trigger", language: language))
        let escHint = makeHintPair(keys: ["ESC"], text: L10n.text(zh: "关闭", en: "Close", language: language))

        footerLeftStack.addArrangedSubview(navHint)
        footerLeftStack.addArrangedSubview(makeDotSeparator())
        footerLeftStack.addArrangedSubview(enterHint)
        footerLeftStack.addArrangedSubview(makeDotSeparator())
        footerLeftStack.addArrangedSubview(escHint)
    }

    private func makeHintPair(keys: [String], text: String) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        for k in keys {
            stack.addArrangedSubview(makeKeycap(k, minWidth: k.count > 1 ? 28 : 18, height: 18))
        }
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        stack.addArrangedSubview(label)
        return stack
    }

    private func makeDotSeparator() -> NSTextField {
        let dot = NSTextField(labelWithString: "·")
        dot.font = NSFont.systemFont(ofSize: 12, weight: .bold)
        dot.textColor = .tertiaryLabelColor
        return dot
    }

    private func makeKeycap(_ text: String, minWidth: CGFloat, height: CGFloat) -> NSView {
        PaletteKeycapView(text: text, minWidth: minWidth, height: height)
    }

    private func reloadMatches(query: String) {
        matches = BarItemMatcher.search(query: query, in: allItems)
        tableView.reloadData()
        emptyStateView.isHidden = !matches.isEmpty
        scrollView.isHidden = matches.isEmpty
        footerCountLabel.stringValue = L10n.text(
            zh: "\(matches.count) 项结果",
            en: "\(matches.count) results",
            language: language
        )
        if !matches.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    // MARK: - Keyboard & Click Handling

    override func cancelOperation(_ sender: Any?) {
        dismissPalette()
    }

    func controlTextDidChange(_ obj: Notification) {
        reloadMatches(query: searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            moveSelection(delta: 1)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            moveSelection(delta: -1)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            confirmSelection()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            dismissPalette()
            return true
        }
        return false
    }

    private func moveSelection(delta: Int) {
        guard !matches.isEmpty else { return }
        let current = tableView.selectedRow
        let next = min(max(0, (current < 0 ? 0 : current) + delta), matches.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    @objc private func rowSingleClicked() {
        let clicked = tableView.clickedRow
        guard clicked >= 0, clicked < matches.count else { return }
        let selected = matches[clicked].item
        dismissPalette()
        onSelectItem?(selected)
    }

    @objc private func confirmSelection() {
        let row = tableView.selectedRow
        guard row >= 0, row < matches.count else { return }
        let selected = matches[row].item
        dismissPalette()
        onSelectItem?(selected)
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        matches.count
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SearchPaletteRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < matches.count else { return nil }
        let item = matches[row].item

        let cell = NSTableCellView()

        let iconWell = NSView()
        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 8
        iconWell.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        iconWell.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyDown
        iconView.image = icons[item.id] ?? fallbackIcon(for: item)
        if item.systemSymbolName != nil && icons[item.id] == nil {
            iconView.contentTintColor = .controlAccentColor
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: item.displayName(language: language))
        titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 9.5
        let tint = sectionTint(item.section)
        pill.layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let sectionLabel = NSTextField(labelWithString: sectionTitle(item.section))
        sectionLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        sectionLabel.textColor = tint
        sectionLabel.alignment = .center
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(sectionLabel)

        cell.addSubview(iconWell)
        cell.addSubview(titleLabel)
        cell.addSubview(pill)

        NSLayoutConstraint.activate([
            iconWell.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 18),
            iconWell.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 30),
            iconWell.heightAnchor.constraint(equalToConstant: 30),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 21),
            iconView.heightAnchor.constraint(equalToConstant: 21),

            titleLabel.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 11),
            titleLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: pill.leadingAnchor, constant: -12),

            pill.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -20),
            pill.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 20),

            sectionLabel.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
            sectionLabel.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
            sectionLabel.centerYAnchor.constraint(equalTo: pill.centerYAnchor)
        ])

        return cell
    }

    private func sectionTitle(_ section: BarSection) -> String {
        switch section {
        case .hidden:
            return L10n.text(zh: "隐藏区", en: "Hidden", language: language)
        case .alwaysHidden:
            return L10n.text(zh: "永久隐藏", en: "Always", language: language)
        case .visible:
            return L10n.text(zh: "常驻区", en: "Visible", language: language)
        }
    }

    private func sectionTint(_ section: BarSection) -> NSColor {
        switch section {
        case .hidden: return .controlAccentColor
        case .alwaysHidden: return .systemOrange
        case .visible: return .secondaryLabelColor
        }
    }

    private func fallbackIcon(for item: BarItemDescriptor) -> NSImage {
        let accessibleName = item.displayName(language: language)
        if let sym = item.systemSymbolName,
           let img = NSImage(systemSymbolName: sym, accessibilityDescription: accessibleName) {
            return img
        }
        if let bundleID = item.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: accessibleName) ?? NSImage()
    }
}

private final class PaletteVisualEffectView: NSVisualEffectView {
    var onAppearanceChanged: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshBorderColor()
        onAppearanceChanged?()
    }

    func refreshBorderColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.borderColor = (isDark
                ? NSColor.white.withAlphaComponent(0.20)
                : NSColor.black.withAlphaComponent(0.11)).cgColor
        }
    }
}

private final class PaletteKeycapView: NSView {
    init(text: String, minWidth: CGFloat, height: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.borderWidth = 0.5
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth),
            heightAnchor.constraint(equalToConstant: height),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        refreshColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.065).cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        }
    }
}

/// Custom rounded selection & hover pill row view that stays vibrant while the search field has keyboard focus.
private final class SearchPaletteRowView: NSTableRowView {
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    override var isEmphasized: Bool {
        get { true }
        set {}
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
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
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

    override func drawSelection(in dirtyRect: NSRect) {
        let pillRect = bounds.insetBy(dx: 10, dy: 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 9, yRadius: 9)
        NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.32).setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if !isSelected && isHovered {
            let pillRect = bounds.insetBy(dx: 10, dy: 2)
            let path = NSBezierPath(roundedRect: pillRect, xRadius: 9, yRadius: 9)
            NSColor.labelColor.withAlphaComponent(0.05).setFill()
            path.fill()
        }
    }
}
