import CryptoKit
import Foundation
import AirTranslateCore

struct VideoPreloadProblem: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

enum VideoProcess {
    static func run(_ executable: URL, arguments: [String], environment: [String: String]? = nil,
                    directory: URL, timeout: TimeInterval = 180,
                    describeFailure: (@Sendable (String) -> VideoPreloadProblem)? = nil) async throws -> Data {
        try Task.checkCancellation()
        let output = directory.appendingPathComponent(UUID().uuidString + ".stdout")
        let errors = directory.appendingPathComponent(UUID().uuidString + ".stderr")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        FileManager.default.createFile(atPath: errors.path, contents: nil)
        let stdout = try FileHandle(forWritingTo: output), stderr = try FileHandle(forWritingTo: errors)
        let process = Process()
        process.executableURL = executable; process.arguments = arguments
        process.environment = environment
        process.standardOutput = stdout; process.standardError = stderr
        defer {
            if process.isRunning { process.terminate() }
            try? stdout.close(); try? stderr.close()
            try? FileManager.default.removeItem(at: output)
            try? FileManager.default.removeItem(at: errors)
        }
        try process.run()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            try Task.checkCancellation()
            guard Date() < deadline else { throw VideoPreloadProblem(message: AppText.ui("视频处理超时，请重试。", "Video processing timed out. Try again.", "動画処理がタイムアウトしました。再試行してください。")) }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        try stdout.close(); try stderr.close()
        guard process.terminationStatus == 0 else {
            if let describeFailure { throw describeFailure(failureTail(in: errors)) }
            throw VideoPreloadProblem(message: AppText.ui("视频组件无法运行，请重试。", "A video tool failed. Try again.", "動画ツールの実行に失敗しました。再試行してください。"))
        }
        let size = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= 20_000_000 else { throw VideoPreloadProblem(message: AppText.ui("视频信息过大。", "Video metadata is too large.", "動画情報が大きすぎます。")) }
        return try Data(contentsOf: output)
    }

    private static func failureTail(in file: URL) -> String {
        let limit = 16_384
        guard let input = try? FileHandle(forReadingFrom: file) else { return "" }
        defer { try? input.close() }
        guard let size = try? input.seekToEnd() else { return "" }
        let count = min(UInt64(limit), size)
        guard count > 0,
              (try? input.seek(toOffset: size - count)) != nil,
              let bytes = try? input.read(upToCount: Int(count)) else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Downloads fixed, checksum-verified official releases into the app's own data folder.
/// No browser cookies, shell profile, user Python packages or saved credentials are inherited.
actor VideoMediaTools {
    static let shared = VideoMediaTools()
    static let downloaderURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/download/2026.11.23/yt-dlp")!
    static let downloaderSHA = "e8665ed64d6b9172773e812f891fb707a0cb1ee8d9ef4fc1acb00cabee4c5256"
    static let denoURL = URL(string: "https://github.com/denoland/deno/releases/download/v2.9.8/deno-aarch64-apple-darwin.zip")!
    static let denoSHA = "9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e"
    let root: URL
    private let python: URL
    private let environment: [String: String]
    private let session: URLSession

    init(root: URL? = nil, python: URL? = nil, environment: [String: String]? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wenyi/VideoTools/2026.11.23-2.9.8", isDirectory: true)
        self.python = python ?? ManagedASRRuntime.runtime.appendingPathComponent("bin/python3.12")
        self.environment = environment ?? ManagedASRRuntime.environment(engine: "nemotron", online: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60; configuration.timeoutIntervalForResource = 300
        session = URLSession(configuration: configuration)
    }

    func prepare() async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            throw VideoPreloadProblem(message: AppText.ui("应用缺少内置视频处理运行组件，请使用完整测试安装包。", "Video processing components are missing. Use the complete app package.", "動画処理コンポーネントがありません。完全なアプリパッケージを使用してください。"))
        }
        let downloader = root.appendingPathComponent("yt-dlp")
        if !validFile(downloader, hash: Self.downloaderSHA) {
            try await download(Self.downloaderURL, hash: Self.downloaderSHA, to: downloader)
        }
        let archive = root.appendingPathComponent("deno.zip")
        let deno = root.appendingPathComponent("deno")
        let marker = root.appendingPathComponent("deno.sha256")
        let installedHash = try? String(contentsOf: marker, encoding: .utf8)
        if !FileManager.default.isExecutableFile(atPath: deno.path) || installedHash == nil || !validFile(deno, hash: installedHash!) {
            if !validFile(archive, hash: Self.denoSHA) { try await download(Self.denoURL, hash: Self.denoSHA, to: archive) }
            _ = try await VideoProcess.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: ["-x", "-k", archive.path, root.path], directory: root)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: deno.path)
            try digest(deno).write(to: marker, atomically: true, encoding: .utf8)
        }
    }

    func subtitles(for video: YouTubeVideoReference, language: String, directory: URL) async throws -> (context: VideoTranscriptionContext, cues: [VideoSubtitleCue]) {
        try await prepare()
        let result = try await execute(video, extra: ["--skip-download", "--write-subs", "--write-auto-subs",
            "--sub-langs", language + ".*", "--sub-format", "vtt", "--write-info-json"], directory: directory)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        guard let file = files.filter({ $0.pathExtension == "vtt" }).sorted(by: {
            func rank(_ file: URL) -> Int {
                if file.lastPathComponent == "media.\(language).vtt" { return 0 }
                if file.lastPathComponent == "media.\(language)-orig.vtt" { return 1 }
                return 2
            }
            return rank($0) == rank($1) ? $0.lastPathComponent < $1.lastPathComponent : rank($0) < rank($1)
        }).first else {
            throw VideoPreloadProblem(message: AppText.ui("此视频没有所选原文语言的字幕。可导入 SRT／VTT，或选择 OpenAI 音轨识别。", "This video has no captions in the selected source language. Import SRT / VTT or choose OpenAI audio recognition.", "選択した原文言語の字幕がありません。SRT／VTT を読み込むか、OpenAI 音声認識を選択してください。"))
        }
        return (result, try VideoSubtitleTimeline.parse(Data(contentsOf: file)))
    }

    func audio(for video: YouTubeVideoReference, directory: URL) async throws -> (context: VideoTranscriptionContext, url: URL) {
        try await prepare()
        let context = try await execute(video, extra: ["-f", "bestaudio[ext=m4a]", "--write-info-json", "--max-filesize", "600M"], directory: directory)
        let file = directory.appendingPathComponent("media.m4a")
        guard FileManager.default.fileExists(atPath: file.path) else { throw VideoSubtitleError.invalidAudio }
        return (context, file)
    }

    func context(for video: YouTubeVideoReference, directory: URL) async throws -> VideoTranscriptionContext {
        try await prepare()
        return try await execute(video, extra: ["--skip-download", "--write-info-json"], directory: directory,
                                 limitsPreloadDuration: false)
    }

    private func execute(_ video: YouTubeVideoReference, extra: [String], directory: URL,
                         limitsPreloadDuration: Bool = true) async throws -> VideoTranscriptionContext {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filter = limitsPreloadDuration ? ["--match-filter", "!is_live & duration <= 10800"] : []
        let args = [root.appendingPathComponent("yt-dlp").path,
            "--ignore-config", "--no-playlist", "--no-progress", "--no-warnings", "--no-cache-dir",
            "--socket-timeout", "30", "--retries", "2", "--js-runtimes", "deno:" + root.appendingPathComponent("deno").path,
            "--paths", directory.path, "-o", "media.%(ext)s"] + filter + extra + ["--", video.url.absoluteString]
        _ = try await VideoProcess.run(python, arguments: args, environment: environment, directory: directory,
                                       timeout: 900, describeFailure: Self.downloaderFailure)
        let infoFile = directory.appendingPathComponent("media.info.json")
        guard let size = try? infoFile.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 20_000_000,
              let data = try? Data(contentsOf: infoFile),
              let metadata = try? JSONDecoder().decode(Metadata.self, from: data) else { return .init() }
        if limitsPreloadDuration, metadata.isLive == true {
            throw VideoPreloadProblem(message: AppText.ui("直播暂不支持提前生成完整字幕，请使用实时聆听。", "Live streams cannot be preloaded. Use live listening instead.", "ライブ配信の字幕は事前準備できません。リアルタイムの音声認識を使用してください。"))
        }
        return .init(title: metadata.title ?? "", summary: metadata.description ?? "", keywords: metadata.tags ?? [])
    }

    static func downloaderFailure(_ stderr: String) -> VideoPreloadProblem {
        // Match known errors without exposing command output, URLs, or local paths in the UI.
        let detail = stderr.lowercased().replacingOccurrences(of: "’", with: "'")
        let message: String
        if detail.contains("sign in to confirm you're not a bot") {
            message = AppText.ui(
                "YouTube 要求登录验证后才提供音轨或字幕。闻译独立读取公开媒体，可导入已有的 SRT／VTT。",
                "YouTube requires a sign-in check for this audio or captions. Wenyi reads public media separately. You can import an SRT or VTT file.",
                "YouTube が音声または字幕の取得にログイン確認を求めています。聞訳は公開メディアを独立して取得します。SRT／VTT を読み込めます。")
        } else if detail.contains("http error 429") || detail.contains("rate-limited") {
            message = AppText.ui(
                "YouTube 暂时限制了获取请求，请稍后重试。",
                "YouTube has temporarily limited these requests. Try again later.",
                "YouTube が取得リクエストを一時的に制限しています。しばらくしてから再試行してください。")
        } else if detail.contains("private video") || detail.contains("members-only")
                    || detail.contains("sign in to confirm your age") || detail.contains("not available in your country") {
            message = AppText.ui(
                "YouTube 对这个视频限制了公开访问。可导入已有的 SRT／VTT。",
                "YouTube restricts public access to this video. You can import an SRT or VTT file.",
                "この動画への公開アクセスは YouTube によって制限されています。SRT／VTT を読み込めます。")
        } else if detail.contains("unable to download video subtitles") || detail.contains("unable to download subtitles") {
            message = AppText.ui(
                "YouTube 的字幕下载失败。可尝试音轨识别，或导入已有的 SRT／VTT。",
                "YouTube captions could not be downloaded. Try audio recognition, or import an SRT or VTT file.",
                "YouTube の字幕をダウンロードできませんでした。音声認識を試すか、SRT／VTT を読み込んでください。")
        } else if detail.contains("http error 403") {
            message = AppText.ui(
                "YouTube 拒绝了闻译的媒体下载请求（HTTP 403）。可稍后重试，或导入已有的 SRT／VTT。",
                "YouTube refused Wenyi's media download (HTTP 403). Try again later or import an SRT or VTT file.",
                "YouTube が聞訳からのメディア取得を拒否しました（HTTP 403）。後で再試行するか、SRT／VTT を読み込んでください。")
        } else if detail.contains("requested format is not available") {
            message = AppText.ui(
                "YouTube 未提供可用的音轨格式。可改用 YouTube 已有字幕，或导入 SRT／VTT。",
                "YouTube did not provide a usable audio format. Try existing YouTube captions, or import an SRT or VTT file.",
                "YouTube から利用可能な音声形式を取得できませんでした。既存の YouTube 字幕を使うか、SRT／VTT を読み込んでください。")
        } else if detail.contains("nodename nor servname provided") || detail.contains("failed to resolve")
                    || detail.contains("network is unreachable") || detail.contains("connection timed out") {
            message = AppText.ui(
                "闻译无法连接 YouTube，请检查网络后重试。",
                "Wenyi could not connect to YouTube. Check your connection and try again.",
                "聞訳から YouTube に接続できませんでした。ネットワークを確認して再試行してください。")
        } else {
            message = AppText.ui(
                "无法获取此视频的公开音轨或字幕。请确认视频可公开访问，或导入已有的 SRT／VTT。",
                "Cannot fetch public audio or captions. Check video access, or import an SRT or VTT file.",
                "公開音声または字幕を取得できません。動画へのアクセスを確認するか、SRT／VTT を読み込んでください。")
        }
        return VideoPreloadProblem(message: message)
    }

    private struct Metadata: Decodable {
        var title: String?
        var description: String?
        var tags: [String]?
        var isLive: Bool?

        enum CodingKeys: String, CodingKey {
            case title, description, tags
            case isLive = "is_live"
        }
    }

    private func download(_ url: URL, hash: String, to destination: URL) async throws {
        let (temporary, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              try digest(temporary) == hash else { throw VideoPreloadProblem(message: AppText.ui("视频组件下载或完整性校验失败，请重试。", "Video tools could not be downloaded or verified. Try again.", "動画ツールのダウンロードまたは検証に失敗しました。再試行してください。")) }
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.moveItem(at: temporary, to: destination)
    }
    private func validFile(_ file: URL, hash: String) -> Bool { (try? digest(file)) == hash }
    private func digest(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url); defer { try? file.close() }
        var hasher = SHA256()
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty { hasher.update(data: data) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
