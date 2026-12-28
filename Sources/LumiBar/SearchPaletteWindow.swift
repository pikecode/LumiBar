import AppKit
import LumiBarCore

/// Spotlight-style keyboard-first search palette for hidden and visible menu bar items.
final class SearchPaletteWindow: NSPanel, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onSelectItem: ((BarItemDescriptor) -> Void)?
    var onClose: (() -> Void)?

    private let visualEffect = NSVisualEffectView()
    private let searchField = NSSearchField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()

    private var allItems: [BarItemDescriptor] = []
    private var matches: [BarItemMatch] = []
    private var icons: [String: NSImage] = [:]
    private var language: AppLanguage = .system

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 340),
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
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.5
        visualEffect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor

        searchField.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        searchField.focusRingType = .none
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ItemColumn"))
        column.width = 496
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.rowHeight = 38
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.doubleAction = #selector(confirmSelection)
        tableView.target = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        visualEffect.addSubview(searchField)
        visualEffect.addSubview(separator)
        visualEffect.addSubview(scrollView)

        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: 14),
            searchField.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -16),
            searchField.heightAnchor.constraint(equalToConstant: 30),

            separator.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -10)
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
            zh: "搜索菜单栏图标（名称 / Bundle ID / 首字母）...",
            en: "Search menu bar items (name, bundle ID, initials)...",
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
        makeKeyAndOrderFront(nil)
        makeFirstResponder(searchField)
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
        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyDown
        iconView.image = icons[item.id] ?? fallbackIcon(for: item)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: item.displayName)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let sectionLabel = NSTextField(labelWithString: sectionTitle(item.section))
        sectionLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        sectionLabel.textColor = .secondaryLabelColor
        sectionLabel.alignment = .right
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(iconView)
        cell.addSubview(titleLabel)
        cell.addSubview(sectionLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sectionLabel.leadingAnchor, constant: -8),

            sectionLabel.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            sectionLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            sectionLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 70)
        ])

        return cell
    }

    private func sectionTitle(_ section: BarSection) -> String {
        switch section {
        case .hidden:
            return L10n.text(zh: "隐藏区", en: "Hidden", language: language)
        case .alwaysHidden:
            return L10n.text(zh: "永久隐藏", en: "Always Hidden", language: language)
        case .visible:
            return L10n.text(zh: "常驻区", en: "Visible", language: language)
        }
    }

    private func fallbackIcon(for item: BarItemDescriptor) -> NSImage {
        if let bundleID = item.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName) ?? NSImage()
    }
}
