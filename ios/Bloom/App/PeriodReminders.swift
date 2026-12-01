import Foundation
import UserNotifications
import BloomKit

/// The period reminder as chosen in Settings. Off by default; stored with `@AppStorage`.
struct PeriodReminderSettings: Hashable, Sendable {
    var isEnabled: Bool
    /// Days before the predicted start, 1…3.
    var daysAhead: Int
    /// Time of day, in minutes after midnight.
    var minuteOfDay: Int
    /// Whether the notification says "period". Off: it only says "A reminder you set in bloom",
    /// so a lock screen reveals nothing about the cycle.
    var mentionsPeriod: Bool

    static let daysAheadRange = 1...3
    static let defaultDaysAhead = 2
    static let defaultMinuteOfDay = 8 * 60

    /// The first day a reminder at `minuteOfDay` can still go out: today, or tomorrow once
    /// today's reminder time has passed.
    func earliestDay(now: Date, calendar: Calendar = .current) -> CalendarDay {
        let today = CalendarDay(now, timeZone: calendar.timeZone)
        let time = calendar.dateComponents([.hour, .minute], from: now)
        let minuteNow = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        return minuteNow < minuteOfDay ? today : today.adding(days: 1)
    }

    /// The reminder that is due next, if any.
    func nextReminder(in forecast: CycleForecast, now: Date) -> PeriodReminder? {
        guard isEnabled else { return nil }
        return forecast.periodReminder(daysAhead: daysAhead, notBefore: earliestDay(now: now))
    }

    /// When `reminder` goes out, in the current time zone.
    func date(of reminder: PeriodReminder, calendar: Calendar = .current) -> Date {
        let start = reminder.day.date(in: calendar.timeZone)
        return calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: start) ?? start
    }

    /// The notification's text.
    func body(for reminder: PeriodReminder) -> String {
        guard mentionsPeriod else {
            return String(localized: "A reminder you set in bloom.")
        }
        switch reminder.daysAhead {
        case ...0: return String(localized: "Your period is expected today.")
        case 1: return String(localized: "Your period is expected tomorrow.")
        case let days: return String(localized: "Your period is expected in \(days) days.")
        }
    }
}

/// Schedules the period reminder as a local notification. Nothing leaves the device: no server,
/// no push token. At most one reminder is pending at a time.
enum PeriodReminderScheduler {
    static let identifier = "period-reminder"

    /// Replaces the pending reminder with the one `settings` and `forecast` call for, or removes
    /// it. Never asks for permission; that happens only when the user switches reminders on.
    static func update(forecast: CycleForecast, settings: PeriodReminderSettings, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        guard let reminder = settings.nextReminder(in: forecast, now: now),
              await isAllowed(),
              // A newer update (changed settings or prediction) has taken over.
              !Task.isCancelled
        else { return }

        let content = UNMutableNotificationContent()
        content.title = "bloom"
        content.body = settings.body(for: reminder)
        content.sound = .default

        let components = DateComponents(
            year: reminder.day.year,
            month: reminder.day.month,
            day: reminder.day.day,
            hour: settings.minuteOfDay / 60,
            minute: settings.minuteOfDay % 60
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        // A failed add leaves no reminder; the next change or app start tries again.
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    /// Asks for permission to notify (iOS asks only once). Returns whether reminders can be shown.
    static func requestAuthorization() async -> Bool {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return granted ?? false
    }

    /// Whether bloom may show notifications.
    static func isAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// Whether notifications for bloom are turned off in the Settings app.
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}
