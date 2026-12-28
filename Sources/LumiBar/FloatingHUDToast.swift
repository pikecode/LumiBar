import AppKit

/// Lightweight non-activating HUD toast for subtle user feedback.
final class FloatingHUDToast {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    func show(message: String, duration: TimeInterval = 1.8) {
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(message: message, duration: duration)
        }
    }

    private func presentOnMain(message: String, duration: TimeInterval) {
        dismissWorkItem?.cancel()
        panel?.orderOut(nil)

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail

        let textSize = label.intrinsicContentSize
        let width = min(max(textSize.width + 36, 160), 420)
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

        label.frame = NSRect(x: 18, y: (height - textSize.height) / 2, width: width - 36, height: textSize.height)
        visualEffect.addSubview(label)
        panel.contentView = visualEffect

        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let originX = visible.midX - width / 2
            let originY = visible.maxY - height - 24
            panel.setFrameOrigin(NSPoint(x: originX, y: originY))
        }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }

        self.panel = panel

        let work = DispatchWorkItem { [weak self, weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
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
