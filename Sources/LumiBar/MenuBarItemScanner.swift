import AppKit
import CoreGraphics
import LumiBarCore

/// Discovers active macOS menu bar status items and partitions them by divider X-coordinates.
final class MenuBarItemScanner {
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

    /// Scans current menu bar status items from WindowServer.
    func scanItems(
        hiddenDividerX: Double?,
        alwaysHiddenDividerX: Double?,
        includeSystemItems: Bool = true
    ) -> [BarItemDescriptor] {
        guard let windowList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        var results: [BarItemDescriptor] = []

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

            // Filter out offscreen or non-icon windows (e.g. expanded dropdowns or 0-width items).
            guard bounds.width > 1, bounds.width <= 260,
                  bounds.height > 1, bounds.height <= 48,
                  bounds.origin.y >= 0, bounds.origin.y <= 48 else {
                continue
            }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let title = info[kCGWindowName as String] as? String
            let app = NSRunningApplication(processIdentifier: pid)
            let bundleID = app?.bundleIdentifier
            let isSystem = bundleID?.hasPrefix("com.apple.") ?? false

            if !includeSystemItems && isSystem {
                continue
            }

            let section = Self.partitionSection(
                itemX: Double(bounds.origin.x),
                hiddenDividerX: hiddenDividerX,
                alwaysHiddenDividerX: alwaysHiddenDividerX
            )

            let descriptor = BarItemDescriptor(
                id: "\(pid)-\(windowID)",
                ownerName: ownerName,
                bundleIdentifier: bundleID,
                title: title,
                windowID: windowID,
                frameX: Double(bounds.origin.x),
                frameY: Double(bounds.origin.y),
                frameWidth: Double(bounds.width),
                frameHeight: Double(bounds.height),
                section: section,
                isSystemItem: isSystem
            )
            results.append(descriptor)
        }

        return results.sorted { $0.frameX < $1.frameX }
    }
}
