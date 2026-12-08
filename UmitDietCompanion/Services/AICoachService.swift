import Foundation

struct AICoachService {
    static func report(snapshot: DailyHealthSnapshot) -> CoachReport {
        CoachPriorityEngine().evaluate(CoachInputBuilder.build(snapshot: snapshot))
    }

    static func generateMessage(snapshot: DailyHealthSnapshot) -> CoachMessage {
        let report = report(snapshot: snapshot)
        let assessment = report.primary
        let category: RecommendationCategory
        switch assessment.domain {
        case .heart, .recovery, .sleep: category = .recovery
        case .liquids: category = .hydration
        case .nutrition, .energy: category = .nutrition
        case .activity: category = .movement
        case .weight: category = .lifestyle
        }
        return CoachMessage(title: assessment.title, message: report.dashboardMessages.map { L10n.text($0) }.joined(separator: "\n\n"),
            priority: assessment.state == .attention ? .high : .low, category: category)
    }
}
