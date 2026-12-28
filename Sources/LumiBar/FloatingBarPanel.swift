import AppKit
import LumiBarCore

/// Pure geometry helper for positioning the floating frosted-glass bar.
enum FloatingBarLayout {
    static let itemSlotSize: CGFloat = 34
    static let itemSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 8
    static let barHeight: CGFloat = 48
    static let minWidth: CGFloat = 140
    static let topGapBelowMenuBar: CGFloat = 6

    static func computePanelFrame(
        itemCount: Int,
        screenFrame: NSRect,
        visibleFrame: NSRect,
        anchorRect: NSRect?
    ) -> NSRect {
        let count = max(1, itemCount)
        let contentWidth = CGFloat(count) * itemSlotSize + CGFloat(max(0, count - 1)) * itemSpacing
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

/// Native frosted-glass floating bar displayed below the menu bar on notched displays (or when forced).
final class FloatingBarPanel: NSPanel {
    var onItemClicked: ((BarItemDescriptor) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private let visualEffectView = NSVisualEffectView()
    private let stackView = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private var trackingArea: NSTrackingArea?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: FloatingBarLayout.barHeight),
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

        emptyLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true

        visualEffectView.addSubview(stackView)
        visualEffectView.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor)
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
        stackView.arrangedSubviews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if items.isEmpty {
            emptyLabel.stringValue = L10n.text(
                zh: "暂无隐藏图标（⌘拖动图标到 | 左侧）",
                en: "No hidden items (⌘-drag icons left of |)",
                language: language
            )
            emptyLabel.isHidden = false
        } else {
            emptyLabel.isHidden = true
            for item in items {
                let button = FloatingItemButton(item: item, image: icons[item.id] ?? fallbackIcon(for: item)) { [weak self] clicked in
                    self?.onItemClicked?(clicked)
                }
                stackView.addArrangedSubview(button)
            }
        }

        let targetScreen = screen ?? NSScreen.main
        if let targetScreen {
            let panelFrame = FloatingBarLayout.computePanelFrame(
                itemCount: items.isEmpty ? 4 : items.count,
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
    private let onClick: (BarItemDescriptor) -> Void

    init(item: BarItemDescriptor, image: NSImage, onClick: @escaping (BarItemDescriptor) -> Void) {
        self.item = item
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: FloatingBarLayout.itemSlotSize, height: FloatingBarLayout.itemSlotSize))

        self.image = image
        self.imageScaling = .scaleProportionallyDown
        self.isBordered = false
        self.bezelStyle = .regularSquare
        self.toolTip = item.displayName
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.target = self
        self.action = #selector(handleTap)

        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: FloatingBarLayout.itemSlotSize),
            heightAnchor.constraint(equalToConstant: FloatingBarLayout.itemSlotSize)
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
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func handleTap() {
        onClick(item)
    }
}
