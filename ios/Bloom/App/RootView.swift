import Combine
import SwiftData
import SwiftUI
import BloomKit

enum AppTab: Hashable {
    case today
    case calendar
    case history
}

struct RootView: View {
    @Query(sort: \DayEntry.day) private var entries: [DayEntry]

    @AppStorage(SettingsKey.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(SettingsKey.typicalCycleLength) private var typicalCycleLength = 28
    @AppStorage(SettingsKey.typicalPeriodLength) private var typicalPeriodLength = 5
    @AppStorage(SettingsKey.lastPeriodStartHint) private var lastPeriodStartHint = ""
    @AppStorage(SettingsKey.periodReminderEnabled) private var reminderEnabled = false
    @AppStorage(SettingsKey.periodReminderDaysAhead) private var reminderDaysAhead = PeriodReminderSettings.defaultDaysAhead
    @AppStorage(SettingsKey.periodReminderMinuteOfDay) private var reminderMinuteOfDay = PeriodReminderSettings.defaultMinuteOfDay
    @AppStorage(SettingsKey.periodReminderMentionsPeriod) private var reminderMentionsPeriod = false
    @AppStorage(SettingsKey.healthWriteEnabled) private var healthWriteEnabled = false
    @AppStorage(SettingsKey.widgetShowsDetails) private var widgetShowsDetails: Bool?
    @AppStorage(SettingsKey.appLockEnabled) private var appLockEnabled = false

    @State private var today = CalendarDay.today()
    @State private var selection = AppTab.today
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let state = cycleState
        TabView(selection: $selection) {
            Tab("Today", systemImage: "camera.macro", value: AppTab.today) {
                TodayView()
            }
            Tab("Calendar", systemImage: "calendar", value: AppTab.calendar) {
                CalendarView()
            }
            Tab("History", systemImage: "chart.bar.xaxis", value: AppTab.history) {
                HistoryView()
            }
        }
        .tint(BloomColor.accent)
        .environment(\.cycleState, state)
        .fullScreenCover(isPresented: showsOnboarding) {
            OnboardingView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = .today() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            today = .today()
        }
        // Moves the one pending reminder whenever the prediction or the reminder settings change,
        // and on every app start.
        .task(id: ReminderPlan(settings: reminderSettings, forecast: state.forecast)) {
            await PeriodReminderScheduler.update(forecast: state.forecast, settings: reminderSettings)
        }
        // Writes changed days to Apple Health, and checks once on every app start.
        .task(id: HealthWritePlan(isEnabled: healthWriteEnabled, logsByDay: state.logsByDay)) {
            guard healthWriteEnabled, HealthWriter.isAvailable else { return }
            // Waits a moment, so a few quick edits are written in one go.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            HealthWriteQueue.shared.sync(logs: Array(state.logsByDay.values))
        }
        // Hands the widgets the same prediction Today shows, on every change and app start.
        .task(id: widgetSnapshot(for: state.forecast)) {
            WidgetSync.update(widgetSnapshot(for: state.forecast))
        }
    }

    private func widgetSnapshot(for forecast: CycleForecast) -> WidgetSnapshot {
        WidgetSnapshot(
            forecast: forecast,
            showsDetails: WidgetSnapshot.showsDetails(choice: widgetShowsDetails, appLockEnabled: appLockEnabled)
        )
    }

    private var reminderSettings: PeriodReminderSettings {
        PeriodReminderSettings(
            isEnabled: reminderEnabled,
            daysAhead: reminderDaysAhead,
            minuteOfDay: reminderMinuteOfDay,
            mentionsPeriod: reminderMentionsPeriod
        )
    }

    private var cycleState: CycleState {
        CycleState(
            logs: entries.compactMap(\.dayLog),
            today: today,
            priors: CyclePriors(
                cycleLength: Double(typicalCycleLength),
                periodLength: Double(typicalPeriodLength)
            ),
            lastPeriodStartHint: CalendarDay(lastPeriodStartHint)
        )
    }

    private var showsOnboarding: Binding<Bool> {
        Binding(
            get: { !hasCompletedOnboarding },
            set: { isPresented in hasCompletedOnboarding = !isPresented }
        )
    }
}

/// What bloom's samples in Apple Health depend on.
private struct HealthWritePlan: Hashable {
    let isEnabled: Bool
    let logsByDay: [CalendarDay: DayLog]
}

/// What the pending reminder depends on.
private struct ReminderPlan: Hashable {
    let settings: PeriodReminderSettings
    let today: CalendarDay
    let phase: CyclePhase
    let upcomingStarts: [CalendarDay]

    init(settings: PeriodReminderSettings, forecast: CycleForecast) {
        self.settings = settings
        self.today = forecast.today
        self.phase = forecast.status.phase
        self.upcomingStarts = forecast.upcoming.map(\.periodStart)
    }
}

#Preview {
    RootView()
        .modelContainer(PreviewData.container)
        .environment(AppLockController())
}
