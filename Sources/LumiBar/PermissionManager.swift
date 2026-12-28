import AppKit
import ApplicationServices
import CoreGraphics
import LumiBarCore

/// Non-intrusive macOS TCC permission checker and guided prompt helper.
final class PermissionManager {
    func currentSnapshot() -> PermissionSnapshot {
        PermissionSnapshot(
            accessibilityGranted: isAccessibilityGranted(),
            screenRecordingGranted: isScreenRecordingGranted()
        )
    }

    func isAccessibilityGranted() -> Bool {
        AXIsProcessTrusted()
    }

    func isScreenRecordingGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Prompts macOS Accessibility dialog only when explicitly triggered by the user.
    @discardableResult
    func requestAccessibilityPrompt() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Prompts macOS Screen Recording dialog only when explicitly triggered by the user.
    @discardableResult
    func requestScreenRecordingPrompt() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
