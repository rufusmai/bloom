import Foundation
import HealthKit
import Testing
import BloomKit
@testable import Bloom

struct HealthReaderTests {
    @Test func flowValues() {
        #expect(HealthReader.readingValue(of: .menstrualFlow, value: HKCategoryValueVaginalBleeding.heavy.rawValue, metadata: nil) == .flow(.heavy))
        #expect(HealthReader.readingValue(of: .menstrualFlow, value: HKCategoryValueVaginalBleeding.unspecified.rawValue, metadata: nil) == .flow(nil))
        #expect(HealthReader.readingValue(of: .menstrualFlow, value: HKCategoryValueVaginalBleeding.none.rawValue, metadata: nil) == .noFlow)
    }

    @Test func symptomsAreReadAsPresentAtAnySeverity() {
        for severity in [HKCategoryValueSeverity.unspecified, .mild, .moderate, .severe] {
            #expect(HealthReader.readingValue(of: .headache, value: severity.rawValue, metadata: nil) == .present)
        }
        #expect(HealthReader.readingValue(of: .headache, value: HKCategoryValueSeverity.notPresent.rawValue, metadata: nil) == .notPresent)
        #expect(HealthReader.readingValue(of: .moodChanges, value: HKCategoryValuePresence.present.rawValue, metadata: nil) == .present)
        #expect(HealthReader.readingValue(of: .moodChanges, value: HKCategoryValuePresence.notPresent.rawValue, metadata: nil) == .notPresent)
    }

    @Test func appetiteMucusAndSexualActivity() {
        #expect(HealthReader.readingValue(of: .appetiteChanges, value: HKCategoryValueAppetiteChanges.increased.rawValue, metadata: nil) == .appetite(increased: true))
        #expect(HealthReader.readingValue(of: .appetiteChanges, value: HKCategoryValueAppetiteChanges.decreased.rawValue, metadata: nil) == .appetite(increased: false))
        #expect(HealthReader.readingValue(of: .cervicalMucusQuality, value: HKCategoryValueCervicalMucusQuality.eggWhite.rawValue, metadata: nil) == .cervicalMucus(.eggWhite))
        let value = HKCategoryValue.notApplicable.rawValue
        #expect(HealthReader.readingValue(of: .sexualActivity, value: value, metadata: [HKMetadataKeySexualActivityProtectionUsed: true]) == .sexualActivity(protectionUsed: true))
        #expect(HealthReader.readingValue(of: .sexualActivity, value: value, metadata: nil) == .sexualActivity(protectionUsed: nil))
    }

    @Test func whatBloomWritesIsReadAsTheSameValue() {
        let day = CalendarDay(year: 2026, month: 10, day: 1)
        let sample = HealthWriter.makeSample(HealthSample(category: .menstrualFlow, day: day, value: .flow(.light, isCycleStart: true)))
        #expect(HealthReader.readingValue(of: .menstrualFlow, value: sample.value, metadata: sample.metadata) == .flow(.light))
    }
}
