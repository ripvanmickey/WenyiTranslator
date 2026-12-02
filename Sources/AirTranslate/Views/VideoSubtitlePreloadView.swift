import AppKit
import SwiftUI
import AirTranslateCore

struct VideoSubtitlePreloadView: View {
    @Bindable var model: VideoSubtitlePreloadStore
    @Bindable var session: TranslationSessionStore
    var onClose: () -> Void = {}
    @Environment(\.openSettings) private var openSettings
    @State private var pendingCacheRemoval: VideoSubtitleCacheScope?
    @State private var modelConfiguration: ModelConfiguration?

    private enum ModelConfiguration: Identifiable {
        case local(MediaLocalModelUse), online(CredentialProvider)
        case speech(LocalRecognitionEngine)

        var id: String {
            switch self {
            case let .local(use): "local:" + use.rawValue
            case let .online(provider): provider.rawValue
            case let .speech(engine): "speech:" + engine.rawValue
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "play.rectangle").font(.system(size: 21)).foregroundStyle(AirTranslateDesign.Palette.accent)
                    Text(AppText.ui("媒体", "Media", "メディア")).font(.system(size: 22, weight: .semibold))
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 13)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .disabled(model.isConfigurationLocked).help(AppText.ui("关闭媒体设置", "Close Media Settings", "メディア設定を閉じる"))
                        .accessibilityIdentifier("closeMediaSidebar")
                }
                note(AppText.ui("继续在 Chrome／Safari 播放 YouTube，字幕跟随视频时间显示。", "Play YouTube in Chrome or Safari. Captions follow the video timeline.", "Chrome／Safari で YouTube を再生すると、動画の時刻に合わせて字幕を表示します。"))

                browserSyncSection
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppText.ui("视频链接", "Video link", "動画リンク")).font(.system(size: 13, weight: .semibold))
                    TextField("https://www.youtube.com/watch?v=…", text: Binding(get: { model.videoURL }, set: { model.setVideoURLManually($0) }))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(AppText.ui("YouTube 视频链接", "YouTube video link", "YouTube 動画リンク"))
                        .disabled(model.isConfigurationLocked)
                    if let title = model.currentVideoTitle {
                        Text(verbatim: title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("mediaVideoTitle")
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(AppText.ui("原文", "Original", "原文")).foregroundStyle(.secondary)
                        languagePicker(source: true)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(AppText.ui("译文", "Translation", "訳文")).foregroundStyle(.secondary)
                        languagePicker(source: false)
                    }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(AppText.ui("原文", "Original", "原文")); Spacer(minLength: 8); languagePicker(source: true) }
                        HStack { Text(AppText.ui("译文", "Translation", "訳文")); Spacer(minLength: 8); languagePicker(source: false) }
                    }
                }.font(.system(size: 12)).disabled(model.isConfigurationLocked)

                note(model.titleLanguageStatus)

                captionSourceSection
                translatorSection

                if model.input.supportsReview(.advanced) {
                    sourceReviewControls
                }

                Divider()
                ViewThatFits(in: .horizontal) {
                    preparationActions.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 8) {
                        prepareButton
                        if model.isPreparing { Button(AppText.ui("停止", "Stop", "停止")) { model.cancel() } }
                        if model.document != nil { exportButton }
                    }
                }
                cacheMenu
                if model.isPreparing { ProgressView(value: model.progress) }
                if model.isClearingCache { ProgressView().controlSize(.small) }
                if let preparedStatus = model.preparedCaptionStatus {
                    Text(preparedStatus)
                        .font(.system(size: 12)).foregroundStyle(AirTranslateDesign.Palette.live)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    note(model.status)
                }
                if let error = model.error {
                    Label(error, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 28).padding(.vertical, 26)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AirTranslateDesign.Palette.canvas)
        .accessibilityIdentifier("mediaSettingsSidebar")
        .task(id: model.cacheSelectionKey) { await model.restoreCachedSelection() }
        .onAppear {
            ASRModelManager.shared.refresh()
            ManagedTranslationModel.shared.refresh()
        }
        .sheet(item: $modelConfiguration) { configuration in
            switch configuration {
            case let .local(use):
                LocalTranslationConfigurationSheet(session: session, media: (model, use))
            case let .online(provider):
                modelSettingsSheet(title: provider.title) {
                    ScrollView { APIKeySettingsView(session: session, onlyProvider: provider) }
                        .frame(height: 360)
                }
            case let .speech(engine):
                LocalRecognitionSettingsView(session: session, isOnlineIndex: false,
                                             managementOnly: true, mediaEngine: engine,
                                             onConfirmMediaEngine: { engine in
                                                 guard !model.isConfigurationLocked,
                                                       let selected = VideoSubtitleInput.allCases.first(where: { $0.audioEngine.managedLocalEngine == engine }) else { return }
                                                 model.input = selected
                                             },
                                             onManageModel: {})
            }
        }
        .onChange(of: model.timingOffset) { _, _ in model.refreshCue() }
        .alert(AppText.ui("清除字幕缓存？", "Clear subtitle cache?", "字幕キャッシュを消去しますか？"),
               isPresented: Binding(get: { pendingCacheRemoval != nil }, set: { if !$0 { pendingCacheRemoval = nil } }),
               presenting: pendingCacheRemoval) { scope in
            Button(AppText.ui("清除缓存", "Clear cache", "キャッシュを消去"), role: .destructive) {
                Task { await model.clearSubtitleCache(scope) }
            }
            Button(AppText.cancel, role: .cancel) {}
        } message: { scope in
            let removalMessage = switch scope {
            case .video:
                AppText.ui("将清除当前视频在本机的所有字幕版本。下次使用时需要重新准备字幕。",
                    "All locally cached caption versions for this video will be removed. Prepare the captions again before use.",
                    "現在の動画の字幕キャッシュをすべて消去します。次に使うときは字幕を再度準備してください。")
            case .all:
                AppText.ui("将清除所有视频在本机的字幕缓存。下次使用时需要重新准备字幕。",
                    "Locally cached captions will be removed for all videos. Prepare the captions again before use.",
                    "すべての動画の字幕キャッシュを消去します。次に使うときは字幕を再度準備してください。")
            }
            let stopsActiveWork = (model.isPreparing || model.isReviewingSource)
                && scope.includes(model.cacheVideoID ?? "")
            Text(stopsActiveWork ? removalMessage + "\n\n" + AppText.ui(
                "清除前会先停止正在进行的字幕准备或审查。",
                "Any caption preparation or review in progress will stop before the cache is cleared.",
                "処理中の字幕の準備や確認を停止してから、キャッシュを消去します。") : removalMessage)
        }
    }


    @ViewBuilder private var captionSourceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AppText.ui("字幕来源", "Caption source", "字幕ソース")).font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                Picker(AppText.ui("字幕来源", "Caption source", "字幕ソース"), selection: $model.input) {
                    ForEach(VideoSubtitleInput.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).labelsHidden()
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                if model.showsImportAction {
                    Button(AppText.ui("导入…", "Import…", "読み込む…")) { model.importSubtitles() }.fixedSize()
                        .accessibilityIdentifier("mediaImportSubtitles")
                }
                if model.input == .openAI { configureOpenAI }
                if model.showsGeminiConfiguration {
                    Button(AppText.ui("配置", "Configure", "設定")) {
                        session.requestAPIKeySettings(provider: .gemini)
                        openSettings()
                    }.fixedSize().accessibilityIdentifier("mediaConfigureGemini")
                }
                if let engine = model.input.audioEngine.managedLocalEngine {
                    Button(AppText.ui("模型", "Model", "モデル")) {
                        modelConfiguration = .speech(engine)
                    }.fixedSize().accessibilityIdentifier("mediaNemotronModelSettings")
                }
            }
        }.disabled(model.isConfigurationLocked)
        if let modelID = model.input.audioEngine.managedLocalEngine?.managedModelID,
           let configuration = ASRManagedModel.all.first(where: { $0.id == modelID })?.minimumConfiguration {
            note(configuration)
        }
        if model.input == .nemotronTranscribe {
            note(AppText.ui("检测到其他本地大模型时，30B 会暂停并保留已识别的字幕。",
                "30B pauses if another local large model is detected and keeps recognized captions.",
                "他のローカル大規模モデルを検出すると、30B を一時停止し、認識済みの字幕を保存します。"))
            if model.defersLocalTranslationUntilRecognitionEnds {
                note(AppText.ui("先完成语音识别，再加载本地翻译模型。", "Local translation starts after audio recognition finishes.",
                    "音声認識が完了してからローカル翻訳を開始します。"))
            }
        }
        note(model.input == .qwen
            ? AppText.ui("Qwen3-ASR 在本机识别音轨，推荐用于英语，需先下载模型。字幕文字和可用的视频标题、简介、关键词发送给所选翻译服务。", "Qwen3-ASR recognizes audio on this Mac after its model is downloaded and is recommended for English. Caption text and available video title, description, and keywords go to your translation service.", "モデルをダウンロードすると、Qwen3-ASR がこの Mac で音声を認識します。英語におすすめです。字幕テキストと取得できた動画タイトル、説明、キーワードを選択した翻訳サービスに送信します。")
            : model.input.audioEngine.managedLocalEngine != nil
            ? AppText.ui("Nemotron 在本机识别音轨，需先下载模型。字幕文字和可用的视频标题、简介、关键词发送给所选翻译服务。", "Nemotron recognizes audio on this Mac after its model is downloaded. Caption text and available video title, description, and keywords go to your translation service.", "モデルをダウンロードすると、Nemotron がこの Mac で音声を認識します。字幕テキストと取得できた動画タイトル、説明、キーワードを選択した翻訳サービスに送信します。")
            : model.input == .gemini
            ? AppText.ui("语音片段发送给 Gemini 3.5 Transcribe 识别。字幕文字和可用的视频标题、简介、关键词发送给所选翻译服务。会产生相应 API 用量。", "Speech segments go to Gemini 3.5 Transcribe. Caption text and available video title, description, and keywords go to your translation service. API usage applies.", "発話ごとの音声を Gemini 3.5 Transcribe に送信します。字幕テキストと取得できた動画タイトル、説明、キーワードを選択した翻訳サービスに送信します。API 利用量が発生します。")
            : model.input == .openAI
            ? AppText.ui("GPT-Transcribe 接收音轨片段和可用的视频标题、简介及关键词。所选翻译服务接收字幕文字和这些视频资料。会产生相应 API 用量。", "GPT-Transcribe receives speech segments and available video titles, descriptions, and keywords. The selected translation service receives caption text and the same video details. API usage applies.", "GPT-Transcribe には音声区間と取得できた動画タイトル、説明、キーワードを送信します。選択した翻訳サービスには字幕テキストと同じ動画情報を送信します。API 利用量が発生します。")
            : model.input == .youtube
            ? AppText.ui("跳过语音识别，将 YouTube 字幕和可用的视频标题、简介、关键词直接发送给所选翻译服务。", "Skip speech recognition and send YouTube captions and the available video title, description, and keywords directly to your translation service.", "音声認識を省略し、YouTube 字幕と取得できた動画タイトル、説明、キーワードを選択した翻訳サービスに直接送信します。")
            : AppText.ui("将导入的字幕文字发送给所选翻译服务。", "Send imported caption text to your translation service.", "読み込んだ字幕テキストを選択した翻訳サービスに送信します。"))
    }

    @ViewBuilder private var translatorSection: some View {
        let choices = model.availableTranslators
        VStack(alignment: .leading, spacing: 8) {
            Text(AppText.ui("翻译模型", "Translation model", "翻訳モデル")).font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                Picker(AppText.ui("翻译模型", "Translation model", "翻訳モデル"), selection: $model.translator) {
                    if !choices.contains(model.translator) {
                        Text(unavailableModelTitle(model.translator.title)).tag(model.translator).disabled(true)
                    }
                    ForEach(choices) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).labelsHidden()
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                modelConfigurationMenu(for: .translation).accessibilityIdentifier("mediaConfigureTranslationModels")
            }
        }.disabled(model.isConfigurationLocked)
    }

    private func modelConfigurationMenu(for use: MediaLocalModelUse) -> some View {
        Menu(AppText.ui("配置", "Configure", "設定")) {
            Button(AppText.ui("本地模型…", "Local models…", "ローカルモデル…")) { modelConfiguration = .local(use) }
            Divider()
            ForEach([CredentialProvider.openAI, .cloudflare, .indexOnline]) { provider in
                Button(provider.title + "…") { modelConfiguration = .online(provider) }
            }
        }.fixedSize()
    }

    private func modelSettingsSheet<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            content()
            HStack {
                Spacer()
                Button(AppText.ui("关闭", "Close", "閉じる")) { modelConfiguration = nil }
                    .keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width: 560)
    }

    private func unavailableModelTitle(_ title: String) -> String {
        AppText.ui("\(title) · 暂不可用", "\(title) · Unavailable", "\(title) · 利用できません")
    }

    private var cacheMenu: some View {
        Menu {
            Button(AppText.ui("清除当前视频", "Clear current video", "現在の動画を消去")) {
                if let videoID = model.cacheVideoID { pendingCacheRemoval = .video(videoID) }
            }.disabled(model.cacheVideoID == nil)
            Button(AppText.ui("清除所有视频", "Clear all videos", "すべての動画を消去")) {
                pendingCacheRemoval = .all
            }
        } label: {
            Label(AppText.ui("清除字幕缓存…", "Clear subtitle cache…", "字幕キャッシュを消去…"), systemImage: "trash")
        }
        .fixedSize()
        .disabled(!model.canClearSubtitleCache)
        .accessibilityIdentifier("mediaClearSubtitleCache")
    }

    private var browserSyncSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppText.ui("浏览器同步", "Browser sync", "ブラウザ同期")).font(.system(size: 15, weight: .semibold))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { browserPicker; connectionButton }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { browserPicker; connectionButton }
            }
            Text(model.isConnected ? AppText.ui("\(model.connectionStatus)。暂停、拖动和倍速时，左侧字幕随播放时间更新。", "\(model.connectionStatus). Captions follow pauses, seeking, and playback speed.", "\(model.connectionStatus)。一時停止、シーク、再生速度の変更に合わせて字幕を更新します。") : model.connectionStatus)
                .font(.system(size: 12)).foregroundStyle(model.isConnected ? Color.secondary : .orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(AppText.ui("字幕延后", "Caption delay", "字幕の遅延"))
                Stepper(value: $model.timingOffset, in: -5...5, step: 0.1) {
                    Text(String(format: AppText.ui("%+.1f 秒", "%+.1f s", "%+.1f 秒"), model.timingOffset)).monospacedDigit()
                }.fixedSize()
            }
            BrowserSyncSetupGuide(browser: model.browser)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var prepareButton: some View {
        Button(model.prepareTitle, systemImage: "arrow.down.circle") { model.prepare() }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(!model.canPrepare)
    }
    private var sourceReviewControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            reviewModelControls
            if model.isReviewingSource {
                Button(AppText.ui("停止审查", "Stop review", "確認を停止")) { model.cancel() }
            } else if model.selectedReviewModel != nil {
                if model.canReviewSourceAdvanced || model.canRerunAdvancedReview { advancedReviewAction }
            } else if model.canReviewSource {
                let title = model.sourceReviewCheckpoint == nil
                    ? AppText.ui("校对原文", "Review original", "原文を校正")
                    : AppText.ui("继续校对", "Continue review", "校正を再開")
                Button(title, systemImage: "sparkles") { model.reviewSource() }
                    .accessibilityIdentifier("mediaReviewSource")
            }
            if let summary = model.sourceReviewSummary { note(summary) }
            if model.isReviewingSource {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if let duration = model.sourceReviewDuration { note(duration) }
                }
            } else if let duration = model.sourceReviewDuration {
                note(duration)
            }
        }
    }

    private var reviewModelControls: some View {
        let choices = model.availableReviewers
        return VStack(alignment: .leading, spacing: 8) {
            Text(AppText.ui("审查模型", "Review model", "確認モデル")).font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                Picker(AppText.ui("审查模型", "Review model", "確認モデル"), selection: $model.selectedReviewModel) {
                    Text(AppText.ui("无", "None", "なし")).tag(nil as VideoAdvancedReviewer?)
                    if let selected = model.selectedReviewModel, !choices.contains(selected) {
                        Text(unavailableModelTitle(selected.title)).tag(Optional(selected)).disabled(true)
                    }
                    ForEach(choices) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.menu).labelsHidden()
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("mediaAdvancedReviewModel")
                Spacer(minLength: 0)
                modelConfigurationMenu(for: .review).accessibilityIdentifier("mediaConfigureReviewModels")
            }.disabled(model.isPreparing || model.isReviewingSource || model.isClearingCache)
            if let reviewer = model.selectedReviewModel { advancedReviewNotes(for: reviewer) }
        }
    }

    @ViewBuilder private func advancedReviewNotes(for reviewer: VideoAdvancedReviewer) -> some View {
        if reviewer == .astra {
            note(AppText.ui("Astra 会收到原文、译文、视频标题和前后字幕。需要复听时，短音频发送给 GPT-Transcribe。需要 OpenAI API 密钥。",
                "Astra receives captions, their translations, the video title, and context. GPT-Transcribe receives short excerpts when needed. An OpenAI API key is required.",
                "Astra に原文、訳文、タイトル、前後の字幕を送信します。確認が必要な短い音声は GPT-Transcribe に送信します。OpenAI の API キーが必要です。"))
        } else {
            if reviewer == .index || reviewer == .cloudflare {
                note(AppText.ui("所选审查服务会收到原文、译文、视频标题和前后字幕。",
                    "The selected review service receives captions, their translations, the video title, and surrounding captions.",
                    "選択した確認サービスに原文、訳文、動画タイトル、前後の字幕を送信します。"))
            }
            let speechModel = model.localReviewModel == .transcribe ? "Nemotron 30B" : "Nemotron 0.6B"
            note(model.localReviewAudioAvailable
                 ? AppText.ui("需要复听时，\(speechModel) 在本机识别短音频。",
                    "\(speechModel) verifies short audio excerpts on this Mac when needed.",
                    "必要に応じて、\(speechModel) がこの Mac で短い音声を再認識します。")
                 : AppText.ui("本机复听需要可用的 \(speechModel) 模型。无法复听时会保留原文。",
                    "On-device audio verification requires an available \(speechModel) model. The original text is kept when verification is unavailable.",
                    "ローカル音声確認には利用可能な \(speechModel) モデルが必要です。確認できない場合は原文を保持します。"))
        }
        note(AppText.ui("需要修改的段落用所选翻译模型重译。", "The selected translation model retranslates affected captions.", "修正箇所は選択した翻訳モデルで再翻訳します。"))
    }

    private var advancedReviewAction: some View {
        let canRerun = model.canRerunAdvancedReview
        let title = if canRerun {
            AppText.ui("重新逐句审查", "Review every sentence again", "文ごとに再確認")
        } else if model.advancedReviewCheckpoint != nil {
            AppText.ui("继续高级审查", "Continue advanced review", "詳細確認を再開")
        } else {
            AppText.ui("开始高级审查", "Start advanced review", "詳細確認を開始")
        }
        return Button(title, systemImage: "sparkles") {
            if canRerun { model.rerunAdvancedReview() }
            else { model.reviewSourceAdvanced() }
        }
        .disabled(!model.availableReviewers.contains(model.advancedReviewer))
        .accessibilityIdentifier("mediaReviewSourceAdvanced")
    }
    private var exportButton: some View {
        Button(AppText.ui("导出字幕…", "Export…", "書き出す…")) { model.export() }
    }
    private var preparationActions: some View {
        HStack(spacing: 10) {
            prepareButton
            if model.isPreparing { Button(AppText.ui("停止", "Stop", "停止")) { model.cancel() } }
            if model.document != nil { exportButton }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var browserPicker: some View {
        Picker(AppText.ui("浏览器", "Browser", "ブラウザ"), selection: $model.browser) {
            ForEach(VideoPlaybackBrowser.allCases) { VideoBrowserLabel(browser: $0).tag($0) }
        }.pickerStyle(.menu).labelsHidden().disabled(model.isConfigurationLocked)
    }
    private var connectionButton: some View {
        Button(model.isConnected || model.isConnecting ? AppText.ui("断开连接", "Disconnect", "接続を解除") : AppText.locateCurrentVideo) {
            if model.isConnected || model.isConnecting { model.disconnect() } else { model.connect(prepareCaptions: true) }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func languagePicker(source: Bool) -> some View {
        Picker(source ? AppText.ui("原文", "Original", "原文") : AppText.ui("译文", "Translation", "訳文"), selection: source ? Binding(get: { model.sourceLanguage }, set: { model.setSourceLanguageManually($0) }) : $model.targetLanguage) {
            ForEach(LanguageOption.supported) { Text($0.localizedTitle).tag($0) }
        }.pickerStyle(.menu).labelsHidden().controlSize(.small)
            .frame(width: InterfaceLocalization.interfaceLanguage == .english ? (source ? 110 : 150) : (source ? 86 : 120))
            .fixedSize(horizontal: false, vertical: true)
    }
    private var configureOpenAI: some View {
        Button(AppText.ui("配置", "Configure", "設定")) {
            session.requestAPIKeySettings(provider: .openAI)
            openSettings()
        }.fixedSize().accessibilityIdentifier("mediaConfigureOpenAI")
    }
}

struct MediaCaptionBoardView: View {
    @Bindable var model: VideoSubtitlePreloadStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFollowingPlayback = true
    @State private var centeredCueID: Int?

    var body: some View {
        let cues = model.captionHistory
        let currentID = cues.isEmpty ? nil : model.mainCaptionPart?.id
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label(model.isConnected ? AppText.ui("已同步", "Synced", "同期済み") : AppText.ui("媒体字幕", "Media captions", "メディア字幕"), systemImage: model.isConnected ? "link.circle.fill" : "play.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(model.isConnected ? AirTranslateDesign.Palette.live : AirTranslateDesign.Palette.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(AirTranslateDesign.Palette.raised, in: Capsule())
                Menu {
                    Picker(AppText.ui("原文", "Original", "原文"), selection: Binding(get: { model.sourceLanguage }, set: { model.setSourceLanguageManually($0) })) {
                        ForEach(LanguageOption.supported) { Text($0.localizedTitle).tag($0) }
                    }
                    Picker(AppText.ui("译文", "Translation", "訳文"), selection: $model.targetLanguage) {
                        ForEach(LanguageOption.supported) { Text($0.localizedTitle).tag($0) }
                    }
                } label: {
                    Label("\(model.sourceLanguage.localizedTitle) → \(model.targetLanguage.localizedTitle)", systemImage: "arrow.up.arrow.down")
                        .foregroundStyle(AirTranslateDesign.Palette.accent)
                }
                .menuStyle(.borderlessButton).fixedSize()
                .disabled(model.isConfigurationLocked)
                Spacer(minLength: 12)
                Label(AppText.ui("媒体字幕", "Media captions", "メディア字幕"), systemImage: "play.rectangle").foregroundStyle(.secondary)
            }
            .font(.system(size: 13)).lineLimit(1)
            .padding(.horizontal, 28).frame(height: 58)

            HStack {
                Label(AppText.ui("视频时间 · \(VideoSubtitlePreloadStore.timestamp(model.playbackTime))", "Video time · \(VideoSubtitlePreloadStore.timestamp(model.playbackTime))", "動画の時刻・\(VideoSubtitlePreloadStore.timestamp(model.playbackTime))"), systemImage: "play.circle")
                    .foregroundStyle(AirTranslateDesign.Palette.captionSource)
                if model.isAd {
                    Text(AppText.ui("广告播放中", "Ad playing", "広告再生中")).foregroundStyle(.secondary)
                }
                Spacer()
                if !isFollowingPlayback, model.isConnected, !cues.isEmpty {
                    Button(AppText.ui("返回当前字幕", "Return to Current Caption", "現在の字幕に戻る"), systemImage: "play.circle") {
                        isFollowingPlayback = true
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("mediaReturnToCurrentCaption")
                }
                if let preparedStatus = model.preparedCaptionStatus {
                    Text(preparedStatus).foregroundStyle(.gray)
                }
            }
            .font(.system(size: 12)).monospacedDigit()
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 40).padding(.top, 26).padding(.bottom, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if cues.isEmpty {
                            VideoSubtitleTextView(cue: nil,
                                placeholder: model.isConnected ? AppText.ui("播放到已准备的时间段时显示字幕", "Captions appear when playback reaches a prepared segment.", "準備済みの区間に達すると字幕を表示します。") : AppText.ui("在右侧准备字幕并连接浏览器，字幕将在这里随视频显示。", "Prepare captions on the right and connect your browser to show synchronized captions here.", "右側で字幕を準備し、ブラウザに接続すると、動画に合わせてここに字幕を表示します。"),
                                sourceColor: AirTranslateDesign.Palette.captionSource,
                                  translationColor: AirTranslateDesign.Palette.captionTranslation)
                                .padding(.vertical, 18)
                        } else {
                            ForEach(cues) { cue in
                                VStack(alignment: .leading, spacing: 20) {
                                    ForEach(Array(model.playbackParts(for: cue).enumerated()), id: \.offset) { index, part in
                                        if model.showsTranslation || !part.source.isEmpty {
                                            let id = VideoSubtitlePlaybackPart.ID(cue: cue.id, part: index)
                                            MediaCaptionCueView(cue: part, isCurrent: id == currentID, showsTranslation: model.showsTranslation)
                                                .id(id)
                                        }
                                    }
                                }
                                .id(cue.id)
                            }
                        }
                    }
                    .padding(.horizontal, 40).padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        CaptionScrollObserver { event in
                            guard event != .ended, isFollowingPlayback else { return }
                            centeredCueID = nil
                            isFollowingPlayback = false
                        }
                        .allowsHitTesting(false)
                    }
                }
                .task(id: isFollowingPlayback ? currentID : nil) {
                    guard isFollowingPlayback, let currentID else { return }
                    if centeredCueID != currentID.cue {
                        // Locate the lazy cue group before centering its individual subtitle.
                        proxy.scrollTo(currentID.cue, anchor: .center)
                        await Task.yield()
                    }
                    guard !Task.isCancelled, isFollowingPlayback else { return }
                    withAnimation(reduceMotion ? nil : AirTranslateDesign.Motion.quick) {
                        proxy.scrollTo(currentID, anchor: .center)
                    }
                    centeredCueID = currentID.cue
                }
            }
            .id(model.cacheSelectionKey)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("mediaMainCaptionDisplay")
            .onChange(of: model.cacheSelectionKey) { _, _ in
                centeredCueID = nil
                isFollowingPlayback = true
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AirTranslateDesign.Palette.captionMediaCanvas)
    }
}

private struct MediaCaptionCueView: View {
    let cue: VideoSubtitleCue
    let isCurrent: Bool
    let showsTranslation: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(VideoSubtitlePreloadStore.timestamp(cue.start)) → \(VideoSubtitlePreloadStore.timestamp(cue.end))")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.gray).monospacedDigit()
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    let lines = showsTranslation ? [cue.source, cue.translation] : [cue.source]
                    NSPasteboard.general.setString(lines.filter { !$0.isEmpty }.joined(separator: "\n"), forType: .string)
                    copied = true
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 15)) }
                    .buttonStyle(.plain).foregroundStyle(.gray).help(AppText.ui("复制字幕", "Copy captions", "字幕をコピー"))
            }
            VideoSubtitleTextView(cue: cue, placeholder: "", showsTranslation: showsTranslation, spacing: 12,
                                  sourceColor: AirTranslateDesign.Palette.captionSource,
                                  translationColor: AirTranslateDesign.Palette.captionTranslation)
        }
        .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(isCurrent ? AirTranslateDesign.Palette.accent : .clear, lineWidth: 1)
        }
        .opacity(isCurrent ? 1 : 0.65)
    }
}

struct VideoSubtitleTextView: View {
    let cue: VideoSubtitleCue?
    let placeholder: String
    var showsTranslation = true
    var spacing: CGFloat = 8
    // Floating subtitles always use a dark surface; the main workspace supplies its adaptive color.
    var sourceColor: Color = FloatingCaptionAppearance.sourceTextColor
    var translationColor: Color = FloatingCaptionAppearance.translationTextColor
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if let cue {
                if !cue.source.isEmpty { Text(cue.source).font(.system(size: 18)).foregroundStyle(sourceColor) }
                if showsTranslation && !cue.translation.isEmpty {
                    Text(cue.translation).font(.system(size: 23, weight: .medium))
                        .foregroundStyle(translationColor)
                }
            } else { Text(placeholder).foregroundStyle(sourceColor.opacity(0.7)) }
        }
        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
final class VideoSubtitleOverlayController {
    private let panel: NSPanel
    init(store: VideoSubtitlePreloadStore) {
        let width = min(store.captionSession?.floatingCaptionWindowWidth ?? FloatingCaptionAppearance.defaultWindowWidth,
            FloatingCaptionWindowController.maximumWindowSize(for: NSScreen.main).width)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 240),
            styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 420, height: 130)
        panel.contentView = NSHostingView(rootView: VideoSubtitleOverlayView(model: store))
        panel.isReleasedWhenClosed = false
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 70))
        }
    }
    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }
}

private struct VideoSubtitleOverlayView: View {
    @Bindable var model: VideoSubtitlePreloadStore
    @State private var measuredCaptionHeight: CGFloat = 48
    private var preferredHeight: CGFloat { FloatingCaptionAppearance.compactWindowHeight(contentHeight: measuredCaptionHeight) }
    var body: some View {
        let cue = model.overlayPlaybackPart?.cue
        let style = displayStyle(for: cue)
        let source = style.mode == .translation ? "" : cue?.source ?? ""
        let translation = model.showsTranslation && style.mode != .original ? cue?.translation ?? "" : ""
        let hasCaptionText = !source.isEmpty || !translation.isEmpty
        UnifiedFloatingCaptionSurface(title: AppText.ui("视频字幕", "Video captions", "動画字幕"),
            style: style, close: { model.toggleOverlay() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if hasCaptionText {
                        UnifiedFloatingCaptionBlock(source: source, translation: translation, style: style)
                    } else {
                        Text(model.isConnected ? (model.isAd ? AppText.ui("广告播放中", "Ad playing", "広告再生中") : AppText.ui("等待当前时间段的字幕…", "Waiting for captions at this position…", "現在の区間の字幕を待機中…")) : AppText.ui("请在闻译中连接浏览器", "Connect your browser in Wenyi.", "聞訳でブラウザに接続してください。"))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredCaptionHeight = $0 }
            }
            .frame(height: preferredHeight - FloatingCaptionAppearance.compactWindowChromeHeight)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(FloatingWindowConfigurator(preferredContentHeight: preferredHeight,
            preferredWindowWidth: model.captionSession?.floatingCaptionWindowWidth ?? FloatingCaptionAppearance.defaultWindowWidth,
            minimumWindowSize: FloatingCaptionWindowController.minimumWindowSize,
            keepsAboveOtherWindows: model.captionSession?.keepsFloatingCaptionAboveOtherWindows ?? true,
            hasCaptionText: hasCaptionText,
            allowsInteractionWithoutCaptionText: true,
            onWidthChanged: { model.captionSession?.floatingCaptionWindowWidth = $0 }))
    }

    private func displayStyle(for cue: VideoSubtitleCue?) -> UnifiedFloatingCaptionStyle {
        var style = UnifiedFloatingCaptionStyle(session: model.captionSession)
        if style.mode == .translation, !model.showsTranslation || cue?.translation.isEmpty == true {
            style.mode = .original
        }
        return style
    }
}
