import Foundation

public enum VideoSpeechSegmentation {
    public static func ranges(probabilities: [Float], frameDuration: Double, duration: Double) -> [ClosedRange<Double>] {
        let maximumRange = 15.0
        guard frameDuration > 0, frameDuration <= maximumRange, duration.isFinite, duration > 0 else { return [] }
        let minimumSpeech = 0.12
        let quietGap = 0.32
        var result: [ClosedRange<Double>] = []
        var start: Double?
        var lastSpeech = 0.0

        for (index, probability) in probabilities.enumerated() {
            let time = Double(index) * frameDuration
            guard time < duration else { break }
            let end = min(duration, Double(index + 1) * frameDuration)
            let continuing = start != nil && time - lastSpeech < quietGap
            if let begin = start, !continuing || end - begin > maximumRange {
                if lastSpeech - begin >= minimumSpeech { result.append(begin...lastSpeech) }
                start = nil
            }
            let threshold: Float = continuing ? 0.35 : 0.5
            if probability.isFinite, probability >= threshold {
                if start == nil { start = time }
                lastSpeech = end
            }
        }

        if let begin = start, lastSpeech - begin >= minimumSpeech { result.append(begin...lastSpeech) }
        return result
    }

    public static func ranges(energies: [Double], frameDuration: Double, duration: Double) -> [ClosedRange<Double>] {
        guard frameDuration > 0, duration.isFinite, duration > 0 else { return [] }
        var result: [ClosedRange<Double>] = [], start: Double?, lastSpeech = 0.0
        for (index, energy) in energies.enumerated() {
            let time = min(duration, Double(index) * frameDuration)
            if energy.isFinite, energy >= 0.008 {
                if start == nil { start = max(result.last?.upperBound ?? 0, time - 0.12) }
                lastSpeech = min(duration, time + frameDuration)
            }
            if let begin = start, (time - lastSpeech >= 0.45 || time - begin >= 15) {
                let end = min(duration, min(time + frameDuration, lastSpeech + 0.16))
                if end - begin >= 0.12 { result.append(begin...end) }
                start = nil
            }
        }
        if let begin = start, lastSpeech > begin { result.append(begin...min(duration, lastSpeech + 0.16)) }
        return result
    }
}
