import AppKit
import LumiBarCore

/// Pure geometry helper for positioning both the classic floating bar and the notch-attached Dynamic Island.
enum FloatingBarLayout {
    static let itemSlotSize: CGFloat = 36
    static let itemSpacing: CGFloat = 5
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 8
    static let barHeight: CGFloat = 50
    static let minWidth: CGFloat = 200
    static let topGapBelowMenuBar: CGFloat = 6

    static let islandCornerRadius: CGFloat = 24
    static let islandCollapsedWidth: CGFloat = 96
    static let islandCollapsedHeight: CGFloat = 30

    struct IslandFrameGeometry: Equatable {
        let expanded: NSRect
        let collapsed: NSRect
    }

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

    /// Computes expanded and collapsed frames for the floating pure-black Dynamic Island pill below the menu bar.
    static func computeIslandFrame(
        itemCount: Int,
        screenFrame: NSRect,
        visibleFrame: NSRect,
        anchorRect: NSRect?
    ) -> IslandFrameGeometry {
        let expanded = computePanelFrame(
            itemCount: itemCount,
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            anchorRect: anchorRect
        )
        let collapsedW = min(islandCollapsedWidth, expanded.width)
        let collapsedH = min(islandCollapsedHeight, expanded.height)
        let collapsed = NSRect(
            x: expanded.midX - collapsedW / 2,
            y: expanded.maxY - collapsedH + 4,
            width: collapsedW,
            height: collapsedH
        )
        return IslandFrameGeometry(expanded: expanded, collapsed: collapsed)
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

/// Floating panel supporting both Pure Black Dynamic Island (notch-attached) and Classic Frosted Glass styles.
final class FloatingBarPanel: NSPanel {
    var onItemClicked: ((BarItemDescriptor) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onOpenLayoutSettings: (() -> Void)?
    var onOpenSearch: (() -> Void)?
    var onMoveToVisible: ((BarItemDescriptor) -> Void)?

    private let hostView = NSView()
    private let visualEffectView = FloatingGlassEffectView()
    private let islandSurfaceView = DynamicIslandSurfaceView()
    private let shelfContainer = NSView()
    private let contentContainer = NSView()
    private let itemsScrollView = HorizontalFloatingScrollView()
    private let itemsStackView = NSStackView()
    private let trailingStackView = NSStackView()
    private let emptyButton = NSButton(title: "", target: nil, action: nil)
    private let hoverTooltipPanel = FloatingHoverLabelPanel()

    private var shelfTopConstraint: NSLayoutConstraint?
    private var contentLeadingConstraint: NSLayoutConstraint?
    private var contentTrailingConstraint: NSLayoutConstraint?
    private var trackingArea: NSTrackingArea?
    private var presentationGeneration: Int = 0
    private var currentStyle: FloatingBarStyle = .dynamicIsland
    private var lastIslandGeometry: FloatingBarLayout.IslandFrameGeometry?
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

        hostView.wantsLayer = true
        hostView.layer?.backgroundColor = NSColor.clear.cgColor

        visualEffectView.material = .popover
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 15
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 0.75
        visualEffectView.refreshBorderColor()
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false

        islandSurfaceView.translatesAutoresizingMaskIntoConstraints = false
        islandSurfaceView.isHidden = true

        shelfContainer.wantsLayer = true
        shelfContainer.translatesAutoresizingMaskIntoConstraints = false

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
        shelfContainer.addSubview(contentContainer)
        shelfContainer.addSubview(emptyButton)

        hostView.addSubview(visualEffectView)
        hostView.addSubview(islandSurfaceView)
        hostView.addSubview(shelfContainer)

        let shelfTop = shelfContainer.topAnchor.constraint(equalTo: hostView.topAnchor)
        let contentLeading = contentContainer.leadingAnchor.constraint(
            equalTo: shelfContainer.leadingAnchor,
            constant: FloatingBarLayout.horizontalPadding
        )
        let contentTrailing = contentContainer.trailingAnchor.constraint(
            equalTo: shelfContainer.trailingAnchor,
            constant: -FloatingBarLayout.horizontalPadding
        )
        self.shelfTopConstraint = shelfTop
        self.contentLeadingConstraint = contentLeading
        self.contentTrailingConstraint = contentTrailing

        NSLayoutConstraint.activate([
            visualEffectView.topAnchor.constraint(equalTo: hostView.topAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),

            islandSurfaceView.topAnchor.constraint(equalTo: hostView.topAnchor),
            islandSurfaceView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            islandSurfaceView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            islandSurfaceView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),

            shelfTop,
            shelfContainer.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            shelfContainer.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            shelfContainer.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),

            contentContainer.topAnchor.constraint(equalTo: shelfContainer.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: shelfContainer.bottomAnchor),
            contentLeading,
            contentTrailing,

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

            emptyButton.centerXAnchor.constraint(equalTo: shelfContainer.centerXAnchor),
            emptyButton.centerYAnchor.constraint(equalTo: shelfContainer.centerYAnchor)
        ])

        contentView = hostView
        installTrackingArea()
    }

    private func installTrackingArea() {
        if let trackingArea {
            hostView.removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        hostView.addTrackingArea(area)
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
        language: AppLanguage,
        style: FloatingBarStyle = .dynamicIsland,
        badges: [String: String] = [:]
    ) {
        presentationGeneration &+= 1
        currentScreen = screen ?? NSScreen.main
        currentStyle = style
        let isIsland = (style == .dynamicIsland)

        itemsStackView.arrangedSubviews.forEach {
            itemsStackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        trailingStackView.arrangedSubviews.forEach {
            trailingStackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        visualEffectView.isHidden = isIsland
        islandSurfaceView.isHidden = !isIsland
        hasShadow = !isIsland // DynamicIslandSurfaceView draws its own clean shadow/path

        if items.isEmpty {
            contentContainer.isHidden = true
            let emptyTitle = L10n.text(
                zh: "暂无隐藏图标 · 打开「菜单栏布局」配置 →",
                en: "No hidden items · Configure in Layout →",
                language: language
            )
            if isIsland {
                emptyButton.attributedTitle = NSAttributedString(
                    string: emptyTitle,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                        .foregroundColor: NSColor.white.withAlphaComponent(0.88)
                    ]
                )
            } else {
                emptyButton.title = emptyTitle
                emptyButton.contentTintColor = .controlAccentColor
            }
            emptyButton.isHidden = false
        } else {
            contentContainer.isHidden = false
            emptyButton.isHidden = true
            for item in items {
                let iconImage = icons[item.id] ?? fallbackIcon(for: item, language: language)
                let button = FloatingItemButton(
                    item: item,
                    image: iconImage,
                    language: language,
                    isDarkIsland: isIsland,
                    badgeText: badges[item.id],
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
                                in: self.currentScreen?.visibleFrame,
                                isDarkIsland: isIsland
                            )
                        } else {
                            self.hoverTooltipPanel.hideLabel()
                        }
                    }
                )
                itemsStackView.addArrangedSubview(button)
            }

            let divider = NSView()
            divider.wantsLayer = true
            divider.layer?.backgroundColor = (isIsland
                ? NSColor.white.withAlphaComponent(0.18)
                : NSColor.separatorColor).cgColor
            divider.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                divider.widthAnchor.constraint(equalToConstant: 1),
                divider.heightAnchor.constraint(equalToConstant: 20)
            ])
            trailingStackView.addArrangedSubview(divider)

            let searchBtn = FloatingActionButton(
                symbolName: "magnifyingglass",
                tooltip: L10n.text(zh: "搜索菜单栏图标", en: "Search Menu Bar", language: language),
                isDarkIsland: isIsland,
                target: self,
                action: #selector(openSearchClicked)
            )
            let layoutBtn = FloatingActionButton(
                symbolName: "slider.horizontal.3",
                tooltip: L10n.text(zh: "菜单栏布局设置", en: "Menu Bar Layout", language: language),
                isDarkIsland: isIsland,
                target: self,
                action: #selector(openLayoutSettingsClicked)
            )
            trailingStackView.addArrangedSubview(searchBtn)
            trailingStackView.addArrangedSubview(layoutBtn)

            itemsStackView.layoutSubtreeIfNeeded()
            itemsScrollView.contentView.scroll(to: .zero)
        }

        if isIsland, let targetScreen = currentScreen {
            let geometry = FloatingBarLayout.computeIslandFrame(
                itemCount: items.isEmpty ? 6 : items.count,
                screenFrame: targetScreen.frame,
                visibleFrame: targetScreen.visibleFrame,
                anchorRect: anchorRect
            )
            lastIslandGeometry = geometry
            islandSurfaceView.needsDisplay = true

            shelfTopConstraint?.constant = 0
            contentLeadingConstraint?.constant = FloatingBarLayout.horizontalPadding + 4
            contentTrailingConstraint?.constant = -(FloatingBarLayout.horizontalPadding + 4)

            level = .statusBar
            hasShadow = true

            setFrame(geometry.collapsed, display: true)
            alphaValue = 0
            shelfContainer.alphaValue = 0
            orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.14, 0.36, 1.0)
                animator().alphaValue = 1
                animator().setFrame(geometry.expanded, display: true)
                shelfContainer.animator().alphaValue = 1
            }
        } else if let targetScreen = currentScreen {
            lastIslandGeometry = nil
            level = .statusBar
            hasShadow = true
            shelfTopConstraint?.constant = 0
            contentLeadingConstraint?.constant = FloatingBarLayout.horizontalPadding
            contentTrailingConstraint?.constant = -FloatingBarLayout.horizontalPadding
            shelfContainer.alphaValue = 1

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
            lastIslandGeometry = nil
            shelfContainer.alphaValue = 1
            alphaValue = 1
            orderFrontRegardless()
        }
    }

    func hideBar() {
        hoverTooltipPanel.hideLabel()
        presentationGeneration &+= 1
        let expectedGen = presentationGeneration
        guard isVisible else { return }

        if currentStyle == .dynamicIsland, let geometry = lastIslandGeometry {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
                shelfContainer.animator().alphaValue = 0
                animator().setFrame(geometry.collapsed, display: true)
                animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.presentationGeneration == expectedGen else { return }
                self.orderOut(nil)
            })
        } else {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.presentationGeneration == expectedGen else { return }
                self.orderOut(nil)
            })
        }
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
            img.isTemplate = true
            return img
        }
        if let bundleID = item.bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        let fallback = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: accessibleName) ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }
}

/// Pure black Dynamic Island floating capsule surface with crisp hairline bezel stroke.
private final class DynamicIslandSurfaceView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 4, bounds.height > 4 else { return }
        let insetBounds = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = min(FloatingBarLayout.islandCornerRadius, insetBounds.height / 2)
        let path = NSBezierPath(roundedRect: insetBounds, xRadius: radius, yRadius: radius)

        NSColor.black.setFill()
        path.fill()

        NSColor.white.withAlphaComponent(0.14).setStroke()
        path.lineWidth = 0.75
        path.stroke()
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
    private let isDarkIsland: Bool

    init(symbolName: String, tooltip: String, isDarkIsland: Bool, target: AnyObject?, action: Selector) {
        self.isDarkIsland = isDarkIsland
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(config)
        self.isBordered = false
        self.contentTintColor = isDarkIsland ? NSColor.white.withAlphaComponent(0.68) : .secondaryLabelColor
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
        if isDarkIsland {
            contentTintColor = .white
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        } else {
            contentTintColor = .labelColor
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        contentTintColor = isDarkIsland ? NSColor.white.withAlphaComponent(0.68) : .secondaryLabelColor
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

private final class FloatingItemButton: NSButton {
    private let item: BarItemDescriptor
    private let language: AppLanguage
    private let isDarkIsland: Bool
    private let onClick: (BarItemDescriptor) -> Void
    private let onMoveToVisible: (BarItemDescriptor) -> Void
    private let onHover: (BarItemDescriptor?, NSView?) -> Void
    private let iconView: NSImageView

    init(
        item: BarItemDescriptor,
        image: NSImage,
        language: AppLanguage,
        isDarkIsland: Bool,
        badgeText: String? = nil,
        onClick: @escaping (BarItemDescriptor) -> Void,
        onMoveToVisible: @escaping (BarItemDescriptor) -> Void,
        onHover: @escaping (BarItemDescriptor?, NSView?) -> Void
    ) {
        self.item = item
        self.language = language
        self.isDarkIsland = isDarkIsland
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
        if isDarkIsland && image.isTemplate {
            iconView.contentTintColor = NSColor.white.withAlphaComponent(0.92)
        }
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

        if let badgeText, !badgeText.isEmpty {
            addBadgeOverlay(text: badgeText, isDarkIsland: isDarkIsland)
        }

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    private func addBadgeOverlay(text: String, isDarkIsland: Bool) {
        let isNumeric = DockBadgeMonitor.parseNumericBadge(text) != nil
        let badgeView = NSView()
        badgeView.wantsLayer = true
        badgeView.layer?.backgroundColor = NSColor.systemRed.cgColor
        badgeView.layer?.borderWidth = 1
        badgeView.layer?.borderColor = (isDarkIsland ? NSColor.black : NSColor.windowBackgroundColor).cgColor
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgeView)

        if isNumeric {
            let display = text.count > 3 ? "99+" : text
            badgeView.layer?.cornerRadius = 7
            let lbl = NSTextField(labelWithString: display)
            lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
            lbl.textColor = .white
            lbl.alignment = .center
            lbl.translatesAutoresizingMaskIntoConstraints = false
            badgeView.addSubview(lbl)
            NSLayoutConstraint.activate([
                badgeView.heightAnchor.constraint(equalToConstant: 14),
                badgeView.widthAnchor.constraint(greaterThanOrEqualToConstant: 14),
                badgeView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
                badgeView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
                lbl.leadingAnchor.constraint(equalTo: badgeView.leadingAnchor, constant: 3.5),
                lbl.trailingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: -3.5),
                lbl.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor)
            ])
        } else {
            badgeView.layer?.cornerRadius = 4
            NSLayoutConstraint.activate([
                badgeView.widthAnchor.constraint(equalToConstant: 8),
                badgeView.heightAnchor.constraint(equalToConstant: 8),
                badgeView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
                badgeView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
            ])
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if isDarkIsland {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                self.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
            }
        } else {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.12
                    self.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
                }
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
    private let darkBg = NSView()
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let root = NSView()
        root.wantsLayer = true

        vfx.material = .hudWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 7
        vfx.layer?.masksToBounds = true
        vfx.layer?.borderWidth = 0.5
        vfx.refreshBorderColor()
        vfx.translatesAutoresizingMaskIntoConstraints = false

        darkBg.wantsLayer = true
        darkBg.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.95).cgColor
        darkBg.layer?.cornerRadius = 8
        darkBg.layer?.borderWidth = 0.75
        darkBg.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        darkBg.translatesAutoresizingMaskIntoConstraints = false
        darkBg.isHidden = true

        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(vfx)
        root.addSubview(darkBg)
        root.addSubview(label)
        NSLayoutConstraint.activate([
            vfx.topAnchor.constraint(equalTo: root.topAnchor),
            vfx.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            vfx.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            vfx.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            darkBg.topAnchor.constraint(equalTo: root.topAnchor),
            darkBg.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            darkBg.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            darkBg.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            label.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: root.centerYAnchor)
        ])
        contentView = root
    }

    func show(text: String, below anchorRect: NSRect, in visibleFrame: NSRect?, isDarkIsland: Bool = false) {
        vfx.isHidden = isDarkIsland
        darkBg.isHidden = !isDarkIsland
        label.textColor = isDarkIsland ? NSColor.white.withAlphaComponent(0.92) : .labelColor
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
