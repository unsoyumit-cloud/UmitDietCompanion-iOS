import SwiftUI

struct BodyBatteryView: View {
    let level: Int?
    private let outline = Color(red: 0.65, green: 0.67, blue: 0.71)

    private var filledCount: Int {
        guard let level else { return 0 }
        return min(10, max(0, Int(ceil(Double(level) / 10))))
    }

    private func color(for index: Int) -> Color {
        guard level != nil, index < filledCount else {
            return Color.secondary.opacity(0.12)
        }
        return AppTheme.BodyBattery.color(for: (index + 1) * 10)
    }

    private var spokenValue: String {
        guard let level else { return "No data" }
        return "\(level) / 100, Garmin"
    }

    private var segments: some View {
        VStack(spacing: 2) {
            ForEach(0..<10, id: \.self) { row in
                RoundedRectangle(cornerRadius: 3)
                    .fill(color(for: 9 - row))
                    .frame(height: 6)
            }
        }
        .padding(4)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(outline, lineWidth: 1.2)
        )
    }

    var body: some View {
        VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 2)
                .fill(outline)
                .frame(width: 18, height: 4)
            segments
        }
        .frame(width: 46)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Body Battery")
        .accessibilityValue(spokenValue)
    }
}
