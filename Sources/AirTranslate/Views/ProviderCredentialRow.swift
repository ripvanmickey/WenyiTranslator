import SwiftUI

/// Read a saved credential only after the user explicitly asks to reveal it.
struct ProviderCredentialRow<Configuration: View>: View {
    let name: String
    let symbol: String
    var brand: CredentialProvider? = nil
    let model: String
    let detail: String
    let consoleURL: URL
    let hasKey: Bool
    let needsConfiguration: Bool
    let isCurrent: Bool
    let isLocked: Bool
    var requiresAPIKey = true
    @Binding var isExpanded: Bool
    var readKey: () throws -> String? = { nil }
    var authorizeKey: (@Sendable () throws -> Bool)? = nil
    let saveKey: (String) throws -> Void
    let removeKey: () throws -> Void
    @ViewBuilder let configuration: Configuration

    @State private var draft = ""
    @State private var revealedKey: String?
    @State private var feedback: String?
    @State private var hasError = false
    @State private var showsRemovalConfirmation = false
    @State private var showsDetails = false
    @State private var isAuthorizing = false
    @FocusState private var isKeyFocused: Bool

    private var status: String {
        if !requiresAPIKey { return AppText.ui("无需密钥", "No key required", "キー不要") }
        if needsConfiguration { return CredentialsCopy.setupNeeded }
        return hasKey ? CredentialsCopy.saved : CredentialsCopy.keyNeeded
    }

    private var statusSymbol: String {
        if !requiresAPIKey { return "checkmark.circle" }
        if needsConfiguration { return "exclamationmark.circle" }
        return hasKey ? "checkmark.circle.fill" : "key"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 12) {
                        ProviderBrandIcon(provider: brand, fallback: symbol, size: 22)
                            .frame(width: 34, height: 34)
                            .background(AirTranslateDesign.Palette.accentSoft, in: RoundedRectangle(cornerRadius: 9))
                            .accessibilityHidden(true)
                        Text(name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(requiresAPIKey ? CredentialsCopy.edit(name) : CredentialsCopy.details(name))
                .accessibilityLabel(requiresAPIKey ? CredentialsCopy.edit(name) : name)
                .accessibilityValue("\(isCurrent ? CredentialsCopy.inUse + ", " : "")\(status), \(isExpanded ? CredentialsCopy.expanded : CredentialsCopy.collapsed)")

                if isCurrent {
                    InlineHelpIcon(symbol: "checkmark.seal.fill", help: "\(name) · \(CredentialsCopy.inUse)",
                                   tint: AirTranslateDesign.Palette.accent)
                }
                InlineHelpIcon(symbol: statusSymbol, help: "\(name) · \(status)",
                               tint: !requiresAPIKey || (hasKey && !needsConfiguration) ? AirTranslateDesign.Palette.live : AirTranslateDesign.Palette.textSecondary)

                Button { showsDetails.toggle() } label: {
                    Image(systemName: "info.circle")
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.borderless)
                .help(CredentialsCopy.details(name))
                .accessibilityLabel(CredentialsCopy.details(name))
                .popover(isPresented: $showsDetails, arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(name).font(.headline)
                        Text(model).font(.callout.weight(.medium)).textSelection(.enabled)
                        Text(detail).font(.callout).foregroundStyle(.secondary)
                        if requiresAPIKey {
                            Text(CredentialsCopy.savedDoesNotVerify).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            Spacer()
                            Button(CredentialsCopy.done) { showsDetails = false }
                                .keyboardShortcut(.cancelAction)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(20)
                    .frame(width: 340)
                }

                Link(destination: consoleURL) {
                    Image(systemName: "arrow.up.right.square")
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.borderless)
                .help(serviceLinkTitle)
                .accessibilityLabel(serviceLinkTitle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    if requiresAPIKey {
                        keyEditor
                        if hasKey, let authorizeKey {
                            Button(AppText.ui("授权访问", "Authorize Access", "アクセスを許可")) {
                                authorizeSavedKey(using: authorizeKey)
                            }
                            .disabled(isLocked || isAuthorizing)
                        }
                        if let revealedKey {
                            Text(revealedKey)
                                .font(.callout)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .privacySensitive()
                        }
                    }

                    configuration

                    if let feedback {
                        Label(feedback, systemImage: hasError ? "exclamationmark.circle.fill" : "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(hasError ? AirTranslateDesign.Palette.danger : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 16)
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            if !expanded {
                isKeyFocused = false
                revealedKey = nil
            }
        }
        .onChange(of: isLocked) { _, locked in
            if locked {
                showsRemovalConfirmation = false
                revealedKey = nil
            }
        }
        .onDisappear {
            draft = ""
            revealedKey = nil
            feedback = nil
        }
    }

    private var serviceLinkTitle: String {
        requiresAPIKey
            ? CredentialsCopy.console(name)
            : AppText.ui("打开项目主页", "Open Project Page", "プロジェクトページを開く")
    }

    private var keyEditor: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.horizontal")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            SecureField(hasKey ? CredentialsCopy.replaceKey : CredentialsCopy.pasteKey, text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isKeyFocused)
                .onSubmit(save)
                .accessibilityLabel("\(name) \(CredentialsCopy.keyLabel)")
                .accessibilityHint(CredentialsCopy.keyHint)
                .disabled(isLocked)
                .task {
                    // 펼쳐진 입력이 화면에 연결된 다음 포커스를 이동한다.
                    await Task.yield()
                    if isExpanded && !isLocked { isKeyFocused = true }
                }
            if hasKey {
                Button(action: toggleSavedKey) {
                    Image(systemName: revealedKey == nil ? "eye" : "eye.slash")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .disabled(isLocked)
                .help(savedKeyVisibilityLabel)
                .accessibilityLabel(savedKeyVisibilityLabel)
            }
            Button(action: save) {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .disabled(isLocked || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help(CredentialsCopy.save(name))
            .accessibilityLabel(CredentialsCopy.save(name))

            Button { showsRemovalConfirmation = true } label: {
                Image(systemName: "trash")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .disabled(isLocked || !hasKey)
            .help(CredentialsCopy.remove(name))
            .accessibilityLabel(CredentialsCopy.remove(name))
            .confirmationDialog(
                CredentialsCopy.confirmRemoval(name),
                isPresented: $showsRemovalConfirmation,
                titleVisibility: .visible
            ) {
                Button(CredentialsCopy.remove(name), role: .destructive, action: remove)
                Button(AppText.cancel, role: .cancel) {}
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(AirTranslateDesign.Palette.canvas, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isKeyFocused ? AirTranslateDesign.Palette.accent : AirTranslateDesign.Palette.hairlineStrong)
        }
    }

    private var savedKeyVisibilityLabel: String {
        revealedKey == nil
            ? AppText.ui("查看已保存的密钥", "Show Saved Key", "保存済みキーを表示")
            : AppText.ui("隐藏密钥", "Hide Key", "キーを隠す")
    }

    private func toggleSavedKey() {
        guard !isLocked, !isAuthorizing else { return }
        if revealedKey != nil {
            revealedKey = nil
            return
        }
        do {
            revealedKey = try readKey()
            hasError = revealedKey == nil
            feedback = revealedKey == nil ? CredentialsCopy.keyNeeded : nil
        } catch {
            hasError = true
            feedback = error.localizedDescription
        }
    }

    private func authorizeSavedKey(using authorize: @escaping @Sendable () throws -> Bool) {
        isAuthorizing = true
        Task { @MainActor in
            defer { isAuthorizing = false }
            do {
                let authorized = try await Task.detached(priority: .userInitiated, operation: authorize).value
                hasError = !authorized
                feedback = authorized
                    ? AppText.ui("已授权访问 OpenAI 密钥", "OpenAI key access authorized", "OpenAI キーへのアクセスを許可しました")
                    : CredentialsCopy.keyNeeded
            } catch {
                hasError = true
                feedback = error.localizedDescription
            }
        }
    }

    private func save() {
        guard !isLocked else { return }
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try saveKey(key)
            revealedKey = nil
            draft = ""
            hasError = false
            feedback = CredentialsCopy.saved + " · " + CredentialsCopy.savedDoesNotVerify
        } catch {
            hasError = true
            feedback = error.localizedDescription
        }
    }

    private func remove() {
        guard !isLocked, hasKey else { return }
        do {
            try removeKey()
            revealedKey = nil
            draft = ""
            hasError = false
            feedback = CredentialsCopy.removed
        } catch {
            hasError = true
            feedback = error.localizedDescription
        }
    }
}
