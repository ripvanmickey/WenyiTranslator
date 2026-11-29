import AirTranslateCore
import ArgmaxCore
import AVFoundation
@preconcurrency import WhisperKit

/// A job-local WhisperKit instance reads only requested intervals from the media asset.
actor VideoSubtitleAudioVerifier {
    private let asset: AVURLAsset
    private let language: LanguageOption
    private let modelFolder: String
    private let modelBase: URL
    private let model: String
    private var kit: WhisperKit?
    private var duration: Double?
    private var isVerifying = false

    init(file: URL, language: LanguageOption, modelFolder: String, modelBase: URL, model: String) {
        asset = AVURLAsset(url: file)
        self.language = language
        self.modelFolder = modelFolder
        self.modelBase = modelBase
        self.model = model
    }

    func evidence(for range: VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence {
        try Task.checkCancellation()
        guard !isVerifying, range.start.isFinite, range.end.isFinite, range.start >= 0,
              range.end > range.start, range.end - range.start <= 15.1 else {
            throw VideoSubtitleError.invalidAudio
        }
        isVerifying = true
        defer { isVerifying = false }

        let duration: Double
        if let cached = self.duration {
            duration = cached
        } else {
            duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0, duration <= 10_800 else {
                throw VideoSubtitleError.invalidAudio
            }
            self.duration = duration
        }
        guard range.start < duration else { throw VideoSubtitleError.invalidAudio }
        let clip = VideoAudioRange(start: range.start, end: min(range.end, duration))
        let pcm = try await NemotronVideoRecognizer.readPCM(asset, range: clip)
        try Task.checkCancellation()
        guard pcm.count.isMultiple(of: MemoryLayout<Float>.size) else { throw VideoSubtitleError.invalidAudio }
        guard !pcm.isEmpty else { return .init(text: "", words: []) }
        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }

        let kit = try await loadModel()
        let languageCode = String(language.id.prefix(2)).lowercased()
        let options = DecodingOptions(task: .transcribe, language: languageCode,
            temperatureFallbackCount: 0, detectLanguage: false, skipSpecialTokens: true,
            wordTimestamps: true, windowClipTime: 0, concurrentWorkerCount: 1)
        let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
        try Task.checkCancellation()

        let segments = results.flatMap(\.segments).filter { $0.noSpeechProb < 0.6 }
        let clipDuration = min(clip.end - clip.start, Double(samples.count) / 16_000)
        let words = segments.flatMap { $0.words ?? [] }.compactMap { timing -> VideoSubtitleWord? in
            let start = Double(timing.start)
            let end = Double(timing.end)
            guard start.isFinite, end.isFinite, start >= 0, start < clipDuration,
                  end > start, end <= clipDuration + 0.1 else { return nil }
            return .init(text: timing.word, start: clip.start + start, end: clip.start + min(end, clipDuration))
        }
        // A matching term in the padding cannot confirm the edit without timed words.
        guard !words.isEmpty else { return .init(text: "") }
        return .init(text: segments.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines), words: words)
    }

    static func validateModel(folder: String, base: URL, model: String) throws {
        _ = try localTokenizer(folder: folder, base: base, model: model)
    }

    private static func localTokenizer(folder: String, base: URL, model: String) throws -> URL {
        let weights = URL(fileURLWithPath: folder, isDirectory: true)
        guard ["tiny", "base", "small"].contains(model), !folder.isEmpty,
              WhisperModelFiles.isUsable(folder: weights, model: model) else {
            throw missingModel
        }
        let paths = [base.appendingPathComponent("models/openai/whisper-" + model), weights,
                     weights.appendingPathComponent("models/openai/whisper-" + model), base]
        guard let tokenizer = paths.first(where: { directory in
            ["tokenizer.json", "tokenizer_config.json"].allSatisfy {
                FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0).path)
            }
        }) else { throw missingModel }
        return tokenizer
    }

    private static var missingModel: VideoPreloadProblem {
        VideoPreloadProblem(message: AppText.ui(
            "高级审查需要本机 WhisperKit 模型。请先在语音识别设置中准备模型。",
            "Advanced review needs a local WhisperKit model. Prepare one in Speech Recognition settings.",
            "詳細確認には端末内の WhisperKit モデルが必要です。音声認識設定でモデルを準備してください。"))
    }

    private func loadModel() async throws -> WhisperKit {
        if let kit { return kit }
        let tokenizer = try Self.localTokenizer(folder: modelFolder, base: modelBase, model: model)
        // Verify the same tokenizer locally before passing it to WhisperKit, which otherwise falls back to the Hub.
        do { _ = try await AutoTokenizerWrapper.from(modelFolder: tokenizer) }
        catch is CancellationError { throw CancellationError() }
        catch { throw Self.missingModel }
        try Task.checkCancellation()
        let config = WhisperKitConfig(downloadBase: modelBase, modelFolder: modelFolder,
            tokenizerFolder: tokenizer,
            computeOptions: ModelComputeOptions(audioEncoderCompute: .cpuAndNeuralEngine,
                                                textDecoderCompute: .cpuAndNeuralEngine),
            verbose: false, prewarm: false, load: true, download: false)
        let loaded = try await WhisperKit(config)
        try Task.checkCancellation()
        guard loaded.modelVariant.description == model else { throw Self.missingModel }
        kit = loaded
        return loaded
    }
}
