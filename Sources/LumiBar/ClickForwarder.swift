import AppKit
import ApplicationServices
import CoreGraphics
import LumiBarCore

/// Forwards user clicks from the floating bar or search palette to the target status bar item.
final class ClickForwarder {
    /// Attempts zero-flicker AXPress first; falls back to temporary reveal + CGEvent mouse click.
    func triggerItem(
        _ item: BarItemDescriptor,
        screenMinX: Double = 0,
        temporarilyReveal: @escaping (BarSection) -> Void,
        restoreDividers: @escaping () -> Void
    ) {
        if tryAXPress(for: item) {
            return
        }

        // Fallback: temporarily reveal section, query live on-screen bounds, post synthetic click, and restore cursor & dividers.
        temporarilyReveal(item.section)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let bounds = MenuBarItemScanner.liveBounds(for: item.windowID)
            let clickX = bounds.map { Double($0.midX) } ?? (item.frameX + item.frameWidth / 2)
            let clickY = bounds.map { Double($0.midY) } ?? (item.frameY + item.frameHeight / 2)
            if clickX >= screenMinX - 4.0 {
                self.postClick(atX: clickX, y: clickY)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                restoreDividers()
            }
        }
    }

    private func tryAXPress(for item: BarItemDescriptor) -> Bool {
        guard AXIsProcessTrusted() else { return false }

        let apps = NSWorkspace.shared.runningApplications.filter { app in
            if let targetBundle = item.bundleIdentifier, let appBundle = app.bundleIdentifier {
                return targetBundle == appBundle
            }
            return app.localizedName == item.ownerName
        }

        for app in apps {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var extrasRef: CFTypeRef?
            let extrasStatus = AXUIElementCopyAttributeValue(
                appElement,
                "AXExtrasMenuBar" as CFString,
                &extrasRef
            )
            guard extrasStatus == .success, let extrasBar = extrasRef else { continue }

            var childrenRef: CFTypeRef?
            let childrenStatus = AXUIElementCopyAttributeValue(
                extrasBar as! AXUIElement,
                kAXChildrenAttribute as CFString,
                &childrenRef
            )
            guard childrenStatus == .success, let children = childrenRef as? [AXUIElement] else { continue }

            for child in children {
                if matchesElement(child, item: item) {
                    let pressStatus = AXUIElementPerformAction(child, kAXPressAction as CFString)
                    if pressStatus == .success {
                        return true
                    }
                }
            }
        }

        return false
    }

    private func matchesElement(_ element: AXUIElement, item: BarItemDescriptor) -> Bool {
        var posRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
           let posValue = posRef {
            var point = CGPoint.zero
            if AXValueGetValue(posValue as! AXValue, .cgPoint, &point) {
                if abs(Double(point.x) - item.frameX) <= 6 {
                    return true
                }
            }
        }

        if let title = item.title, !title.isEmpty {
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success,
               let axTitle = titleRef as? String,
               axTitle == title {
                return true
            }
        }

        return false
    }

    private func postClick(atX x: Double, y: Double) {
        guard AXIsProcessTrusted() else { return }
        let savedCursor = CGEvent(source: nil)?.location
        let point = CGPoint(x: x, y: y)
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        if let savedCursor {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                CGWarpMouseCursorPosition(savedCursor)
            }
        }
    }
}
