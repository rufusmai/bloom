import SwiftData
import SwiftUI
import UIKit
import BloomKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.cycleState) private var cycle
    @Environment(AppLockController.self) private var appLock

    @AppStorage(SettingsKey.typicalCycleLength) private var typicalCycleLength = 28
    @AppStorage(SettingsKey.typicalPeriodLength) private var typicalPeriodLength = 5
    @AppStorage(SettingsKey.lastPeriodStartHint) private var lastPeriodStartHint = ""
    @AppStorage(SettingsKey.periodReminderEnabled) private var reminderEnabled = false
    @AppStorage(SettingsKey.periodReminderDaysAhead) private var reminderDaysAhead = PeriodReminderSettings.defaultDaysAhead
    @AppStorage(SettingsKey.periodReminderMinuteOfDay) private var reminderMinuteOfDay = PeriodReminderSettings.defaultMinuteOfDay
    @AppStorage(SettingsKey.periodReminderMentionsPeriod) private var reminderMentionsPeriod = false
    @AppStorage(SettingsKey.healthWriteEnabled) private var healthWriteEnabled = false
    @AppStorage(SettingsKey.healthWriteError) private var healthWriteError = ""

    @State private var exportDocument: ExportDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    /// A read import file, waiting for the user to confirm how to handle it.
    @State private var pendingImport: ImportPlan?
    @State private var importResult: String?
    /// Health's logs, read after the user tapped "Import from Apple Health" and waiting
    /// for them to confirm how to handle overlaps.
    @State private var pendingHealthImport: ImportPlan?
    @State private var isReadingHealth = false
    @State private var confirmsDeletion = false
    @State private var errorMessage: String?
    /// Notifications for bloom are turned off in the Settings app.
    @State private var notificationsDenied = false
    /// The user did not allow bloom to write any type to Apple Health.
    @State private var healthWriteDenied = false

    private var store: DayLogStore { DayLogStore(context: modelContext) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $typicalCycleLength, in: 18...45) {
                        LabeledContent("Cycle length") {
                            Text("\(typicalCycleLength) days")
                        }
                    }
                    Stepper(value: $typicalPeriodLength, in: 2...10) {
                        LabeledContent("Period length") {
                            Text("\(typicalPeriodLength) days")
                        }
                    }
                } header: {
                    Text("Your cycle")
                } footer: {
                    Text("bloom starts with these values and replaces them step by step with what it learns from your logs.")
                }

                reminderSection

                privacySection

                healthSection

                Section {
                    Button("Export data (JSON)", systemImage: "square.and.arrow.up") {
                        export()
                    }
                    // An export without a single logged day would be an empty file.
                    .disabled(hasNoLogs)
                    Button("Import data (JSON)", systemImage: "square.and.arrow.down") {
                        isImporting = true
                    }
                    Button("Delete all data", systemImage: "trash", role: .destructive) {
                        confirmsDeletion = true
                    }
                } header: {
                    Text("Your data")
                } footer: {
                    if hasNoLogs {
                        Text("There is nothing to export yet. Log a day first, or import an export from your previous iPhone.")
                    }
                }

                Section("About") {
                    Text("bloom is not a contraceptive and does not replace medical advice. Predictions are estimates and can be wrong.")
                        .font(.subheadline)
                    if let url = URL(string: "https://github.com/rufusmai/bloom") {
                        Link(destination: url) {
                            Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                    LabeledContent("Version", value: appVersion)
                }

                #if DEBUG
                Section("Developer") {
                    Button("Load sample data", systemImage: "wand.and.stars") {
                        loadSampleData()
                    }
                }
                #endif
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "bloom-export-\(cycle.today.isoString)"
            ) { result in
                if case .failure(let error) = result {
                    errorMessage = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    prepareImport(from: url)
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog(
                "Import data?",
                isPresented: showsImportDialog,
                titleVisibility: .visible,
                presenting: pendingImport
            ) { plan in
                if plan.overlappingDays.isEmpty {
                    Button("Import") { runImport(plan, strategy: .keepExisting) }
                } else {
                    // The safe choice comes first: nothing on this iPhone changes.
                    Button("Keep my existing logs") { runImport(plan, strategy: .keepExisting) }
                    Button("Use the file's logs") { runImport(plan, strategy: .replaceExisting) }
                }
            } message: { plan in
                Text(importDescription(plan))
            }
            .alert("Import finished", isPresented: showsImportResult) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importResult ?? "")
            }
            .confirmationDialog("Delete all data?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Delete all data", role: .destructive) {
                    deleteAll()
                }
            } message: {
                if healthWriteEnabled {
                    Text("This permanently deletes all logged days from this device and bloom's entries in Apple Health. It cannot be undone.")
                } else {
                    Text("This permanently deletes all logged days from this device. It cannot be undone.")
                }
            }
            .alert("Something went wrong", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .task {
                notificationsDenied = await PeriodReminderScheduler.isDenied()
            }
            .onChange(of: reminderEnabled) { _, isEnabled in
                // Permission is asked for only here, when the user switches reminders on.
                guard isEnabled else { return }
                Task {
                    let allowed = await PeriodReminderScheduler.requestAuthorization()
                    notificationsDenied = !allowed
                    if allowed {
                        // RootView already tried when the toggle flipped, before permission
                        // existed; schedule now so the reminder doesn't wait for the next app start.
                        await PeriodReminderScheduler.update(forecast: cycle.forecast, settings: reminderSettings)
                    } else {
                        reminderEnabled = false
                    }
                }
            }
        }
    }

    // MARK: - Privacy

    private var privacySection: some View {
        Section {
            Toggle(isOn: appLockEnabled) {
                Text(appLock.method.toggleTitle)
            }
            // Without a device passcode the lock can only be turned off.
            .disabled(appLock.isAuthenticating || (appLock.method == .unavailable && !appLock.isEnabled))
            Label("All data stays on this device. bloom has no account, no cloud and no analytics.", systemImage: "lock.shield")
        } header: {
            Text("Privacy")
        } footer: {
            Text(appLock.method.explanation)
        }
        .task {
            appLock.refreshMethod()
        }
    }

    /// Changes only after Face ID or the passcode succeeded.
    private var appLockEnabled: Binding<Bool> {
        Binding(
            get: { appLock.isEnabled },
            set: { enabled in
                Task { await appLock.setEnabled(enabled) }
            }
        )
    }

    // MARK: - Apple Health

    private var healthSection: some View {
        Section {
            if HealthWriter.isAvailable {
                Toggle("Write to Apple Health", isOn: $healthWriteEnabled)
                Button("Import from Apple Health", systemImage: "heart.text.square") {
                    importFromHealth()
                }
                .disabled(isReadingHealth)
            }
        } header: {
            Text("Apple Health")
        } footer: {
            healthFooter
        }
        // Here rather than in body, whose modifier chain is already long for the type checker.
        .confirmationDialog(
            "Import from Apple Health?",
            isPresented: showsHealthImportDialog,
            titleVisibility: .visible,
            presenting: pendingHealthImport
        ) { plan in
            if plan.overlappingDays.isEmpty {
                Button("Import") { runImport(plan, strategy: .keepExisting, source: .health) }
            } else {
                // The safe choice comes first: nothing on this iPhone changes.
                Button("Keep my existing logs") { runImport(plan, strategy: .keepExisting, source: .health) }
                Button("Use Health's logs") { runImport(plan, strategy: .replaceExisting, source: .health) }
            }
        } message: { plan in
            Text(healthImportDescription(plan))
        }
        .onChange(of: healthWriteEnabled) { _, isEnabled in
            guard isEnabled else {
                healthWriteError = ""
                return
            }
            // Health's permission sheet appears only here, when the user turns writing on.
            Task {
                do {
                    let writable = try await HealthWriter.requestAuthorization()
                    healthWriteDenied = writable == 0
                    if writable == 0 {
                        healthWriteEnabled = false
                    } else {
                        // RootView already tried before permission existed; write everything now.
                        HealthWriteQueue.shared.sync(logs: Array(cycle.logsByDay.values))
                    }
                } catch {
                    healthWriteEnabled = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    @ViewBuilder
    private var healthFooter: some View {
        if !HealthWriter.isAvailable {
            Text("Apple Health is not available on this device.")
        } else if healthWriteDenied {
            Text("bloom may not write to Apple Health. Allow it in the Health app: tap your profile picture, then Apps, then bloom.")
        } else if healthWriteEnabled, !healthWriteError.isEmpty {
            Text("The last update of Apple Health failed: \(healthWriteError)")
        } else {
            Text("bloom writes your periods, spotting, symptoms, discharge and sexual activity to Apple Health and updates them whenever you change a day. Notes stay in bloom. Health shares the data with iCloud only if you turned that on for Health.")
        }
    }

    // MARK: - Reminder

    private var reminderSettings: PeriodReminderSettings {
        PeriodReminderSettings(
            isEnabled: reminderEnabled,
            daysAhead: reminderDaysAhead,
            minuteOfDay: reminderMinuteOfDay,
            mentionsPeriod: reminderMentionsPeriod
        )
    }

    private var reminderSection: some View {
        Section {
            Toggle("Remind me before my period", isOn: $reminderEnabled)
            if reminderEnabled {
                Picker("When", selection: $reminderDaysAhead) {
                    ForEach(PeriodReminderSettings.daysAheadRange, id: \.self) { days in
                        Text("\(days) days before").tag(days)
                    }
                }
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                Toggle(isOn: $reminderMentionsPeriod) {
                    Text("Mention the period")
                    Text("When this is off, the notification only says “A reminder you set in bloom”, so your lock screen shows nothing about your cycle.")
                }
            }
            if notificationsDenied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                Link(destination: url) {
                    Label("Allow notifications in Settings", systemImage: "gear")
                }
            }
        } header: {
            Text("Reminder")
        } footer: {
            reminderFooter
        }
    }

    @ViewBuilder
    private var reminderFooter: some View {
        if notificationsDenied {
            Text("Notifications for bloom are turned off. Allow them in the Settings app under Notifications to get reminders.")
        } else if !reminderEnabled {
            Text("A notification on this iPhone, a few days before your period is expected. It is planned on the device; nothing is sent anywhere.")
        } else if let reminder = reminderSettings.nextReminder(in: cycle.forecast, now: .now) {
            Text("Next reminder: \(reminderSettings.date(of: reminder).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))")
        } else if cycle.forecast.status.phase == .late {
            Text("There is no reminder while your period is late. Once you log it, bloom plans the next one.")
        } else {
            Text("bloom can plan a reminder once it predicts your period. Log your last period in the calendar.")
        }
    }

    /// The reminder time as a date today, for the time picker.
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                let start = Calendar.current.startOfDay(for: .now)
                return Calendar.current.date(
                    bySettingHour: reminderMinuteOfDay / 60, minute: reminderMinuteOfDay % 60, second: 0, of: start
                ) ?? start
            },
            set: { date in
                let time = Calendar.current.dateComponents([.hour, .minute], from: date)
                reminderMinuteOfDay = (time.hour ?? 0) * 60 + (time.minute ?? 0)
            }
        )
    }

    private var hasNoLogs: Bool { cycle.logsByDay.isEmpty }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    private var showsError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func export() {
        do {
            exportDocument = try ExportDocument(logs: store.allLogs())
            isExporting = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Import

    private var showsImportDialog: Binding<Bool> {
        Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })
    }

    private var showsImportResult: Binding<Bool> {
        Binding(get: { importResult != nil }, set: { if !$0 { importResult = nil } })
    }

    /// Reads and checks the file. Nothing is written until the user confirms.
    private func prepareImport(from url: URL) {
        do {
            let export = try BloomExport.read(from: url)
            let plan = try ImportPlan(existing: store.allLogs(), imported: export.days)
            if plan.isEmpty {
                errorMessage = String(localized: "This export contains no logged days. Nothing was imported.")
            } else {
                pendingImport = plan
            }
        } catch let error as BloomImportError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runImport(_ plan: ImportPlan, strategy: ImportStrategy, source: ImportSource = .file) {
        do {
            try store.importLogs(plan.logsToWrite(strategy))
            importResult = importSummary(plan.summary(strategy), source: source)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Import from Apple Health

    private var showsHealthImportDialog: Binding<Bool> {
        Binding(get: { pendingHealthImport != nil }, set: { if !$0 { pendingHealthImport = nil } })
    }

    /// Asks Health for read permission, reads it once and shows what the import would do.
    /// Nothing is written until the user confirms.
    private func importFromHealth() {
        isReadingHealth = true
        Task {
            defer { isReadingHealth = false }
            do {
                let plan = try await HealthReader.prepareImport(store: store)
                if plan.isEmpty {
                    importResult = String(localized: "Apple Health has no cycle data that bloom can import. If you expected some, check in the Health app that bloom may read it: tap your profile picture, then Apps, then bloom.")
                } else {
                    pendingHealthImport = plan
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// e.g. "Apple Health has 142 days from 3 Mar 2025 to 12 Nov 2026. 5 of them already have a log on this iPhone."
    private func healthImportDescription(_ plan: ImportPlan) -> String {
        guard let first = plan.firstDay, let last = plan.lastDay else { return "" }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        let days = String(localized: "\(plan.importedLogs.count) days")
        var lines = [
            String(localized: "Apple Health has \(days) from \(first.formatted(style)) to \(last.formatted(style))."),
        ]
        if !plan.overlappingDays.isEmpty {
            lines.append(String(localized: "\(plan.overlappingDays.count) of them already have a log on this iPhone. Which should bloom keep?"))
        }
        return lines.joined(separator: " ")
    }

    /// e.g. "The file has 142 days from 3 Mar 2025 to 12 Nov 2026. 5 of them already have a log on this iPhone."
    private func importDescription(_ plan: ImportPlan) -> String {
        guard let first = plan.firstDay, let last = plan.lastDay else { return "" }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        // The count reuses the plural "%lld days", so this sentence needs no plural of its own.
        let days = String(localized: "\(plan.importedLogs.count) days")
        var lines = [
            String(localized: "The file has \(days) from \(first.formatted(style)) to \(last.formatted(style))."),
        ]
        if !plan.overlappingDays.isEmpty {
            lines.append(String(localized: "\(plan.overlappingDays.count) of them already have a log on this iPhone. Which should bloom keep?"))
        }
        return lines.joined(separator: " ")
    }

    private func importSummary(_ summary: ImportSummary, source: ImportSource) -> String {
        var lines: [String] = []
        if summary.added > 0 {
            lines.append(String(localized: "\(summary.added) days added."))
        }
        if summary.replaced > 0 {
            switch source {
            case .file:
                lines.append(String(localized: "\(summary.replaced) days replaced with the file's logs."))
            case .health:
                lines.append(String(localized: "\(summary.replaced) days replaced with Health's logs."))
            }
        }
        if summary.kept > 0 {
            lines.append(String(localized: "\(summary.kept) days kept as they were."))
        }
        return lines.joined(separator: " ")
    }

    private func deleteAll() {
        do {
            try store.deleteAll()
            lastPeriodStartHint = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if DEBUG
    private func loadSampleData() {
        do {
            for log in PreviewData.sampleLogs(today: cycle.today) {
                try store.save(log)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif
}

#Preview {
    SettingsView()
        .modelContainer(PreviewData.container)
        .environment(AppLockController())
}

/// Where imported logs come from; only the wording of the summary differs.
private enum ImportSource {
    case file
    case health
}
