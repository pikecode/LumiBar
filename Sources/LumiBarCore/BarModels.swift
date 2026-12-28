import Foundation

/// Menu bar section partition determined by divider positions.
public enum BarSection: String, Codable, CaseIterable, Sendable, Equatable {
    /// Always visible on the right side of the menu bar.
    case visible
    /// Collapsed during normal use; shown inline on expand or in the floating bar.
    case hidden
    /// Hidden even when expanded; only accessible via Option-expand or global search.
    case alwaysHidden
}

/// How hidden items are presented when expanded.
public enum BarDisplayMode: String, Codable, CaseIterable, Sendable, Equatable {
    /// Uses floating bar on notched screens and inline expansion on unnotched screens.
    case auto
    /// Always expands inline in the system menu bar.
    case inline
    /// Always opens the floating frosted-glass bar below the menu bar.
    case floatingBar
}

/// Auto-collapse timeout presets after expanding hidden items.
public enum AutoCollapseDelay: String, Codable, CaseIterable, Sendable, Equatable {
    case seconds3
    case seconds5
    case seconds10
    case manual

    public var timeInterval: TimeInterval? {
        switch self {
        case .seconds3: return 3
        case .seconds5: return 5
        case .seconds10: return 10
        case .manual: return nil
        }
    }
}

/// Deterministic runtime phase of the menu bar controller.
public enum BarPhase: String, Codable, Sendable, Equatable {
    case collapsed
    case expandedInline
    case expandedFloatingBar
    case expandedAlwaysHidden
}

/// Snapshot of macOS TCC permissions relevant to LumiBar.
public struct PermissionSnapshot: Codable, Equatable, Sendable {
    public var accessibilityGranted: Bool
    public var screenRecordingGranted: Bool

    public init(accessibilityGranted: Bool, screenRecordingGranted: Bool) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
    }

    /// Floating bar works with thumbnails when Screen Recording is granted, and with app icons otherwise.
    public var canUseFloatingBar: Bool {
        true
    }

    /// Live menu bar thumbnail capture requires Screen Recording permission.
    public var canCaptureThumbnails: Bool {
        screenRecordingGranted
    }

    /// Programmatic AXPress / click forwarding benefits from Accessibility permission.
    public var canUseClickForwarding: Bool {
        accessibilityGranted
    }
}

/// Pure-data descriptor of a discovered menu bar status item.
public struct BarItemDescriptor: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let ownerName: String
    public let bundleIdentifier: String?
    public let title: String?
    public let windowID: UInt32
    public let frameX: Double
    public let frameY: Double
    public let frameWidth: Double
    public let frameHeight: Double
    public let section: BarSection
    public let isSystemItem: Bool

    public init(
        id: String,
        ownerName: String,
        bundleIdentifier: String? = nil,
        title: String? = nil,
        windowID: UInt32,
        frameX: Double,
        frameY: Double,
        frameWidth: Double,
        frameHeight: Double,
        section: BarSection,
        isSystemItem: Bool = false
    ) {
        self.id = id
        self.ownerName = ownerName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.windowID = windowID
        self.frameX = frameX
        self.frameY = frameY
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        self.section = section
        self.isSystemItem = isSystemItem
    }

    /// True for macOS-locked rightmost items (Control Center `BentoBox` and `Clock`) that macOS forbids moving.
    public var isSystemLocked: Bool {
        guard bundleIdentifier == "com.apple.controlcenter" else { return false }
        let rawTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return rawTitle == "BentoBox" || rawTitle == "Clock"
    }

    /// Human-friendly display label preferring ownerName, normalizing macOS system items & stripping "Item-N".
    public var displayName: String {
        let cleanedTitle = Self.meaningfulTitle(title)
        if bundleIdentifier == "com.apple.TextInputMenuAgent" || ownerName == "TextInputMenuAgent" {
            return "输入法 / Input Source"
        }
        if bundleIdentifier == "com.apple.controlcenter", let cleanedTitle {
            switch cleanedTitle {
            case "BentoBox": return "控制中心"
            case "Clock": return "时钟"
            case "Sound": return "声音"
            case "WiFi": return "Wi-Fi"
            case "Bluetooth": return "蓝牙"
            case "Battery": return "电池"
            case "FocusModes": return "专注模式"
            case "NowPlaying": return "播放中"
            case "ScreenMirroring": return "隔空投屏"
            case "AirDrop": return "隔空投送"
            case "Display": return "显示器"
            default: return cleanedTitle
            }
        }
        if !ownerName.isEmpty {
            if let cleanedTitle, cleanedTitle != ownerName {
                return "\(ownerName) — \(cleanedTitle)"
            }
            return ownerName
        }
        if let cleanedTitle {
            return cleanedTitle
        }
        return bundleIdentifier ?? "Unknown Item"
    }

    /// Suggested SF Symbol name for macOS system items whose app bundle has no user-facing icon.
    public var systemSymbolName: String? {
        if bundleIdentifier == "com.apple.TextInputMenuAgent" || ownerName == "TextInputMenuAgent" {
            return "character.textbox"
        }
        if bundleIdentifier == "com.apple.controlcenter", let raw = Self.meaningfulTitle(title) {
            switch raw {
            case "BentoBox": return "switch.2"
            case "Clock": return "clock.fill"
            case "Sound": return "speaker.wave.2.fill"
            case "WiFi": return "wifi"
            case "Bluetooth": return "dot.radiowaves.left.and.right"
            case "Battery": return "battery.100"
            case "FocusModes": return "moon.fill"
            case "NowPlaying": return "play.circle.fill"
            case "ScreenMirroring": return "rectangle.on.rectangle"
            default: return "slider.horizontal.3"
            }
        }
        return nil
    }

    private static func meaningfulTitle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("Item-") || trimmed == "StatusItem" {
            return nil
        }
        return trimmed
    }
}
