import AppKit
import ApplicationServices
import CoreGraphics
import LumiBarCore

/// Programmatically moves or reorders a menu bar status item using a real Command-drag CGEvent sequence.
final class MenuBarLayoutMover {
    private static let commandKeyCode: CGKeyCode = 0x37 // Left Command

    /// Pure geometry helper computing the target X coordinate for reordering an item before or after `anchorBounds`.
    /// Targeting slightly inside the anchor's near edge crosses `anchorBounds.midX` (triggering macOS swap)
    /// without crossing adjacent neighbors or section dividers.
    static func reorderTargetX(
        anchorBounds: CGRect,
        placeBefore: Bool,
        screenFrame: NSRect?
    ) -> Double {
        let inset = min(6.0, max(2.0, Double(anchorBounds.width) * 0.25))
        let rawTarget = placeBefore
            ? Double(anchorBounds.minX) + inset
            : Double(anchorBounds.maxX) - inset
        if let screenFrame {
            let minX = Double(screenFrame.minX) + 8.0
            let maxX = Double(screenFrame.maxX) - 8.0
            return min(max(rawTarget, minX), maxX)
        }
        return rawTarget
    }

    /// Pure geometry helper computing target X when moving an item into a target section.
    /// Guarantees `.visible` drops to the right of BOTH `hiddenDividerFrame` and `mainControlFrame`
    /// so icons never get wedged between `|` and `[<]`.
    static func sectionTargetX(
        for targetSection: BarSection,
        hiddenDividerFrame: NSRect,
        alwaysHiddenDividerFrame: NSRect?,
        mainControlFrame: NSRect?,
        screenFrame: NSRect?
    ) -> Double {
        let minBoundX = Double(screenFrame?.minX ?? 0)
        let maxBoundX = Double(screenFrame?.maxX ?? 100_000)
        let minTargetX = minBoundX + 40.0
        let maxTargetX = maxBoundX - 20.0

        let leftControlMinX = min(
            Double(hiddenDividerFrame.minX),
            Double(mainControlFrame?.minX ?? hiddenDividerFrame.minX)
        )
        let rightControlMaxX = max(
            Double(hiddenDividerFrame.maxX),
            Double(mainControlFrame?.maxX ?? hiddenDividerFrame.maxX)
        )

        switch targetSection {
        case .alwaysHidden:
            let anchorMinX = min(leftControlMinX, Double((alwaysHiddenDividerFrame ?? hiddenDividerFrame).minX))
            return max(minTargetX, anchorMinX - 18.0)
        case .hidden:
            if let alwaysFrame = alwaysHiddenDividerFrame {
                let gap = leftControlMinX - Double(alwaysFrame.maxX)
                if gap >= 8 {
                    return Double(alwaysFrame.maxX) + gap / 2.0
                } else {
                    return (Double(alwaysFrame.midX) + leftControlMinX) / 2.0
                }
            } else {
                return max(minTargetX, leftControlMinX - 18.0)
            }
        case .visible:
            return min(maxTargetX, rightControlMaxX + 18.0)
        }
    }

    func moveItem(
        windowID: UInt32,
        to targetSection: BarSection,
        hiddenDividerFrame: NSRect,
        alwaysHiddenDividerFrame: NSRect?,
        mainControlFrame: NSRect? = nil,
        screenFrame: NSRect? = nil,
        completion: @escaping (Bool) -> Void
    ) {
        guard AXIsProcessTrusted() else {
            completion(false)
            return
        }

        guard let liveBounds = MenuBarItemScanner.liveBounds(for: windowID) else {
            completion(false)
            return
        }

        let minBoundX = Double(screenFrame?.minX ?? 0)
        let maxBoundX = Double(screenFrame?.maxX ?? 100_000)

        // Reject off-screen coordinates; caller must expand dividers first.
        guard Double(liveBounds.origin.x) >= minBoundX - 2.0,
              Double(liveBounds.origin.x) <= maxBoundX + 2.0 else {
            completion(false)
            return
        }

        let startX = Double(liveBounds.midX)
        let startY = Double(liveBounds.midY)
        let targetX = Self.sectionTargetX(
            for: targetSection,
            hiddenDividerFrame: hiddenDividerFrame,
            alwaysHiddenDividerFrame: alwaysHiddenDividerFrame,
            mainControlFrame: mainControlFrame,
            screenFrame: screenFrame
        )

        performCommandDrag(
            windowID: windowID,
            startX: startX,
            startY: startY,
            targetX: targetX,
            completion: completion
        )
    }

    /// Reorders `windowID` directly before (`placeBefore == true`) or after (`placeBefore == false`) `anchorWindowID`.
    func reorderItem(
        windowID: UInt32,
        relativeTo anchorWindowID: UInt32,
        placeBefore: Bool,
        screenFrame: NSRect? = nil,
        completion: @escaping (Bool) -> Void
    ) {
        guard AXIsProcessTrusted(), windowID != anchorWindowID else {
            completion(false)
            return
        }

        guard let sourceBounds = MenuBarItemScanner.liveBounds(for: windowID),
              let anchorBounds = MenuBarItemScanner.liveBounds(for: anchorWindowID) else {
            completion(false)
            return
        }

        let minBoundX = Double(screenFrame?.minX ?? 0)
        let maxBoundX = Double(screenFrame?.maxX ?? 100_000)

        // Both source and anchor must be visible on screen after expanding dividers.
        guard Double(sourceBounds.origin.x) >= minBoundX - 2.0,
              Double(sourceBounds.origin.x) <= maxBoundX + 2.0,
              Double(anchorBounds.origin.x) >= minBoundX - 2.0,
              Double(anchorBounds.origin.x) <= maxBoundX + 2.0 else {
            completion(false)
            return
        }

        let startX = Double(sourceBounds.midX)
        let startY = Double(sourceBounds.midY)
        let targetX = Self.reorderTargetX(
            anchorBounds: anchorBounds,
            placeBefore: placeBefore,
            screenFrame: screenFrame
        )

        performCommandDrag(
            windowID: windowID,
            startX: startX,
            startY: startY,
            targetX: targetX,
            completion: completion
        )
    }

    private func performCommandDrag(
        windowID: UInt32,
        startX: Double,
        startY: Double,
        targetX: Double,
        completion: @escaping (Bool) -> Void
    ) {
        if abs(targetX - startX) <= 4 {
            completion(true)
            return
        }

        let startPoint = CGPoint(x: startX, y: startY)
        let endPoint = CGPoint(x: targetX, y: startY)
        let savedCursor = CGEvent(source: nil)?.location
        let steps = max(14, min(28, Int(abs(targetX - startX) / 20.0)))

        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .combinedSessionState) ?? CGEventSource(stateID: .hidSystemState)

            // 1. Press physical Command modifier first so MenuBarAgent sees it before cursor arrives
            if let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: Self.commandKeyCode, keyDown: true) {
                cmdDown.flags = .maskCommand
                cmdDown.post(tap: .cghidEventTap)
            }
            usleep(45_000)

            // 2. Move cursor onto the target menu bar icon with Command held
            if let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: startPoint, mouseButton: .left) {
                move.flags = .maskCommand
                move.post(tap: .cghidEventTap)
            }
            usleep(30_000)

            // 3. Mouse down with Command held
            if let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: startPoint, mouseButton: .left) {
                down.flags = .maskCommand
                down.post(tap: .cghidEventTap)
            }
            usleep(55_000)

            // 4. Smooth incremental drag steps so macOS menu bar reorder recognizer engages
            for step in 1...steps {
                let t = Double(step) / Double(steps)
                let x = startX + (targetX - startX) * t
                let point = CGPoint(x: x, y: startY)
                if let drag = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left) {
                    drag.flags = .maskCommand
                    drag.post(tap: .cghidEventTap)
                }
                usleep(14_000)
            }

            usleep(40_000)

            // 5. Drop icon and release Command
            if let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: endPoint, mouseButton: .left) {
                up.flags = .maskCommand
                up.post(tap: .cghidEventTap)
            }
            usleep(30_000)

            if let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: Self.commandKeyCode, keyDown: false) {
                cmdUp.post(tap: .cghidEventTap)
            }

            // 6. Restore user's cursor position
            if let savedCursor {
                usleep(20_000)
                CGWarpMouseCursorPosition(savedCursor)
            }

            // 7. Verify whether macOS actually moved the item (some system items like Control Center are locked)
            usleep(60_000)
            let moved: Bool
            if let afterBounds = MenuBarItemScanner.liveBounds(for: windowID) {
                moved = abs(Double(afterBounds.midX) - startX) >= 4.0
            } else {
                moved = true
            }

            DispatchQueue.main.async {
                completion(moved)
            }
        }
    }
}
