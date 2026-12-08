//
//  InsightCard.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 5.07.2026.
//

import SwiftUI

struct InsightCard: View {

    let insight: String
    @State private var showingPriorities = false

    var body: some View {

        Button {

            showingPriorities = true

        } label: {

            HStack(alignment: .top, spacing: 14) {

                Image(systemName: "brain.head.profile")
                    .font(.title2)
                    .foregroundStyle(.blue)

                Text(L10n.text(insight))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.Colors.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

            }
            .padding(.horizontal, AppTheme.Layout.cardPadding)
            .padding(.vertical, AppTheme.Layout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.Colors.cardBackground)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: AppTheme.Layout.cardCornerRadius
                )
            )

        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Read the full coach message"))
        .fullScreenCover(isPresented: $showingPriorities) {
            CoachMessageReader(insight: insight)
        }

    }
}

#Preview {

    InsightCard(
        insight: "Bugün harika gidiyorsun! 💪"
    )

}

private struct CoachMessageReader: View {
    let insight: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(L10n.text(insight))
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    NavigationLink("Today's priorities") { CoachReviewView() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("AI Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(Text("Close"))
                }
            }
        }
    }
}
