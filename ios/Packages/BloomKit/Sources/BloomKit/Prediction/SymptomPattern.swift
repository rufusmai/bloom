import Foundation

/// When a symptom usually shows up, relative to the start of a period.
///
/// Offsets are signed days on one line around the period start: `0` is the first
/// period day (cycle day 1), `1` the second, and `-1` the day before a period starts.
/// That keeps a symptom that straddles the start, say from two days before to the
/// first period day, in one window (`-2...0`) instead of splitting it across cycles.
public struct SymptomWindow: Hashable, Sendable {
    public let lower: Int
    public let upper: Int

    public init(lower: Int, upper: Int) {
        self.lower = lower
        self.upper = upper
    }
}

/// How often and when one symptom appeared in the completed cycles.
public struct SymptomPattern: Hashable, Sendable, Identifiable {
    public let symptom: Symptom
    /// Completed cycles with at least one day of this symptom.
    public let cycleCount: Int
    /// Completed cycles taken into account (see `SymptomPatterns.patterns`).
    public let cyclesConsidered: Int
    /// The middle half (inter-quartile range) of the days it was logged on.
    public let window: SymptomWindow

    public var id: Symptom { symptom }

    public init(symptom: Symptom, cycleCount: Int, cyclesConsidered: Int, window: SymptomWindow) {
        self.symptom = symptom
        self.cycleCount = cycleCount
        self.cyclesConsidered = cyclesConsidered
        self.window = window
    }
}

public enum SymptomPatterns {
    /// The fewest cycles a symptom has to appear in before it counts as a pattern.
    public static let minimumCycles = 2

    /// Reads the logged symptoms back as patterns, most frequent first.
    ///
    /// Only completed cycles count, from the first one with any symptom on: cycles
    /// before someone started logging symptoms would otherwise read as "no symptoms".
    /// Cycles of an implausible length (almost always a missed period log) and the ones in
    /// `excluded` (the outliers `CycleLearner` left out) are skipped. A symptom needs to
    /// appear in at least `minimumCycles` of the remaining cycles.
    ///
    /// Each symptom gets the anchor that gives it the narrowest window: days counted from
    /// their cycle's start (early and mid-cycle symptoms), from the next start (late-cycle
    /// symptoms), or the first half of a cycle from its start and the second half from the
    /// next start (symptoms that straddle the period start).
    public static func patterns(
        cycles: [Cycle],
        logs: [DayLog],
        excluding excluded: Set<CalendarDay> = []
    ) -> [SymptomPattern] {
        let plausible = CycleLearner().plausibleCycleLengths
        let completed = cycles
            .filter { !$0.isCurrent && !excluded.contains($0.start) && plausible.contains($0.length ?? 0) }
            .sorted { $0.start < $1.start }
        let symptomDays = logs.filter { !$0.symptoms.isEmpty }.sorted { $0.day < $1.day }

        var perCycle: [[DayLog]] = completed.map { cycle in
            guard let nextStart = cycle.nextStart else { return [] }
            return symptomDays.filter { $0.day >= cycle.start && $0.day < nextStart }
        }
        guard let first = perCycle.firstIndex(where: { !$0.isEmpty }) else { return [] }
        perCycle.removeFirst(first)
        let considered = Array(completed.dropFirst(first))

        var cycleCounts: [Symptom: Int] = [:]
        var offsets: [Symptom: [Anchor: [Int]]] = [:]
        for (cycle, days) in zip(considered, perCycle) {
            guard let length = cycle.length else { continue }
            var seen = Set<Symptom>()
            for log in days {
                let fromStart = log.day.days(since: cycle.start)
                for symptom in log.symptoms {
                    for anchor in Anchor.allCases {
                        offsets[symptom, default: [:]][anchor, default: []]
                            .append(anchor.offset(fromStart: fromStart, length: length))
                    }
                    seen.insert(symptom)
                }
            }
            for symptom in seen {
                cycleCounts[symptom, default: 0] += 1
            }
        }

        let order = Dictionary(uniqueKeysWithValues: Symptom.allCases.enumerated().map { ($1, $0) })
        return cycleCounts
            .filter { $0.value >= minimumCycles }
            .compactMap { symptom, count -> SymptomPattern? in
                let windows = Anchor.allCases.compactMap { interQuartileRange(of: offsets[symptom]?[$0] ?? []) }
                guard let window = windows.min(by: { $0.upper - $0.lower < $1.upper - $1.lower }) else { return nil }
                return SymptomPattern(
                    symptom: symptom,
                    cycleCount: count,
                    cyclesConsidered: considered.count,
                    window: window
                )
            }
            .sorted {
                $0.cycleCount != $1.cycleCount
                    ? $0.cycleCount > $1.cycleCount
                    : order[$0.symptom, default: 0] < order[$1.symptom, default: 0]
            }
    }

    /// Where a symptom's days are counted from. On a tie in width the first one wins, so a
    /// symptom that fits every anchor keeps the split, which reads like the period it follows
    /// or precedes.
    enum Anchor: CaseIterable {
        case split
        case cycleStart
        case nextStart

        func offset(fromStart: Int, length: Int) -> Int {
            switch self {
            case .split: fromStart * 2 < length ? fromStart : fromStart - length
            case .cycleStart: fromStart
            case .nextStart: fromStart - length
            }
        }
    }

    /// Nearest-rank quartiles, so both ends are days that were actually logged. `nil` without
    /// any values.
    static func interQuartileRange(of values: [Int]) -> SymptomWindow? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        func rank(_ fraction: Double) -> Int {
            let index = Int((fraction * Double(sorted.count)).rounded(.up)) - 1
            return sorted[min(max(index, 0), sorted.count - 1)]
        }
        return SymptomWindow(lower: rank(0.25), upper: rank(0.75))
    }
}
