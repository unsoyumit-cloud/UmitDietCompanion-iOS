import Foundation

// All priorities are app coaching heuristics, not clinical thresholds.
enum CoachDomain: String, CaseIterable, Identifiable {
    case heart, recovery, sleep, liquids, nutrition, energy, activity, weight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .heart: "Heart Rate"
        case .recovery: "Recovery"
        case .sleep: "Sleep"
        case .liquids: "Liquids"
        case .nutrition: "Nutrition"
        case .energy: "Energy Balance"
        case .activity: "Activities"
        case .weight: "Weight"
        }
    }
    // Tie order only: a normal heart reading never beats a real hydration gap.
    var tiePriority: Int { (CoachDomain.allCases.count - CoachDomain.allCases.firstIndex(of: self)!) * 10 }
}

enum CoachAssessmentState: String { case attention, dataGap, onTrack, information }
struct CoachAssessment: Identifiable {
    var id: String { domain.rawValue }
    let domain: CoachDomain
    let state: CoachAssessmentState
    let score: Int
    let title: String
    let message: String
    let reason: String
}
struct CoachReport {
    let ranked: [CoachAssessment]
    var primary: CoachAssessment { ranked[0] }
    /// Shared context for dashboard and domain cards. Time-of-day nudges are
    /// not measured anomalies; missing intake remains explicitly a data gap.
    var noteworthy: [CoachAssessment] {
        ranked.filter {
            ($0.state == .attention && $0.reason != "sleep.night") ||
            ($0.domain == .energy && $0.state == .dataGap &&
             ["energy.needs_intake", "energy.provisional_recorded_balance"].contains($0.reason))
        }
    }
    func messages(for domain: CoachDomain) -> [String] {
        let selected = assessment(for: domain)
        var seen: Set<String> = []
        return ([selected] + noteworthy).compactMap {
            seen.insert($0.message).inserted ? $0.message : nil
        }
    }
    var dashboardMessages: [String] { messages(for: primary.domain) }
    func assessment(for domain: CoachDomain) -> CoachAssessment { ranked.first { $0.domain == domain }! }
}

struct CoachInput {
    var hour: Double = 12
    var waterML = 0
    var waterGoal = 0
    var steps: Int? = nil // nil: missing/stale; zero: a measured zero
    var stepGoal = 0
    var sleepHours: Double? = nil
    var sleepGoal: Double = 0
    var restingHeartRate: Double? = nil
    var restingHeartBaseline: Double? = nil
    var heartBaselineDays = 0
    var bodyBattery: Int? = nil
    var mealCount = 0
    var analyzedMealCount = 0
    var intake = 0
    var calorieGoal = 0
    var burned: Int? = nil
    var deficitGoal = 0
    var hasUnknownFiber = false
    var beverageCalories: Double = 0
    var weight: Double? = nil
    var targetWeight: Double = 0
}

/// Pure, deterministic and side-effect free. All eight domains are assessed before sorting.
struct CoachPriorityEngine {
    func evaluate(_ input: CoachInput) -> CoachReport {
        let hour = input.hour.isFinite ? min(23.99, max(0, input.hour)) : 12
        let night = hour < 7 || hour >= 23
        let pace = max(0.12, min(1, (hour - 7) / 15))
        func positive(_ value: Double?) -> Double? {
            guard let value, value.isFinite, value > 0 else { return nil }; return value
        }
        let sleep = positive(input.sleepHours)
        let heart = positive(input.restingHeartRate)
        let baseline = input.heartBaselineDays >= 3 ? positive(input.restingHeartBaseline) : nil
        let elevatedHeart = heart != nil && baseline != nil && heart! / baseline! > 1.15
        let battery = input.bodyBattery.flatMap { (0...100).contains($0) ? $0 : nil }
        let poorSleep = sleep != nil && input.sleepGoal.isFinite && input.sleepGoal > 0 && sleep! / input.sleepGoal < 0.6
        let recoveryFirst = elevatedHeart || battery.map { $0 <= 20 } == true || poorSleep
        var assessments: [CoachAssessment] = []
        func add(_ domain: CoachDomain, _ state: CoachAssessmentState, _ band: Int, _ need: Int,
                 _ title: String, _ message: String, _ reason: String) {
            assessments.append(CoachAssessment(domain: domain, state: state,
                score: band * 1000 + min(100, max(0, need)) * 5 + domain.tiePriority,
                title: title, message: message, reason: reason))
        }
        // Personal same-source trend only; never label an arbitrary absolute bpm as healthy/unhealthy.
        if elevatedHeart {
            add(.heart, .attention, 5, 80, "Check your heart-rate trend",
                "Your resting heart rate is above your recent personal reference. Recheck after a quiet rest before pushing activity.", "heart.above_personal_reference")
        } else if heart == nil {
            add(.heart, .dataGap, 1, 10, "Heart data unavailable", "Sync your watch to review today's resting heart rate. Missing readings are not treated as normal readings.", "heart.missing")
        } else if baseline == nil {
            add(.heart, .information, 0, 10, "Building your heart-rate reference", "Today's resting reading is available. More prior days from the same source are needed before comparing your personal trend.", "heart.baseline_building")
        } else {
            add(.heart, .information, 0, 5, "Heart-rate check-in", "Today's resting reading is available for comparison with your recent reference. A single reading does not establish your health status.", "heart.available")
        }
        if let battery {
            if battery <= 20 {
                add(.recovery, .attention, 4, 90, "Recovery comes first", "Your recorded Body Battery is low (\(battery)/100). Consider a lighter day if you feel tired; this estimate alone does not determine whether you should exercise.", "recovery.low")
            } else {
                add(.recovery, .information, 0, 5, "Recovery check-in", "Your latest recorded Body Battery is \(battery)/100. Consider it alongside sleep and how you feel, rather than as a requirement to exercise.", "recovery.available")
            }
        } else {
            add(.recovery, .information, 0, 0, "Recovery data unavailable", "No current Body Battery reading is available. Use sleep and how you feel to guide today's effort.", "recovery.unavailable")
        }
        if night && !poorSleep {
            add(.sleep, .attention, 3, 30, "Protect your sleep", "It's late. Wind down rather than trying to catch up on step or calorie targets tonight.", "sleep.night")
        } else if let sleep, input.sleepGoal.isFinite, input.sleepGoal > 0 {
            if sleep < input.sleepGoal * 0.8 {
                add(.sleep, .attention, poorSleep ? 4 : 3, poorSleep ? 65 : 40, "Make room for recovery",
                    String(format: "Last night's recorded sleep was %.1f h against your %.1f h goal. Keep today's effort manageable and protect time for sleep tonight.", sleep, input.sleepGoal), "sleep.short")
            } else {
                add(.sleep, .onTrack, 0, 20, "Sleep duration check-in", "Your recorded sleep duration is near your chosen goal. Duration alone does not describe every aspect of sleep quality.", "sleep.duration_on_track")
            }
        } else {
            add(.sleep, .dataGap, 1, 15, "Check your sleep records", "Sync last night's sleep and set a sleep goal before comparing sleep duration.", "sleep.missing_or_no_goal")
        }
        if input.waterGoal <= 0 {
            add(.liquids, .dataGap, 1, 5, "Set your water goal", "Choose your usual daily water goal in Settings to get a useful progress check.", "liquids.no_goal")
        } else if input.waterML <= 0 {
            add(.liquids, .dataGap, night ? 0 : 2, 45, "Record your water", "No water has been logged today. Record what you've had before interpreting the water ring.", "liquids.unlogged")
        } else {
            let progress = Double(input.waterML) / Double(input.waterGoal)
            if !night && progress < pace * 0.7 {
                add(.liquids, .attention, 3, Int((1 - progress / pace) * 100), "Water is behind today's pace", "You've logged \(input.waterML) ml against a \(input.waterGoal) ml daily goal. A small glass with your next meal is a practical next step; record any drinks you've missed.", "liquids.behind_pace")
            } else {
                add(.liquids, .onTrack, 0, 15, "Water check-in", "You've logged \(input.waterML) ml against your \(input.waterGoal) ml daily goal. Spread your usual drinking routine through the day.", "liquids.on_pace")
            }
        }
        if input.mealCount <= 0 {
            add(.nutrition, .dataGap, hour >= 11 && !night ? 2 : 1, 55, "Log your meals first", "No meals are recorded today. Add meals and portions before judging intake or the calorie deficit.", "nutrition.unlogged")
        } else if input.analyzedMealCount < input.mealCount {
            add(.nutrition, .dataGap, 2, 65, "Complete missing nutrition", "Some recorded meals have no nutrition values. Add their foods and portions before interpreting today's energy balance.", "nutrition.partial_analysis")
        } else if input.calorieGoal > 0 && input.intake > Int(Double(input.calorieGoal) * 1.1) {
            add(.nutrition, .attention, 3, 40, "Review recorded portions", "Recorded intake is above your chosen daily calorie plan. Review portions and extras; avoid skipping meals or using exercise to compensate.", "nutrition.above_plan")
        } else {
            add(.nutrition, .information, 0, 15, "Nutrition check-in", input.hasUnknownFiber
                ? "Your recorded meals have nutrition values, but some fiber data are unavailable. Unknown fiber is not treated as zero. Keep remaining meals up to date."
                : "Your recorded meals have nutrition values. Include the remaining meals and snacks; a small recorded intake alone is not evidence of a good diet.", "nutrition.recorded_not_complete_day")
        }
        if input.mealCount == 0 || input.analyzedMealCount < input.mealCount {
            add(.energy, .dataGap, 1, 50, "Energy balance is provisional", "Missing meal data can exaggerate a calorie deficit. Complete the food records before drawing a conclusion from this number.", "energy.needs_intake")
        } else if let burned = input.burned, burned > 0 {
            let deficit = burned - input.intake
            let text: String
            if input.beverageCalories.isFinite && input.beverageCalories > 0 {
                text = "The energy ring uses recorded meal intake. Drink calories are logged separately, so check those too before interpreting the balance."
            } else {
                text = "Recorded balance so far: \(abs(deficit)) kcal \(deficit >= 0 ? "deficit" : "surplus"). It changes as meals and expenditure accumulate; a larger deficit is not automatically better."
            }
            let largeGap = input.deficitGoal > 0 && deficit > Int(Double(input.deficitGoal) * 1.5) && hour >= 18
            add(.energy, largeGap ? .dataGap : .information, largeGap ? 2 : 0, largeGap ? 35 : 10,
                largeGap ? "Review the recorded energy gap" : "Recorded energy balance", text + (largeGap ? " Have you logged all meals, snacks and portions today? Missing entries may explain this large recorded gap; it does not establish that you ate too little." : ""), "energy.provisional_recorded_balance")
        } else {
            add(.energy, .dataGap, 1, 15, "Energy expenditure unavailable", "Sync active and resting energy before comparing intake with expenditure.", "energy.missing_expenditure")
        }
        if recoveryFirst {
            add(.activity, .information, 1, 20, "Keep activity gentle", "Recovery takes priority over closing the step ring today. Consider only gentle movement if you feel ready.", "activity.recovery_override")
        } else if night {
            add(.activity, .information, 0, 0, "Leave step chasing for tomorrow", "There is no need to catch up on a daily step goal late at night.", "activity.night")
        } else if input.stepGoal <= 0 {
            add(.activity, .dataGap, 1, 5, "Set an activity goal", "Set your chosen step goal before comparing activity progress.", "activity.no_goal")
        } else if let steps = input.steps, steps >= 0 {
            let progress = Double(steps) / Double(input.stepGoal)
            if progress < pace * 0.65 {
                add(.activity, .attention, 3, Int((1 - progress / pace) * 85), "A movement break may help", "Your recorded steps are behind the pace of your chosen goal. If you feel well, a short comfortable walk is a practical next step.", "activity.behind_pace")
            } else {
                add(.activity, .onTrack, 0, 20, "Activity check-in", "Your recorded steps are on pace for the time of day. No need to complete the whole daily goal this morning.", "activity.on_pace")
            }
        } else {
            add(.activity, .dataGap, 1, 20, "Sync activity first", "A current step reading is unavailable. Sync your watch before treating a missing reading as inactivity.", "activity.missing")
        }
        if let weight = positive(input.weight) {
            add(.weight, .information, 0, 0, "Weight check-in", String(format: "Latest recorded weight: %.1f kg. Use a consistent routine and the longer-term trend; distance from a goal does not mean today's weight increased.", weight), "weight.reference_only")
        } else {
            add(.weight, .dataGap, 0, 0, "Weight data unavailable", "Add a weight measurement when convenient to build a trend. Missing weight is not a negative health result.", "weight.missing")
        }
        return CoachReport(ranked: assessments.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.domain.rawValue < $1.domain.rawValue
        })
    }
}

struct CoachReferenceSample {
    let date: Date
    let value: Double
    let source: String
}
enum CoachReferenceHistory {
    static func mean(samples: [CoachReferenceSample], before date: Date, source: String, calendar: Calendar = .current) -> (value: Double?, days: Int) {
        let today = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: -7, to: today)!
        let valid = samples.filter { $0.source == source && $0.value.isFinite && $0.value > 0 && $0.date >= start && $0.date < today }
        let byDay = Dictionary(grouping: valid) { calendar.startOfDay(for: $0.date) }
        let values = byDay.values.compactMap { $0.max(by: { $0.date < $1.date })?.value }
        return (values.count >= 3 ? values.reduce(0, +) / Double(values.count) : nil, values.count)
    }
}
