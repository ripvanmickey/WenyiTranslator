import CryptoKit
import Foundation
import AirTranslateCore

struct VideoSubtitleHistoryEntry: Identifiable, Sendable {
    let id: String
    let title: String
    let sourceLanguage: String
    let targetLanguage: String
    let input: String
    let provider: String
    let updatedAt: Date
    let completed: Bool

    fileprivate init(file: URL, document: VideoSubtitleDocument) {
        id = file.lastPathComponent
        let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title.isEmpty ? document.videoID : title
        sourceLanguage = document.sourceLanguage
        targetLanguage = document.targetLanguage
        input = document.input
        provider = document.provider
        updatedAt = document.updatedAt
        completed = document.completed
    }
}

enum VideoSubtitleCacheScope: Sendable {
    case video(String)
    case all

    func includes(_ videoID: String) -> Bool {
        switch self {
        case let .video(selected): selected == videoID
        case .all: true
        }
    }
}

actor VideoSubtitleCache {
    struct Checkpoint: Sendable {
        fileprivate let file: URL
        fileprivate let revision: UUID
    }

    private struct Snapshot: Codable {
        let document: VideoSubtitleDocument
        let revision: UUID?

        private enum CodingKeys: String, CodingKey { case checkpointRevision }

        init(document: VideoSubtitleDocument, revision: UUID?) {
            self.document = document
            self.revision = revision
        }

        init(from decoder: any Decoder) throws {
            document = try VideoSubtitleDocument(from: decoder)
            revision = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(UUID.self, forKey: .checkpointRevision)
        }

        func encode(to encoder: any Encoder) throws {
            try document.encode(to: encoder)
            var metadata = encoder.container(keyedBy: CodingKeys.self)
            try metadata.encodeIfPresent(revision, forKey: .checkpointRevision)
        }
    }

    private struct Update: Codable {
        enum Change: Codable {
            case recognition(nextRange: Int, cue: VideoSubtitleCue?)
            case translation(index: Int, text: String)
        }

        let revision: UUID
        let updatedAt: Date
        let change: Change
    }

    private static let snapshotLimit = 30_000_000
    private static let updatesLimit = 64_000_000

    let root: URL
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wenyi/VideoSubtitles", isDirectory: true)
    }
    func load(videoID: String, source: String, target: String, provider: String, input: String) throws -> VideoSubtitleDocument? {
        let file = url(videoID, source, target, provider, input)
        guard let result = try read(file),
              result.videoID == videoID, result.sourceLanguage == source, result.targetLanguage == target,
              result.provider == provider, result.input == input else { return nil }
        return repairingLegacyIndexTranslations(in: result)
    }

    /// List previously cached videos without depending on the current browser or model selection.
    func history() throws -> [VideoSubtitleHistoryEntry] {
        var entries: [VideoSubtitleHistoryEntry] = []
        for file in try cacheFiles() {
            try Task.checkCancellation()
            if let document = try? readHistoryDocument(file) {
                entries.append(.init(file: file, document: document))
            }
        }
        return entries
    }

    func remove(_ scope: VideoSubtitleCacheScope) throws -> (removed: Int, failed: Int) {
        guard FileManager.default.fileExists(atPath: root.path) else { return (0, 0) }
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw CocoaError(.fileReadNoPermission)
        }
        var removed = 0, failed = 0
        for file in try cacheFiles() {
            do {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                if case let .video(videoID) = scope {
                    // A damaged file has no reliable video ID. It can still be removed by Clear all.
                    guard let document = try? read(file), document.videoID == videoID,
                          file.lastPathComponent == url(for: document).lastPathComponent else { continue }
                }
                try removeUpdates(for: file)
                try FileManager.default.removeItem(at: file)
                removed += 1
            } catch {
                failed += 1
            }
        }
        return (removed, failed)
    }

    private func cacheFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ).filter { $0.lastPathComponent.wholeMatch(of: /[a-f0-9]{64}\.json/) != nil }
    }

    func load(_ entry: VideoSubtitleHistoryEntry) throws -> VideoSubtitleDocument? {
        try readHistoryDocument(root.appendingPathComponent(entry.id, isDirectory: false))
    }

    func save(_ document: VideoSubtitleDocument) throws {
        try writeSnapshot(document, to: url(for: document), revision: nil)
    }

    func beginPreparation(_ document: VideoSubtitleDocument) throws -> Checkpoint {
        let checkpoint = Checkpoint(file: url(for: document), revision: UUID())
        try writeSnapshot(document, to: checkpoint.file, revision: checkpoint.revision)
        return checkpoint
    }

    func recordRecognition(_ cue: VideoSubtitleCue?, nextRange: Int, updatedAt: Date, checkpoint: Checkpoint) throws {
        try append(.recognition(nextRange: nextRange, cue: cue), updatedAt: updatedAt, checkpoint: checkpoint)
    }

    func recordTranslation(_ text: String, at index: Int, updatedAt: Date, checkpoint: Checkpoint) throws {
        try append(.translation(index: index, text: text), updatedAt: updatedAt, checkpoint: checkpoint)
    }

    private func writeSnapshot(_ document: VideoSubtitleDocument, to file: URL, revision: UUID?) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(Snapshot(document: document, revision: revision)).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        // Old updates are ignored by revision even if the app stops before this cleanup.
        try? removeUpdates(for: file)
    }

    private func append(_ change: Update.Change, updatedAt: Date, checkpoint: Checkpoint) throws {
        let journal = updatesFile(for: checkpoint.file)
        let manager = FileManager.default
        if !manager.fileExists(atPath: journal.path) {
            guard manager.createFile(atPath: journal.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let values = try journal.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false else { throw CocoaError(.fileWriteNoPermission) }
        let handle = try FileHandle(forWritingTo: journal)
        defer { try? handle.close() }
        let offset = try handle.seekToEnd()
        // A leading newline lets a subsequent record survive a partial previous write.
        var record = Data([0x0A])
        record.append(try JSONEncoder().encode(Update(revision: checkpoint.revision, updatedAt: updatedAt, change: change)))
        guard offset + UInt64(record.count) <= UInt64(Self.updatesLimit) else { throw CocoaError(.fileWriteOutOfSpace) }
        try handle.write(contentsOf: record)
        try handle.synchronize()
    }

    private func removeUpdates(for file: URL) throws {
        let journal = updatesFile(for: file)
        guard let values = try? journal.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false else { return }
        try FileManager.default.removeItem(at: journal)
    }

    private func readHistoryDocument(_ file: URL) throws -> VideoSubtitleDocument? {
        guard let document = try read(file), !document.cues.isEmpty,
              file.lastPathComponent == url(for: document).lastPathComponent else { return nil }
        return repairingLegacyIndexTranslations(in: document)
    }

    private func repairingLegacyIndexTranslations(in document: VideoSubtitleDocument) -> VideoSubtitleDocument {
        guard document.provider == "index", document.sourceLanguage != document.targetLanguage else { return document }
        let context = document.input.hasPrefix("import:") ? nil : document.videoContext
            ?? .init(title: document.title == document.videoID ? nil : document.title)
        var repaired = document
        var requiresTranslation = false
        for (index, cue) in document.cues.enumerated() where !cue.translation.isEmpty {
            if VideoCaptionTranslationInput.isSuspiciousIndexTranslation(cue.translation, source: cue.source,
                                                                        videoContext: context) {
                repaired.cues[index].translation = ""
                requiresTranslation = true
            }
        }
        if requiresTranslation {
            repaired.completed = false
            repaired.reviewProgress = nil
        }
        return repaired
    }

    private func read(_ file: URL) throws -> VideoSubtitleDocument? {
        guard let data = try readData(file, limit: Self.snapshotLimit) else { return nil }
        let decoder = JSONDecoder()
        let snapshot = try decoder.decode(Snapshot.self, from: data)
        var document = snapshot.document
        guard let revision = snapshot.revision,
              let updates = try? readData(updatesFile(for: file), limit: Self.updatesLimit) else { return document }
        for line in updates.split(separator: 0x0A) {
            guard let update = try? decoder.decode(Update.self, from: Data(line)), update.revision == revision else { continue }
            switch update.change {
            case let .recognition(nextRange, cue):
                guard let progress = document.audioProgress, nextRange > 0, nextRange - 1 == progress.nextRange,
                      nextRange <= progress.ranges.count else { continue }
                if let cue { document.cues.append(cue) }
                document.audioProgress?.nextRange = nextRange
            case let .translation(index, text):
                guard document.cues.indices.contains(index) else { continue }
                document.cues[index].translation = text
            }
            document.updatedAt = update.updatedAt
        }
        return document
    }

    private func readData(_ file: URL, limit: Int) throws -> Data? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= limit else { return nil }
        let data = try Data(contentsOf: file)
        return data.count <= limit ? data : nil
    }

    private func updatesFile(for snapshot: URL) -> URL {
        snapshot.deletingPathExtension().appendingPathExtension("updates")
    }

    private func url(for document: VideoSubtitleDocument) -> URL {
        url(document.videoID, document.sourceLanguage, document.targetLanguage, document.provider, document.input)
    }

    private func url(_ parts: String...) -> URL {
        let key = SHA256.hash(data: Data((["v1"] + parts).joined(separator: "\u{0}").utf8))
            .map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(key + ".json")
    }
}
