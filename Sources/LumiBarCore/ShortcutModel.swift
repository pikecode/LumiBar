import Foundation

/// Carbon-compatible keyboard shortcut representation with zero Carbon import in LumiBarCore.
public struct ShortcutModel: Codable, Equatable, Sendable {
    // Carbon EventModifiers constants
    public static let cmdKeyMask: UInt32 = 1 << 8       // 256
    public static let shiftKeyMask: UInt32 = 1 << 9     // 512
    public static let optionKeyMask: UInt32 = 1 << 11   // 2048
    public static let controlKeyMask: UInt32 = 1 << 12  // 4096

    // Common ANSI virtual key codes
    public static let keyCodeB: UInt32 = 11
    public static let keyCodeH: UInt32 = 4
    public static let keyCodeL: UInt32 = 37

    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Default toggle expand/collapse shortcut: Option + Shift + L.
    public static let defaultToggle = ShortcutModel(
        keyCode: keyCodeL,
        modifiers: optionKeyMask | shiftKeyMask
    )

    /// Default hidden-item search palette shortcut: Option + Shift + B.
    public static let defaultSearch = ShortcutModel(
        keyCode: keyCodeB,
        modifiers: optionKeyMask | shiftKeyMask
    )

    /// Default always-hidden peek shortcut: Option + Shift + H.
    public static let defaultAlwaysHidden = ShortcutModel(
        keyCode: keyCodeH,
        modifiers: optionKeyMask | shiftKeyMask
    )

    /// Requires at least one modifier key so single letters cannot hijack typing.
    public var isValid: Bool {
        (modifiers & (Self.cmdKeyMask | Self.shiftKeyMask | Self.optionKeyMask | Self.controlKeyMask)) != 0
    }

    /// Human-readable glyph string such as "⌥⇧B".
    public var displayString: String {
        var parts = ""
        if (modifiers & Self.controlKeyMask) != 0 { parts += "⌃" }
        if (modifiers & Self.optionKeyMask) != 0 { parts += "⌥" }
        if (modifiers & Self.shiftKeyMask) != 0 { parts += "⇧" }
        if (modifiers & Self.cmdKeyMask) != 0 { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    /// Valid AppKit `NSMenuItem.keyEquivalent` string (empty string for unmapped key codes).
    public var menuKeyEquivalent: String {
        switch keyCode {
        case 36: return "\r"
        case 49: return " "
        case 53: return "\u{1b}"
        default:
            let label = Self.keyLabel(for: keyCode)
            guard label.count == 1 else { return "" }
            return label.lowercased()
        }
    }

    public static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 31: return "O"
        case 32: return "U"
        case 34: return "I"
        case 35: return "P"
        case 36: return "↩"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 45: return "N"
        case 46: return "M"
        case 49: return "Space"
        case 53: return "⎋"
        default: return "Key(\(keyCode))"
        }
    }
}
