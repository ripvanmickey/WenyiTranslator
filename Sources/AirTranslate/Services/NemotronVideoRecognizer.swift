import AVFoundation
import CoreMedia
import Darwin
import Foundation
import AirTranslateCore

enum NemotronModelPause: LocalizedError {
    case conflict(String)
    case inspectionUnavailable

    var errorDescription: String? {
        switch self {
        case let .conflict(model):
            AppText.ui("Nemotron 30B 已暂停。检测到 \(model) 正在运行。请卸载该模型后继续。",
                       "Nemotron 30B paused because \(model) is running. Unload it to continue.",
                       "\(model) の実行を検出したため、Nemotron 30B を一時停止しました。モデルをアンロードしてから再開してください。")
        case .inspectionUnavailable:
            AppText.ui("Nemotron 30B 已暂停，无法确认本机大模型运行状态。请重试。",
                       "Nemotron 30B paused because local model activity could not be checked. Try again.",
                       "ローカルモデルの実行状態を確認できないため、Nemotron 30B を一時停止しました。再試行してください。")
        }
    }
}

/// A private local worker per preload job: no microphone capture, live queue
/// dropping, credentials, or network requests. Load weights once, then await each
/// phrase and its consumer before advancing the original media timeline.
final class NemotronVideoRecognizer: @unchecked Sendable {
    private let model: ManagedNemotronModel
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private struct Reply: Decodable {
        let type: String
        let id: Int?
        let text: String?
        let words: [VideoSubtitleWord]?
        let message: String?
        let code: String?
    }

    static func validate(resources: URL = ManagedASRRuntime.resources, modelData: URL = ManagedASRRuntime.data,
                         model: ManagedNemotronModel = .streaming) throws {
        do { try ManagedASRRuntime.validate(model.modelID, resourceRoot: resources, modelData: modelData) }
        catch {
            if model == .transcribe { throw VideoPreloadProblem(message: error.localizedDescription) }
            throw VideoPreloadProblem(message: AppText.ui("请先在设置 → 通用 → 语音识别引擎中下载或导入 Nemotron 模型。", "Download or import Nemotron in Settings → General → Speech Recognition Engine first.", "先に「設定 → 一般 → 音声認識エンジン」で Nemotron モデルをダウンロードまたは読み込んでください。"))
        }
        guard FileManager.default.fileExists(atPath: resources.appendingPathComponent("NemotronFileBridge.py").path) else {
            throw VideoPreloadProblem(message: AppText.ui("应用缺少本地音轨识别组件，请更新完整安装包。", "The local audio-recognition component is missing. Update the complete app package.", "ローカル音声認識コンポーネントがありません。完全なアプリパッケージに更新してください。"))
        }
    }

    init(resources: URL, modelData: URL, language: LanguageOption, directory: URL,
         model: ManagedNemotronModel = .streaming) throws {
        try Self.validate(resources: resources, modelData: modelData, model: model)
        self.model = model
        process.executableURL = resources.appendingPathComponent("ASRRuntime/bin/python3.12")
        process.arguments = ["-u", resources.appendingPathComponent("NemotronFileBridge.py").path,
                             "--runtime", modelData.path, "--language", language.id, "--scratch-root", directory.path,
                             "--engine", model.modelID]
        process.environment = ManagedASRRuntime.environment(engine: model.modelID, resourceRoot: resources, modelData: modelData)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let fd = output.fileHandleForReading.fileDescriptor
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }
    func start() async throws {
        try process.run()
        let reply = try await readReply(timeout: model == .transcribe ? 240 : 120)
        guard reply.type == "ready" else { throw VideoSubtitleError.invalidAudio }
    }
    func stop() {
        if process.isRunning { process.terminate() }
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
    }

    func stopAndWait() async throws {
        stop()
        let deadline = ContinuousClock.now + .seconds(5)
        while process.isRunning {
            guard ContinuousClock.now < deadline else {
                throw VideoPreloadProblem(message: AppText.ui(
                    "Nemotron 30B 尚未退出，已暂停本地翻译。请稍后继续。",
                    "Nemotron 30B is still exiting. Local translation is paused. Resume once it has stopped.",
                    "Nemotron 30B の終了を待っています。ローカル翻訳は一時停止中です。終了後に再開してください。"))
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
    deinit { stop() }

    func transcribe(_ asset: AVAsset, range: VideoAudioRange, index: Int, directory: URL,
                    wordTimestamps: Bool = true, prompt: String? = nil) async throws -> VideoAudioRecognition {
        let file = directory.appendingPathComponent("nemotron-\(UUID().uuidString).f32")
        defer { try? FileManager.default.removeItem(at: file) }
        let pcm = try await Self.readPCM(asset, range: range)
        guard !pcm.isEmpty else { return .init(text: "") }
        try pcm.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        var fields: [String: Any] = ["id": index, "file": file.path, "word_timestamps": wordTimestamps]
        if let prompt { fields["prompt"] = prompt }
        var request = try JSONSerialization.data(withJSONObject: fields)
        request.append(0x0A)
        do {
            try input.fileHandleForWriting.write(contentsOf: request)
        } catch {
            if model == .transcribe {
                do { _ = try await readReply(timeout: 0.2) }
                catch let pause as NemotronModelPause { throw pause }
                catch { /* The pipe's write error still applies. */ }
            }
            throw error
        }
        let reply = try await readReply(timeout: 120)
        guard reply.type == "text", reply.id == index, let text = reply.text else { throw VideoSubtitleError.invalidAudio }
        return .init(text: text, words: reply.words ?? [])
    }

    private func readReply(timeout: TimeInterval) async throws -> Reply {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            try Task.checkCancellation()
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer.prefix(upTo: newline)
                buffer.removeSubrange(...newline)
                let reply = try JSONDecoder().decode(Reply.self, from: line)
                if reply.type == "error" {
                    if reply.code == "local_model_conflict", let modelName = reply.message {
                        throw NemotronModelPause.conflict(modelName)
                    }
                    if reply.code == "local_model_check_failed" {
                        throw NemotronModelPause.inspectionUnavailable
                    }
                    throw VideoPreloadProblem(message: AppText.ui("Nemotron 本地识别失败：", "Nemotron local recognition failed: ", "Nemotron ローカル認識に失敗しました：") + (reply.message ?? ""))
                }
                return reply
            }
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = bytes.withUnsafeMutableBytes { Darwin.read(output.fileHandleForReading.fileDescriptor, $0.baseAddress!, $0.count) }
            if count > 0 {
                buffer.append(contentsOf: bytes.prefix(count))
                guard buffer.count <= 65536 else { throw VideoSubtitleError.invalidAudio }
                continue
            }
            guard process.isRunning, Date() < deadline else {
                throw VideoPreloadProblem(message: AppText.ui("Nemotron 本地识别超时或进程已退出，请重试。", "Nemotron timed out or exited. Try again.", "Nemotron がタイムアウトしたか終了しました。再試行してください。"))
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    static func readPCM(_ asset: AVAsset, range: VideoAudioRange) async throws -> Data {
        guard range.start.isFinite, range.end.isFinite, range.start >= 0, range.end > range.start, range.end - range.start <= 15.1,
              let track = try await asset.loadTracks(withMediaType: .audio).first else { throw VideoSubtitleError.invalidAudio }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: range.start, preferredTimescale: 16000),
                                      duration: CMTime(seconds: range.end - range.start, preferredTimescale: 16000))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        guard reader.canAdd(output) else { throw VideoSubtitleError.invalidAudio }
        reader.add(output)
        guard reader.startReading() else { throw VideoSubtitleError.invalidAudio }
        defer { reader.cancelReading() }
        var pcm = Data()
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            guard pcm.count + length <= 16_000 * 16 * 4 else { throw VideoSubtitleError.invalidAudio }
            var data = Data(count: length)
            let status = data.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            guard status == noErr else { throw VideoSubtitleError.invalidAudio }
            pcm.append(data)
        }
        guard reader.status == .completed else { throw VideoSubtitleError.invalidAudio }
        return pcm
    }
}
