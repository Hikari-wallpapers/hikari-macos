import Foundation

enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case ru
    case en

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Системный / System"
        case .ru: return "Русский"
        case .en: return "English"
        }
    }

    var resolvedCode: String {
        switch self {
        case .ru: return "ru"
        case .en: return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "ru"
            return preferred.hasPrefix("en") ? "en" : "ru"
        }
    }
}

/// Lightweight localization helper supporting live in-app RU/EN switching without restart.
@MainActor
enum L10n {
    static var currentLanguage: AppLanguage = .system

    static func t(_ ru: String, _ en: String) -> String {
        currentLanguage.resolvedCode == "en" ? en : ru
    }

    static var isEnglish: Bool {
        currentLanguage.resolvedCode == "en"
    }
}
