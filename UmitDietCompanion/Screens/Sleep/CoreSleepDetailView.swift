import SwiftUI

/// Compatibility route for any older navigation path: Core is now included in
/// the shared Light Sleep metric, so this destination opens Light Sleep details.
struct CoreSleepDetailView: View {
    var body: some View {
        LightSleepDetailView()
    }
}
