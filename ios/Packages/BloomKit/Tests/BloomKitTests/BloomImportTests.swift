import Foundation
import Testing
import BloomKit

struct BloomExportTests {
    private let fullLog = DayLog(
        day: .d("2026-10-31"),
        flow: .heavy,
        symptoms: [.cramps, .breastTenderness],
        discharge: .eggWhite,
        sexualActivities: [SexualActivity(protection: .unprotected), SexualActivity(protection: .protected)],
        note: "Felt tired\nand „cold“ 🥶"
    )

    private func json(_ string: String) -> Data { Data(string.utf8) }

    @Test func roundTripRestoresEveryDay() throws {
        let logs = history(firstStart: .d("2025-03-03"), cycleLengths: [28, 30, 27]).logs + [fullLog]
        let export = BloomExport(exportedAt: Date(timeIntervalSince1970: 1_790_000_000), days: logs)

        let decoded = try BloomExport.decode(export.encoded())

        #expect(decoded == export)
        // Into an empty app, every day is written exactly as exported.
        let plan = ImportPlan(existing: [], imported: decoded.days)
        #expect(plan.logsToWrite(.keepExisting) == logs.sorted { $0.day < $1.day })
        #expect(plan.summary(.keepExisting) == ImportSummary(added: logs.count, replaced: 0, kept: 0))
    }

    @Test func encodedFileKeepsTheDocumentedShape() throws {
        let data = try BloomExport(exportedAt: Date(timeIntervalSince1970: 0), days: [DayLog(day: .d("2026-01-02"), flow: .light)]).encoded()
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["format"] as? String == "bloom-export")
        #expect(object["version"] as? Int == 1)
        #expect(object["exportedAt"] as? String == "1970-01-01T00:00:00Z")
        let days = try #require(object["days"] as? [[String: Any]])
        #expect(days.first?["day"] as? String == "2026-01-02")
        #expect(days.first?["flow"] as? String == "light")
    }

    @Test func readsAHandWrittenVersion1File() throws {
        let export = try BloomExport.decode(json("""
            {"format":"bloom-export","version":1,"exportedAt":"2026-11-12T08:00:00Z",
             "days":[{"day":"2026-11-01","flow":"medium","symptoms":["cramps"],"sexualActivities":[],"note":""}]}
            """))
        #expect(export.days == [DayLog(day: .d("2026-11-01"), flow: .medium, symptoms: [.cramps])])
    }

    @Test func rejectsFilesThatAreNotABloomExport() {
        let files = [
            "",
            "not json",
            "[]",
            #"{"days":[]}"#,
            #"{"format":"other-app","version":1,"exportedAt":"2026-11-12T08:00:00Z","days":[]}"#,
            #"{"format":"bloom-export","exportedAt":"2026-11-12T08:00:00Z","days":[]}"#,
        ]
        for file in files {
            #expect(throws: BloomImportError.notABloomExport) { try BloomExport.decode(json(file)) }
        }
    }

    @Test func rejectsNewerVersionsBeforeReadingTheDays() {
        // Version 2 may store days differently; the error must name the version, not a decoding failure.
        let file = #"{"format":"bloom-export","version":2,"days":"something new"}"#
        #expect(throws: BloomImportError.unsupportedVersion(2)) { try BloomExport.decode(json(file)) }
    }

    @Test func rejectsDamagedDays() {
        let files = [
            #"{"format":"bloom-export","version":1,"exportedAt":"2026-11-12T08:00:00Z","days":[{"day":"2026-13-45x"}]}"#,
            #"{"format":"bloom-export","version":1,"exportedAt":"yesterday","days":[]}"#,
            #"{"format":"bloom-export","version":1,"exportedAt":"2026-11-12T08:00:00Z"}"#,
        ]
        for file in files {
            #expect(throws: BloomImportError.damaged) { try BloomExport.decode(json(file)) }
        }
    }
}

struct ImportPlanTests {
    private let existing = [
        DayLog(day: .d("2026-11-01"), flow: .heavy),
        DayLog(day: .d("2026-11-02"), flow: .medium),
        DayLog(day: .d("2026-11-03"), note: "Same in both"),
    ]
    private let imported = [
        DayLog(day: .d("2026-10-30"), flow: .light),
        DayLog(day: .d("2026-11-02"), flow: .light, symptoms: [.headache]),
        DayLog(day: .d("2026-11-03"), note: "Same in both"),
        DayLog(day: .d("2026-11-04"), discharge: .creamy),
    ]

    @Test func emptyStoreTakesEverything() {
        let plan = ImportPlan(existing: [], imported: imported)
        #expect(plan.overlappingDays.isEmpty)
        #expect(plan.logsToWrite(.keepExisting) == imported)
        #expect(plan.logsToWrite(.replaceExisting) == imported)
        #expect(plan.firstDay == .d("2026-10-30"))
        #expect(plan.lastDay == .d("2026-11-04"))
    }

    @Test func keepExistingOnlyAddsDaysWithoutALog() {
        let plan = ImportPlan(existing: existing, imported: imported)
        #expect(plan.overlappingDays == [.d("2026-11-02"), .d("2026-11-03")])
        #expect(plan.logsToWrite(.keepExisting).map(\.day) == [.d("2026-10-30"), .d("2026-11-04")])
        #expect(plan.summary(.keepExisting) == ImportSummary(added: 2, replaced: 0, kept: 2))
    }

    @Test func replaceExistingChangesOnlyOverlappingDays() {
        let plan = ImportPlan(existing: existing, imported: imported)
        let written = plan.logsToWrite(.replaceExisting)
        // 11-01 is not in the file and stays; 11-03 is identical and needs no write.
        #expect(written.map(\.day) == [.d("2026-10-30"), .d("2026-11-02"), .d("2026-11-04")])
        #expect(written[1] == imported[1])
        #expect(plan.summary(.replaceExisting) == ImportSummary(added: 2, replaced: 2, kept: 0))
    }

    @Test func laterDuplicateInTheFileWins() {
        let plan = ImportPlan(existing: [], imported: [
            DayLog(day: .d("2026-11-05"), flow: .heavy),
            DayLog(day: .d("2026-11-04"), flow: .light),
            DayLog(day: .d("2026-11-05"), flow: .spotting),
        ])
        #expect(plan.importedLogs == [
            DayLog(day: .d("2026-11-04"), flow: .light),
            DayLog(day: .d("2026-11-05"), flow: .spotting),
        ])
    }

    @Test func emptyLogsInTheFileAreIgnored() {
        let plan = ImportPlan(existing: existing, imported: [
            DayLog(day: .d("2026-11-01")),
            DayLog(day: .d("2026-11-06"), note: "   \n"),
        ])
        #expect(plan.isEmpty)
        #expect(plan.overlappingDays.isEmpty)
        // An empty day in the file never deletes an existing log.
        #expect(plan.logsToWrite(.replaceExisting).isEmpty)
    }
}
