import Foundation

/// What a Health sample from another source says, as the app read it from HealthKit.
/// Platform-independent, so the decisions about what bloom keeps are tested here.
public enum HealthReadingValue: Hashable, Sendable {
    /// Menstrual flow. `nil` is Health's "unspecified".
    case flow(FlowIntensity?)
    /// Menstrual flow "none": the user logged that there was no bleeding.
    case noFlow
    /// Spotting, or a symptom or mood changes that are present (any severity).
    case present
    /// A symptom or mood changes logged as "not present".
    case notPresent
    /// Appetite changes; only "increased" has a bloom equivalent (cravings).
    case appetite(increased: Bool)
    case cervicalMucus(DischargeType)
    /// `nil` when the sample doesn't say whether protection was used.
    case sexualActivity(protectionUsed: Bool?)
}

/// One sample read from Apple Health.
public struct HealthReading: Hashable, Sendable {
    public let category: HealthCategory
    public let day: CalendarDay
    public let value: HealthReadingValue
    /// The HealthKit sample's UUID. A sexual activity keeps it as its id, so importing the
    /// same sample twice gives the same log.
    public let id: UUID

    public init(category: HealthCategory, day: CalendarDay, value: HealthReadingValue, id: UUID) {
        self.category = category
        self.day = day
        self.value = value
        self.id = id
    }
}

extension Symptom {
    /// The bloom symptom a Health category is read as; `nil` for categories that aren't symptoms.
    /// The reverse of `HealthCategory.init(_: Symptom)`.
    public init?(_ category: HealthCategory) {
        guard let symptom = Symptom.allCases.first(where: { HealthCategory($0) == category }) else { return nil }
        self = symptom
    }
}

extension DischargeType {
    /// How strongly a discharge type points to the fertile window, lowest first. When Health
    /// has several values for one day, the import keeps the most fertile one, so a fertility
    /// sign is never hidden.
    var fertilityRank: Int {
        switch self {
        case .dry: 0
        case .sticky: 1
        case .creamy: 2
        case .watery: 3
        case .eggWhite: 4
        case .unusual: -1
        }
    }
}

/// Turns samples read from Apple Health into day logs.
public enum HealthImport {
    /// Health's "unspecified" flow is read as medium: it is a period day of unknown strength.
    public static let unspecifiedFlow: FlowIntensity = .medium

    /// One log per day that has anything bloom knows, sorted by day.
    ///
    /// Several samples on one day are merged: the strongest flow wins, spotting counts only on
    /// a day without flow, symptoms are combined, the most fertile discharge wins and every
    /// sexual activity is kept. Values bloom has no equivalent for are skipped ("none" flow,
    /// "not present" symptoms, appetite changes other than "increased", and sexual activity
    /// that doesn't say whether protection was used).
    ///
    /// - Parameter existing: the logs on the device. Health has no notes, so an imported day
    ///   keeps the note of the existing log; replacing a day never deletes its note.
    public static func logs(from readings: [HealthReading], existing: [DayLog] = []) -> [DayLog] {
        let notes = Dictionary(existing.map { ($0.day, $0.note) }, uniquingKeysWith: { first, _ in first })
        var logs: [CalendarDay: DayLog] = [:]
        var spottingDays: Set<CalendarDay> = []
        var activities: [CalendarDay: [SexualActivity]] = [:]

        for reading in readings {
            var log = logs[reading.day] ?? DayLog(day: reading.day)
            switch (reading.category, reading.value) {
            case (.menstrualFlow, .flow(let flow)):
                let flow = flow ?? unspecifiedFlow
                if flow == .spotting {
                    spottingDays.insert(reading.day)
                } else {
                    log.flow = max(log.flow ?? flow, flow)
                }
            case (.intermenstrualBleeding, .present):
                spottingDays.insert(reading.day)
            case (.appetiteChanges, .appetite(increased: true)):
                log.symptoms.insert(.cravings)
            case (.cervicalMucusQuality, .cervicalMucus(let discharge)):
                if discharge.fertilityRank > (log.discharge?.fertilityRank ?? -1) {
                    log.discharge = discharge
                }
            case (.sexualActivity, .sexualActivity(.some(let protectionUsed))):
                activities[reading.day, default: []].append(
                    SexualActivity(id: reading.id, protection: protectionUsed ? .protected : .unprotected)
                )
            case (let category, .present):
                guard let symptom = Symptom(category), symptom != .cravings else { continue }
                log.symptoms.insert(symptom)
            default:
                continue
            }
            logs[reading.day] = log
        }

        for day in spottingDays where logs[day]?.flow == nil {
            logs[day, default: DayLog(day: day)].flow = .spotting
        }
        for (day, dayActivities) in activities {
            logs[day, default: DayLog(day: day)].sexualActivities = dayActivities.sorted { $0.id.uuidString < $1.id.uuidString }
        }

        return logs.values
            .filter { !$0.isEmpty }
            .map { log in
                var log = log
                log.note = notes[log.day] ?? ""
                return log
            }
            .sorted { $0.day < $1.day }
    }
}
