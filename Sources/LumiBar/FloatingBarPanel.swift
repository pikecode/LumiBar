import AppKit
import LumiBarCore

/// Pure geometry helper for positioning the floating frosted-glass bar.
enum FloatingBarLayout {
    static let itemSlotSize: CGFloat = 34
    static let itemSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 8
    static let barHeight: CGFloat = 48
    static let minWidth: CGFloat = 180
    static let topGapBelowMenuBar: CGFloat = 6

    static func computePanelFrame(
        itemCount: Int,
        screenFrame: NSRect,
        visibleFrame: NSRect,
        anchorRect: NSRect?
    ) -> NSRect {
        let count = max(1, itemCount)
        let contentWidth = CGFloat(count) * itemSlotSize + CGFloat(max(0, count - 1)) * itemSpacing + 40
        let maxAllowedWidth = max(minWidth, visibleFrame.width - 24)
        let width = min(max(contentWidth + horizontalPadding * 2, minWidth), maxAllowedWidth)

        let preferredCenterX = anchorRect?.midX ?? visibleFrame.midX
        let rawOriginX = preferredCenterX - width / 2
        let clampedX = min(
            max(rawOriginX, visibleFrame.minX + 12),
            visibleFrame.maxX - width - 12
        )

        let originY = visibleFrame.maxY - barHeight - topGapBelowMenuBar
        return NSRect(x: clampedX, y: originY, width: width, height: barHeight)
    }
}

/// Native frosted-glass floating bar displayed below the menu bar.
final class FloatingBarPanel: NSPanel {
    var onItemClicked: ((BarItemDescriptor) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onOpenLayoutSettings: (() -> Void)?
    var onMoveToVisible: ((BarItemDescriptor) -> Void)?

    private let visualEffectView = NSVisualEffectView()
    private let stackView = NSStackView()
    private let emptyButton = NSButton(title: "", target: nil, action: nil)
    private var trackingArea: NSTrackingArea?
    private var activeLanguage: AppLanguage = .system

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: FloatingBarLayout.barHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configurePanel()
    }

    private func configurePanel() {
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false

        visualEffectView.material = .popover
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 14
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 0.5
        visualEffectView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = FloatingBarLayout.itemSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = false

        emptyButton.bezelStyle = .recessed
        emptyButton.isBordered = false
        emptyButton.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        emptyButton.contentTintColor = .controlAccentColor
        emptyButton.target = self
        emptyButton.action = #selector(openLayoutSettingsClicked)
        emptyButton.translatesAutoresizingMaskIntoConstraints = false
        emptyButton.isHidden = true

        visualEffectView.addSubview(stackView)
        visualEffectView.addSubview(emptyButton)

        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor),
            emptyButton.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            emptyButton.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor)
        ])

        contentView = visualEffectView
        installTrackingArea()
    }

    private func installTrackingArea() {
        if let trackingArea {
            visualEffectView.removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        visualEffectView.addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }

    func show(
        items: [BarItemDescriptor],
        icons: [String: NSImage],
        screen: NSScreen?,
        anchorRect: NSRect?,
        language: AppLanguage
    ) {
        self.activeLanguage = language
        stackView.arrangedSubviews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if items.isEmpty {
            emptyButton.title = L10n.text(
                zh: "暂无隐藏图标 · 点此打开「菜单栏布局」设置 →",
                en: "No hidden items · Configure in Menu Bar Layout →",
                language: language
            )
            emptyButton.isHidden = false
        } else {
            emptyButton.isHidden = true
            for item in items {
                let button = FloatingItemButton(
                    item: item,
                    image: icons[item.id] ?? fallbackIcon(for: item),
                    language: language,
                    onClick: { [weak self] clicked in
                        self?.onItemClicked?(clicked)
                    },
                    onMoveToVisible: { [weak self] target in
                        self?.onMoveToVisible?(target)
                    }
                )
                stackView.addArrangedSubview(button)
            }

            let divider = NSBox()
            divider.boxType = .separator
            divider.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                divider.widthAnchor.constraint(equalToConstant: 1),
                divider.heightAnchor.constraint(equalToConstant: 20)
            ])
            stackView.addArrangedSubview(divider)

            let gearButton = NSButton(
                image: NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Layout Settings") ?? NSImage(),
                target: self,
                action: #selector(openLayoutSettingsClicked)
            )
            gearButton.isBordered = false
            gearButton.contentTintColor = .secondaryLabelColor
            gearButton.toolTip = L10n.text(zh: "菜单栏布局设置", en: "Menu Bar Layout Settings", language: language)
            gearButton.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                gearButton.widthAnchor.constraint(equalToConstant: 28),
                gearButton.heightAnchor.constraint(equalToConstant: 28)
            ])
            stackView.addArrangedSubview(gearButton)
        }

        let targetScreen = screen ?? NSScreen.main
        if let targetScreen {
            let panelFrame = FloatingBarLayout.computePanelFrame(
                itemCount: items.isEmpty ? 6 : items.count,
                screenFrame: targetScreen.frame,
                visibleFrame: targetScreen.visibleFrame,
                anchorRect: anchorRect
            )
            setFrame(panelFrame, display: true)
        }

        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().alphaValue = 1
        }
    }

    func hideBar() {
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
        })
    }

    @objc private func openLayoutSettingsClicked() {
        hideBar()
        onOpenLayoutSettings?()
    }

    private func fallbackIcon(for item: BarItemDescriptor) -> NSImage {
        if let bundleID = item.bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName)
            ?? NSImage()
    }
}

private final class FloatingItemButton: NSButton {
    private let item: BarItemDescriptor
    private let language: AppLanguage
    private let onClick: (BarItemDescriptor) -> Void
    private let onMoveToVisible: (BarItemDescriptor) -> Void

    init(
        item: BarItemDescriptor,
        image: NSImage,
        language: AppLanguage,
        onClick: @escaping (BarItemDescriptor) -> Void,
        onMoveToVisible: @escaping (BarItemDescriptor) -> Void
    ) {
        self.item = item
        self.language = language
        self.onClick = onClick
        self.onMoveToVisible = onMoveToVisible
        super.init(frame: NSRect(x: 0, y: 0, width: FloatingBarLayout.itemSlotSize, height: FloatingBarLayout.itemSlotSize))

        self.title = ""
        self.isBordered = false
        self.bezelStyle = .regularSquare
        self.toolTip = item.displayName
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.target = self
        self.action = #selector(handleTap)

        let iconView = NSImageView(image: image)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: FloatingBarLayout.itemSlotSize),
            heightAnchor.constraint(equalToConstant: FloatingBarLayout.itemSlotSize),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22)
        ])

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.1
            self.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.1
            self.layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let title = L10n.text(zh: "移回常驻显示区", en: "Move Back to Visible", language: language)
        let menuItem = NSMenuItem(title: title, action: #selector(handleMoveToVisible), keyEquivalent: "")
        menuItem.target = self
        menu.addItem(menuItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func handleTap() {
        onClick(item)
    }

    @objc private func handleMoveToVisible() {
        onMoveToVisible(item)
    }
}
