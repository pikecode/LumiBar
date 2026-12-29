import AppKit
import LumiBarCore

/// Pure geometry helper for positioning the floating frosted-glass bar.
enum FloatingBarLayout {
    static let itemSlotSize: CGFloat = 36
    static let itemSpacing: CGFloat = 5
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 8
    static let barHeight: CGFloat = 50
    static let minWidth: CGFloat = 200
    static let topGapBelowMenuBar: CGFloat = 6

    static func computePanelFrame(
        itemCount: Int,
        screenFrame: NSRect,
        visibleFrame: NSRect,
        anchorRect: NSRect?
    ) -> NSRect {
        let count = max(1, itemCount)
        let trailingActionsWidth: CGFloat = 76
        let contentWidth = CGFloat(count) * itemSlotSize + CGFloat(max(0, count - 1)) * itemSpacing + trailingActionsWidth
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

    /// Clamps a centered floating caption horizontally within `visibleFrame`.
    static func clampedTooltipOriginX(
        anchorMidX: CGFloat,
        tooltipWidth: CGFloat,
        visibleFrame: NSRect
    ) -> CGFloat {
        let raw = anchorMidX - tooltipWidth / 2
        let minX = visibleFrame.minX + 8
        let maxX = max(minX, visibleFrame.maxX - tooltipWidth - 8)
        return min(max(raw, minX), maxX)
    }
}

/// Tactile frosted-glass floating capsule bar displayed below the menu bar.
final class FloatingBarPanel: NSPanel {
    var onItemClicked: ((BarItemDescriptor) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onOpenLayoutSettings: (() -> Void)?
    var onOpenSearch: (() -> Void)?
    var onMoveToVisible: ((BarItemDescriptor) -> Void)?

    private let visualEffectView = FloatingGlassEffectView()
    private let contentContainer = NSView()
    private let itemsScrollView = HorizontalFloatingScrollView()
    private let itemsStackView = NSStackView()
    private let trailingStackView = NSStackView()
    private let emptyButton = NSButton(title: "", target: nil, action: nil)
    private let hoverTooltipPanel = FloatingHoverLabelPanel()
    private var trackingArea: NSTrackingArea?
    private var presentationGeneration: Int = 0
    private weak var currentScreen: NSScreen?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: FloatingBarLayout.barHeight),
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
        visualEffectView.layer?.cornerRadius = 15
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 0.75
        visualEffectView.refreshBorderColor()

        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        itemsStackView.orientation = .horizontal
        itemsStackView.alignment = .centerY
        itemsStackView.spacing = FloatingBarLayout.itemSpacing
        itemsStackView.translatesAutoresizingMaskIntoConstraints = false

        itemsScrollView.drawsBackground = false
        itemsScrollView.borderType = .noBorder
        itemsScrollView.hasHorizontalScroller = false
        itemsScrollView.hasVerticalScroller = false
        itemsScrollView.horizontalScrollElasticity = .allowed
        itemsScrollView.verticalScrollElasticity = .none
        itemsScrollView.documentView = itemsStackView
        itemsScrollView.translatesAutoresizingMaskIntoConstraints = false

        trailingStackView.orientation = .horizontal
        trailingStackView.alignment = .centerY
        trailingStackView.spacing = 5
        trailingStackView.translatesAutoresizingMaskIntoConstraints = false

        emptyButton.bezelStyle = .recessed
        emptyButton.isBordered = false
        emptyButton.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        emptyButton.contentTintColor = .controlAccentColor
        emptyButton.target = self
        emptyButton.action = #selector(openLayoutSettingsClicked)
        emptyButton.translatesAutoresizingMaskIntoConstraints = false
        emptyButton.isHidden = true

        contentContainer.addSubview(itemsScrollView)
        contentContainer.addSubview(trailingStackView)
        visualEffectView.addSubview(contentContainer)
        visualEffectView.addSubview(emptyButton)

        NSLayoutConstraint.activate([
            contentContainer.topAnchor.constraint(equalTo: visualEffectView.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: FloatingBarLayout.horizontalPadding),
            contentContainer.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -FloatingBarLayout.horizontalPadding),

            itemsScrollView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            itemsScrollView.trailingAnchor.constraint(equalTo: trailingStackView.leadingAnchor, constant: -6),
            itemsScrollView.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),
            itemsScrollView.heightAnchor.constraint(equalToConstant: FloatingBarLayout.itemSlotSize),

            itemsStackView.topAnchor.constraint(equalTo: itemsScrollView.contentView.topAnchor),
            itemsStackView.bottomAnchor.constraint(equalTo: itemsScrollView.contentView.bottomAnchor),
            itemsStackView.leadingAnchor.constraint(equalTo: itemsScrollView.contentView.leadingAnchor),
            itemsStackView.heightAnchor.constraint(equalTo: itemsScrollView.contentView.heightAnchor),

            trailingStackView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            trailingStackView.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),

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
        hoverTooltipPanel.hideLabel()
        onHoverChanged?(false)
    }

    func show(
        items: [BarItemDescriptor],
        icons: [String: NSImage],
        screen: NSScreen?,
        anchorRect: NSRect?,
        language: AppLanguage
    ) {
        presentationGeneration &+= 1
        currentScreen = screen ?? NSScreen.main

        itemsStackView.arrangedSubviews.forEach {
            itemsStackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        trailingStackView.arrangedSubviews.forEach {
            trailingStackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if items.isEmpty {
            contentContainer.isHidden = true
            emptyButton.title = L10n.text(
                zh: "暂无隐藏图标 · 打开「菜单栏布局」配置 →",
                en: "No hidden items · Configure in Layout →",
                language: language
            )
            emptyButton.isHidden = false
        } else {
            contentContainer.isHidden = false
            emptyButton.isHidden = true
            for item in items {
                let button = FloatingItemButton(
                    item: item,
                    image: icons[item.id] ?? fallbackIcon(for: item, language: language),
                    language: language,
                    onClick: { [weak self] clicked in
                        self?.hoverTooltipPanel.hideLabel()
                        self?.onItemClicked?(clicked)
                    },
                    onMoveToVisible: { [weak self] target in
                        self?.hoverTooltipPanel.hideLabel()
                        self?.onMoveToVisible?(target)
                    },
                    onHover: { [weak self] hoveredItem, buttonView in
                        guard let self else { return }
                        if let hoveredItem, let buttonView, let win = buttonView.window {
                            let rectInWin = buttonView.convert(buttonView.bounds, to: nil)
                            let rectOnScreen = win.convertToScreen(rectInWin)
                            self.hoverTooltipPanel.show(
                                text: hoveredItem.displayName(language: language),
                                below: rectOnScreen,
                                in: self.currentScreen?.visibleFrame
                            )
                        } else {
                            self.hoverTooltipPanel.hideLabel()
                        }
                    }
                )
                itemsStackView.addArrangedSubview(button)
            }

            let divider = NSBox()
            divider.boxType = .separator
            divider.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                divider.widthAnchor.constraint(equalToConstant: 1),
                divider.heightAnchor.constraint(equalToConstant: 20)
            ])
            trailingStackView.addArrangedSubview(divider)

            let searchBtn = FloatingActionButton(
                symbolName: "magnifyingglass",
                tooltip: L10n.text(zh: "搜索菜单栏图标", en: "Search Menu Bar", language: language),
                target: self,
                action: #selector(openSearchClicked)
            )
            let layoutBtn = FloatingActionButton(
                symbolName: "slider.horizontal.3",
                tooltip: L10n.text(zh: "菜单栏布局设置", en: "Menu Bar Layout", language: language),
                target: self,
                action: #selector(openLayoutSettingsClicked)
            )
            trailingStackView.addArrangedSubview(searchBtn)
            trailingStackView.addArrangedSubview(layoutBtn)

            itemsStackView.layoutSubtreeIfNeeded()
            itemsScrollView.contentView.scroll(to: .zero)
        }

        if let targetScreen = currentScreen {
            let finalFrame = FloatingBarLayout.computePanelFrame(
                itemCount: items.isEmpty ? 6 : items.count,
                screenFrame: targetScreen.frame,
                visibleFrame: targetScreen.visibleFrame,
                anchorRect: anchorRect
            )
            var startFrame = finalFrame
            startFrame.origin.y += 6
            setFrame(startFrame, display: true)
            alphaValue = 0
            orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
                animator().setFrame(finalFrame, display: true)
            }
        } else {
            alphaValue = 1
            orderFrontRegardless()
        }
    }

    func hideBar() {
        hoverTooltipPanel.hideLabel()
        presentationGeneration &+= 1
        let expectedGen = presentationGeneration
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.presentationGeneration == expectedGen else { return }
            self.orderOut(nil)
        })
    }

    @objc private func openLayoutSettingsClicked() {
        hideBar()
        onOpenLayoutSettings?()
    }

    @objc private func openSearchClicked() {
        hideBar()
        onOpenSearch?()
    }

    private func fallbackIcon(for item: BarItemDescriptor, language: AppLanguage) -> NSImage {
        let accessibleName = item.displayName(language: language)
        if let sym = item.systemSymbolName,
           let img = NSImage(systemSymbolName: sym, accessibilityDescription: accessibleName) {
            return img
        }
        if let bundleID = item.bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: accessibleName)
            ?? NSImage()
    }
}

private final class FloatingGlassEffectView: NSVisualEffectView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshBorderColor()
    }

    func refreshBorderColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.borderColor = (isDark
                ? NSColor.white.withAlphaComponent(0.22)
                : NSColor.black.withAlphaComponent(0.12)).cgColor
        }
    }
}

/// Horizontal-only scroll view that translates vertical mouse wheel ticks into horizontal scrolling.
private final class HorizontalFloatingScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let primaryDelta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX
            : event.scrollingDeltaY
        guard primaryDelta != 0, let docView = documentView else {
            super.scrollWheel(with: event)
            return
        }
        let maxOffset = max(0, docView.frame.width - contentView.bounds.width)
        guard maxOffset > 0 else { return }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? primaryDelta : primaryDelta * 12
        let targetX = min(max(0, contentView.bounds.origin.x - step), maxOffset)
        contentView.scroll(to: NSPoint(x: targetX, y: 0))
        reflectScrolledClipView(contentView)
    }
}

private final class FloatingActionButton: NSButton {
    init(symbolName: String, tooltip: String, target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(config)
        self.isBordered = false
        self.contentTintColor = .secondaryLabelColor
        self.toolTip = tooltip
        self.wantsLayer = true
        self.layer?.cornerRadius = 7
        self.target = target
        self.action = action
        self.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28)
        ])
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        contentTintColor = .labelColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        contentTintColor = .secondaryLabelColor
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

private final class FloatingItemButton: NSButton {
    private let item: BarItemDescriptor
    private let language: AppLanguage
    private let onClick: (BarItemDescriptor) -> Void
    private let onMoveToVisible: (BarItemDescriptor) -> Void
    private let onHover: (BarItemDescriptor?, NSView?) -> Void
    private let iconView: NSImageView

    init(
        item: BarItemDescriptor,
        image: NSImage,
        language: AppLanguage,
        onClick: @escaping (BarItemDescriptor) -> Void,
        onMoveToVisible: @escaping (BarItemDescriptor) -> Void,
        onHover: @escaping (BarItemDescriptor?, NSView?) -> Void
    ) {
        self.item = item
        self.language = language
        self.onClick = onClick
        self.onMoveToVisible = onMoveToVisible
        self.onHover = onHover
        self.iconView = NSImageView(image: image)
        super.init(frame: NSRect(x: 0, y: 0, width: FloatingBarLayout.itemSlotSize, height: FloatingBarLayout.itemSlotSize))

        self.title = ""
        self.isBordered = false
        self.bezelStyle = .regularSquare
        self.wantsLayer = true
        self.layer?.cornerRadius = 9
        self.target = self
        self.action = #selector(handleTap)

        iconView.imageScaling = .scaleProportionallyDown
        iconView.wantsLayer = true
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

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                self.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
            }
        }
        iconView.layer?.setAffineTransform(CGAffineTransform(scaleX: 1.08, y: 1.08))
        onHover(item, self)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            self.layer?.backgroundColor = NSColor.clear.cgColor
        }
        iconView.layer?.setAffineTransform(.identity)
        onHover(nil, nil)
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

/// Instant Dock-style floating name caption displayed beneath the hovered icon in FloatingBarPanel.
private final class FloatingHoverLabelPanel: NSPanel {
    private let vfx = FloatingGlassEffectView()
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        vfx.material = .hudWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 7
        vfx.layer?.masksToBounds = true
        vfx.layer?.borderWidth = 0.5
        vfx.refreshBorderColor()

        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        vfx.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: vfx.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: vfx.trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: vfx.centerYAnchor)
        ])
        contentView = vfx
    }

    func show(text: String, below anchorRect: NSRect, in visibleFrame: NSRect?) {
        label.stringValue = text
        let textW = label.intrinsicContentSize.width
        let width = max(48, min(textW + 20, 220))
        let height: CGFloat = 24
        let originX: CGFloat
        if let visibleFrame {
            originX = FloatingBarLayout.clampedTooltipOriginX(
                anchorMidX: anchorRect.midX,
                tooltipWidth: width,
                visibleFrame: visibleFrame
            )
        } else {
            originX = anchorRect.midX - width / 2
        }
        let originY = anchorRect.minY - height - 10
        setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        if !isVisible {
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.1
                animator().alphaValue = 1
            }
        }
    }

    func hideLabel() {
        orderOut(nil)
    }
}
