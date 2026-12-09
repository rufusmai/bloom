import Foundation
import HealthKit
import BloomKit

/// Keeps bloom's own samples in Apple Health in step with its logs.
///
/// Every sample bloom writes carries a sync identifier and a fingerprint of its value, so a
/// sync reads back only bloom's own samples, deletes what is gone or changed and saves what
/// is new. Samples from other apps are never read or touched.
///
/// The work is nonisolated and uses a store created per call, so no HealthKit object
/// crosses an actor boundary. `HealthWriteQueue` makes sure two syncs never overlap.
enum HealthWriter {
    /// Metadata key of the value fingerprint (see `HealthSample.fingerprint`).
    static let fingerprintKey = "BloomFingerprint"

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var allTypes: Set<HKSampleType> {
        Set(HealthCategory.allCases.map { HKCategoryType($0.identifier) })
    }

    /// Shows Health's permission sheet for every type bloom writes (only types the user has
    /// not decided on yet). Returns how many types bloom may now write.
    static func requestAuthorization() async throws -> Int {
        let store = HKHealthStore()
        try await store.requestAuthorization(toShare: allTypes, read: [])
        return writableCategories(in: store).count
    }

    /// Writes the changes `logs` need. Returns the number of samples saved and deleted.
    @discardableResult
    static func sync(logs: [DayLog]) async throws -> Int {
        guard isAvailable else { return 0 }
        let store = HKHealthStore()
        let writable = writableCategories(in: store)
        guard !writable.isEmpty else { return 0 }

        var existing: [HealthCategory: [String: String?]] = [:]
        for category in writable {
            existing[category] = try await ownSamples(of: category, in: store)
        }
        let changes = HealthWriteChanges(desired: HealthSample.samples(for: logs), existing: existing, writable: writable)

        var count = 0
        for (category, identifiers) in changes.deletions {
            let predicate = HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeySyncIdentifier,
                allowedValues: Array(identifiers)
            )
            // deleteObjects only ever removes objects this app saved.
            _ = try await store.deleteObjects(of: HKCategoryType(category.identifier), predicate: predicate)
            count += identifiers.count
        }
        let objects = changes.saves.map(makeSample)
        if !objects.isEmpty {
            try await store.save(objects)
            count += objects.count
        }
        return count
    }

    private static func writableCategories(in store: HKHealthStore) -> Set<HealthCategory> {
        Set(HealthCategory.allCases.filter {
            store.authorizationStatus(for: HKCategoryType($0.identifier)) == .sharingAuthorized
        })
    }

    /// bloom's own samples of `category`: sync identifier → fingerprint. Without read
    /// permission, HealthKit still returns the samples an app saved itself.
    private static func ownSamples(of category: HealthCategory, in store: HKHealthStore) async throws -> [String: String?] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(category.identifier), predicate: HKQuery.predicateForObjects(from: HKSource.default()))],
            sortDescriptors: []
        )
        var result: [String: String?] = [:]
        for sample in try await descriptor.result(for: store) {
            guard let identifier = sample.metadata?[HKMetadataKeySyncIdentifier] as? String else { continue }
            result[identifier] = sample.metadata?[fingerprintKey] as? String
        }
        return result
    }

    /// The HealthKit sample for a BloomKit sample. Health stores the day as an instant at
    /// local midnight, like its own Cycle Tracking entries.
    static func makeSample(_ sample: HealthSample) -> HKCategorySample {
        let date = sample.day.date()
        var metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: sample.syncIdentifier,
            HKMetadataKeySyncVersion: 1,
            fingerprintKey: sample.fingerprint,
        ]
        let value: Int
        switch sample.value {
        case .flow(let flow, let isCycleStart):
            value = flow.healthValue.rawValue
            metadata[HKMetadataKeyMenstrualCycleStart] = isCycleStart
        case .present:
            // Spotting takes no value; mood changes take a presence, symptoms a severity.
            switch sample.category {
            case .intermenstrualBleeding: value = HKCategoryValue.notApplicable.rawValue
            case .moodChanges: value = HKCategoryValuePresence.present.rawValue
            default: value = HKCategoryValueSeverity.unspecified.rawValue
            }
        case .appetiteIncreased:
            value = HKCategoryValueAppetiteChanges.increased.rawValue
        case .cervicalMucus(let discharge):
            value = discharge.healthValue.rawValue
        case .sexualActivity(let protectionUsed):
            value = HKCategoryValue.notApplicable.rawValue
            metadata[HKMetadataKeySexualActivityProtectionUsed] = protectionUsed
        }
        return HKCategorySample(
            type: HKCategoryType(sample.category.identifier),
            value: value,
            start: date,
            end: date,
            metadata: metadata
        )
    }
}

/// Runs one Health sync at a time. A request while a sync runs is remembered, and only
/// the latest logs are written once the running sync is done.
@MainActor
final class HealthWriteQueue {
    static let shared = HealthWriteQueue()

    private var isRunning = false
    private var pending: [DayLog]?

    func sync(logs: [DayLog]) {
        guard !isRunning else {
            pending = logs
            return
        }
        isRunning = true
        Task {
            var next: [DayLog]? = logs
            while let logs = next {
                do {
                    try await HealthWriter.sync(logs: logs)
                    UserDefaults.standard.removeObject(forKey: SettingsKey.healthWriteError)
                } catch {
                    UserDefaults.standard.set(error.localizedDescription, forKey: SettingsKey.healthWriteError)
                }
                next = pending
                pending = nil
            }
            isRunning = false
        }
    }
}

extension HealthCategory {
    var identifier: HKCategoryTypeIdentifier {
        switch self {
        case .menstrualFlow: .menstrualFlow
        case .intermenstrualBleeding: .intermenstrualBleeding
        case .abdominalCramps: .abdominalCramps
        case .headache: .headache
        case .bloating: .bloating
        case .lowerBackPain: .lowerBackPain
        case .acne: .acne
        case .fatigue: .fatigue
        case .nausea: .nausea
        case .breastPain: .breastPain
        case .moodChanges: .moodChanges
        case .appetiteChanges: .appetiteChanges
        case .cervicalMucusQuality: .cervicalMucusQuality
        case .sexualActivity: .sexualActivity
        }
    }
}

extension FlowIntensity {
    /// Spotting is written as its own type, so it has no flow value of its own here.
    var healthValue: HKCategoryValueVaginalBleeding {
        switch self {
        case .spotting, .light: .light
        case .medium: .medium
        case .heavy: .heavy
        }
    }
}

extension DischargeType {
    /// "Unusual" is never written (see `HealthSample.samples(for:)`).
    var healthValue: HKCategoryValueCervicalMucusQuality {
        switch self {
        case .dry, .unusual: .dry
        case .sticky: .sticky
        case .creamy: .creamy
        case .watery: .watery
        case .eggWhite: .eggWhite
        }
    }
}
