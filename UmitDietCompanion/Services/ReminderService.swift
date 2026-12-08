import SwiftUI
import Combine
import UserNotifications

@MainActor
final class ReminderService: ObservableObject {
    static let shared = ReminderService()
    static let waterKey = "reminders.water.enabled"
    static let mealsKey = "reminders.meals.enabled"
    private static let prefix = "zindivo.reminder."

    @Published private(set) var permissionDenied = false
    @Published private(set) var schedulingError: String?
    private var refreshing = false
    private var needsRefresh = false
    private var needsPermission = false
    private let center = UNUserNotificationCenter.current()

    func refresh(requestPermission: Bool = false) async {
        needsRefresh = true
        needsPermission = needsPermission || requestPermission
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        while needsRefresh {
            needsRefresh = false
            let ask = needsPermission
            needsPermission = false
            do {
                var settings = await center.notificationSettings()
                let enabled = UserDefaults.standard.bool(forKey: Self.waterKey) ||
                    UserDefaults.standard.bool(forKey: Self.mealsKey) ||
                    UserDefaults.standard.bool(forKey: MarketCoachService.enabledKey) ||
                    ((UserDefaults.standard.object(forKey: DailyReviewService.enabledKey) as? Bool ?? true) &&
                     UserDefaults.standard.bool(forKey: DailyReviewService.notificationKey))
                if ask && enabled && settings.authorizationStatus == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                    settings = await center.notificationSettings()
                }
                permissionDenied = settings.authorizationStatus == .denied
                let requests = await center.pendingNotificationRequests()
                center.removePendingNotificationRequests(withIdentifiers:
                    requests.filter { $0.identifier.hasPrefix(Self.prefix) }.map(\.identifier))
                guard AccountService.shared.canUseLocalData,
                      !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey),
                      settings.authorizationStatus == .authorized ||
                        settings.authorizationStatus == .provisional else { continue }

                let now = Date()
                let calendar = Calendar.current
                if (UserDefaults.standard.object(forKey: DailyReviewService.enabledKey) as? Bool ?? true),
                   UserDefaults.standard.bool(forKey: DailyReviewService.notificationKey) {
                    let storedHour = UserDefaults.standard.object(forKey: DailyReviewService.hourKey) as? Int ?? 8
                    try await add(id: "dailyReview", body: "Review yesterday's records in Zindivo.",
                                  components: DateComponents(hour: min(23, max(4, storedHour)), minute: 0), repeats: true)
                }
                if UserDefaults.standard.bool(forKey: Self.waterKey) {
                    for hour in stride(from: 9, through: 21, by: 2) {
                        try await add(id: "water.\(hour)", body: "Time for a glass of water 💧",
                                      components: DateComponents(hour: hour, minute: 0), repeats: true)
                    }
                }
                if UserDefaults.standard.bool(forKey: Self.mealsKey) {
                    let meals = PersistenceService.loadMeals()
                    let fasting = HealthStore.shared.profile.eatingStyle == .intermittentFasting
                    let times: [(MealType, Int)] = fasting
                        ? [(.lunch, 14), (.dinner, 20)]
                        : [(.breakfast, 11), (.lunch, 14), (.dinner, 20)]
                    // Seven repeating water requests plus 42 meal requests fit within iOS's queue.
                    // Renew the meal window whenever the app becomes active or a meal changes.
                    for offset in 0..<14 {
                        guard let day = calendar.date(byAdding: .day, value: offset,
                                                      to: calendar.startOfDay(for: now)) else { continue }
                        for (type, hour) in times {
                            guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                                  date > now,
                                  !meals.contains(where: {
                                      $0.type == type && calendar.isDate($0.createdAt, inSameDayAs: day)
                                  }) else { continue }
                            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                            try await add(id: "meal.\(type.rawValue).\(Int(day.timeIntervalSince1970))",
                                          body: "Don't forget to log your \(type.rawValue) 🍽️",
                                          components: components, repeats: false)
                        }
                    }
                }
                schedulingError = nil
            } catch {
                schedulingError = "Reminders couldn’t be scheduled. Please try again."
                print("Reminder scheduling failed:", error)
            }
        }
    }

    private func add(id: String, body: String, components: DateComponents, repeats: Bool) async throws {
        guard AccountService.shared.canUseLocalData,
              !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Zindivo"
        content.body = L10n.text(body)
        content.sound = .default
        try await center.add(UNNotificationRequest(
            identifier: Self.prefix + id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
        ))
    }

    nonisolated static func mealsChanged() {
        Task { @MainActor in await shared.refresh() }
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers:
            pending.filter { $0.identifier.hasPrefix(prefix) }.map(\.identifier))
        let delivered = await center.deliveredNotifications()
        center.removeDeliveredNotifications(withIdentifiers:
            delivered.filter { $0.request.identifier.hasPrefix(prefix) }.map { $0.request.identifier })
    }
}

struct ReminderSettingsView: View {
    @AppStorage(ReminderService.waterKey) private var waterEnabled = false
    @AppStorage(ReminderService.mealsKey) private var mealsEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @ObservedObject private var reminders = ReminderService.shared

    var body: some View {
        Form {
            Section("Water") {
                Toggle("Water reminders", isOn: $waterEnabled)
                Text("Every two hours from 09:00 to 21:00.")
                    .foregroundStyle(.secondary)
            }
            Section("Meals") {
                Toggle("Meal log reminders", isOn: $mealsEnabled)
                Text("Lunch at 14:00 and dinner at 20:00. Breakfast at 11:00 is included unless your Eating Style is Intermittent Fasting. Logged meals cancel that day's reminder.")
                    .foregroundStyle(.secondary)
                Text("Open Zindivo at least once every two weeks to keep meal reminders up to date.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if reminders.permissionDenied {
                Section {
                    Text("Allow notifications for Zindivo in iPhone Settings to receive reminders.")
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            if let error = reminders.schedulingError {
                Section {
                    Text(error)
                    Button("Retry") { Task { await reminders.refresh(requestPermission: true) } }
                }
            }
        }
        .navigationTitle("Reminders")
        .onChange(of: waterEnabled) { _, _ in
            Task { await reminders.refresh(requestPermission: true) }
        }
        .onChange(of: mealsEnabled) { _, _ in
            Task { await reminders.refresh(requestPermission: true) }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await reminders.refresh() }
        }
    }
}
