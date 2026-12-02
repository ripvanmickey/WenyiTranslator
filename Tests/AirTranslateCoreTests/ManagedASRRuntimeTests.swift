import CryptoKit
import Foundation
import Testing
@testable import AirTranslate

struct ManagedASRRuntimeTests {
    @Test func transcribeUsesOnlyAnInstalledProfileForTheCurrentRequirements() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let resources = root.appendingPathComponent("Resources")
        let modelData = root.appendingPathComponent("Data")
        let runtime = resources.appendingPathComponent("ASRRuntime")
        try manager.createDirectory(at: runtime, withIntermediateDirectories: true)
        let requirements = Data("pinned runtime dependencies".utf8)
        let lock = runtime.appendingPathComponent("requirements-transcribe.txt")
        try requirements.write(to: lock)

        let modelID = ManagedNemotronModel.transcribe.modelID
        let initial = ManagedASRRuntime.environment(engine: modelID, resourceRoot: resources, modelData: modelData)
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData) == nil)
        #expect(initial["PYTHONPATH"] == resources.appendingPathComponent("ASRProject").path)
        #expect(!manager.fileExists(atPath: modelData.path))

        let version = SHA256.hash(data: requirements).map { String(format: "%02x", $0) }.joined()
        let profile = modelData.appendingPathComponent("runtime/transcribe/" + version)
        for file in ["mlx/lib/mlx.metallib", "mlx_audio/stt/__init__.py"] {
            let url = profile.appendingPathComponent(file)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([0]).write(to: url)
        }
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData) == nil)
        try requirements.write(to: profile.appendingPathComponent(".requirements"))
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData)?.path == profile.path)
        let installed = ManagedASRRuntime.environment(engine: modelID, resourceRoot: resources, modelData: modelData)
        #expect(installed["PYTHONPATH"]?.split(separator: ":").first == Substring(profile.path))

        let library = profile.appendingPathComponent("mlx/lib/mlx.metallib")
        try manager.removeItem(at: library)
        try manager.createDirectory(at: library, withIntermediateDirectories: false)
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData) == nil)
        try manager.removeItem(at: library)
        let linkedLibrary = library.deletingLastPathComponent().appendingPathComponent("bundled.metallib")
        try Data([0]).write(to: linkedLibrary)
        try manager.createSymbolicLink(at: library, withDestinationURL: linkedLibrary)
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData)?.path == profile.path)

        let streaming = ManagedASRRuntime.environment(engine: "nemotron", resourceRoot: resources, modelData: modelData)
        #expect(streaming["PYTHONPATH"]?.split(separator: ":").first == Substring(runtime.appendingPathComponent("packages/legacy").path))
        try Data("updated runtime dependencies".utf8).write(to: lock)
        #expect(ManagedASRRuntime.transcribeProfile(resourceRoot: resources, modelData: modelData) == nil)
    }
}
