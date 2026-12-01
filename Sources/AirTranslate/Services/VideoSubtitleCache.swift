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
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = url(for: document)
        try JSONEncoder().encode(document).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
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
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= 30_000_000 else { return nil }
        let data = try Data(contentsOf: file)
        guard data.count <= 30_000_000 else { return nil }
        return try JSONDecoder().decode(VideoSubtitleDocument.self, from: data)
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
