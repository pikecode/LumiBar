import Foundation
import LumiBarCore

/// Reads and writes macOS global menu bar item spacing (`NSStatusItemSpacing` & `NSStatusItemSelectionPadding`)
/// directly via CoreFoundation Preferences without spawning subprocesses.
final class SpacingManager {
    func currentPreset() -> MenuBarSpacingPreset {
        let spacing = readGlobalInt(forKey: MenuBarSpacingPreset.spacingKey)
        let padding = readGlobalInt(forKey: MenuBarSpacingPreset.selectionPaddingKey)
        return MenuBarSpacingPreset.detect(spacing: spacing, padding: padding)
    }

    @discardableResult
    func apply(preset: MenuBarSpacingPreset) -> Bool {
        writeGlobalInt(preset.spacingValue, forKey: MenuBarSpacingPreset.spacingKey)
        writeGlobalInt(preset.selectionPaddingValue, forKey: MenuBarSpacingPreset.selectionPaddingKey)
        return CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
    }

    private func readGlobalInt(forKey key: String) -> Int? {
        let raw = CFPreferencesCopyValue(
            key as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        if let number = raw as? NSNumber {
            return number.intValue
        }
        if let str = raw as? String {
            return Int(str.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private func writeGlobalInt(_ value: Int?, forKey key: String) {
        let cfValue: CFPropertyList? = value.map { NSNumber(value: $0) }
        CFPreferencesSetValue(
            key as CFString,
            cfValue,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
    }
}
