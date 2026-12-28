import AppKit
import LumiBarCore
import ScreenCaptureKit

/// On-demand, zero-polling thumbnail capturer for menu bar status items using ScreenCaptureKit.
final class MenuBarIconCapturer {
    private struct CacheEntry {
        let image: NSImage
        let capturedAt: Date
    }

    private var cache: [UInt32: CacheEntry] = [:]
    private let cacheTTL: TimeInterval = 15

    func clearCache() {
        cache.removeAll()
    }

    /// Captures icons for the requested descriptors on demand.
    func captureIcons(for items: [BarItemDescriptor]) async -> [String: NSImage] {
        var result: [String: NSImage] = [:]
        var missingItems: [BarItemDescriptor] = []
        let now = Date()

        for item in items {
            if let entry = cache[item.windowID], now.timeIntervalSince(entry.capturedAt) < cacheTTL {
                result[item.id] = entry.image
            } else {
                missingItems.append(item)
            }
        }

        guard !missingItems.isEmpty else { return result }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let windowsByID = Dictionary(uniqueKeysWithValues: content.windows.map { ($0.windowID, $0) })

            for item in missingItems {
                guard let scWindow = windowsByID[CGWindowID(item.windowID)] else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let config = SCStreamConfiguration()
                let scale = 2
                config.width = max(1, Int(item.frameWidth) * scale)
                config.height = max(1, Int(item.frameHeight) * scale)
                config.scalesToFit = true
                config.showsCursor = false

                if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                    let nsImage = NSImage(
                        cgImage: cgImage,
                        size: NSSize(width: item.frameWidth, height: item.frameHeight)
                    )
                    cache[item.windowID] = CacheEntry(image: nsImage, capturedAt: now)
                    result[item.id] = nsImage
                }
            }
        } catch {
            // Permission denied or capture unavailable: caller falls back to app icon / SF Symbol.
        }

        return result
    }
}
