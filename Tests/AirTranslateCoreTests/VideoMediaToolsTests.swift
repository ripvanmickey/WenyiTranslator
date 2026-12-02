import Foundation
import Testing
@testable import AirTranslate

struct VideoMediaToolsTests {
    @Test func downloaderProcessReportsOnlySanitizedFailure() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diagnostic = "ERROR: [youtube] fixture: Sign in to confirm you’re not a bot. https://private.invalid/secret"
        do {
            _ = try await VideoProcess.run(URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "printf '%s\\n' \"$1\" >&2; exit 1", "sh", diagnostic],
                directory: directory, describeFailure: VideoMediaTools.downloaderFailure)
            Issue.record("Expected the failing process to throw")
        } catch let error as VideoPreloadProblem {
            let expected = AppText.ui(
                "YouTube 要求登录验证后才提供音轨或字幕。闻译独立读取公开媒体，可导入已有的 SRT／VTT。",
                "YouTube requires a sign-in check for this audio or captions. Wenyi reads public media separately. You can import an SRT or VTT file.",
                "YouTube が音声または字幕の取得にログイン確認を求めています。聞訳は公開メディアを独立して取得します。SRT／VTT を読み込めます。")
            #expect(error.localizedDescription == expected)
            #expect(!error.localizedDescription.contains("private.invalid"))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }
}
