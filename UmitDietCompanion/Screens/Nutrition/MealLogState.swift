import Foundation
import Observation

/// Invalidates local derived views after a successful meal mutation, without a network refresh.
@Observable
final class MealLogState {
    static let shared = MealLogState()
    private(set) var revision = 0

    func didChange() { revision &+= 1 }
}
