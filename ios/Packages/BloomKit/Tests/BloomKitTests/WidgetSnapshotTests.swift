import Foundation
import Testing
@testable import BloomKit

@Suite("WidgetSnapshot")
struct WidgetSnapshotTests {
    let predictor = CyclePredictor()
    let hint = CalendarDay.d("2026-10-22")

    /// What the Today screen says, in the widget's terms.
    private func todayStatus(_ forecast: CycleForecast) -> WidgetStatus {
        let status = forecast.status
        switch status.phase {
        case .unknown: return .noData
        case .menstruation: return .period(day: status.cycleDay ?? 0)
        case .late: return .late(days: status.daysLate, cycleDay: status.cycleDay ?? 0)
        default: return .upcoming(daysUntil: status.daysUntilNextPeriod ?? 0, cycleDay: status.cycleDay ?? 0)
        }
    }

    @Test func withoutAPeriodThereIsNothingToShow() {
        let today = CalendarDay.d("2026-11-01")
        let snapshot = WidgetSnapshot(forecast: predictor.forecast(logs: [], today: today), showsDetails: true)
        #expect(snapshot.cycleStart == nil)
        #expect(snapshot.status(on: today) == .noData)
        #expect(snapshot.status(on: today.adding(days: 30)) == .noData)
    }

    @Test func countsDownToTheNextPeriod() {
        // Onboarding said Oct 22, so the next period is expected Nov 19.
        let today = CalendarDay.d("2026-11-01")
        let snapshot = WidgetSnapshot(forecast: predictor.forecast(logs: [], today: today, lastPeriodStartHint: hint), showsDetails: true)
        #expect(snapshot.status(on: today) == .upcoming(daysUntil: 18, cycleDay: 11))
        #expect(snapshot.status(on: .d("2026-11-18")) == .upcoming(daysUntil: 1, cycleDay: 28))
        #expect(snapshot.status(on: .d("2026-11-19")) == .upcoming(daysUntil: 0, cycleDay: 29))
        #expect(snapshot.status(on: .d("2026-11-21")) == .late(days: 2, cycleDay: 31))
    }

    @Test func aDayBeforeTheSnapshotShowsTheSnapshotsDay() {
        let today = CalendarDay.d("2026-11-01")
        let snapshot = WidgetSnapshot(forecast: predictor.forecast(logs: [], today: today, lastPeriodStartHint: hint), showsDetails: true)
        #expect(snapshot.status(on: today.adding(days: -3)) == snapshot.status(on: today))
    }

    @Test func aRunningPeriodCountsItsDays() throws {
        let (logs, starts) = history(firstStart: .d("2026-08-01"), cycleLengths: [28, 28])
        // Only the first two days of the current period are logged so far.
        let current = logs.filter { $0.day < starts[2].adding(days: 2) }
        let today = starts[2].adding(days: 1)
        let forecast = predictor.forecast(logs: current, today: today)
        let snapshot = WidgetSnapshot(forecast: forecast, showsDetails: true)
        #expect(snapshot.status(on: today) == .period(day: 2))
        #expect(snapshot.status(on: today.adding(days: 1)) == .period(day: 3))
        #expect(snapshot.periodEnd == forecast.ongoingPeriodRemaining?.upperBound)
        // After the predicted end, it counts down to the next period again.
        let afterPeriod = try #require(snapshot.periodEnd).adding(days: 1)
        guard case .upcoming = snapshot.status(on: afterPeriod) else {
            Issue.record("Expected a countdown after the period, got \(snapshot.status(on: afterPeriod))")
            return
        }
    }

    @Test func aLatePeriodKeepsCountingLate() {
        let today = CalendarDay.d("2026-11-23")
        let forecast = predictor.forecast(logs: [], today: today, lastPeriodStartHint: hint)
        #expect(forecast.status.phase == .late)
        let snapshot = WidgetSnapshot(forecast: forecast, showsDetails: true)
        #expect(snapshot.expectedPeriodStart == .d("2026-11-19"))
        #expect(snapshot.status(on: today) == .late(days: 4, cycleDay: 33))
        #expect(snapshot.status(on: today.adding(days: 1)) == .late(days: 5, cycleDay: 34))
    }

    @Test(arguments: 0..<70)
    func saysWhatTodaySays(offset: Int) {
        let (logs, starts) = history(firstStart: .d("2026-06-01"), cycleLengths: [27, 30, 29])
        let today = starts[3].adding(days: offset - 5)
        let forecast = predictor.forecast(logs: logs, today: today)
        let snapshot = WidgetSnapshot(forecast: forecast, showsDetails: true)
        #expect(snapshot.status(on: today) == todayStatus(forecast))
    }

    @Test(arguments: 0..<45)
    func laterDaysMatchAForecastMadeThatDay(offset: Int) {
        // With nothing new logged, the widget's later days agree with the app on those days.
        let made = CalendarDay.d("2026-10-25")
        let snapshot = WidgetSnapshot(forecast: predictor.forecast(logs: [], today: made, lastPeriodStartHint: hint), showsDetails: true)
        let day = made.adding(days: offset)
        let thatDay = predictor.forecast(logs: [], today: day, lastPeriodStartHint: hint)
        #expect(snapshot.status(on: day) == todayStatus(thatDay))
    }

    @Test func storesNoMoreThanTheDatesItNeeds() throws {
        let snapshot = WidgetSnapshot(
            day: .d("2026-11-01"), cycleStart: .d("2026-10-22"), periodEnd: nil,
            expectedPeriodStart: .d("2026-11-19"), showsDetails: false
        )
        let json = try #require(String(data: snapshot.encoded(), encoding: .utf8))
        #expect(json == #"{"cycleStart":"2026-10-22","day":"2026-11-01","expectedPeriodStart":"2026-11-19","showsDetails":false,"version":1}"#)
        #expect(WidgetSnapshot.decode(try snapshot.encoded()) == snapshot)
    }

    @Test func ignoresMissingBrokenAndNewerData() throws {
        #expect(WidgetSnapshot.decode(nil) == nil)
        #expect(WidgetSnapshot.decode(Data("nope".utf8)) == nil)
        var newer = WidgetSnapshot(day: .d("2026-11-01"), cycleStart: nil, periodEnd: nil, expectedPeriodStart: nil, showsDetails: true)
        newer.version = WidgetSnapshot.currentVersion + 1
        #expect(WidgetSnapshot.decode(try newer.encoded()) == nil)
    }

    @Test func detailsAreHiddenByDefaultOnlyWithTheAppLock() {
        #expect(WidgetSnapshot.showsDetails(choice: nil, appLockEnabled: false))
        #expect(!WidgetSnapshot.showsDetails(choice: nil, appLockEnabled: true))
        #expect(WidgetSnapshot.showsDetails(choice: true, appLockEnabled: true))
        #expect(!WidgetSnapshot.showsDetails(choice: false, appLockEnabled: false))
    }

    @Test func aTimelineHasOneEntryPerDay() {
        let snapshot = WidgetSnapshot(day: .d("2026-11-01"), cycleStart: nil, periodEnd: nil, expectedPeriodStart: nil, showsDetails: true)
        #expect(snapshot.timelineDays(from: .d("2026-11-30"), count: 3) == [.d("2026-11-30"), .d("2026-12-01"), .d("2026-12-02")])
    }
}
