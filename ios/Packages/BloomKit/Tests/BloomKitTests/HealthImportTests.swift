import Foundation
import Testing
import BloomKit

@Suite("HealthImport")
struct HealthImportTests {
    private let day = CalendarDay.d("2026-10-10")

    private func reading(_ category: HealthCategory, _ value: HealthReadingValue, on day: CalendarDay? = nil, id: UUID = UUID()) -> HealthReading {
        HealthReading(category: category, day: day ?? self.day, value: value, id: id)
    }

    @Test func everySymptomRoundTripsThroughItsHealthCategory() {
        for symptom in Symptom.allCases where symptom != .cravings {
            let logs = HealthImport.logs(from: [reading(HealthCategory(symptom), .present)])
            #expect(logs == [DayLog(day: day, symptoms: [symptom])])
        }
        #expect(HealthImport.logs(from: [reading(.appetiteChanges, .appetite(increased: true))]) == [DayLog(day: day, symptoms: [.cravings])])
    }

    @Test func whatBloomWritesReadsBackAsTheSameLog() {
        // The reverse of HealthSample.samples(for:): reading bloom's own mapping gives the log back.
        let activity = SexualActivity(id: UUID(), protection: .protected)
        let log = DayLog(
            day: day,
            flow: .heavy,
            symptoms: [.cramps, .moodSwings, .cravings],
            discharge: .creamy,
            sexualActivities: [activity]
        )
        let readings = HealthSample.samples(for: [log]).map { sample -> HealthReading in
            let value: HealthReadingValue = switch sample.value {
            case .flow(let flow, _): .flow(flow)
            case .present: .present
            case .appetiteIncreased: .appetite(increased: true)
            case .cervicalMucus(let discharge): .cervicalMucus(discharge)
            case .sexualActivity(let protectionUsed): .sexualActivity(protectionUsed: protectionUsed)
            }
            return HealthReading(category: sample.category, day: sample.day, value: value, id: activity.id)
        }
        #expect(HealthImport.logs(from: readings) == [log])
    }

    @Test func valuesWithoutABloomEquivalentAreSkipped() {
        let logs = HealthImport.logs(from: [
            reading(.menstrualFlow, .noFlow),
            reading(.headache, .notPresent),
            reading(.moodChanges, .notPresent),
            reading(.appetiteChanges, .appetite(increased: false)),
            reading(.sexualActivity, .sexualActivity(protectionUsed: nil)),
        ])
        #expect(logs.isEmpty)
    }

    @Test func unspecifiedFlowIsAPeriodDay() {
        let logs = HealthImport.logs(from: [reading(.menstrualFlow, .flow(nil))])
        #expect(logs == [DayLog(day: day, flow: .medium)])
        #expect(logs.first?.isBleeding == true)
    }

    @Test func theStrongestFlowOfADayWins() {
        let logs = HealthImport.logs(from: [
            reading(.menstrualFlow, .flow(.light)),
            reading(.menstrualFlow, .flow(.heavy)),
            reading(.menstrualFlow, .flow(.medium)),
        ])
        #expect(logs == [DayLog(day: day, flow: .heavy)])
    }

    @Test func spottingCountsOnlyOnADayWithoutFlow() {
        let other = CalendarDay.d("2026-10-11")
        let logs = HealthImport.logs(from: [
            reading(.intermenstrualBleeding, .present),
            reading(.menstrualFlow, .flow(.light)),
            reading(.intermenstrualBleeding, .present, on: other),
        ])
        #expect(logs == [DayLog(day: day, flow: .light), DayLog(day: other, flow: .spotting)])
    }

    @Test func theMostFertileDischargeOfADayWins() {
        let logs = HealthImport.logs(from: [
            reading(.cervicalMucusQuality, .cervicalMucus(.sticky)),
            reading(.cervicalMucusQuality, .cervicalMucus(.eggWhite)),
            reading(.cervicalMucusQuality, .cervicalMucus(.dry)),
        ])
        #expect(logs == [DayLog(day: day, discharge: .eggWhite)])
    }

    @Test func everySexualActivityIsKeptWithItsSampleID() {
        let first = UUID()
        let second = UUID()
        let logs = HealthImport.logs(from: [
            reading(.sexualActivity, .sexualActivity(protectionUsed: true), id: first),
            reading(.sexualActivity, .sexualActivity(protectionUsed: false), id: second),
        ])
        let activities = Set(logs.first?.sexualActivities ?? [])
        #expect(activities == [
            SexualActivity(id: first, protection: .protected),
            SexualActivity(id: second, protection: .unprotected),
        ])
        // The same samples give the same log again, so a second import finds nothing changed.
        let again = HealthImport.logs(from: [
            reading(.sexualActivity, .sexualActivity(protectionUsed: false), id: second),
            reading(.sexualActivity, .sexualActivity(protectionUsed: true), id: first),
        ])
        #expect(again == logs)
    }

    @Test func samplesOfSeveralDaysMakeOneLogPerDaySorted() {
        let logs = HealthImport.logs(from: [
            reading(.headache, .present, on: .d("2026-10-12")),
            reading(.menstrualFlow, .flow(.medium), on: .d("2026-10-01")),
            reading(.acne, .present, on: .d("2026-10-12")),
        ])
        #expect(logs == [
            DayLog(day: .d("2026-10-01"), flow: .medium),
            DayLog(day: .d("2026-10-12"), symptoms: [.headache, .acne]),
        ])
    }

    @Test func importedDaysKeepTheExistingNote() {
        let existing = [DayLog(day: day, flow: .light, note: "Doctor's appointment")]
        let imported = HealthImport.logs(from: [reading(.menstrualFlow, .flow(.heavy))], existing: existing)
        #expect(imported == [DayLog(day: day, flow: .heavy, note: "Doctor's appointment")])

        // Replacing with Health's logs changes the flow and leaves the note.
        let plan = ImportPlan(existing: existing, imported: imported)
        #expect(plan.logsToWrite(.replaceExisting) == imported)
        #expect(plan.summary(.keepExisting) == ImportSummary(added: 0, replaced: 0, kept: 1))
    }

    @Test func aDayThatAlreadyMatchesNeedsNoWrite() {
        let existing = [DayLog(day: day, flow: .medium, note: "Note")]
        let imported = HealthImport.logs(from: [reading(.menstrualFlow, .flow(.medium))], existing: existing)
        let plan = ImportPlan(existing: existing, imported: imported)
        #expect(plan.logsToWrite(.replaceExisting).isEmpty)
    }
}
