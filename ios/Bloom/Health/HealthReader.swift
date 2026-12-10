import Foundation
import HealthKit
import BloomKit

/// Reads cycle data from Apple Health, only when the user asks for an import: in onboarding
/// or with "Import from Apple Health" in Settings. There is no background reading, no
/// observer query and no automatic re-import.
///
/// bloom's own samples (from "Write to Apple Health") are never read back: the query
/// excludes bloom as a source, and samples carrying bloom's sync identifier are skipped too.
enum HealthReader {
    static var readTypes: Set<HKObjectType> {
        Set(HealthCategory.allCases.map { HKCategoryType($0.identifier) })
    }

    /// Shows Health's permission sheet for reading (only types the user has not decided on
    /// yet). Health never tells an app which types it may read: a declined type just
    /// returns no samples.
    static func requestAuthorization() async throws {
        try await HKHealthStore().requestAuthorization(toShare: [], read: readTypes)
    }

    /// Every sample from other sources that bloom has an equivalent for.
    static func readings() async throws -> [HealthReading] {
        guard HealthWriter.isAvailable else { return [] }
        let store = HKHealthStore()
        let notBloom = NSCompoundPredicate(
            notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default())
        )
        var readings: [HealthReading] = []
        for category in HealthCategory.allCases {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(category.identifier), predicate: notBloom)],
                sortDescriptors: []
            )
            for sample in try await descriptor.result(for: store) {
                if let identifier = sample.metadata?[HKMetadataKeySyncIdentifier] as? String, identifier.hasPrefix("bloom:") {
                    continue
                }
                guard let value = readingValue(of: category, value: sample.value, metadata: sample.metadata) else { continue }
                // A sample belongs to the day it starts on, like Health's own Cycle Tracking entries.
                readings.append(HealthReading(category: category, day: CalendarDay(sample.startDate), value: value, id: sample.uuid))
            }
        }
        return readings
    }

    /// What a HealthKit category value means for bloom; `nil` for values HealthKit may add
    /// in the future.
    static func readingValue(of category: HealthCategory, value: Int, metadata: [String: Any]?) -> HealthReadingValue? {
        switch category {
        case .menstrualFlow:
            switch HKCategoryValueVaginalBleeding(rawValue: value) {
            case .unspecified: return .flow(nil)
            case .light: return .flow(.light)
            case .medium: return .flow(.medium)
            case .heavy: return .flow(.heavy)
            // Spelled out: a bare `.none` would match a nil (unknown) value.
            case .some(.none): return .noFlow
            default: return nil
            }
        case .intermenstrualBleeding:
            return .present
        case .moodChanges:
            switch HKCategoryValuePresence(rawValue: value) {
            case .present: return .present
            case .notPresent: return .notPresent
            default: return nil
            }
        case .appetiteChanges:
            guard let appetite = HKCategoryValueAppetiteChanges(rawValue: value) else { return nil }
            return .appetite(increased: appetite == .increased)
        case .cervicalMucusQuality:
            switch HKCategoryValueCervicalMucusQuality(rawValue: value) {
            case .dry: return .cervicalMucus(.dry)
            case .sticky: return .cervicalMucus(.sticky)
            case .creamy: return .cervicalMucus(.creamy)
            case .watery: return .cervicalMucus(.watery)
            case .eggWhite: return .cervicalMucus(.eggWhite)
            default: return nil
            }
        case .sexualActivity:
            return .sexualActivity(protectionUsed: metadata?[HKMetadataKeySexualActivityProtectionUsed] as? Bool)
        case .abdominalCramps, .headache, .bloating, .lowerBackPain, .acne, .fatigue, .nausea, .breastPain:
            switch HKCategoryValueSeverity(rawValue: value) {
            case .notPresent: return .notPresent
            case .unspecified, .mild, .moderate, .severe: return .present
            default: return nil
            }
        }
    }

    /// Asks for permission, reads Health and compares it with the logs on the device.
    /// Nothing is written; the caller saves `plan.logsToWrite(_:)` once the user chose.
    @MainActor
    static func prepareImport(store: DayLogStore) async throws -> ImportPlan {
        try await requestAuthorization()
        let readings = try await readings()
        let existing = try store.allLogs()
        return ImportPlan(existing: existing, imported: HealthImport.logs(from: readings, existing: existing))
    }
}
