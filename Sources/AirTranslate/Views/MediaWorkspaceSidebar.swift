import AppKit
import SwiftUI

enum MediaWorkspaceTab: String, CaseIterable, Identifiable {
    case local
    case streaming

    var id: Self { self }

    var title: String {
        switch self {
        case .local: AppText.ui("本地", "Local", "ローカル")
        case .streaming: AppText.ui("流媒体", "Streaming", "ストリーミング")
        }
    }
}

struct MediaWorkspaceSidebar: View {
    var model: VideoSubtitlePreloadStore
    var session: TranslationSessionStore
    @Binding var tab: MediaWorkspaceTab
    @Binding var selectedApplication: ApplicationAudioTarget?
    var onClose: () -> Void

    private var isConfigurationLocked: Bool {
        model.isConfigurationLocked || session.isLiveCaptureConfigurationLocked
    }

    private var isCloseLocked: Bool {
        session.isLiveCaptureConfigurationLocked || model.isPreparing || model.isReviewingSource
            || model.isClearingCache || model.isConnecting
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: 21))
                        .foregroundStyle(AirTranslateDesign.Palette.accent)
                        .accessibilityHidden(true)
                    Text(AppText.ui("媒体", "Media", "メディア"))
                        .font(.system(size: 22, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 13)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .disabled(isCloseLocked)
                        .accessibilityLabel(AppText.ui("关闭媒体设置", "Close Media Settings", "メディア設定を閉じる"))
                        .accessibilityIdentifier("closeMediaSidebar")
                }

                Picker(AppText.ui("媒体来源", "Media source", "メディアソース"), selection: $tab) {
                    ForEach(MediaWorkspaceTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(isConfigurationLocked)
                .accessibilityIdentifier("mediaWorkspaceTab")
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 16)

            Divider()

            switch tab {
            case .local:
                LocalApplicationAudioPanel(
                    selectedApplication: $selectedApplication,
                    isConfigurationLocked: isConfigurationLocked
                )
            case .streaming:
                VideoSubtitlePreloadView(model: model, session: session)
            }
        }
        .background(AirTranslateDesign.Palette.canvas)
        .accessibilityIdentifier("mediaSettingsSidebar")
    }
}

private struct LocalApplicationAudioPanel: View {
    @Binding var selectedApplication: ApplicationAudioTarget?
    var isConfigurationLocked: Bool
    @State private var runningApplications: [ApplicationAudioTarget] = []

    private var applicationPickerSelection: Binding<String?> {
        Binding(
            get: { selectedApplication?.id },
            set: { id in
                guard !isConfigurationLocked else { return }
                selectedApplication = runningApplications.first { $0.id == id }
            }
        )
    }

    private var unavailableApplication: ApplicationAudioTarget? {
        guard let selectedApplication,
              !runningApplications.contains(where: { $0.id == selectedApplication.id }) else { return nil }
        return selectedApplication
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if PlatformSupport.supportsAudioTap {
                    Text(AppText.ui("监听应用", "Listen to App", "聞き取るアプリ"))
                        .font(.system(size: 13, weight: .semibold))

                    Picker(AppText.ui("监听应用", "Listen to App", "聞き取るアプリ"), selection: applicationPickerSelection) {
                        Text(AppText.chooseApplicationAudioTarget).tag(nil as String?)
                        ForEach(runningApplications) { application in
                            appLabel(application).tag(Optional(application.id))
                        }
                        if let application = unavailableApplication {
                            appLabel(application).tag(Optional(application.id)).disabled(true)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("mediaLocalApplicationPicker")
                    .disabled(isConfigurationLocked || (runningApplications.isEmpty && selectedApplication == nil))

                    if let application = unavailableApplication {
                        note(AppText.ui("「\(application.name)」未运行。", "\(application.name) is not running.", "「\(application.name)」は起動していません。"))
                    } else if runningApplications.isEmpty {
                        note(AppText.ui("打开要监听的应用，它会出现在列表中。", "Open an app to make it available here.", "アプリを開くとリストに表示されます。"))
                    } else if selectedApplication != nil {
                        note(AppText.ui("采集范围仅限所选应用的播放音频。", "Captures playback audio from the selected app only.", "選んだアプリの再生音声のみを収録します。"))
                    }
                } else {
                    note(AppText.applicationAudioRequiresNewerMacOS)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear(perform: refreshApplications)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshApplications()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshApplications()
        }
    }

    private func appLabel(_ application: ApplicationAudioTarget) -> some View {
        Label {
            Text(verbatim: application.name)
        } icon: {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: application.bundleIdentifier) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: "app")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func refreshApplications() {
        runningApplications = ApplicationAudioTarget.runningApplications()
    }
}
