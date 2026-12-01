import Foundation

/// How an import treats days that already have a log on this device.
public enum ImportStrategy: Sendable {
    /// Existing logs stay as they are; the file only adds days that have none.
    case keepExisting
    /// The file's log replaces the existing one on days both have.
    case replaceExisting
}

/// What importing a file would change. Built before anything is written, so the app can show
/// it and ask how to handle overlaps.
public struct ImportPlan: Equatable, Sendable {
    /// The file's non-empty logs, one per day, sorted by day.
    public let importedLogs: [DayLog]
    /// Days that have a log both on the device and in the file.
    public let overlappingDays: Set<CalendarDay>
    /// Overlapping days whose existing log already equals the file's.
    private let unchangedDays: Set<CalendarDay>

    /// The days in the file that have data, sorted.
    public var days: [CalendarDay] { importedLogs.map(\.day) }
    public var firstDay: CalendarDay? { importedLogs.first?.day }
    public var lastDay: CalendarDay? { importedLogs.last?.day }
    public var isEmpty: Bool { importedLogs.isEmpty }

    /// - Parameters:
    ///   - existing: every log on the device.
    ///   - imported: the logs of the file, in file order. Empty logs are dropped. If the file
    ///     names a day twice, the later entry wins, as it would if the days were saved in order.
    public init(existing: [DayLog], imported: [DayLog]) {
        var byDay: [CalendarDay: DayLog] = [:]
        for log in imported {
            byDay[log.day] = log
        }
        importedLogs = byDay.values.filter { !$0.isEmpty }.sorted { $0.day < $1.day }

        let existingByDay = Dictionary(
            existing.filter { !$0.isEmpty }.map { ($0.day, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let overlaps = importedLogs.filter { existingByDay[$0.day] != nil }
        overlappingDays = Set(overlaps.map(\.day))
        unchangedDays = Set(overlaps.filter { existingByDay[$0.day] == $0 }.map(\.day))
    }

    /// The logs to save for `strategy`. Each one is new or overwrites the log of its day;
    /// days not in the result stay untouched.
    public func logsToWrite(_ strategy: ImportStrategy) -> [DayLog] {
        switch strategy {
        case .keepExisting:
            importedLogs.filter { !overlappingDays.contains($0.day) }
        case .replaceExisting:
            // A day that already holds exactly the file's log needs no write.
            importedLogs.filter { !unchangedDays.contains($0.day) }
        }
    }

    /// Counts for the message after the import.
    public func summary(_ strategy: ImportStrategy) -> ImportSummary {
        let overlaps = overlappingDays.count
        switch strategy {
        case .keepExisting:
            return ImportSummary(added: importedLogs.count - overlaps, replaced: 0, kept: overlaps)
        case .replaceExisting:
            return ImportSummary(added: importedLogs.count - overlaps, replaced: overlaps, kept: 0)
        }
    }
}

public struct ImportSummary: Equatable, Sendable {
    /// Days that had no log before.
    public var added: Int
    /// Days whose existing log was replaced by the file's.
    public var replaced: Int
    /// Days whose existing log was kept and the file's ignored.
    public var kept: Int

    public init(added: Int, replaced: Int, kept: Int) {
        self.added = added
        self.replaced = replaced
        self.kept = kept
    }
}
