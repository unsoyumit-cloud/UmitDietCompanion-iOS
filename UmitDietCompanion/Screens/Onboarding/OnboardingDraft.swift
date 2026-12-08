import Foundation

enum OnboardingState {
    /// Written before the first profile insert so interrupted setup resumes at connections.
    static let pendingConnectionsKey = "onboarding.pendingConnections"
}

struct OnboardingDraft {
    var name = ""
    var birthDate: Date?
    var gender: Gender?
    var height = ""
    var currentWeight = ""
    var targetWeight = ""
    var activityLevel: ActivityLevel?
    var eatingStyle: EatingStyle?
    var waterGoal = "2000"
    var stepGoal = "8000"
    var sleepGoal = "8"
    var calorieGoal = ""
    var monthlyLoss = ""

    func makeProfile(now: Date = Date(), calendar: Calendar = .current) throws -> UserProfile {
        let identity = try personalDetails(now: now, calendar: calendar)
        guard let water = Int(waterGoal), (100...10000).contains(water),
              let steps = Int(stepGoal), (100...100000).contains(steps),
              let sleep = number(sleepGoal), (1...24).contains(sleep) else {
            throw ValidationError("Enter water from 100 to 10,000 ml, steps from 100 to 100,000, and sleep from 1 to 24 hours.")
        }
        let calories = calorieGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard calories.isEmpty || Int(calories).map({ (1...10000).contains($0) }) == true else {
            throw ValidationError("Enter a valid calorie goal, or leave it empty.")
        }
        let lossText = monthlyLoss.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let loss = lossText.isEmpty ? 0 : number(lossText), (0...4).contains(loss) else {
            throw ValidationError("Enter a monthly loss target from 0 to 4 kg, or leave it empty.")
        }
        guard loss == 0 || identity.targetWeight < identity.startWeight else {
            throw ValidationError("A monthly loss target applies when your target weight is lower than your current weight.")
        }
        var profile = identity
        profile.waterGoal = water
        profile.stepGoal = steps
        profile.sleepGoal = sleep
        profile.calorieGoal = Int(calories) ?? 0
        profile.monthlyWeightLossGoal = loss
        return profile
    }

    func personalDetails(now: Date = Date(), calendar: Calendar = .current) throws -> UserProfile {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, trimmedName.count <= 100 else {
            throw ValidationError("Enter the name you’d like Zindivo to use.")
        }
        guard let birthDate, birthDate <= now,
              let age = calendar.dateComponents([.year], from: birthDate, to: now).year,
              (18...120).contains(age) else {
            throw ValidationError("Select your date of birth. Zindivo setup is for adults aged 18 and over.")
        }
        guard let gender, let activityLevel, let eatingStyle else {
            throw ValidationError("Choose gender, activity level and eating style.")
        }
        guard let height = number(height), (50...300).contains(height),
              let weight = number(currentWeight), (10...700).contains(weight),
              let target = number(targetWeight), (10...700).contains(target) else {
            throw ValidationError("Enter height from 50 to 300 cm and current and target weights from 10 to 700 kg.")
        }
        return UserProfile(name: trimmedName, birthDate: birthDate, gender: gender,
                           height: height, startWeight: weight, targetWeight: target,
                           activityLevel: activityLevel, eatingStyle: eatingStyle,
                           calorieGoal: 0, waterGoal: 0, stepGoal: 0, sleepGoal: 0)
    }

    private func number(_ text: String) -> Double? {
        guard let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        return value
    }

    struct ValidationError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
