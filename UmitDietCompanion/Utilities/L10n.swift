import Foundation

/// Presentation only: stored enum values, API payload numbers and database keys stay stable.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, tr
    static let defaultsKey = "app.language"
    var id: String { rawValue }
    var title: String { switch self { case .system: "System default"; case .en: "English"; case .tr: "Türkçe" } }
    var code: String {
        if self != .system { return rawValue }
        return Locale.preferredLanguages.first?.hasPrefix("tr") == true ? "tr" : "en"
    }
}

enum L10n {
    static var language: AppLanguage { AppLanguage(rawValue: UserDefaults.standard.string(forKey: AppLanguage.defaultsKey) ?? "system") ?? .system }
    static var code: String { language.code }
    static var locale: Locale { Locale(identifier: code == "tr" ? "tr_TR" : "en_US") }
    private struct RuntimeEntry: Decodable { let source: String; let translation: String }
    private static let runtime: [(NSRegularExpression, String)] = runtimeEntries(in: .main)
    private static func runtimeEntries(in resourceBundle: Bundle) -> [(NSRegularExpression, String)] {
        guard let url = resourceBundle.url(forResource: "RuntimeTurkish", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([RuntimeEntry].self, from: data) else { return [] }
        return entries.compactMap { entry in
            let pieces = entry.source.components(separatedBy: "{*}")
            let pattern = "^" + pieces.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "(.+?)") + "$"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
            return (regex, entry.translation)
        }
    }
    static func text(_ source: String, languageCode: String = code, resourceBundle: Bundle = .main) -> String {
        let bundle = resourceBundle.path(forResource: languageCode, ofType: "lproj").flatMap(Bundle.init(path:)) ?? resourceBundle
        let translated = bundle.localizedString(forKey: source, value: source, table: "Localizable")
        if translated != source || languageCode != "tr" { return translated }
        for (regex, target) in (resourceBundle == .main ? runtime : runtimeEntries(in: resourceBundle)) {
            guard let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) else { continue }
            var result = target
            if match.numberOfRanges > 1 {
                for i in 1..<match.numberOfRanges {
                    guard let range = Range(match.range(at: i), in: source) else { continue }
                    result = result.replacingOccurrences(of: "{\(i)}", with: String(source[range]))
                }
            }
            return result
        }
        return source
    }
}
