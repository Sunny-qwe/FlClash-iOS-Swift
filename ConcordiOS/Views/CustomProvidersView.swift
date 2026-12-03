import SwiftUI

// MARK: - External resources page (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/
// providers.dart (CustomProvidersView). This is a READ-ONLY
// derived view of the providers actually referenced by groups /
// rules — NOT an editable definition list (that was the old
// Swift editor's shape). Proxy section: name + last-update +
// edit button; rule section: name + file last-modified; invalid
// entries show an info button with "提供方不存在"; empty state
// "暂无" + illustration.
//
// Provider options = upstream's 10 only (providers.dart
// _ProviderOption: url / interval / timeout / lazy /
// expectedStatus / additionalPrefix / additionalSuffix / udp /
// skipCertVerify / ipVersion). The Swift-only extras are DELETED
// here and never surfaced: TCP Fast Open, MPTCP, UDP over TCP,
// 上行/下行限速, 出站网卡, 路由标记, 证书校验名, provider-level
// filter / exclude-filter / exclude-type / healthCheck toggle,
// domain-set format.

struct CustomProvidersView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @EnvironmentObject private var profileStore: ProfileStore
    @StateObject private var clashStore = ClashProviderStore()
    @State private var editingProxyProvider: CustomProfileProviderRef?
    @State private var invalidInfoName: String?

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var proxyNames: [String] {
        Array(profile?.referencedProxyProviders ?? []).sorted()
    }

    private var ruleNames: [String] {
        Array(profile?.referencedRuleProviders ?? []).sorted()
    }

    var body: some View {
        Group {
            if profile == nil {
                ContentUnavailableView("配置不存在", systemImage: "doc",
                                       description: Text("该自定义配置已被删除。"))
            } else if proxyNames.isEmpty && ruleNames.isEmpty {
                ContentUnavailableView("暂无", systemImage: "square.stack",
                                       description: Text("暂无外部资源"))
            } else {
                List {
                    if !proxyNames.isEmpty {
                        Section("代理") {
                            ForEach(proxyNames, id: \.self) { name in
                                proxyRow(name: name)
                            }
                        }
                    }
                    if !ruleNames.isEmpty {
                        Section("规则") {
                            ForEach(ruleNames, id: \.self) { name in
                                ruleRow(name: name)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("外部资源")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
        }
        .alert("提供方不存在", isPresented: Binding(
            get: { invalidInfoName != nil },
            set: { if !$0 { invalidInfoName = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("提供方「\(invalidInfoName ?? "")」不存在：它被策略组或规则引用，但该配置没有定义它。")
        }
        .sheet(item: $editingProxyProvider) { ref in
            CustomProxyProviderOptionsView(profileID: profileID, provider: ref)
        }
    }

    @ViewBuilder
    private func proxyRow(name: String) -> some View {
        let invalid = !(profile?.proxyProviders.contains(where: { $0.name == name }) ?? false)
        let linkedProfile = profileStore.profiles.first(where: { $0.name == name })
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(invalid ? .red : Color(.label))
                    .lineLimit(1)
                if !invalid, let text = CustomProfileUI.lastUpdateText(linkedProfile?.updatedAt) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                }
            }
            Spacer()
            if invalid {
                Button {
                    invalidInfoName = name
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.red)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    if let ref = profile?.proxyProviders.first(where: { $0.name == name }) {
                        editingProxyProvider = ref
                    }
                } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func ruleRow(name: String) -> some View {
        let invalid = !(profile?.ruleProviders.contains(where: { $0.name == name }) ?? false)
        let record = clashStore.providers.first(where: { $0.label == name })
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(invalid ? .red : Color(.label))
                    .lineLimit(1)
                if !invalid, let text = CustomProfileUI.lastUpdateText(record?.updatedAt) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                }
            }
            Spacer()
            if invalid {
                Button {
                    invalidInfoName = name
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.red)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Proxy provider options (providers.dart _ProxyProviderOptionsView)

/// The 10 upstream provider options, as a dynamic add-entry list
/// (providers.dart _ProviderOption). Sections: 健康检查 (url /
/// interval / timeout / lazy / expectedStatus), 名称
/// (additionalPrefix / additionalSuffix), 连接 (udp /
/// skipCertVerify / ipVersion). Each shown option has a remove
/// button that clears it back to unset.
private enum CustomProviderOption: String, CaseIterable {
    case url, interval, timeout, lazy, expectedStatus
    case additionalPrefix, additionalSuffix
    case udp, skipCertVerify, ipVersion

    var label: String {
        switch self {
        case .url: return "测速地址"
        case .interval: return "测速间隔"
        case .timeout: return "超时"
        case .lazy: return "按需测速"
        case .expectedStatus: return "期望状态码"
        case .additionalPrefix: return "名称前缀"
        case .additionalSuffix: return "名称后缀"
        case .udp: return "UDP"
        case .skipCertVerify: return "跳过证书验证"
        case .ipVersion: return "IP 版本"
        }
    }

    var section: String {
        switch self {
        case .url, .interval, .timeout, .lazy, .expectedStatus: return "健康检查"
        case .additionalPrefix, .additionalSuffix: return "名称"
        case .udp, .skipCertVerify, .ipVersion: return "连接"
        }
    }

    func isSet(in options: CustomProfileProviderOptions) -> Bool {
        switch self {
        case .url: return options.healthCheck.url != nil
        case .interval: return options.healthCheck.interval != nil
        case .timeout: return options.healthCheck.timeout != nil
        case .lazy: return options.healthCheck.lazy != nil
        case .expectedStatus: return options.healthCheck.expectedStatus != nil
        case .additionalPrefix: return options.proxyOverride.additionalPrefix != nil
        case .additionalSuffix: return options.proxyOverride.additionalSuffix != nil
        case .udp: return options.proxyOverride.udp != nil
        case .skipCertVerify: return options.proxyOverride.skipCertVerify != nil
        case .ipVersion: return options.proxyOverride.ipVersion != nil
        }
    }

    /// Upstream reset(): the value an option starts from when added.
    func reset(_ options: CustomProfileProviderOptions) -> CustomProfileProviderOptions {
        var out = options
        switch self {
        case .url: out.healthCheck.url = CustomProfileStore.defaultTestURL
        case .interval: out.healthCheck.interval = 300
        case .timeout: out.healthCheck.timeout = 5000
        case .lazy: out.healthCheck.lazy = true
        case .expectedStatus: out.healthCheck.expectedStatus = ""
        case .additionalPrefix: out.proxyOverride.additionalPrefix = ""
        case .additionalSuffix: out.proxyOverride.additionalSuffix = ""
        case .udp: out.proxyOverride.udp = true
        case .skipCertVerify: out.proxyOverride.skipCertVerify = true
        case .ipVersion: out.proxyOverride.ipVersion = "dual"
        }
        return out
    }

    func clear(_ options: CustomProfileProviderOptions) -> CustomProfileProviderOptions {
        var out = options
        switch self {
        case .url: out.healthCheck.url = nil
        case .interval: out.healthCheck.interval = nil
        case .timeout: out.healthCheck.timeout = nil
        case .lazy: out.healthCheck.lazy = nil
        case .expectedStatus: out.healthCheck.expectedStatus = nil
        case .additionalPrefix: out.proxyOverride.additionalPrefix = nil
        case .additionalSuffix: out.proxyOverride.additionalSuffix = nil
        case .udp: out.proxyOverride.udp = nil
        case .skipCertVerify: out.proxyOverride.skipCertVerify = nil
        case .ipVersion: out.proxyOverride.ipVersion = nil
        }
        return out
    }
}

private struct CustomProxyProviderOptionsView: View {
    let profileID: UUID
    let provider: CustomProfileProviderRef

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var options: CustomProfileProviderOptions
    @State private var shown: Set<CustomProviderOption>
    @State private var showAddSheet = false
    @State private var showIpVersionPicker = false

    init(profileID: UUID, provider: CustomProfileProviderRef) {
        self.profileID = profileID
        self.provider = provider
        let options = provider.options ?? CustomProfileProviderOptions()
        _options = State(initialValue: options)
        _shown = State(initialValue: Set(CustomProviderOption.allCases.filter { $0.isSet(in: options) }))
    }

    private var remaining: [CustomProviderOption] {
        CustomProviderOption.allCases.filter { !shown.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选项") {
                    ForEach(CustomProviderOption.allCases, id: \.self) { option in
                        if shown.contains(option) {
                            optionRow(option)
                        }
                    }
                    if !remaining.isEmpty {
                        Button {
                            showAddSheet = true
                        } label: {
                            Label("添加设置项", systemImage: "plus")
                                .foregroundStyle(ConcordTheme.accent)
                        }
                        .buttonStyle(UpstreamSwellButtonStyle(longestSide: 120))
                    }
                }
                Section {
                    Text("只列出上游的 10 个选项；提供方的 filter / exclude-filter 在成员页的筛选里编辑。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(provider.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .sheet(isPresented: $showAddSheet) {
                CustomProviderOptionAddSheet(remaining: remaining) { option in
                    options = option.reset(options)
                    shown.insert(option)
                }
            }
            .sheet(isPresented: $showIpVersionPicker) {
                CustomIpVersionPickerSheet(selected: options.proxyOverride.ipVersion ?? "dual") { value in
                    options.proxyOverride.ipVersion = value
                }
            }
        }
        .formSheetChrome()
    }

    private func save() {
        guard let profile = store.profile(id: profileID) else { return }
        var ref = provider
        ref.options = options.isEmpty ? nil : options
        store.updateProxyProvider(ref, in: profile)
        dismiss()
    }

    @ViewBuilder
    private func optionRow(_ option: CustomProviderOption) -> some View {
        let remove = Button(role: .destructive) {
            options = option.clear(options)
            shown.remove(option)
        } label: {
            Image(systemName: "minus.circle")
                .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        switch option {
        case .url:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.healthCheck.url ?? "" },
                    set: { options.healthCheck.url = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
            }
        case .interval:
            numberRow(option, remove: remove,
                      value: options.healthCheck.interval,
                      suffix: "秒",
                      set: { options.healthCheck.interval = $0 })
        case .timeout:
            numberRow(option, remove: remove,
                      value: options.healthCheck.timeout,
                      suffix: "毫秒",
                      set: { options.healthCheck.timeout = $0 })
        case .lazy:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.healthCheck.lazy ?? true },
                    set: { options.healthCheck.lazy = $0 }
                ))
            }
        case .expectedStatus:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.healthCheck.expectedStatus ?? "" },
                    set: { options.healthCheck.expectedStatus = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
            }
        case .additionalPrefix:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.proxyOverride.additionalPrefix ?? "" },
                    set: { options.proxyOverride.additionalPrefix = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
            }
        case .additionalSuffix:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.proxyOverride.additionalSuffix ?? "" },
                    set: { options.proxyOverride.additionalSuffix = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
            }
        case .udp:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.proxyOverride.udp ?? true },
                    set: { options.proxyOverride.udp = $0 }
                ))
            }
        case .skipCertVerify:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.proxyOverride.skipCertVerify ?? true },
                    set: { options.proxyOverride.skipCertVerify = $0 }
                ))
            }
        case .ipVersion:
            Button { showIpVersionPicker = true } label: {
                HStack {
                    remove
                    Text(option.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(options.proxyOverride.ipVersion ?? "dual")
                        .foregroundStyle(Color(.label))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func numberRow(_ option: CustomProviderOption, remove: some View,
                           value: Int?, suffix: String,
                           set: @escaping (Int?) -> Void) -> some View {
        HStack {
            remove
            Text(option.label).foregroundStyle(Color(.label))
            Spacer()
            TextField("选填", text: Binding(
                get: { value.map(String.init) ?? "" },
                set: { set($0.isEmpty ? nil : Int($0)) }
            ))
            .multilineTextAlignment(.trailing)
            .keyboardType(.numberPad)
            .foregroundStyle(Color(.label))
            .frame(width: 90)
            Text(suffix)
                .font(.body)
                .foregroundStyle(Color(.secondaryLabel))
        }
    }
}

private struct CustomProviderOptionAddSheet: View {
    let remaining: [CustomProviderOption]
    var onSelect: (CustomProviderOption) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Dictionary(grouping: remaining, by: \.section).keys.sorted(), id: \.self) { section in
                    Section(section) {
                        ForEach(remaining.filter { $0.section == section }, id: \.self) { option in
                            Button {
                                onSelect(option)
                                dismiss()
                            } label: {
                                Text(option.label).foregroundStyle(Color(.label))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("添加设置项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }
}

private struct CustomIpVersionPickerSheet: View {
    let selected: String
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private let values = ["dual", "ipv4", "ipv6"]

    var body: some View {
        NavigationStack {
            List {
                ForEach(values, id: \.self) { value in
                    Button {
                        onSelect(value)
                        dismiss()
                    } label: {
                        HStack {
                            Text(value).foregroundStyle(Color(.label))
                            Spacer()
                            if value == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("IP 版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }
}
