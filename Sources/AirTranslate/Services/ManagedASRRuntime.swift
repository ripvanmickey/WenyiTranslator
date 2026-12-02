import CryptoKit
import Foundation

enum ManagedNemotronModel: Sendable {
    case streaming
    case transcribe

    var modelID: String { self == .streaming ? "nemotron" : "nemotronTranscribe" }
}

/// App-owned interpreter + per-user model data. No build-machine runtime or trial folder is needed.
enum ManagedASRRuntime {
    static let qwenModelID = "Qwen/Qwen3-ASR-0.6B"

    static var resources: URL { Bundle.main.resourceURL! }
    static var runtime: URL { resources.appendingPathComponent("ASRRuntime") }
    static var data: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wenyi/ASR", isDirectory: true)
    }
    static var available: Bool { FileManager.default.isExecutableFile(atPath: runtime.appendingPathComponent("bin/python3.12").path) }

    static func transcribeProfile(resourceRoot: URL? = nil, modelData: URL? = nil) -> URL? {
        let runtime = (resourceRoot ?? resources).appendingPathComponent("ASRRuntime")
        guard let requirements = try? Data(contentsOf: runtime.appendingPathComponent("requirements-transcribe.txt")) else {
            return nil
        }
        let version = SHA256.hash(data: requirements).map { String(format: "%02x", $0) }.joined()
        let installed = (modelData ?? data).appendingPathComponent("runtime/transcribe/" + version)
        let bundled = runtime.appendingPathComponent("packages/transcribe")
        return [installed, bundled].first { profile in
            let marker = profile.appendingPathComponent(".requirements")
            return (try? profile.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
                && (try? Data(contentsOf: marker)) == requirements
                && FileManager.default.fileExists(atPath: profile.appendingPathComponent("mlx/lib/mlx.metallib").path)
                && FileManager.default.fileExists(atPath: profile.appendingPathComponent("mlx_audio/stt/__init__.py").path)
        }
    }

    static func environment(engine: String, online: Bool = false, resourceRoot: URL? = nil, modelData: URL? = nil) -> [String: String] {
        let resources = resourceRoot ?? Self.resources
        let runtime = resources.appendingPathComponent("ASRRuntime")
        let data = modelData ?? Self.data
        // Deliberately do not inherit Python paths, user-site packages or Hugging Face tokens.
        let profile: String
        switch engine {
        case "qwen": profile = "qwen"
        case ManagedNemotronModel.transcribe.modelID: profile = "transcribe"
        default: profile = "legacy"
        }
        let packages = profile == "transcribe"
            ? transcribeProfile(resourceRoot: resources, modelData: data)
            : runtime.appendingPathComponent("packages/" + profile)
        var paths = packages.map { [$0.path] } ?? []
        if profile == "qwen" { paths.append(runtime.appendingPathComponent("packages/legacy").path) }
        paths.append(resources.appendingPathComponent("ASRProject").path)
        return ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8",
                "PYTHONHOME": runtime.path, "PYTHONPATH": paths.joined(separator: ":"),
                "PYTHONNOUSERSITE": "1", "PYTHONDONTWRITEBYTECODE": "1", "PYTHONUNBUFFERED": "1",
                "HF_HOME": data.appendingPathComponent("cache").path, "HF_HUB_OFFLINE": online ? "0" : "1",
                "WENYI_MANAGED_ASR": "1", "WENYI_ASR_RESOURCES": resources.path,
                "SSL_CERT_FILE": runtime.appendingPathComponent("cacert.pem").path, "PIP_CONFIG_FILE": "/dev/null"]
    }
    static func modelID(qwen: String) -> String {
        qwen == qwenModelID ? "qwen06" : "nemotron"
    }
    static func validate(_ id: String, resourceRoot: URL? = nil, modelData: URL? = nil) throws {
        guard ["nemotron", "qwen06", "multitalker", ManagedNemotronModel.transcribe.modelID].contains(id) else {
            throw LocalSpeechRecognitionError(message: "不支持的本地识别模型。")
        }
        let runtime = (resourceRoot ?? resources).appendingPathComponent("ASRRuntime")
        let data = modelData ?? Self.data
        guard FileManager.default.isExecutableFile(atPath: runtime.appendingPathComponent("bin/python3.12").path) else {
            throw LocalSpeechRecognitionError(message: "应用缺少内置识别组件，请重新安装完整版本。")
        }
        let ids = id == "multitalker" ? [id] : [id, "vad"]
        for key in ids {
            let base = data.appendingPathComponent("models/" + key)
            guard FileManager.default.fileExists(atPath: base.appendingPathComponent("ready.json").path),
                  FileManager.default.fileExists(atPath: base.appendingPathComponent(key == "multitalker" ? "files/multitalker-parakeet-streaming-0.6b-v1-Q8_0.gguf" : "files/config.json").path) else {
                throw LocalSpeechRecognitionError(message: "请先在语音识别设置的模型管理中下载或导入所选模型。")
            }
        }
        if id == ManagedNemotronModel.transcribe.modelID,
           transcribeProfile(resourceRoot: resourceRoot, modelData: data) == nil {
            throw LocalSpeechRecognitionError(message: AppText.ui(
                "请在语音识别的模型管理中为 Nemotron 3.5 Transcribe 下载运行组件。",
                "Download the Nemotron 3.5 Transcribe runtime in Speech Recognition model settings.",
                "音声認識のモデル設定で Nemotron 3.5 Transcribe の実行コンポーネントをダウンロードしてください。"
            ))
        }
    }
}
