import Foundation

/// Persisted user preferences for LumiBar.
public struct BarSettings: Codable, Equatable, Sendable {
    public var language: AppLanguage
    public var displayMode: BarDisplayMode
    public var floatingBarStyle: FloatingBarStyle
    public var autoCollapseDelay: AutoCollapseDelay
    public var expandOnHover: Bool
    public var monitorHiddenAppBadges: Bool
    public var alwaysHiddenEnabled: Bool
    public var showAlwaysHiddenWithOptionKey: Bool
    public var launchAtLogin: Bool
    public var toggleShortcut: ShortcutModel
    public var searchShortcut: ShortcutModel
    public var alwaysHiddenShortcut: ShortcutModel
    public var spacingPreset: MenuBarSpacingPreset
    public var sectionOverrides: [String: BarSection]

    public init(
        language: AppLanguage = .system,
        displayMode: BarDisplayMode = .auto,
        floatingBarStyle: FloatingBarStyle = .dynamicIsland,
        autoCollapseDelay: AutoCollapseDelay = .seconds5,
        expandOnHover: Bool = false,
        monitorHiddenAppBadges: Bool = false,
        alwaysHiddenEnabled: Bool = false,
        showAlwaysHiddenWithOptionKey: Bool = true,
        launchAtLogin: Bool = false,
        toggleShortcut: ShortcutModel = .defaultToggle,
        searchShortcut: ShortcutModel = .defaultSearch,
        alwaysHiddenShortcut: ShortcutModel = .defaultAlwaysHidden,
        spacingPreset: MenuBarSpacingPreset = .systemDefault,
        sectionOverrides: [String: BarSection] = [:]
    ) {
        self.language = language
        self.displayMode = displayMode
        self.floatingBarStyle = floatingBarStyle
        self.autoCollapseDelay = autoCollapseDelay
        self.expandOnHover = expandOnHover
        self.monitorHiddenAppBadges = monitorHiddenAppBadges
        self.alwaysHiddenEnabled = alwaysHiddenEnabled
        self.showAlwaysHiddenWithOptionKey = showAlwaysHiddenWithOptionKey
        self.launchAtLogin = launchAtLogin
        self.toggleShortcut = toggleShortcut
        self.searchShortcut = searchShortcut
        self.alwaysHiddenShortcut = alwaysHiddenShortcut
        self.spacingPreset = spacingPreset
        self.sectionOverrides = sectionOverrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        displayMode = try container.decodeIfPresent(BarDisplayMode.self, forKey: .displayMode) ?? .auto
        floatingBarStyle = try container.decodeIfPresent(FloatingBarStyle.self, forKey: .floatingBarStyle) ?? .dynamicIsland
        autoCollapseDelay = try container.decodeIfPresent(AutoCollapseDelay.self, forKey: .autoCollapseDelay) ?? .seconds5
        expandOnHover = try container.decodeIfPresent(Bool.self, forKey: .expandOnHover) ?? false
        monitorHiddenAppBadges = try container.decodeIfPresent(Bool.self, forKey: .monitorHiddenAppBadges) ?? false
        alwaysHiddenEnabled = try container.decodeIfPresent(Bool.self, forKey: .alwaysHiddenEnabled) ?? false
        showAlwaysHiddenWithOptionKey = try container.decodeIfPresent(Bool.self, forKey: .showAlwaysHiddenWithOptionKey) ?? true
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        toggleShortcut = try container.decodeIfPresent(ShortcutModel.self, forKey: .toggleShortcut) ?? .defaultToggle
        searchShortcut = try container.decodeIfPresent(ShortcutModel.self, forKey: .searchShortcut) ?? .defaultSearch
        alwaysHiddenShortcut = try container.decodeIfPresent(ShortcutModel.self, forKey: .alwaysHiddenShortcut) ?? .defaultAlwaysHidden
        spacingPreset = try container.decodeIfPresent(MenuBarSpacingPreset.self, forKey: .spacingPreset) ?? .systemDefault
        sectionOverrides = try container.decodeIfPresent([String: BarSection].self, forKey: .sectionOverrides) ?? [:]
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
