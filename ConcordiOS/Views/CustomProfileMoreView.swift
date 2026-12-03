import SwiftUI

// MARK: - More page (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/custom.dart
// (_MoreSectionsView): on iOS exactly 3 rows — 拨号代理 (count / 无,
// issues red), NTP (已启用 / 已停用), 域名嗅探 (已启用 / 已停用).
// The TUN row is DESKTOP-ONLY upstream (custom.dart:82
// `showsTun: system.isDesktop`) and is NOT added here; TUN data
// stays stored-only in the model.
//
// Upstream also renders ExitsSection(modulesOnly: true) below the
// rows. There is NO exits surface in Swift (grep: no ExitsSection
// / exitTargets UI anywhere; exitTargets exists only as
// apply-time data on CustomProfile) — nothing is wired in here
// and no new exits system is invented (see APPLY-LOG-editor.md
// open item 1; Package B owns activation-time exitTargets).
//
// Sub-pages: dialers (custom/dialers.dart: per-proxy rows, tap ->
// selection sheet 本地节点 / 策略组, loop-filtered, empty state
// "暂无" — the loop-detection logic is kept, upstream has it too);
// NTP override list (views/config/ntp.dart, 6 keys + quick edit);
// sniffer override list (views/config/sniffer.dart, 11 keys incl.
// per-protocol sniff.HTTP/TLS/QUIC sub-pages with ports +
// override-destination).

struct CustomProfileMoreView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var issues: [CustomProfileIssue] {
        guard let profile else { return [] }
        return store.validate(profile)
    }

    private var dialerCount: Int { profile?.dialers.count ?? 0 }
    private var hasDialerIssues: Bool { issues.contains { $0.scope == "dialer" } }
    private var hasNtpIssues: Bool { issues.contains { $0.scope == "ntp" } }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    CustomProfileDialersView(profileID: profileID)
                } label: {
                    moreRow(icon: "link", title: "拨号代理",
                            state: dialerCount > 0 ? "\(dialerCount) 个代理" : "无",
                            stateRed: hasDialerIssues)
                }
                NavigationLink {
                    CustomProfileNtpView(profileID: profileID)
                } label: {
                    moreRow(icon: "clock", title: "NTP",
                            state: (profile?.overrides.ntpEnabled ?? false) ? "已启用" : "已停用",
                            stateRed: hasNtpIssues)
                }
                NavigationLink {
                    CustomProfileSnifferView(profileID: profileID)
                } label: {
                    moreRow(icon: "eye", title: "域名嗅探",
                            state: (profile?.overrides.snifferEnabled ?? false) ? "已启用" : "已停用",
                            stateRed: false)
                }
            }
        }
        .navigationTitle("更多")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
        }
    }

    private func moreRow(icon: String, title: String, state: String, stateRed: Bool) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Color(.label))
                .frame(width: 24)
            Text(title)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            Text(state)
                .font(.body)
                .foregroundStyle(stateRed ? .red : Color(.secondaryLabel))
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Color(.tertiaryLabel))
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Dialers (custom/dialers.dart)

struct CustomProfileDialersView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @StateObject private var proxyStore = CustomProxyStore()
    @State private var selectingProxy: String?

    private var profile: CustomProfile? { store.profile(id: profileID) }

    /// Upstream lists only the profile's named local proxies
    /// (customProfileDataProvider namedProxies): local proxies
    /// referenced by a group member, plus any proxy that already
    /// has a dialer set.
    private var namedProxies: [CustomProxy] {
        guard let profile else { return [] }
        let memberNames = Set(profile.groups.flatMap(\.members))
        let dialerNames = Set(profile.dialers.keys)
        return proxyStore.proxies
            .filter { memberNames.contains($0.name) || dialerNames.contains($0.name) }
            .sorted { $0.name < $1.name }
    }

    private func dialerIssues(for proxyName: String) -> [CustomProfileIssue] {
        guard let profile else { return [] }
        return store.validate(profile).filter {
            $0.scope == "dialer" && $0.message.contains(proxyName)
        }
    }

    var body: some View {
        Group {
            if namedProxies.isEmpty {
                ContentUnavailableView("暂无", systemImage: "square.stack",
                                       description: Text("该配置还没有引用任何本地节点。"))
            } else {
                List {
                    ForEach(namedProxies) { proxy in
                        let issues = dialerIssues(for: proxy.name)
                        Button {
                            selectingProxy = proxy.name
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(proxy.name)
                                        .font(.body)
                                        .foregroundStyle(issues.isEmpty ? Color(.label) : .red)
                                        .lineLimit(1)
                                    if let dialer = profile?.dialers[proxy.name] {
                                        Text(dialer)
                                            .font(.caption)
                                            .foregroundStyle(Color(.secondaryLabel))
                                            .lineLimit(1)
                                    }
                                    if !issues.isEmpty {
                                        Text(issues.map(\.message).joined(separator: "；"))
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("拨号代理")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
        }
        .sheet(item: Binding(
            get: { selectingProxy.map(CustomDialerSelectionTarget.init(name:)) },
            set: { selectingProxy = $0?.name }
        )) { target in
            CustomDialerSelectionSheet(profileID: profileID, proxyName: target.name)
        }
    }

    /// Upstream dialerLoopsOf: following the dialer chain from
    /// `target` must never come back to `proxy` (and must never
    /// cycle at all — a cycle anywhere in the chain loops the
    /// traffic too). The proxy itself is never offered.
    static func wouldLoop(proxy: String, target: String, dialers: [String: String]) -> Bool {
        if target == proxy || target.isEmpty { return target == proxy }
        var visited: Set<String> = [proxy]
        var current = target
        while let next = dialers[current] {
            if visited.contains(next) { return true }
            visited.insert(next)
            current = next
        }
        return false
    }
}

private struct CustomDialerSelectionTarget: Identifiable {
    var id: String { name }
    var name: String
}

private struct CustomDialerSelectionSheet: View {
    let profileID: UUID
    let proxyName: String

    @ObservedObject private var store = CustomProfileStore.shared
    @StateObject private var proxyStore = CustomProxyStore()
    @Environment(\.dismiss) private var dismiss

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var currentDialer: String {
        profile?.dialers[proxyName] ?? ""
    }

    private func loops(_ target: String) -> Bool {
        guard let profile else { return false }
        return CustomProfileDialersView.wouldLoop(proxy: proxyName, target: target, dialers: profile.dialers)
    }

    private var localNodes: [(name: String, type: String)] {
        proxyStore.proxies
            .filter { $0.name != proxyName && !loops($0.name) }
            .map { (name: $0.name, type: $0.type) }
            .sorted { $0.name < $1.name }
    }

    private var groupTargets: [(name: String, type: String)] {
        (profile?.groups ?? [])
            .filter { $0.name != proxyName && !loops($0.name) }
            .map { (name: $0.name, type: $0.type.rawValue) }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    selectRow(name: "无", subtitle: nil, value: "")
                }
                if !localNodes.isEmpty {
                    Section("本地节点") {
                        ForEach(localNodes, id: \.name) { node in
                            selectRow(name: node.name, subtitle: node.type, value: node.name)
                        }
                    }
                }
                if !groupTargets.isEmpty {
                    Section("策略组") {
                        ForEach(groupTargets, id: \.name) { group in
                            selectRow(name: group.name, subtitle: group.type, value: group.name)
                        }
                    }
                }
            }
            .navigationTitle("拨号代理")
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

    private func selectRow(name: String, subtitle: String?, value: String) -> some View {
        Button {
            guard let profile else { return }
            if value.isEmpty {
                store.removeDialer(proxy: proxyName, in: profile)
            } else {
                store.setDialer(proxy: proxyName, dialer: value, in: profile)
            }
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Color(.label))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                }
                Spacer()
                if value == currentDialer || (value.isEmpty && currentDialer.isEmpty) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(ConcordTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - NTP override list (views/config/ntp.dart, 6 keys)

struct CustomProfileNtpView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @State private var ntp = CustomProfileNtp()
    @State private var keys = Set<CustomProfileNtpKey>()
    @State private var loaded = false

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var stringKeys: Binding<Set<String>> {
        Binding(
            get: { Set(keys.map(\.rawValue)) },
            set: { newValue in keys = Set(newValue.compactMap(CustomProfileNtpKey.init(rawValue:))) }
        )
    }

    var body: some View {
        CustomProfileOverrideListView(
            title: "NTP",
            keys: stringKeys,
            fields: CustomProfileNtpFields.fields(ntp: $ntp)
        )
        .onAppear {
            if !loaded, let profile {
                loaded = true
                ntp = profile.overrides.ntp
                keys = profile.overrides.ntpKeys
            }
        }
        .onChange(of: ntp) { _, newValue in
            guard let profile else { return }
            store.setNtp(newValue, keys: keys, in: profile)
        }
        .onChange(of: keys) { _, newValue in
            guard let profile else { return }
            store.setNtp(ntp, keys: newValue, in: profile)
        }
    }
}

enum CustomProfileNtpFields {
    static func fields(ntp: Binding<CustomProfileNtp>) -> [CustomOverrideField] {
        let specs = Dictionary(uniqueKeysWithValues:
            OverrideStore.specs(for: .ntp).map { ($0.key, $0) })
        func spec(_ key: String) -> OverrideKeySpec? { specs[key] }
        func label(_ key: String) -> String { spec(key)?.label ?? key }
        func defaultValue(_ key: String, kind: CustomOverrideFieldKind) -> CustomOverrideValue {
            if let json = spec(key)?.defaultValue,
               let value = CustomOverrideValue.fromJSON(json, kind: kind) {
                return value
            }
            return kind.defaultValue
        }
        func field(_ key: CustomProfileNtpKey, kind: CustomOverrideFieldKind,
                   get: @escaping () -> CustomOverrideValue,
                   set: @escaping (CustomOverrideValue) -> Void) -> CustomOverrideField {
            CustomOverrideField(
                key: key.rawValue, label: label(key.rawValue),
                description: spec(key.rawValue)?.description,
                kind: kind,
                options: spec(key.rawValue)?.options,
                defaultValue: defaultValue(key.rawValue, kind: kind),
                value: Binding(get: get, set: set))
        }
        let b = ntp
        return [
            field(.enable, kind: .bool,
                  get: { .bool(b.wrappedValue.enable ?? false) },
                  set: { if case .bool(let v) = $0 { b.wrappedValue.enable = v } }),
            field(.server, kind: .text,
                  get: { .text(b.wrappedValue.server ?? "") },
                  set: { if case .text(let v) = $0 { b.wrappedValue.server = v.isEmpty ? nil : v } }),
            field(.port, kind: .int,
                  get: { .int(b.wrappedValue.port ?? 0) },
                  set: { if case .int(let v) = $0 { b.wrappedValue.port = v } }),
            field(.interval, kind: .int,
                  get: { .int(b.wrappedValue.interval ?? 0) },
                  set: { if case .int(let v) = $0 { b.wrappedValue.interval = v } }),
            field(.dialerProxy, kind: .text,
                  get: { .text(b.wrappedValue.dialerProxy ?? "") },
                  set: { if case .text(let v) = $0 { b.wrappedValue.dialerProxy = v.isEmpty ? nil : v } }),
            field(.writeToSystem, kind: .bool,
                  get: { .bool(b.wrappedValue.writeToSystem ?? false) },
                  set: { if case .bool(let v) = $0 { b.wrappedValue.writeToSystem = v } }),
        ]
    }
}

enum CustomProfileNtpImport {
    static func apply(json: JSONValue, to ntp: inout CustomProfileNtp, keys: inout Set<CustomProfileNtpKey>) {
        guard case .object(let dict) = json else { return }
        let flat = CustomProfileOverrideListView.flatten(dict)
        var holder = ntp
        let binding = Binding<CustomProfileNtp>(get: { holder }, set: { holder = $0 })
        let fields = CustomProfileNtpFields.fields(ntp: binding)
        for (key, value) in flat {
            guard let field = fields.first(where: { $0.key == key }),
                  let parsed = CustomOverrideValue.fromJSON(value, kind: field.kind) else { continue }
            field.value.wrappedValue = parsed
            if let ntpKey = CustomProfileNtpKey(rawValue: key) { keys.insert(ntpKey) }
        }
        ntp = holder
    }
}

// MARK: - Sniffer override list (views/config/sniffer.dart, 11 keys)

struct CustomProfileSnifferView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @State private var sniffer = CustomProfileSniffer()
    @State private var keys = Set<CustomProfileSnifferKey>()
    @State private var loaded = false

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var stringKeys: Binding<Set<String>> {
        Binding(
            get: { Set(keys.map(\.rawValue)) },
            set: { newValue in keys = Set(newValue.compactMap(CustomProfileSnifferKey.init(rawValue:))) }
        )
    }

    var body: some View {
        CustomProfileOverrideListView(
            title: "域名嗅探",
            keys: stringKeys,
            fields: CustomProfileSnifferFields.fields(sniffer: $sniffer)
        )
        .onAppear {
            if !loaded, let profile {
                loaded = true
                sniffer = profile.overrides.sniffer
                keys = profile.overrides.snifferKeys
            }
        }
        .onChange(of: sniffer) { _, newValue in
            guard let profile else { return }
            store.setSniffer(newValue, keys: keys, in: profile)
        }
        .onChange(of: keys) { _, newValue in
            guard let profile else { return }
            store.setSniffer(sniffer, keys: newValue, in: profile)
        }
    }
}

enum CustomProfileSnifferFields {
    static func fields(sniffer: Binding<CustomProfileSniffer>) -> [CustomOverrideField] {
        let specs = Dictionary(uniqueKeysWithValues:
            OverrideStore.specs(for: .sniffer).map { ($0.key, $0) })
        func spec(_ key: String) -> OverrideKeySpec? { specs[key] }
        func label(_ key: String) -> String { spec(key)?.label ?? key }
        func defaultValue(_ key: String, kind: CustomOverrideFieldKind) -> CustomOverrideValue {
            if let json = spec(key)?.defaultValue,
               let value = CustomOverrideValue.fromJSON(json, kind: kind) {
                return value
            }
            return kind.defaultValue
        }
        func field(_ key: CustomProfileSnifferKey, kind: CustomOverrideFieldKind,
                   get: @escaping () -> CustomOverrideValue,
                   set: @escaping (CustomOverrideValue) -> Void) -> CustomOverrideField {
            CustomOverrideField(
                key: key.rawValue, label: label(key.rawValue),
                description: spec(key.rawValue)?.description,
                kind: kind,
                options: spec(key.rawValue)?.options,
                defaultValue: defaultValue(key.rawValue, kind: kind),
                value: Binding(get: get, set: set))
        }
        let b = sniffer
        func bool(_ key: CustomProfileSnifferKey,
                  get: @escaping (CustomProfileSniffer) -> Bool?,
                  set: @escaping (inout CustomProfileSniffer, Bool?) -> Void) -> CustomOverrideField {
            field(key, kind: .bool,
                  get: { .bool(get(b.wrappedValue) ?? false) },
                  set: { if case .bool(let v) = $0 { set(&b.wrappedValue, v) } })
        }
        func list(_ key: CustomProfileSnifferKey,
                  get: @escaping (CustomProfileSniffer) -> [String]?,
                  set: @escaping (inout CustomProfileSniffer, [String]?) -> Void) -> CustomOverrideField {
            field(key, kind: .stringList,
                  get: { .list(get(b.wrappedValue) ?? []) },
                  set: { if case .list(let v) = $0 { set(&b.wrappedValue, v.isEmpty ? nil : v) } })
        }
        func proto(_ key: CustomProfileSnifferKey,
                   get: @escaping (CustomProfileSniffer) -> CustomProfileSniffProtocol,
                   set: @escaping (inout CustomProfileSniffer, CustomProfileSniffProtocol) -> Void) -> CustomOverrideField {
            field(key, kind: .sniff,
                  get: { .sniff(get(b.wrappedValue)) },
                  set: { if case .sniff(let v) = $0 { set(&b.wrappedValue, v) } })
        }
        return [
            bool(.enable, get: \.enable, set: { $0.enable = $1 }),
            bool(.overrideDestination, get: \.overrideDestination, set: { $0.overrideDestination = $1 }),
            bool(.forceDnsMapping, get: \.forceDnsMapping, set: { $0.forceDnsMapping = $1 }),
            bool(.parsePureIp, get: \.parsePureIp, set: { $0.parsePureIp = $1 }),
            list(.forceDomain, get: \.forceDomain, set: { $0.forceDomain = $1 }),
            list(.skipDomain, get: \.skipDomain, set: { $0.skipDomain = $1 }),
            list(.skipSrcAddress, get: \.skipSrcAddress, set: { $0.skipSrcAddress = $1 }),
            list(.skipDstAddress, get: \.skipDstAddress, set: { $0.skipDstAddress = $1 }),
            proto(.sniffHttp, get: \.sniffHttp, set: { $0.sniffHttp = $1 }),
            proto(.sniffTls, get: \.sniffTls, set: { $0.sniffTls = $1 }),
            proto(.sniffQuic, get: \.sniffQuic, set: { $0.sniffQuic = $1 }),
        ]
    }
}

enum CustomProfileSnifferImport {
    static func apply(json: JSONValue, to sniffer: inout CustomProfileSniffer, keys: inout Set<CustomProfileSnifferKey>) {
        guard case .object(let dict) = json else { return }
        let flat = CustomProfileOverrideListView.flatten(dict)
        var holder = sniffer
        let binding = Binding<CustomProfileSniffer>(get: { holder }, set: { holder = $0 })
        let fields = CustomProfileSnifferFields.fields(sniffer: binding)
        for (key, value) in flat {
            guard let field = fields.first(where: { $0.key == key }),
                  let parsed = CustomOverrideValue.fromJSON(value, kind: field.kind) else { continue }
            // sniff.* arrives flattened as a nested object value;
            // fromJSON(.sniff) handles the {ports, override-destination} map.
            field.value.wrappedValue = parsed
            if let snifferKey = CustomProfileSnifferKey(rawValue: key) { keys.insert(snifferKey) }
        }
        sniffer = holder
    }
}
