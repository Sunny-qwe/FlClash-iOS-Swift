import SwiftUI
import Foundation

// MARK: - Library editor search (production logic; tested without UIKit)
// BEGIN LIBRARY_EDITOR_SEARCH
/// UTF-16 ranges match UITextView, including emoji and non-ASCII rules.
/// Replacement text is literal, even in regular-expression search mode.
enum LibraryEditorSearch {
    static func ranges(in text: String, query: String, matchCase: Bool, regex: Bool) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let pattern = regex ? query : NSRegularExpression.escapedPattern(for: query)
        guard let expression = try? NSRegularExpression(pattern: pattern, options: matchCase ? [] : .caseInsensitive) else { return [] }
        return expression.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    static func replacingAll(in text: String, query: String, replacement: String, matchCase: Bool, regex: Bool) -> String {
        let matches = ranges(in: text, query: query, matchCase: matchCase, regex: regex)
        let result = NSMutableString(string: text)
        // Reverse order keeps every original UTF-16 offset valid. Inserted
        // text is never searched again, including zero-length regex matches.
        for range in matches.reversed() { result.replaceCharacters(in: range, with: replacement) }
        return result as String
    }
}
// END LIBRARY_EDITOR_SEARCH

/// Full-height native text editor shared by custom proxies and rule sets.
/// The save closure is the owning store's real persistence/application path;
/// an error keeps the page and its draft intact rather than reporting success.
struct LibraryTextEditorPage: View {
    let initialName: String
    let initialText: String
    var namePlaceholder: String = "未命名"
    var requiresName: Bool = true
    var nameEditable: Bool = true
    let onSave: (String, String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var text: String
    @State private var selection = NSRange(location: 0, length: 0)
    @StateObject private var controller = YamlEditorController()
    @State private var showFind = false
    @FocusState private var findFocused: Bool
    @State private var query = ""
    @State private var matchCase = false
    @State private var regex = false
    @State private var matchIndex = 0
    @State private var replaceMode = false
    @State private var replacement = ""
    @State private var findPressed = false
    @State private var saving = false
    @State private var error: String?
    @State private var showSaveError = false
    @State private var showNamePrompt = false
    @State private var nameDraft = ""
    @State private var showDiscard = false
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var wraps = true

    init(initialName: String, initialText: String, namePlaceholder: String = "未命名", requiresName: Bool = true, nameEditable: Bool = true, onSave: @escaping (String, String) async -> String?) {
        self.initialName = initialName
        self.initialText = initialText
        self.namePlaceholder = namePlaceholder
        self.requiresName = requiresName
        self.nameEditable = nameEditable
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _text = State(initialValue: initialText)
    }

    private var dirty: Bool { name != initialName || text != initialText }
    private var fontSize: EditorFontSize { EditorFontSize(rawValue: fontSizeRaw) ?? .standard }
    private var matches: [NSRange] { LibraryEditorSearch.ranges(in: text, query: query, matchCase: matchCase, regex: regex) }
    private var canSave: Bool { dirty && !saving }

    var body: some View {
        VStack(spacing: 0) {
            if showFind { findPanel }
            YamlEditorView(text: $text, selectedRange: $selection, controller: controller, fontSize: fontSize.value, lineWrap: wraps, compactLayout: true, isEditable: !saving)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .layoutPriority(1)
        }
        .background(ConcordTheme.sheetBackground.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(ConcordTheme.pageBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { editorToolbar }
        .interactiveDismissDisabled(dirty || saving)
        .confirmationDialog("提示", isPresented: $showDiscard) {
            Button("保存") { requestSave() }
            Button("不保存", role: .destructive) { dismiss() }
            Button("取消", role: .cancel) {}
        } message: { Text("是否保存更改？") }
        .alert("保存", isPresented: $showNamePrompt) {
            TextField("请输入名称", text: $nameDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("保存") {
                let cleaned = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else {
                    error = "名称不能为空"
                    showSaveError = true
                    return
                }
                name = cleaned
                performSave(name: cleaned)
            }
        }
        .alert("保存失败", isPresented: $showSaveError) {
            Button("确定", role: .cancel) {}
        } message: { Text(error ?? "无法保存，请重试。") }
        .onChange(of: query) { _, _ in resetFind() }
        .onChange(of: matchCase) { _, _ in resetFind() }
        .onChange(of: regex) { _, _ in resetFind() }
        .onChange(of: text) { _, _ in
            if matchIndex >= matches.count { matchIndex = 0 }
        }
    }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack(spacing: 8) {
                UpstreamBarButton(systemName: "arrow.left", label: "返回", whiteCircle: true) {
                    guard !saving else { return }
                    if dirty { showDiscard = true } else { dismiss() }
                }
                if nameEditable {
                    TextField("", text: $name, prompt: Text(namePlaceholder).foregroundStyle(Color(.label)))
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(width: 104, alignment: .leading)
                        .disabled(saving)
                } else {
                    Text(name.isEmpty ? namePlaceholder : name)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: 0) {
                Button {
                    showFind = true
                    DispatchQueue.main.async { findFocused = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19))
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("查找")
                }
                .buttonStyle(UpstreamSwellTintButtonStyle())
                if requiresName || nameEditable {
                    Button(action: requestSave) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(canSave ? Color(.label) : Color(.secondaryLabel))
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("保存")
                    }
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .disabled(!canSave)
                }
            }
            .foregroundStyle(Color(.label))
            .padding(.horizontal, 3)
            .background(ConcordTheme.cardBackground, in: Capsule())
        }
        ToolbarItem(placement: .topBarTrailing) {
            UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多", whiteCircle: true, glyphRotation: 90) {
                Button { controller.undo() } label: { Label("撤销", systemImage: "arrow.uturn.backward") }
                    .disabled(!controller.canUndo || saving)
                Button { controller.redo() } label: { Label("重做", systemImage: "arrow.uturn.forward") }
                    .disabled(!controller.canRedo || saving)
                Menu {
                    ForEach(EditorFontSize.allCases, id: \.self) { size in
                        Button { fontSizeRaw = size.rawValue } label: {
                            if fontSize == size { Label(size.label, systemImage: "checkmark") }
                            else { Text(size.label) }
                        }
                    }
                } label: { Label("大小", systemImage: "textformat.size") }
                Toggle(isOn: $wraps) { Label("自动换行", systemImage: "text.alignleft") }
                if !requiresName && !nameEditable {
                    Button(action: requestSave) { Label("保存", systemImage: "checkmark") }
                        .disabled(!canSave)
                }
            }
        }
    }

    private var findPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索", text: $query)
                    .focused($findFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { jumpToMatch() }
                if !query.isEmpty {
                    Text(matches.isEmpty ? "无" : "\(matchIndex + 1)/\(matches.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                findToggle("Aa", value: $matchCase)
                findToggle(".*", value: $regex)
            }
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(ConcordTheme.cardBackground, in: Capsule())

            HStack(spacing: 10) {
                MergedPressEffect(isPressed: findPressed, longestSide: 44) {
                    HStack(spacing: 0) {
                        Button { stepFind(-1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findPressed))
                            .disabled(matches.isEmpty)
                        Button { stepFind(1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findPressed))
                            .disabled(matches.isEmpty)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 4)
                .background(ConcordTheme.cardBackground, in: Capsule())
                Button { replaceMode.toggle() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(replaceMode ? ConcordTheme.accent : Color(.label))
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .accessibilityLabel("替换")
                }
                .buttonStyle(UpstreamInkButtonStyle())
                Spacer(minLength: 0)
                Button {
                    findFocused = false
                    showFind = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .accessibilityLabel("关闭查找")
                }
                .buttonStyle(UpstreamInkButtonStyle())
            }
            if replaceMode {
                HStack(spacing: 10) {
                    TextField("替换为", text: $replacement)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("替换") { replaceCurrent() }
                        .buttonStyle(UpstreamTintButtonStyle())
                        .disabled(matches.isEmpty || saving)
                    Button("全部") { replaceAll() }
                        .buttonStyle(UpstreamTintButtonStyle())
                        .disabled(matches.isEmpty || saving)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(ConcordTheme.cardBackground, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(ConcordTheme.pageBackground)
    }

    private func findToggle(_ title: String, value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(value.wrappedValue ? ConcordTheme.accent : Color(.secondaryLabel))
                .frame(minWidth: 24, minHeight: 36)
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }

    private func resetFind() { matchIndex = 0; jumpToMatch() }
    private func jumpToMatch() {
        let found = matches
        guard !found.isEmpty else { return }
        matchIndex = min(matchIndex, found.count - 1)
        controller.select(found[matchIndex])
    }
    private func stepFind(_ delta: Int) {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex + delta + matches.count) % matches.count
        jumpToMatch()
    }
    private func replaceCurrent() {
        let found = matches
        guard found.indices.contains(matchIndex), !saving else { return }
        controller.insert(replacement, replacing: found[matchIndex])
    }
    private func replaceAll() {
        guard !saving, !matches.isEmpty else { return }
        let result = LibraryEditorSearch.replacingAll(in: text, query: query, replacement: replacement, matchCase: matchCase, regex: regex)
        controller.insert(result, replacing: NSRange(location: 0, length: (text as NSString).length))
        matchIndex = 0
    }
    private func requestSave() {
        guard !saving else { return }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if requiresName && cleaned.isEmpty {
            nameDraft = ""
            showNamePrompt = true
        } else { performSave(name: cleaned) }
    }
    private func performSave(name cleaned: String) {
        guard !saving else { return }
        saving = true
        let content = text
        Task { @MainActor in
            let result = await onSave(cleaned, content)
            saving = false
            if let result {
                error = result
                showSaveError = true
            } else { dismiss() }
        }
    }
}
