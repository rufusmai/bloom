import Testing
@testable import BloomKit

@Suite("SymptomPatterns")
struct SymptomPatternTests {
    /// Cycles of 28 days from 2026-01-01; the last start is the current cycle.
    private func cycles(count completed: Int, length: Int = 28) -> [Cycle] {
        let (logs, _) = history(firstStart: .d("2026-01-01"), cycleLengths: Array(repeating: length, count: completed))
        let periods = PeriodDetector.detectPeriods(in: logs)
        return CycleHistory.cycles(from: periods, logs: logs)
    }

    private func log(_ cycle: Cycle, day offset: Int, _ symptoms: Symptom...) -> DayLog {
        DayLog(day: cycle.start.adding(days: offset), symptoms: Set(symptoms))
    }

    @Test func noLogsGiveNoPatterns() {
        #expect(SymptomPatterns.patterns(cycles: cycles(count: 3), logs: []).isEmpty)
        #expect(SymptomPatterns.patterns(cycles: [], logs: []).isEmpty)
    }

    @Test func oneCycleIsNotAPattern() {
        let all = cycles(count: 1)
        let logs = [log(all[0], day: 0, .cramps), log(all[0], day: 1, .cramps)]
        #expect(SymptomPatterns.patterns(cycles: all, logs: logs).isEmpty)
    }

    @Test func currentCycleIsNotCounted() {
        let all = cycles(count: 1)
        // One completed cycle with cramps, and cramps in the current one.
        let logs = [log(all[0], day: 0, .cramps), log(all[1], day: 0, .cramps)]
        #expect(SymptomPatterns.patterns(cycles: all, logs: logs).isEmpty)
    }

    @Test func countsCyclesNotDays() throws {
        let all = cycles(count: 3)
        let logs = [
            log(all[0], day: 0, .cramps), log(all[0], day: 1, .cramps),
            log(all[1], day: 0, .cramps),
            log(all[2], day: 0, .cramps), log(all[2], day: 1, .cramps), log(all[2], day: 2, .cramps),
        ]
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.symptom == .cramps)
        #expect(pattern.cycleCount == 3)
        #expect(pattern.cyclesConsidered == 3)
        #expect(pattern.window == SymptomWindow(lower: 0, upper: 1))
    }

    @Test func lateSymptomsAreCountedBeforeTheNextPeriod() throws {
        let all = cycles(count: 3)
        // Days 25–27 of a 28-day cycle are 3–1 days before the next period.
        let logs = (0..<3).flatMap { index in
            [log(all[index], day: 25, .headache), log(all[index], day: 27, .headache)]
        }
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.window == SymptomWindow(lower: -3, upper: -1))
    }

    @Test func symptomStraddlingThePeriodStartStaysOneWindow() throws {
        let all = cycles(count: 3)
        // Bloating the day before each period and on its first day.
        var logs = [log(all[0], day: 0, .bloating)]
        for index in 0..<3 {
            logs.append(log(all[index], day: 27, .bloating))
            logs.append(log(all[index + 1], day: 0, .bloating))
        }
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.cycleCount == 3)
        #expect(pattern.window == SymptomWindow(lower: -1, upper: 0))
    }

    @Test func cyclesBeforeTheFirstSymptomAreLeftOut() throws {
        let all = cycles(count: 4)
        let logs = [log(all[2], day: 1, .fatigue), log(all[3], day: 1, .fatigue)]
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.cycleCount == 2)
        #expect(pattern.cyclesConsidered == 2)
    }

    @Test func rareSymptomsAreLeftOutAndTheRestSortedByCycles() {
        let all = cycles(count: 3)
        let logs = [
            log(all[0], day: 1, .acne, .cramps, .nausea),
            log(all[1], day: 1, .acne, .cramps),
            log(all[2], day: 1, .cramps),
        ]
        let patterns = SymptomPatterns.patterns(cycles: all, logs: logs)
        #expect(patterns.map(\.symptom) == [.cramps, .acne])
        #expect(patterns.map(\.cycleCount) == [3, 2])
    }

    @Test func equalCountsKeepTheSymptomOrder() {
        let all = cycles(count: 2)
        let logs = [
            log(all[0], day: 1, .headache, .cramps),
            log(all[1], day: 1, .headache, .cramps),
        ]
        let patterns = SymptomPatterns.patterns(cycles: all, logs: logs)
        #expect(patterns.map(\.symptom) == [.cramps, .headache])
    }

    @Test func symptomsBeforeTheFirstPeriodAreIgnored() {
        let all = cycles(count: 2)
        let logs = [
            DayLog(day: all[0].start.adding(days: -2), symptoms: [.cramps]),
            log(all[0], day: 0, .cramps),
        ]
        #expect(SymptomPatterns.patterns(cycles: all, logs: logs).isEmpty)
    }

    @Test(arguments: [
        ([5], SymptomWindow(lower: 5, upper: 5)),
        ([1, 2, 3, 4], SymptomWindow(lower: 1, upper: 3)),
        ([-3, -2, -1, 0, 1, 2, 10], SymptomWindow(lower: -2, upper: 2)),
    ])
    func interQuartileRange(values: [Int], expected: SymptomWindow) {
        #expect(SymptomPatterns.interQuartileRange(of: values) == expected)
    }

    @Test func noValuesHaveNoRange() {
        #expect(SymptomPatterns.interQuartileRange(of: []) == nil)
    }

    @Test func midCycleSymptomsKeepANarrowWindow() throws {
        let all = cycles(count: 3)
        // Days 13–16 of a 28-day cycle sit on both sides of its midpoint; the middle half is 13–15.
        let logs = (0..<3).flatMap { index in
            (12...15).map { log(all[index], day: $0, .breastTenderness) }
        }
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.window == SymptomWindow(lower: 12, upper: 14))
    }

    @Test func midCycleSymptomsInCyclesOfDifferentLengths() throws {
        let (dayLogs, _) = history(firstStart: .d("2026-01-01"), cycleLengths: [26, 32, 28])
        let all = CycleHistory.cycles(from: PeriodDetector.detectPeriods(in: dayLogs), logs: dayLogs)
        let logs = (0..<3).map { log(all[$0], day: 13, .breastTenderness) }
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.window == SymptomWindow(lower: 13, upper: 13))
    }

    @Test func implausibleCyclesAreSkipped() throws {
        let (dayLogs, _) = history(firstStart: .d("2026-01-01"), cycleLengths: [28, 120, 28])
        let all = CycleHistory.cycles(from: PeriodDetector.detectPeriods(in: dayLogs), logs: dayLogs)
        // A headache two days before each period, and one stray log in the 120-day "cycle".
        var logs = (0..<3).map { log(all[$0], day: all[$0].length! - 2, .headache) }
        logs.append(log(all[1], day: 70, .headache))
        let pattern = try #require(SymptomPatterns.patterns(cycles: all, logs: logs).first)
        #expect(pattern.cycleCount == 2)
        #expect(pattern.cyclesConsidered == 2)
        #expect(pattern.window == SymptomWindow(lower: -2, upper: -2))
    }

    @Test func excludedCyclesAreSkipped() throws {
        let all = cycles(count: 3)
        let logs = (0..<3).map { log(all[$0], day: 1, .acne) }
        let pattern = try #require(
            SymptomPatterns.patterns(cycles: all, logs: logs, excluding: [all[1].start]).first
        )
        #expect(pattern.cycleCount == 2)
        #expect(pattern.cyclesConsidered == 2)
    }
}
