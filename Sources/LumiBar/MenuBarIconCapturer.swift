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

    /// Captures icons for the requested descriptors concurrently on demand.
    func captureIcons(for items: [BarItemDescriptor]) async -> [String: NSImage] {
        var result: [String: NSImage] = [:]
        var missingItems: [BarItemDescriptor] = []
        let now = Date()

        // Prune expired cache entries so stale window IDs do not accumulate.
        cache = cache.filter { now.timeIntervalSince($0.value.capturedAt) < cacheTTL }

        for item in items {
            if let entry = cache[item.windowID] {
                result[item.id] = entry.image
            } else {
                missingItems.append(item)
            }
        }

        guard !missingItems.isEmpty else { return result }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let windowsByID = Dictionary(uniqueKeysWithValues: content.windows.map { ($0.windowID, $0) })

            let captured: [(BarItemDescriptor, CGImage)] = await withTaskGroup(
                of: (BarItemDescriptor, CGImage?).self
            ) { group in
                for item in missingItems {
                    guard let scWindow = windowsByID[CGWindowID(item.windowID)] else { continue }
                    group.addTask {
                        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                        let config = SCStreamConfiguration()
                        let scale = 2
                        config.width = max(1, Int(item.frameWidth) * scale)
                        config.height = max(1, Int(item.frameHeight) * scale)
                        config.scalesToFit = true
                        config.showsCursor = false

                        let cgImage = try? await SCScreenshotManager.captureImage(
                            contentFilter: filter,
                            configuration: config
                        )
                        return (item, cgImage)
                    }
                }

                var pairs: [(BarItemDescriptor, CGImage)] = []
                for await (item, cgImage) in group {
                    if let cgImage {
                        pairs.append((item, cgImage))
                    }
                }
                return pairs
            }

            for (item, cgImage) in captured {
                let nsImage = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: item.frameWidth, height: item.frameHeight)
                )
                cache[item.windowID] = CacheEntry(image: nsImage, capturedAt: now)
                result[item.id] = nsImage
            }
        } catch {
            // Permission denied or capture unavailable: caller falls back to app icon / SF Symbol.
        }

        return result
    }
}
