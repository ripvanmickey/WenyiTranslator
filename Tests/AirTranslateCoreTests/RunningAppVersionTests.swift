import Foundation
import Testing
@testable import AirTranslate

@Suite(.serialized)
struct RunningAppVersionTests {
    @Test
    func resolvesTheExecutableLoadedByTheCurrentProcess() {
        let executableURL = RunningAppVersion.processExecutableURL()

        #expect(executableURL.isFileURL)
        #expect(executableURL.path.hasPrefix("/"))
        #expect(FileManager.default.fileExists(atPath: executableURL.path))
    }

    @Test
    func readsMetadataBesideTheRunningExecutableBeforeUsingFallbackBundleInfo() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let contentsURL = rootURL
            .appendingPathComponent("AirTranslate.app", isDirectory: true)
            .appendingPathComponent("Contents", isDirectory: true)
        let executableURL = contentsURL
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("AirTranslate", isDirectory: false)
        let infoURL = contentsURL.appendingPathComponent("Info.plist", isDirectory: false)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
        }

        try FileManager.default.createDirectory(
            at: executableURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        #expect(FileManager.default.createFile(atPath: executableURL.path, contents: Data()))

        let plistData = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleShortVersionString": "1.5.1",
                "CFBundleVersion": "151",
                "WenyiDisplayVersion": "0.1.0"
            ],
            format: .xml,
            options: 0
        )
        try plistData.write(to: infoURL)

        let version = RunningAppVersion.current(
            executableURL: executableURL,
            fallbackInfoDictionary: [
                "CFBundleShortVersionString": "1.4.1",
                "CFBundleVersion": "141"
            ]
        )

        #expect(version == RunningAppVersion(version: "1.5.1", build: "151", displayVersion: "0.1.0"))
        #expect(version.summary == "1.5.1 (151)")
        #expect(version.aboutVersion(betaLabel: "Daily Beta") == "0.1.0")
    }

    @Test
    func fallsBackWhenTheExecutableIsNotInsideAnAppBundle() {
        let version = RunningAppVersion.current(
            executableURL: URL(fileURLWithPath: "/tmp/AirTranslate"),
            fallbackInfoDictionary: [
                "CFBundleShortVersionString": "1.5.1",
                "CFBundleVersion": "151"
            ]
        )

        #expect(version.summary == "1.5.1 (151)")
        #expect(version.displayVersion == nil)
        #expect(version.aboutVersion(betaLabel: "Daily Beta") == nil)
    }

    @Test
    func labelsOnlyTheBetaDisplayVersionAndKeepsItsUpdatePath() {
        let beta = RunningAppVersion(version: "1.16.32", build: "1319", displayVersion: "0.1.0-beta.1")
        let previousStable = RunningAppVersion(version: "1.16.32", build: "1318", displayVersion: nil)
        let stable = AppUpdateRelease(tagName: "v1.16.33", draft: false, prerelease: false,
                                     assets: [.init(name: "Wenyi-1.16.33-1320-macOS14-arm64.dmg")])
        let os = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)

        #expect(beta.aboutVersion(betaLabel: "Daily Beta") == "0.1.0-beta.1 · Daily Beta")
        #expect(stable.update(for: beta, on: os)?.build == 1320)
        #expect(stable.update(for: previousStable, on: os)?.build == 1320)
    }

    @Test
    func omitsBlankMetadataValues() {
        let version = RunningAppVersion.current(
            executableURL: URL(fileURLWithPath: "/tmp/AirTranslate"),
            fallbackInfoDictionary: [
                "CFBundleShortVersionString": "",
                "CFBundleVersion": ""
            ]
        )

        #expect(version.summary == nil)
    }
}
