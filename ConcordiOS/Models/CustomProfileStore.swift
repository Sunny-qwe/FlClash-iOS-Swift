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
//      as the selection and profile.scriptId the way upstream's
//      setup does. selectedMap / scriptId are apply-time data —
//      they are NOT YAML keys and buildConfigYAML does not emit
//      them. exitTargets ARE consumed here, client-side like
//      upstream (ExitTargetResolver below): a rule with
//      customExit has its target replaced by the resolved
//      outbound while the YAML is rendered; the stored rule
//      keeps its exit name. Empty exitTargets = no rewrite.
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

// MARK: - Exit-target resolution (S-N8)
//
// Client-side, upstream lib/common/task.dart exitTargetResolver
// (lines 111-129) + makeRealProfileTask (lines 400-430),
// mirrored verbatim. The core at pin 9c417da has NO
// exit-targets channel (ConfigApplyParams = profile / overlay /
// selection / options / host only, api.json), so — exactly like
// upstream — the app resolves exits while building the config:
//
//   exitTargets: [exit name: real target], stored per profile
//     (CustomProfile.exitTargets; url/file profiles keep theirs
//     on Profile.exitTargets). An "exit" is the placeholder
//     target of a rule with customExit (upstream Rule.customExit,
//     set by the rule form's "Custom exit" target) or a policy
//     name an enabled MITM module's rules name.
//   resolve(exit): the mapped target when it is usable (a
//     built-in target or an outbound of the built config); else
//     the exit itself when it already names an outbound;
//     else the fallback (the profile's last MATCH target),
//     else DIRECT. An unmapped exit NEVER stays dangling and
//     NEVER fails the build — it falls back, exactly as
//     upstream. The Exits UI flags such a mapping at edit time
//     instead (validate() below).
//   Rewritten pieces: (a) custom-profile rules with customExit,
//     in buildConfigYAML below (the `rules:` key comes from the
//     profile, so the rewrite survives config.apply); (b) global
//     added rules, via resolvedAddedRuleLine — the bake site is
//     the extension's overlayRules() (PacketTunnelProvider),
//     which reads them from exit-targets.json (written by
//     ProfileStore.refreshExitTargetsFile); (c) mitm.module-policy,
//     via resolvedModulePolicy — same file, mergedMitmOverlay().
//     (b) and (c) are NOT wired in this file: see
//     ProfileStore.refreshExitTargetsFile for the file contract
//     and the v0.2.249 report for the exact extension follow-up.
//
// No-op rule: every rewrite here is gated on the map being
// non-empty (buildConfigYAML skips resolution entirely when
// exitTargets is empty), so existing configs byte-identical
// until the user maps an exit.
enum ExitTargetResolver {
    /// Built-in rule targets (upstream RuleTarget.ruleTargets:
    /// DIRECT / REJECT / REJECT-DROP / PASS / PASS-RULE /
    /// COMPATIBLE / GLOBAL) plus the REJECT-* variants Swift
    /// already validates as rule targets
    /// (CustomProfileGroup.reservedTargets14) — a mapped target
    /// naming one of these is usable, same as upstream.
    static let builtinTargets: Set<String> = Set(CustomProfileGroup.reservedTargets14)

    /// Upstream usable(): a built-in target, or an outbound
    /// (proxy / proxy-group name) of the built config.
    static func isUsable(_ target: String?, outboundNames: Set<String>) -> Bool {
        guard let target, !target.isEmpty else { return false }
        return builtinTargets.contains(target) || outboundNames.contains(target)
    }

    /// Upstream exitTargetResolver, verbatim: mapped-when-usable,
    /// else the exit itself when it names an outbound, else the
    /// MATCH fallback, else DIRECT. The fallback is returned
    /// as-is (upstream does not usability-check it either).
    static func resolve(_ exit: String, targets: [String: String],
                        outboundNames: Set<String>, fallback: String?) -> String {
        if let mapped = targets[exit], isUsable(mapped, outboundNames: outboundNames) {
            return mapped
        }
        if outboundNames.contains(exit) { return exit }
        return fallback ?? "DIRECT"
    }

    /// Upstream lastMatchTarget: the target of the last MATCH
    /// rule (top-level rules only, in order), or nil when there
    /// is none. The raw target is returned as-is — upstream
    /// parses the raw rule lines the same way.
    static func matchTarget(of rules: [CustomProfileRule]) -> String? {
        for rule in rules.reversed() where rule.action == .match {
            let target = rule.target.trimmingCharacters(in: .whitespaces)
            if !target.isEmpty { return target }
        }
        return nil
    }

    /// The outbound names of a custom profile's built config
    /// (upstream outboundNamesOf(rawConfig)): its group names
    /// plus its local proxy names. Provider-supplied node names
    /// are not known offline — upstream's rawConfig path has the
    /// same limit (its core-side _outboundNamesOf covers only
    /// non-custom profiles).
    static func outboundNames(of profile: CustomProfile, localProxyNames: Set<String>) -> Set<String> {
        Set(profile.groups.map(\.name)).union(localProxyNames)
    }

    // MARK: Raw added-rule lines (global added rules)

    /// Quote-aware comma split (the core's QUOTED_PAYLOAD:
    /// URL-REGEX / USER-AGENT payloads may hold commas inside
    /// double quotes). Mirrors AddedRulesStore.quotedParts,
    /// which is private there.
    static func splitRuleLine(_ line: String) -> [String] {
        var parts: [String] = []
        var quoted = false
        var start = line.startIndex
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == "\"" {
                quoted.toggle()
            } else if c == "," && !quoted {
                parts.append(String(line[start..<i]).trimmingCharacters(in: .whitespaces))
                start = line.index(after: i)
            }
            i = line.index(after: i)
        }
        parts.append(String(line[start...]).trimmingCharacters(in: .whitespaces))
        return parts
    }

    /// The target of one raw rule line, or nil when the line has
    /// none / does not parse. MATCH / FINAL take parts[1];
    /// comma-payload types (AND / OR / NOT / SUB-RULE /
    /// *-REGEX) take the last field; SUB-RULE returns nil — its
    /// last field names a sub-rule, not an outbound — so callers
    /// never resolve it. Plain types take parts[2].
    static func targetOfAddedRuleLine(_ line: String) -> String? {
        let parts = splitRuleLine(line)
        guard parts.count >= 2, let type = parts.first?.uppercased(),
              AddedRulesStore.knownTypes.contains(type) else { return nil }
        switch type {
        case "MATCH", "FINAL":
            return parts[1].isEmpty ? nil : parts[1]
        case "SUB-RULE":
            return nil
        default:
            if AddedRulesStore.commaPayloadTypes.contains(type) {
                guard let last = parts.last, !last.isEmpty else { return nil }
                return last
            }
            guard parts.count >= 3, !parts[2].isEmpty else { return nil }
            return parts[2]
        }
    }

    /// The same line with its target replaced, payload and flags
    /// untouched (same field positions as targetOfAddedRuleLine).
    static func addedRuleLine(_ line: String, withTarget target: String) -> String {
        let parts = splitRuleLine(line)
        guard parts.count >= 2, let type = parts.first?.uppercased() else { return line }
        var out = parts
        switch type {
        case "MATCH", "FINAL":
            out[1] = target
        default:
            if AddedRulesStore.commaPayloadTypes.contains(type) {
                out[out.count - 1] = target
            } else if out.count >= 3 {
                out[2] = target
            } else {
                return line
            }
        }
        return out.joined(separator: ",")
    }

    /// Resolve one global added-rule line against the active
    /// profile's map. Raw added-rule strings carry no customExit
    /// flag (unlike upstream Rule), so the marker of a custom
    /// exit here is the target itself: only a line whose target
    /// names an exit in `targets` is rewritten — every other
    /// line (group / proxy / built-in target, unparseable line)
    /// passes through byte-identical. Empty map = no-op.
    static func resolvedAddedRuleLine(_ line: String, targets: [String: String],
                                      outboundNames: Set<String>, fallback: String?) -> String {
        guard !targets.isEmpty,
              let target = targetOfAddedRuleLine(line),
              targets[target] != nil else { return line }
        return addedRuleLine(line, withTarget: resolve(target, targets: targets,
                                                       outboundNames: outboundNames, fallback: fallback))
    }

    /// The exits a list of raw added-rule lines names (upstream
    /// customExitsOf, adapted: no customExit flag on raw strings,
    /// so an exit is a target that is neither a built-in nor an
    /// outbound of the active config — including a target the
    /// map already covers). Used by the Exits UI.
    static func customExitsOfAddedRules(_ lines: [String], outboundNames: Set<String>) -> [String] {
        var exits: [String] = []
        var seen = Set<String>()
        for line in lines {
            guard let target = targetOfAddedRuleLine(line),
                  !isUsable(target, outboundNames: outboundNames),
                  seen.insert(target).inserted else { continue }
            exits.append(target)
        }
        return exits
    }

    // MARK: MITM module-policy

    /// Upstream task.dart:422-431: every policy an enabled
    /// module names maps through the same resolver into
    /// mitm.module-policy. Empty map = [:] (no policy key):
    /// with no exit mapped, today's behaviour is kept
    /// byte-identical (see the no-op rule above).
    static func resolvedModulePolicy(_ policies: Set<String>, targets: [String: String],
                                     outboundNames: Set<String>, fallback: String?) -> [String: String] {
        guard !targets.isEmpty else { return [:] }
        var out: [String: String] = [:]
        for policy in policies {
            out[policy] = resolve(policy, targets: targets, outboundNames: outboundNames, fallback: fallback)
        }
        return out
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

    // MARK: - Exit targets (S-N8; upstream Profile.exitTargets)

    /// Set one exit mapping (exit name -> real target) on the
    /// profile. An empty / nil target removes the mapping (the
    /// exit then resolves to itself when it names an outbound,
    /// else the MATCH fallback — upstream's "默认"). The Exits
    /// picker only offers usable targets, so a stored mapping
    /// normally always resolves; validate() still flags a
    /// mapping whose target stopped existing (group / node
    /// renamed or deleted, or a migrated mapping).
    func setExitTarget(exit: String, target: String?, in profile: CustomProfile) {
        guard var copy = self.profile(id: profile.id), !exit.isEmpty else { return }
        if let target, !target.isEmpty {
            copy.exitTargets[exit] = target
        } else {
            copy.exitTargets.removeValue(forKey: exit)
        }
        updateProfile(copy)
    }

    func removeExitTarget(exit: String, in profile: CustomProfile) {
        setExitTarget(exit: exit, target: nil, in: profile)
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
        var issues = profile.validate()
        // S-P10: a referenced provider with no readable source
        // fails the WHOLE activation in buildConfigYAML
        // (providerWithoutSource), so flag it here — at edit time,
        // per provider — instead of failing the switch silently.
        // The linked-record lookup is resolvedFilePath above: a
        // rule provider whose only source is a ClashProvider
        // record with no downloaded content file is sourceless.
        for name in profile.referencedProxyProviders {
            guard let ref = profile.proxyProviders.first(where: { $0.name == name }),
                  !ref.hasReadableSource(resolvedPath: resolvedFilePath(forProxyProvider: ref)) else { continue }
            issues.append(CustomProfileIssue(
                scope: "provider", subjectId: ref.id,
                message: "代理提供方「\(name)」没有可用的来源（链接、文件路径或关联的订阅均不可读），激活该配置会失败"))
        }
        for name in profile.referencedRuleProviders {
            guard let ref = profile.ruleProviders.first(where: { $0.name == name }),
                  !ref.hasReadableSource(resolvedPath: resolvedFilePath(forRuleProvider: ref)) else { continue }
            issues.append(CustomProfileIssue(
                scope: "provider", subjectId: ref.id,
                message: "规则提供方「\(name)」没有可用的来源（链接、文件路径或关联的规则提供方记录均不可读），激活该配置会失败"))
        }
        // S-P3: a group member that is neither another group, a
        // built-in target, nor a node in the manual node library
        // has no `proxies:` entry in the built YAML, so the core
        // rejects the config at activation while the editor looks
        // fine. Flag it here, at edit time, instead.
        let groupNames = Set(profile.groups.map(\.name))
        let rawProxyNames = Set(CustomProxyStore().rawProxies.compactMap { value -> String? in
            guard case .object(let dict) = value,
                  case .string(let name) = dict["name"] else { return nil }
            return name
        })
        for group in profile.groups {
            // Only for groups with no `use:` providers: a member
            // of a `use:` group may legitimately be a node the
            // provider supplies (its name is not resolvable
            // offline), so flagging it would be a false positive.
            guard group.useProviders.isEmpty else { continue }
            for member in group.members
            where !groupNames.contains(member)
                && !CustomProfileGroup.reservedTargets14.contains(member)
                && !rawProxyNames.contains(member) {
                issues.append(CustomProfileIssue(
                    scope: "group", subjectId: group.id,
                    message: "策略组「\(group.name)」的成员「\(member)」没有节点定义（请从节点来源复制，或在手动节点里添加），激活该配置会失败"))
            }
        }
        // S-N8: an exit mapping whose target is not a built-in
        // and not an outbound of this profile can never resolve
        // — the resolver falls back to the MATCH target instead
        // of the mapped one — so flag it here, at edit time,
        // like the S-P3 / S-P10 checks above. The picker only
        // offers usable targets, so this fires for migrated /
        // backup-imported mappings and for targets that stopped
        // existing when a group or node was renamed or deleted.
        // An exit NAME that is itself a built-in target is also
        // flagged: upstream's rule form refuses to create such
        // an exit (it would shadow the built-in).
        let exitOutbounds = groupNames.union(rawProxyNames)
        let exitFallback = ExitTargetResolver.matchTarget(of: profile.rules)
        for (exit, target) in profile.exitTargets {
            if ExitTargetResolver.builtinTargets.contains(exit) {
                issues.append(CustomProfileIssue(
                    scope: "exit",
                    message: "出口名称「\(exit)」是内置目标，不能作为自定义出口（请删除这条映射）"))
                continue
            }
            guard ExitTargetResolver.isUsable(target, outboundNames: exitOutbounds) else {
                issues.append(CustomProfileIssue(
                    scope: "exit",
                    message: "出口目标「\(exit)」指向「\(target)」：它不是策略组、节点或内置目标，激活时将按默认出口「\(exitFallback ?? "DIRECT")」分流"))
                continue
            }
        }
        return issues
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
    /// existing apply path): selectedMap (core selection) and
    /// scriptId. exitTargets ARE consumed here, client-side like
    /// upstream: a rule with customExit has its target replaced
    /// by ExitTargetResolver while the YAML is rendered (see the
    /// rules / sub-rules sections below); the stored rule keeps
    /// its exit name, and an empty exitTargets map disables the
    /// rewrite entirely. The global patch (mixed-port, mode,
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

        // --- exit-target resolution context (S-N8) ---
        // Outbound names of the built config (groups + the local
        // proxies being emitted) and the MATCH fallback, exactly
        // as upstream's outboundNamesOf / lastMatchTarget. The
        // resolver closure below is a no-op when exitTargets is
        // empty — the emitted YAML is then byte-identical to
        // before this change.
        let localProxyNames = Set(localProxies.compactMap { value -> String? in
            guard case .object(let dict) = value,
                  case .string(let name) = dict["name"] else { return nil }
            return name
        })
        let exitOutbounds = ExitTargetResolver.outboundNames(of: profile, localProxyNames: localProxyNames)
        let exitFallback = ExitTargetResolver.matchTarget(of: profile.rules)
        let resolveExit: (String) -> String = { exit in
            ExitTargetResolver.resolve(exit, targets: profile.exitTargets,
                                       outboundNames: exitOutbounds, fallback: exitFallback)
        }
        // Upstream rewrites only added rules (data.rules are
        // emitted raw in task.dart); Swift's custom rules CAN
        // carry customExit — backup import marks MATCH rules so
        // (FlClashRule.parse) — and emitting the raw exit name
        // would make the core reject the config, so the same
        // resolver runs over the custom profile's own rules and
        // sub-rules here. The stored rules keep their exit names.
        let resolveRuleLine: (CustomProfileRule) -> String = { rule in
            guard !profile.exitTargets.isEmpty else { return rule.yamlLine }
            return rule.resolvedYamlLine(resolveExit: resolveExit)
        }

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
                lines.append("  - \(resolveRuleLine(rule))")
            }
            lines.append("")
        }

        // --- sub-rules ---
        if !profile.subRules.isEmpty {
            lines.append("sub-rules:")
            for sub in profile.subRules {
                let subLines = sub.rules.map(resolveRuleLine)
                if subLines.isEmpty {
                    lines.append("  \(CustomProfileYamlValue.quote(sub.name)): []")
                } else {
                    lines.append("  \(CustomProfileYamlValue.quote(sub.name)):")
                    for line in subLines {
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

    /// Absolute path for a linked rule provider: the ClashProvider
    /// record's downloaded content file
    /// (`clash-providers/<md5(id@url)>` under the App Group —
    /// ClashProvider.fileName / ClashProviderStore.contentFileURL).
    /// Nil when the ref has no linked record, the record is gone,
    /// or its content file was never downloaded / was deleted —
    /// then buildConfigYAML falls back to the ref's stored `path`
    /// / `url`, and validate() flags the provider as sourceless
    /// instead of failing the whole activation silently.
    private func resolvedFilePath(forRuleProvider ref: CustomProfileProviderRef) -> String? {
        guard let id = ref.linkedClashProviderId,
              let record = ClashProviderStore().provider(id: id),
              let url = ClashProviderStore.contentFileURL(for: record),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url.path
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
