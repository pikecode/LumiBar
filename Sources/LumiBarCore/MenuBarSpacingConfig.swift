import Foundation

/// System-wide menu bar item spacing presets backed by NSGlobalDomain defaults.
public enum MenuBarSpacingPreset: String, Codable, CaseIterable, Sendable, Equatable {
    case systemDefault
    case compact
    case ultraCompact

    public static let defaultsDomain = "-g"
    public static let spacingKey = "NSStatusItemSpacing"
    public static let selectionPaddingKey = "NSStatusItemSelectionPadding"

    /// Target `NSStatusItemSpacing` value, or `nil` to remove override and restore macOS default.
    public var spacingValue: Int? {
        switch self {
        case .systemDefault: return nil
        case .compact: return 6
        case .ultraCompact: return 2
        }
    }

    /// Target `NSStatusItemSelectionPadding` value, or `nil` to remove override and restore macOS default.
    public var selectionPaddingValue: Int? {
        switch self {
        case .systemDefault: return nil
        case .compact: return 6
        case .ultraCompact: return 2
        }
    }

    /// Infers the matching preset from current global defaults values.
    public static func detect(spacing: Int?, padding: Int?) -> MenuBarSpacingPreset {
        switch (spacing, padding) {
        case (nil, nil):
            return .systemDefault
        case (6, 6):
            return .compact
        case (2, 2):
            return .ultraCompact
        default:
            if let s = spacing, s <= 3 {
                return .ultraCompact
            }
            if spacing != nil || padding != nil {
                return .compact
            }
            return .systemDefault
        }
    }
}
