import Foundation

/// A reminder some days before a predicted period, on the day the app should notify.
public struct PeriodReminder: Hashable, Sendable {
    /// The day to remind on.
    public let day: CalendarDay
    /// The predicted period start the reminder is for.
    public let periodStart: CalendarDay

    public init(day: CalendarDay, periodStart: CalendarDay) {
        self.day = day
        self.periodStart = periodStart
    }

    /// Days from the reminder to the predicted start.
    public var daysAhead: Int { periodStart.days(since: day) }
}

extension CycleForecast {
    /// The next reminder `daysAhead` days before a predicted period start, on `notBefore` or
    /// later. When the next period's reminder day has already passed, the reminder is for the
    /// period after it.
    ///
    /// `nil` without a prediction, and while the period is late: the predicted start then moves
    /// every day, so a reminder "in two days" would be wrong. Logging the period plans the next.
    ///
    /// - Parameters:
    ///   - daysAhead: Days before the predicted start, at least 0.
    ///   - notBefore: The first day a reminder can still go out, usually `today`, or the day
    ///     after when today's reminder time has passed.
    public func periodReminder(daysAhead: Int, notBefore: CalendarDay) -> PeriodReminder? {
        guard status.phase != .late else { return nil }
        let offset = max(0, daysAhead)
        return upcoming.lazy
            .map { PeriodReminder(day: $0.periodStart.adding(days: -offset), periodStart: $0.periodStart) }
            .first { $0.day >= notBefore }
    }
}
