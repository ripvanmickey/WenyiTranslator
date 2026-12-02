import AppKit
import CryptoKit
import Foundation
import Observation
import UniformTypeIdentifiers
import AirTranslateCore

enum VideoSubtitleInput: String, CaseIterable, Identifiable {
    case nemotron
    case openAI = "openAI-gpt-transcribe"
    case nemotronTranscribe, gemini, youtube, imported
    var id: String { rawValue }
    var requiresAudioRecognition: Bool {
        switch self {
        case .nemotron, .nemotronTranscribe, .openAI, .gemini: true
        case .youtube, .imported: false
        }
    }
    func supportsReview(_ mode: VideoSubtitleReviewMode) -> Bool {
        requiresAudioRecognition || (self == .youtube && mode == .advanced)
    }
    var audioEngine: VideoAudioRecognitionEngine {
        switch self {
        case .nemotron: .nemotron
        case .nemotronTranscribe: .nemotronTranscribe
        case .gemini: .gemini
        case .openAI, .youtube, .imported: .openAI
        }
    }
    var title: String {
        switch self {
        case .youtube: AppText.ui("YouTube 已有字幕", "YouTube captions", "YouTube 字幕")
        case .openAI: "OpenAI · GPT-Transcribe"
        case .gemini: AppText.ui("Gemini 音轨识别 · 云端", "Gemini audio recognition · Cloud", "Gemini 音声認識・クラウド")
        case .nemotron: AppText.ui("Nemotron 3.5 · 0.6B 本地", "Nemotron 3.5 · 0.6B On-device", "Nemotron 3.5・0.6B 端末内")
        case .nemotronTranscribe: AppText.ui("Nemotron 3.5 Transcribe · 30B 本地", "Nemotron 3.5 Transcribe · 30B On-device", "Nemotron 3.5 Transcribe・30B 端末内")
        case .imported: AppText.ui("导入 SRT／VTT", "Import SRT / VTT", "SRT／VTT を読み込む")
        }
    }

    static func title(forCachedInput input: String) -> String? {
        if input.hasPrefix("import:") { return imported.title }
        if input == "openAI" { return "OpenAI · Whisper-1" }
        return Self(rawValue: input)?.title
    }
}

enum MediaLocalModelUse: String {
    case translation, review
}

struct MediaLocalServiceModel: Codable, Hashable, Sendable {
    let baseURL: String
    let modelID: String
    let usesMediaKey: Bool
    let usesMediaEndpointKey: Bool?

    init?(configuration: LocalTranslationConfiguration, usesMediaKey: Bool) {
        var local = configuration
        local.onlineIndex = nil
        local.cloudflare = nil
        local.managedHyMT3 = nil
        guard (try? local.validatedBaseURL()) != nil, (try? local.validateModel()) != nil else { return nil }
        baseURL = local.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        modelID = local.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.usesMediaKey = usesMediaKey
        usesMediaEndpointKey = usesMediaKey && local.usesMediaEndpointKey == true ? true : nil
    }

    var configuration: LocalTranslationConfiguration {
        var configuration = LocalTranslationConfiguration()
        configuration.baseURL = baseURL
        configuration.modelID = modelID
        configuration.usesMediaLocalKey = usesMediaKey
        configuration.usesMediaEndpointKey = usesMediaEndpointKey
        return configuration
    }

    var title: String {
        guard let url = URLComponents(string: baseURL), let host = url.host else { return modelID }
        let address = url.port.map { "\(host):\($0)" } ?? host
        let name = "\(modelID) · \(address)"
        return usesMediaKey
            ? name + " · " + AppText.ui("媒体配置", "Media settings", "メディア設定")
            : name
    }

    func representsSameModel(as other: Self) -> Bool {
        modelID == other.modelID
            && (configuration.normalizedLocalEndpoint ?? baseURL) == (other.configuration.normalizedLocalEndpoint ?? other.baseURL)
    }

    var reference: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return "localServer:" + ((try? encoder.encode(self))?.base64EncodedString() ?? "")
    }

    init?(reference: String) {
        let prefix = "localServer:"
        guard reference.hasPrefix(prefix),
              let data = Data(base64Encoded: String(reference.dropFirst(prefix.count))),
              let stored = try? JSONDecoder().decode(Self.self, from: data),
              let validated = Self(configuration: stored.configuration, usesMediaKey: stored.usesMediaKey) else { return nil }
        self = validated
    }
}

enum VideoSubtitleTranslator: RawRepresentable, CaseIterable, Hashable, Identifiable {
    case index, openAI, cloudflare, hyMT3
    case localServer(MediaLocalServiceModel)

    static let allCases: [Self] = [.index, .openAI, .cloudflare, .hyMT3]
    var usesLocalModel: Bool {
        switch self {
        case .hyMT3, .localServer: true
        case .index, .openAI, .cloudflare: false
        }
    }
    init?(rawValue: String) {
        if let builtIn = Self.allCases.first(where: { $0.rawValue == rawValue }) { self = builtIn }
        else if let local = MediaLocalServiceModel(reference: rawValue) { self = .localServer(local) }
        else { return nil }
    }

    var rawValue: String {
        switch self {
        case .index: "index"
        case .openAI: "openAI"
        case .cloudflare: "cloudflare"
        case .hyMT3: "hyMT3"
        case let .localServer(local): local.reference
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .index: AppText.ui("Index 在线翻译", "Index translation", "Index オンライン翻訳")
        case .openAI: "OpenAI · \(OpenAIRealtimeTranslationModel.defaultTextTranslationModel.title)"
        case .cloudflare: CloudflareCopy.title
        case .hyMT3: AppText.ui("Hy-MT3-7B · 本地", "Hy-MT3-7B · On-device", "Hy-MT3-7B・端末内")
        case let .localServer(local): local.title
        }
    }

    func textModel(cloudflare: CloudflareConfiguration) -> TranscriptAIModel {
        switch self {
        case .index: .index
        case .openAI: .openAI
        case .cloudflare: .cloudflare(cloudflare)
        case .hyMT3: .local(.hyMT3)
        case let .localServer(local): .local(local.configuration)
        }
    }
}

enum VideoAdvancedReviewer: RawRepresentable, Hashable, Identifiable {
    case astra, index, cloudflare, hyMT3, localServerPending
    case localServer(MediaLocalServiceModel)

    var usesLocalModel: Bool {
        switch self {
        case .hyMT3, .localServerPending, .localServer: true
        case .astra, .index, .cloudflare: false
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "astra": self = .astra
        case "index": self = .index
        case "cloudflare": self = .cloudflare
        case "hyMT3": self = .hyMT3
        case "localServer": self = .localServerPending
        default:
            guard let local = MediaLocalServiceModel(reference: rawValue) else { return nil }
            self = .localServer(local)
        }
    }

    var rawValue: String {
        switch self {
        case .astra: "astra"
        case .index: "index"
        case .cloudflare: "cloudflare"
        case .hyMT3: "hyMT3"
        case .localServerPending: "localServer"
        case let .localServer(local): local.reference
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .astra: "OpenAI · GPT-6.2 Astra"
        case .index: VideoSubtitleTranslator.index.title
        case .cloudflare: CloudflareCopy.title
        case .hyMT3: VideoSubtitleTranslator.hyMT3.title
        case .localServerPending: AppText.ui("本地模型服务", "Local model server", "ローカルモデルサーバー")
        case let .localServer(local): local.title
        }
    }
}

struct VideoSubtitlePlaybackPart: Identifiable {
    struct ID: Hashable {
        let cue: Int
        let part: Int
    }

    let cue: VideoSubtitleCue
    let partIndex: Int
    var id: ID { ID(cue: cue.id, part: partIndex) }
}

@Observable @MainActor
final class VideoSubtitlePreloadStore {
    typealias AudioReviewEvidence = @MainActor (VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence

    private enum SourceLanguageOverride {
        case nextVideo
        case video(String)
    }

    var videoURL = "" {
        didSet {
            guard let sourceLanguageOverride, let video = try? YouTubeVideoReference(videoURL) else { return }
            switch sourceLanguageOverride {
            case .nextVideo:
                self.sourceLanguageOverride = .video(video.id)
            case let .video(id) where id != video.id:
                self.sourceLanguageOverride = nil
            case .video:
                break
            }
        }
    }
    var sourceLanguage = LanguageOption.supported.first { $0.id == "ja-JP" }!
    private var sourceLanguageOverride: SourceLanguageOverride?
    private(set) var detectedVideoTitle = ""
    private(set) var titleLanguageSuggestion: LanguageOption?
    @ObservationIgnored private var titleVideoID: String?
    var titleLanguageStatus: String {
        if sourceLanguageOverride != nil {
            return AppText.ui("已手动选择原文语言。切换视频后会再次根据标题推测。", "Original language selected manually. Title detection resumes when you switch videos.", "原文言語を手動で選択しました。動画を切り替えるとタイトルから推測します。")
        }
        guard titleVideoID == (try? YouTubeVideoReference(videoURL))?.id, !detectedVideoTitle.isEmpty else {
            return AppText.ui("读取视频标题后推测原文语言，可手动更改。", "The video title suggests the original language. You can change it manually.", "動画タイトルから原文言語を推測します。手動でも変更できます。")
        }
        if let language = titleLanguageSuggestion {
            return AppText.ui("按标题推测：\(language.localizedTitle)。标题可能与实际语音不同，可手动更改。", "Title hint: \(language.localizedTitle). The spoken language may differ; you can change it manually.", "タイトルからの推測：\(language.localizedTitle)。実際の音声と異なる場合は手動で変更できます。")
        }
        return AppText.ui("标题语言不明确或暂不支持，保留当前原文语言。", "The title language is unclear or unsupported. Keeping the current original language.", "タイトルの言語が不明確または未対応のため、現在の原文言語を維持します。")
    }
    var targetLanguage = LanguageOption.supported.first { $0.id == "zh-CN" }!
    var input = VideoSubtitleInput.openAI
    var translator = VideoSubtitleTranslator.index
    var automaticallyReviewsSource = false
    var sourceReviewMode = VideoSubtitleReviewMode.standard
    private var advancedReviewerID: String
    var selectedReviewModel: VideoAdvancedReviewer? {
        get { sourceReviewMode == .advanced ? advancedReviewer : nil }
        set {
            if let newValue { advancedReviewer = newValue }
            sourceReviewMode = newValue == nil ? .standard : .advanced
        }
    }
    var advancedReviewer: VideoAdvancedReviewer {
        get {
            if advancedReviewerID == "localServer" {
                return (legacyLocalMediaModel ?? localServiceModels.first).map(VideoAdvancedReviewer.localServer) ?? .localServerPending
            }
            return VideoAdvancedReviewer(rawValue: advancedReviewerID) ?? .astra
        }
        set {
            advancedReviewerID = newValue.rawValue
            settingsDefaults.set(advancedReviewerID, forKey: "mediaAdvancedReviewer")
        }
    }
    var localReviewerConfiguration: LocalTranslationConfiguration? {
        didSet {
            let data = localReviewerConfiguration.flatMap { try? JSONEncoder().encode($0) }
            settingsDefaults.set(data, forKey: "mediaLocalReviewerConfiguration")
        }
    }
    private var registeredLocalModels: [MediaLocalServiceModel] {
        didSet {
            let data = try? JSONEncoder().encode(registeredLocalModels)
            settingsDefaults.set(data, forKey: "mediaRegisteredLocalModels")
        }
    }
    var browser = VideoPlaybackBrowser.chrome
    var automaticallyReadsBrowserTab = true
    private var browserTabStatusText = MediaLocalizedText("正在读取当前标签页…", "Reading the current tab…", "現在のタブを読み取り中…")
    private(set) var browserTabNeedsAttention = false
    var browserTabStatus: String {
        if !automaticallyReadsBrowserTab {
            return AppText.ui("自动读取已关闭，可手动输入视频链接。", "Automatic reading is off. You can enter a video link manually.", "自動読み取りはオフです。動画リンクを手動で入力できます。")
        }
        if isConfigurationLocked {
            return AppText.ui("已固定当前视频，停止后继续自动读取。", "The current video is locked. Automatic reading resumes after stopping.", "現在の動画を固定しています。停止後に自動読み取りを再開します。")
        }
        return browserTabStatusText.value
    }
    private var statusText = MediaLocalizedText("输入 YouTube 链接，先准备字幕，再连接浏览器播放。", "Enter a YouTube link, prepare captions, then connect your browser.", "YouTube リンクを入力し、字幕を準備してからブラウザに接続してください。")
    var status: String { statusText.value }
    var connectionStatus: String { connectionStatusText.value }
    var error: String?
    var isPreparing = false
    private(set) var runningSourceReviewMode: VideoSubtitleReviewMode?
    var isReviewingSource: Bool { runningSourceReviewMode != nil }
    private var reviewRestartPending = false
    private var sourceReviewScanCount: Int?
    private var sourceReviewTimer: SourceReviewTimer?

    private struct SourceReviewTimer {
        let startedAt = ContinuousClock.now
        let previousSeconds: Double

        var elapsedSeconds: Double {
            let elapsed = startedAt.duration(to: .now).components
            return previousSeconds + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        }
    }
    private(set) var isClearingCache = false
    var progress = 0.0
    var document: VideoSubtitleDocument?
    var isConnected = false
    var isConnecting = false
    private var connectionStatusText = MediaLocalizedText("未连接浏览器", "Browser not connected", "ブラウザ未接続")
    var activeCue: VideoSubtitleCue?
    var playbackTime = 0.0
    private var connectedVideoID: String?
    private(set) var isChangingPlayback = false
    var isPaused = true
    var isAd = false
    var timingOffset = 0.0
    var showsTranslation = true
    @ObservationIgnored weak var captionSession: TranslationSessionStore?
    var overlayVisible = false
    @ObservationIgnored private var imported: [VideoSubtitleCue] = []
    @ObservationIgnored private var importedHash = ""
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var monitoring: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var connectionGeneration = UUID()
    @ObservationIgnored let cache: VideoSubtitleCache
    @ObservationIgnored private let connection: any VideoPlaybackReading
    @ObservationIgnored private let browserTabs: any VideoBrowserTabReading
    @ObservationIgnored private let reviewService: TranscriptAIService
    @ObservationIgnored private let advancedReviewKey: @Sendable () throws -> String?
    @ObservationIgnored private let reviewAudioOverride: AudioReviewEvidence?
    @ObservationIgnored private let audio = VideoAudioTranscription()
    @ObservationIgnored private let openAI = OpenAITranslationService()
    @ObservationIgnored private let indexTranslation: LocalTranslationService
    @ObservationIgnored private let settingsDefaults: UserDefaults
    @ObservationIgnored private let hasLocalModelKey: (LocalTranslationAPIKeyStore.Scope) -> Bool
    @ObservationIgnored private var overlay: VideoSubtitleOverlayController?
    @ObservationIgnored private var playbackPartsCache: [Int: (cue: VideoSubtitleCue, parts: [VideoSubtitleCue])] = [:]

    init(connection: any VideoPlaybackReading = VideoBrowserConnection(), cache: VideoSubtitleCache = VideoSubtitleCache(),
         browserTabs: any VideoBrowserTabReading = VideoBrowserConnection(), reviewService: TranscriptAIService = .shared,
         indexTranslation: LocalTranslationService = .shared,
         hasLocalModelKey: @escaping (LocalTranslationAPIKeyStore.Scope) -> Bool = LocalTranslationAPIKeyStore.hasAPIKey(scope:),
         advancedReviewKey: @escaping @Sendable () throws -> String? = { try OpenAIAPIKeyStore.readAPIKey() },
         settingsDefaults: UserDefaults = .standard,
         reviewAudio: AudioReviewEvidence? = nil) {
        self.connection = connection
        self.cache = cache
        self.browserTabs = browserTabs
        self.reviewService = reviewService
        self.indexTranslation = indexTranslation
        self.advancedReviewKey = advancedReviewKey
        self.settingsDefaults = settingsDefaults
        self.hasLocalModelKey = hasLocalModelKey
        advancedReviewerID = settingsDefaults.string(forKey: "mediaAdvancedReviewer") ?? "astra"
        localReviewerConfiguration = settingsDefaults.data(forKey: "mediaLocalReviewerConfiguration").flatMap {
            try? JSONDecoder().decode(LocalTranslationConfiguration.self, from: $0)
        }
        registeredLocalModels = settingsDefaults.data(forKey: "mediaRegisteredLocalModels").flatMap {
            try? JSONDecoder().decode([MediaLocalServiceModel].self, from: $0)
        }?.compactMap { saved in
            guard saved.usesMediaEndpointKey == true else { return nil }
            return MediaLocalServiceModel(configuration: saved.configuration, usesMediaKey: true)
        } ?? []
        reviewAudioOverride = reviewAudio
    }

    func setVideoURLManually(_ value: String) {
        guard !isConfigurationLocked else { return }
        automaticallyReadsBrowserTab = false
        videoURL = value
    }

    func setSourceLanguageManually(_ language: LanguageOption) {
        guard !isConfigurationLocked else { return }
        sourceLanguageOverride = (try? YouTubeVideoReference(videoURL)).map { .video($0.id) } ?? .nextVideo
        sourceLanguage = language
    }

    private func updateVideoTitle(_ title: String, video: YouTubeVideoReference) {
        let boundedTitle = String(title.prefix(512))
        if titleVideoID != video.id || detectedVideoTitle != boundedTitle {
            titleVideoID = video.id
            detectedVideoTitle = boundedTitle
            titleLanguageSuggestion = VideoTitleLanguage.infer(from: boundedTitle)
        }
        if sourceLanguageOverride == nil, let language = titleLanguageSuggestion {
            sourceLanguage = language
        }
    }

    private func browserVideoTitle(for videoID: String) -> String? {
        guard titleVideoID == videoID else { return nil }
        let title = detectedVideoTitle
            .replacingOccurrences(of: #"\s+[-–—|]\s*YouTube\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty || title.lowercased() == "youtube" ? nil : title
    }

    /// The view owns this task, so leaving Media or changing browsers cancels discovery.
    func monitorCurrentBrowserTab() async {
        guard automaticallyReadsBrowserTab else { return }
        browserTabNeedsAttention = false
        browserTabStatusText = MediaLocalizedText("正在读取当前标签页…", "Reading the current tab…", "現在のタブを読み取り中…")
        while !Task.isCancelled, automaticallyReadsBrowserTab {
            guard await refreshCurrentBrowserTab() else { return }
            do { try await Task.sleep(for: .seconds(1)) }
            catch { return }
        }
    }

    /// Return false for permission failures so a denied Automation prompt is not repeated.
    @discardableResult
    func refreshCurrentBrowserTab() async -> Bool {
        guard automaticallyReadsBrowserTab, !isConfigurationLocked, !Task.isCancelled else { return true }
        let selectedBrowser = browser, originalURL = videoURL
        let connectionToken = connectionGeneration, preparationToken = generation
        func requestIsCurrent() -> Bool {
            !Task.isCancelled && automaticallyReadsBrowserTab && !isConfigurationLocked
                && browser == selectedBrowser && videoURL == originalURL
                && connectionGeneration == connectionToken && generation == preparationToken
        }
        do {
            let tab = try await browserTabs.currentVideoTab(selectedBrowser)
            guard requestIsCurrent() else { return true }
            browserTabNeedsAttention = false
            if let tab, let video = try? YouTubeVideoReference(tab.url) {
                videoURL = video.url.absoluteString
                updateVideoTitle(tab.title, video: video)
                browserTabStatusText = MediaLocalizedText("已读取当前 YouTube 视频链接。", "The current YouTube video link has been filled in.", "現在の YouTube 動画リンクを入力しました。")
            } else {
                browserTabStatusText = MediaLocalizedText("请在 \(selectedBrowser.title) 的当前标签页打开 YouTube 视频，也可手动输入链接。", "Open a YouTube video in the current \(selectedBrowser.title) tab, or enter a link manually.", "\(selectedBrowser.title) の現在のタブで YouTube 動画を開くか、リンクを手動で入力してください。")
            }
            return true
        } catch {
            guard requestIsCurrent() else { return true }
            browserTabNeedsAttention = true
            browserTabStatusText = MediaLocalizedText(verbatim: Self.message(for: error))
            return (error as? VideoPlaybackReadError)?.canRetry ?? false
        }
    }

    var translatedCount: Int { document?.cues.filter { !$0.translation.isEmpty }.count ?? 0 }
    private var inputKey: String { input == .imported ? "import:" + importedHash : input.rawValue }
    var cacheSelectionKey: String {
        [(try? YouTubeVideoReference(videoURL))?.id ?? "", sourceLanguage.id, targetLanguage.id,
         translationCacheProvider, inputKey].joined(separator: "\u{0}")
    }
    var cloudflareConfiguration: CloudflareConfiguration { captionSession?.localTranslation.cloudflareConfiguration ?? .init() }
    private var cloudflareAvailable: Bool {
        captionSession?.hasCloudflareAPIKey == true && (try? cloudflareConfiguration.validated()) != nil
    }

    private var legacyLocalMediaModel: MediaLocalServiceModel? {
        localReviewerConfiguration.flatMap { MediaLocalServiceModel(configuration: $0, usesMediaKey: true) }
    }

    var localServiceModels: [MediaLocalServiceModel] {
        let live = captionSession.flatMap { MediaLocalServiceModel(configuration: $0.localTranslation, usesMediaKey: false) }
        return registeredLocalModels + [legacyLocalMediaModel, live].compactMap { $0 }
    }

    private func menuLocalModels(keeping selected: MediaLocalServiceModel?) -> [MediaLocalServiceModel] {
        var models: [MediaLocalServiceModel] = []
        for candidate in localServiceModels {
            guard let index = models.firstIndex(where: { $0.representsSameModel(as: candidate) }) else {
                models.append(candidate)
                continue
            }
            let current = models[index]
            if candidate == selected || (current != selected && !hasKey(for: current) && hasKey(for: candidate)) {
                models[index] = candidate
            }
        }
        return models
    }

    private func hasKey(for model: MediaLocalServiceModel) -> Bool {
        model.configuration.keyScope.map(hasLocalModelKey) ?? false
    }

    private func selectedLocalModel(for use: MediaLocalModelUse) -> MediaLocalServiceModel? {
        switch use {
        case .translation:
            if case let .localServer(local) = translator { return local }
        case .review:
            if case let .localServer(local) = advancedReviewer { return local }
        }
        return nil
    }

    func localCredentialScope(for draft: LocalTranslationConfiguration, use: MediaLocalModelUse) -> LocalTranslationAPIKeyStore.Scope? {
        guard let endpoint = draft.normalizedLocalEndpoint else { return nil }
        let candidates = localServiceModels.filter { $0.configuration.normalizedLocalEndpoint == endpoint }
        let selected = selectedLocalModel(for: use).flatMap { candidates.contains($0) ? $0 : nil }
        if let selected, selected.modelID == draft.modelID.trimmingCharacters(in: .whitespacesAndNewlines) {
            return selected.configuration.keyScope
        }
        if candidates.contains(where: { $0.usesMediaEndpointKey == true }) { return .mediaEndpoint(endpoint) }
        if let selected, hasKey(for: selected) {
            return selected.configuration.keyScope
        }
        return candidates.first(where: hasKey(for:))?.configuration.keyScope ?? .mediaEndpoint(endpoint)
    }

    func localModelToApply(_ draft: LocalTranslationConfiguration, for use: MediaLocalModelUse,
                           reuseExistingCredential: Bool) throws -> MediaLocalServiceModel {
        var configuration = draft
        configuration.usesMediaEndpointKey = true
        _ = try configuration.validatedBaseURL()
        guard let newModel = MediaLocalServiceModel(configuration: configuration, usesMediaKey: true) else {
            throw LocalTranslationError.modelRequired
        }
        let selected = selectedLocalModel(for: use)
        if reuseExistingCredential, let selected, selected.representsSameModel(as: newModel),
           localServiceModels.contains(selected) {
            return selected
        }
        if let registered = registeredLocalModels.first(where: { $0.representsSameModel(as: newModel) }) {
            return registered
        }
        guard reuseExistingCredential else { return newModel }
        guard let existing = menuLocalModels(keeping: selected).first(where: { $0.representsSameModel(as: newModel) }) else {
            return newModel
        }
        if let scope = localCredentialScope(for: draft, use: use),
           existing.configuration.keyScope != scope, hasLocalModelKey(scope) {
            return newModel
        }
        return existing
    }

    func applyLocalModel(_ model: MediaLocalServiceModel, for use: MediaLocalModelUse) {
        if model.usesMediaEndpointKey == true && !registeredLocalModels.contains(model) {
            registeredLocalModels.append(model)
        }
        switch use {
        case .translation: translator = .localServer(model)
        case .review: selectedReviewModel = .localServer(model)
        }
    }

    var availableTranslators: [VideoSubtitleTranslator] {
        availableTranslators(managedModelInstalled: ManagedTranslationModel.shared.installed)
    }

    func availableTranslators(managedModelInstalled: Bool) -> [VideoSubtitleTranslator] {
        var models: [VideoSubtitleTranslator] = [.index]
        if captionSession?.hasOpenAIAPIKey == true { models.append(.openAI) }
        if cloudflareAvailable { models.append(.cloudflare) }
        if managedModelInstalled { models.append(.hyMT3) }
        let selected: MediaLocalServiceModel? = if case let .localServer(local) = translator { local } else { nil }
        return models + menuLocalModels(keeping: selected).map(VideoSubtitleTranslator.localServer)
    }

    var availableReviewers: [VideoAdvancedReviewer] {
        availableReviewers(managedModelInstalled: ManagedTranslationModel.shared.installed)
    }

    func availableReviewers(managedModelInstalled: Bool) -> [VideoAdvancedReviewer] {
        var models: [VideoAdvancedReviewer] = [.index]
        if captionSession?.hasOpenAIAPIKey == true { models.append(.astra) }
        if cloudflareAvailable { models.append(.cloudflare) }
        if managedModelInstalled { models.append(.hyMT3) }
        let selected: MediaLocalServiceModel? = if advancedReviewerID != "localServer",
                                                   case let .localServer(local) = advancedReviewer { local } else { nil }
        return models + menuLocalModels(keeping: selected).map(VideoAdvancedReviewer.localServer)
    }

    var translationTextModel: TranscriptAIModel {
        if case let .localServer(local) = translator, !localServiceModels.contains(local) {
            return .unavailable(local.title)
        }
        return translator.textModel(cloudflare: cloudflareConfiguration)
    }

    private var translationCacheProvider: String {
        translator == .cloudflare ? cloudflareConfiguration.cacheIdentity : translator.rawValue
    }
    private var hasMatchingDocument: Bool {
        guard let document, let video = try? YouTubeVideoReference(videoURL) else { return false }
        return document.videoID == video.id && document.sourceLanguage == sourceLanguage.id
            && document.targetLanguage == targetLanguage.id && document.provider == translationCacheProvider
            && document.input == inputKey
    }
    var prepareTitle: String {
        guard hasMatchingDocument else { return AppText.ui("开始预加载", "Prepare captions", "字幕を準備") }
        if document?.completed == true { return AppText.ui("已从本机载入", "Loaded from cache", "キャッシュ読込済み") }
        return document?.audioProgress?.isRecognitionComplete == false ? AppText.ui("继续准备字幕", "Continue preparation", "準備を再開") : AppText.ui("补齐缺失字幕", "Complete captions", "未完了の字幕を補完")
    }
    var preparedCaptionStatus: String? {
        guard let document, let last = document.cues.last(where: { !$0.translation.isEmpty }) else { return nil }
        let end = Self.timestamp(last.end)
        let pending = document.cues.count - translatedCount
        if pending > 0 {
            return AppText.ui("最新译文至 \(end) · \(pending) 段待补译", "Latest translation at \(end) · \(pending) captions missing", "最新の訳文 \(end)・\(pending) 件未翻訳")
        }
        return AppText.ui("字幕已准备至 \(end)", "Captions ready through \(end)", "\(end) まで字幕を準備済み")
    }
    var preparationSummary: String {
        guard let document else { return "" }
        if let audio = document.audioProgress, !audio.isRecognitionComplete {
            return AppText.ui("\(translatedCount) 段已准备 · 识别 \(audio.nextRange) / \(audio.ranges.count)", "\(translatedCount) captions ready · Recognition \(audio.nextRange) / \(audio.ranges.count)", "\(translatedCount) 件準備済み・認識 \(audio.nextRange) / \(audio.ranges.count)")
        }
        return AppText.ui("\(translatedCount) / \(document.cues.count) 段已准备", "\(translatedCount) / \(document.cues.count) captions ready", "\(translatedCount) / \(document.cues.count) 件準備済み")
    }
    var isConfigurationLocked: Bool { isPreparing || isReviewingSource || isClearingCache || isConnected || isConnecting }
    var showsImportAction: Bool { input == .imported }
    var showsGeminiConfiguration: Bool { input == .gemini }
    var showsOpenAIConfiguration: Bool { input == .openAI || translator == .openAI }

    var canReviewSource: Bool { canRunSourceReview(mode: sourceReviewMode) }
    var canReviewSourceAdvanced: Bool { canRunSourceReview(mode: .advanced) }
    var canRerunAdvancedReview: Bool { canRunSourceReview(mode: .advanced, restarting: true) }

    private func canRunSourceReview(mode: VideoSubtitleReviewMode, restarting: Bool = false) -> Bool {
        guard input.supportsReview(mode), !isPreparing, !isReviewingSource, !isClearingCache, hasMatchingDocument,
              let document, document.completed, document.audioProgress?.isRecognitionComplete != false,
              !document.cues.isEmpty else { return false }
        if captionSession != nil {
            guard availableTranslators.contains(translator),
                  mode != .advanced || availableReviewers.contains(advancedReviewer) else { return false }
        }
        let reviewComplete = document.reviewCheckpoint(for: mode, reviewerID: reviewIdentity(for: mode))?.nextCue == document.cues.count
        return restarting ? mode == .advanced && reviewComplete : !reviewComplete
    }

    var sourceReviewCheckpoint: VideoSubtitleReviewProgress? {
        document?.reviewCheckpoint(for: sourceReviewMode, reviewerID: reviewIdentity(for: sourceReviewMode))
    }

    var advancedReviewCheckpoint: VideoSubtitleReviewProgress? {
        document?.reviewCheckpoint(for: .advanced, reviewerID: reviewIdentity(for: .advanced))
    }

    func configuredLocalModel(for use: MediaLocalModelUse) -> LocalTranslationConfiguration {
        var configuration = selectedLocalModel(for: use)?.configuration ?? registeredLocalModels.last?.configuration
            ?? localReviewerConfiguration ?? captionSession?.localTranslation ?? LocalTranslationConfiguration()
        configuration.onlineIndex = nil
        configuration.cloudflare = nil
        configuration.managedHyMT3 = nil
        return configuration
    }

    private func reviewIdentity(for mode: VideoSubtitleReviewMode) -> String? {
        guard mode == .advanced else { return nil }
        if case let .localServer(local) = advancedReviewer {
            return "localServer:" + local.baseURL + ":" + local.modelID
        }
        return advancedReviewer.rawValue
    }

    var sourceReviewDuration: String? {
        guard hasMatchingDocument,
              let seconds = sourceReviewTimer?.elapsedSeconds ?? document?.reviewTiming?.elapsedSeconds,
              seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return nil }
        let elapsed = Self.timestamp(seconds)
        return sourceReviewTimer == nil
            ? AppText.ui("上次审查用时 \(elapsed)", "Last review took \(elapsed)", "前回の確認時間 \(elapsed)")
            : AppText.ui("审查已用时 \(elapsed)", "Review elapsed \(elapsed)", "確認の経過時間 \(elapsed)")
    }

    var sourceReviewSummary: String? {
        guard hasMatchingDocument, let document else { return nil }
        let count = document.cues.count
        let mode = runningSourceReviewMode ?? (advancedReviewCheckpoint == nil ? sourceReviewMode : .advanced)
        let checkpoint = document.reviewCheckpoint(for: mode, reviewerID: reviewIdentity(for: mode))
        let reviewed = reviewRestartPending ? 0 : (checkpoint?.nextCue ?? 0)
        if isReviewingSource {
            if let scanned = sourceReviewScanCount {
                return AppText.ui("正在初筛全片字幕（\(scanned) / \(count) 段）…",
                    "Screening the full video (\(scanned) / \(count) captions)…",
                    "全編を一次確認中（字幕 \(scanned) / \(count) 件）…")
            }
            if mode == .advanced {
                return AppText.ui("正在审查原文和译文（\(reviewed) / \(count) 段）…",
                    "Reviewing source and translation (\(reviewed) / \(count) captions)…",
                    "原文と翻訳を確認中（字幕 \(reviewed) / \(count) 件）…")
            }
            return AppText.ui("正在按上下文校对原文（\(reviewed) / \(count)）…",
                "Reviewing the original with context (\(reviewed) / \(count))…",
                "文脈から原文を校正中（\(reviewed) / \(count)）…")
        }
        guard let checkpoint else { return nil }
        if reviewed < count {
            if mode == .advanced {
                return AppText.ui("已审查 \(reviewed) / \(count) 段，可继续高级审查。",
                    "Advanced review covered \(reviewed) / \(count) captions and can be resumed.",
                    "詳細確認済み \(reviewed) / \(count) 件。詳細確認を再開できます。")
            }
            return AppText.ui("已校对 \(reviewed) / \(count) 段，可继续校对。",
                "Reviewed \(reviewed) / \(count) captions. You can continue the review.",
                "\(reviewed) / \(count) 件を校正しました。続行できます。")
        }
        let corrected = checkpoint.correctedCues
        if let unconfirmed = checkpoint.unconfirmedEdits, unconfirmed > 0 {
            return AppText.ui("高级审查完成，更新了 \(corrected) 段。\(unconfirmed) 处无法从音频确认，已保留原字幕。",
                "Advanced review completed. Updated \(corrected) captions. Audio did not confirm \(unconfirmed) edits, so the original captions were kept.",
                "詳細確認が完了しました。字幕 \(corrected) 件を更新し、音声で確認できなかった \(unconfirmed) 箇所は元の字幕を保持しました。")
        }
        if mode == .advanced {
            return AppText.ui("高级审查完成，更新了 \(corrected) 段字幕。",
                "Advanced review completed. Updated \(corrected) captions.",
                "詳細確認が完了しました。字幕 \(corrected) 件を更新しました。")
        }
        return AppText.ui("AI 校对完成，更新了 \(corrected) 段字幕。",
            "AI review complete. Updated \(corrected) captions.",
            "AI 校正が完了しました。字幕 \(corrected) 件を更新しました。")
    }

    /// Keep reading context on the main window during pauses and gaps between cues.
    var mainCaptionCue: VideoSubtitleCue? {
        if let activeCue { return activeCue }
        guard isConnected, !isAd, let document, connectedVideoID == document.videoID else { return nil }
        return VideoSubtitleTimeline.mostRecentCue(in: document.cues, at: playbackTime - timingOffset)
    }

    var activePlaybackPart: VideoSubtitlePlaybackPart? {
        guard let cue = activeCue else { return nil }
        let time = playbackTime - timingOffset
        let parts = playbackParts(for: cue)
        guard let index = parts.firstIndex(where: { $0.start <= time && time < $0.end }) else { return nil }
        return .init(cue: parts[index], partIndex: index)
    }

    var overlayPlaybackPart: VideoSubtitlePlaybackPart? {
        guard isConnected, !isAd else { return nil }
        if let activePlaybackPart { return activePlaybackPart }
        guard let previous = mainCaptionPart else { return nil }
        // Bridge short speech gaps in the floating view using an already spoken caption.
        let secondsAfterCaption = playbackTime - timingOffset - previous.cue.end
        return (0..<1).contains(secondsAfterCaption) ? previous : nil
    }

    var mainCaptionPart: VideoSubtitlePlaybackPart? {
        guard let cue = mainCaptionCue else { return nil }
        let time = playbackTime - timingOffset
        let parts = playbackParts(for: cue)
        guard let index = parts.lastIndex(where: { $0.start <= time }) else { return nil }
        return .init(cue: parts[index], partIndex: index)
    }

    var captionHistory: [VideoSubtitleCue] {
        hasMatchingDocument ? document?.cues ?? [] : []
    }

    func playbackParts(for cue: VideoSubtitleCue) -> [VideoSubtitleCue] {
        if let cached = playbackPartsCache[cue.id], cached.cue == cue { return cached.parts }
        let parts = VideoSubtitleTimeline.playbackParts(for: cue).map { part in
            var wrapped = part
            wrapped.source = VideoSubtitleTimeline.wrapSubtitleLines(part.source)
            wrapped.translation = VideoSubtitleTimeline.wrapSubtitleLines(part.translation)
            return wrapped
        }
        if playbackPartsCache.count >= 8 { playbackPartsCache.removeAll(keepingCapacity: true) }
        playbackPartsCache[cue.id] = (cue, parts)
        return parts
    }

    var mainActionTitle: String {
        if isPreparing { return AppText.ui("停止准备", "Stop preparation", "準備を停止") }
        if isConnected { return AppText.ui("停止同步", "Stop sync", "同期を停止") }
        if isConnecting { return AppText.ui("停止连接", "Cancel connection", "接続を中止") }
        if document != nil { return AppText.ui("连接视频", "Connect video", "動画に接続") }
        return AppText.ui("开始预加载", "Prepare captions", "字幕を準備")
    }
    var canPerformMainAction: Bool { !isClearingCache && (isPreparing || isConnected || isConnecting || document != nil || canPrepare) }
    func performMainAction() {
        guard !isClearingCache else { return }
        if isPreparing { cancel() }
        else if isConnected || isConnecting { disconnect() }
        else if document != nil { connect(prepareCaptions: true) }
        else { prepare() }
    }

    var canPrepare: Bool { canStartPreparation(whileConnected: canResumeDuringPlayback) }

    private var canResumeDuringPlayback: Bool {
        isConnected && hasMatchingDocument && connectedVideoID == document?.videoID
    }

    private func canStartPreparation(whileConnected: Bool) -> Bool {
        !isPreparing && !isReviewingSource && !isClearingCache && (!isConfigurationLocked || (whileConnected && isConnected && !isConnecting)) && (try? YouTubeVideoReference(videoURL)) != nil
            && (input != .imported || !imported.isEmpty)
            && !(hasMatchingDocument && document?.completed == true)
            && (captionSession == nil || availableTranslators.contains(translator))
    }

    /// Selection changes only read local data; missing translations need an explicit start.
    func restoreCachedSelection() async {
        guard !isPreparing, !isReviewingSource, !isClearingCache else { return }
        let selection = cacheSelectionKey
        let token = generation
        if hasMatchingDocument { return }
        document = nil; activeCue = nil; error = nil; progress = 0
        guard let video = try? YouTubeVideoReference(videoURL), input != .imported || !imported.isEmpty else {
            statusText = MediaLocalizedText("输入 YouTube 链接，先准备字幕，再连接浏览器播放。", "Enter a YouTube link, prepare captions, then connect your browser.", "YouTube リンクを入力し、字幕を準備してからブラウザに接続してください。"); return
        }
        let source = sourceLanguage.id, target = targetLanguage.id, provider = translationCacheProvider, selectedInput = inputKey
        do {
            let saved = try await cache.load(videoID: video.id, source: source, target: target,
                                             provider: provider, input: selectedInput)
            guard !Task.isCancelled, generation == token, cacheSelectionKey == selection else { return }
            guard let saved else {
                statusText = MediaLocalizedText("未找到匹配的本机缓存，可开始预加载。", "No matching cache found. You can prepare captions.", "一致するキャッシュがありません。字幕を準備できます。"); return
            }
            document = saved
            progress = Double(translatedCount) / Double(max(1, saved.cues.count))
            if saved.completed {
                statusText = MediaLocalizedText("已自动载入本机缓存，无需重新下载或翻译。可直接连接浏览器显示字幕。", "Cached captions loaded. Connect your browser to use them without downloading or translating again.", "キャッシュを読み込みました。再ダウンロードや再翻訳せず、ブラウザに接続して字幕を表示できます。")
            } else if saved.audioProgress?.isRecognitionComplete == false {
                statusText = MediaLocalizedText("已自动载入本机缓存，可直接播放已准备的字幕；点击“继续准备字幕”从未完成片段继续。", "Cache loaded. Ready captions are available; choose Continue preparation to resume unfinished audio segments.", "キャッシュを読み込みました。準備済みの字幕を再生できます。「準備を再開」で未完了の音声区間から続行します。")
            } else {
                statusText = MediaLocalizedText("已自动载入本机缓存，已准备的字幕可直接播放；点击“补齐缺失字幕”只处理未完成部分。", "Cache loaded. Ready captions are available; choose Complete captions to process only unfinished translations.", "キャッシュを読み込みました。準備済みの字幕を再生できます。「未完了の字幕を補完」で残りの翻訳だけを処理します。")
            }
            refreshCue()
        } catch {
            guard !Task.isCancelled, generation == token, cacheSelectionKey == selection else { return }
            statusText = MediaLocalizedText("本机缓存无法读取，可重新预加载。", "The local cache could not be read. Prepare captions again.", "キャッシュを読み込めませんでした。字幕を再度準備してください。")
        }
    }

    var cacheVideoID: String? { (try? YouTubeVideoReference(videoURL))?.id }
    var canClearSubtitleCache: Bool { !isClearingCache && !isConnecting }

    func clearSubtitleCache(_ scope: VideoSubtitleCacheScope) async {
        guard canClearSubtitleCache else { return }
        error = nil
        isClearingCache = true
        defer { isClearingCache = false }
        if cacheVideoID.map(scope.includes) != false {
            if let running = preparation {
                running.cancel()
                // Let the final checkpoint write finish before deleting the cache.
                await running.value
            }
            generation = UUID()
        }
        do {
            let result = try await cache.remove(scope)
            if let shown = document, scope.includes(shown.videoID) {
                let remaining = try? await cache.load(videoID: shown.videoID, source: shown.sourceLanguage,
                    target: shown.targetLanguage, provider: shown.provider, input: shown.input)
                if remaining == nil {
                    document = nil
                    activeCue = nil
                    progress = 0
                    playbackPartsCache.removeAll()
                }
            }
            if document == nil, let connectedVideoID, scope.includes(connectedVideoID) { disconnect() }
            if result.failed > 0 {
                error = AppText.ui("已清除 \(result.removed) 份字幕缓存，\(result.failed) 份未能清除。",
                    "Cleared \(result.removed) subtitle caches. Could not clear \(result.failed).",
                    "字幕キャッシュ \(result.removed) 件を消去しました。\(result.failed) 件は消去できませんでした。")
            }
            statusText = result.removed > 0
                ? MediaLocalizedText("已清除 \(result.removed) 份字幕缓存，可重新预加载。",
                    "Cleared \(result.removed) subtitle caches. You can prepare captions again.",
                    "字幕キャッシュ \(result.removed) 件を消去しました。字幕を再度準備できます。")
                : MediaLocalizedText("没有可清除的字幕缓存。", "No subtitle caches to clear.", "消去できる字幕キャッシュがありません。")
        } catch {
            self.error = AppText.ui("无法读取媒体字幕缓存目录。", "Could not open the media subtitle cache folder.",
                "メディア字幕のキャッシュフォルダを開けませんでした。")
        }
    }

    func prepare() { prepare(whileConnected: canResumeDuringPlayback) }

    private func prepare(whileConnected: Bool) {
        guard canStartPreparation(whileConnected: whileConnected), let video = try? YouTubeVideoReference(videoURL) else { return }
        error = nil; isPreparing = true
        if !hasMatchingDocument { progress = 0; activeCue = nil; document = nil }
        let source = sourceLanguage, target = targetLanguage, provider = translator, selectedInput = input
        let deferTranslation = defersLocalTranslationUntilRecognitionEnds
        let inputKey = selectedInput == .imported ? "import:" + importedHash : selectedInput.rawValue
        let providerKey = translationCacheProvider
        let importedCues = imported
        let reviewMode = sourceReviewMode
        let reviewAfterPreparation = selectedInput.supportsReview(reviewMode)
            && (reviewMode == .advanced || automaticallyReviewsSource)
        let token = UUID(); generation = token
        preparation = Task {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wenyi-video-" + UUID().uuidString, isDirectory: true)
            var finishedNewPreparation = false
            var preparedAudio: URL?
            defer {
                var handedOff = false
                if generation == token {
                    isPreparing = false; preparation = nil
                    if reviewAfterPreparation && finishedNewPreparation && !Task.isCancelled {
                        if reviewMode == .advanced, let preparedAudio {
                            handedOff = startSourceReview(mode: .advanced, reusing: preparedAudio, directory: folder)
                        } else {
                            _ = startSourceReview(mode: reviewMode)
                        }
                    }
                }
                if !handedOff { try? FileManager.default.removeItem(at: folder) }
            }
            do {
                try await LocalModelCoordinator.shared.withJob {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let saved = try await cache.load(videoID: video.id, source: source.id, target: target.id,
                                                     provider: providerKey, input: inputKey)
                    document = saved
                    refreshCue()
                    if let saved {
                        if saved.completed { progress = 1; statusText = MediaLocalizedText("已读取本机缓存，可连接浏览器显示字幕。", "Cache loaded. Connect your browser to show captions.", "キャッシュを読み込みました。ブラウザに接続して字幕を表示できます。"); refreshCue(); return }
                    }
                    if provider == .cloudflare {
                        _ = try cloudflareConfiguration.validated()
                        guard captionSession?.hasCloudflareAPIKey == true else { throw CloudflareTranslationError.missingKey }
                    }
                    if selectedInput == .openAI || provider == .openAI {
                        let key = try await Task.detached { try OpenAIAPIKeyStore.readAPIKey() }.value
                        guard key?.isEmpty == false else { throw VideoPreloadProblem(message: AppText.ui("请先在设置 → API 密钥中配置 OpenAI。", "Configure OpenAI in Settings → API Keys first.", "先に「設定 → API キー」で OpenAI を設定してください。")) }
                    }
                    try Task.checkCancellation()
                    if selectedInput.requiresAudioRecognition && (document == nil || document?.audioProgress?.isRecognitionComplete == false) {
                        if let localModel = selectedInput.audioEngine.managedNemotronModel {
                            try NemotronVideoRecognizer.validate(model: localModel)
                        }
                        let geminiKey = selectedInput == .gemini
                            ? try await Task.detached { try GeminiAPIKeyStore.readAPIKey() }.value : nil
                        if selectedInput == .gemini, geminiKey?.isEmpty != false {
                            throw VideoPreloadProblem(message: AppText.ui("请先在设置 → API 密钥中配置 Gemini。", "Configure Gemini in Settings → API Keys first.", "先に「設定 → API キー」で Gemini を設定してください。"))
                        }
                        // Finish a cached phrase whose recognition succeeded but translation was interrupted.
                        if !deferTranslation {
                            try await translatePending(source: source, target: target, provider: provider, token: token,
                                                       retryingSavedCaptions: saved != nil)
                        }
                        statusText = MediaLocalizedText("正在获取视频音轨…已有字幕可先播放。", "Fetching video audio… Ready captions can already be played.", "動画の音声を取得中…準備済みの字幕は再生できます。")
                        let result = try await VideoMediaTools.shared.audio(for: video, directory: folder)
                        preparedAudio = result.url
                        let context = document?.videoContext ?? .init(
                            title: result.context.title ?? browserVideoTitle(for: video.id),
                            summary: result.context.summary, keywords: result.context.keywords)
                        if document == nil {
                            statusText = MediaLocalizedText("正在划分音轨片段，随后边识别边翻译…", "Segmenting audio, then recognizing and translating each phrase…", "音声を区切り、区間ごとに認識と翻訳を進めます…")
                            let detection = try await audio.prepareRanges(result.url)
                            document = .init(videoID: video.id, title: context.title ?? video.id, sourceLanguage: source.id,
                                targetLanguage: target.id, provider: providerKey, input: inputKey, cues: [], videoContext: context,
                                audioProgress: .init(ranges: detection.ranges, usedVoiceDetection: detection.usedVoiceDetection))
                            if let document { try await cache.save(document) }
                        } else if document?.videoContext == nil {
                            document?.videoContext = context
                        }
                        guard let checkpoint = document?.audioProgress else { throw VideoSubtitleError.invalidAudio }
                        try await audio.transcribe(result.url, language: source, ranges: checkpoint.ranges,
                                                   from: checkpoint.nextRange, engine: selectedInput.audioEngine, geminiAPIKey: geminiKey,
                                                   context: context) { [weak self] cue, done, total in
                            guard let self, self.generation == token else { throw CancellationError() }
                            try Task.checkCancellation()
                            if let cue { self.document?.cues.append(cue) }
                            self.document?.audioProgress?.nextRange = done
                            self.document?.updatedAt = Date()
                            // Persist recognition before translating: a failed translation must not resend audio.
                            if let document = self.document { try await self.cache.save(document) }
                            self.progress = Double(done) / Double(max(1, total))
                            if deferTranslation {
                                self.statusText = MediaLocalizedText("正在识别音轨（\(done) / \(total)）。识别结束后开始本地翻译。", "Recognizing audio (\(done) / \(total)). Local translation will follow.", "音声を認識中（\(done) / \(total)）。認識完了後にローカル翻訳を開始します。")
                            } else {
                                self.statusText = MediaLocalizedText("识别音轨 \(done) / \(total)，正在准备本段译文…", "Audio recognition \(done) / \(total). Translating this phrase…", "音声認識 \(done) / \(total)。この区間を翻訳中…")
                                if cue != nil, let index = self.document?.cues.indices.last {
                                    try await self.translateCue(at: index, source: source, target: target, provider: provider, token: token)
                                }
                                self.statusText = MediaLocalizedText("正在准备后续字幕（\(done) / \(total)），已有字幕可先播放。", "Preparing remaining captions (\(done) / \(total)). Ready captions can already be played.", "残りの字幕を準備中（\(done) / \(total)）。準備済みの字幕は再生できます。")
                            }
                            self.refreshCue()
                        }
                        guard self.document?.cues.isEmpty == false else {
                            throw VideoPreloadProblem(message: AppText.ui("音轨中未识别到可用语音。", "No usable speech was recognized in the audio.", "音声から認識できる発話が見つかりませんでした。"))
                        }
                        if deferTranslation {
                            try await translatePending(source: source, target: target, provider: provider, token: token,
                                                       retryingSavedCaptions: saved != nil)
                        }
                        finishedNewPreparation = try await finishCaptionPreparation()
                        return
                    }
                    if document == nil {
                        let title: String, cues: [VideoSubtitleCue], videoContext: VideoTranscriptionContext?
                        switch selectedInput {
                        case .youtube:
                            statusText = MediaLocalizedText("正在准备视频组件并获取原文字幕…首次需要下载组件。", "Preparing video tools and fetching source captions… Tools must be downloaded on first use.", "動画ツールを準備し、原文字幕を取得中…初回はツールのダウンロードが必要です。")
                            let result = try await VideoMediaTools.shared.subtitles(for: video, language: String(source.id.prefix(2)), directory: folder)
                            let referenceTitle = result.context.title ?? browserVideoTitle(for: video.id)
                            videoContext = .init(title: referenceTitle, summary: result.context.summary, keywords: result.context.keywords)
                            title = referenceTitle ?? video.id
                            cues = result.cues
                        case .imported:
                            title = browserVideoTitle(for: video.id) ?? video.id
                            cues = importedCues
                            videoContext = nil
                        case .openAI, .gemini, .nemotron, .nemotronTranscribe:
                            throw VideoSubtitleError.invalidAudio
                        }
                        guard !cues.isEmpty, cues.count <= 30_000, (cues.last?.end ?? 0) <= 43_200 else {
                            throw VideoPreloadProblem(message: AppText.ui("字幕为空或视频过长，暂无法预加载。", "Captions are empty or the video is too long to preload.", "字幕が空か、動画が長すぎるため準備できません。"))
                        }
                        document = .init(videoID: video.id, title: title, sourceLanguage: source.id,
                            targetLanguage: target.id, provider: providerKey, input: inputKey, cues: Self.group(cues),
                            videoContext: videoContext)
                        if let document { try await cache.save(document) }
                    }
                    guard document?.cues.isEmpty == false else { throw VideoSubtitleError.noSubtitles }
                    try await translatePending(source: source, target: target, provider: provider, token: token,
                                               retryingSavedCaptions: saved != nil)
                    finishedNewPreparation = try await finishCaptionPreparation()
                }
            } catch {
                finishedNewPreparation = false
                if let document { try? await cache.save(document) }
                guard generation == token else { return }
                if Task.isCancelled || error is CancellationError { statusText = MediaLocalizedText("已停止准备，已完成的字幕保留在本机。", "Preparation stopped. Completed captions remain cached.", "準備を停止しました。完了した字幕はキャッシュに保存されています。") }
                else if let pause = error as? NemotronModelPause {
                    self.error = pause.localizedDescription
                    statusText = MediaLocalizedText("本地识别已暂停，已保存进度。", "Local recognition paused. Progress is saved.", "ローカル音声認識を一時停止しました。進捗を保存しました。")
                }
                else {
                    self.error = Self.message(for: error)
                    statusText = MediaLocalizedText("准备未完成；可重试，已完成的译文会复用。", "Preparation is incomplete. Retry to reuse completed translations.", "準備は未完了です。再試行時には完了済みの翻訳を再利用します。")
                }
            }
        }
    }

    func reviewSource() { _ = startSourceReview(mode: sourceReviewMode) }
    func reviewSourceAdvanced() { _ = startSourceReview(mode: .advanced) }
    func rerunAdvancedReview() { _ = startSourceReview(mode: .advanced, restarting: true) }

    private func startSourceReview(mode: VideoSubtitleReviewMode, reusing preparedAudio: URL? = nil,
                                   directory preparedDirectory: URL? = nil, restarting: Bool = false) -> Bool {
        guard canRunSourceReview(mode: mode, restarting: restarting), var original = document,
              let video = try? YouTubeVideoReference(videoURL) else { return false }
        if restarting { original.reviewProgress = nil }
        let savedTitle = original.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if savedTitle.isEmpty || savedTitle == original.videoID,
           let title = browserVideoTitle(for: original.videoID) { original.title = title }
        let videoContext = original.videoContext ?? .init(title: original.title == original.videoID ? nil : original.title)
        let source = sourceLanguage, target = targetLanguage
        let model = translationTextModel
        let selectedReviewer = advancedReviewer
        let identity = reviewIdentity(for: mode)
        let previouslyElapsed: Double
        if !restarting, let timing = original.reviewTiming, timing.mode == mode, timing.reviewerID == identity,
           timing.elapsedSeconds.isFinite, timing.elapsedSeconds >= 0 {
            previouslyElapsed = timing.elapsedSeconds
        } else {
            previouslyElapsed = 0
        }
        let reviewer: TranscriptAIModel = switch selectedReviewer {
        case .astra: .openAI
        case .index: .index
        case .cloudflare: .cloudflare(cloudflareConfiguration)
        case .hyMT3: .local(.hyMT3)
        case let .localServer(local): localServiceModels.contains(local) ? .local(local.configuration) : .unavailable(local.title)
        case .localServerPending: .unavailable(selectedReviewer.title)
        }
        let useScreening: Bool
        if mode == .advanced, source.id != target.id,
           case let .local(localReviewer) = reviewer, localReviewer.isQwenChatModel,
           case let .local(localTranslator) = model, localTranslator.activeModelID.localizedCaseInsensitiveContains("hy-mt3") {
            useScreening = true
        } else {
            useScreening = false
        }
        if mode == .advanced && selectedReviewer != .astra { ASRModelManager.shared.refresh() }
        let useLocalAudio = mode == .advanced && selectedReviewer != .astra && localReviewAudioAvailable
        let localReviewModel = self.localReviewModel
        let readAdvancedReviewKey = advancedReviewKey
        let selection = cacheSelectionKey
        let token = UUID(); generation = token
        error = nil; runningSourceReviewMode = mode
        reviewRestartPending = restarting
        let alreadyScreened = original.reviewCheckpoint(for: mode, reviewerID: identity)?.screenedCueIndices != nil
        sourceReviewScanCount = useScreening && !alreadyScreened ? 0 : nil
        let timer = SourceReviewTimer(previousSeconds: previouslyElapsed)
        sourceReviewTimer = timer
        preparation = Task {
            var reviewDirectory = preparedDirectory
            var reviewFile = preparedAudio
            defer {
                if useLocalAudio, let file = reviewFile {
                    Task { await self.audio.stopLocalReview(from: file) }
                }
                if let reviewDirectory { try? FileManager.default.removeItem(at: reviewDirectory) }
                if generation == token {
                    reviewRestartPending = false
                    runningSourceReviewMode = nil
                    sourceReviewScanCount = nil
                    sourceReviewTimer = nil
                    preparation = nil
                }
            }
            @MainActor func checkSelection() throws {
                try Task.checkCancellation()
                guard generation == token, cacheSelectionKey == selection else { throw CancellationError() }
            }
            func withElapsedReviewTime(_ document: VideoSubtitleDocument) -> VideoSubtitleDocument {
                var document = document
                document.reviewTiming = .init(mode: mode, reviewerID: identity, elapsedSeconds: timer.elapsedSeconds)
                return document
            }
            do {
                try checkSelection()
                let astraKey: String?
                if mode == .advanced && selectedReviewer == .astra {
                    let key = try await Task.detached(operation: readAdvancedReviewKey).value
                    guard let key, !key.isEmpty else {
                        throw VideoPreloadProblem(message: AppText.ui(
                            "高级审查需要 OpenAI API 密钥。请在设置 → API 密钥 → OpenAI 中保存密钥。",
                            "Advanced review needs an OpenAI API key. Save it in Settings → API Keys → OpenAI.",
                            "詳細確認には OpenAI API キーが必要です。「設定 → API キー → OpenAI」で保存してください。"))
                    }
                    astraKey = key
                } else {
                    astraKey = nil
                }
                let reviewKey: String?
                if mode != .advanced || selectedReviewer == .astra {
                    reviewKey = astraKey
                } else {
                    reviewKey = try await Task.detached { try reviewer.readAPIKey() }.value
                }
                try checkSelection()
                let textKey: String?
                if model == .openAI, let astraKey {
                    textKey = astraKey
                } else {
                    textKey = try await Task.detached { try model.readAPIKey() }.value
                }
                let verify: (VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence = { range in
                    try checkSelection()
                    if let override = self.reviewAudioOverride { return try await override(range) }
                    if reviewFile == nil {
                        let folder = FileManager.default.temporaryDirectory
                            .appendingPathComponent("wenyi-audio-review-" + UUID().uuidString, isDirectory: true)
                        reviewDirectory = folder
                        reviewFile = try await VideoMediaTools.shared.audio(for: video, directory: folder).url
                    }
                    try checkSelection()
                    guard let file = reviewFile else { throw VideoSubtitleError.invalidAudio }
                    let evidence: VideoSubtitleAudioReviewEvidence
                    if useLocalAudio {
                        evidence = try await self.audio.reviewEvidenceLocally(from: file, range: range, language: source,
                                                                              model: localReviewModel)
                    } else {
                        guard let astraKey else { throw TranscriptAIError.missingKey }
                        evidence = try await self.audio.reviewEvidence(from: file, range: range, language: source, apiKey: astraKey)
                    }
                    try checkSelection()
                    return evidence
                }
                try await LocalModelCoordinator.shared.withJob {
                    try await VideoSubtitleReviewPipeline.run(document: original, mode: mode, recordDiagnostics: mode == .advanced,
                        reviewerID: identity,
                        screen: useScreening ? { batch in
                            try checkSelection()
                            defer {
                                if self.generation == token, let last = batch.cues.last {
                                    self.sourceReviewScanCount = last.index + 1
                                }
                            }
                            return try await self.reviewService.screenVideoSubtitles(batch, sourceLanguage: source.id,
                                targetLanguage: target.id, model: model, apiKey: textKey)
                        } : nil,
                        shouldStopOnScreenError: { $0 is LocalModelLifecycleError || $0 is ManagedTranslationError },
                        review: { batch in
                            try checkSelection()
                            if mode == .advanced {
                                return try await self.reviewService.reviewAdvancedVideoSubtitles(batch, sourceLanguage: source.id,
                                    targetLanguage: target.id, model: reviewer, apiKey: reviewKey)
                            }
                            return try await self.reviewService.reviewVideoSubtitles(batch, sourceLanguage: source.id,
                                model: model, apiKey: textKey)
                        }, retryMalformedReview: mode == .advanced && reviewer != .openAI ? { batch in
                            try checkSelection()
                            return try await self.reviewService.reviewAdvancedVideoSubtitles(batch, sourceLanguage: source.id,
                                targetLanguage: target.id, model: reviewer, apiKey: reviewKey, retryingMalformedResponse: true)
                        } : nil, audioEvidence: self.reviewAudioOverride != nil || astraKey != nil || useLocalAudio ? verify : nil,
                        translate: { context in
                            try checkSelection()
                            if source == target { return context.source }
                            return try await self.reviewService.translateReviewedSubtitle(
                                context, sourceLanguage: source.id, targetLanguage: target.id, model: model, apiKey: textKey,
                                videoContext: videoContext)
                        }, commit: { corrected in
                            try checkSelection()
                            let timed = withElapsedReviewTime(corrected)
                            try await self.cache.save(timed)
                            guard self.generation == token, self.cacheSelectionKey == selection else { throw CancellationError() }
                            self.document = timed
                            self.reviewRestartPending = false
                            self.sourceReviewScanCount = nil
                            self.refreshCue()
                        })
                }
            } catch {
                if generation == token, !Task.isCancelled, !(error is CancellationError) {
                    self.error = Self.reviewFailureMessage(for: error)
                }
            }
            if generation == token, cacheSelectionKey == selection, !isClearingCache, let document {
                let timed = withElapsedReviewTime(document)
                self.document = timed
                do {
                    try await cache.save(timed)
                } catch {
                    if self.error == nil {
                        self.error = AppText.ui("无法保存审查用时。", "Could not save the review duration.", "確認時間を保存できませんでした。")
                    }
                }
            }
        }
        return true
    }

    private func translatePending(source: LanguageOption, target: LanguageOption,
                                  provider: VideoSubtitleTranslator, token: UUID, retryingSavedCaptions: Bool) async throws {
        let total = document?.cues.count ?? 0
        for index in 0..<total {
            statusText = MediaLocalizedText("正在准备译文 \(index + 1) / \(total)，已完成的字幕可先播放。", "Translating \(index + 1) / \(total). Ready captions can already be played.", "翻訳中 \(index + 1) / \(total)。完了した字幕は再生できます。")
            try await translateCue(at: index, source: source, target: target, provider: provider, token: token,
                                   retryingSavedCaption: retryingSavedCaptions)
            if let audio = document?.audioProgress, !audio.isRecognitionComplete {
                progress = Double(audio.nextRange) / Double(max(1, audio.ranges.count))
            } else {
                progress = Double(index + 1) / Double(max(1, total))
            }
        }
    }

    private func finishCaptionPreparation() async throws -> Bool {
        guard let current = document else { return false }
        let pending = current.cues.filter { $0.translation.isEmpty }
        document?.completed = pending.isEmpty
        if let document { try await cache.save(document) }
        refreshCue()
        if let first = pending.first {
            let time = Self.timestamp(first.start)
            error = AppText.ui("Index 有 \(pending.count) 段译文未完成，第一段在 \(time)。可点击「补齐缺失字幕」重试。",
                "Index could not translate \(pending.count) captions, starting at \(time). Choose Complete captions to retry.",
                "Index で \(pending.count) 件の訳文を取得できませんでした（先頭 \(time)）。「未完了の字幕を補完」で再試行できます。")
            statusText = MediaLocalizedText("已准备 \(translatedCount) 段字幕。", "\(translatedCount) captions are ready.", "\(translatedCount) 件の字幕を準備しました。")
            progress = Double(translatedCount) / Double(current.cues.count)
            return false
        }
        statusText = MediaLocalizedText("字幕已准备完成，重播时可直接使用本机缓存。", "Captions are ready. Replay using the local cache.", "字幕の準備が完了しました。次回はキャッシュを利用できます。")
        progress = 1
        return true
    }

    private func translateCue(at index: Int, source: LanguageOption, target: LanguageOption,
                              provider: VideoSubtitleTranslator, token: UUID, retryingSavedCaption: Bool = false) async throws {
        try Task.checkCancellation()
        guard generation == token else { throw CancellationError() }
        guard let cue = document?.cues[index], cue.translation.isEmpty else { return }
        let translated: String
        do {
            translated = try await translatedText(cue.source, source: source, target: target, provider: provider,
                                                  retryingSavedCaption: retryingSavedCaption)
        } catch let error as LocalTranslationError where provider == .index {
            switch error {
            case .indexWrongLanguage, .indexInvalidCaption, .indexEmpty, .indexTruncated:
                // Leave this cue pending for the next preparation, and keep processing other cues.
                return
            default: throw error
            }
        }
        try Task.checkCancellation()
        guard generation == token else { throw CancellationError() }
        document?.cues[index].translation = translated
        document?.updatedAt = Date()
        refreshCue()
        if let document { try await cache.save(document) }
    }

    private func translatedText(_ text: String, source: LanguageOption, target: LanguageOption,
                                provider: VideoSubtitleTranslator, retryingSavedCaption: Bool) async throws -> String {
        if source == target { return text }
        let videoContext: VideoTranscriptionContext?
        if let document, !document.input.hasPrefix("import:") {
            videoContext = document.videoContext ?? .init(title: document.title == document.videoID ? nil : document.title)
        } else {
            videoContext = nil
        }
        switch provider {
        case .cloudflare:
            let configuration = cloudflareConfiguration
            let key = try await Task.detached { try CloudflareAPIKeyStore.readAPIKey() }.value
            return try await CloudflareTranslationService.shared.translate(text, source: source.id,
                target: target.id, configuration: configuration, key: key, videoContext: videoContext)
        case .openAI:
            return try await openAI.translate(text, source: source, target: target, model: .defaultTextTranslationModel, videoContext: videoContext)
        case .index:
            var configuration = LocalTranslationConfiguration()
            configuration.enabled = true; configuration.onlineIndex = true
            return try await indexTranslation.translate(text, source: source.id,
                target: target.id, configuration: configuration, videoContext: videoContext, asSingleCaption: true,
                recoverMissingMediaCaption: retryingSavedCaption)
        case .hyMT3:
            return try await indexTranslation.translate(text, source: source.id,
                target: target.id, configuration: .hyMT3, videoContext: videoContext, asSingleCaption: true)
        case let .localServer(local):
            guard localServiceModels.contains(local) else { throw TranscriptAIError.unsupported(local.title) }
            let configuration = local.configuration
            let key = try await Task.detached { try configuration.readAPIKey() }.value
            return try await indexTranslation.translate(text, source: source.id, target: target.id,
                configuration: configuration, apiKey: key, videoContext: videoContext, asSingleCaption: true)
        }
    }

    var defersLocalTranslationUntilRecognitionEnds: Bool {
        input == .nemotronTranscribe && sourceLanguage != targetLanguage && translator.usesLocalModel
    }

    var localReviewModel: ManagedNemotronModel {
        guard input == .nemotronTranscribe, !advancedReviewer.usesLocalModel,
              !defersLocalTranslationUntilRecognitionEnds else { return .streaming }
        return .transcribe
    }

    var localReviewAudioAvailable: Bool {
        let asrModel = localReviewModel
        if asrModel == .streaming, !["en", "ja"].contains(String(sourceLanguage.id.prefix(2))) {
            return false
        }
        return ASRModelManager.shared.installed[asrModel.modelID] != nil
            && (try? NemotronVideoRecognizer.validate(model: asrModel)) != nil
    }

    static func timestamp(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    func cancel() { preparation?.cancel() }
    func importSubtitles() {
        guard !isPreparing, !isClearingCache else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.plainText, .data]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else { throw VideoSubtitleError.invalidSubtitles }
            let data = try Data(contentsOf: file)
            imported = try VideoSubtitleTimeline.parse(data)
            importedHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            input = .imported; error = nil; statusText = MediaLocalizedText("已导入 \(file.lastPathComponent)，共 \(imported.count) 段。", "Imported \(file.lastPathComponent): \(imported.count) captions.", "\(file.lastPathComponent) を読み込みました（\(imported.count) 件）。")
        } catch { self.error = Self.message(for: error) }
    }

    func connect(prepareCaptions: Bool = false) {
        guard !isClearingCache else { return }
        disconnect()
        let token = UUID(); connectionGeneration = token
        let selectedBrowser = browser
        isConnecting = true
        connectionStatusText = MediaLocalizedText("正在连接 \(selectedBrowser.title)…", "Connecting to \(selectedBrowser.title)…", "\(selectedBrowser.title) に接続中…")
        monitoring = Task {
            var initial = true
            var needsPreparation = prepareCaptions
            while !Task.isCancelled {
                do {
                    let pinnedSelection = isPreparing || isReviewingSource
                    let discoverVideo = needsPreparation && !pinnedSelection
                    let preparingVideoID = pinnedSelection ? (try? YouTubeVideoReference(videoURL))?.id : nil
                    let snapshot = try await connection.read(selectedBrowser, initial: initial,
                        videoID: discoverVideo ? nil : document?.videoID ?? preparingVideoID ?? connectedVideoID)
                    guard connectionGeneration == token, !Task.isCancelled else { return }
                    let shouldPrepare = discoverVideo && !isPreparing && !isReviewingSource
                    needsPreparation = false
                    initial = false
                    isConnecting = false
                    let currentVideo = try YouTubeVideoReference(snapshot.url ?? "")
                    if shouldPrepare {
                        videoURL = currentVideo.url.absoluteString
                        if !isPreparing { updateVideoTitle(snapshot.title ?? "", video: currentVideo) }
                        if !hasMatchingDocument { document = nil; activeCue = nil }
                    } else if videoURL.isEmpty { videoURL = currentVideo.url.absoluteString }
                    connectedVideoID = currentVideo.id
                    isConnected = true; playbackTime = snapshot.time ?? 0
                    isPaused = snapshot.paused ?? true; isAd = snapshot.ad ?? false
                    if let document, currentVideo.id != document.videoID {
                        activeCue = nil; connectionStatusText = MediaLocalizedText("当前视频与已准备的字幕不同，请切回原视频。", "This video does not match the prepared captions. Return to the original video.", "準備した字幕と動画が一致しません。元の動画に戻ってください。")
                    } else {
                        connectionStatusText = isAd ? MediaLocalizedText("广告播放中，字幕暂时隐藏", "Ad playing; captions hidden temporarily", "広告の再生中は字幕を非表示にします") : isPaused ? MediaLocalizedText("已同步 · 已暂停", "Synced · Paused", "同期済み・一時停止中") : MediaLocalizedText("已同步 · \(snapshot.rate ?? 1)×", "Synced · \(snapshot.rate ?? 1)×", "同期済み・\(snapshot.rate ?? 1) 倍速")
                        refreshCue()
                    }
                    if shouldPrepare { prepare(whileConnected: true) }
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    guard connectionGeneration == token, !Task.isCancelled else { return }
                    if let readError = error as? VideoPlaybackReadError, readError.canRetry {
                        initial = false
                        connectionStatusText = MediaLocalizedText("视频窗口切换中，正在恢复原视频同步…", "Restoring video sync after a window change…", "動画ウィンドウの切り替え後、元の動画との同期を復旧中…")
                        do { try await Task.sleep(for: .milliseconds(500)) }
                        catch { return }
                        continue
                    }
                    connectionStatusText = MediaLocalizedText(verbatim: Self.message(for: error))
                    isConnecting = false; isConnected = false; activeCue = nil; return
                }
            }
        }
    }
    var canTogglePlayback: Bool { isConnected && !isChangingPlayback && connectedVideoID != nil }

    func togglePlayback() async {
        guard canTogglePlayback, let videoID = connectedVideoID else { return }
        let token = connectionGeneration
        let paused = !isPaused
        isChangingPlayback = true
        defer { if connectionGeneration == token { isChangingPlayback = false } }
        do {
            let snapshot = try await connection.setPaused(paused, browser: browser, videoID: videoID)
            guard connectionGeneration == token, isConnected else { return }
            isPaused = snapshot.paused ?? isPaused
            playbackTime = snapshot.time ?? playbackTime
            refreshCue()
        } catch {
            guard connectionGeneration == token, isConnected else { return }
            self.error = error.localizedDescription
        }
    }

    func disconnect() {
        isChangingPlayback = false
        connectionGeneration = UUID(); monitoring?.cancel(); monitoring = nil
        isConnecting = false; isConnected = false; connectedVideoID = nil; activeCue = nil; connectionStatusText = MediaLocalizedText("未连接浏览器", "Browser not connected", "ブラウザ未接続")
    }
    func refreshCue() {
        guard isConnected, !isAd, let document, connectedVideoID == document.videoID else { activeCue = nil; return }
        activeCue = VideoSubtitleTimeline.activeCue(in: document.cues, at: playbackTime - timingOffset)
    }
    func toggleOverlay() {
        if overlayVisible { overlay?.close(); overlayVisible = false }
        else {
            if overlay == nil { overlay = VideoSubtitleOverlayController(store: self) }
            overlay?.show(); overlayVisible = true
        }
    }
    func export() {
        guard let document else { return }
        do { try Self.exportSRT(document, browserTitle: browserVideoTitle(for: document.videoID)) }
        catch { self.error = AppText.subtitleExportFailed }
    }

    static func srtExportFileName(for document: VideoSubtitleDocument, browserTitle: String? = nil) -> String {
        let savedTitle = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = savedTitle.isEmpty || savedTitle == document.videoID ? browserTitle ?? savedTitle : savedTitle
        let safeTitle = title.replacingOccurrences(of: #"[/\\:*?"<>|\p{Cc}\s]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let prefix = "wenyi-"
        let suffix = ".srt"
        // Fit the filename in one filesystem component without cutting a Unicode character.
        var remainingBytes = 255 - prefix.utf8.count - suffix.utf8.count
        var shortenedTitle = ""
        for character in safeTitle {
            let size = String(character).utf8.count
            guard size <= remainingBytes else { break }
            shortenedTitle.append(character)
            remainingBytes -= size
        }
        let fileTitle = shortenedTitle.trimmingCharacters(in: .whitespaces)
        return prefix + (fileTitle.isEmpty ? document.videoID : fileTitle) + suffix
    }

    static func exportSRT(_ document: VideoSubtitleDocument, browserTitle: String? = nil) throws {
        let text = VideoSubtitleTimeline.srt(document.cues)
        guard !text.isEmpty else { throw VideoSubtitleError.noSubtitles }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = srtExportFileName(for: document, browserTitle: browserTitle)
        if let srtType = UTType(filenameExtension: "srt") {
            panel.allowedContentTypes = [srtType]
        }
        guard panel.runModal() == .OK, let file = panel.url else { return }
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
    private static func group(_ values: [VideoSubtitleCue]) -> [VideoSubtitleCue] {
        var result: [VideoSubtitleCue] = []
        for cue in values {
            if let last = result.last, cue.start - last.end <= 0.5,
               cue.end - last.start <= 8, last.source.count + cue.source.count <= 200 {
                result[result.count - 1].source += "\n" + cue.source
                result[result.count - 1].end = cue.end
            } else { result.append(.init(id: result.count, start: cue.start, end: cue.end, source: cue.source)) }
        }
        return result
    }
    private static func message(for error: Error) -> String {
        if error is VideoSubtitleError { return AppText.ui("无法读取视频或字幕，请检查 YouTube 链接及 SRT／VTT 文件。", "Cannot read the video or captions. Check the YouTube link and SRT / VTT file.", "動画または字幕を読み込めません。YouTube リンクと SRT／VTT ファイルを確認してください。") }
        return error.localizedDescription
    }

    private static func reviewFailureMessage(for error: Error) -> String {
        switch error as? VideoSubtitleReviewError {
        case .invalidReviewResponse:
            AppText.ui("审查模型没有返回可读取的审查结果。可从已保存的进度继续。", "The review model did not return readable review data. You can resume from saved progress.", "確認モデルが読み取れる確認結果を返しませんでした。保存済みの進捗から再開できます。")
        case .emptyTranslation:
            AppText.ui("审查后的重译返回空白。可从已保存的进度继续。", "Retranslation returned empty text. You can resume from saved progress.", "修正後の再翻訳結果が空でした。保存済みの進捗から再開できます。")
        case .invalidResult:
            AppText.ui("保存的审查进度无效。", "The saved review progress is invalid.", "保存済みの確認進捗が無効です。")
        case .incompleteCaptions:
            AppText.ui("请先完成字幕准备再审查。", "Complete caption preparation before reviewing.", "確認する前に字幕の準備を完了してください。")
        case nil:
            AppText.ui("字幕审查未完成：\(message(for: error))", "Caption review stopped: \(message(for: error))", "字幕の確認が中断されました：\(message(for: error))")
        }
    }
}
