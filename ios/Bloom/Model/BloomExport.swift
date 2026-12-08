import SwiftUI
import UniformTypeIdentifiers
import BloomKit

// The format itself (`BloomExport`) lives in BloomKit, next to its decoding and tests.

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(logs: [DayLog]) throws {
        data = try BloomExport(exportedAt: .now, days: logs).encoded()
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension BloomExport {
    /// Reads an export the user picked in the file importer.
    static func read(from url: URL) throws(BloomImportError) -> BloomExport {
        // Files from the picker live outside the sandbox and need scoped access.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BloomImportError.damaged
        }
        return try decode(data)
    }
}

extension BloomImportError {
    /// What the error alert says. Every case ends by saying that nothing changed.
    var message: String {
        switch self {
        case .notABloomExport:
            String(localized: "This file is not a bloom export. Nothing was imported.")
        case .unsupportedVersion:
            String(localized: "This export comes from a newer version of bloom. Update bloom and try again. Nothing was imported.")
        case .damaged:
            String(localized: "The file could not be read. Nothing was imported.")
        }
    }
}
