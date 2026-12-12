import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case en
    case ru
    case ko

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .en: return "English"
        case .ru: return "Русский"
        case .ko: return "한국어"
        }
    }

    var shortLabel: String {
        switch self {
        case .en: return "EN"
        case .ru: return "RU"
        case .ko: return "한국어"
        }
    }

    /// Language name sent to Supabase Edge Functions so AI replies match the UI language.
    var promptName: String {
        switch self {
        case .en: return "English"
        case .ru: return "Russian"
        case .ko: return "Korean"
        }
    }

    /// App language combined with the device region, for dates shown inside localized UI.
    var locale: Locale {
        let region = Locale.current.region?.identifier
        return Locale(identifier: region.map { "\(rawValue)_\($0)" } ?? rawValue)
    }

    static var systemDefault: AppLanguage {
        let code = (Locale.preferredLanguages.first ?? "en").lowercased()
        if code.hasPrefix("ru") { return .ru }
        if code.hasPrefix("ko") { return .ko }
        return .en
    }
}

@Observable
@MainActor
final class L10n {
    static let shared = L10n()
    private static let storageKey = "mm_app_language"

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
        }
    }

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
           let lang = AppLanguage(rawValue: saved) {
            self.language = lang
        } else {
            self.language = AppLanguage.systemDefault
        }
    }

    static func t(_ en: String, ru: String, ko: String) -> String {
        switch shared.language {
        case .en: return en
        case .ru: return ru
        case .ko: return ko
        }
    }

    static func currentPromptLanguage() -> String {
        shared.language.promptName
    }
}
