import SwiftUI
import UniformTypeIdentifiers

/// Everything worth keeping, as one JSON file: every log entry, the body profile and goals.
/// Exported from Settings (e.g. to iCloud Drive) and imported back, merging by id.
nonisolated struct Backup: Codable {
    var version = 1
    var exportedAt: Date
    var entries: [LogEntry]
    var profile: ProfileStore.Profile?
    var goals: GoalsStore.Goals?
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var backup: Backup

    init(backup: Backup) {
        self.backup = backup
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        backup = try Self.decoder.decode(Backup.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try Self.encoder.encode(backup))
    }

    static func read(from url: URL) throws -> Backup {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try decoder.decode(Backup.self, from: Data(contentsOf: url))
    }

    static var defaultFilename: String {
        "Everything App backup \(Date.now.formatted(.iso8601.year().month().day()))"
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
