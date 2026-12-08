import Foundation

/// The JSON export format, readable by humans and other apps:
///
/// ```json
/// { "format": "bloom-export", "version": 1, "exportedAt": "2026-11-12T08:00:00Z", "days": [ … ] }
/// ```
///
/// `days` holds one `DayLog` per logged day. Writing and reading live in the same type, so an
/// export can always be imported again.
public struct BloomExport: Codable, Equatable, Sendable {
    public static let formatName = "bloom-export"
    /// The newest version this build can read. Raise it only with a migration for older files.
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var days: [DayLog]

    public init(exportedAt: Date, days: [DayLog]) {
        format = Self.formatName
        version = Self.currentVersion
        self.exportedAt = exportedAt
        self.days = days
    }

    /// The file contents: pretty-printed JSON with sorted keys and ISO 8601 dates.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Reads a file written by `encoded()`. Checks `format` and `version` before anything else,
    /// so a file from a newer bloom fails with `.unsupportedVersion`, not a decoding error.
    public static func decode(_ data: Data) throws(BloomImportError) -> BloomExport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        guard let header = try? decoder.decode(Header.self, from: data),
              header.format == formatName,
              let version = header.version
        else { throw .notABloomExport }
        guard version == currentVersion else { throw .unsupportedVersion(version) }

        do {
            return try decoder.decode(BloomExport.self, from: data)
        } catch {
            throw .damaged
        }
    }

    /// Only the fields that say what the file is. Everything else may change between versions.
    private struct Header: Decodable {
        var format: String?
        var version: Int?
    }
}

public enum BloomImportError: Error, Equatable, Sendable {
    /// Not JSON, or JSON without `"format": "bloom-export"`.
    case notABloomExport
    /// Written by a newer bloom. Carries the file's version.
    case unsupportedVersion(Int)
    /// A bloom export whose days cannot be read, e.g. a broken date or an edited file.
    case damaged
}
