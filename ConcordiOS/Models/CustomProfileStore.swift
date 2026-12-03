import Foundation
import Combine

// MARK: - Custom profile store (v0.2.247, Package A)
//
// The store for upstream-shaped custom profiles (CustomProfile).
// Persisted in the App Group container as `custom-profiles.json`
// — a NEW file. It never reads or writes `custom-subscriptions.json`
// (the old system's file; the migration converter reads that one
// once, see CustomProfileMigration).
//
// How a custom profile becomes a running config (no baking):
//   1. The editor (Package C) mutates a CustomProfile through the
//      CRUD below; the store autosaves on every change.
//   2. buildConfigYAML(profile:localProxies:) renders ONE complete
//      Clash YAML: local proxies (+ dialer-proxy), only the
//      proxy/rule providers the groups/rules actually reference
//      (upstream injects only referenced providers), proxy-groups,
//      rules, sub-rules, and the dns/ntp/sniffer/tun override
//      sections for the keys the profile sets. Provider entries
//      name their source (`type: http` + url, or `type: file` +
//      absolute path) and the CORE fetches them at apply time.
//   3. Package B hands that YAML to the existing apply path
//      (ProfileStore: configValidate, then write the shared
//      config.yaml + configApply) and passes profile.selectedMap
//      as the selection and profile.exitTargets / scriptId the
//      way upstream's setup does. selectedMap / exitTargets /
//      scriptId are apply-time data — they are NOT YAML keys and
//      buildConfigYAML does not emit them.
//   4. The global patch (mixed-port, mode, log-level, …) and the
//      app-wide DNS/TUN overlays are applied by the existing
//      apply path exactly as for url/file profiles; the YAML
//      here carries only what belongs to the custom profile.
//
// PUBLIC API (what the editor agent / Package C uses):
//   CustomProfileStore.shared
//   .profiles: [CustomProfile]  (@Published, array order = list order)
//   .selectedProfileID: UUID?   (@Published, persisted)
//   .selectedProfile: CustomProfile?
//   .profile(id:) -> CustomProfile?
//   .addProfile(name:) -> CustomProfile
//   .renameProfile(_:to:) / .deleteProfile(_:) / .duplicateProfile(_:) -> CustomProfile?
//   .updateProfile(_:)           // replace + save (call after editing a copy)
//   .moveProfile(fromOffsets:toOffset:)
//   .addGroup(to:) -> CustomProfileGroup / .updateGroup(_:in:) / .deleteGroup(_:in:) / .duplicateGroup(_:in:) / .moveGroup(_:in:fromOffsets:toOffset:)
//   .groupUsers(_:in:) -> [String]   // names of groups/rules referencing a group (in-use delete confirm)
//   .addRule(to:) -> CustomProfileRule / .updateRule(_:in:) / .deleteRule(_:in:) / .duplicateRule(_:in:) / .moveRule(_:in:fromOffsets:toOffset:)
//   .addSubRule(to:) / .updateSubRule(_:in:) / .deleteSubRule(_:in:)
//   .addProxyProvider(to:) / .updateProxyProvider(_:in:) / .deleteProxyProvider(_:in:)   (same trio for rule providers)
//   .setDialer(proxy:dialer:in:) / .removeDialer(proxy:in:)   // dialer == nil/"" removes
//   .setDns(_:keys:in:) / .setNtp(_:keys:in:) / .setSniffer(_:keys:in:) / .setTun(_:keys:in:)
//       // set one override section + its key set; pass an empty key set to clear the section
//   .validate(_:) -> [CustomProfileIssue]
//   .buildConfigYAML(profile:localProxies:) throws -> String
//       // localProxies: [JSONValue] node definitions from CustomProxyStore;
//       // dialers are applied onto matching proxy entries by name.
//       // Throws CustomProfileBuildError on a referenced provider with no definition.
//   .defaultTestURL   // "https://www.gstatic.com/generate_204" (upstream defaultTestUrl)
//
// Cross-file assumptions (CI is the real gate — SwiftUI/Combine
// are unavailable on this Linux VM):
//   - ConfigStore.sharedFileURL(name:) / ConfigStore.appGroupID
//     exist (ConfigStore.swift) — the App Group container.
//   - JSONValue (.null/.bool/.int(Int64)/.double/.string/.array/
//     .object) exists (ConcordClient.swift) for localProxies.
//   - Package B adds `case custom = "自定义"` to ProfileKind in
//     ProfileStore.swift (this store does NOT reference
//     ProfileKind, so it compiles before that lands).

enum CustomProfileBuildError: Error, CustomStringConvertible, Equatable {
    /// A group `use:`s / a RULE-SET rule names a provider the
    /// profile does not define. Building a config that names a
    /// missing provider would make the core reject the whole
    /// config at apply time; fail here with the name instead.
    case missingProvider(name: String, usedBy: String)
    /// A RULE-SET rule has no provider name at all.
    case ruleSetWithoutProvider(ruleId: String)
    /// A provider entry has no source the core could read: a
    /// `file` provider with no path (linked file missing) or an
    /// `http` provider with no URL. Emitting the entry anyway
    /// would make the core reject the whole config at apply.
    case providerWithoutSource(name: String)

    var description: String {
        switch self {
        case .missingProvider(let name, let usedBy):
            return "提供方「\(name)」不存在（被「\(usedBy)」引用）：请先添加该提供方，或删除引用"
        case .ruleSetWithoutProvider:
            return "有一条 RULE-SET 规则没有填写规则集名称"
        case .providerWithoutSource(let name):
            return "提供方「\(name)」没有可用的来源（文件不存在或链接为空）：请重新关联或删除它"
        }
    }
}

final class CustomProfileStore: ObservableObject {
    static let shared = CustomProfileStore()

    /// Upstream default test URL (common/constant.dart:180).
    static let defaultTestURL = "https://www.gstatic.com/generate_204"

    @Published private(set) var profiles: [CustomProfile] = []
    @Published var selectedProfileID: UUID? {
        didSet { saveSelection() }
    }

    private let fileName = "custom-profiles.json"
    private let selectionKey = "ConcordiOS.customProfiles.selected.v1"

    var selectedProfile: CustomProfile? {
        guard let id = selectedProfileID else { return profiles.first }
        return profiles.first { $0.id == id } ?? profiles.first
    }

    func profile(id: UUID) -> CustomProfile? {
        profiles.first { $0.id == id }
    }

    init() {
        load()
        selectedProfileID = loadSelection()
        if selectedProfileID == nil { selectedProfileID = profiles.first?.id }
    }

    // MARK: - Persistence

    private var fileURL: URL? {
        ConfigStore.sharedFileURL(name: fileName)
    }

    private func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([CustomProfile].self, from: data) else { return }
        profiles = decoded
    }

    /// Save the whole list. Called after every mutation; also
    /// exposed so the migration can persist imported profiles.
    func save() {
        guard let url = fileURL else { return }
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func loadSelection() -> UUID? {
        guard let raw = UserDefaults.standard.string(forKey: selectionKey) else { return nil }
        return UUID(uuidString: raw)
    }

    private func saveSelection() {
        if let id = selectedProfileID {
            UserDefaults.standard.set(id.uuidString, forKey: selectionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: selectionKey)
        }
    }

    /// Replace the profile with the same id (or append it when it
    /// is new), stamp updatedAt, and save. The editor works on a
    /// copy and calls this once per edit — upstream autosaves on
    /// dispose the same way (custom.dart autoApplyProfile).
    func updateProfile(_ updated: CustomProfile) {
        var copy = updated
        copy.updatedAt = Date()
        if let index = profiles.firstIndex(where: { $0.id == copy.id }) {
            profiles[index] = copy
        } else {
            profiles.append(copy)
        }
        save()
    }

    /// Append a profile the caller built (migration path). The
    /// name is de-duplicated ("name 2", "name 3", …) the way
    /// upstream's optimizeLabel does, so an imported profile can
    /// never shadow an existing one.
    @discardableResult
    func appendProfile(_ profile: CustomProfile) -> CustomProfile {
        var copy = profile
        copy.name = uniqueName(copy.name.isEmpty ? "自定义配置" : copy.name, excluding: nil)
        profiles.append(copy)
        save()
        return copy
    }

    /// A name no other profile (except `excluding`) uses.
    func uniqueName(_ base: String, excluding: UUID?) -> String {
        let taken = Set(profiles.filter { $0.id != excluding }.map(\.name))
        guard taken.contains(base) else { return base }
        var i = 2
        while taken.contains("\(base) \(i)") { i += 1 }
        return "\(base) \(i)"
    }

    // MARK: - Profile CRUD

    @discardableResult
    func addProfile(name: String = "") -> CustomProfile {
        let label = name.trimmingCharacters(in: .whitespaces)
        let profile = CustomProfile(name: uniqueName(label.isEmpty ? "自定义配置" : label, excluding: nil))
        profiles.append(profile)
        selectedProfileID = profile.id
        save()
        return profile
    }

    func renameProfile(_ profile: CustomProfile, to name: String) {
        guard var copy = self.profile(id: profile.id) else { return }
        let label = name.trimmingCharacters(in: .whitespaces)
        copy.name = label.isEmpty ? copy.name : uniqueName(label, excluding: copy.id)
        updateProfile(copy)
    }

    func deleteProfile(_ profile: CustomProfile) {
        profiles.removeAll { $0.id == profile.id }
        if selectedProfileID == profile.id { selectedProfileID = profiles.first?.id }
        save()
    }

    @discardableResult
    func duplicateProfile(_ profile: CustomProfile) -> CustomProfile? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        copy.id = UUID()
        copy.name = uniqueName("\(profile.name) 副本", excluding: nil)
        copy.createdAt = Date()
        copy.updatedAt = Date()
        profiles.append(copy)
        save()
        return copy
    }

    func moveProfile(fromOffsets: IndexSet, toOffset: Int) {
        profiles.move(fromOffsets: fromOffsets, toOffset: toOffset)
        save()
    }

    // MARK: - Group CRUD (upstream groups.dart ListEditorPage)

    @discardableResult
    func addGroup(to profile: CustomProfile) -> CustomProfileGroup? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        let group = CustomProfileGroup(name: uniqueGroupName(in: copy))
        copy.groups.append(group)
        updateProfile(copy)
        return group
    }

    func updateGroup(_ group: CustomProfileGroup, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id),
              let index = copy.groups.firstIndex(where: { $0.id == group.id }) else { return }
        copy.groups[index] = group
        updateProfile(copy)
    }

    func deleteGroup(_ group: CustomProfileGroup, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.groups.removeAll { $0.id == group.id }
        updateProfile(copy)
    }

    @discardableResult
    func duplicateGroup(_ group: CustomProfileGroup, in profile: CustomProfile) -> CustomProfileGroup? {
        guard var copy = self.profile(id: profile.id),
              let source = copy.groups.first(where: { $0.id == group.id }) else { return nil }
        var clone = source
        clone.id = UUID().uuidString
        clone.name = uniqueGroupName(in: copy, base: "\(source.name) 副本")
        copy.groups.append(clone)
        updateProfile(copy)
        return clone
    }

    func moveGroup(_ profile: CustomProfile, fromOffsets: IndexSet, toOffset: Int) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.groups.move(fromOffsets: fromOffsets, toOffset: toOffset)
        updateProfile(copy)
    }

    private func uniqueGroupName(in profile: CustomProfile, base: String = "策略组") -> String {
        let taken = Set(profile.groups.map(\.name))
        guard taken.contains(base) else { return base }
        var i = 2
        while taken.contains("\(base) \(i)") { i += 1 }
        return "\(base) \(i)"
    }

    /// Names of groups / rules that reference `group` (members,
    /// rule targets, dialers) — the in-use delete confirm
    /// (upstream groups.dart:145-385) lists these before deleting.
    func groupUsers(_ group: CustomProfileGroup, in profile: CustomProfile) -> [String] {
        var users: [String] = []
        for other in profile.groups where other.id != group.id {
            if other.members.contains(group.name) { users.append("策略组「\(other.name)」的成员") }
        }
        for rule in profile.rules where rule.target == group.name {
            users.append("规则「\(rule.yamlLine)」的分流目标")
        }
        if profile.dialers.values.contains(group.name) {
            users.append("拨号代理经由「\(group.name)」")
        }
        return users
    }

    // MARK: - Rule CRUD (upstream rules.dart ListEditorPage)

    @discardableResult
    func addRule(to profile: CustomProfile) -> CustomProfileRule? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        let rule = CustomProfileRule()
        copy.rules.append(rule)
        updateProfile(copy)
        return rule
    }

    func updateRule(_ rule: CustomProfileRule, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id),
              let index = copy.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        copy.rules[index] = rule
        updateProfile(copy)
    }

    func deleteRule(_ rule: CustomProfileRule, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.rules.removeAll { $0.id == rule.id }
        updateProfile(copy)
    }

    @discardableResult
    func duplicateRule(_ rule: CustomProfileRule, in profile: CustomProfile) -> CustomProfileRule? {
        guard var copy = self.profile(id: profile.id),
              let source = copy.rules.first(where: { $0.id == rule.id }) else { return nil }
        var clone = source
        clone.id = UUID().uuidString
        copy.rules.append(clone)
        updateProfile(copy)
        return clone
    }

    func moveRule(_ profile: CustomProfile, fromOffsets: IndexSet, toOffset: Int) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.rules.move(fromOffsets: fromOffsets, toOffset: toOffset)
        updateProfile(copy)
    }

    // MARK: - Sub-rule CRUD

    @discardableResult
    func addSubRule(to profile: CustomProfile) -> CustomProfileSubRule? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        let sub = CustomProfileSubRule(name: "子规则")
        copy.subRules.append(sub)
        updateProfile(copy)
        return sub
    }

    func updateSubRule(_ subRule: CustomProfileSubRule, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id),
              let index = copy.subRules.firstIndex(where: { $0.id == subRule.id }) else { return }
        copy.subRules[index] = subRule
        updateProfile(copy)
    }

    func deleteSubRule(_ subRule: CustomProfileSubRule, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.subRules.removeAll { $0.id == subRule.id }
        updateProfile(copy)
    }

    // MARK: - Provider CRUD (upstream providers.dart derived view)

    @discardableResult
    func addProxyProvider(to profile: CustomProfile) -> CustomProfileProviderRef? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        let ref = CustomProfileProviderRef(name: "代理提供方")
        copy.proxyProviders.append(ref)
        updateProfile(copy)
        return ref
    }

    func updateProxyProvider(_ ref: CustomProfileProviderRef, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id),
              let index = copy.proxyProviders.firstIndex(where: { $0.id == ref.id }) else { return }
        copy.proxyProviders[index] = ref
        updateProfile(copy)
    }

    func deleteProxyProvider(_ ref: CustomProfileProviderRef, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.proxyProviders.removeAll { $0.id == ref.id }
        updateProfile(copy)
    }

    @discardableResult
    func addRuleProvider(to profile: CustomProfile) -> CustomProfileProviderRef? {
        guard var copy = self.profile(id: profile.id) else { return nil }
        let ref = CustomProfileProviderRef(name: "规则提供方")
        copy.ruleProviders.append(ref)
        updateProfile(copy)
        return ref
    }

    func updateRuleProvider(_ ref: CustomProfileProviderRef, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id),
              let index = copy.ruleProviders.firstIndex(where: { $0.id == ref.id }) else { return }
        copy.ruleProviders[index] = ref
        updateProfile(copy)
    }

    func deleteRuleProvider(_ ref: CustomProfileProviderRef, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.ruleProviders.removeAll { $0.id == ref.id }
        updateProfile(copy)
    }

    // MARK: - Dialers (upstream dialers.dart: proxy name -> dialer)

    /// Set the dialer for `proxy` (a local node or group name).
    /// An empty / nil dialer removes the entry. Loop detection
    /// lives in CustomProfile.validate() (upstream dialerLoopsOf).
    func setDialer(proxy: String, dialer: String?, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id), !proxy.isEmpty else { return }
        if let dialer, !dialer.isEmpty {
            copy.dialers[proxy] = dialer
        } else {
            copy.dialers.removeValue(forKey: proxy)
        }
        updateProfile(copy)
    }

    func removeDialer(proxy: String, in profile: CustomProfile) {
        setDialer(proxy: proxy, dialer: nil, in: profile)
    }

    // MARK: - Overrides (upstream DnsView.profile / NtpView /
    // SnifferView / TunView per profile)

    /// Set one override section + its key set. Pass an empty key
    /// set to clear the section (upstream removes the row when
    /// its key leaves the set). Only keys in the set are emitted
    /// by buildConfigYAML.
    func setDns(_ dns: CustomProfileDns, keys: Set<CustomProfileDnsKey>, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.overrides.dns = dns
        copy.overrides.dnsKeys = keys
        updateProfile(copy)
    }

    func setNtp(_ ntp: CustomProfileNtp, keys: Set<CustomProfileNtpKey>, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.overrides.ntp = ntp
        copy.overrides.ntpKeys = keys
        updateProfile(copy)
    }

    func setSniffer(_ sniffer: CustomProfileSniffer, keys: Set<CustomProfileSnifferKey>, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.overrides.sniffer = sniffer
        copy.overrides.snifferKeys = keys
        updateProfile(copy)
    }

    func setTun(_ tun: CustomProfileTun, keys: Set<CustomProfileTunKey>, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id) else { return }
        copy.overrides.tun = tun
        copy.overrides.tunKeys = keys
        updateProfile(copy)
    }

    // MARK: - Validation

    func validate(_ profile: CustomProfile) -> [CustomProfileIssue] {
        profile.validate()
    }
}

// MARK: - Build (render a custom profile into a complete Clash YAML)

extension CustomProfileStore {
    /// Render `profile` into a complete Clash YAML for the core.
    ///
    /// NO BAKING: nothing is merged into a host profile and no
    /// marker block is written. The YAML is self-contained:
    ///   proxies:        local nodes (`localProxies`, from
    ///                   CustomProxyStore) with `dialer-proxy:`
    ///                   applied from profile.dialers by name
    ///   proxy-providers: ONLY the providers a group `use:`s
    ///                   (upstream injects only referenced ones)
    ///   rule-providers:  ONLY the providers a RULE-SET rule names
    ///   proxy-groups:    every group, upstream `definition` order
    ///   rules:           every rule, in order
    ///   sub-rules:       every named sub-rule list
    ///   dns/ntp/sniffer/tun: only the override keys the profile
    ///                   sets (empty sections are omitted)
    ///
    /// Provider entries name their source and the core fetches
    /// them: `type: http` + url, or `type: file` + the absolute
    /// path of the linked URL profile (`linkedProfileId`, under
    /// App Group `profiles/<id>.yaml` — upstream's injection) or
    /// the ClashProvider content file / a stored path.
    ///
    /// NOT emitted (apply-time data, Package B passes them to the
    /// existing apply path): selectedMap (core selection),
    /// exitTargets, scriptId. The global patch (mixed-port, mode,
    /// log-level, …) and app-wide DNS/TUN overlays are also NOT
    /// emitted here — the apply path adds them exactly as it does
    /// for url/file profiles.
    ///
    /// Throws CustomProfileBuildError when a referenced provider
    /// has no definition, or a RULE-SET rule names no provider.
    /// Callers must still run the core's configValidate on the
    /// result before applying (the local validate() above only
    /// catches the structural issues upstream's issue provider
    /// catches).
    func buildConfigYAML(profile: CustomProfile, localProxies: [JSONValue] = []) throws -> String {
        var lines: [String] = []
        lines.append("# 自定义配置「\(profile.name)」")
        lines.append("# 由 FlClash-iOS 生成（上游自定义配置形状）；提供方由核心直接拉取，不经过烘焙。")
        lines.append("")

        // --- proxies (local nodes; dialers applied by name) ---
        // Duplicate names would make the core reject the whole
        // config, so the first occurrence wins and later ones are
        // dropped (same rule as DefaultConfig.uniquifiedNames,
        // minus the rename — a custom profile must not silently
        // rename a node a group selects by name).
        var seenProxyNames = Set<String>()
        var proxyValues: [CustomProfileYamlValue] = []
        for proxy in localProxies {
            guard let value = jsonValueToYaml(proxy, dialerForName: profile.dialers),
                  case .object(let dict) = proxy,
                  let nameValue = dict["name"], case .string(let name) = nameValue,
                  seenProxyNames.insert(name).inserted else { continue }
            proxyValues.append(value)
        }
        if !proxyValues.isEmpty {
            lines.append("proxies:")
            lines.append(contentsOf: CustomProfileYamlValue.list(proxyValues).lines(indent: 2))
            lines.append("")
        }

        // --- proxy-providers (referenced only) ---
        let usedProxyNames = profile.referencedProxyProviders
        if !usedProxyNames.isEmpty {
            var entries: [(String, CustomProfileYamlValue)] = []
            for name in usedProxyNames.sorted() {
                guard let ref = profile.proxyProviders.first(where: { $0.name == name }) else {
                    throw CustomProfileBuildError.missingProvider(name: name, usedBy: "策略组")
                }
                let resolvedPath = resolvedFilePath(forProxyProvider: ref)
                guard ref.hasReadableSource(resolvedPath: resolvedPath) else {
                    throw CustomProfileBuildError.providerWithoutSource(name: name)
                }
                entries.append((name, .map(ref.definitionPairs(
                    isRuleProvider: false,
                    resolvedPath: resolvedPath,
                    defaultTestURL: Self.defaultTestURL))))
            }
            lines.append("proxy-providers:")
            lines.append(contentsOf: CustomProfileYamlValue.map(entries).lines(indent: 2))
            lines.append("")
        }

        // --- rule-providers (referenced only) ---
        let usedRuleNames = profile.referencedRuleProviders
        if !usedRuleNames.isEmpty {
            var entries: [(String, CustomProfileYamlValue)] = []
            for name in usedRuleNames.sorted() {
                guard let ref = profile.ruleProviders.first(where: { $0.name == name }) else {
                    throw CustomProfileBuildError.missingProvider(name: name, usedBy: "RULE-SET 规则")
                }
                let resolvedPath = resolvedFilePath(forRuleProvider: ref)
                guard ref.hasReadableSource(resolvedPath: resolvedPath) else {
                    throw CustomProfileBuildError.providerWithoutSource(name: name)
                }
                entries.append((name, .map(ref.definitionPairs(
                    isRuleProvider: true,
                    resolvedPath: resolvedPath,
                    defaultTestURL: Self.defaultTestURL))))
            }
            lines.append("rule-providers:")
            lines.append(contentsOf: CustomProfileYamlValue.map(entries).lines(indent: 2))
            lines.append("")
        }

        // --- proxy-groups ---
        if !profile.groups.isEmpty {
            lines.append("proxy-groups:")
            let groupValues = profile.groups.map { CustomProfileYamlValue.map($0.definitionPairs()) }
            lines.append(contentsOf: CustomProfileYamlValue.list(groupValues).lines(indent: 2))
            lines.append("")
        }

        // --- rules ---
        if !profile.rules.isEmpty {
            for rule in profile.rules where rule.action == .ruleSet && (rule.ruleProvider ?? "").isEmpty {
                throw CustomProfileBuildError.ruleSetWithoutProvider(ruleId: rule.id)
            }
            lines.append("rules:")
            for rule in profile.rules {
                lines.append("  - \(rule.yamlLine)")
            }
            lines.append("")
        }

        // --- sub-rules ---
        if !profile.subRules.isEmpty {
            lines.append("sub-rules:")
            for sub in profile.subRules {
                if sub.yamlLines.isEmpty {
                    lines.append("  \(CustomProfileYamlValue.quote(sub.name)): []")
                } else {
                    lines.append("  \(CustomProfileYamlValue.quote(sub.name)):")
                    for line in sub.yamlLines {
                        lines.append("    - \(line)")
                    }
                }
            }
            lines.append("")
        }

        // --- overrides (only the keys the profile sets) ---
        let dnsPairs = profile.overrides.dns.yamlPairs(for: profile.overrides.dnsKeys)
        if !dnsPairs.isEmpty {
            lines.append("dns:")
            lines.append(contentsOf: CustomProfileYamlValue.map(dnsPairs).lines(indent: 2))
            lines.append("")
        }
        let ntpPairs = profile.overrides.ntp.yamlPairs(for: profile.overrides.ntpKeys)
        if !ntpPairs.isEmpty {
            lines.append("ntp:")
            lines.append(contentsOf: CustomProfileYamlValue.map(ntpPairs).lines(indent: 2))
            lines.append("")
        }
        let snifferPairs = profile.overrides.sniffer.yamlPairs(for: profile.overrides.snifferKeys)
        if !snifferPairs.isEmpty {
            lines.append("sniffer:")
            lines.append(contentsOf: CustomProfileYamlValue.map(snifferPairs).lines(indent: 2))
            lines.append("")
        }
        let tunPairs = profile.overrides.tun.yamlPairs(for: profile.overrides.tunKeys)
        if !tunPairs.isEmpty {
            lines.append("tun:")
            lines.append(contentsOf: CustomProfileYamlValue.map(tunPairs).lines(indent: 2))
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    /// Absolute path of the file a linked proxy provider reads:
    /// the URL profile's YAML in the App Group (upstream's
    /// injection: `type: file`, path = the provider profile's
    /// file). Nil when the reference carries its own path / URL,
    /// or when the linked profile's file does not exist on disk
    /// (then buildConfigYAML throws providerWithoutSource
    /// instead of emitting a dead `type: file` entry).
    private func resolvedFilePath(forProxyProvider ref: CustomProfileProviderRef) -> String? {
        guard let id = ref.linkedProfileId,
              let url = ConfigStore.sharedFileURL(name: "profiles/\(id.uuidString).yaml"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url.path
    }

    /// Absolute path for a linked rule provider. The ClashProvider
    /// content file lives under the App Group; Package B/C wires
    /// the exact lookup (ClashProviderStore) — until then a ref
    /// with only a linkedClashProviderId and no stored path
    /// resolves to nil and the entry falls back to its stored
    /// `path` / `url`. See APPLY-LOG-model.md open items.
    private func resolvedFilePath(forRuleProvider ref: CustomProfileProviderRef) -> String? {
        // No ClashProviderStore lookup here on purpose: this file
        // must stay compilable without that store's API, and the
        // migration writes an explicit `path` for every converted
        // rule provider (see CustomProfileMigration).
        return nil
    }

    /// One local proxy definition (JSONValue) as a YAML list item,
    /// with `dialer-proxy:` applied when profile.dialers names
    /// this proxy. Returns nil for a definition without a name
    /// (it cannot be selected or dialed, so it must not reach
    /// the core). De-duplication by name happens in
    /// buildConfigYAML, not here.
    private func jsonValueToYaml(_ value: JSONValue, dialerForName dialers: [String: String]) -> CustomProfileYamlValue? {
        guard case .object(var dict) = value,
              let nameValue = dict["name"], case .string(let name) = nameValue,
              !name.isEmpty else { return nil }
        if let dialer = dialers[name], !dialer.isEmpty {
            dict["dialer-proxy"] = .string(dialer)
        }
        return .map(yamlMapItems(from: dict, firstKey: "name"))
    }

    /// JSONValue -> YAML value, with mapping keys sorted (name
    /// first). Nested maps / arrays recurse; numbers stay numbers.
    private func yamlMapItems(from dict: [String: JSONValue], firstKey: String?) -> [(String, CustomProfileYamlValue)] {
        var keys = dict.keys.sorted()
        if let firstKey, let index = keys.firstIndex(of: firstKey) {
            keys.remove(at: index)
            keys.insert(firstKey, at: 0)
        }
        return keys.compactMap { key -> (String, CustomProfileYamlValue)? in
            guard let value = dict[key], let yaml = yamlValue(from: value) else { return nil }
            return (key, yaml)
        }
    }

    private func yamlValue(from value: JSONValue) -> CustomProfileYamlValue? {
        switch value {
        case .null: return nil
        case .bool(let value): return .bool(value)
        case .int(let value): return .int64(value)
        case .double(let value): return .double(value)
        case .string(let value): return .string(value)
        case .array(let items):
            return .list(items.compactMap { yamlValue(from: $0) })
        case .object(let dict):
            return .map(yamlMapItems(from: dict, firstKey: nil))
        }
    }
}
