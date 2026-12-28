import Foundation

/// Persisted user preferences for LumiBar.
public struct BarSettings: Codable, Equatable, Sendable {
    public var language: AppLanguage
    public var displayMode: BarDisplayMode
    public var autoCollapseDelay: AutoCollapseDelay
    public var expandOnHover: Bool
    public var showAlwaysHiddenWithOptionKey: Bool
    public var launchAtLogin: Bool
    public var toggleShortcut: ShortcutModel
    public var searchShortcut: ShortcutModel
    public var alwaysHiddenShortcut: ShortcutModel
    public var spacingPreset: MenuBarSpacingPreset

    public init(
        language: AppLanguage = .system,
        displayMode: BarDisplayMode = .auto,
        autoCollapseDelay: AutoCollapseDelay = .seconds5,
        expandOnHover: Bool = false,
        showAlwaysHiddenWithOptionKey: Bool = true,
        launchAtLogin: Bool = false,
        toggleShortcut: ShortcutModel = .defaultToggle,
        searchShortcut: ShortcutModel = .defaultSearch,
        alwaysHiddenShortcut: ShortcutModel = .defaultAlwaysHidden,
        spacingPreset: MenuBarSpacingPreset = .systemDefault
    ) {
        self.language = language
        self.displayMode = displayMode
        self.autoCollapseDelay = autoCollapseDelay
        self.expandOnHover = expandOnHover
        self.showAlwaysHiddenWithOptionKey = showAlwaysHiddenWithOptionKey
        self.launchAtLogin = launchAtLogin
        self.toggleShortcut = toggleShortcut
        self.searchShortcut = searchShortcut
        self.alwaysHiddenShortcut = alwaysHiddenShortcut
        self.spacingPreset = spacingPreset
    }
}

/// UserDefaults-backed settings store with isolated suite support for tests.
public final class BarSettingsStore {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "com.pikecode.LumiBar.settings.v1"
    ) {
        self.defaults = userDefaults
        self.storageKey = storageKey
    }

    public func load() -> BarSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(BarSettings.self, from: data) else {
            return BarSettings()
        }
        return decoded
    }

    public func save(_ settings: BarSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: storageKey)
    }

    public func reset() {
        defaults.removeObject(forKey: storageKey)
    }
}
