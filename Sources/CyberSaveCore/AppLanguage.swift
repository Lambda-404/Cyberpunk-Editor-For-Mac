import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case english = "en"
    case bilingual = "bilingual"

    public var id: String { rawValue }

    public var pickerTitle: String {
        switch self {
        case .system: return "跟随系统"
        case .zhHans: return "简体中文"
        case .english: return "English"
        case .bilingual: return "中英双语"
        }
    }

    public var effectiveLanguage: AppLanguage {
        guard self == .system else { return self }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
        if preferred.hasPrefix("zh") {
            return .zhHans
        }
        return .english
    }
}
