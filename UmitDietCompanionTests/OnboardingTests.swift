import Foundation
import SQLite3
import Testing
@testable import UmitDietCompanion

@Suite(.serialized)
struct OnboardingTests {
    private var now: Date { Date(timeIntervalSince1970: 1796630400) }

    private func completedDraft() -> OnboardingDraft {
        OnboardingDraft(name: "  Test User  ",
                        birthDate: Calendar.current.date(byAdding: .year, value: -30, to: now),
                        gender: .female, height: "168", currentWeight: "85,5",
                        targetWeight: "75", activityLevel: .light,
                        eatingStyle: .intermittentFasting, monthlyLoss: "2")
    }

    @Test func incompleteSetupCannotCreateAProfile() {
        #expect(throws: OnboardingDraft.ValidationError.self) {
            try OnboardingDraft().makeProfile(now: now)
        }
    }

    @Test func enteredDetailsAndGoalsReachTheProfile() throws {
        let profile = try completedDraft().makeProfile(now: now)
        #expect(profile.name == "Test User")
        #expect(profile.startWeight == 85.5)
        #expect(profile.targetWeight == 75)
        #expect(profile.height == 168)
        #expect(profile.gender == .female)
        #expect(profile.eatingStyle == .intermittentFasting)
        #expect(profile.monthlyWeightLossGoal == 2)
        #expect(profile.dailyEnergyDeficitGoal == 513)
        #expect(profile.calorieGoal == 0)
    }

    @Test func missingPersonalSelectionsRemainRequired() {
        var draft = completedDraft()
        draft.birthDate = nil
        #expect(throws: OnboardingDraft.ValidationError.self) { try draft.makeProfile(now: now) }
        draft = completedDraft()
        draft.gender = nil
        #expect(throws: OnboardingDraft.ValidationError.self) { try draft.makeProfile(now: now) }
    }

    @Test func invalidAgeAndNonfiniteMeasurementsAreRejected() {
        var draft = completedDraft()
        draft.birthDate = Calendar.current.date(byAdding: .year, value: -17, to: now)
        #expect(throws: OnboardingDraft.ValidationError.self) { try draft.makeProfile(now: now) }
        draft = completedDraft()
        draft.currentWeight = "nan"
        #expect(throws: OnboardingDraft.ValidationError.self) { try draft.makeProfile(now: now) }
    }

    @Test func maintenanceGoalCannotCreateALossTarget() throws {
        var draft = completedDraft()
        draft.targetWeight = "85,5"
        #expect(throws: OnboardingDraft.ValidationError.self) { try draft.makeProfile(now: now) }
        draft.monthlyLoss = ""
        #expect(try draft.makeProfile(now: now).dailyEnergyDeficitGoal == 0)
    }

    @Test @MainActor
    func initialProfileSaveIsIdempotentAndPreservesExistingRecords() throws {
        let original = PersistenceService.loadCurrentProfileHistory()
        let first = try PersistenceService.createInitialProfile(completedDraft().makeProfile(now: now))
        defer {
            if original == nil {
                _ = DatabaseManager.shared.withDatabase { db in
                    sqlite3_exec(db, "DELETE FROM user_profile_history WHERE id = '\(first.id.uuidString)'", nil, nil, nil)
                }
            }
        }
        var replacement = completedDraft()
        replacement.name = "Should Not Replace"
        let second = try PersistenceService.createInitialProfile(replacement.makeProfile(now: now))
        #expect(second.id == first.id)
        #expect(second.profile.name == first.profile.name)
        #expect(PersistenceService.loadCurrentProfileHistory()?.id == first.id)
        if let original { #expect(first.id == original.id) }
    }
}
