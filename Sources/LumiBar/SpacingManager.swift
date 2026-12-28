import Foundation
import LumiBarCore

/// Reads and writes macOS global menu bar item spacing (`NSStatusItemSpacing` & `NSStatusItemSelectionPadding`).
final class SpacingManager {
    func currentPreset() -> MenuBarSpacingPreset {
        let spacing = readGlobalInt(forKey: MenuBarSpacingPreset.spacingKey)
        let padding = readGlobalInt(forKey: MenuBarSpacingPreset.selectionPaddingKey)
        return MenuBarSpacingPreset.detect(spacing: spacing, padding: padding)
    }

    @discardableResult
    func apply(preset: MenuBarSpacingPreset) -> Bool {
        let spacingOK = writeGlobalInt(preset.spacingValue, forKey: MenuBarSpacingPreset.spacingKey)
        let paddingOK = writeGlobalInt(preset.selectionPaddingValue, forKey: MenuBarSpacingPreset.selectionPaddingKey)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return spacingOK && paddingOK
    }

    private func readGlobalInt(forKey key: String) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", MenuBarSpacingPreset.defaultsDomain, key]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Int(output)
        } catch {
            return nil
        }
    }

    private func writeGlobalInt(_ value: Int?, forKey key: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        if let value {
            process.arguments = ["write", MenuBarSpacingPreset.defaultsDomain, key, "-int", String(value)]
        } else {
            process.arguments = ["delete", MenuBarSpacingPreset.defaultsDomain, key]
        }
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            // `defaults delete` exits 1 if the key already didn't exist; treat that as clean default.
            return process.terminationStatus == 0 || value == nil
        } catch {
            return false
        }
    }
}
