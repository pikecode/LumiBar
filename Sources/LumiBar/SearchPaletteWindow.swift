import AppKit
import LumiBarCore

/// Raycast/Spotlight-grade keyboard-first search palette for hidden and visible menu bar items.
final class SearchPaletteWindow: NSPanel, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onSelectItem: ((BarItemDescriptor) -> Void)?
    var onClose: (() -> Void)?

    private let visualEffect = NSVisualEffectView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let footerHintLabel = NSTextField(labelWithString: "")

    private var allItems: [BarItemDescriptor] = []
    private var matches: [BarItemMatch] = []
    private var icons: [String: NSImage] = [:]
    private var language: AppLanguage = .system

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 370),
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
        visualEffect.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor

        let searchIcon = NSImageView()
        let iconConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(iconConfig)
        searchIcon.contentTintColor = .secondaryLabelColor
        searchIcon.translatesAutoresizingMaskIntoConstraints = false

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 17, weight: .regular)
        searchField.textColor = .labelColor
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let escPill = NSTextField(labelWithString: "ESC")
        escPill.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        escPill.textColor = .secondaryLabelColor
        escPill.alignment = .center
        escPill.wantsLayer = true
        escPill.layer?.cornerRadius = 5
        escPill.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        escPill.translatesAutoresizingMaskIntoConstraints = false

        let topSeparator = NSBox()
        topSeparator.boxType = .separator
        topSeparator.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ItemColumn"))
        column.width = 516
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.rowHeight = 42
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.selectionHighlightStyle = .regular
        tableView.style = .sourceList
        tableView.dataSource = self
        tableView.delegate = self
        tableView.doubleAction = #selector(confirmSelection)
        tableView.target = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let bottomSeparator = NSBox()
        bottomSeparator.boxType = .separator
        bottomSeparator.translatesAutoresizingMaskIntoConstraints = false

        footerHintLabel.font = NSFont.systemFont(ofSize: 11)
        footerHintLabel.textColor = .secondaryLabelColor
        footerHintLabel.translatesAutoresizingMaskIntoConstraints = false

        visualEffect.addSubview(searchIcon)
        visualEffect.addSubview(searchField)
        visualEffect.addSubview(escPill)
        visualEffect.addSubview(topSeparator)
        visualEffect.addSubview(scrollView)
        visualEffect.addSubview(bottomSeparator)
        visualEffect.addSubview(footerHintLabel)

        NSLayoutConstraint.activate([
            searchIcon.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 18),
            searchIcon.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: 18),
            searchIcon.widthAnchor.constraint(equalToConstant: 20),
            searchIcon.heightAnchor.constraint(equalToConstant: 20),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.centerYAnchor.constraint(equalTo: searchIcon.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: escPill.leadingAnchor, constant: -10),

            escPill.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -16),
            escPill.centerYAnchor.constraint(equalTo: searchIcon.centerYAnchor),
            escPill.widthAnchor.constraint(equalToConstant: 34),
            escPill.heightAnchor.constraint(equalToConstant: 19),

            topSeparator.topAnchor.constraint(equalTo: searchIcon.bottomAnchor, constant: 14),
            topSeparator.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor, constant: -6),

            bottomSeparator.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            bottomSeparator.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            bottomSeparator.bottomAnchor.constraint(equalTo: footerHintLabel.topAnchor, constant: -8),

            footerHintLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 16),
            footerHintLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -16),
            footerHintLabel.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -10)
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

        searchField.placeholderString = L10n.text(
            zh: "搜索菜单栏图标（名称 / 首字母 / Bundle ID）...",
            en: "Search menu bar items (name, initials, bundle ID)...",
            language: language
        )
        footerHintLabel.stringValue = L10n.text(
            zh: "↑ ↓ 选择项目   •   ↩ 触发图标菜单   •   ESC 关闭",
            en: "↑ ↓ Navigate   •   ↩ Trigger Item Menu   •   ESC Close",
            language: language
        )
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
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            animator().alphaValue = 1
        }
    }

    func dismissPalette() {
        orderOut(nil)
        onClose?()
    }

    private func reloadMatches(query: String) {
        matches = BarItemMatcher.search(query: query, in: allItems)
        tableView.reloadData()
        if !matches.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    // MARK: - Keyboard Handling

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

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < matches.count else { return nil }
        let item = matches[row].item

        let cell = NSTableCellView()

        let iconWell = NSView()
        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 7
        iconWell.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        iconWell.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyDown
        iconView.image = icons[item.id] ?? fallbackIcon(for: item)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: item.displayName)
        titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 9
        let tint = sectionTint(item.section)
        pill.layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let sectionLabel = NSTextField(labelWithString: sectionTitle(item.section))
        sectionLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        sectionLabel.textColor = tint
        sectionLabel.alignment = .center
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(sectionLabel)

        cell.addSubview(iconWell)
        cell.addSubview(titleLabel)
        cell.addSubview(pill)

        NSLayoutConstraint.activate([
            iconWell.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            iconWell.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 28),
            iconWell.heightAnchor.constraint(equalToConstant: 28),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: pill.leadingAnchor, constant: -10),

            pill.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            pill.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 19),

            sectionLabel.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            sectionLabel.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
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
        if let sym = item.systemSymbolName,
           let img = NSImage(systemSymbolName: sym, accessibilityDescription: item.displayName) {
            return img
        }
        if let bundleID = item.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName) ?? NSImage()
    }
}
