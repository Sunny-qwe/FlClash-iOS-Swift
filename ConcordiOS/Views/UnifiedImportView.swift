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
    private let autoImport: Bool

    init(profileStore: ProfileStore, initialText: String = "", autoImport: Bool = false) {
        self.profileStore = profileStore
        self.autoImport = autoImport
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
            HStack(spacing: 0) {
                UpstreamBarButton(systemName: "xmark", label: "关闭") { dismiss() }
                Spacer(minLength: 0)
                Text(isBatch ? "批量导入" : "从链接导入")
                    .font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    UpstreamBarButton(systemName: "line.3.horizontal.decrease", label: isBatch ? "切换到单条导入" : "切换到批量导入") {
                        submitError = nil
                        isBatch.toggle()
                        linkFocused = true
                    }
                    UpstreamBarButton(systemName: "checkmark", label: "提交") {
                        Task { await performImport() }
                    }
                }
                .background(ConcordTheme.tonalFill, in: Capsule())
            }
            .frame(height: 52)
            .padding(.horizontal, 8)
            .disabled(importer.isImporting)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error = submitError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle")
                            Text(error).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding(12)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("profiles.import.error")
                    }
                    if isBatch {
                        TextField("每行一个链接", text: $importText, axis: .vertical)
                            .lineLimit(3...6)
                            .focused($linkFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.body)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityIdentifier("profiles.import.batch")
                    } else {
                        VStack(spacing: 0) {
                            formRow("名称") {
                                TextField("可选", text: $profileName)
                                    .multilineTextAlignment(.trailing)
                            }
                            UpstreamDivider(leading: 16)
                            formRow("链接", invalid: submitError != nil && importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                TextField("必填", text: $importText)
                                    .multilineTextAlignment(.trailing)
                                    .keyboardType(.URL)
                                    .focused($linkFocused)
                                    .submitLabel(.next)
                            }
                            UpstreamDivider(leading: 16)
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
                                    Button { ageRevealed.toggle() } label: {
                                        Image(systemName: ageRevealed ? "eye.slash" : "eye")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(ageRevealed ? "隐藏私钥" : "显示私钥")
                                }
                            }
                        }
                        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
                    }
                    if let duplicate = duplicateProfile {
                        Text("该订阅链接已存在（「\(duplicate.name)」）：请更新该订阅，或修改链接后导入。")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    if importer.isImporting {
                        ProgressView("正在导入…").frame(maxWidth: .infinity)
                    }
                    if let summary = importer.summaryText, importer.activatedName == nil {
                        Text(summary).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ConcordTheme.sheetBackground)
        .presentationDetents([.height(submitError == nil ? 248 : 324), .fraction(0.9)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(ConcordTheme.sheetBackground)
        .interactiveDismissDisabled(importer.isImporting)
        .task {
            if autoImport, !importText.isEmpty { await performImport() }
            else { linkFocused = true }
        }
    }

    private func formRow<Content: View>(_ title: String, invalid: Bool = false,
                                       @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 16) {
            Text(title).fixedSize().foregroundStyle(Color(.label))
            content().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.body)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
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
