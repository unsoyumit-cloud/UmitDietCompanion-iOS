import Foundation
import Testing
@testable import UmitDietCompanion

@Suite(.serialized)
struct AccountAccessTests {
    @Test @MainActor
    func existingLocalDataIsAvailableBeforeAnAccountIsAssociated() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: AccountService.localOwnerKey)
        defer {
            if let original { defaults.set(original, forKey: AccountService.localOwnerKey) }
            else { defaults.removeObject(forKey: AccountService.localOwnerKey) }
        }
        defaults.removeObject(forKey: AccountService.localOwnerKey)
        #expect(AccountService.shared.canUseLocalData)
    }

    @Test @MainActor
    func signedOutDeviceWithAnOwnerKeepsRecordsLocked() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: AccountService.localOwnerKey)
        defer {
            if let original { defaults.set(original, forKey: AccountService.localOwnerKey) }
            else { defaults.removeObject(forKey: AccountService.localOwnerKey) }
        }
        // A distinct owner must never be opened by a guest or another session.
        defaults.set("test-owner-\(UUID().uuidString)", forKey: AccountService.localOwnerKey)
        #expect(!AccountService.shared.canUseLocalData)
    }
}
