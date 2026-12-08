import Foundation

struct AIMealPortion {
    enum Unit: String, CaseIterable, Identifiable {
        case grams, pieces, servings, bowls
        var id: String { rawValue }
        var title: String {
            switch self {
            case .grams: "Grams"
            case .pieces: "Pieces"
            case .servings: "Servings"
            case .bowls: "Bowls"
            }
        }
        var promptName: String { self == .grams ? "g" : rawValue }
    }
    struct Parsed { let food: String; let quantity: String; let unit: Unit }
    static func number(_ text: String) -> Double? {
        guard let n = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
              n.isFinite, n > 0, n <= 10000 else { return nil }
        return n
    }
    static func parse(_ text: String) -> Parsed? {
        let units = "(grams?|gram|gr|g|pieces?|pcs|adet|servings?|portions?|porsiyon|bowls?|kase)"
        let amount = "([0-9]+(?:[.,][0-9]+)?)"
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only a single explicit leading or trailing portion is extracted.
        for (pattern, leading) in [("^" + amount + "\\s*" + units + "\\s+(.+)$", true),
                                   ("^(.+?)\\s+" + amount + "\\s*" + units + "$", false)] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)) else { continue }
            func capture(_ i: Int) -> String { String(input[Range(match.range(at: i), in: input)!]) }
            let food = capture(leading ? 3 : 1).trimmingCharacters(in: .whitespacesAndNewlines)
            let quantity = capture(leading ? 1 : 2)
            let raw = capture(leading ? 2 : 3).lowercased()
            // Multiple foods with separate amounts should not be silently collapsed.
            guard number(quantity) != nil, !food.isEmpty,
                  food.range(of: "[0-9]", options: .regularExpression) == nil else { return nil }
            let unit: Unit = ["g", "gr", "gram", "grams"].contains(raw) ? .grams
                : (["adet", "piece", "pieces", "pcs"].contains(raw) ? .pieces
                   : (["kase", "bowl", "bowls"].contains(raw) ? .bowls : .servings))
            return Parsed(food: food, quantity: quantity, unit: unit)
        }
        return nil
    }
    static func prompt(food: String, quantity: String, unit: Unit) -> String? {
        let name = food.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let amount = number(quantity) else { return nil }
        let formatted = String(format: "%g", locale: Locale(identifier: "en_US_POSIX"), amount)
        let base = "\(formatted) \(unit.promptName) of \(name)."
        return unit == .grams ? base : base + " Estimate the total edible weight for this count/household measure; label the weight as approximate."
    }
}
