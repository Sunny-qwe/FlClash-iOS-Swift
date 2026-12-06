import SwiftUI

// MARK: - Per-profile DNS override list (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/config/dns.dart
// (DnsView.profile, all 31 keys, + 添加设置项 + quick edit).
// The existing InlineProfileOverrideSection (Views/
// OverrideView.swift) already matches the shape, but it is bound
// to OverrideStore scopes (url/file profiles in ProfileStore) —
// a custom profile is not a ProfileStore scope, so the section
// cannot be reused directly and OverrideView.swift needed NO
// change. This file reimplements the same shape on top of
// CustomProfileStore.setDns, reusing the labels / kinds /
// defaults from OverrideStore.specs(for: .dns) (all 31 keys) and
// the shared generic editor below, which CustomProfileMoreView
// also uses for NTP (6 keys) and sniffer (11 keys).
//
// NOTE (2026-12-03, global DNS page): the GLOBAL DNS page keeps
// only the 15 normalProfileKeys; the per-profile list here keeps
// the full 31 — do not confuse the two.

struct CustomProfileDnsView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @State private var dns = CustomProfileDns()
    @State private var keys = Set<CustomProfileDnsKey>()
    @State private var loaded = false

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var stringKeys: Binding<Set<String>> {
        Binding(
            get: { Set(keys.map(\.rawValue)) },
            set: { newValue in keys = Set(newValue.compactMap(CustomProfileDnsKey.init(rawValue:))) }
        )
    }

    var body: some View {
        CustomProfileOverrideListView(
            title: "DNS",
            keys: stringKeys,
            fields: CustomProfileDnsFields.fields(dns: $dns),
            presentation: .dns
        )
        .onAppear {
            if !loaded, let profile {
                loaded = true
                dns = profile.overrides.dns
                keys = profile.overrides.dnsKeys
            }
        }
        .onChange(of: dns) { _, newValue in
            guard let profile else { return }
            store.setDns(newValue, keys: keys, in: profile)
        }
        .onChange(of: keys) { _, newValue in
            guard let profile else { return }
            store.setDns(dns, keys: newValue, in: profile)
        }
    }
}

// MARK: - DNS field table (31 keys)

enum CustomProfileDnsFields {
    /// Labels / kinds / defaults come from the existing override
    /// specs; the value bindings read/write the DNS struct.
    static func fields(dns: Binding<CustomProfileDns>) -> [CustomOverrideField] {
        let specs = Dictionary(uniqueKeysWithValues:
            OverrideStore.specs(for: .dns).map { ($0.key, $0) })
        func spec(_ key: String) -> OverrideKeySpec? { specs[key] }
        func label(_ key: String) -> String { spec(key)?.label ?? key }
        func defaultValue(_ key: String, kind: CustomOverrideFieldKind) -> CustomOverrideValue {
            if let json = spec(key)?.defaultValue,
               let value = CustomOverrideValue.fromJSON(json, kind: kind) {
                return value
            }
            return kind.defaultValue
        }
        func field(_ key: CustomProfileDnsKey, kind: CustomOverrideFieldKind,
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
        let b = dns
        func bool(_ key: CustomProfileDnsKey,
                  get: @escaping (CustomProfileDns) -> Bool?,
                  set: @escaping (inout CustomProfileDns, Bool?) -> Void) -> CustomOverrideField {
            field(key, kind: .bool,
                  get: { .bool(get(b.wrappedValue) ?? false) },
                  set: { if case .bool(let v) = $0 { set(&b.wrappedValue, v) } })
        }
        func int(_ key: CustomProfileDnsKey,
                 get: @escaping (CustomProfileDns) -> Int?,
                 set: @escaping (inout CustomProfileDns, Int?) -> Void) -> CustomOverrideField {
            field(key, kind: .int,
                  get: { .int(get(b.wrappedValue) ?? 0) },
                  set: { if case .int(let v) = $0 { set(&b.wrappedValue, v) } })
        }
        func text(_ key: CustomProfileDnsKey,
                  get: @escaping (CustomProfileDns) -> String?,
                  set: @escaping (inout CustomProfileDns, String?) -> Void) -> CustomOverrideField {
            field(key, kind: .text,
                  get: { .text(get(b.wrappedValue) ?? "") },
                  set: { if case .text(let v) = $0 { set(&b.wrappedValue, v.isEmpty ? nil : v) } })
        }
        func list(_ key: CustomProfileDnsKey,
                  get: @escaping (CustomProfileDns) -> [String]?,
                  set: @escaping (inout CustomProfileDns, [String]?) -> Void) -> CustomOverrideField {
            field(key, kind: .stringList,
                  get: { .list(get(b.wrappedValue) ?? []) },
                  set: { if case .list(let v) = $0 { set(&b.wrappedValue, v.isEmpty ? nil : v) } })
        }
        func map(_ key: CustomProfileDnsKey,
                 get: @escaping (CustomProfileDns) -> [String: String]?,
                 set: @escaping (inout CustomProfileDns, [String: String]?) -> Void) -> CustomOverrideField {
            field(key, kind: .stringMap,
                  get: { .map(get(b.wrappedValue) ?? [:]) },
                  set: { if case .map(let v) = $0 { set(&b.wrappedValue, v.isEmpty ? nil : v) } })
        }
        return [
            bool(.enable, get: \.enable, set: { $0.enable = $1 }),
            text(.listen, get: \.listen, set: { $0.listen = $1 }),
            int(.listenRoutingMark, get: \.listenRoutingMark, set: { $0.listenRoutingMark = $1 }),
            bool(.useHosts, get: \.useHosts, set: { $0.useHosts = $1 }),
            bool(.useSystemHosts, get: \.useSystemHosts, set: { $0.useSystemHosts = $1 }),
            bool(.ipv6, get: \.ipv6, set: { $0.ipv6 = $1 }),
            int(.ipv6Timeout, get: \.ipv6Timeout, set: { $0.ipv6Timeout = $1 }),
            bool(.respectRules, get: \.respectRules, set: { $0.respectRules = $1 }),
            bool(.preferH3, get: \.preferH3, set: { $0.preferH3 = $1 }),
            field(.cacheAlgorithm, kind: .options,
                  get: { .text(b.wrappedValue.cacheAlgorithm ?? "") },
                  set: { if case .text(let v) = $0 { b.wrappedValue.cacheAlgorithm = v.isEmpty ? nil : v } }),
            int(.cacheMaxSize, get: \.cacheMaxSize, set: { $0.cacheMaxSize = $1 }),
            field(.enhancedMode, kind: .options,
                  get: { .text(b.wrappedValue.enhancedMode ?? "") },
                  set: { if case .text(let v) = $0 { b.wrappedValue.enhancedMode = v.isEmpty ? nil : v } }),
            text(.fakeIpRange, get: \.fakeIpRange, set: { $0.fakeIpRange = $1 }),
            text(.fakeIpRange6, get: \.fakeIpRange6, set: { $0.fakeIpRange6 = $1 }),
            list(.fakeIpFilter, get: \.fakeIpFilter, set: { $0.fakeIpFilter = $1 }),
            field(.fakeIpFilterMode, kind: .options,
                  get: { .text(b.wrappedValue.fakeIpFilterMode ?? "") },
                  set: { if case .text(let v) = $0 { b.wrappedValue.fakeIpFilterMode = v.isEmpty ? nil : v } }),
            int(.fakeIpTtl, get: \.fakeIpTtl, set: { $0.fakeIpTtl = $1 }),
            list(.defaultNameserver, get: \.defaultNameserver, set: { $0.defaultNameserver = $1 }),
            map(.nameserverPolicy, get: \.nameserverPolicy, set: { $0.nameserverPolicy = $1 }),
            list(.nameserver, get: \.nameserver, set: { $0.nameserver = $1 }),
            list(.fallback, get: \.fallback, set: { $0.fallback = $1 }),
            bool(.fallbackLazyQuery, get: \.fallbackLazyQuery, set: { $0.fallbackLazyQuery = $1 }),
            list(.proxyServerNameserver, get: \.proxyServerNameserver, set: { $0.proxyServerNameserver = $1 }),
            map(.proxyServerNameserverPolicy, get: \.proxyServerNameserverPolicy, set: { $0.proxyServerNameserverPolicy = $1 }),
            list(.directNameserver, get: \.directNameserver, set: { $0.directNameserver = $1 }),
            bool(.directNameserverFollowPolicy, get: \.directNameserverFollowPolicy, set: { $0.directNameserverFollowPolicy = $1 }),
            bool(.fallbackFilterGeoip, get: { $0.fallbackFilter?.geoip }, set: {
                if $0.fallbackFilter == nil { $0.fallbackFilter = CustomProfileDnsFallbackFilter() }
                $0.fallbackFilter?.geoip = $1
            }),
            text(.fallbackFilterGeoipCode, get: { $0.fallbackFilter?.geoipCode }, set: {
                if $0.fallbackFilter == nil { $0.fallbackFilter = CustomProfileDnsFallbackFilter() }
                $0.fallbackFilter?.geoipCode = $1
            }),
            list(.fallbackFilterGeosite, get: { $0.fallbackFilter?.geosite }, set: {
                if $0.fallbackFilter == nil { $0.fallbackFilter = CustomProfileDnsFallbackFilter() }
                $0.fallbackFilter?.geosite = $1
            }),
            list(.fallbackFilterIpcidr, get: { $0.fallbackFilter?.ipcidr }, set: {
                if $0.fallbackFilter == nil { $0.fallbackFilter = CustomProfileDnsFallbackFilter() }
                $0.fallbackFilter?.ipcidr = $1
            }),
            list(.fallbackFilterDomain, get: { $0.fallbackFilter?.domain }, set: {
                if $0.fallbackFilter == nil { $0.fallbackFilter = CustomProfileDnsFallbackFilter() }
                $0.fallbackFilter?.domain = $1
            }),
        ]
    }
}

/// Import mapping for a `dns:` YAML mapping (used by the profile
/// importer in CustomProfileView.swift).
enum CustomProfileDnsImport {
    static func apply(json: JSONValue, to dns: inout CustomProfileDns, keys: inout Set<CustomProfileDnsKey>) {
        guard case .object(let dict) = json else { return }
        let flat = CustomProfileOverrideListView.flatten(dict)
        // Rebuild through the field table so import and the editor
        // agree on every key's type.
        var holder = dns
        let binding = Binding<CustomProfileDns>(get: { holder }, set: { holder = $0 })
        let fields = CustomProfileDnsFields.fields(dns: binding)
        for (key, value) in flat {
            guard let field = fields.first(where: { $0.key == key }),
                  let parsed = CustomOverrideValue.fromJSON(value, kind: field.kind) else { continue }
            field.value.wrappedValue = parsed
            if let dnsKey = CustomProfileDnsKey(rawValue: key) { keys.insert(dnsKey) }
        }
        dns = holder
    }
}

// MARK: - Generic override-list editor (shared by DNS / NTP / sniffer)

enum CustomOverrideFieldKind {
    case bool, int, text, stringList, stringMap, options, sniff

    var defaultValue: CustomOverrideValue {
        switch self {
        case .bool: return .bool(false)
        case .int: return .int(0)
        case .text, .options: return .text("")
        case .stringList: return .list([])
        case .stringMap: return .map([:])
        case .sniff: return .sniff(CustomProfileSniffProtocol())
        }
    }
}

enum CustomOverrideValue: Equatable {
    case bool(Bool)
    case int(Int)
    case text(String)
    case list([String])
    case map([String: String])
    case sniff(CustomProfileSniffProtocol)

    static func fromJSON(_ json: JSONValue, kind: CustomOverrideFieldKind) -> CustomOverrideValue? {
        switch kind {
        case .bool:
            guard let value = json.boolValue else { return nil }
            return .bool(value)
        case .int:
            guard let value = json.intValue else { return nil }
            return .int(value)
        case .text, .options:
            switch json {
            case .string(let value): return .text(value)
            case .int(let value): return .text("\(value)")
            case .bool(let value): return .text(value ? "true" : "false")
            default: return nil
            }
        case .stringList:
            guard let value = json.stringList else { return nil }
            return .list(value)
        case .stringMap:
            guard let value = json.stringMap else { return nil }
            return .map(value)
        case .sniff:
            guard case .object(let dict) = json else { return nil }
            var proto = CustomProfileSniffProtocol()
            proto.ports = dict["ports"]?.stringList ?? []
            proto.overrideDestination = dict["override-destination"]?.boolValue
            return .sniff(proto)
        }
    }

    func yamlValue() -> CustomProfileYamlValue {
        switch self {
        case .bool(let value): return .bool(value)
        case .int(let value): return .int(value)
        case .text(let value): return .string(value)
        case .list(let values): return .strings(values)
        case .map(let dict): return .stringMap(dict.sorted(by: { $0.key < $1.key }))
        case .sniff(let proto): return proto.yamlValue
        }
    }
}

struct CustomOverrideField: Identifiable {
    var id: String { key }
    var key: String
    var label: String
    var description: String?
    var kind: CustomOverrideFieldKind
    var options: [String]?
    var defaultValue: CustomOverrideValue
    var value: Binding<CustomOverrideValue>
}

/// One section's override list (upstream OverrideView): the
/// enabled keys as editable rows, swipe-to-delete, "+ 添加设置项"
/// (remaining keys, upstream removeOnSelect shape) and ✎ quick
/// edit (YAML, schema = this section's keys). `keys` is the set
/// of enabled key strings; `fields` is the full spec table in
/// display order.
enum CustomOverrideListPresentation: Equatable {
    case standard, dns
}

/// DNS-only selection/search rules. The field table remains the source of
/// defaults and bindings; this never addresses OverrideStore's global scope.
enum CustomProfileDnsPresentation {
    static let description = "覆盖只对该配置生效；没有覆盖的项用全局设置。"

    static func matches(_ field: CustomOverrideField, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [field.label, field.key, field.description ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }

    static func availableFields(_ fields: [CustomOverrideField], excluding keys: Set<String>,
                                query: String = "") -> [CustomOverrideField] {
        fields.filter { !keys.contains($0.key) && matches($0, query: query) }
    }

    /// Returns whether the last *unfiltered* candidate was selected. Search
    /// results must not decide dismissal, and a stale/duplicate tap is a no-op.
    static func select(_ field: CustomOverrideField, from fields: [CustomOverrideField],
                       keys: inout Set<String>) -> Bool {
        let remaining = availableFields(fields, excluding: keys)
        guard let candidate = remaining.first(where: { $0.key == field.key }) else { return false }
        let isLastKey = remaining.count == 1
        candidate.value.wrappedValue = candidate.defaultValue
        keys.insert(candidate.key)
        return isLastKey
    }
}

struct CustomProfileOverrideListView: View {
    let title: String
    @Binding var keys: Set<String>
    var fields: [CustomOverrideField]
    var presentation: CustomOverrideListPresentation = .standard

    @State private var showAddSheet = false
    @State private var showQuickEdit = false

    private var enabledFields: [CustomOverrideField] {
        fields.filter { keys.contains($0.key) }
    }

    private var remainingFields: [CustomOverrideField] {
        fields.filter { !keys.contains($0.key) }
    }

    var body: some View {
        Group {
            if presentation == .dns {
                dnsPage
            } else {
                standardList
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .concordNativeNavigationChrome()
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
            if presentation == .standard {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(.label))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .disabled(remainingFields.isEmpty)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showQuickEdit = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                        .background(presentation == .dns ? ConcordTheme.cardBackground : Color.clear, in: Circle())
                }
                .buttonStyle(UpstreamSwellTintButtonStyle())
            }
        }
        .sheet(isPresented: $showAddSheet) {
            if presentation == .dns {
                CustomProfileDnsAddSheet(remaining: remainingFields) { field in
                    if CustomProfileDnsPresentation.select(field, from: fields, keys: &keys) {
                        showAddSheet = false
                    }
                }
                .formSheetChrome()
                .presentationBackground(ConcordTheme.pageBackground)
            } else {
                CustomOverrideAddSheet(remaining: remainingFields) { field in
                    field.value.wrappedValue = field.defaultValue
                    keys.insert(field.key)
                    if remainingFields.count <= 1 {
                        // Upstream removeOnSelect: the sheet closes when
                        // the last item is picked.
                        showAddSheet = false
                    }
                }
            }
        }
        .sheet(isPresented: $showQuickEdit) {
            CustomOverrideQuickEditSheet(title: title, keys: $keys, fields: fields)
        }
    }

    // Only the explicit DNS policy opts into this presentation. NTP/sniffer
    // keep the original List, toolbar and add-sheet implementation below.
    private var dnsPage: some View {
        ZStack {
            ConcordTheme.pageBackground.ignoresSafeArea()
            if enabledFields.isEmpty {
                DnsEmptyState(title: "暂无设置项", description: CustomProfileDnsPresentation.description) {
                    dnsAddButton
                }
                .accessibilityIdentifier("profileDns.emptyState")
            } else {
                dnsList
            }
        }
        .font(.body)
    }

    private var dnsAddButton: some View {
        DnsAddButton(title: "添加设置项") { showAddSheet = true }
            .accessibilityIdentifier("profileDns.addSetting")
    }

    private var dnsList: some View {
        List {
            ForEach(enabledFields) { field in
                fieldRow(field)
            }
            .onDelete { offsets in
                for index in offsets {
                    keys.remove(enabledFields[index].key)
                }
            }
            if !remainingFields.isEmpty {
                Section {
                    dnsAddButton.frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section {
                Text(CustomProfileDnsPresentation.description)
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
    }

    private var standardList: some View {
        List {
            if enabledFields.isEmpty {
                ContentUnavailableView("暂无设置项", systemImage: "square.stack",
                                       description: Text("点下面的「添加设置项」启用一项。"))
                    .listRowBackground(Color.clear)
            }
            ForEach(enabledFields) { field in
                fieldRow(field)
            }
            .onDelete { offsets in
                for index in offsets {
                    keys.remove(enabledFields[index].key)
                }
            }
            if !remainingFields.isEmpty {
                Button {
                    showAddSheet = true
                } label: {
                    Label("添加设置项", systemImage: "plus")
                }
                .buttonStyle(UpstreamSwellButtonStyle(longestSide: 120))
            }
            Section {
                Text("覆盖只对该配置生效；没有覆盖的项用全局设置。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func fieldRow(_ field: CustomOverrideField) -> some View {
        switch field.kind {
        case .bool:
            Toggle(field.label, isOn: Binding(
                get: {
                    if case .bool(let value) = field.value.wrappedValue { return value }
                    return false
                },
                set: { field.value.wrappedValue = .bool($0) }
            ))
        case .int:
            CustomOverrideTextRow(field: field, keyboard: .numberPad) { text in
                Int(text)
            } display: { value in
                if case .int(let v) = value { return "\(v)" }
                return ""
            } apply: { int in
                field.value.wrappedValue = .int(int ?? 0)
            }
        case .text:
            CustomOverrideTextRow(field: field, keyboard: .default) { $0 } display: { value in
                if case .text(let v) = value { return v }
                return ""
            } apply: { text in
                field.value.wrappedValue = .text(text ?? "")
            }
        case .options:
            CustomOverrideOptionsRow(field: field)
        case .stringList:
            NavigationLink {
                CustomOverrideListEditor(title: field.label, value: Binding(
                    get: {
                        if case .list(let v) = field.value.wrappedValue { return v }
                        return []
                    },
                    set: { field.value.wrappedValue = .list($0) }
                ))
            } label: {
                HStack {
                    Text(field.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(listSummary(field.value.wrappedValue))
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                }
            }
        case .stringMap:
            NavigationLink {
                CustomOverrideMapEditor(title: field.label, value: Binding(
                    get: {
                        if case .map(let v) = field.value.wrappedValue { return v }
                        return [:]
                    },
                    set: { field.value.wrappedValue = .map($0) }
                ))
            } label: {
                HStack {
                    Text(field.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(mapSummary(field.value.wrappedValue))
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                }
            }
        case .sniff:
            NavigationLink {
                CustomSniffProtocolView(title: field.label, value: Binding(
                    get: {
                        if case .sniff(let v) = field.value.wrappedValue { return v }
                        return CustomProfileSniffProtocol()
                    },
                    set: { field.value.wrappedValue = .sniff($0) }
                ))
            } label: {
                HStack {
                    Text(field.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(sniffSummary(field.value.wrappedValue))
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                }
            }
        }
    }

    private func listSummary(_ value: CustomOverrideValue) -> String {
        guard case .list(let items) = value else { return "" }
        if items.isEmpty { return "空" }
        if items.count == 1 { return items[0] }
        return "\(items[0]) 等 \(items.count) 项"
    }

    private func mapSummary(_ value: CustomOverrideValue) -> String {
        guard case .map(let dict) = value else { return "" }
        if dict.isEmpty { return "空" }
        if dict.count == 1, let first = dict.first { return "\(first.key): \(first.value)" }
        return "\(dict.count) 项"
    }

    private func sniffSummary(_ value: CustomOverrideValue) -> String {
        guard case .sniff(let proto) = value else { return "" }
        if proto.ports.isEmpty { return "默认端口" }
        return proto.ports.joined(separator: ", ")
    }

    /// Flatten a parsed YAML mapping into dotted keys
    /// ("fallback-filter.geoip", "sniff.HTTP"), mirroring
    /// OverrideView.flattenOverrideKeys.
    static func flatten(_ dict: [String: JSONValue], prefix: String = "") -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (key, value) in dict {
            let full = prefix.isEmpty ? key : "\(prefix).\(key)"
            if case .object(let nested) = value,
               (key == "fallback-filter" || key == "sniff") {
                for (inner, innerValue) in flatten(nested, prefix: full) {
                    out[inner] = innerValue
                }
            } else {
                out[full] = value
            }
        }
        return out
    }
}

// MARK: - Override editor sub-views

/// Text / number row with a local draft (typed without saving on
/// every keystroke; committed on submit).
private struct CustomOverrideTextRow<Value>: View {
    let field: CustomOverrideField
    let keyboard: UIKeyboardType
    let parse: (String) -> Value?
    let display: (CustomOverrideValue) -> String
    let apply: (Value?) -> Void
    @State private var draft: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(field.label).foregroundStyle(Color(.label))
            Spacer()
            TextField("选填", text: $draft)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
                .foregroundStyle(Color(.label))
                .focused($focused)
                .onSubmit { apply(parse(draft)) }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { apply(parse(draft)) }
                }
        }
        .onAppear { draft = display(field.value.wrappedValue) }
        .onChange(of: field.value.wrappedValue) { _, newValue in
            // Keep the draft in sync when the value changes from
            // elsewhere (add sheet / quick edit) — but not while
            // the user is typing in it.
            if !focused { draft = display(newValue) }
        }
    }
}

private struct CustomOverrideOptionsRow: View {
    let field: CustomOverrideField
    @State private var showPicker = false

    var body: some View {
        Button { showPicker = true } label: {
            HStack {
                Text(field.label).foregroundStyle(Color(.label))
                Spacer()
                Text(currentText())
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                List {
                    ForEach(field.options ?? [], id: \.self) { option in
                        Button {
                            field.value.wrappedValue = .text(option)
                            showPicker = false
                        } label: {
                            HStack {
                                Text(option).foregroundStyle(Color(.label))
                                Spacer()
                                if currentText() == option {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(ConcordTheme.accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .navigationTitle(field.label)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showPicker = false }
                            .buttonStyle(UpstreamTintButtonStyle())
                    }
                }
            }
            .formSheetChrome()
        }
    }

    private func currentText() -> String {
        if case .text(let value) = field.value.wrappedValue { return value }
        return ""
    }
}

/// DNS-only add panel: read-only candidates/search until an explicit row tap.
/// Unlike the global add panel, this receives all 31 profile-bound fields.
private struct CustomProfileDnsAddSheet: View {
    let remaining: [CustomOverrideField]
    let onSelect: (CustomOverrideField) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var visibleFields: [CustomOverrideField] {
        CustomProfileDnsPresentation.availableFields(remaining, excluding: [], query: searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("添加设置项")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "关闭") {
                        dismiss()
                    }
                    .accessibilityIdentifier("profileDns.closeAddSheet")
                    Spacer()
                }
            }
            .frame(minHeight: 48)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if visibleFields.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.top, 24)
                    } else {
                        UpstreamCardSection(header: nil) {
                            ForEach(Array(visibleFields.enumerated()), id: \.element.key) { index, field in
                                if index > 0 { UpstreamDivider(leading: 16) }
                                Button {
                                    onSelect(field)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(field.label).foregroundStyle(Color(.label))
                                        if let description = field.description {
                                            Text(description)
                                                .font(.subheadline)
                                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, field.description == nil ? 0 : 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                                .accessibilityIdentifier("profileDns.add.\(field.key)")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .font(.body)
        .background(ConcordTheme.pageBackground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DockedSearchBar(text: $searchText)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(ConcordTheme.pageBackground.opacity(0.95))
        }
        .presentationContentInteraction(.resizes)
        .accessibilityIdentifier("profileDns.addSheet")
    }
}

private struct CustomOverrideAddSheet: View {
    let remaining: [CustomOverrideField]
    var onSelect: (CustomOverrideField) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(remaining) { field in
                    Button {
                        onSelect(field)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(field.label).foregroundStyle(Color(.label))
                            if let description = field.description {
                                Text(description)
                                    .font(.caption)
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                        }
                    }
                    .buttonStyle(.plain)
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

/// Quick edit: YAML text for this section only. Unknown keys or
/// mistyped values are rejected with an error and the old values
/// are kept (same rule as OverrideYamlQuickEditSheet).
private struct CustomOverrideQuickEditSheet: View {
    let title: String
    @Binding var keys: Set<String>
    var fields: [CustomOverrideField]

    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var error: String?

    private var initialText: String {
        let pairs: [(String, CustomProfileYamlValue)] = fields
            .filter { keys.contains($0.key) }
            .map { ($0.key, $0.value.wrappedValue.yamlValue()) }
        guard !pairs.isEmpty else { return "# 暂无设置项\n" }
        // Dotted keys render nested (fallback-filter: / sniff:)
        // so the text reads like the real config section.
        return CustomProfileOverrideListView.nestYAML(pairs: pairs)
    }

    var body: some View {
        NavigationStack {
            ReferenceTextEditorSurface(text: $draft, title: "\(title) YAML",
                                       onBack: { dismiss() }, onSave: save) {
                VStack(alignment: .leading, spacing: 8) {
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    Text("只接受\(title)的已知设置项；未知项或类型不对会报错并保留原文本。留空会清空该分组的覆盖。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { draft = initialText }
        }
        .formSheetChrome()
    }

    private func save() {
        do {
            let doc = try YamlParser.parse(draft)
            let top: [String: JSONValue]
            switch doc {
            case .null: top = [:]
            case .object(let dict): top = dict
            default: throw YamlParserError(line: nil, message: "顶层必须是映射（key: value 形式）")
            }
            let flat = CustomProfileOverrideListView.flatten(top)
            var newKeys = Set<String>()
            for (key, json) in flat {
                guard let field = fields.first(where: { $0.key == key }) else {
                    error = "未知设置项「\(key)」"
                    return
                }
                guard let parsed = CustomOverrideValue.fromJSON(json, kind: field.kind) else {
                    error = "「\(field.label)」的类型不对"
                    return
                }
                field.value.wrappedValue = parsed
                newKeys.insert(key)
            }
            keys = newKeys
            dismiss()
        } catch let caught {
            error = caught.localizedDescription
        }
    }
}

extension CustomProfileOverrideListView {
    /// Render dotted-key pairs as nested YAML text
    /// (fallback-filter.geoip -> fallback-filter:\n  geoip: …;
    /// sniff.HTTP -> sniff:\n  HTTP: …).
    static func nestYAML(pairs: [(String, CustomProfileYamlValue)]) -> String {
        var nested: [(String, CustomProfileYamlValue)] = []
        var groups: [String: [(String, CustomProfileYamlValue)]] = [:]
        var order: [String] = []
        for (key, value) in pairs {
            let parts = key.split(separator: ".", maxSplits: 1).map(String.init)
            if parts.count == 2, (parts[0] == "fallback-filter" || parts[0] == "sniff") {
                if groups[parts[0]] == nil { order.append(parts[0]) }
                groups[parts[0], default: []].append((parts[1], value))
            } else {
                nested.append((key, value))
            }
        }
        var out: [(String, CustomProfileYamlValue)] = nested
        for group in order {
            out.append((group, .map(groups[group] ?? [])))
        }
        return CustomProfileYamlValue.map(out).lines(indent: 0).joined(separator: "\n") + "\n"
    }
}

/// One-per-line string list editor (nameservers, filters, …).
struct CustomOverrideListEditor: View {
    let title: String
    @Binding var value: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""

    var body: some View {
        ReferenceTextEditorSurface(text: $draft, title: title, onBack: { dismiss() }, onSave: {
            value = draft.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            dismiss()
        }) {
            Text("每行一项。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { draft = value.joined(separator: "\n") + (value.isEmpty ? "" : "\n") }
    }
}

/// key=value lines editor (nameserver-policy, …).
struct CustomOverrideMapEditor: View {
    let title: String
    @Binding var value: [String: String]
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var error: String?

    var body: some View {
        ReferenceTextEditorSurface(text: $draft, title: title, onBack: { dismiss() }, onSave: save) {
            VStack(alignment: .leading, spacing: 8) {
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Text("每行一项，key=value 形式。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            draft = value.sorted(by: { $0.key < $1.key })
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: "\n")
            if !draft.isEmpty { draft += "\n" }
        }
    }

    private func save() {
        var out: [String: String] = [:]
        for rawLine in draft.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let equals = line.firstIndex(of: "=") else {
                error = "「\(line)」不是 key=value 形式"
                return
            }
            let key = String(line[..<equals]).trimmingCharacters(in: .whitespaces)
            let val = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                error = "「\(line)」的 key 为空"
                return
            }
            out[key] = val
        }
        value = out
        dismiss()
    }
}

/// One protocol's sniff config (sniffer.dart:218-266): ports +
/// override-destination. The destination is tri-state — 未设置
/// (inherit the section's) / 开启 / 关闭 — because nil and false
/// mean different things here.
struct CustomSniffProtocolView: View {
    let title: String
    @Binding var value: CustomProfileSniffProtocol

    var body: some View {
        Form {
            Section("端口") {
                NavigationLink {
                    CustomOverrideListEditor(title: "端口", value: $value.ports)
                } label: {
                    HStack {
                        Text("端口").foregroundStyle(Color(.label))
                        Spacer()
                        Text(value.ports.isEmpty ? "默认端口" : value.ports.joined(separator: ", "))
                            .foregroundStyle(Color(.label))
                            .lineLimit(1)
                    }
                }
            }
            Section("覆盖目标地址") {
                Picker("覆盖目标地址", selection: Binding(
                    get: {
                        switch value.overrideDestination {
                        case nil: return 0
                        case true: return 1
                        case false: return 2
                        }
                    },
                    set: { index in
                        switch index {
                        case 1: value.overrideDestination = true
                        case 2: value.overrideDestination = false
                        default: value.overrideDestination = nil
                        }
                    }
                )) {
                    Text("未设置").tag(0)
                    Text("开启").tag(1)
                    Text("关闭").tag(2)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Text("留空端口表示使用该协议的标准端口。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .concordNativeNavigationChrome()
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
        }
    }
}
