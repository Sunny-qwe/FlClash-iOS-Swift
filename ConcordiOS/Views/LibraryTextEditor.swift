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

/// Reference code-editor chrome: one 56pt row outside UINavigationBar.
/// Its surface continues into the document/status safe area with no hairline,
/// native toolbar glass, or second layer of oversized button backgrounds.
struct ReferenceEditorTopBar<Title: View, Actions: View>: View {
    let onBack: () -> Void
    @ViewBuilder let title: () -> Title
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            ReferenceEditorIcon(systemName: "arrow.left", label: "返回", action: onBack)
            title()
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(ConcordTheme.onSurface)
                .frame(minWidth: 32, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { actions() }.fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(ConcordTheme.sheetBackground.ignoresSafeArea(edges: .top))
        .accessibilityIdentifier("referenceEditorTopBar")
    }
}

struct ReferenceEditorIcon: View {
    let systemName: String
    let label: String
    var enabled: Bool = true
    var rotation: Double = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .rotationEffect(.degrees(rotation))
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(enabled ? ConcordTheme.onSurface : ConcordTheme.editorDisabledForeground)
                .frame(width: 44, height: 44)
                .background { Circle().fill(ConcordTheme.cardBackground.opacity(0.45)).frame(width: 40, height: 40) }
                .contentShape(Rectangle())
                .accessibilityLabel(label)
        }
        .buttonStyle(UpstreamSwellTintButtonStyle())
        .disabled(!enabled)
    }
}

struct ReferenceEditorActionGroup: View {
    var canSearch: Bool = true
    let canSave: Bool
    let onSearch: () -> Void
    let onSave: () -> Void
    @State private var pressed = false

    var body: some View {
        MergedPressEffect(isPressed: pressed, longestSide: 88) {
            HStack(spacing: 0) {
                Button(action: onSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(canSearch ? ConcordTheme.onSurface : ConcordTheme.editorDisabledForeground)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("查找")
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $pressed))
                .disabled(!canSearch)
                Button(action: onSave) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(canSave ? ConcordTheme.onSurface : ConcordTheme.editorDisabledForeground)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("保存")
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $pressed))
                .disabled(!canSave)
            }
            .background { Capsule().fill(ConcordTheme.cardBackground.opacity(0.45)).frame(height: 40) }
        }
    }
}

struct ReferenceEditorMenu<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu { content() } label: {
            UpstreamPressEffect {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(ConcordTheme.onSurface)
                    .frame(width: 44, height: 44)
                    .background { Circle().fill(ConcordTheme.cardBackground.opacity(0.45)).frame(width: 40, height: 40) }
                    .contentShape(Rectangle())
                    .accessibilityLabel("更多")
            }
        }
    }
}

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
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { editorTopBar }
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

    private var editorTopBar: some View {
        ReferenceEditorTopBar(onBack: {
            guard !saving else { return }
            if dirty { showDiscard = true } else { dismiss() }
        }) {
            if nameEditable {
                TextField("", text: $name, prompt: Text(namePlaceholder).foregroundStyle(ConcordTheme.onSurface))
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(ConcordTheme.onSurface)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(saving)
            } else {
                Text(name.isEmpty ? namePlaceholder : name).lineLimit(1)
            }
        } actions: {
            ReferenceEditorActionGroup(canSearch: !saving, canSave: canSave, onSearch: {
                showFind = true
                DispatchQueue.main.async { findFocused = true }
            }, onSave: requestSave)
            ReferenceEditorMenu {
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
                        .foregroundStyle(replaceMode ? ConcordTheme.accent : ConcordTheme.onSurface)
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
                        .foregroundStyle(ConcordTheme.onSurface)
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
                .foregroundStyle(value.wrappedValue ? ConcordTheme.accent : ConcordTheme.editorSecondaryLabel)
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

/// Shared document surface for smaller quick editors. Callers retain their
/// parser, loading, errors and save/dismiss policy. This view accesses no store
/// and permits saving an empty document when the caller's validator allows it.
struct ReferenceTextEditorSurface<Footer: View>: View {
    @Binding var text: String
    let title: String
    var canSave: Bool = true
    var isEditable: Bool = true
    let onBack: () -> Void
    let onSave: () -> Void
    @ViewBuilder let footer: () -> Footer

    @StateObject private var controller = YamlEditorController()
    @State private var selection = NSRange(location: 0, length: 0)
    @State private var showFind = false
    @State private var query = ""
    @State private var replacement = ""
    @State private var matchCase = false
    @State private var regex = false
    @State private var matchIndex = 0
    @State private var replaceMode = false
    @FocusState private var findFocused: Bool
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var wraps = true

    private var fontSize: EditorFontSize { EditorFontSize(rawValue: fontSizeRaw) ?? .standard }
    private var matches: [NSRange] {
        LibraryEditorSearch.ranges(in: text, query: query, matchCase: matchCase, regex: regex)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showFind { findPanel }
            YamlEditorView(text: $text, selectedRange: $selection, controller: controller,
                           fontSize: fontSize.value, lineWrap: wraps,
                           compactLayout: true, isEditable: isEditable)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .layoutPriority(1)
            footer()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(ConcordTheme.sheetBackground.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            ReferenceEditorTopBar(onBack: onBack) {
                Text(title).lineLimit(1)
            } actions: {
                ReferenceEditorActionGroup(canSearch: isEditable, canSave: canSave, onSearch: {
                    showFind = true
                    DispatchQueue.main.async { findFocused = true }
                }, onSave: { if canSave { onSave() } })
                ReferenceEditorMenu {
                    Button { controller.undo() } label: { Label("撤销", systemImage: "arrow.uturn.backward") }
                        .disabled(!isEditable || !controller.canUndo)
                    Button { controller.redo() } label: { Label("重做", systemImage: "arrow.uturn.forward") }
                        .disabled(!isEditable || !controller.canRedo)
                    Menu {
                        ForEach(EditorFontSize.allCases, id: \.self) { size in
                            Button { fontSizeRaw = size.rawValue } label: {
                                if fontSize == size { Label(size.label, systemImage: "checkmark") }
                                else { Text(size.label) }
                            }
                        }
                    } label: { Label("大小", systemImage: "textformat.size") }
                    Toggle(isOn: $wraps) { Label("自动换行", systemImage: "text.alignleft") }
                        .toggleStyle(UpstreamToggleStyle())
                }
            }
        }
        .onChange(of: query) { _, _ in resetFind() }
        .onChange(of: matchCase) { _, _ in resetFind() }
        .onChange(of: regex) { _, _ in resetFind() }
        .onChange(of: text) { _, _ in
            if matchIndex >= matches.count { matchIndex = 0 }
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
                        .font(.footnote).foregroundStyle(.secondary).fixedSize()
                }
                findToggle("Aa", value: $matchCase)
                findToggle(".*", value: $regex)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(ConcordTheme.cardBackground, in: Capsule())
            HStack(spacing: 8) {
                Button { stepFind(-1) } label: {
                    Image(systemName: "chevron.up").frame(width: 44, height: 44)
                }
                .disabled(matches.isEmpty)
                Button { stepFind(1) } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44)
                }
                .disabled(matches.isEmpty)
                Button { replaceMode.toggle() } label: {
                    Image(systemName: "arrow.left.arrow.right").frame(width: 44, height: 44)
                        .accessibilityLabel("替换")
                }
                Spacer(minLength: 0)
                Button {
                    findFocused = false
                    showFind = false
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .accessibilityLabel("关闭查找")
                }
            }
            .buttonStyle(UpstreamTintButtonStyle())
            if replaceMode {
                HStack(spacing: 10) {
                    TextField("替换为", text: $replacement)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("替换") { replaceCurrent() }.disabled(matches.isEmpty || !isEditable)
                    Button("全部") { replaceAll() }.disabled(matches.isEmpty || !isEditable)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(ConcordTheme.cardBackground, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(ConcordTheme.sheetBackground)
    }

    private func findToggle(_ title: String, value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(value.wrappedValue ? ConcordTheme.accent : ConcordTheme.editorSecondaryLabel)
                .frame(minWidth: 24, minHeight: 36)
        }
        .buttonStyle(UpstreamTintButtonStyle())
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
        guard isEditable, found.indices.contains(matchIndex) else { return }
        controller.insert(replacement, replacing: found[matchIndex])
    }
    private func replaceAll() {
        guard isEditable, !matches.isEmpty else { return }
        let result = LibraryEditorSearch.replacingAll(in: text, query: query, replacement: replacement, matchCase: matchCase, regex: regex)
        controller.insert(result, replacing: NSRange(location: 0, length: (text as NSString).length))
        matchIndex = 0
    }
}
