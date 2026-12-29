import AppKit

/// Refined macOS glass pill HUD toast with leading SF Symbol and smooth entrance motion.
final class FloatingHUDToast {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    func show(message: String, symbolName: String = "sparkles", duration: TimeInterval = 2.0) {
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(message: message, symbolName: symbolName, duration: duration)
        }
    }

    private func presentOnMain(message: String, symbolName: String, duration: TimeInterval) {
        dismissWorkItem?.cancel()
        panel?.orderOut(nil)

        let iconView = NSImageView()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = .controlAccentColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        let textSize = label.intrinsicContentSize
        let width = min(max(textSize.width + 58, 170), 460)
        let height: CGFloat = 38

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]

        let visualEffect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        visualEffect.material = .hudWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = height / 2
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.75
        let isDark = visualEffect.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        visualEffect.layer?.borderColor = (isDark
            ? NSColor.white.withAlphaComponent(0.22)
            : NSColor.black.withAlphaComponent(0.11)).cgColor

        visualEffect.addSubview(iconView)
        visualEffect.addSubview(label)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 15),
            iconView.centerYAnchor.constraint(equalTo: visualEffect.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: visualEffect.trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: visualEffect.centerYAnchor)
        ])

        panel.contentView = visualEffect

        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let originX = visible.midX - width / 2
            let finalY = visible.maxY - height - 20
            panel.setFrameOrigin(NSPoint(x: originX, y: finalY + 8))
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrameOrigin(NSPoint(x: originX, y: finalY))
            }
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }

        self.panel = panel

        let work = DispatchWorkItem { [weak self, weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if self?.panel === panel {
                    self?.panel = nil
                }
            })
        }
        self.dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
