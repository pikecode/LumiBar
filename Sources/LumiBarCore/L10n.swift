import Foundation

/// Supported UI languages for LumiBar.
public enum AppLanguage: String, Codable, CaseIterable, Sendable, Equatable {
    case system
    case zhHans = "zh-Hans"
    case en

    public var displayName: String {
        switch self {
        case .system: return "Follow System / 跟随系统"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Bilingual localization helper with zero AppKit dependency.
public enum L10n {
    /// Resolves `.system` against preferred OS languages.
    public static func resolve(
        _ language: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        switch language {
        case .zhHans, .en:
            return language
        case .system:
            let first = preferredLanguages.first?.lowercased() ?? "en"
            return first.hasPrefix("zh") ? .zhHans : .en
        }
    }

    /// Returns localized text for the active language.
    public static func text(
        zh: String,
        en: String,
        language: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        switch resolve(language, preferredLanguages: preferredLanguages) {
        case .zhHans: return zh
        case .en, .system: return en
        }
    }
}
