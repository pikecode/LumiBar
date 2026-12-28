import Foundation
import ServiceManagement

/// Dual-track Launch at Login manager: SMAppService primary with LaunchAgent plist fallback.
final class LaunchAtLoginManager {
    private let launchAgentLabel = "com.pikecode.LumiBar"

    var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
                removeLaunchAgentFallback()
            }
            return true
        } catch {
            return setLaunchAgentFallback(enabled: enabled)
        }
    }

    private var launchAgentURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(launchAgentLabel).plist")
    }

    private func setLaunchAgentFallback(enabled: Bool) -> Bool {
        if !enabled {
            removeLaunchAgentFallback()
            return true
        }

        guard let executablePath = Bundle.main.executablePath else { return false }
        let directory = launchAgentURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        guard let data else { return false }
        do {
            try data.write(to: launchAgentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func removeLaunchAgentFallback() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }
}
