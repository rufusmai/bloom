import Testing
@testable import BloomKit

@Suite("PeriodReminder")
struct PeriodReminderTests {
    let predictor = CyclePredictor()
    let today = CalendarDay.d("2026-11-01")

    @Test func withoutAPredictionThereIsNoReminder() {
        let forecast = predictor.forecast(logs: [], today: today)
        #expect(forecast.periodReminder(daysAhead: 2, notBefore: today) == nil)
    }

    @Test func remindsTheChosenDaysBeforeTheNextPeriod() throws {
        // Onboarding said Oct 22, so the next period is expected Nov 19.
        let forecast = predictor.forecast(logs: [], today: today, lastPeriodStartHint: .d("2026-10-22"))
        let reminder = try #require(forecast.periodReminder(daysAhead: 2, notBefore: today))
        #expect(reminder.periodStart == .d("2026-11-19"))
        #expect(reminder.day == .d("2026-11-17"))
        #expect(reminder.daysAhead == 2)
    }

    @Test func zeroDaysAheadRemindsOnTheExpectedDay() throws {
        let forecast = predictor.forecast(logs: [], today: today, lastPeriodStartHint: .d("2026-10-22"))
        let reminder = try #require(forecast.periodReminder(daysAhead: 0, notBefore: today))
        #expect(reminder.day == .d("2026-11-19"))
    }

    @Test func aPassedReminderDayMovesToThePeriodAfter() throws {
        // One day before the expected start, a reminder two days ahead is already too late.
        let dayBefore = CalendarDay.d("2026-11-18")
        let forecast = predictor.forecast(logs: [], today: dayBefore, lastPeriodStartHint: .d("2026-10-22"))
        let reminder = try #require(forecast.periodReminder(daysAhead: 2, notBefore: dayBefore))
        #expect(reminder.periodStart == .d("2026-12-17"))
        #expect(reminder.day == .d("2026-12-15"))
    }

    @Test func todaysReminderCountsUntilItsTimeHasPassed() throws {
        let reminderDay = CalendarDay.d("2026-11-17")
        let forecast = predictor.forecast(logs: [], today: reminderDay, lastPeriodStartHint: .d("2026-10-22"))
        let stillToday = try #require(forecast.periodReminder(daysAhead: 2, notBefore: reminderDay))
        #expect(stillToday.day == reminderDay)
        let passed = try #require(forecast.periodReminder(daysAhead: 2, notBefore: reminderDay.adding(days: 1)))
        #expect(passed.periodStart == .d("2026-12-17"))
    }

    @Test func noReminderWhileThePeriodIsLate() {
        let late = CalendarDay.d("2026-11-23")
        let forecast = predictor.forecast(logs: [], today: late, lastPeriodStartHint: .d("2026-10-22"))
        #expect(forecast.status.phase == .late)
        #expect(forecast.periodReminder(daysAhead: 2, notBefore: late) == nil)
    }

    @Test func loggingAPeriodMovesTheReminder() throws {
        let (logs, starts) = history(firstStart: .d("2026-09-01"), cycleLengths: [30, 30])
        let day = starts[2].adding(days: 5)
        let forecast = predictor.forecast(logs: logs, today: day)
        let reminder = try #require(forecast.periodReminder(daysAhead: 1, notBefore: day))
        #expect(reminder.periodStart == forecast.nextPeriod?.periodStart)
        #expect(reminder.day == reminder.periodStart.adding(days: -1))
        #expect(reminder.periodStart > starts[2])
    }
}
