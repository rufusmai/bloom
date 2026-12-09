import Foundation
import HealthKit
import Testing
import BloomKit
@testable import Bloom

struct HealthWriterTests {
    private let day = CalendarDay(year: 2026, month: 10, day: 1)

    @Test func flowCarriesItsValueAndTheCycleStart() {
        let sample = HealthWriter.makeSample(HealthSample(category: .menstrualFlow, day: day, value: .flow(.heavy, isCycleStart: true)))
        #expect(sample.categoryType == HKCategoryType(.menstrualFlow))
        #expect(sample.value == HKCategoryValueVaginalBleeding.heavy.rawValue)
        #expect(sample.metadata?[HKMetadataKeyMenstrualCycleStart] as? Bool == true)
        #expect(sample.metadata?[HKMetadataKeySyncIdentifier] as? String == "bloom:menstrualFlow:2026-10-01")
        #expect(sample.metadata?[HKMetadataKeySyncVersion] as? Int == 1)
        #expect(sample.metadata?[HealthWriter.fingerprintKey] as? String == "flow:heavy:start")
        #expect(sample.startDate == day.date())
        #expect(sample.endDate == day.date())
    }

    @Test func symptomsMoodAndSpottingUseTheirOwnValueTypes() {
        let cramps = HealthWriter.makeSample(HealthSample(category: .abdominalCramps, day: day, value: .present))
        #expect(cramps.value == HKCategoryValueSeverity.unspecified.rawValue)
        let mood = HealthWriter.makeSample(HealthSample(category: .moodChanges, day: day, value: .present))
        #expect(mood.value == HKCategoryValuePresence.present.rawValue)
        let spotting = HealthWriter.makeSample(HealthSample(category: .intermenstrualBleeding, day: day, value: .present))
        #expect(spotting.value == HKCategoryValue.notApplicable.rawValue)
        let appetite = HealthWriter.makeSample(HealthSample(category: .appetiteChanges, day: day, value: .appetiteIncreased))
        #expect(appetite.value == HKCategoryValueAppetiteChanges.increased.rawValue)
    }

    @Test func mucusAndSexualActivity() {
        let mucus = HealthWriter.makeSample(HealthSample(category: .cervicalMucusQuality, day: day, value: .cervicalMucus(.eggWhite)))
        #expect(mucus.value == HKCategoryValueCervicalMucusQuality.eggWhite.rawValue)
        let activity = HealthWriter.makeSample(HealthSample(
            category: .sexualActivity, day: day, value: .sexualActivity(protectionUsed: false), discriminator: "x"
        ))
        #expect(activity.value == HKCategoryValue.notApplicable.rawValue)
        #expect(activity.metadata?[HKMetadataKeySexualActivityProtectionUsed] as? Bool == false)
        #expect(activity.metadata?[HKMetadataKeySyncIdentifier] as? String == "bloom:sexualActivity:2026-10-01:x")
    }

    @Test func everyCategoryHasAHealthType() {
        for category in HealthCategory.allCases {
            #expect(HealthWriter.allTypes.contains(HKCategoryType(category.identifier)))
        }
        #expect(HealthWriter.allTypes.count == HealthCategory.allCases.count)
    }
}
