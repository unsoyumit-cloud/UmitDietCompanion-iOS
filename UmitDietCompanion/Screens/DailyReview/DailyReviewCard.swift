import SwiftUI

struct DailyReviewCard: View {
    @AppStorage(DailyReviewService.enabledKey) private var enabled = true
    @AppStorage(DailyReviewService.readKey) private var readDay = 0.0
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingReport = false
    @State private var service = DailyReviewService.shared

    var body: some View {
        if enabled {
            VStack(spacing: 0) {
                Group {
                    if let report = service.report {
                        Button {
                            readDay = report.day.timeIntervalSince1970
                            showingReport = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "doc.text").font(.title2).foregroundStyle(.blue)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Yesterday's review").font(.headline)
                                        if readDay != report.day.timeIntervalSince1970 {
                                            Text("New").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                                                .foregroundStyle(.white).background(.blue, in: Capsule())
                                        }
                                    }
                                    Text(report.day.formatted(.dateTime.day().month(.wide).locale(L10n.locale)))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    Text("\(report.attentionCount) points to review").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(AppTheme.Layout.cardPadding)
                            .background(AppTheme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: AppTheme.Layout.cardCornerRadius))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Preparing daily review…").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(AppTheme.Layout.cardPadding)
                    }
                }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // A stable task identity: publishing a report must not restart its loader.
                // Yield the initial frame before reading historical records.
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                while !Task.isCancelled {
                    service.refresh()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .fullScreenCover(isPresented: $showingReport) {
                if let report = service.report { DailyReviewReader(report: report) }
            }
        }
    }
}

private struct DailyReviewReader: View {
    let report: DailyReview
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(report.day.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale)))
                        .font(.title3).foregroundStyle(.secondary)
                    Text("Based on saved records. Sync your devices to complete missing data. Goals shown are your current settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Points to review").font(.title2.bold())
                    ForEach(report.items) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.symbol).font(.title2)
                                .foregroundStyle(item.needsAttention ? .orange : .blue)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L10n.text(item.title)).font(.headline)
                                Text(L10n.text(item.message)).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(AppTheme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: 20))
                    }
                    Text("A small step for today").font(.title2.bold())
                    Text("Complete missing records. If you feel well, plan a short comfortable walk; you do not need to make up yesterday's targets.")
                        .padding().frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: 20))
                }
                .padding()
                .textSelection(.enabled)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Yesterday's review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel(Text("Close"))
                }
            }
        }
    }
}

struct DailyReviewSettingsView: View {
    @AppStorage(DailyReviewService.enabledKey) private var enabled = true
    @AppStorage(DailyReviewService.notificationKey) private var notification = false
    @AppStorage(DailyReviewService.hourKey) private var hour = 8
    var body: some View {
        Form {
            Section {
                Toggle("Daily review", isOn: $enabled)
                Text("Available after 04:00 local time. If background preparation cannot run, the review is prepared when you next open the app.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if enabled {
                Section("Morning notification") {
                    Toggle("Morning notification", isOn: $notification)
                    if notification {
                        Picker("Notification time", selection: $hour) {
                            ForEach(4..<24) { value in Text(String(format: "%02d:00", value)).tag(value) }
                        }
                    }
                    Text("A reminder to review yesterday's records. It does not mean all device data have finished syncing.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if ReminderService.shared.permissionDenied {
                        Text("Notifications are disabled in iPhone Settings.").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Daily review")
        .onChange(of: enabled) { _, _ in update() }
        .onChange(of: notification) { _, _ in update() }
        .onChange(of: hour) { _, _ in update() }
    }
    private func update() {
        DailyReviewService.shared.refresh()
        DailyReviewScheduler.schedule()
        Task { await ReminderService.shared.refresh(requestPermission: notification && enabled) }
    }
}
