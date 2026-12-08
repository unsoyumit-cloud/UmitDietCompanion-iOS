import Foundation

/// Reads Garmin's measured daily value, then materializes a source/versioned L2 result.
struct L2BodyBatteryEngine {
    func level(for date: Date) -> Int? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)
        let source = "/usersummary-service/usersummary/daily"
        let records = L1Repository().loadGarminDailyRecords(
            dataType: source, startDate: day, endDate: day
        )
        let latest = records.sorted { $0.fetchedAt > $1.fetchedAt }.first { record in
            guard record.calendarDate == day, record.endpoint == source,
                  let data = record.rawJSON.data(using: .utf8),
                  let dto = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let value = dto["bodyBatteryMostRecentValue"] as? NSNumber else { return false }
            return value.doubleValue.isFinite && (0...100).contains(value.doubleValue)
        }
        guard let latest,
              let data = latest.rawJSON.data(using: .utf8),
              let dto = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = dto["bodyBatteryMostRecentValue"] as? NSNumber else { return nil }
        let values = L2Repository().materializeDailyValues(
            for: date, source: "GarminBodyBattery", version: "body-battery-v1"
        ) { _, _ in
            ([("recovery.body_battery", value.doubleValue, "points")],
             ["Garmin:\(source):\(day):\(latest.fetchedAt.timeIntervalSince1970)"])
        }
        return values["recovery.body_battery"].map { Int($0) }
    }
}
