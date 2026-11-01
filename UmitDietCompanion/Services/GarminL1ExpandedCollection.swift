//
// GarminL1ExpandedCollection.swift
// Ümit Diet Companion — expanded Garmin L1 collection/discovery
//
// Collects raw Garmin responses through GarminHealthClient.
// No L2 records or Apple Health data are modified.
//

import Foundation

extension GarminHealthClient {

    /// Collects Garmin L1 data for a historical window.
    /// Each endpoint is isolated so one failure does not stop the collection.
    func collectExpandedGarminL1(
        endingAt endDate: Date = Date(),
        historyDays: Int = 28
    ) async {
        let calendar = Calendar.current
        let normalizedEnd = calendar.startOfDay(for: endDate)
        let safeDays = max(1, min(historyDays, 90))

        guard let startDate = calendar.date(
            byAdding: .day,
            value: -(safeDays - 1),
            to: normalizedEnd
        ) else {
            print("❌ Garmin expanded L1: could not calculate date range.")
            return
        }

        let dates = (0..<safeDays)
            .compactMap {
                calendar.date(byAdding: .day, value: $0, to: startDate)
            }
            .map(Self.l1DateString)

        guard let firstDate = dates.first,
              let lastDate = dates.last else {
            return
        }

        print("\n==================================================")
        print("🚀 GARMIN EXPANDED L1 COLLECTION")
        print("📅 Range: \(firstDate) → \(lastDate)")
        print("🧱 Raw responses only; no L2 or Apple Health changes")
        print("==================================================")

        var success = 0
        var failed = 0
        var empty = 0

        func request(
            _ label: String,
            path: String,
            query: [URLQueryItem] = []
        ) async {
            do {
                let data = try await get(
                    path: path,
                    queryItems: query
                )

                let json = try? JSONSerialization.jsonObject(
                    with: data,
                    options: [.fragmentsAllowed]
                )

                let isEmpty: Bool

                if let array = json as? [Any] {
                    isEmpty = array.isEmpty
                } else if let dictionary = json as? [String: Any] {
                    isEmpty = dictionary.isEmpty
                } else {
                    isEmpty = data.isEmpty
                }

                if isEmpty {
                    empty += 1
                    print("⚪️ GARMIN L1 EMPTY: \(label) | \(path)")
                } else {
                    success += 1
                    print(
                        "✅ GARMIN L1 RECEIVED: \(label) | " +
                        "\(path) | bytes=\(data.count)"
                    )
                }
            } catch {
                failed += 1
                print(
                    "❌ GARMIN L1 FAILED: \(label) | " +
                    "\(path) | \(error)"
                )
            }

            try? await Task.sleep(nanoseconds: 120_000_000)
        }

        // MARK: - Profile

        var displayName: String?

        do {
            let data = try await get(
                path: "/userprofile-service/socialProfile"
            )

            let profile = try JSONSerialization.jsonObject(
                with: data
            ) as? [String: Any]

            displayName =
                profile?["displayName"] as? String
                ?? profile?["userName"] as? String

            success += 1

            print(
                "✅ GARMIN L1 RECEIVED: Profile | " +
                "/userprofile-service/socialProfile"
            )
        } catch {
            failed += 1
            print("❌ GARMIN L1 FAILED: Profile | \(error)")
        }

        await request(
            "User settings",
            path: "/userprofile-service/userprofile/user-settings"
        )

        await request(
            "Profile settings",
            path: "/userprofile-service/userprofile/settings"
        )

        // MARK: - Daily endpoints

        for day in dates {
            await request(
                "Daily summary \(day)",
                path: "/usersummary-service/usersummary/daily",
                query: [
                    URLQueryItem(
                        name: "calendarDate",
                        value: day
                    )
                ]
            )

            if let name = displayName, !name.isEmpty {
                await request(
                    "Daily heart rate \(day)",
                    path: "/wellness-service/wellness/dailyHeartRate/\(name)",
                    query: [
                        URLQueryItem(name: "date", value: day)
                    ]
                )

                await request(
                    "Sleep \(day)",
                    path: "/wellness-service/wellness/dailySleepData/\(name)",
                    query: [
                        URLQueryItem(name: "date", value: day)
                    ]
                )
            }

            let datedEndpoints: [(String, String)] = [
                (
                    "HRV",
                    "/hrv-service/hrv/\(day)"
                ),
                (
                    "SpO2 acclimation",
                    "/wellness-service/wellness/daily/spo2acclimation/\(day)"
                ),
                (
                    "Respiration",
                    "/wellness-service/wellness/daily/respiration/\(day)"
                ),
                (
                    "Body Battery events",
                    "/wellness-service/wellness/bodyBattery/events/\(day)"
                ),
                (
                    "Stress",
                    "/wellness-service/wellness/dailyStress/\(day)"
                ),
                (
                    "Floors",
                    "/wellness-service/wellness/floorsChartData/daily/\(day)"
                ),
                (
                    "Intensity minutes",
                    "/wellness-service/wellness/daily/im/\(day)"
                ),
                (
                    "Training readiness",
                    "/metrics-service/metrics/trainingreadiness/\(day)"
                ),
                (
                    "Fitness age",
                    "/fitnessage-service/fitnessage/\(day)"
                )
            ]

            for (label, path) in datedEndpoints {
                await request(
                    "\(label) \(day)",
                    path: path
                )
            }

            // Known userstats metric ID.
            if let name = displayName, !name.isEmpty {
                await request(
                    "Userstats metricId=60 \(day)",
                    path: "/userstats-service/wellness/daily/\(name)",
                    query: [
                        URLQueryItem(name: "fromDate", value: day),
                        URLQueryItem(name: "untilDate", value: day),
                        URLQueryItem(name: "metricId", value: "60")
                    ]
                )
            }
        }

        // MARK: - Range endpoints

        await request(
            "Daily steps range",
            path: "/usersummary-service/stats/steps/daily/\(firstDate)/\(lastDate)"
        )

        if let name = displayName, !name.isEmpty {
            await request(
                "Resting heart rate range (metricId 60)",
                path: "/userstats-service/wellness/daily/\(name)",
                query: [
                    URLQueryItem(name: "fromDate", value: firstDate),
                    URLQueryItem(name: "untilDate", value: lastDate),
                    URLQueryItem(name: "metricId", value: "60")
                ]
            )
        }

        // An empty activity list is valid, not a collection failure.
        await request(
            "Activities page 1",
            path: "/activitylist-service/activities/search/activities",
            query: [
                URLQueryItem(name: "start", value: "0"),
                URLQueryItem(name: "limit", value: "100")
            ]
        )

        // MARK: - Additional metric families
        //
        // Use previously observed endpoint variants.
        // Hydration and race predictions are excluded because their tested
        // paths returned 404. Water remains manually logged in the app.

        let optionalCandidates: [
            (String, String, [URLQueryItem])
        ] = [
            (
                "VO2 max diagnostic",
                "/metrics-service/metrics/vo2max",
                []
            ),
            (
                "Training status daily",
                "/metrics-service/metrics/trainingstatus/daily/\(lastDate)",
                []
            ),
            (
                "Training status aggregated",
                "/metrics-service/metrics/trainingstatus/aggregated/\(lastDate)",
                []
            ),
            (
                "Endurance score",
                "/metrics-service/metrics/endurancescore/stats",
                [
                    URLQueryItem(name: "startDate", value: firstDate),
                    URLQueryItem(name: "endDate", value: lastDate),
                    URLQueryItem(name: "aggregation", value: "weekly")
                ]
            ),
            (
                "Hill score",
                "/metrics-service/metrics/hillscore/stats",
                [
                    URLQueryItem(name: "startDate", value: firstDate),
                    URLQueryItem(name: "endDate", value: lastDate),
                    URLQueryItem(name: "aggregation", value: "daily")
                ]
            ),
            (
                "Body composition",
                "/weight-service/weight/dateRange",
                [
                    URLQueryItem(name: "startDate", value: firstDate),
                    URLQueryItem(name: "endDate", value: lastDate)
                ]
            )
        ]

        for (label, path, query) in optionalCandidates {
            await request(
                label,
                path: path,
                query: query
            )
        }

        // MARK: - Summary

        print("\n==================================================")
        print("🏁 GARMIN EXPANDED L1 COLLECTION FINISHED")
        print("✅ Non-empty responses: \(success)")
        print("⚪️ Valid empty responses: \(empty)")
        print("❌ Failed requests: \(failed)")
        print("📅 Range: \(firstDate) → \(lastDate)")
        print(
            "ℹ️ Successful raw JSON responses were persisted " +
            "by GarminHealthClient.get()."
        )
        print("==================================================\n")
    }

    private static func l1DateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
