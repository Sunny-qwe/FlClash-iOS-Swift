import SwiftUI

/// Reference link sheet. Import work still goes through UnifiedImporter;
/// changing presentation must never turn a successful import into a mock row.
struct UnifiedImportView: View {
    let profileStore: ProfileStore
    @StateObject private var importer: UnifiedImporter
    @Environment(\.dismiss) private var dismiss
    @State private var importText = ""
    @State private var profileName = ""
    @State private var ageSecretKey = ""
    @State private var ageRevealed = false
    @State private var isBatch = false
    @State private var submitError: String?
    @FocusState private var linkFocused: Bool
    @FocusState private var nameFocused: Bool
    @FocusState private var ageFocused: Bool
    @State private var selectedDetent: PresentationDetent = .fraction(0.5625)
    @State private var showDiscardConfirmation = false
    private let initialText: String
    private let autoImport: Bool

    init(profileStore: ProfileStore, initialText: String = "", autoImport: Bool = false) {
        self.profileStore = profileStore
        self.autoImport = autoImport
        self.initialText = initialText
        _importer = StateObject(wrappedValue: UnifiedImporter(profileStore: profileStore))
        _importText = State(initialValue: initialText)
    }

    private var duplicateProfile: Profile? {
        guard !isBatch else { return nil }
        let url = importText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UnifiedImporter.singleItemKind(url) == .subscription else { return nil }
        return profileStore.profiles.first {
            $0.kind == .url && $0.urlString?.trimmingCharacters(in: .whitespacesAndNewlines) == url
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(isBatch ? "批量导入" : "从链接导入")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(ConcordTheme.onSurface)
                    .allowsHitTesting(false)
                HStack(spacing: 0) {
                    Button(action: requestClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 20, weight: .regular))
                            .frame(width: 44, height: 44)
                            .background(ConcordTheme.cardBackground, in: Circle())
                    }
                    .accessibilityLabel("关闭")
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        Button {
                            submitError = nil
                            isBatch.toggle()
                            linkFocused = true
                        } label: {
                            Image(systemName: isBatch ? "text.badge.minus" : "text.badge.plus")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(isBatch ? "切换到单条导入" : "切换到批量导入")
                        .accessibilityIdentifier("profiles.import.mode")
                        Button {
                            Task { await performImport() }
                        } label: {
                            Image(systemName: "checkmark")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("提交")
                        .accessibilityIdentifier("profiles.import.submit")
                    }
                    .font(.system(size: 20, weight: .regular))
                    .background(ConcordTheme.cardBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ConcordTheme.onSurface)
            }
            .frame(height: 56)
            .padding(.horizontal, 16)
            .disabled(importer.isImporting)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error = importFailure {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle")
                            Text(error).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(.red)
                        .padding(12)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("profiles.import.error")
                    }
                    if isBatch {
                        TextField("每行一个链接", text: $importText, axis: .vertical)
                            .lineLimit(4...10)
                            .focused($linkFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 16, weight: .regular))
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28))
                            .accessibilityIdentifier("profiles.import.batch")
                    } else {
                        VStack(spacing: 0) {
                            formRow("名称") {
                                TextField("可选", text: $profileName)
                                    .multilineTextAlignment(.trailing)
                                    .focused($nameFocused)
                                    .submitLabel(.next)
                                    .onSubmit { linkFocused = true }
                            }
                            UpstreamDivider().padding(.horizontal, 16)
                            formRow("链接", invalid: submitError != nil && importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                TextField("必填", text: $importText)
                                    .multilineTextAlignment(.trailing)
                                    .keyboardType(.URL)
                                    .focused($linkFocused)
                                    .submitLabel(.next)
                                    .onSubmit { ageFocused = true }
                            }
                            UpstreamDivider().padding(.horizontal, 16)
                            formRow("age 私钥") {
                                HStack(spacing: 8) {
                                    Group {
                                        if ageRevealed {
                                            TextField("可选", text: $ageSecretKey)
                                        } else {
                                            SecureField("可选", text: $ageSecretKey)
                                        }
                                    }
                                    .multilineTextAlignment(.trailing)
                                    .focused($ageFocused)
                                    .submitLabel(.go)
                                    .onSubmit { Task { await performImport() } }
                                    Button { ageRevealed.toggle() } label: {
                                        Image(systemName: ageRevealed ? "eye.slash" : "eye")
                                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(ageRevealed ? "隐藏私钥" : "显示私钥")
                                }
                            }
                        }
                        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28))
                    }
                    if importer.isImporting {
                        ProgressView("正在导入…").frame(maxWidth: .infinity)
                    }

                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ConcordTheme.sheetBackground)
        .presentationDetents([.fraction(0.5625), .fraction(0.9)], selection: $selectedDetent)
        .presentationContentInteraction(.resizes)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(ConcordTheme.sheetBackground)
        .interactiveDismissDisabled(importer.isImporting || isDirty)
        .onChange(of: linkFocused) { _, focused in
            if focused { selectedDetent = .fraction(0.9) }
        }
        .onChange(of: nameFocused) { _, focused in
            if focused { selectedDetent = .fraction(0.9) }
        }
        .onChange(of: ageFocused) { _, focused in
            if focused { selectedDetent = .fraction(0.9) }
        }
        .alert("放弃更改？", isPresented: $showDiscardConfirmation) {
            Button("放弃", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .task {
            if autoImport, !importText.isEmpty { await performImport() }
            // A blank form opens at the reference half-height without forcing
            // the keyboard. Focusing any input expands it to the large detent.
        }
    }

    private var isDirty: Bool {
        importText != initialText || !profileName.isEmpty || !ageSecretKey.isEmpty
    }

    private var importFailure: String? {
        if let submitError { return submitError }
        guard !importer.isImporting, importer.activatedName == nil else { return nil }
        return importer.summaryText
    }

    private func requestClose() {
        guard !importer.isImporting else { return }
        if isDirty { showDiscardConfirmation = true }
        else { dismiss() }
    }

    private func formRow<Content: View>(_ title: String, invalid: Bool = false,
                                       @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 16) {
            Text(title).fixedSize().foregroundStyle(ConcordTheme.onSurface)
            content().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 16, weight: .regular))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .background(invalid ? Color.red.opacity(0.12) : Color.clear)
    }

    @MainActor
    private func performImport() async {
        guard !importer.isImporting else { return }
        submitError = nil
        let text = importText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            linkFocused = false
            submitError = "链接不能为空"
            return
        }
        if !UnifiedImporter.looksLikeYamlDocument(text) {
            let valid = isBatch
                ? UnifiedImporter.nonEmptyLines(text).contains { UnifiedImporter.kind(of: $0) != .unknown }
                : UnifiedImporter.singleItemKind(text) != .unknown
            guard valid else {
                linkFocused = false
                submitError = "链接无效：不是订阅链接、节点链接或 YAML 配置"
                return
            }
        }
        if duplicateProfile != nil {
            submitError = "该订阅链接已存在，请更新已有配置"
            return
        }
        linkFocused = false
        let key = ageSecretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
        await importer.importText(importText, name: name.isEmpty ? nil : name,
                                  ageSecretKey: key.isEmpty ? nil : key, single: !isBatch)
        if importer.activatedName != nil { dismiss() }
    }
}
