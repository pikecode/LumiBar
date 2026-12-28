import AppKit
import ApplicationServices
import CoreGraphics
import LumiBarCore

/// Programmatically moves a menu bar status item across dividers using Command-drag CGEvent.
final class MenuBarLayoutMover {
    func moveItem(
        _ item: BarItemDescriptor,
        to targetSection: BarSection,
        hiddenDividerX: Double,
        alwaysHiddenDividerX: Double
    ) -> Bool {
        guard AXIsProcessTrusted() else { return false }

        let startX = item.frameX + item.frameWidth / 2
        let startY = max(12.0, item.frameY + item.frameHeight / 2)

        let targetX: Double
        switch targetSection {
        case .alwaysHidden:
            targetX = max(40.0, alwaysHiddenDividerX - 24.0)
        case .hidden:
            targetX = (alwaysHiddenDividerX + hiddenDividerX) / 2.0
        case .visible:
            targetX = hiddenDividerX + 28.0
        }

        guard abs(targetX - startX) > 6 else { return true }

        let startPoint = CGPoint(x: startX, y: startY)
        let endPoint = CGPoint(x: targetX, y: startY)

        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: startPoint, mouseButton: .left),
              let drag = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: endPoint, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: endPoint, mouseButton: .left) else {
            return false
        }

        down.flags = .maskCommand
        drag.flags = .maskCommand
        up.flags = .maskCommand

        down.post(tap: .cghidEventTap)
        usleep(40_000)
        drag.post(tap: .cghidEventTap)
        usleep(40_000)
        up.post(tap: .cghidEventTap)
        return true
    }
}
