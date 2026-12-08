import Foundation

@main struct CoachPriorityChecks {
    static func main() {
        let engine = CoachPriorityEngine()
        var input = CoachInput()
        input.hour = 18; input.waterGoal = 2500; input.waterML = 2000
        input.stepGoal = 8000; input.steps = 6000
        input.sleepGoal = 7; input.sleepHours = 7
        input.restingHeartRate = 60; input.restingHeartBaseline = 60; input.heartBaselineDays = 7
        input.mealCount = 2; input.analyzedMealCount = 2; input.intake = 1500
        input.calorieGoal = 2000; input.burned = 1900; input.deficitGoal = 500
        // A recovery warning must not hide the large recorded energy gap.
        var sparse = input
        sparse.bodyBattery = 20; sparse.intake = 800; sparse.burned = 2500
        let combined = engine.evaluate(sparse)
        assert(combined.primary.domain == .recovery)
        assert(combined.dashboardMessages.count == 2)
        assert(combined.dashboardMessages[1].contains("Have you logged all meals"))
        sparse.analyzedMealCount = 0
        assert(engine.evaluate(sparse).dashboardMessages.last!.contains("Missing meal data"))
        sparse = input; sparse.bodyBattery = 20
        assert(engine.evaluate(sparse).dashboardMessages.count == 1)
        sparse = input; sparse.intake = 800; sparse.burned = 2500
        let energyFirst = engine.evaluate(sparse)
        assert(energyFirst.primary.domain == .energy)
        assert(energyFirst.dashboardMessages.count == 1)
        // Concurrent anomalies remain visible on every domain card without duplicates.
        var multiple = input
        multiple.bodyBattery = 15; multiple.restingHeartRate = 80
        multiple.sleepHours = 3; multiple.waterML = 100
        multiple.intake = 800; multiple.burned = 2500
        let report = engine.evaluate(multiple)
        for domain in CoachDomain.allCases {
            let messages = report.messages(for: domain)
            assert(messages.count == Set(messages).count)
            for notable in report.noteworthy { assert(messages.contains(notable.message)) }
        }
        assert(report.noteworthy.contains { $0.reason == "sleep.short" })
        assert(report.noteworthy.contains { $0.reason == "heart.above_personal_reference" })
        assert(report.noteworthy.contains { $0.reason == "recovery.low" })
        multiple.hour = 23
        assert(engine.evaluate(multiple).assessment(for: .sleep).reason == "sleep.short")
        let normal = engine.evaluate(input)
        assert(Set(normal.ranked.map(\.domain)).count == 8)
        input.waterML = 100
        assert(engine.evaluate(input).primary.domain == .liquids)
        input.bodyBattery = 17
        assert(engine.evaluate(input).primary.domain == .recovery)
        assert(engine.evaluate(input).assessment(for: .activity).reason == "activity.recovery_override")
        input.restingHeartRate = 75
        assert(engine.evaluate(input).primary.domain == .heart)
        input.heartBaselineDays = 2
        assert(engine.evaluate(input).assessment(for: .heart).reason == "heart.baseline_building")
        input.bodyBattery = nil; input.steps = nil
        assert(engine.evaluate(input).assessment(for: .activity).state == .dataGap)
        input.steps = 0
        assert(engine.evaluate(input).assessment(for: .activity).state == .attention)
        input.hour = 23
        assert(engine.evaluate(input).assessment(for: .activity).reason == "activity.night")
        input.hour = 8; input.steps = 1000
        assert(engine.evaluate(input).assessment(for: .activity).state == .onTrack)
        input.analyzedMealCount = 1
        assert(engine.evaluate(input).assessment(for: .nutrition).state == .dataGap)
        assert(engine.evaluate(input).assessment(for: .energy).reason == "energy.needs_intake")
        let first = engine.evaluate(input).ranked.map(\.reason)
        assert(first == engine.evaluate(input).ranked.map(\.reason))
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1793923200))
        func sample(_ days: Int, _ value: Double, _ source: String = "watch") -> CoachReferenceSample {
            CoachReferenceSample(date: calendar.date(byAdding: .day, value: days, to: today)!, value: value, source: source)
        }
        let samples = [sample(-1, 60), sample(-2, 60), sample(-3, 60), sample(0, 150), sample(-4, 100, "phone"), sample(-8, 100)]
        let reference = CoachReferenceHistory.mean(samples: samples, before: today, source: "watch", calendar: calendar)
        assert(reference.days == 3 && reference.value == 60)
        let duplicate = CoachReferenceHistory.mean(samples: [sample(-1, 60), sample(-1, 60), sample(-2, 60)], before: today, source: "watch", calendar: calendar)
        assert(duplicate.days == 2 && duplicate.value == nil)
        print("Coach priority checks passed: all domains, ranking, recovery overrides, pacing, missing data, determinism, source/day isolation.")
    }
}
