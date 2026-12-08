import Foundation

@main struct CoachLocalizationChecks {
    static func main() {
        let bundle = Bundle(path: CommandLine.arguments[1])!
        let engine = CoachPriorityEngine()
        var count = 0
        for hour in [0.0, 8, 12, 18, 23] {
            for battery in [nil, 17, 20, 70] as [Int?] {
                for state in 0..<8 {
                    var input = CoachInput()
                    input.hour = hour; input.bodyBattery = battery
                    input.waterGoal = state == 0 ? 0 : 2500; input.waterML = state * 350
                    input.stepGoal = state == 0 ? 0 : 8000; input.steps = state == 1 ? nil : state * 1000
                    input.sleepGoal = 8; input.sleepHours = state == 0 ? nil : Double(state + 1)
                    input.restingHeartRate = state == 0 ? nil : Double(60 + state * 3)
                    input.restingHeartBaseline = state == 1 ? nil : 60; input.heartBaselineDays = 7
                    input.mealCount = state == 0 ? 0 : 3; input.analyzedMealCount = state == 1 ? 1 : 3
                    input.intake = state * 600; input.calorieGoal = 2000; input.burned = state == 0 ? nil : 2500
                    input.deficitGoal = 500; input.hasUnknownFiber = state == 2
                    input.weight = state == 0 ? nil : 80
                    for assessment in engine.evaluate(input).ranked {
                        for source in [assessment.title, assessment.message] {
                            let translated = L10n.text(source, languageCode: "tr", resourceBundle: bundle)
                            precondition(translated != source, "Missing Turkish: \(source)")
                            precondition(L10n.text(source, languageCode: "en", resourceBundle: bundle) == source)
                            count += 1
                        }
                    }
                }
            }
        }
        print("PASS: \(count) coach title/message checks in Turkish and English")
    }
}
