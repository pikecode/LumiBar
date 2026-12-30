import AppKit
import ApplicationServices
import LumiBarCore

/// Reads live Dock badge counts (`AXStatusLabel`) for hidden menu bar apps without expanding or flickering the menu bar.
final class DockBadgeMonitor {
    struct BadgeSummary: Equatable {
        let perItemID: [String: String]
        let totalNumericCount: Int
        let hasAnyBadge: Bool

        static let empty = BadgeSummary(perItemID: [:], totalNumericCount: 0, hasAnyBadge: false)

        /// Compact text for LumiBar's main menu bar button (nil when no hidden app has unread notifications).
        var menuBarBadgeText: String? {
            if totalNumericCount > 99 { return "99+" }
            if totalNumericCount > 0 { return "\(totalNumericCount)" }
            return hasAnyBadge ? "•" : nil
        }
    }

    private var timer: Timer?
    private var lastSummary: BadgeSummary = .empty
    private static var bundleIDCacheLock = NSLock()
    private static var bundleIDByAppURL: [URL: String] = [:]

    var onSummaryChanged: ((BadgeSummary) -> Void)?
    var hiddenItemsProvider: (() -> [BarItemDescriptor])?

    /// Pure aggregation helper mapping Dock badges onto hidden menu bar items.
    static func aggregateBadges(
        hiddenItems: [BarItemDescriptor],
        dockBadgesByBundleID: [String: String],
        dockBadgesByTitle: [String: String]
    ) -> BadgeSummary {
        guard !hiddenItems.isEmpty else { return .empty }
        var perItem: [String: String] = [:]
        var seenApps = Set<String>()
        var numericTotal = 0

        for item in hiddenItems where item.section != .visible {
            let rawBadge: String?
            if let bid = item.bundleIdentifier, let b = dockBadgesByBundleID[bid], !b.isEmpty {
                rawBadge = b
            } else if let b = dockBadgesByTitle[item.ownerName], !b.isEmpty {
                rawBadge = b
            } else {
                rawBadge = nil
            }

            guard let badge = rawBadge?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !badge.isEmpty else {
                continue
            }

            perItem[item.id] = badge

            let dedupeKey = item.bundleIdentifier ?? item.ownerName
            if seenApps.insert(dedupeKey).inserted {
                if let value = parseNumericBadge(badge), value > 0 {
                    numericTotal += value
                }
            }
        }

        return BadgeSummary(
            perItemID: perItem,
            totalNumericCount: numericTotal,
            hasAnyBadge: !perItem.isEmpty
        )
    }

    static func parseNumericBadge(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Int(trimmed) {
            return direct
        }
        // Handle localized or suffixed badges such as "99+" or "12条"
        let digits = trimmed.prefix { $0.isNumber }
        if !digits.isEmpty, let value = Int(digits) {
            return value
        }
        return nil
    }

    func start(interval: TimeInterval = 2.5) {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        refreshNow()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @discardableResult
    func refreshNow() -> BadgeSummary {
        guard AXIsProcessTrusted(), let hiddenItems = hiddenItemsProvider?(), !hiddenItems.isEmpty else {
            if lastSummary != .empty {
                lastSummary = .empty
                onSummaryChanged?(.empty)
            }
            return .empty
        }

        let dockSnapshot = Self.readDockBadges()
        let summary = Self.aggregateBadges(
            hiddenItems: hiddenItems,
            dockBadgesByBundleID: dockSnapshot.byBundleID,
            dockBadgesByTitle: dockSnapshot.byTitle
        )

        if summary != lastSummary {
            lastSummary = summary
            onSummaryChanged?(summary)
        }
        return summary
    }

    /// Reads current non-empty `AXStatusLabel` values from macOS Dock tiles.
    private static func readDockBadges() -> (byBundleID: [String: String], byTitle: [String: String]) {
        guard let dockApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.dock"
        }) else {
            return ([:], [:])
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var listsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &listsRef) == .success,
              let lists = listsRef as? [AXUIElement] else {
            return ([:], [:])
        }

        var byBundleID: [String: String] = [:]
        var byTitle: [String: String] = [:]

        for list in lists {
            var tilesRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(list, kAXChildrenAttribute as CFString, &tilesRef) == .success,
                  let tiles = tilesRef as? [AXUIElement] else {
                continue
            }

            for tile in tiles {
                var badgeRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(tile, "AXStatusLabel" as CFString, &badgeRef) == .success,
                      let rawBadge = badgeRef as? String else {
                    continue
                }
                let badge = rawBadge.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !badge.isEmpty else { continue }

                var titleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(tile, kAXTitleAttribute as CFString, &titleRef) == .success,
                   let title = titleRef as? String, !title.isEmpty {
                    byTitle[title] = badge
                }

                var urlRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(tile, kAXURLAttribute as CFString, &urlRef) == .success,
                   let appURL = urlRef as? URL,
                   let bundleID = cachedBundleID(for: appURL) {
                    byBundleID[bundleID] = badge
                }
            }
        }

        return (byBundleID, byTitle)
    }

    private static func cachedBundleID(for appURL: URL) -> String? {
        bundleIDCacheLock.lock()
        if let cached = bundleIDByAppURL[appURL] {
            bundleIDCacheLock.unlock()
            return cached.isEmpty ? nil : cached
        }
        bundleIDCacheLock.unlock()

        let resolved = Bundle(url: appURL)?.bundleIdentifier ?? ""
        bundleIDCacheLock.lock()
        bundleIDByAppURL[appURL] = resolved
        bundleIDCacheLock.unlock()
        return resolved.isEmpty ? nil : resolved
    }
}
