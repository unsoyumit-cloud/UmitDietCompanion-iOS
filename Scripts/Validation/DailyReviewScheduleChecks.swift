import Foundation

@main struct DailyReviewScheduleChecks {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        for (now, expected) in [
            (date(2026,12,9,3,59), date(2026,12,7,0)),
            (date(2026,12,9,4), date(2026,12,8,0)),
            (date(2026,12,9,23,59), date(2026,12,8,0)),
            (date(2027,1,1,4), date(2026,12,31,0)),
            (date(2028,3,1,4), date(2028,2,29,0))
        ] { precondition(DailyReviewSchedule.reportDay(now: now, calendar: calendar) == expected) }
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        precondition(DailyReviewSchedule.reportDay(now: date(2026,3,8,4), calendar: calendar) == date(2026,3,7,0))
        precondition(DailyReviewSchedule.reportDay(now: date(2026,11,1,4), calendar: calendar) == date(2026,10,31,0))
        print("PASS: daily review 04:00 boundary, year rollover, leap day and daylight saving")
    }
}
