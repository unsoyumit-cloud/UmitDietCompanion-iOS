import SwiftUI

struct EndpointCoachCard: View {
    let domain: CoachDomain
    var includesContext = true
    @State private var store = HealthStore.shared
    var body: some View {
        let report = AICoachService.report(snapshot: store.dailySnapshot)
        let assessment = report.assessment(for: domain)
        VStack(alignment: .leading, spacing: 8) {
            Label("Coach · \(L10n.text(domain.title))", systemImage: "brain.head.profile").font(.headline)
            Text(L10n.text(assessment.title)).font(.subheadline.weight(.semibold))
            ForEach(includesContext ? report.messages(for: domain) : [assessment.message], id: \.self) { message in
                Text(L10n.text(message)).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Layout.cardPadding)
        .background(AppTheme.Colors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Layout.cardCornerRadius))
    }
}

struct CoachReviewView: View {
    @State private var store = HealthStore.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Today's priorities").font(.title2.bold())
                Text("Recorded gaps, time of day and recovery guide the order. Missing data are kept separate from measured progress.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(AICoachService.report(snapshot: store.dailySnapshot).ranked) { assessment in
                    EndpointCoachCard(domain: assessment.domain, includesContext: false)
                }
            }.padding()
        }
    }
}
