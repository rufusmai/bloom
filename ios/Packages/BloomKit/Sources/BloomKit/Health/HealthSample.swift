import Foundation

/// The Apple Health category types bloom writes. Platform-independent names for
/// `HKCategoryTypeIdentifier`s; the app maps them to HealthKit.
public enum HealthCategory: String, Hashable, Sendable, CaseIterable {
    case menstrualFlow
    /// Health's "Spotting".
    case intermenstrualBleeding
    case abdominalCramps
    case headache
    case bloating
    case lowerBackPain
    case acne
    case fatigue
    case nausea
    case breastPain
    case moodChanges
    case appetiteChanges
    case cervicalMucusQuality
    case sexualActivity

    /// The Health category a symptom is written to.
    public init(_ symptom: Symptom) {
        switch symptom {
        case .breastTenderness: self = .breastPain
        case .cramps: self = .abdominalCramps
        case .headache: self = .headache
        case .bloating: self = .bloating
        case .backPain: self = .lowerBackPain
        case .acne: self = .acne
        case .fatigue: self = .fatigue
        case .moodSwings: self = .moodChanges
        case .nausea: self = .nausea
        // Health has no cravings; "appetite changes: increased" is the closest.
        case .cravings: self = .appetiteChanges
        }
    }
}

/// What a Health sample says, independent of HealthKit's value types.
public enum HealthValue: Hashable, Sendable {
    /// Menstrual flow. `isCycleStart` marks the first day of a period.
    case flow(FlowIntensity, isCycleStart: Bool)
    /// Spotting, a symptom or mood changes: logged without a severity.
    case present
    /// Appetite changes: increased (bloom's cravings).
    case appetiteIncreased
    case cervicalMucus(DischargeType)
    case sexualActivity(protectionUsed: Bool)

    /// A stable text for the value. bloom stores it with each sample so the next sync can
    /// tell whether a day changed without comparing HealthKit values.
    var fingerprint: String {
        switch self {
        case .flow(let flow, let isCycleStart): "flow:\(flow.rawValue)\(isCycleStart ? ":start" : "")"
        case .present: "present"
        case .appetiteIncreased: "appetite:increased"
        case .cervicalMucus(let discharge): "mucus:\(discharge.rawValue)"
        case .sexualActivity(let protectionUsed): "sex:\(protectionUsed ? "protected" : "unprotected")"
        }
    }
}

/// One sample bloom keeps in Apple Health.
public struct HealthSample: Hashable, Sendable {
    public let category: HealthCategory
    public let day: CalendarDay
    public let value: HealthValue
    /// Identifies the sample across syncs (`HKMetadataKeySyncIdentifier`). Unique within bloom.
    public let syncIdentifier: String

    public init(category: HealthCategory, day: CalendarDay, value: HealthValue, discriminator: String? = nil) {
        self.category = category
        self.day = day
        self.value = value
        var identifier = "bloom:\(category.rawValue):\(day.isoString)"
        if let discriminator { identifier += ":\(discriminator)" }
        self.syncIdentifier = identifier
    }

    /// Stored in the sample's metadata; changes whenever what the sample says changes.
    public var fingerprint: String { value.fingerprint }
}

extension HealthSample {
    /// Everything bloom writes to Health for `logs`. Notes are never written, and discharge
    /// that Health has no value for ("unusual") is skipped. If a day appears twice, the first log wins.
    public static func samples(for logs: [DayLog]) -> [HealthSample] {
        let logsByDay = Dictionary(logs.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let cycleStarts = Set(PeriodDetector.detectPeriods(in: logsByDay.values).map(\.start))
        var samples: [HealthSample] = []
        for log in logsByDay.values.sorted(by: { $0.day < $1.day }) {
            switch log.flow {
            case .spotting:
                samples.append(HealthSample(category: .intermenstrualBleeding, day: log.day, value: .present))
            case .some(let flow):
                let isCycleStart = cycleStarts.contains(log.day)
                samples.append(HealthSample(category: .menstrualFlow, day: log.day, value: .flow(flow, isCycleStart: isCycleStart)))
            case nil:
                break
            }
            for symptom in log.symptoms.sorted(by: { $0.rawValue < $1.rawValue }) {
                let value: HealthValue = symptom == .cravings ? .appetiteIncreased : .present
                samples.append(HealthSample(category: HealthCategory(symptom), day: log.day, value: value))
            }
            if let discharge = log.discharge, discharge != .unusual {
                samples.append(HealthSample(category: .cervicalMucusQuality, day: log.day, value: .cervicalMucus(discharge)))
            }
            for activity in log.sexualActivities {
                samples.append(HealthSample(
                    category: .sexualActivity,
                    day: log.day,
                    value: .sexualActivity(protectionUsed: activity.protection == .protected),
                    discriminator: activity.id.uuidString.lowercased()
                ))
            }
        }
        return samples
    }
}

/// What one sync has to change in Health.
public struct HealthWriteChanges: Equatable, Sendable {
    /// Sync identifiers of bloom's samples to delete, per category: days that are gone
    /// and samples about to be replaced.
    public var deletions: [HealthCategory: Set<String>]
    /// New samples and replacements for changed ones.
    public var saves: [HealthSample]

    public init(deletions: [HealthCategory: Set<String>] = [:], saves: [HealthSample] = []) {
        self.deletions = deletions
        self.saves = saves
    }

    public var isEmpty: Bool { deletions.isEmpty && saves.isEmpty }

    /// Compares the samples bloom wants in Health with the ones it wrote before.
    ///
    /// - Parameters:
    ///   - desired: `HealthSample.samples(for:)` of the current logs.
    ///   - existing: bloom's own samples in Health, as sync identifier → fingerprint per category.
    ///     A sample without a fingerprint counts as changed.
    ///   - writable: categories the user allows bloom to write. Others are left alone entirely.
    public init(
        desired: [HealthSample],
        existing: [HealthCategory: [String: String?]],
        writable: Set<HealthCategory>
    ) {
        var deletions: [HealthCategory: Set<String>] = [:]
        var saves: [HealthSample] = []
        var wanted: [HealthCategory: Set<String>] = [:]

        for sample in desired where writable.contains(sample.category) {
            wanted[sample.category, default: []].insert(sample.syncIdentifier)
            switch existing[sample.category]?[sample.syncIdentifier] {
            case .some(.some(let fingerprint)) where fingerprint == sample.fingerprint:
                continue
            case .some:
                deletions[sample.category, default: []].insert(sample.syncIdentifier)
                saves.append(sample)
            case nil:
                saves.append(sample)
            }
        }
        for (category, samples) in existing where writable.contains(category) {
            let wantedHere = wanted[category] ?? []
            for identifier in samples.keys where !wantedHere.contains(identifier) {
                deletions[category, default: []].insert(identifier)
            }
        }
        self.init(deletions: deletions, saves: saves)
    }
}
