import AppKit
import ApplicationServices
import CoreGraphics
import LumiBarCore

/// Discovers active macOS menu bar status items and partitions them by divider X-coordinates.
final class MenuBarItemScanner {
    /// Target screen menu bar geometry in CoreGraphics global top-left coordinates.
    struct ScreenScanBounds: Equatable {
        let minX: Double
        let maxX: Double
        let topCGY: Double
        let menuBarHeight: Double
        let hasHorizontallyAdjacentScreen: Bool
    }

    /// Pure helper for deterministic section partitioning.
    static func partitionSection(
        itemX: Double,
        hiddenDividerX: Double?,
        alwaysHiddenDividerX: Double?
    ) -> BarSection {
        if let alwaysX = alwaysHiddenDividerX, itemX < alwaysX {
            return .alwaysHidden
        }
        if let hiddenX = hiddenDividerX, itemX < hiddenX {
            return .hidden
        }
        return .visible
    }

    /// Pure helper deciding whether a status-layer window belongs to `screen` (handling multi-display coordinates).
    static func belongsToScreen(
        bounds: CGRect,
        screen: ScreenScanBounds,
        hiddenDividerX: Double?
    ) -> Bool {
        let maxHeight = max(48.0, screen.menuBarHeight + 12.0)
        guard bounds.width > 1, bounds.width <= 260,
              bounds.height > 1, bounds.height <= maxHeight else {
            return false
        }

        let itemY = Double(bounds.origin.y)
        guard itemY >= screen.topCGY - 2.0, itemY <= screen.topCGY + maxHeight else {
            return false
        }

        let itemX = Double(bounds.origin.x)
        // Visible on target screen
        if itemX >= screen.minX - 4.0 && itemX <= screen.maxX + 4.0 {
            return true
        }
        // Single screen or vertically stacked displays: any negative/overflow item left of maxX belongs here
        if !screen.hasHorizontallyAdjacentScreen && itemX <= screen.maxX + 4.0 {
            return true
        }
        // Horizontally adjacent displays: only accept items pushed off-screen left of collapsed divider
        if let hx = hiddenDividerX, hx < screen.minX, itemX < hx {
            return true
        }
        return false
    }

    /// Converts an AppKit `NSScreen` into CG global top-left scan bounds.
    static func scanBounds(
        for screen: NSScreen,
        allScreens: [NSScreen] = NSScreen.screens
    ) -> ScreenScanBounds {
        let primaryHeight = allScreens.first?.frame.height ?? screen.frame.height
        let topCGY = Double(primaryHeight - screen.frame.maxY)
        let menuBarHeight = max(24.0, Double(screen.frame.maxY - screen.visibleFrame.maxY))
        let hasHorizontalNeighbor = allScreens.contains { other in
            guard other !== screen, other.frame != screen.frame else { return false }
            let otherTopCGY = Double(primaryHeight - other.frame.maxY)
            return abs(otherTopCGY - topCGY) <= max(48.0, menuBarHeight + 12.0)
        }
        return ScreenScanBounds(
            minX: Double(screen.frame.minX),
            maxX: Double(screen.frame.maxX),
            topCGY: topCGY,
            menuBarHeight: menuBarHeight,
            hasHorizontallyAdjacentScreen: hasHorizontalNeighbor
        )
    }

    /// Looks up the live CGWindow bounds (top-left global coordinates) for a specific status item window.
    static func liveBounds(for windowID: UInt32) -> CGRect? {
        guard let windowList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in windowList {
            guard let id = info[kCGWindowNumber as String] as? UInt32, id == windowID,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            return bounds
        }
        return nil
    }

    /// Scans current menu bar status items from WindowServer, optionally scoped to `screen`.
    func scanItems(
        hiddenDividerX: Double?,
        alwaysHiddenDividerX: Double?,
        screen: NSScreen? = nil,
        includeSystemItems: Bool = true
    ) -> [BarItemDescriptor] {
        guard let windowList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let targetBounds = targetScreen.map { Self.scanBounds(for: $0) }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))

        struct RawItem {
            let pid: Int32
            let windowID: UInt32
            let bounds: CGRect
            let ownerName: String
            let bundleID: String?
            let title: String?
            let isSystem: Bool
        }

        var rawItems: [RawItem] = []

        for info in windowList {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  layer == statusLayer,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  pid != selfPID,
                  let windowID = info[kCGWindowNumber as String] as? UInt32,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            if let targetBounds {
                guard Self.belongsToScreen(bounds: bounds, screen: targetBounds, hiddenDividerX: hiddenDividerX) else {
                    continue
                }
            } else {
                guard bounds.width > 1, bounds.width <= 260,
                      bounds.height > 1, bounds.height <= 48,
                      bounds.origin.y >= 0, bounds.origin.y <= 48 else {
                    continue
                }
            }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let title = info[kCGWindowName as String] as? String
            let app = NSRunningApplication(processIdentifier: pid)
            let bundleID = app?.bundleIdentifier
            let isSystem = bundleID?.hasPrefix("com.apple.") ?? false

            if !includeSystemItems && isSystem {
                continue
            }

            rawItems.append(RawItem(
                pid: pid,
                windowID: windowID,
                bounds: bounds,
                ownerName: ownerName,
                bundleID: bundleID,
                title: title,
                isSystem: isSystem
            ))
        }

        // When Screen Recording is not granted, macOS omits `kCGWindowName` (title == nil) for other apps.
        // Fall back to Accessibility (`AXExtrasMenuBar`) per affected PID so Control Center sub-items
        // retain accurate names and `isSystemLocked` detection.
        let axTitlesByPID = fetchAXFallbackTitles(for: rawItems.map { ($0.pid, $0.title) })

        var results: [BarItemDescriptor] = []
        results.reserveCapacity(rawItems.count)

        for raw in rawItems {
            let resolvedTitle: String?
            if let existing = raw.title, !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resolvedTitle = existing
            } else if let axCandidates = axTitlesByPID[raw.pid] {
                resolvedTitle = matchAXTitle(forX: Double(raw.bounds.origin.x), candidates: axCandidates)
            } else {
                resolvedTitle = nil
            }

            let section = Self.partitionSection(
                itemX: Double(raw.bounds.origin.x),
                hiddenDividerX: hiddenDividerX,
                alwaysHiddenDividerX: alwaysHiddenDividerX
            )

            let descriptor = BarItemDescriptor(
                id: "\(raw.pid)-\(raw.windowID)",
                ownerName: raw.ownerName,
                bundleIdentifier: raw.bundleID,
                title: resolvedTitle,
                windowID: raw.windowID,
                frameX: Double(raw.bounds.origin.x),
                frameY: Double(raw.bounds.origin.y),
                frameWidth: Double(raw.bounds.width),
                frameHeight: Double(raw.bounds.height),
                section: section,
                isSystemItem: raw.isSystem
            )
            results.append(descriptor)
        }

        return results.sorted { $0.frameX < $1.frameX }
    }

    private struct AXExtraCandidate {
        let x: Double
        let label: String
    }

    private func fetchAXFallbackTitles(for items: [(pid: Int32, title: String?)]) -> [Int32: [AXExtraCandidate]] {
        guard AXIsProcessTrusted() else { return [:] }
        var pidsNeedingTitle = Set<Int32>()
        for entry in items {
            let trimmed = entry.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                pidsNeedingTitle.insert(entry.pid)
            }
        }
        guard !pidsNeedingTitle.isEmpty else { return [:] }

        var result: [Int32: [AXExtraCandidate]] = [:]
        for pid in pidsNeedingTitle {
            let appElement = AXUIElementCreateApplication(pid)
            var extrasRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
                  let extrasBar = extrasRef else {
                continue
            }

            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(extrasBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement] else {
                continue
            }

            var candidates: [AXExtraCandidate] = []
            for child in children {
                var posRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                      let posVal = posRef else {
                    continue
                }
                var pt = CGPoint.zero
                guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt) else { continue }

                if let label = extractAXLabel(from: child) {
                    candidates.append(AXExtraCandidate(x: Double(pt.x), label: label))
                }
            }
            if !candidates.isEmpty {
                result[pid] = candidates
            }
        }
        return result
    }

    private func extractAXLabel(from element: AXUIElement) -> String? {
        let attributes: [CFString] = [
            kAXIdentifierAttribute as CFString,
            kAXDescriptionAttribute as CFString,
            kAXTitleAttribute as CFString
        ]
        for attr in attributes {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr, &ref) == .success,
               let str = ref as? String {
                let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty, !cleaned.hasPrefix("Item-") {
                    // Normalize identifiers such as "com.apple.menuextra.clock" or "BentoBox"
                    if let lastSegment = cleaned.split(separator: ".").last, cleaned.contains("com.apple.") {
                        let token = String(lastSegment)
                        switch token.lowercased() {
                        case "clock": return "Clock"
                        case "controlcenter", "bentobox": return "BentoBox"
                        case "sound", "volume": return "Sound"
                        case "wifi", "airport": return "WiFi"
                        case "bluetooth": return "Bluetooth"
                        case "battery": return "Battery"
                        case "focus", "focusmodes": return "FocusModes"
                        default: return token
                        }
                    }
                    return cleaned
                }
            }
        }
        return nil
    }

    private func matchAXTitle(forX x: Double, candidates: [AXExtraCandidate]) -> String? {
        var best: (dist: Double, label: String)?
        for candidate in candidates {
            let dist = abs(candidate.x - x)
            if dist <= 8.0, best == nil || dist < best!.dist {
                best = (dist, candidate.label)
            }
        }
        return best?.label
    }
}
