import Foundation

enum QwenTranslationModel: String, CaseIterable, Identifiable, Sendable {
    case off
    case liveTranslateFlashRealtime = "qwen3.8-livetranslate-flash-realtime"
    case audio31RealtimePlus = "qwen-audio-3.1-realtime-plus"

    static let selectableCases: [QwenTranslationModel] = [
        .liveTranslateFlashRealtime,
        .audio31RealtimePlus,
    ]

    var id: String { rawValue }
    var isEnabled: Bool { self != .off }

    var title: String {
        switch self {
        case .off: AppText.localized(english: "Off", korean: "끔", japanese: "オフ", chineseSimplified: "关闭")
        case .liveTranslateFlashRealtime: "Qwen3.8 LiveTranslate"
        case .audio31RealtimePlus: "Qwen Audio 3.1 Realtime Plus"
        }
    }

    // 워크스페이스는 고정된 싱가포르 서비스 호스트의 단일 DNS 레이블이다.
    static func isValidWorkspaceID(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$", options: .regularExpression) == value.startIndex..<value.endIndex
    }
}

enum QwenCaptionTextUpdate: Equatable, Sendable {
    case delta
    case snapshot
    case final
}

enum QwenCaptionEvent: Equatable, Sendable {
    case sourceStarted(String)
    case link(inputID: String, outputID: String)
    case source(id: String, text: String, update: QwenCaptionTextUpdate)
    case translation(id: String, text: String, update: QwenCaptionTextUpdate)
    case cancelTranslation(String)
}

struct QwenCaptionText {
    private(set) var text = ""
    private(set) var isFinal = false

    mutating func receive(_ value: String, update: QwenCaptionTextUpdate) {
        guard !isFinal else { return }
        switch update {
        case .delta: text += value
        case .snapshot: text = value
        case .final:
            text = value
            isFinal = true
        }
    }
}

struct QwenCaptionTurn {
    let id = UUID()
    let createdAt: Date
    let order: Int
    var source = QwenCaptionText()
    var translation = QwenCaptionText()
}

/// Input and output item IDs are separate. The server's item link establishes the pair.
struct QwenCaptionTurns {
    private var inputTurns: [String: QwenCaptionTurn] = [:]
    private var inputByOutputID: [String: String] = [:]
    private var outputByInputID: [String: String] = [:]
    private var pendingOutputs: [String: QwenCaptionText] = [:]
    private var pendingOutputIDs: [String] = []
    private var nextOrder = 0

    mutating func beginConnection() {
        inputTurns.removeAll()
        inputByOutputID.removeAll()
        outputByInputID.removeAll()
        pendingOutputs.removeAll()
        pendingOutputIDs.removeAll()
    }

    mutating func receive(_ event: QwenCaptionEvent, now: Date = .now) -> QwenCaptionTurn? {
        switch event {
        case .sourceStarted(let id):
            guard inputTurns[id] == nil else { return nil }
            return registerSource(id, now: now)
        case let .link(inputID, outputID):
            guard inputByOutputID[outputID] == nil, outputByInputID[inputID] == nil else { return nil }
            inputByOutputID[outputID] = inputID
            outputByInputID[inputID] = outputID
            guard var turn = inputTurns[inputID], let output = takePendingOutput(outputID) else { return nil }
            turn.translation = output
            inputTurns[inputID] = turn
            return turn
        case let .source(id, text, update):
            var turn = inputTurns[id] ?? registerSource(id, now: now)
            turn.source.receive(text, update: update)
            inputTurns[id] = turn
            return turn
        case let .translation(id, text, update):
            return updateOutput(id, text: text, update: update)
        case .cancelTranslation(let id):
            return updateOutput(id, text: "", update: .final)
        }
    }

    private mutating func registerSource(_ id: String, now: Date) -> QwenCaptionTurn {
        var turn = QwenCaptionTurn(createdAt: now, order: nextOrder)
        nextOrder += 1
        if let outputID = outputByInputID[id], let output = takePendingOutput(outputID) {
            turn.translation = output
        }
        inputTurns[id] = turn
        return turn
    }

    private mutating func updateOutput(
        _ id: String,
        text: String,
        update: QwenCaptionTextUpdate
    ) -> QwenCaptionTurn? {
        if let inputID = inputByOutputID[id], var turn = inputTurns[inputID] {
            turn.translation.receive(text, update: update)
            inputTurns[inputID] = turn
            return turn
        }
        if pendingOutputs[id] == nil {
            pendingOutputIDs.append(id)
            if pendingOutputIDs.count > 128 {
                pendingOutputs.removeValue(forKey: pendingOutputIDs.removeFirst())
            }
        }
        pendingOutputs[id, default: QwenCaptionText()].receive(text, update: update)
        return nil
    }

    private mutating func takePendingOutput(_ id: String) -> QwenCaptionText? {
        guard let text = pendingOutputs.removeValue(forKey: id) else { return nil }
        pendingOutputIDs.removeAll { $0 == id }
        return text
    }
}
