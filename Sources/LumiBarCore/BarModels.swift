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

/// Visual appearance of the floating bar when expanded.
public enum FloatingBarStyle: String, Codable, CaseIterable, Sendable, Equatable {
    /// Pure black Dynamic Island expanding seamlessly from the MacBook notch.
    case dynamicIsland
    /// Classic translucent frosted-glass capsule below the menu bar.
    case classicGlass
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

    private var isControlCenterHost: Bool {
        bundleIdentifier == "com.apple.controlcenter" || bundleIdentifier == "com.apple.MenuBarAgent"
    }

    /// True for macOS-locked rightmost items (Control Center `BentoBox` and `Clock`) that macOS forbids moving.
    public var isSystemLocked: Bool {
        guard isControlCenterHost else { return false }
        let rawTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch rawTitle {
        case "BentoBox", "Clock", "Control Center", "控制中心", "时钟":
            return true
        default:
            return false
        }
    }

    /// Human-friendly display label localized to the system preferred language.
    public var displayName: String {
        displayName(language: .system)
    }

    /// Human-friendly display label preferring ownerName, normalizing macOS system items & stripping "Item-N".
    public func displayName(language: AppLanguage) -> String {
        let cleanedTitle = Self.meaningfulTitle(title)
        if bundleIdentifier == "com.apple.TextInputMenuAgent" || ownerName == "TextInputMenuAgent" {
            return L10n.text(zh: "输入法", en: "Input Source", language: language)
        }
        if isControlCenterHost, let cleanedTitle {
            switch cleanedTitle {
            case "BentoBox", "Control Center", "控制中心":
                return L10n.text(zh: "控制中心", en: "Control Center", language: language)
            case "Clock", "时钟":
                return L10n.text(zh: "时钟", en: "Clock", language: language)
            case "Sound", "声音":
                return L10n.text(zh: "声音", en: "Sound", language: language)
            case "WiFi", "Wi-Fi":
                return "Wi-Fi"
            case "Bluetooth", "蓝牙":
                return L10n.text(zh: "蓝牙", en: "Bluetooth", language: language)
            case "Battery", "电池":
                return L10n.text(zh: "电池", en: "Battery", language: language)
            case "FocusModes", "Focus", "专注模式":
                return L10n.text(zh: "专注模式", en: "Focus", language: language)
            case "NowPlaying", "Now Playing", "播放中":
                return L10n.text(zh: "播放中", en: "Now Playing", language: language)
            case "ScreenMirroring", "Screen Mirroring", "隔空投屏":
                return L10n.text(zh: "隔空投屏", en: "Screen Mirroring", language: language)
            case "AirDrop", "隔空投送":
                return L10n.text(zh: "隔空投送", en: "AirDrop", language: language)
            case "Display", "显示器":
                return L10n.text(zh: "显示器", en: "Display", language: language)
            default:
                return cleanedTitle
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
        if isControlCenterHost, let raw = Self.meaningfulTitle(title) {
            switch raw {
            case "BentoBox", "Control Center", "控制中心": return "switch.2"
            case "Clock", "时钟": return "clock.fill"
            case "Sound", "声音": return "speaker.wave.2.fill"
            case "WiFi", "Wi-Fi": return "wifi"
            case "Bluetooth", "蓝牙": return "dot.radiowaves.left.and.right"
            case "Battery", "电池": return "battery.100"
            case "FocusModes", "Focus", "专注模式": return "moon.fill"
            case "NowPlaying", "Now Playing", "播放中": return "play.circle.fill"
            case "ScreenMirroring", "Screen Mirroring", "隔空投屏": return "rectangle.on.rectangle"
            case "AirDrop", "隔空投送": return "airplayaudio"
            case "Display", "显示器": return "display"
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
