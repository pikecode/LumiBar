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
        if let windowList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
            for info in windowList {
                guard let id = info[kCGWindowNumber as String] as? UInt32, id == windowID,
                      let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                    continue
                }
                return bounds
            }
        }
        return liveAXBounds(for: windowID)
    }

    /// Scans current menu bar status items from WindowServer, optionally scoped to `screen`.
    func scanItems(
        hiddenDividerX: Double?,
        alwaysHiddenDividerX: Double?,
        screen: NSScreen? = nil,
        includeSystemItems: Bool = true,
        isExpandedLayout: Bool = false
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
        var sawExternalStatusWindow = false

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

            sawExternalStatusWindow = true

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

        // macOS 27+ unifies menu bar rendering under MenuBarAgent (layer 24) and no longer
        // exposes per-item layer-25 windows via CGWindowListCopyWindowInfo. Fall back to AXExtrasMenuBar.
        if !sawExternalStatusWindow, rawItems.isEmpty, AXIsProcessTrusted() {
            return scanItemsViaAX(
                hiddenDividerX: hiddenDividerX,
                alwaysHiddenDividerX: alwaysHiddenDividerX,
                targetBounds: targetBounds,
                includeSystemItems: includeSystemItems,
                selfPID: selfPID,
                isExpandedLayout: isExpandedLayout
            )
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

        let sorted = results.sorted { $0.frameX < $1.frameX }
        Self.axRegistryLock.lock()
        Self.lastKnownHiddenItems = sorted.filter { $0.section != .visible }
        Self.axRegistryLock.unlock()
        return sorted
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

    private func extractAXLabel(from element: AXUIElement, allowChildren: Bool = true) -> String? {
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
                        case "spotlight": return "Spotlight"
                        case "siri": return "Siri"
                        case "nowplaying": return "NowPlaying"
                        case "screenmirroring": return "ScreenMirroring"
                        case "airdrop": return "AirDrop"
                        case "display": return "Display"
                        default: return token
                        }
                    }
                    return cleaned
                }
            }
        }
        // On macOS 27+, MenuBarAgent wraps system items (Battery, Wi-Fi, Control Center, Clock)
        // inside an AXGroup/AXHostingView whose first child carries the actual AXIdentifier/AXDescription.
        if allowChildren {
            var subChildrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &subChildrenRef) == .success,
               let subChildren = subChildrenRef as? [AXUIElement] {
                for sub in subChildren {
                    if let label = extractAXLabel(from: sub, allowChildren: false) {
                        return label
                    }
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

    // MARK: - macOS 27+ AXExtrasMenuBar Fallback

    private struct AXItemRef {
        let pid: Int32
        let childIndex: Int
        let identifier: String?
        var lastX: Double
    }

    private static let axRegistryLock = NSLock()
    private static var axRegistry: [UInt32: AXItemRef] = [:]
    private static var cachedHiddenAXItems: [(pid: Int32, item: BarItemDescriptor)] = []
    private static var lastKnownHiddenItems: [BarItemDescriptor] = []

    var hasCachedHiddenAXItems: Bool {
        Self.axRegistryLock.lock()
        defer { Self.axRegistryLock.unlock() }
        return !Self.cachedHiddenAXItems.isEmpty
    }

    /// Returns the most recently discovered hidden/always-hidden items without triggering any menu bar expansion.
    func currentHiddenItemsSnapshot() -> [BarItemDescriptor] {
        Self.axRegistryLock.lock()
        let axCached = Self.cachedHiddenAXItems.map(\.item)
        let fallback = Self.lastKnownHiddenItems
        Self.axRegistryLock.unlock()
        return axCached.isEmpty ? fallback : axCached
    }

    private static func registerAXItem(
        pid: Int32,
        childIndex: Int,
        identifier: String?,
        x: Double
    ) -> UInt32 {
        let key = "\(pid)#\(identifier ?? "idx-\(childIndex)")"
        var hash: UInt32 = 2166136261
        for byte in key.utf8 {
            hash ^= UInt32(byte)
            hash &*= 16777619
        }
        var syntheticID = (hash & 0x7FFF_FFFF) | 0x8000_0000

        axRegistryLock.lock()
        defer { axRegistryLock.unlock() }
        while let existing = axRegistry[syntheticID],
              existing.pid != pid || existing.childIndex != childIndex || existing.identifier != identifier {
            syntheticID = ((syntheticID &+ 1) & 0x7FFF_FFFF) | 0x8000_0000
        }
        axRegistry[syntheticID] = AXItemRef(
            pid: pid,
            childIndex: childIndex,
            identifier: identifier,
            lastX: x
        )
        return syntheticID
    }

    private static func liveAXBounds(for windowID: UInt32) -> CGRect? {
        guard (windowID & 0x8000_0000) != 0, AXIsProcessTrusted() else { return nil }

        axRegistryLock.lock()
        let ref = axRegistry[windowID]
        axRegistryLock.unlock()
        guard let itemRef = ref else { return nil }

        let appElement = AXUIElementCreateApplication(itemRef.pid)
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let extrasBar = extrasRef else {
            return nil
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(extrasBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement],
              !children.isEmpty else {
            return nil
        }

        var matchedElement: AXUIElement?
        if let targetID = itemRef.identifier, !targetID.isEmpty {
            for child in children {
                if Self.extractAXRawIdentifier(from: child) == targetID {
                    matchedElement = child
                    break
                }
            }
        }
        if matchedElement == nil, itemRef.childIndex >= 0, itemRef.childIndex < children.count {
            matchedElement = children[itemRef.childIndex]
        }

        guard let element = matchedElement, let bounds = axElementBounds(element) else {
            return nil
        }

        axRegistryLock.lock()
        axRegistry[windowID]?.lastX = Double(bounds.origin.x)
        axRegistryLock.unlock()
        return bounds
    }

    private static func axElementBounds(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    private static func extractAXRawIdentifier(from element: AXUIElement) -> String? {
        var idRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &idRef) == .success,
           let idStr = idRef as? String, !idStr.isEmpty {
            return idStr
        }
        var subChildrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &subChildrenRef) == .success,
           let subChildren = subChildrenRef as? [AXUIElement] {
            for sub in subChildren {
                var subIDRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(sub, kAXIdentifierAttribute as CFString, &subIDRef) == .success,
                   let subID = subIDRef as? String, !subID.isEmpty {
                    return subID
                }
            }
        }
        return nil
    }

    private func scanItemsViaAX(
        hiddenDividerX: Double?,
        alwaysHiddenDividerX: Double?,
        targetBounds: ScreenScanBounds?,
        includeSystemItems: Bool,
        selfPID: Int32,
        isExpandedLayout: Bool
    ) -> [BarItemDescriptor] {
        var results: [BarItemDescriptor] = []
        var liveEntries: [(pid: Int32, item: BarItemDescriptor)] = []

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid != selfPID else { continue }

            let bundleID = app.bundleIdentifier
            let isSystem = bundleID?.hasPrefix("com.apple.") ?? false
            if !includeSystemItems && isSystem {
                continue
            }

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

            let ownerName = app.localizedName ?? bundleID ?? "App"

            for (index, child) in children.enumerated() {
                // Skip transient macOS 27 Live Activity pills (e.g. privacy/override transparency indicator).
                var subroleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXSubroleAttribute as CFString, &subroleRef) == .success,
                   let subrole = subroleRef as? String, subrole == "AXLiveActivity" {
                    continue
                }

                guard let bounds = Self.axElementBounds(child) else { continue }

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

                let rawIdentifier = Self.extractAXRawIdentifier(from: child)
                if let rawIdentifier,
                   rawIdentifier.hasPrefix("live-activity-pill-") || rawIdentifier == "menu-bar-overflow-indicator" {
                    continue
                }

                let syntheticID = Self.registerAXItem(
                    pid: pid,
                    childIndex: index,
                    identifier: rawIdentifier,
                    x: Double(bounds.origin.x)
                )
                let resolvedTitle = extractAXLabel(from: child)
                let section = Self.partitionSection(
                    itemX: Double(bounds.origin.x),
                    hiddenDividerX: hiddenDividerX,
                    alwaysHiddenDividerX: alwaysHiddenDividerX
                )

                let descriptor = BarItemDescriptor(
                    id: "\(pid)-\(syntheticID)",
                    ownerName: ownerName,
                    bundleIdentifier: bundleID,
                    title: resolvedTitle,
                    windowID: syntheticID,
                    frameX: Double(bounds.origin.x),
                    frameY: Double(bounds.origin.y),
                    frameWidth: Double(bounds.width),
                    frameHeight: Double(bounds.height),
                    section: section,
                    isSystemItem: isSystem
                )
                results.append(descriptor)
                liveEntries.append((pid: pid, item: descriptor))
            }
        }

        // On macOS 26+, MenuBarAgent removes occluded (hidden) items from AXExtrasMenuBar while collapsed.
        // Cache hidden items whenever dividers are expanded, and merge still-running cached hidden items when collapsed.
        Self.axRegistryLock.lock()
        if isExpandedLayout {
            Self.cachedHiddenAXItems = liveEntries.filter { $0.item.section != .visible }
        } else {
            let liveIDs = Set(results.map(\.id))
            let runningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            let liveHidden = liveEntries.filter { $0.item.section != .visible }
            if !liveHidden.isEmpty {
                // Keep live hidden items and retain any cached hidden items that are occluded (not in live results)
                let occludedCached = Self.cachedHiddenAXItems.filter { entry in
                    runningPIDs.contains(entry.pid) && !liveIDs.contains(entry.item.id)
                }
                Self.cachedHiddenAXItems = liveHidden + occludedCached
                results.append(contentsOf: occludedCached.map(\.item))
            } else {
                let validCached = Self.cachedHiddenAXItems.filter { entry in
                    runningPIDs.contains(entry.pid) && !liveIDs.contains(entry.item.id)
                }
                Self.cachedHiddenAXItems = validCached
                results.append(contentsOf: validCached.map(\.item))
            }
        }
        Self.axRegistryLock.unlock()

        let sorted = results.sorted { $0.frameX < $1.frameX }
        Self.axRegistryLock.lock()
        Self.lastKnownHiddenItems = sorted.filter { $0.section != .visible }
        Self.axRegistryLock.unlock()
        return sorted
    }
}
