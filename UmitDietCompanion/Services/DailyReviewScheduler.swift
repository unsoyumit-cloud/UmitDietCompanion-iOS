import BackgroundTasks
import Foundation

@MainActor
enum DailyReviewScheduler {
    static var identifier: String { "\(Bundle.main.bundleIdentifier!).daily-review" }
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            let work = Task { @MainActor in
                guard !Task.isCancelled else { task.setTaskCompleted(success: false); return }
                DailyReviewService.shared.refresh()
                schedule()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }
    static func schedule(now: Date = Date()) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard UserDefaults.standard.object(forKey: DailyReviewService.enabledKey) as? Bool ?? true,
              AccountService.shared.canUseLocalData,
              !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey) else { return }
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = false
        request.earliestBeginDate = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 4, minute: 0), matchingPolicy: .nextTime)
        do { try BGTaskScheduler.shared.submit(request) }
        catch { print("Daily review background scheduling unavailable:", error) }
    }
}
