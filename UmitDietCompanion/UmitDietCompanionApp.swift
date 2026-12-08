//
//  UmitDietCompanionApp.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 5.07.2026.
//


import SwiftUI
import WebKit
import BackgroundTasks
import UserNotifications
import CoreLocation
import GoogleSignIn

@main
struct UmitDietCompanionApp: App {
    @UIApplicationDelegateAdaptor(GarminHistoryScheduler.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppLanguage.defaultsKey) private var appLanguage = AppLanguage.system.rawValue
    @State private var hasBeenActive = false
    @AppStorage(LocalDataReset.pendingKey) private var resetPending = false
    @State private var canErase = UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey)

    var body: some Scene {
        WindowGroup {
            Group {
                if resetPending {
                    LocalDataResetView(canErase: canErase)
                } else if hasBeenActive || scenePhase == .active {
                    appContent
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { hasBeenActive = true }
            }
            .onOpenURL { url in
                _ = GIDSignIn.sharedInstance.handle(url)
            }
            .environment(\.locale, L10n.locale)
            .id(appLanguage)
            .onChange(of: appLanguage) { _, _ in
                Task { await ReminderService.shared.refresh() }
            }
            .preferredColorScheme(.light)
        }
    }

    private var appContent: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--nutrition-preview") {
                MealEntryView()
            } else {
                AccountGate()
            }
            #else
            AccountGate()
            #endif
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--export-todays-nutrition") {
                try? await Task.sleep(for: .seconds(3))
                NutritionAuditExport.writeToday()
            }
            #endif
        }
    }
}


enum AppHealthSync {
    static let key = "appleHealthSyncEnabled"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    struct Disabled: Error {}
}

@MainActor
func clearGarminWebsiteData() async {
    let store = WKWebsiteDataStore.default()
    let types = WKWebsiteDataStore.allWebsiteDataTypes()
    let records = await store.dataRecords(ofTypes: types).filter {
        let domain = $0.displayName.lowercased()
        return domain == "garmin.com" || domain.hasSuffix(".garmin.com")
    }
    await store.removeData(ofTypes: types, for: records)
}

enum LocalDataReset {
    static let pendingKey = "localDataResetPending"

    @MainActor
    static func erase() async throws {
        let files = FileManager.default
        guard let bundleID = Bundle.main.bundleIdentifier else {
            throw CocoaError(.fileWriteUnknown)
        }
        let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
        let documents = try files.url(for: .documentDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
        for url in [
            support.appendingPathComponent("UmitDietCompanion", isDirectory: true),
            documents.appendingPathComponent("Today-Nutrition-Audit.json")
        ] {
            do {
                try files.removeItem(at: url)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                // A previous attempt may already have removed this path.
            }
        }

        guard GarminConnectClient.shared.disconnect() else {
            throw CocoaError(.fileWriteUnknown)
        }
        await clearGarminWebsiteData()
        await ReminderService.clear()
        try AccountService.shared.clearLocalSession()
        UserDefaults.standard.setPersistentDomain([AppHealthSync.key: false], forName: bundleID)
    }
}

private struct LocalDataResetView: View {
    let canErase: Bool
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            if !canErase {
                Text("Data deletion scheduled").font(.headline)
                Text("Fully close Zindivo and reopen it to finish deleting your data.")
            } else if failed {
                Text("Zindivo couldn’t finish deleting your data.")
                Button("Retry") {
                    failed = false
                    Task { await erase() }
                }
            } else {
                ProgressView("Deleting Zindivo data…")
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .task {
            if canErase { await erase() }
        }
    }

    private func erase() async {
        do {
            try await LocalDataReset.erase()
        } catch {
            failed = true
        }
    }
}

@MainActor
final class GarminHistoryScheduler: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static let identifier = "\(Bundle.main.bundleIdentifier!).garmin-history"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AccountService.shared.configure()
        DailyReviewScheduler.register()
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            MainActor.assumeIsolated { Self.run(task) }
        }
        if launchOptions?[.location] != nil {
            MarketCoachService.shared.configure()
        }
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        return [.banner, .sound]
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }

    static func schedule(now: Date = Date()) {
        guard AccountService.shared.canUseLocalData,
              !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey),
              GarminConnectClient.shared.isAuthenticated,
              GarminConnectClient.shared.isSyncEnabled else { return }
        let calendar = Calendar.current
        let due = max(now, GarminConnectClient.shared.nextHistoryAttempt)
        let start = calendar.component(.hour, from: due) < 6 ? due :
            calendar.nextDate(after: due, matching: DateComponents(hour: 0, minute: 0),
                              matchingPolicy: .nextTime) ?? due

        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = start
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            print("Could not schedule Garmin history maintenance:", error)
        }
    }

    private static func run(_ task: BGTask) {
        guard AccountService.shared.canUseLocalData,
              !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey),
              Calendar.current.component(.hour, from: Date()) < 6 else {
            schedule()
            task.setTaskCompleted(success: true)
            return
        }

        // Leave a future request pending even if iOS terminates this run.
        schedule(now: Date().addingTimeInterval(6 * 3600))
        let work = Task {
            let completed = await GarminConnectClient.shared.backfillHistoryIfDue()
            schedule()
            task.setTaskCompleted(success: completed)
        }
        task.expirationHandler = { work.cancel() }
    }
}
