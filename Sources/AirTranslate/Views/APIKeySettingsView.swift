import SwiftUI

struct APIKeySettingsView: View {
    @Bindable var session: TranslationSessionStore
    var onlyProvider: CredentialProvider? = nil
    var onExpandProvider: (CredentialProvider) -> Void = { _ in }
    @State private var expandedProvider: CredentialProvider?
    @State private var showsStorageInfo = false

    private var visibleProviders: [CredentialProvider] { onlyProvider.map { [$0] } ?? CredentialProvider.selectableCases }
    private var keyedProviders: [CredentialProvider] { visibleProviders.filter { $0 != .indexOnline } }
    private var isLocked: Bool { session.isRunning || session.isStarting }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(CredentialsCopy.providers)
                    .font(AirTranslateDesign.Typography.sectionLabel)
                Spacer()
                if isLocked {
                    InlineHelpIcon(symbol: "lock.fill", help: CredentialsCopy.locked)
                }
                InlineHelpIcon(
                    symbol: "checkmark.shield",
                    help: CredentialsCopy.summary(saved: keyedProviders.filter(hasKey).count, total: keyedProviders.count)
                )
                storageInfoButton
            }
            .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(visibleProviders) { provider in
                    ProviderCredentialRow(
                        name: provider.title,
                        symbol: provider.symbol,
                        brand: provider,
                        model: model(for: provider),
                        detail: detail(for: provider),
                        consoleURL: provider.consoleURL,
                        hasKey: hasKey(provider),
                        needsConfiguration: (provider == .qwen && !session.hasQwenConfiguration) || (provider == .cloudflare && !session.hasCloudflareConfiguration),
                        isCurrent: activeProvider == provider,
                        isLocked: isLocked,
                        requiresAPIKey: provider != .indexOnline,
                        isExpanded: Binding(
                            get: { expandedProvider == provider },
                            set: { expandedProvider = $0 ? provider : nil }
                        ),
                        readKey: { try read(provider) },
                        authorizeKey: provider == .openAI ? { try OpenAIAPIKeyStore.authorizeAPIKey()?.isEmpty == false } : nil,
                        saveKey: { try save($0, for: provider) },
                        removeKey: { try remove(provider) }
                    ) {
                        if provider == .indexOnline { indexAPIConfiguration }
                        if provider == .qwen { qwenConfiguration }
                        if provider == .cloudflare { CloudflareSettingsView(session: session) }
                    }
                    .id(provider.rawValue)
                    if provider != visibleProviders.last {
                        Rectangle()
                            .fill(AirTranslateDesign.Palette.hairline)
                            .frame(height: 1)
                            .padding(.horizontal, 16)
                            .accessibilityHidden(true)
                    }
                }
            }
            .airTranslateSurface()
        }
        .onAppear {
            if let onlyProvider {
                expandedProvider = onlyProvider
            } else {
                expandedProvider = session.requestedAPIKeyProvider ?? activeProvider ?? .openAI
                session.requestedAPIKeyProvider = nil
            }
            if let expandedProvider { onExpandProvider(expandedProvider) }
        }
        .onChange(of: session.requestedAPIKeyProvider) { _, provider in
            guard onlyProvider == nil, let provider else { return }
            expandedProvider = provider
            session.requestedAPIKeyProvider = nil
            onExpandProvider(provider)
        }
        .onChange(of: expandedProvider) { _, provider in
            if let provider { onExpandProvider(provider) }
        }
        .onChange(of: activeProvider) { _, provider in
            if onlyProvider == nil, let provider { expandedProvider = provider }
        }
    }

    private var indexAPIConfiguration: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(LocalTranslationConfiguration.indexBaseURL)
                .font(.callout)
                .textSelection(.enabled)
                .accessibilityLabel("API URL")
                .accessibilityValue(LocalTranslationConfiguration.indexBaseURL)

            Text(LocalTranslationConfiguration.indexModelID)
                .font(.callout)
                .textSelection(.enabled)

            Text(indexPublicAPIDetail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("indexPublicAPIConfiguration")
    }

    private var indexPublicAPIDetail: String {
        AppText.ui(
            "已自动使用哔哩哔哩的公开 API，无需填写密钥。",
            "Wenyi uses Bilibili’s public API automatically. No API key is required.",
            "Bilibili の公開 API を自動で使用します。API キーは不要です。"
        )
    }

    private var storageInfoButton: some View {
        Button { showsStorageInfo.toggle() } label: {
            Image(systemName: "lock.shield").frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .help("\(CredentialsCopy.keychain)\n\(CredentialsCopy.savedDoesNotVerify)")
        .accessibilityLabel(CredentialsCopy.storageInfo)
        .popover(isPresented: $showsStorageInfo) {
            VStack(alignment: .leading, spacing: 12) {
                Text(CredentialsCopy.keychain).font(.headline)
                Text(CredentialsCopy.savedDoesNotVerify).font(.callout)
                Text(CredentialsCopy.keyHint).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button(CredentialsCopy.done) { showsStorageInfo = false }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 330)
        }
    }

    private var qwenConfiguration: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(QwenCopy.workspaceLabel).font(.caption.weight(.medium))
            TextField("Workspace ID", text: Binding(
                get: { session.qwenWorkspaceID },
                set: { if !isLocked { session.qwenWorkspaceID = $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
            ))
            .textFieldStyle(.roundedBorder)
            .disabled(isLocked)
            .accessibilityLabel(QwenCopy.workspaceLabel)
            .accessibilityIdentifier("qwenWorkspaceID")
            .help(QwenCopy.workspaceHint)
            Text(QwenCopy.workspaceHint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var activeProvider: CredentialProvider? {
        if session.isUsingLocalTranslation && session.localTranslation.usesCloudflare { return .cloudflare }
        if session.localTranslation.usesOnlineIndex { return .indexOnline }
        if session.isUsingJevSelection { return .jev }
        if session.isUsingQwenTranslation { return .qwen }
        if session.isUsingGrokSTT { return .grok }
        if session.isUsingNariSTT { return .nari }
        if session.isUsingAzureMAI { return .azure }
        if session.isUsingMetaScribe { return .meta }
        if session.isUsingGemini { return .gemini }
        if session.openAITranslationModel.isEnabled || session.openAITranscriptionModel.isEnabled { return .openAI }
        return nil
    }

    private func hasKey(_ provider: CredentialProvider) -> Bool {
        switch provider {
        case .indexOnline: false
        case .openAI: session.hasOpenAIAPIKey
        case .gemini: session.hasGeminiAPIKey
        case .meta: session.hasMetaAPIKey
        case .cloudflare: session.hasCloudflareAPIKey
        case .azure: session.hasAzureSpeechAPIKey
        case .jev: session.hasJevAPIKey
        case .openRouter: session.hasOpenRouterAPIKey
        case .nari: session.hasNariAPIKey
        case .qwen: session.hasQwenAPIKey
        case .grok: session.hasGrokAPIKey
        }
    }

    private func model(for provider: CredentialProvider) -> String {
        switch provider {
        case .indexOnline: LocalTranslationConfiguration.indexModelID
        case .openAI:
            ProcessingEngine.openAI.information(in: session).modelID
        case .gemini: (session.geminiTranslationModel.isEnabled ? session.geminiTranslationModel : session.preferredGeminiModel).title
        case .cloudflare: session.localTranslation.cloudflareConfiguration.modelID
        case .meta: MetaTranscriptionModel.museVoiceTranscribe.title
        case .azure: session.azureTranscriptionModel.title
        case .jev: "jev-latest"
        case .openRouter: "MAI-Voice-2.1 · Flash"
        case .nari: "Qwen3-ASR"
        case .qwen: selectedQwenModel.rawValue
        case .grok: GrokTranscriptionModel.voiceTranscribe2.title
        }
    }

    private func detail(for provider: CredentialProvider) -> String {
        switch provider {
        case .indexOnline: indexPublicAPIDetail
        case .openAI: session.openAITranslationModel.usesTextTranslation
            ? AppText.ui("语音在本机识别，仅上传字幕文字进行翻译。", "On-device recognition. Only caption text is uploaded for translation.", "音声は端末内で認識し、翻訳する字幕テキストのみを送信します。")
            : AppText.openAIAudioDescription
        case .gemini: AppText.geminiAPIKeyDescription
        case .meta: AppText.metaScribeDetail + "\n" + CloudflareCopy.notTested
        case .cloudflare: CloudflareCopy.detail + "\n" + CloudflareCopy.quota
        case .azure: AzureMAICopy.detail(for: session.azureTranscriptionModel)
        case .jev: JevCopy.detail
        case .openRouter: MAIVoiceCopy.detail
        case .nari: NariCopy.detail + "\n\n" + NariCopy.modelDetail
        case .qwen: QwenCopy.detail(for: selectedQwenModel) + "\n\n" + QwenCopy.price(for: selectedQwenModel)
        case .grok: GrokCopy.detail
        }
    }

    private var selectedQwenModel: QwenTranslationModel {
        session.qwenTranslationModel.isEnabled ? session.qwenTranslationModel : .liveTranslateFlashRealtime
    }

    private func read(_ provider: CredentialProvider) throws -> String? {
        switch provider {
        case .indexOnline: nil
        case .openAI: try OpenAIAPIKeyStore.authorizeAPIKey()
        case .gemini: try GeminiAPIKeyStore.readAPIKey()
        case .cloudflare: try CloudflareAPIKeyStore.readAPIKey(retryAfterFailure: true)
        case .meta: try MetaAPIKeyStore.readAPIKey()
        case .azure: try AzureSpeechAPIKeyStore.readAPIKey()
        case .jev: try JevAPIKeyStore.readAPIKey()
        case .openRouter: try OpenRouterAPIKeyStore.readAPIKey()
        case .nari: try NariAPIKeyStore.readAPIKey()
        case .qwen: try QwenAPIKeyStore.readAPIKey()
        case .grok: try GrokAPIKeyStore.readAPIKey()
        }
    }

    private func save(_ key: String, for provider: CredentialProvider) throws {
        guard !isLocked else { return }
        switch provider {
        case .indexOnline: break
        case .openAI: try session.saveOpenAIAPIKey(key)
        case .gemini: try session.saveGeminiAPIKey(key)
        case .cloudflare: try session.saveCloudflareAPIKey(key)
        case .meta: try session.saveMetaAPIKey(key)
        case .azure: try session.saveAzureSpeechAPIKey(key)
        case .jev: try session.saveJevAPIKey(key)
        case .openRouter: try session.saveOpenRouterAPIKey(key)
        case .nari: try session.saveNariAPIKey(key)
        case .qwen: try session.saveQwenAPIKey(key)
        case .grok: try session.saveGrokAPIKey(key)
        }
    }

    private func remove(_ provider: CredentialProvider) throws {
        guard !isLocked else { return }
        switch provider {
        case .indexOnline: break
        case .openAI: try session.removeOpenAIAPIKey()
        case .gemini: try session.removeGeminiAPIKey()
        case .cloudflare: try session.removeCloudflareAPIKey()
        case .meta: try session.removeMetaAPIKey()
        case .azure: try session.removeAzureSpeechAPIKey()
        case .jev: try session.removeJevAPIKey()
        case .openRouter: try session.removeOpenRouterAPIKey()
        case .nari: try session.removeNariAPIKey()
        case .qwen: try session.removeQwenAPIKey()
        case .grok: try session.removeGrokAPIKey()
        }
    }
}

enum CredentialProvider: String, CaseIterable, Identifiable {
    case openAI, gemini, cloudflare, meta, azure, nari, grok, qwen, openRouter, jev, indexOnline
    // Retain legacy identifiers for compatibility, without configuration entries.
    static let selectableCases: [Self] = [.openAI, .gemini, .cloudflare, .meta, .grok, .qwen, .indexOnline]
    var isAvailable: Bool { Self.selectableCases.contains(self) }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .indexOnline: AppText.ui("Index 在线翻译", "Index Online Translation", "Index オンライン翻訳")
        case .openAI: "OpenAI"
        case .gemini: "Gemini"
        case .cloudflare: CloudflareCopy.title
        case .meta: "Meta"
        case .azure: "Azure / Microsoft Foundry"
        case .jev: "TypeSafe · Jev"
        case .openRouter: "OpenRouter"
        case .nari: "Nari"
        case .qwen: QwenCopy.provider
        case .grok: GrokCopy.provider
        }
    }
    var symbol: String {
        switch self {
        case .indexOnline: "character.bubble"
        case .openAI: "waveform"
        case .gemini: "sparkles"
        case .cloudflare: "cloud"
        case .meta: "person.2.wave.2"
        case .azure: "cloud"
        case .jev: "text.badge.checkmark"
        case .openRouter: "speaker.wave.2"
        case .nari: "waveform.badge.mic"
        case .qwen: "globe"
        case .grok: "waveform"
        }
    }
    var consoleURL: URL {
        let address: String = switch self {
        case .indexOnline: "https://github.com/bilibili/Index-Translate"
        case .openAI: "https://platform.openai.com/api-keys"
        case .gemini: "https://aistudio.google.com/apikey"
        case .cloudflare: "https://dash.cloudflare.com/?to=/:account/ai/workers-ai"
        case .meta: "https://dev.meta.ai"
        case .azure: "https://ai.azure.com"
        case .jev: "https://typesafe.ai"
        case .openRouter: "https://openrouter.ai/settings/keys"
        case .nari: "https://app.narilabs.com/keys"
        case .qwen: "https://modelstudio.console.alibabacloud.com"
        case .grok: "https://console.x.ai"
        }
        return URL(string: address)!
    }
}
