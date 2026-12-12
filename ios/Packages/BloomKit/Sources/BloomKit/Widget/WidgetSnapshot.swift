import Foundation

/// What bloom's widgets show, as the app hands it to them through the App Group.
///
/// Deliberately tiny: the start of the current cycle, the end of a running period and the expected
/// next start. No logs, no symptoms, no history. The widgets never open the SwiftData store; they
/// only read this and work out each day's text with `status(on:)`, so the text stays right on the
/// days after the app was last opened.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    /// The format of the stored JSON. A widget ignores a snapshot from a newer version.
    public var version: Int
    /// The day the app made the snapshot.
    public var day: CalendarDay
    /// Start of the current cycle. `nil` while bloom knows of no period.
    public var cycleStart: CalendarDay?
    /// Last predicted day of a period that is running on `day`. `nil` when none is.
    public var periodEnd: CalendarDay?
    /// The day the next period is expected. While it is late, this is the day it was expected,
    /// which lies before `day`.
    public var expectedPeriodStart: CalendarDay?
    /// Whether the widgets show the cycle at all. Off: they show only bloom's icon.
    public var showsDetails: Bool

    public init(
        day: CalendarDay,
        cycleStart: CalendarDay?,
        periodEnd: CalendarDay?,
        expectedPeriodStart: CalendarDay?,
        showsDetails: Bool
    ) {
        self.version = Self.currentVersion
        self.day = day
        self.cycleStart = cycleStart
        self.periodEnd = periodEnd
        self.expectedPeriodStart = expectedPeriodStart
        self.showsDetails = showsDetails
    }

    /// The snapshot of `forecast`, the same prediction the Today screen shows.
    public init(forecast: CycleForecast, showsDetails: Bool) {
        let status = forecast.status
        guard status.phase != .unknown, let cycleStart = forecast.currentCycleStart else {
            self.init(day: forecast.today, cycleStart: nil, periodEnd: nil, expectedPeriodStart: nil, showsDetails: showsDetails)
            return
        }
        // During a period that runs longer than predicted, the forecast has no remaining days;
        // it still counts as a period today.
        let periodEnd = status.phase == .menstruation
            ? forecast.ongoingPeriodRemaining?.upperBound ?? forecast.today
            : nil
        // While the period is late, the forecast moves the next start to today; the widget needs
        // the day it was expected, to count the days it is late on the following days.
        let expected = forecast.nextPeriod.map { $0.periodStart.adding(days: -status.daysLate) }
        self.init(
            day: forecast.today,
            cycleStart: cycleStart,
            periodEnd: periodEnd,
            expectedPeriodStart: expected,
            showsDetails: showsDetails
        )
    }

    /// What the widget says on `day`, as the Today screen would if nothing new is logged.
    /// Days before the snapshot's own day get the snapshot's day.
    public func status(on day: CalendarDay) -> WidgetStatus {
        let day = max(day, self.day)
        guard let cycleStart else { return .noData }
        let cycleDay = day.days(since: cycleStart) + 1
        if let periodEnd, day <= periodEnd {
            return .period(day: cycleDay)
        }
        guard let expectedPeriodStart else { return .noData }
        if day <= expectedPeriodStart {
            return .upcoming(daysUntil: expectedPeriodStart.days(since: day), cycleDay: cycleDay)
        }
        return .late(days: day.days(since: expectedPeriodStart), cycleDay: cycleDay)
    }

    /// The days a widget timeline needs an entry for, from `from` on: one per day, because the
    /// text changes every day.
    public func timelineDays(from: CalendarDay, count: Int = 7) -> [CalendarDay] {
        (0..<max(1, count)).map { from.adding(days: $0) }
    }

    /// Whether the widgets show the cycle. Until the user picks, they do, unless the app lock is
    /// on: someone who hides bloom behind Face ID does not want the cycle on the lock screen.
    public static func showsDetails(choice: Bool?, appLockEnabled: Bool) -> Bool {
        choice ?? !appLockEnabled
    }

    // MARK: - Storage

    /// The JSON stored in the App Group.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a stored snapshot. `nil` for missing, broken or newer data, so a widget never shows
    /// something it misunderstands.
    public static func decode(_ data: Data?) -> WidgetSnapshot? {
        guard let data, let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              snapshot.version <= currentVersion
        else { return nil }
        return snapshot
    }
}

/// What a widget shows on one day.
public enum WidgetStatus: Hashable, Sendable {
    /// No period is known yet.
    case noData
    /// Day `day` of a running period (which is also the cycle day).
    case period(day: Int)
    /// The next period is expected in `daysUntil` days (0 = today).
    case upcoming(daysUntil: Int, cycleDay: Int)
    /// The period is `days` days later than expected.
    case late(days: Int, cycleDay: Int)
}
