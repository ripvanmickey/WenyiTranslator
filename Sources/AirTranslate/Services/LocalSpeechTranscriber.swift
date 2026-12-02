import AVFoundation

protocol LocalSpeechTranscriber: AnyObject, Sendable {
    func append(_ sample: CMSampleBuffer)
    func stop()
    func setPaused(_ value: Bool)
    func diagnosticsSummary() -> String
}

struct LocalSpeechRecognitionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum NemotronModelPause: LocalizedError {
    case conflict(String)
    case inspectionUnavailable

    init?(code: String?, message: String?) {
        switch code {
        case "local_model_conflict":
            guard let message else { return nil }
            self = .conflict(message)
        case "local_model_check_failed":
            self = .inspectionUnavailable
        default:
            return nil
        }
    }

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

enum LocalSpeechAudio {
    static func floatSamples(_ sample: CMSampleBuffer) -> [Float]? {
        guard let description = CMSampleBufferGetFormatDescription(sample),
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mSampleRate == 16_000, format.mChannelsPerFrame == 1,
              let block = CMSampleBufferGetDataBuffer(sample) else { return nil }
        let frames = CMSampleBufferGetNumSamples(sample)
        let bytes = CMBlockBufferGetDataLength(block)
        let bytesPerFrame = Int(format.mBytesPerFrame)
        guard frames > 0, bytesPerFrame > 0, bytes / bytesPerFrame >= frames else { return nil }
        var data = Data(count: bytes)
        let status = data.withUnsafeMutableBytes { raw in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: raw.baseAddress!)
        }
        guard status == noErr else { return nil }
        return data.withUnsafeBytes { raw in
            if format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 {
                return Array(raw.bindMemory(to: Float.self).prefix(frames))
            }
            if format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0, format.mBitsPerChannel == 16 {
                return raw.bindMemory(to: Int16.self).prefix(frames).map { Float($0) / 32_768 }
            }
            return nil
        }
    }
}
