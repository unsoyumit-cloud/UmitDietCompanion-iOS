//
//  DashboardHeaderView.swift
//  UmitDietCompanion
//

import SwiftUI

struct DashboardHeaderView: View {

    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkWidth: CGFloat = 180
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkHeight: CGFloat = 42

    let greeting: String

    let onTitleTapped: (() -> Void)?

    init(
        greeting: String,
        onTitleTapped: (() -> Void)? = nil
    ) {
        self.greeting = greeting
        self.onTitleTapped = onTitleTapped
    }

    var body: some View {

        VStack(spacing: 8) {

            Image("ZindivoWordmark")
                .resizable()
                .brightness(0.06)
                .scaledToFill()
                .frame(width: wordmarkWidth, height: wordmarkHeight)
                .clipped()
                .accessibilityLabel("Zindivo")
                .accessibilityAddTraits(.isHeader)
                .contentShape(Rectangle())
                .onTapGesture {

                    onTitleTapped?()

                }

            Text(greeting)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

        }

    }

}
