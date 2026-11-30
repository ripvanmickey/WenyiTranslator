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
