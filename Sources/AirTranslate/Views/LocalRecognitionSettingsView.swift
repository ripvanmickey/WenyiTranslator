import SwiftUI

struct LocalRecognitionSettingsView: View {
    @Bindable var session: TranslationSessionStore
    let isOnlineIndex: Bool
    var managementOnly = false
    var mediaEngine: LocalRecognitionEngine?
    var onConfirmMediaEngine: (LocalRecognitionEngine) -> Void = { _ in }
    let onManageModel: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manager = ASRModelManager.shared
    @State private var selectedEngine: LocalRecognitionEngine?
    @State private var confirmsDeletion = false
    private var currentEngine: LocalRecognitionEngine {
        LocalRecognitionEngine(rawValue: session.localRecognitionEngine) ?? .nemotron
    }
    private var draftEngine: LocalRecognitionEngine { selectedEngine ?? mediaEngine ?? currentEngine }
    private var managedID: String {
        let engine = managementOnly ? draftEngine : currentEngine
        return engine.managedModelID ?? engine.rawValue
    }
    private var selectedManagedModel: ASRManagedModel { ASRManagedModel.all.first { $0.id == managedID } ?? ASRManagedModel.all[0] }
    private var locked: Bool { session.isRunning || session.isStarting || manager.isBusy }
    private var needsRuntimeForSelectedModel: Bool {
        managedID == ASRManagedModel.transcribeID && manager.needsTranscribeRuntime
    }
    private var hasSelectedModelFiles: Bool { manager.installed[managedID] != nil || needsRuntimeForSelectedModel }

    private var usesManagedModel: Bool {
        managedID != LocalRecognitionEngine.apple.rawValue
    }

    private var modelManagementTitle: String {
        AppText.ui("管理识别模型", "Manage Speech Model", "音声認識モデルの管理")
    }

    var body: some View {
        Group {
            if managementOnly { modelManagementSheet }
            else { settingsContent }
        }
        .task { manager.refresh() }
    }

    @ViewBuilder
    private var settingsContent: some View {
        let detail = isOnlineIndex
            ? AppText.ui("选择在本机识别语音的引擎。停止聆听后可切换。", "Choose the on-device speech recognition engine. Stop listening before switching.", "端末内で音声認識を行うエンジンを選びます。切り替えるには、先に聞き取りを停止してください。")
            : AppText.ui("选择本机语音识别引擎，再使用下方配置的引擎翻译；也可选择仅转写。停止后可切换识别引擎。", "Choose an on-device engine for transcription. Stop listening before switching engines.", "端末内で文字起こしを行うエンジンを選びます。エンジンを切り替えるには、先に聞き取りを停止してください。")
        VStack(alignment: .leading, spacing: 10) {
            SettingsControlRow(title: AppText.ui("语音识别引擎", "Speech Recognition Engine", "音声認識エンジン"), detail: detail, systemImage: "waveform", controlBelowLabel: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        recognitionEnginePicker
                            .fixedSize(horizontal: true, vertical: false)
                        Button {
                            onManageModel()
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .help(modelManagementTitle)
                        .accessibilityLabel(modelManagementTitle)
                        .accessibilityIdentifier("manageSpeechRecognitionModel")
                    }
                    if usesManagedModel && (!isOnlineIndex || currentEngine == .nemotronTranscribe) {
                        Text(selectedManagedModel.detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if currentEngine == .nemotronTranscribe && ProcessingEngine.current(for: session) == .apple {
                            Text(AppText.ui(
                                "可搭配在线翻译、Apple 翻译，或仅转写。",
                                "Use with online translation, Apple Translation, or transcription only.",
                                "オンライン翻訳、Apple 翻訳、または文字起こしのみで利用できます。"
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        managedModelStatus
                        if manager.isBusy {
                            if let value = manager.progress { ProgressView(value: value) }
                            else { ProgressView().controlSize(.small) }
                            Button(AppText.ui("取消操作", "Cancel Operation", "処理をキャンセル")) { manager.cancel() }
                        }
                        if manager.messageModelID == managedID && !manager.message.isEmpty { Text(manager.message).font(.caption).textSelection(.enabled) }
                    }
                    minimumConfigurationHint
                }
            }
        }
    }

    private var managedModelStatus: some View {
        Group {
            if let bytes = manager.installed[managedID] {
                Label(AppText.ui("已下载 · ", "Downloaded · ", "ダウンロード済み · ") + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if needsRuntimeForSelectedModel {
                Text(AppText.ui("需运行组件", "Runtime required", "実行環境が必要"))
                    .foregroundStyle(.secondary)
            } else {
                Text(AppText.ui("尚未下载 · ", "Not downloaded · ", "未ダウンロード · ") + selectedManagedModel.downloadSize)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var recognitionEnginePicker: some View {
        Picker(AppText.ui("语音识别引擎", "Speech Recognition Engine", "音声認識エンジン"), selection: Binding(
            get: { currentEngine }, set: { session.localRecognitionEngine = $0.rawValue }
        )) {
            recognitionEngineOptions
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .disabled(locked)
    }

    @ViewBuilder
    private var recognitionEngineOptions: some View {
        streamingModelLabel.tag(LocalRecognitionEngine.nemotron)
        Label {
            Text(ASRManagedModel.transcribeTitle)
        } icon: {
            ProviderBrandIcon(provider: nil, size: 16, assetName: "nvidia")
        }
        .tag(LocalRecognitionEngine.nemotronTranscribe)
        Label {
            let recommendation = Text(AppText.ui("英语推荐", "Recommended for English", "英語に推奨"))
                .foregroundStyle(.secondary)
            Text("Qwen3-ASR · 0.6B   \(recommendation)")
        } icon: {
            ProviderBrandIcon(provider: .qwen, size: 16, assetName: "qwen")
        }
        .tag(LocalRecognitionEngine.qwen)
        if mediaEngine == nil && PlatformSupport.supportsAppleSpeech {
            Label { Text("Apple Speech") } icon: { ProviderBrandIcon(provider: nil, size: 16, assetName: "apple") }
                .tag(LocalRecognitionEngine.apple)
        }
    }

    private var streamingModelLabel: some View {
        Label {
            let recommendation = Text(AppText.ui("多语言推荐", "Recommended for multiple languages", "多言語に推奨"))
                .foregroundStyle(.secondary)
            Text("Nemotron 3.5 · 0.6B   \(recommendation)")
        } icon: {
            ProviderBrandIcon(provider: nil, size: 16, assetName: "nvidia")
        }
    }

    private var managementModelPicker: some View {
        Picker(modelManagementTitle, selection: Binding(
            get: { draftEngine }, set: { selectedEngine = $0 }
        )) {
            recognitionEngineOptions
        }
    }

    private var modelManagementSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(modelManagementTitle)
                        .font(.title2.weight(.semibold))
                    Spacer(minLength: 8)
                    if usesManagedModel {
                        Button(action: importExistingModel) {
                            Image(systemName: "square.and.arrow.down")
                        }
                        .disabled(locked)
                        .help(importModelTitle)
                        .accessibilityLabel(importModelTitle)
                        .accessibilityIdentifier("importManagedSpeechModel")
                    }
                }
                HStack(spacing: 8) {
                    managementModelPicker
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .disabled(locked)
                        .accessibilityIdentifier("managedRecognitionModelPicker")
                    if usesManagedModel && hasSelectedModelFiles {
                        deleteModelButton
                    }
                    Spacer(minLength: 8)
                    if usesManagedModel {
                        managedModelStatus
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            if usesManagedModel {
                Text(AppText.ui("首次下载需要联网及磁盘空间。识别在本机进行，音频留在这台 Mac。", "The initial download needs internet access and disk space. Recognition runs on this Mac, where the audio stays.", "初回のダウンロードにはインターネット接続と空き容量が必要です。音声はこの Mac 内で認識・処理されます。"))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if needsRuntimeForSelectedModel {
                    Text(AppText.ui("模型文件已下载，补齐运行组件后即可使用。", "The model files are present. Download the runtime to start using them.", "モデルファイルは取得済みです。実行環境をダウンロードすると使えるようになります。"))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if managedID == ASRManagedModel.transcribeID {
                    Text(selectedManagedModel.detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                minimumConfigurationHint
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { managedModelActions }
                    VStack(alignment: .leading, spacing: 8) { managedModelActions }
                }
            } else {
                minimumConfigurationHint
            }

            if manager.isBusy {
                if let value = manager.progress { ProgressView(value: value) }
                else { ProgressView().controlSize(.small) }
                Button(AppText.ui("取消操作", "Cancel Operation", "処理をキャンセル")) { manager.cancel() }
            }
            if usesManagedModel && manager.messageModelID == managedID && !manager.message.isEmpty {
                Text(manager.message).font(.caption).textSelection(.enabled)
            }

            HStack(spacing: 8) {
                Button(AppText.cancel, role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(AppText.localized(english: "OK", korean: "확인", japanese: "確定", chineseSimplified: "确定"), action: confirmManagedModel)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(locked)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(24)
        .frame(width: 520)
        .alert(AppText.ui("删除所选识别模型？之后需要重新下载才能使用。", "Delete the selected recognition model? You will need to download it again to use it.", "選択した認識モデルを削除しますか？再び使うにはダウンロードが必要です。"), isPresented: $confirmsDeletion) {
            Button(AppText.ui("取消", "Cancel", "キャンセル"), role: .cancel) {}
            Button(AppText.ui("删除模型", "Delete Model", "モデルを削除"), role: .destructive) {
                let id = managedID
                Task { await manager.delete(id) }
            }
        }
    }

    @ViewBuilder
    private var minimumConfigurationHint: some View {
        let configuration = usesManagedModel ? selectedManagedModel.minimumConfiguration : AppText.ui(
            "最低配置 · Apple 芯片 · macOS 26+ · 语言包空间由系统管理",
            "Minimum configuration · Apple silicon · macOS 26+ · Language assets managed by macOS",
            "最小構成 · Appleシリコン · macOS 26以降 · 言語データの容量は macOS が管理"
        )
        if let configuration {
            Text(configuration)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func confirmManagedModel() {
        if let selectedEngine {
            if mediaEngine != nil { onConfirmMediaEngine(selectedEngine) }
            else { session.localRecognitionEngine = selectedEngine.rawValue }
        }
        dismiss()
    }

    @ViewBuilder
    private var managedModelActions: some View {
        Button(managedModelActionTitle) {
            let id = managedID
            Task { await manager.download(id) }
        }
        .disabled(locked)
        .accessibilityIdentifier("downloadManagedSpeechModel")

        if hasSelectedModelFiles {
            Button(AppText.ui("打开模型文件夹", "Open Model Folder", "モデルフォルダを開く")) {
                NSWorkspace.shared.open(ManagedASRRuntime.data)
            }
            .accessibilityIdentifier("openManagedSpeechModelFolder")
        }
    }

    private var managedModelActionTitle: String {
        if needsRuntimeForSelectedModel {
            return AppText.ui("下载运行组件", "Download Runtime", "実行環境をダウンロード")
        }
        if manager.installed[managedID] != nil {
            return AppText.ui("文件校验", "Verify Files", "ファイルを検証")
        }
        return AppText.ui("下载模型", "Download Model", "モデルをダウンロード")
    }

    private var deleteModelButton: some View {
        let title = AppText.ui("删除模型", "Delete Model", "モデルを削除")
        return Button(role: .destructive) {
            confirmsDeletion = true
        } label: {
            Image(systemName: "trash")
                .foregroundStyle(AirTranslateDesign.Palette.danger)
        }
        .tint(AirTranslateDesign.Palette.danger)
        .disabled(locked)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier("deleteManagedSpeechModel")
    }

    private var importModelTitle: String {
        AppText.ui("导入已有模型…", "Import Existing Model…", "既存モデルを読み込む…")
    }

    private func importExistingModel() {
        let id = managedID
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = AppText.ui("导入", "Import", "読み込む")
        if id == ASRManagedModel.transcribeID {
            panel.message = AppText.ui(
                "选择包含 Nemotron 3.5 Transcribe 权重和配置的文件夹。闻译会校验文件，必要时下载运行组件。",
                "Select the folder containing the Nemotron 3.5 Transcribe weights and configuration. Wenyi verifies the files and downloads the runtime if needed.",
                "Nemotron 3.5 Transcribe の重みと設定を含むフォルダを選択してください。ファイルの検証後、必要に応じて実行環境をダウンロードします。"
            )
        } else {
            panel.message = AppText.ui("选择旧版 NemotronTrial 文件夹。只导入模型文件，不运行旧目录中的程序。", "Choose the previous NemotronTrial folder to import its model files.", "モデルファイルを読み込むには、以前の NemotronTrial フォルダを選択してください。")
            let previousFolder = session.nemotronRuntimeFolder
            if !previousFolder.isEmpty && FileManager.default.fileExists(atPath: previousFolder + "/.runtime/models") {
                panel.directoryURL = URL(fileURLWithPath: previousFolder, isDirectory: true)
            }
        }
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task { await manager.importOld(id, folder: folder.path) }
    }

}
