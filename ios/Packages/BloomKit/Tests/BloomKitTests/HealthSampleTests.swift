import Foundation
import Testing
import BloomKit

@Suite("HealthSample")
struct HealthSampleTests {
    @Test func flowMarksOnlyTheFirstDayOfEachPeriodAsCycleStart() {
        let logs = history(firstStart: .d("2026-10-01"), cycleLengths: [28], periodLength: 3).logs
        let flow = HealthSample.samples(for: logs).filter { $0.category == .menstrualFlow }
        #expect(flow.map(\.day) == [.d("2026-10-01"), .d("2026-10-02"), .d("2026-10-03"),
                                    .d("2026-10-29"), .d("2026-10-30"), .d("2026-10-31")])
        #expect(flow.map(\.value) == [
            .flow(.medium, isCycleStart: true), .flow(.medium, isCycleStart: false), .flow(.medium, isCycleStart: false),
            .flow(.medium, isCycleStart: true), .flow(.medium, isCycleStart: false), .flow(.medium, isCycleStart: false),
        ])
    }

    @Test func spottingIsWrittenAsSpottingNotFlow() {
        let samples = HealthSample.samples(for: [DayLog(day: .d("2026-10-10"), flow: .spotting)])
        #expect(samples == [HealthSample(category: .intermenstrualBleeding, day: .d("2026-10-10"), value: .present)])
    }

    @Test func mapsEverySymptom() {
        let log = DayLog(day: .d("2026-10-10"), symptoms: Set(Symptom.allCases))
        let samples = HealthSample.samples(for: [log])
        #expect(Set(samples.map(\.category)) == [
            .breastPain, .abdominalCramps, .headache, .bloating, .lowerBackPain,
            .acne, .fatigue, .moodChanges, .nausea, .appetiteChanges,
        ])
        #expect(samples.count == Symptom.allCases.count)
        #expect(samples.first { $0.category == .appetiteChanges }?.value == .appetiteIncreased)
        #expect(samples.filter { $0.category != .appetiteChanges }.allSatisfy { $0.value == .present })
    }

    @Test func dischargeWithoutHealthValueIsSkipped() {
        let samples = HealthSample.samples(for: [
            DayLog(day: .d("2026-10-10"), discharge: .eggWhite),
            DayLog(day: .d("2026-10-11"), discharge: .unusual),
        ])
        #expect(samples == [HealthSample(category: .cervicalMucusQuality, day: .d("2026-10-10"), value: .cervicalMucus(.eggWhite))])
    }

    @Test func eachSexualActivityIsItsOwnSample() throws {
        let protected = SexualActivity(id: try #require(UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")), protection: .protected)
        let unprotected = SexualActivity(id: try #require(UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")), protection: .unprotected)
        let samples = HealthSample.samples(for: [DayLog(day: .d("2026-10-10"), sexualActivities: [protected, unprotected])])
        #expect(samples.map(\.value) == [.sexualActivity(protectionUsed: true), .sexualActivity(protectionUsed: false)])
        #expect(samples.map(\.syncIdentifier) == [
            "bloom:sexualActivity:2026-10-10:aaaaaaaa-0000-0000-0000-000000000001",
            "bloom:sexualActivity:2026-10-10:aaaaaaaa-0000-0000-0000-000000000002",
        ])
    }

    @Test func notesAndEmptyDaysWriteNothing() {
        #expect(HealthSample.samples(for: [DayLog(day: .d("2026-10-10"), note: "private")]).isEmpty)
        #expect(HealthSample.samples(for: []).isEmpty)
    }

    @Test func syncIdentifiersAreUniqueAndStableEvenForATwiceLoggedDay() {
        let logs = history(firstStart: .d("2026-01-05"), cycleLengths: [27, 29, 30]).logs + [
            DayLog(day: .d("2026-01-06"), flow: .heavy, symptoms: [.cramps, .headache], discharge: .creamy),
        ]
        let samples = HealthSample.samples(for: logs)
        #expect(Set(samples.map(\.syncIdentifier)).count == samples.count)
        #expect(HealthSample(category: .headache, day: .d("2026-01-06"), value: .present).syncIdentifier == "bloom:headache:2026-01-06")
    }
}

@Suite("HealthWriteChanges")
struct HealthWriteChangesTests {
    private let all = Set(HealthCategory.allCases)
    private let flowStart = HealthSample(category: .menstrualFlow, day: .d("2026-10-01"), value: .flow(.heavy, isCycleStart: true))
    private let headache = HealthSample(category: .headache, day: .d("2026-10-01"), value: .present)

    @Test func firstSyncSavesEverything() {
        let changes = HealthWriteChanges(desired: [flowStart, headache], existing: [:], writable: all)
        #expect(changes.saves == [flowStart, headache])
        #expect(changes.deletions.isEmpty)
    }

    @Test func unchangedSamplesAreLeftAlone() {
        let existing: [HealthCategory: [String: String?]] = [
            .menstrualFlow: [flowStart.syncIdentifier: flowStart.fingerprint],
            .headache: [headache.syncIdentifier: headache.fingerprint],
        ]
        #expect(HealthWriteChanges(desired: [flowStart, headache], existing: existing, writable: all).isEmpty)
    }

    @Test func changedSampleIsDeletedAndSavedAgain() {
        // The day was heavy and the cycle start; now it is light and no longer the start.
        let changed = HealthSample(category: .menstrualFlow, day: .d("2026-10-01"), value: .flow(.light, isCycleStart: false))
        let existing: [HealthCategory: [String: String?]] = [.menstrualFlow: [flowStart.syncIdentifier: flowStart.fingerprint]]
        let changes = HealthWriteChanges(desired: [changed], existing: existing, writable: all)
        #expect(changes.deletions == [.menstrualFlow: [flowStart.syncIdentifier]])
        #expect(changes.saves == [changed])
    }

    @Test func sampleWithoutFingerprintIsReplaced() {
        let existing: [HealthCategory: [String: String?]] = [.headache: [headache.syncIdentifier: nil]]
        let changes = HealthWriteChanges(desired: [headache], existing: existing, writable: all)
        #expect(changes.deletions == [.headache: [headache.syncIdentifier]])
        #expect(changes.saves == [headache])
    }

    @Test func removedDaysAreDeleted() {
        let existing: [HealthCategory: [String: String?]] = [
            .menstrualFlow: [flowStart.syncIdentifier: flowStart.fingerprint],
            .headache: [headache.syncIdentifier: headache.fingerprint],
        ]
        let changes = HealthWriteChanges(desired: [flowStart], existing: existing, writable: all)
        #expect(changes.deletions == [.headache: [headache.syncIdentifier]])
        #expect(changes.saves.isEmpty)
    }

    @Test func categoriesTheUserDidNotAllowAreNeverTouched() {
        let existing: [HealthCategory: [String: String?]] = [.headache: ["bloom:headache:2026-09-01": "present"]]
        let changes = HealthWriteChanges(desired: [flowStart, headache], existing: existing, writable: [.menstrualFlow])
        #expect(changes.saves == [flowStart])
        #expect(changes.deletions.isEmpty)
    }

    @Test func deletingAllDataRemovesEveryBloomSample() {
        let existing: [HealthCategory: [String: String?]] = [
            .menstrualFlow: [flowStart.syncIdentifier: flowStart.fingerprint],
            .headache: [headache.syncIdentifier: headache.fingerprint],
        ]
        let changes = HealthWriteChanges(desired: [], existing: existing, writable: all)
        #expect(changes.deletions == [.menstrualFlow: [flowStart.syncIdentifier], .headache: [headache.syncIdentifier]])
    }
}
