import Foundation
import Testing
import BloomKit
@testable import Bloom

struct PeriodReminderSettingsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }

    private func settings(enabled: Bool = true, mentionsPeriod: Bool = false) -> PeriodReminderSettings {
        PeriodReminderSettings(isEnabled: enabled, daysAhead: 2, minuteOfDay: 8 * 60, mentionsPeriod: mentionsPeriod)
    }

    private func date(_ day: CalendarDay, hour: Int, minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day.date(in: calendar.timeZone)) ?? .distantPast
    }

    private let day = CalendarDay(year: 2026, month: 11, day: 17)

    @Test func todayCountsUntilTheReminderTime() {
        #expect(settings().earliestDay(now: date(day, hour: 7, minute: 59), calendar: calendar) == day)
        #expect(settings().earliestDay(now: date(day, hour: 8), calendar: calendar) == day.adding(days: 1))
    }

    @Test func reminderGoesOutAtTheChosenTime() {
        let reminder = PeriodReminder(day: day, periodStart: day.adding(days: 2))
        #expect(settings().date(of: reminder, calendar: calendar) == date(day, hour: 8))
    }

    @Test func switchedOffThereIsNoReminder() {
        let forecast = CyclePredictor().forecast(
            logs: [], today: day, lastPeriodStartHint: CalendarDay(year: 2026, month: 10, day: 22)
        )
        #expect(settings(enabled: false).nextReminder(in: forecast, now: date(day, hour: 7)) == nil)
        #expect(settings().nextReminder(in: forecast, now: date(day, hour: 7)) != nil)
    }

    @Test func discreetByDefault() {
        let reminder = PeriodReminder(day: day, periodStart: day.adding(days: 2))
        let discreet = settings().body(for: reminder)
        let detailed = settings(mentionsPeriod: true).body(for: reminder)
        #expect(discreet != detailed)
        #expect(detailed.contains("2"))
        #expect(!discreet.contains("2"))
    }
}
