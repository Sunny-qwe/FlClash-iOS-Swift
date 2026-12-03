import Foundation

// MARK: - Custom profile model (v0.2.247, Package A)
//
// The upstream-shaped custom profile, mirroring FlClash v0.9.5-rs.2
// (lib/models/clash_config.dart + lib/models/profile.dart).
// A custom profile is a profile the user builds inside the app out of
// proxy groups, rules, provider references, dialers and per-profile
// overrides — it is NOT a downloaded subscription file, and it is NOT
// the old Swift-only custom-subscription system
// (CustomSubscriptionStore, deleted in 247).
//
// How it reaches the core — NO BAKING:
// The old system baked its content into a host profile's YAML
// (marker blocks, a second `rule-providers:` key, confined provider
// files). Upstream does none of that. A custom profile is rendered
// by CustomProfileStore.buildConfigYAML into one complete Clash YAML
// whose `proxy-providers:` / `rule-providers:` entries name their
// source (`type: http` with a URL, or `type: file` with the absolute
// path of a provider profile / ClashProvider content file) and the
// CORE fetches them directly at apply time — exactly like upstream's
// getProfile -> makeRealProfileTask, which injects only the providers
// the groups/rules actually reference, as `type: file` entries
// pointing at the provider profile's file. There is no bake step,
// no marker block, no confined copy.
//
// ProfileKind note (Package B owns this edit — this file must NOT
// edit ProfileStore.swift, where ProfileKind lives):
// upstream ProfileType has `.custom`; the Swift ProfileKind gains
// `case custom = "自定义"` (raw value below) when Package B wires
// the Profiles page. Until then a CustomProfile lives only in
// CustomProfileStore, keyed by its own UUID, and
// CustomProfile.profileKindRawValue is the value to use.
//
// Upstream references (rs.2 tag a133a1e):
//   ProxyGroup  clash_config.dart:71-107 (+ definition, :115-160)
//   Rule        clash_config.dart:1794-1807 (+ Rule.parse, :1820-1868)
//   RuleAction  enum/enum.dart:550-587
//   CustomProfileData clash_config.dart:981-989 (groups/providers/
//               ruleTargets/proxies/dialers — the derived view)
//   ProfileOverrides  clash_config.dart:1638-1677
//   Dns / Ntp / Sniffer / Tun / ProfileTun  clash_config.dart
//               :1009-1060, :1138-1160, :1224-1292, :1508-1524, :1548-1596
//   Profile.custom    profile.dart:100-110
//   DnsOverrideKey    enum/enum.dart:245-276 (31 keys)
//   NtpOverrideKey    enum/enum.dart:307-313 (6 keys)
//   SnifferOverrideKey enum/enum.dart:322-333 (11 keys)
//   TunOverrideKey    enum/enum.dart:346-360 (14 keys)
//
// Decoding is tolerant throughout: the stored file may be
// hand-edited; unknown keys are ignored (Codable default) and every
// field decodes with decodeIfPresent + a default, so one bad field
// never drops the whole profile list. Never force-unwrap user data.

/// The raw value Package B adds as `ProfileKind.custom`.
/// (Kept here so the migration + store agree on the spelling
/// without touching ProfileStore.swift.)
enum CustomProfileKind {
    static let rawValue = "自定义"
}

// MARK: - Tiny YAML emitter (self-contained)
//
// Renders the model's values as YAML lines. Deliberately NOT shared
// with DefaultConfig.jsonValueToYaml / YAMLValue: those render
// JSONValue node definitions, while this renders the model's own
// ordered key/value pairs (insertion order = upstream `definition`
// order, which is what a human reads in the generated file).

enum CustomProfileYamlValue {
    case string(String)
    case int(Int)
    case int64(Int64)
    case bool(Bool)
    case double(Double)
    case strings([String])
    case ints([Int])
    /// An ordered string->string map (e.g. nameserver-policy).
    case stringMap([(String, String)])
    /// An ordered string->int map (e.g. use-position). Values
    /// render as bare ints — quoting them would make the core
    /// read a string where it expects a number.
    case intMap([(String, Int)])
    case list([CustomProfileYamlValue])
    case map([(String, CustomProfileYamlValue)])

    /// YAML scalar text for a plain string, quoting when the bare
    /// form would parse as something else (number / bool / null /
    /// a key / a comment) — same rule as DefaultConfig.yamlQuoted.
    static func quote(_ string: String) -> String {
        let needsQuotes = string.isEmpty
            || string.contains(": ") || string.contains(" #")
            || string.hasPrefix("-") || string.hasPrefix("#")
            || string.hasPrefix("[") || string.hasPrefix("{")
            || string.contains("\n") || string.contains("\r")
            || Double(string) != nil
            || string == "true" || string == "false"
            || string == "null" || string == "~"
            || string == "yes" || string == "no"
            || string == "on" || string == "off"
        guard needsQuotes else { return string }
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private var scalarText: String? {
        switch self {
        case .string(let value): return Self.quote(value)
        case .int(let value): return "\(value)"
        case .int64(let value): return "\(value)"
        case .bool(let value): return value ? "true" : "false"
        case .double(let value): return "\(value)"
        default: return nil
        }
    }

    private var isEmptyCollection: Bool {
        switch self {
        case .strings(let values): return values.isEmpty
        case .ints(let values): return values.isEmpty
        case .stringMap(let pairs): return pairs.isEmpty
        case .intMap(let pairs): return pairs.isEmpty
        case .list(let values): return values.isEmpty
        case .map(let pairs): return pairs.isEmpty
        default: return false
        }
    }

    private var emptyText: String? {
        switch self {
        case .strings, .ints, .list: return "[]"
        case .stringMap, .intMap, .map: return "{}"
        default: return nil
        }
    }

    /// Lines for this value at `indent` spaces. A mapping's first
    /// line is never prefixed here — see the list case, which turns
    /// a map item's first line into a `- ` line.
    func lines(indent: Int) -> [String] {
        let pad = String(repeating: " ", count: indent)
        if let scalar = scalarText { return [pad + scalar] }
        if let empty = emptyText, isEmptyCollection { return [pad + empty] }
        switch self {
        case .strings(let values):
            return values.map { "\(pad)- \(Self.quote($0))" }
        case .ints(let values):
            return values.map { "\(pad)- \($0)" }
        case .stringMap(let pairs):
            return pairs.map { "\(pad)\(Self.quote($0.0)): \(Self.quote($0.1))" }
        case .intMap(let pairs):
            return pairs.map { "\(pad)\(Self.quote($0.0)): \($0.1)" }
        case .list(let values):
            var out: [String] = []
            for item in values {
                if case .map(let pairs) = item, !pairs.isEmpty {
                    var sub = CustomProfileYamlValue.map(pairs).lines(indent: indent + 2)
                    if let first = sub.first {
                        // "- name: foo" — the dash replaces the
                        // child's indent on its first line only.
                        sub[0] = pad + "- " + first.dropFirst(indent + 2)
                    }
                    out.append(contentsOf: sub)
                } else if let scalar = item.scalarText {
                    out.append("\(pad)- \(scalar)")
                } else if let empty = item.emptyText, item.isEmptyCollection {
                    out.append("\(pad)- \(empty)")
                } else {
                    out.append("\(pad)-")
                    out.append(contentsOf: item.lines(indent: indent + 2))
                }
            }
            return out
        case .map(let pairs):
            var out: [String] = []
            for (key, value) in pairs {
                if let scalar = value.scalarText {
                    out.append("\(pad)\(key): \(scalar)")
                } else if let empty = value.emptyText, value.isEmptyCollection {
                    out.append("\(pad)\(key): \(empty)")
                } else {
                    out.append("\(pad)\(key):")
                    out.append(contentsOf: value.lines(indent: indent + 2))
                }
            }
            return out
        default:
            return [pad]
        }
    }
}

// MARK: - Proxy group (upstream ProxyGroup, clash_config.dart:71-107)

/// Group types the core accepts. Upstream GroupType
/// (enum/enum.dart:53-65) also lists `relay`; the core refuses a
/// relay group ("was removed, use dialer-proxy instead"), so the
/// store's validate() flags it — it is kept in the enum only so a
/// migrated/imported relay group survives as data instead of
/// silently becoming `select`.
enum CustomProfileGroupType: String, Codable, CaseIterable {
    case select = "select"
    case urlTest = "url-test"
    case fallback = "fallback"
    case loadBalance = "load-balance"
    case relay = "relay"
    case smart = "smart"

    var yamlValue: String { rawValue }
}

/// Load-balance strategies the core accepts (group.rs LbStrategy).
enum CustomProfileLoadBalanceStrategy: String, Codable, CaseIterable {
    case consistentHashing = "consistent-hashing"
    case roundRobin = "round-robin"
    case stickySessions = "sticky-sessions"
}

struct CustomProfileGroup: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var type: CustomProfileGroupType
    /// Member names: node names, other group names, DIRECT / REJECT…
    var members: [String]
    /// Provider names used by this group (`use:`).
    var useProviders: [String]
    /// Per-provider member positions (`use-position:`, upstream
    /// effectiveUsePosition; core `use_position`). Nil = unset.
    var usePosition: [String: Int]?
    var url: String
    var interval: Int
    var timeout: Int
    var tolerance: Int
    /// Tri-state lazy: nil = unset (core defaults to lazy),
    /// true = `lazy: true`, false = test immediately.
    var lazy: Bool?
    var hidden: Bool
    var disableUDP: Bool
    var filter: String
    var excludeFilter: String
    var excludeType: String
    var includeAllProxies: Bool
    var includeAllProviders: Bool
    var strategy: CustomProfileLoadBalanceStrategy?
    var icon: String
    var maxFailedTimes: Int?
    var expectedStatus: String?
    var emptyFallback: String?
    var defaultSelected: String?
    var hashKey: String?
    /// Smart-group only: `policy-priority:` string
    /// (`pattern:factor` pairs separated by `;`). Nil = unset.
    /// In the model (upstream ProxyGroup has the field) but with
    /// NO form UI upstream and none here either — preserved data.
    var policyPriority: String?
    /// Where the members list shows the filters among the proxies.
    /// Editor layout only — no config carries it (upstream
    /// ProxyGroup.memberLayout). Nil = editor rebuilds it.
    var memberLayout: [String]?
    /// Fractional-index order key (upstream ProxyGroup.order).
    /// The store orders by array position; this survives only as
    /// a round-trip hint for a future import path.
    var order: String?

    init(id: String = UUID().uuidString, name: String = "", type: CustomProfileGroupType = .select,
         members: [String] = [], useProviders: [String] = [],
         usePosition: [String: Int]? = nil,
         url: String = "", interval: Int = 0, timeout: Int = 0, tolerance: Int = 0,
         lazy: Bool? = nil, hidden: Bool = false, disableUDP: Bool = false,
         filter: String = "", excludeFilter: String = "", excludeType: String = "",
         includeAllProxies: Bool = false, includeAllProviders: Bool = false,
         strategy: CustomProfileLoadBalanceStrategy? = nil,
         icon: String = "", maxFailedTimes: Int? = nil, expectedStatus: String? = nil,
         emptyFallback: String? = nil, defaultSelected: String? = nil, hashKey: String? = nil,
         policyPriority: String? = nil, memberLayout: [String]? = nil, order: String? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.members = members
        self.useProviders = useProviders
        self.usePosition = usePosition
        self.url = url
        self.interval = interval
        self.timeout = timeout
        self.tolerance = tolerance
        self.lazy = lazy
        self.hidden = hidden
        self.disableUDP = disableUDP
        self.filter = filter
        self.excludeFilter = excludeFilter
        self.excludeType = excludeType
        self.includeAllProxies = includeAllProxies
        self.includeAllProviders = includeAllProviders
        self.strategy = strategy
        self.icon = icon
        self.maxFailedTimes = maxFailedTimes
        self.expectedStatus = expectedStatus
        self.emptyFallback = emptyFallback
        self.defaultSelected = defaultSelected
        self.hashKey = hashKey
        self.policyPriority = policyPriority
        self.memberLayout = memberLayout
        self.order = order
    }

    enum CodingKeys: String, CodingKey {
        case id, name, type, members, useProviders, usePosition, url, interval, timeout,
             tolerance, lazy, hidden, disableUDP, filter, excludeFilter,
             excludeType, includeAllProxies, includeAllProviders,
             strategy, icon, maxFailedTimes, expectedStatus, emptyFallback,
             defaultSelected, hashKey, policyPriority, memberLayout, order
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        type = try c.decodeIfPresent(CustomProfileGroupType.self, forKey: .type) ?? .select
        members = try c.decodeIfPresent([String].self, forKey: .members) ?? []
        useProviders = try c.decodeIfPresent([String].self, forKey: .useProviders) ?? []
        usePosition = try c.decodeIfPresent([String: Int].self, forKey: .usePosition)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 0
        timeout = try c.decodeIfPresent(Int.self, forKey: .timeout) ?? 0
        tolerance = try c.decodeIfPresent(Int.self, forKey: .tolerance) ?? 0
        lazy = try c.decodeIfPresent(Bool.self, forKey: .lazy)
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        disableUDP = try c.decodeIfPresent(Bool.self, forKey: .disableUDP) ?? false
        filter = try c.decodeIfPresent(String.self, forKey: .filter) ?? ""
        excludeFilter = try c.decodeIfPresent(String.self, forKey: .excludeFilter) ?? ""
        excludeType = try c.decodeIfPresent(String.self, forKey: .excludeType) ?? ""
        includeAllProxies = try c.decodeIfPresent(Bool.self, forKey: .includeAllProxies) ?? false
        includeAllProviders = try c.decodeIfPresent(Bool.self, forKey: .includeAllProviders) ?? false
        strategy = try c.decodeIfPresent(CustomProfileLoadBalanceStrategy.self, forKey: .strategy)
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? ""
        maxFailedTimes = try c.decodeIfPresent(Int.self, forKey: .maxFailedTimes)
        expectedStatus = try c.decodeIfPresent(String.self, forKey: .expectedStatus)
        emptyFallback = try c.decodeIfPresent(String.self, forKey: .emptyFallback)
        defaultSelected = try c.decodeIfPresent(String.self, forKey: .defaultSelected)
        hashKey = try c.decodeIfPresent(String.self, forKey: .hashKey)
        policyPriority = try c.decodeIfPresent(String.self, forKey: .policyPriority)
        memberLayout = try c.decodeIfPresent([String].self, forKey: .memberLayout)
        order = try c.decodeIfPresent(String.self, forKey: .order)
    }

    static let types: [CustomProfileGroupType] = [.select, .urlTest, .fallback, .loadBalance, .smart]
    /// All 14 built-in targets the core accepts as a member /
    /// rule target (upstream builtin.rs).
    static let reservedTargets14 = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "PASS-RULE",
                                    "COMPATIBLE", "GLOBAL", "REJECT-NO-DROP", "REJECT-TINYGIF",
                                    "REJECT-IMG", "REJECT-DICT", "REJECT-ARRAY", "REJECT-200",
                                    "REJECT-VIDEO"]

    /// `use-position` without the providers the core would list
    /// last anyway (upstream ProxyGroup.effectiveUsePosition):
    /// only positions inside the group's own `proxies` list.
    var effectiveUsePosition: [String: Int]? {
        let count = members.count
        guard let usePosition else { return nil }
        let kept = usePosition.filter { useProviders.contains($0.key) && $0.value < count }
        return kept.isEmpty ? nil : kept
    }

    /// The group's config fragment, in upstream `definition`
    /// order and with upstream's per-type gating
    /// (clash_config.dart:115-160): tolerance only on url-test /
    /// smart, policy-priority only on smart, default-selected
    /// only on select, strategy / hash-key only on load-balance,
    /// and no hash-key on round-robin (the core refuses it).
    /// `memberLayout` / `order` are editor bookkeeping and are
    /// never emitted.
    func definitionPairs() -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = [
            ("name", .string(name)),
            ("type", .string(type.yamlValue)),
        ]
        if !members.isEmpty { out.append(("proxies", .strings(members))) }
        if !useProviders.isEmpty { out.append(("use", .strings(useProviders))) }
        if let positions = effectiveUsePosition {
            out.append(("use-position", .intMap(positions.sorted(by: { $0.key < $1.key }).map { ($0.key, $0.value) })))
        }
        if !url.isEmpty { out.append(("url", .string(url))) }
        if interval != 0 { out.append(("interval", .int(interval))) }
        if timeout != 0 { out.append(("timeout", .int(timeout))) }
        if let maxFailedTimes { out.append(("max-failed-times", .int(maxFailedTimes))) }
        if let emptyFallback, !emptyFallback.isEmpty { out.append(("empty-fallback", .string(emptyFallback))) }
        if let lazy { out.append(("lazy", .bool(lazy))) }
        if disableUDP { out.append(("disable-udp", .bool(true))) }
        if !filter.isEmpty { out.append(("filter", .string(filter))) }
        if !excludeFilter.isEmpty { out.append(("exclude-filter", .string(excludeFilter))) }
        if !excludeType.isEmpty { out.append(("exclude-type", .string(excludeType))) }
        if let expectedStatus, !expectedStatus.isEmpty { out.append(("expected-status", .string(expectedStatus))) }
        if includeAllProxies { out.append(("include-all-proxies", .bool(true))) }
        if includeAllProviders { out.append(("include-all-providers", .bool(true))) }
        if hidden { out.append(("hidden", .bool(true))) }
        if !icon.isEmpty { out.append(("icon", .string(icon))) }
        if (type == .urlTest || type == .smart) && tolerance != 0 {
            out.append(("tolerance", .int(tolerance)))
        }
        if type == .smart, let policyPriority, !policyPriority.isEmpty {
            out.append(("policy-priority", .string(policyPriority)))
        }
        if type == .select, let defaultSelected, !defaultSelected.isEmpty {
            out.append(("default-selected", .string(defaultSelected)))
        }
        if type == .loadBalance, let strategy {
            out.append(("strategy", .string(strategy.rawValue)))
            if strategy != .roundRobin, let hashKey, !hashKey.isEmpty {
                out.append(("hash-key", .string(hashKey)))
            }
        }
        return out
    }
}

// MARK: - Rule (upstream Rule, clash_config.dart:1794-1807)

/// Rule actions upstream knows (RuleAction, enum/enum.dart:550-587).
/// Deliberately NO FINAL (upstream has none; it is MATCH), NO
/// URL-REGEX / USER-AGENT (no upstream counterpart — the core has
/// them, FlClash does not surface them), and NO extended-matching /
/// requires-resolve (no upstream Rule fields).
///
/// `script` is the one deliberate exception: it is NOT in upstream's
/// RuleAction, but the core accepts SCRIPT rules and the old Swift
/// editor offered them. Dropping every SCRIPT rule in migration
/// would be silent data loss; it is kept and flagged here so the
/// editor agent can decide whether to surface it. Everything else
/// in this enum is byte-identical to upstream.
enum CustomProfileRuleAction: String, Codable, CaseIterable {
    case domain = "DOMAIN"
    case domainSuffix = "DOMAIN-SUFFIX"
    case domainKeyword = "DOMAIN-KEYWORD"
    case domainRegex = "DOMAIN-REGEX"
    case domainWildcard = "DOMAIN-WILDCARD"
    case geosite = "GEOSITE"
    case ipCidr = "IP-CIDR"
    case ipCidr6 = "IP-CIDR6"
    case ipSuffix = "IP-SUFFIX"
    case ipAsn = "IP-ASN"
    case geoip = "GEOIP"
    case srcGeoip = "SRC-GEOIP"
    case srcIpAsn = "SRC-IP-ASN"
    case srcIpCidr = "SRC-IP-CIDR"
    case srcIpSuffix = "SRC-IP-SUFFIX"
    case dstPort = "DST-PORT"
    case srcPort = "SRC-PORT"
    case inPort = "IN-PORT"
    case inType = "IN-TYPE"
    case inUser = "IN-USER"
    case inName = "IN-NAME"
    case rematchName = "REMATCH-NAME"
    case processPath = "PROCESS-PATH"
    case processPathRegex = "PROCESS-PATH-REGEX"
    case processPathWildcard = "PROCESS-PATH-WILDCARD"
    case processName = "PROCESS-NAME"
    case processNameRegex = "PROCESS-NAME-REGEX"
    case processNameWildcard = "PROCESS-NAME-WILDCARD"
    case uid = "UID"
    case network = "NETWORK"
    case dscp = "DSCP"
    case ruleSet = "RULE-SET"
    case and = "AND"
    case or = "OR"
    case not = "NOT"
    case subRule = "SUB-RULE"
    case match = "MATCH"
    /// Core-only (see header note): not in upstream RuleAction.
    case script = "SCRIPT"

    /// Types whose payload is everything between the type and the
    /// final target (core split_rule; upstream Rule.parse
    /// `hasCommaPayload`).
    var hasCommaPayload: Bool {
        switch self {
        case .and, .or, .not, .domainRegex, .processNameRegex, .processPathRegex:
            return true
        default:
            return false
        }
    }

    /// Types that take the extra `,no-resolve` / `,src` params in
    /// the form (upstream RuleAction.hasParams, enum.dart:607-614).
    var hasParams: Bool {
        switch self {
        case .geoip, .ipAsn, .ipCidr, .ipCidr6, .ipSuffix, .ruleSet:
            return true
        default:
            return false
        }
    }

    /// A rule of this action with no payload is meaningless
    /// (upstream Rule.payloadError); MATCH needs none.
    var needsContent: Bool { self != .match }
}

/// One rule line. Mirrors upstream Rule: `ruleAction` + `content`
/// (payload) + `ruleTarget` (target) + `ruleProvider` (RULE-SET
/// only) + `subRule` (SUB-RULE only) + `noResolve` + `src` +
/// `customExit` (added-rule exits, profile.dart / state.dart).
/// The upstream `order` key (fractional indexing) is kept as a
/// round-trip hint; the store orders by array position.
struct CustomProfileRule: Codable, Equatable, Identifiable {
    var id: String
    var action: CustomProfileRuleAction
    var content: String
    var target: String
    /// RULE-SET only: the rule-provider name.
    var ruleProvider: String?
    /// SUB-RULE only: the named sub-rule list to jump into.
    var subRule: String?
    var noResolve: Bool
    var src: Bool
    var customExit: Bool
    var order: String?

    init(id: String = UUID().uuidString, action: CustomProfileRuleAction = .domainSuffix,
         content: String = "", target: String = "DIRECT",
         ruleProvider: String? = nil, subRule: String? = nil,
         noResolve: Bool = false, src: Bool = false, customExit: Bool = false,
         order: String? = nil) {
        self.id = id
        self.action = action
        self.content = content
        self.target = target
        self.ruleProvider = ruleProvider
        self.subRule = subRule
        self.noResolve = noResolve
        self.src = src
        self.customExit = customExit
        self.order = order
    }

    enum CodingKeys: String, CodingKey {
        case id, action, content, target, ruleProvider, subRule,
             noResolve, src, customExit, order
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        action = try c.decodeIfPresent(CustomProfileRuleAction.self, forKey: .action) ?? .domainSuffix
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? "DIRECT"
        ruleProvider = try c.decodeIfPresent(String.self, forKey: .ruleProvider)
        subRule = try c.decodeIfPresent(String.self, forKey: .subRule)
        noResolve = try c.decodeIfPresent(Bool.self, forKey: .noResolve) ?? false
        src = try c.decodeIfPresent(Bool.self, forKey: .src) ?? false
        customExit = try c.decodeIfPresent(Bool.self, forKey: .customExit) ?? false
        order = try c.decodeIfPresent(String.self, forKey: .order)
    }

    /// The payload actually written for this action (upstream
    /// Rule.realContent): RULE-SET writes the provider name,
    /// MATCH writes nothing.
    var realContent: String? {
        switch action {
        case .match: return nil
        case .ruleSet: return ruleProvider
        default: return content
        }
    }

    /// The target actually written (upstream Rule.realTarget):
    /// SUB-RULE writes the sub-rule name instead of a target.
    var realTarget: String? {
        action == .subRule ? subRule : target
    }

    /// The exact rule line the core parses, mirroring upstream
    /// Rule.parse in reverse. A regex / glob payload holding a
    /// comma is quoted (core QUOTED_PAYLOAD), as the old editor
    /// did for URL-REGEX / USER-AGENT.
    var yamlLine: String {
        if action == .match {
            let target = target.isEmpty ? "DIRECT" : target
            return "MATCH,\(target)"
        }
        var payload = realContent ?? ""
        // Only a regex / glob payload holding a comma is quoted
        // (core QUOTED_PAYLOAD). AND / OR / NOT payloads hold
        // commas BY DESIGN (their sub-rules) and must stay raw —
        // quoting them would change what the core parses.
        if isRegexPayload, payload.contains(","), !payload.hasPrefix("\"") {
            payload = "\"\(payload)\""
        }
        var line = "\(action.rawValue),\(payload),\(realTarget ?? "")"
        // src implies no-resolve in the core, so `...,src`
        // round-trips without a redundant `,no-resolve`.
        if noResolve && !src { line += ",no-resolve" }
        if src { line += ",src" }
        return line
    }

    /// The rule line with the target replaced (S-N8): the
    /// build step renders a custom-exit rule through this after
    /// ExitTargetResolver resolves its target. SUB-RULE rules
    /// keep their sub-rule name (it is not an outbound).
    func yamlLine(withTarget target: String) -> String {
        var copy = self
        copy.target = target
        return copy.yamlLine
    }

    /// The rule line with a custom-exit target resolved (S-N8;
    /// upstream task.dart exitTargetResolver). Only rules with
    /// `customExit` set, a non-empty target, and an action whose
    /// real target is an outbound are rewritten — SUB-RULE rules
    /// (real target = a sub-rule name) and plain rules pass
    /// through unchanged.
    func resolvedYamlLine(resolveExit: (String) -> String) -> String {
        guard customExit, action != .subRule, !target.isEmpty else { return yamlLine }
        return yamlLine(withTarget: resolveExit(target))
    }

    private var isRegexPayload: Bool {
        action == .domainRegex || action == .processNameRegex || action == .processPathRegex
    }

    /// Parse one rule line the way upstream Rule.parse does
    /// (clash_config.dart:1820-1868): unknown type falls back to
    /// DOMAIN, MATCH takes only a target, comma-payload types
    /// take the last field as target, the rest is payload, and
    /// `src` / `no-resolve` are trailing flags. Used by the
    /// editor's quick-edit / paste path (Package C).
    static func parse(_ value: String, id: String = UUID().uuidString) -> CustomProfileRule {
        let fields = value.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let first = fields.first, !first.isEmpty else {
            return CustomProfileRule(id: id, action: .domain, target: "DIRECT")
        }
        let action = CustomProfileRuleAction(rawValue: first.uppercased()) ?? .domain
        let rest = Array(fields.dropFirst())
        if action == .match {
            return CustomProfileRule(id: id, action: .match,
                                     target: rest.first.flatMap { $0.isEmpty ? nil : $0 } ?? "DIRECT")
        }
        var payload: String?
        var target: String?
        if action.hasCommaPayload {
            target = rest.last
            payload = rest.count > 1 ? rest.dropLast().joined(separator: ",") : nil
        } else {
            payload = rest.first
            target = rest.count > 1 ? rest[1] : nil
            // Trailing flags live after the target.
            let flags = rest.count > 2 ? Array(rest.dropFirst(2)) : []
            let noResolve = flags.contains("no-resolve")
            let src = flags.contains("src")
            return CustomProfileRule(
                id: id, action: action,
                content: action == .ruleSet ? "" : (payload ?? ""),
                target: action == .subRule ? "" : (target ?? ""),
                ruleProvider: action == .ruleSet ? payload : nil,
                subRule: action == .subRule ? target : nil,
                noResolve: noResolve, src: src)
        }
        let cleanPayload = (payload ?? "").isEmpty ? nil : payload
        let cleanTarget = (target ?? "").isEmpty ? nil : target
        return CustomProfileRule(
            id: id, action: action,
            content: action == .ruleSet ? "" : (cleanPayload ?? ""),
            target: action == .subRule ? "" : (cleanTarget ?? ""),
            ruleProvider: action == .ruleSet ? cleanPayload : nil,
            subRule: action == .subRule ? cleanTarget : nil)
    }
}

/// One named sub-rule list (core `sub-rules:`, upstream
/// ClashConfig.subRules is `List<String>` raw lines — the editor
/// keeps them structured here and buildConfigYAML renders them).
struct CustomProfileSubRule: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var rules: [CustomProfileRule]

    init(id: String = UUID().uuidString, name: String = "", rules: [CustomProfileRule] = []) {
        self.id = id
        self.name = name
        self.rules = rules
    }

    enum CodingKeys: String, CodingKey { case id, name, rules }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        rules = try c.decodeIfPresent([CustomProfileRule].self, forKey: .rules) ?? []
    }

    /// Raw lines for the `sub-rules:` map, in upstream's shape:
    /// `name: [lines...]`.
    var yamlLines: [String] { rules.map(\.yamlLine) }
}

// MARK: - Providers (upstream: profileProviders + ClashProvider)
//
// Upstream keeps proxy providers as real URL Profiles referenced BY
// NAME (CustomProfileData.proxyProviders is a Set<String>; the
// definition is injected at build time from the profile's file) and
// rule providers as ClashProvider records referenced by label.
// This model stores the reference the same way: a name + where the
// content comes from (an http URL the core fetches, a file path, or
// a linked app record). The YAML entry is rendered from the
// reference — the core, not the app, downloads http providers.

enum CustomProfileProviderKind: String, Codable {
    case http
    case file
}

/// The health-check block (upstream ProviderHealthCheck,
/// clash_config.dart:1693-1704).
struct CustomProfileProviderHealthCheck: Codable, Equatable {
    var url: String?
    var interval: Int?
    var timeout: Int?
    var lazy: Bool?
    var expectedStatus: String?

    init(url: String? = nil, interval: Int? = nil, timeout: Int? = nil,
         lazy: Bool? = nil, expectedStatus: String? = nil) {
        self.url = url
        self.interval = interval
        self.timeout = timeout
        self.lazy = lazy
        self.expectedStatus = expectedStatus
    }

    var isEmpty: Bool {
        url == nil && interval == nil && timeout == nil && lazy == nil && expectedStatus == nil
    }
}

/// The `override:` block (upstream ProviderOverride,
/// clash_config.dart:1707-1718) — the only override keys upstream
/// offers for a proxy provider.
struct CustomProfileProviderOverride: Codable, Equatable {
    var additionalPrefix: String?
    var additionalSuffix: String?
    var udp: Bool?
    var skipCertVerify: Bool?
    var ipVersion: String?

    init(additionalPrefix: String? = nil, additionalSuffix: String? = nil,
         udp: Bool? = nil, skipCertVerify: Bool? = nil, ipVersion: String? = nil) {
        self.additionalPrefix = additionalPrefix
        self.additionalSuffix = additionalSuffix
        self.udp = udp
        self.skipCertVerify = skipCertVerify
        self.ipVersion = ipVersion
    }

    var isEmpty: Bool {
        additionalPrefix == nil && additionalSuffix == nil && udp == nil
            && skipCertVerify == nil && ipVersion == nil
    }
}

/// Per-provider options (upstream ProxyProviderOptions,
/// clash_config.dart:1724-1748). Proxy providers only; rule
/// providers carry behavior/format instead (below).
struct CustomProfileProviderOptions: Codable, Equatable {
    var healthCheck: CustomProfileProviderHealthCheck
    var filter: String?
    var excludeFilter: String?
    var proxyOverride: CustomProfileProviderOverride

    init(healthCheck: CustomProfileProviderHealthCheck = CustomProfileProviderHealthCheck(),
         filter: String? = nil, excludeFilter: String? = nil,
         proxyOverride: CustomProfileProviderOverride = CustomProfileProviderOverride()) {
        self.healthCheck = healthCheck
        self.filter = filter
        self.excludeFilter = excludeFilter
        self.proxyOverride = proxyOverride
    }

    enum CodingKeys: String, CodingKey {
        case healthCheck, filter, excludeFilter, proxyOverride
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        healthCheck = try c.decodeIfPresent(CustomProfileProviderHealthCheck.self, forKey: .healthCheck) ?? CustomProfileProviderHealthCheck()
        filter = try c.decodeIfPresent(String.self, forKey: .filter)
        excludeFilter = try c.decodeIfPresent(String.self, forKey: .excludeFilter)
        proxyOverride = try c.decodeIfPresent(CustomProfileProviderOverride.self, forKey: .proxyOverride) ?? CustomProfileProviderOverride()
    }

    var isEmpty: Bool {
        healthCheck.isEmpty && filter == nil && excludeFilter == nil && proxyOverride.isEmpty
    }

    /// The option fragment merged into the provider's YAML entry
    /// (upstream ProxyProviderOptions.definition): a health check
    /// without a URL never runs, so a set health check always
    /// carries a URL (upstream defaults it to the test URL).
    func definitionPairs(defaultTestURL: String) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        if !healthCheck.isEmpty {
            var hc: [(String, CustomProfileYamlValue)] = [("enable", .bool(true))]
            let healthURL: String
            if let url = healthCheck.url, !url.isEmpty {
                healthURL = url
            } else {
                healthURL = defaultTestURL
            }
            hc.append(("url", .string(healthURL)))
            if let interval = healthCheck.interval { hc.append(("interval", .int(interval))) }
            if let timeout = healthCheck.timeout { hc.append(("timeout", .int(timeout))) }
            if let lazy = healthCheck.lazy { hc.append(("lazy", .bool(lazy))) }
            if let expected = healthCheck.expectedStatus, !expected.isEmpty {
                hc.append(("expected-status", .string(expected)))
            }
            out.append(("health-check", .map(hc)))
        }
        if let filter, !filter.isEmpty { out.append(("filter", .string(filter))) }
        if let excludeFilter, !excludeFilter.isEmpty { out.append(("exclude-filter", .string(excludeFilter))) }
        if !proxyOverride.isEmpty {
            var ov: [(String, CustomProfileYamlValue)] = []
            if let value = proxyOverride.additionalPrefix, !value.isEmpty {
                ov.append(("additional-prefix", .string(value)))
            }
            if let value = proxyOverride.additionalSuffix, !value.isEmpty {
                ov.append(("additional-suffix", .string(value)))
            }
            if let udp = proxyOverride.udp { ov.append(("udp", .bool(udp))) }
            if let skip = proxyOverride.skipCertVerify { ov.append(("skip-cert-verify", .bool(skip))) }
            if let version = proxyOverride.ipVersion, !version.isEmpty {
                ov.append(("ip-version", .string(version)))
            }
            if !ov.isEmpty { out.append(("override", .map(ov))) }
        }
        return out
    }
}

/// One referenced provider. `isRuleProvider` is implied by which
/// array on CustomProfile holds it (proxyProviders vs
/// ruleProviders); the struct itself is shared because the two
/// shapes differ only in behavior/format vs options.
struct CustomProfileProviderRef: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var kind: CustomProfileProviderKind
    /// http source (kind == .http). The core fetches it.
    var url: String?
    /// file source (kind == .file): absolute path, or nil when it
    /// is resolved at build time from a linked record below.
    var path: String?
    var interval: Int?
    /// Rule providers only: mihomo `behavior` (domain / ipcidr /
    /// classical) and `format` (yaml / text / mrs). The core
    /// REQUIRES behavior — buildConfigYAML writes `classical`
    /// when it is unset. `domain-set` is NOT a valid format
    /// upstream (migration converts it to text + a warning).
    var behavior: String?
    var format: String?
    /// Proxy providers only (upstream ProxyProviderOptions).
    var options: CustomProfileProviderOptions?
    /// Proxy providers: the real URL Profile this reference
    /// points at (upstream profileProviders map, name -> profile).
    /// At build time the entry becomes `type: file` with this
    /// profile's YAML path — upstream's injection, not a bake.
    var linkedProfileId: UUID?
    /// Rule providers: the ClashProvider record this reference
    /// points at (upstream clashProviders, by label).
    var linkedClashProviderId: UUID?

    init(id: String = UUID().uuidString, name: String = "",
         kind: CustomProfileProviderKind = .http, url: String? = nil,
         path: String? = nil, interval: Int? = nil,
         behavior: String? = nil, format: String? = nil,
         options: CustomProfileProviderOptions? = nil,
         linkedProfileId: UUID? = nil, linkedClashProviderId: UUID? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.url = url
        self.path = path
        self.interval = interval
        self.behavior = behavior
        self.format = format
        self.options = options
        self.linkedProfileId = linkedProfileId
        self.linkedClashProviderId = linkedClashProviderId
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, url, path, interval, behavior, format,
             options, linkedProfileId, linkedClashProviderId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try c.decodeIfPresent(CustomProfileProviderKind.self, forKey: .kind) ?? .http
        url = try c.decodeIfPresent(String.self, forKey: .url)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        interval = try c.decodeIfPresent(Int.self, forKey: .interval)
        behavior = try c.decodeIfPresent(String.self, forKey: .behavior)
        format = try c.decodeIfPresent(String.self, forKey: .format)
        options = try c.decodeIfPresent(CustomProfileProviderOptions.self, forKey: .options)
        linkedProfileId = try c.decodeIfPresent(UUID.self, forKey: .linkedProfileId)
        linkedClashProviderId = try c.decodeIfPresent(UUID.self, forKey: .linkedClashProviderId)
    }

    /// Whether the core could actually read this provider:
    /// http needs a URL; file needs a resolved path or a stored
    /// path. Used by buildConfigYAML to fail loudly instead of
    /// emitting an entry the core would reject whole.
    func hasReadableSource(resolvedPath: String?) -> Bool {
        if kind == .file || resolvedPath != nil {
            guard let path = resolvedPath ?? self.path else { return false }
            return !path.isEmpty
        }
        guard let url else { return false }
        return !url.isEmpty
    }

    /// The YAML entry for this provider. `resolvedPath` is the
    /// absolute file path when the content comes from a linked
    /// app record (proxy profile / ClashProvider file / a
    /// migration-written payload file); it wins over `path`.
    /// `isRuleProvider` selects the rule shape (behavior/format)
    /// vs the proxy shape (options). `defaultTestURL` fills a
    /// health-check URL the way upstream does.
    func definitionPairs(isRuleProvider: Bool, resolvedPath: String?,
                         defaultTestURL: String) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        let filePath = resolvedPath ?? path
        if kind == .file || filePath != nil {
            out.append(("type", .string("file")))
            if let filePath, !filePath.isEmpty { out.append(("path", .string(filePath))) }
        } else {
            out.append(("type", .string("http")))
            if let url, !url.isEmpty { out.append(("url", .string(url))) }
        }
        if let interval, interval != 0 { out.append(("interval", .int(interval))) }
        if isRuleProvider {
            // The core rejects a rule provider without behavior.
            let behaviorValue: String
            if let behavior, !behavior.isEmpty {
                behaviorValue = behavior
            } else {
                behaviorValue = "classical"
            }
            out.append(("behavior", .string(behaviorValue)))
            if let format, !format.isEmpty { out.append(("format", .string(format))) }
        } else if let options {
            out.append(contentsOf: options.definitionPairs(defaultTestURL: defaultTestURL))
        }
        return out
    }
}

// MARK: - Overrides (upstream ProfileOverrides, clash_config.dart:1638-1677)
//
// Upstream stores the full Dns / Ntp / Sniffer / Tun values PLUS an
// explicit set of override keys: a key in the set is written into
// the built config, a key outside it is not — even when its value
// differs from the default. The editor's "+ 添加设置项" adds a key
// to the set; removing the row removes the key. A custom profile
// brings no DNS section of its own, so it runs on the app's
// baseline DNS keys (enable / enhanced-mode / nameserver,
// clash_config.dart:22-26) unless its own `enable` turns it off
// (ProfileOverridesExt.customDnsEnabled); on iOS the global DNS
// overlay supplies that baseline at apply time, so
// buildConfigYAML only emits the keys this profile sets.

// --- DNS (31 keys, DnsOverrideKey enum/enum.dart:245-276) ---

enum CustomProfileDnsKey: String, Codable, CaseIterable {
    case enable = "enable"
    case listen = "listen"
    case listenRoutingMark = "listen-routing-mark"
    case useHosts = "use-hosts"
    case useSystemHosts = "use-system-hosts"
    case ipv6 = "ipv6"
    case ipv6Timeout = "ipv6-timeout"
    case respectRules = "respect-rules"
    case preferH3 = "prefer-h3"
    case cacheAlgorithm = "cache-algorithm"
    case cacheMaxSize = "cache-max-size"
    case enhancedMode = "enhanced-mode"
    case fakeIpRange = "fake-ip-range"
    case fakeIpRange6 = "fake-ip-range6"
    case fakeIpFilter = "fake-ip-filter"
    case fakeIpFilterMode = "fake-ip-filter-mode"
    case fakeIpTtl = "fake-ip-ttl"
    case defaultNameserver = "default-nameserver"
    case nameserverPolicy = "nameserver-policy"
    case nameserver = "nameserver"
    case fallback = "fallback"
    case fallbackLazyQuery = "fallback-lazy-query"
    case proxyServerNameserver = "proxy-server-nameserver"
    case proxyServerNameserverPolicy = "proxy-server-nameserver-policy"
    case directNameserver = "direct-nameserver"
    case directNameserverFollowPolicy = "direct-nameserver-follow-policy"
    case fallbackFilterGeoip = "fallback-filter.geoip"
    case fallbackFilterGeoipCode = "fallback-filter.geoip-code"
    case fallbackFilterGeosite = "fallback-filter.geosite"
    case fallbackFilterIpcidr = "fallback-filter.ipcidr"
    case fallbackFilterDomain = "fallback-filter.domain"
}

struct CustomProfileDnsFallbackFilter: Codable, Equatable {
    var geoip: Bool?
    var geoipCode: String?
    var geosite: [String]?
    var ipcidr: [String]?
    var domain: [String]?

    init(geoip: Bool? = nil, geoipCode: String? = nil, geosite: [String]? = nil,
         ipcidr: [String]? = nil, domain: [String]? = nil) {
        self.geoip = geoip
        self.geoipCode = geoipCode
        self.geosite = geosite
        self.ipcidr = ipcidr
        self.domain = domain
    }
}

/// Per-profile DNS values (upstream Dns, clash_config.dart:1224-1292).
/// Every field is optional: nil = that key is not overridden.
/// An explicit false IS an override — nil vs false is "follow the
/// profile" vs "turn this off for this profile".
struct CustomProfileDns: Codable, Equatable {
    var enable: Bool?
    var listen: String?
    var listenRoutingMark: Int?
    var preferH3: Bool?
    var useHosts: Bool?
    var useSystemHosts: Bool?
    var respectRules: Bool?
    var ipv6: Bool?
    var ipv6Timeout: Int?
    var cacheAlgorithm: String?
    var cacheMaxSize: Int?
    var defaultNameserver: [String]?
    var enhancedMode: String?
    var fakeIpRange: String?
    var fakeIpRange6: String?
    var fakeIpFilter: [String]?
    var fakeIpFilterMode: String?
    var fakeIpTtl: Int?
    var nameserverPolicy: [String: String]?
    var nameserver: [String]?
    var fallback: [String]?
    var fallbackLazyQuery: Bool?
    var proxyServerNameserver: [String]?
    var proxyServerNameserverPolicy: [String: String]?
    var directNameserver: [String]?
    var directNameserverFollowPolicy: Bool?
    var fallbackFilter: CustomProfileDnsFallbackFilter?

    init(enable: Bool? = nil, listen: String? = nil, listenRoutingMark: Int? = nil,
         preferH3: Bool? = nil, useHosts: Bool? = nil, useSystemHosts: Bool? = nil,
         respectRules: Bool? = nil, ipv6: Bool? = nil, ipv6Timeout: Int? = nil,
         cacheAlgorithm: String? = nil, cacheMaxSize: Int? = nil,
         defaultNameserver: [String]? = nil, enhancedMode: String? = nil,
         fakeIpRange: String? = nil, fakeIpRange6: String? = nil,
         fakeIpFilter: [String]? = nil, fakeIpFilterMode: String? = nil,
         fakeIpTtl: Int? = nil, nameserverPolicy: [String: String]? = nil,
         nameserver: [String]? = nil, fallback: [String]? = nil,
         fallbackLazyQuery: Bool? = nil, proxyServerNameserver: [String]? = nil,
         proxyServerNameserverPolicy: [String: String]? = nil,
         directNameserver: [String]? = nil, directNameserverFollowPolicy: Bool? = nil,
         fallbackFilter: CustomProfileDnsFallbackFilter? = nil) {
        self.enable = enable
        self.listen = listen
        self.listenRoutingMark = listenRoutingMark
        self.preferH3 = preferH3
        self.useHosts = useHosts
        self.useSystemHosts = useSystemHosts
        self.respectRules = respectRules
        self.ipv6 = ipv6
        self.ipv6Timeout = ipv6Timeout
        self.cacheAlgorithm = cacheAlgorithm
        self.cacheMaxSize = cacheMaxSize
        self.defaultNameserver = defaultNameserver
        self.enhancedMode = enhancedMode
        self.fakeIpRange = fakeIpRange
        self.fakeIpRange6 = fakeIpRange6
        self.fakeIpFilter = fakeIpFilter
        self.fakeIpFilterMode = fakeIpFilterMode
        self.fakeIpTtl = fakeIpTtl
        self.nameserverPolicy = nameserverPolicy
        self.nameserver = nameserver
        self.fallback = fallback
        self.fallbackLazyQuery = fallbackLazyQuery
        self.proxyServerNameserver = proxyServerNameserver
        self.proxyServerNameserverPolicy = proxyServerNameserverPolicy
        self.directNameserver = directNameserver
        self.directNameserverFollowPolicy = directNameserverFollowPolicy
        self.fallbackFilter = fallbackFilter
    }

    /// The keys whose value is actually set (used by migration to
    /// rebuild the override-key set from old all-optional data).
    var setKeys: Set<CustomProfileDnsKey> {
        var keys = Set<CustomProfileDnsKey>()
        if enable != nil { keys.insert(.enable) }
        if listen != nil { keys.insert(.listen) }
        if listenRoutingMark != nil { keys.insert(.listenRoutingMark) }
        if preferH3 != nil { keys.insert(.preferH3) }
        if useHosts != nil { keys.insert(.useHosts) }
        if useSystemHosts != nil { keys.insert(.useSystemHosts) }
        if respectRules != nil { keys.insert(.respectRules) }
        if ipv6 != nil { keys.insert(.ipv6) }
        if ipv6Timeout != nil { keys.insert(.ipv6Timeout) }
        if cacheAlgorithm != nil { keys.insert(.cacheAlgorithm) }
        if cacheMaxSize != nil { keys.insert(.cacheMaxSize) }
        if defaultNameserver != nil { keys.insert(.defaultNameserver) }
        if enhancedMode != nil { keys.insert(.enhancedMode) }
        if fakeIpRange != nil { keys.insert(.fakeIpRange) }
        if fakeIpRange6 != nil { keys.insert(.fakeIpRange6) }
        if fakeIpFilter != nil { keys.insert(.fakeIpFilter) }
        if fakeIpFilterMode != nil { keys.insert(.fakeIpFilterMode) }
        if fakeIpTtl != nil { keys.insert(.fakeIpTtl) }
        if nameserverPolicy != nil { keys.insert(.nameserverPolicy) }
        if nameserver != nil { keys.insert(.nameserver) }
        if fallback != nil { keys.insert(.fallback) }
        if fallbackLazyQuery != nil { keys.insert(.fallbackLazyQuery) }
        if proxyServerNameserver != nil { keys.insert(.proxyServerNameserver) }
        if proxyServerNameserverPolicy != nil { keys.insert(.proxyServerNameserverPolicy) }
        if directNameserver != nil { keys.insert(.directNameserver) }
        if directNameserverFollowPolicy != nil { keys.insert(.directNameserverFollowPolicy) }
        if let filter = fallbackFilter {
            if filter.geoip != nil { keys.insert(.fallbackFilterGeoip) }
            if filter.geoipCode != nil { keys.insert(.fallbackFilterGeoipCode) }
            if filter.geosite != nil { keys.insert(.fallbackFilterGeosite) }
            if filter.ipcidr != nil { keys.insert(.fallbackFilterIpcidr) }
            if filter.domain != nil { keys.insert(.fallbackFilterDomain) }
        }
        return keys
    }

    /// The `dns:` fragment for exactly `keys` (upstream
    /// Dns.overrideJson). Keys outside the set are not emitted,
    /// even when a value is stored.
    func yamlPairs(for keys: Set<CustomProfileDnsKey>) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        func add<T>(_ key: CustomProfileDnsKey, _ value: T?, _ make: (T) -> CustomProfileYamlValue) {
            guard keys.contains(key), let value else { return }
            out.append((key.rawValue, make(value)))
        }
        add(.enable, enable) { .bool($0) }
        add(.listen, listen) { .string($0) }
        add(.listenRoutingMark, listenRoutingMark) { .int($0) }
        add(.preferH3, preferH3) { .bool($0) }
        add(.useHosts, useHosts) { .bool($0) }
        add(.useSystemHosts, useSystemHosts) { .bool($0) }
        add(.respectRules, respectRules) { .bool($0) }
        add(.ipv6, ipv6) { .bool($0) }
        add(.ipv6Timeout, ipv6Timeout) { .int($0) }
        add(.cacheAlgorithm, cacheAlgorithm) { .string($0) }
        add(.cacheMaxSize, cacheMaxSize) { .int($0) }
        add(.defaultNameserver, defaultNameserver) { .strings($0) }
        add(.enhancedMode, enhancedMode) { .string($0) }
        add(.fakeIpRange, fakeIpRange) { .string($0) }
        add(.fakeIpRange6, fakeIpRange6) { .string($0) }
        add(.fakeIpFilter, fakeIpFilter) { .strings($0) }
        add(.fakeIpFilterMode, fakeIpFilterMode) { .string($0) }
        add(.fakeIpTtl, fakeIpTtl) { .int($0) }
        add(.nameserverPolicy, nameserverPolicy) { .stringMap($0.sorted(by: { $0.key < $1.key })) }
        add(.nameserver, nameserver) { .strings($0) }
        add(.fallback, fallback) { .strings($0) }
        add(.fallbackLazyQuery, fallbackLazyQuery) { .bool($0) }
        add(.proxyServerNameserver, proxyServerNameserver) { .strings($0) }
        add(.proxyServerNameserverPolicy, proxyServerNameserverPolicy) { .stringMap($0.sorted(by: { $0.key < $1.key })) }
        add(.directNameserver, directNameserver) { .strings($0) }
        add(.directNameserverFollowPolicy, directNameserverFollowPolicy) { .bool($0) }
        if keys.contains(.fallbackFilterGeoip) || keys.contains(.fallbackFilterGeoipCode)
            || keys.contains(.fallbackFilterGeosite) || keys.contains(.fallbackFilterIpcidr)
            || keys.contains(.fallbackFilterDomain) {
            var filter: [(String, CustomProfileYamlValue)] = []
            if keys.contains(.fallbackFilterGeoip), let value = fallbackFilter?.geoip {
                filter.append(("geoip", .bool(value)))
            }
            if keys.contains(.fallbackFilterGeoipCode), let value = fallbackFilter?.geoipCode {
                filter.append(("geoip-code", .string(value)))
            }
            if keys.contains(.fallbackFilterGeosite), let value = fallbackFilter?.geosite {
                filter.append(("geosite", .strings(value)))
            }
            if keys.contains(.fallbackFilterIpcidr), let value = fallbackFilter?.ipcidr {
                filter.append(("ipcidr", .strings(value)))
            }
            if keys.contains(.fallbackFilterDomain), let value = fallbackFilter?.domain {
                filter.append(("domain", .strings(value)))
            }
            if !filter.isEmpty { out.append(("fallback-filter", .map(filter))) }
        }
        return out
    }
}

// --- NTP (6 keys, NtpOverrideKey enum/enum.dart:307-313) ---

enum CustomProfileNtpKey: String, Codable, CaseIterable {
    case enable = "enable"
    case server = "server"
    case port = "port"
    case interval = "interval"
    case dialerProxy = "dialer-proxy"
    case writeToSystem = "write-to-system"
}

struct CustomProfileNtp: Codable, Equatable {
    var enable: Bool?
    var server: String?
    var port: Int?
    var interval: Int?
    var dialerProxy: String?
    var writeToSystem: Bool?

    init(enable: Bool? = nil, server: String? = nil, port: Int? = nil,
         interval: Int? = nil, dialerProxy: String? = nil, writeToSystem: Bool? = nil) {
        self.enable = enable
        self.server = server
        self.port = port
        self.interval = interval
        self.dialerProxy = dialerProxy
        self.writeToSystem = writeToSystem
    }

    var setKeys: Set<CustomProfileNtpKey> {
        var keys = Set<CustomProfileNtpKey>()
        if enable != nil { keys.insert(.enable) }
        if server != nil { keys.insert(.server) }
        if port != nil { keys.insert(.port) }
        if interval != nil { keys.insert(.interval) }
        if dialerProxy != nil { keys.insert(.dialerProxy) }
        if writeToSystem != nil { keys.insert(.writeToSystem) }
        return keys
    }

    func yamlPairs(for keys: Set<CustomProfileNtpKey>) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        if keys.contains(.enable), let value = enable { out.append(("enable", .bool(value))) }
        if keys.contains(.server), let value = server { out.append(("server", .string(value))) }
        if keys.contains(.port), let value = port { out.append(("port", .int(value))) }
        if keys.contains(.interval), let value = interval { out.append(("interval", .int(value))) }
        if keys.contains(.dialerProxy), let value = dialerProxy { out.append(("dialer-proxy", .string(value))) }
        if keys.contains(.writeToSystem), let value = writeToSystem { out.append(("write-to-system", .bool(value))) }
        return out
    }
}

// --- Sniffer (11 keys, SnifferOverrideKey enum/enum.dart:322-333) ---

enum CustomProfileSnifferKey: String, Codable, CaseIterable {
    case enable = "enable"
    case overrideDestination = "override-destination"
    case forceDnsMapping = "force-dns-mapping"
    case parsePureIp = "parse-pure-ip"
    case forceDomain = "force-domain"
    case skipDomain = "skip-domain"
    case skipSrcAddress = "skip-src-address"
    case skipDstAddress = "skip-dst-address"
    case sniffHttp = "sniff.HTTP"
    case sniffTls = "sniff.TLS"
    case sniffQuic = "sniff.QUIC"
}

/// One protocol's sniff config (upstream SnifferConfig,
/// clash_config.dart:1035-1044): ports (empty = the protocol's
/// standard port) and override-destination (nil = inherit the
/// section's). Defined here instead of reusing SniffProtocolConfig
/// so this model stays self-contained.
struct CustomProfileSniffProtocol: Codable, Equatable {
    var ports: [String]
    var overrideDestination: Bool?

    init(ports: [String] = [], overrideDestination: Bool? = nil) {
        self.ports = ports
        self.overrideDestination = overrideDestination
    }

    enum CodingKeys: String, CodingKey { case ports, overrideDestination }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ports = try c.decodeIfPresent([String].self, forKey: .ports) ?? []
        overrideDestination = try c.decodeIfPresent(Bool.self, forKey: .overrideDestination)
    }

    var yamlValue: CustomProfileYamlValue {
        var pairs: [(String, CustomProfileYamlValue)] = [("ports", .strings(ports))]
        if let overrideDestination { pairs.append(("override-destination", .bool(overrideDestination))) }
        return .map(pairs)
    }
}

struct CustomProfileSniffer: Codable, Equatable {
    var enable: Bool?
    var overrideDestination: Bool?
    var forceDnsMapping: Bool?
    var parsePureIp: Bool?
    var forceDomain: [String]?
    var skipDomain: [String]?
    var skipSrcAddress: [String]?
    var skipDstAddress: [String]?
    var sniffHttp: CustomProfileSniffProtocol
    var sniffTls: CustomProfileSniffProtocol
    var sniffQuic: CustomProfileSniffProtocol

    init(enable: Bool? = nil, overrideDestination: Bool? = nil,
         forceDnsMapping: Bool? = nil, parsePureIp: Bool? = nil,
         forceDomain: [String]? = nil, skipDomain: [String]? = nil,
         skipSrcAddress: [String]? = nil, skipDstAddress: [String]? = nil,
         sniffHttp: CustomProfileSniffProtocol = CustomProfileSniffProtocol(),
         sniffTls: CustomProfileSniffProtocol = CustomProfileSniffProtocol(),
         sniffQuic: CustomProfileSniffProtocol = CustomProfileSniffProtocol()) {
        self.enable = enable
        self.overrideDestination = overrideDestination
        self.forceDnsMapping = forceDnsMapping
        self.parsePureIp = parsePureIp
        self.forceDomain = forceDomain
        self.skipDomain = skipDomain
        self.skipSrcAddress = skipSrcAddress
        self.skipDstAddress = skipDstAddress
        self.sniffHttp = sniffHttp
        self.sniffTls = sniffTls
        self.sniffQuic = sniffQuic
    }

    enum CodingKeys: String, CodingKey {
        case enable, overrideDestination, forceDnsMapping, parsePureIp,
             forceDomain, skipDomain, skipSrcAddress, skipDstAddress,
             sniffHttp, sniffTls, sniffQuic
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enable = try c.decodeIfPresent(Bool.self, forKey: .enable)
        overrideDestination = try c.decodeIfPresent(Bool.self, forKey: .overrideDestination)
        forceDnsMapping = try c.decodeIfPresent(Bool.self, forKey: .forceDnsMapping)
        parsePureIp = try c.decodeIfPresent(Bool.self, forKey: .parsePureIp)
        forceDomain = try c.decodeIfPresent([String].self, forKey: .forceDomain)
        skipDomain = try c.decodeIfPresent([String].self, forKey: .skipDomain)
        skipSrcAddress = try c.decodeIfPresent([String].self, forKey: .skipSrcAddress)
        skipDstAddress = try c.decodeIfPresent([String].self, forKey: .skipDstAddress)
        sniffHttp = try c.decodeIfPresent(CustomProfileSniffProtocol.self, forKey: .sniffHttp) ?? CustomProfileSniffProtocol()
        sniffTls = try c.decodeIfPresent(CustomProfileSniffProtocol.self, forKey: .sniffTls) ?? CustomProfileSniffProtocol()
        sniffQuic = try c.decodeIfPresent(CustomProfileSniffProtocol.self, forKey: .sniffQuic) ?? CustomProfileSniffProtocol()
    }

    var setKeys: Set<CustomProfileSnifferKey> {
        var keys = Set<CustomProfileSnifferKey>()
        if enable != nil { keys.insert(.enable) }
        if overrideDestination != nil { keys.insert(.overrideDestination) }
        if forceDnsMapping != nil { keys.insert(.forceDnsMapping) }
        if parsePureIp != nil { keys.insert(.parsePureIp) }
        if forceDomain != nil { keys.insert(.forceDomain) }
        if skipDomain != nil { keys.insert(.skipDomain) }
        if skipSrcAddress != nil { keys.insert(.skipSrcAddress) }
        if skipDstAddress != nil { keys.insert(.skipDstAddress) }
        if !sniffHttp.ports.isEmpty || sniffHttp.overrideDestination != nil { keys.insert(.sniffHttp) }
        if !sniffTls.ports.isEmpty || sniffTls.overrideDestination != nil { keys.insert(.sniffTls) }
        if !sniffQuic.ports.isEmpty || sniffQuic.overrideDestination != nil { keys.insert(.sniffQuic) }
        return keys
    }

    func yamlPairs(for keys: Set<CustomProfileSnifferKey>) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        if keys.contains(.enable), let value = enable { out.append(("enable", .bool(value))) }
        if keys.contains(.overrideDestination), let value = overrideDestination {
            out.append(("override-destination", .bool(value)))
        }
        if keys.contains(.forceDnsMapping), let value = forceDnsMapping {
            out.append(("force-dns-mapping", .bool(value)))
        }
        if keys.contains(.parsePureIp), let value = parsePureIp { out.append(("parse-pure-ip", .bool(value))) }
        if keys.contains(.forceDomain), let value = forceDomain { out.append(("force-domain", .strings(value))) }
        if keys.contains(.skipDomain), let value = skipDomain { out.append(("skip-domain", .strings(value))) }
        if keys.contains(.skipSrcAddress), let value = skipSrcAddress { out.append(("skip-src-address", .strings(value))) }
        if keys.contains(.skipDstAddress), let value = skipDstAddress { out.append(("skip-dst-address", .strings(value))) }
        var sniff: [(String, CustomProfileYamlValue)] = []
        if keys.contains(.sniffHttp) { sniff.append(("HTTP", sniffHttp.yamlValue)) }
        if keys.contains(.sniffTls) { sniff.append(("TLS", sniffTls.yamlValue)) }
        if keys.contains(.sniffQuic) { sniff.append(("QUIC", sniffQuic.yamlValue)) }
        if !sniff.isEmpty { out.append(("sniff", .map(sniff))) }
        return out
    }
}

// --- TUN (14 upstream keys, TunOverrideKey enum/enum.dart:346-360) ---
//
// Upstream shows TUN only on desktop (custom.dart:82 `showsTun:
// system.isDesktop`) — there is NO TUN row on iOS. The model
// still stores TUN (ProfileTun, clash_config.dart:1548-1596) so a
// migrated profile does not lose the data; the editor (Package C)
// must NOT offer a TUN row on iOS. `enable` / `stack` are NOT
// upstream ProfileTun keys — they are stored-only extras carried
// from the old model (upstream Tun has them); they are emitted
// into the built YAML but have no iOS surface.

enum CustomProfileTunKey: String, Codable, CaseIterable {
    case enable = "enable"
    case stack = "stack"
    case mtu = "mtu"
    case congestionController = "congestion-controller"
    case strictRoute = "strict-route"
    case routeAddress = "route-address"
    case routeExcludeAddress = "route-exclude-address"
    case dnsHijack = "dns-hijack"
    case udpTimeout = "udp-timeout"
    case disableIcmpForwarding = "disable-icmp-forwarding"
    case includeInterface = "include-interface"
    case excludeInterface = "exclude-interface"
    case includeUid = "include-uid"
    case excludeUid = "exclude-uid"
    case excludeSrcPort = "exclude-src-port"
    case excludeDstPort = "exclude-dst-port"

    /// The 14 keys upstream's TunOverrideKey knows. `enable` /
    /// `stack` are stored-only (see above).
    var isUpstreamKey: Bool { self != .enable && self != .stack }
}

struct CustomProfileTun: Codable, Equatable {
    var enable: Bool?
    var stack: String?
    var mtu: Int?
    var congestionController: String?
    var strictRoute: Bool?
    var routeAddress: [String]?
    var routeExcludeAddress: [String]?
    var dnsHijack: [String]?
    var udpTimeout: Int?
    var disableIcmpForwarding: Bool?
    var includeInterface: [String]?
    var excludeInterface: [String]?
    var includeUid: [Int]?
    var excludeUid: [Int]?
    var excludeSrcPort: [Int]?
    var excludeDstPort: [Int]?

    init(enable: Bool? = nil, stack: String? = nil, mtu: Int? = nil,
         congestionController: String? = nil, strictRoute: Bool? = nil,
         routeAddress: [String]? = nil, routeExcludeAddress: [String]? = nil,
         dnsHijack: [String]? = nil, udpTimeout: Int? = nil,
         disableIcmpForwarding: Bool? = nil,
         includeInterface: [String]? = nil, excludeInterface: [String]? = nil,
         includeUid: [Int]? = nil, excludeUid: [Int]? = nil,
         excludeSrcPort: [Int]? = nil, excludeDstPort: [Int]? = nil) {
        self.enable = enable
        self.stack = stack
        self.mtu = mtu
        self.congestionController = congestionController
        self.strictRoute = strictRoute
        self.routeAddress = routeAddress
        self.routeExcludeAddress = routeExcludeAddress
        self.dnsHijack = dnsHijack
        self.udpTimeout = udpTimeout
        self.disableIcmpForwarding = disableIcmpForwarding
        self.includeInterface = includeInterface
        self.excludeInterface = excludeInterface
        self.includeUid = includeUid
        self.excludeUid = excludeUid
        self.excludeSrcPort = excludeSrcPort
        self.excludeDstPort = excludeDstPort
    }

    var setKeys: Set<CustomProfileTunKey> {
        var keys = Set<CustomProfileTunKey>()
        if enable != nil { keys.insert(.enable) }
        if stack != nil { keys.insert(.stack) }
        if mtu != nil { keys.insert(.mtu) }
        if congestionController != nil { keys.insert(.congestionController) }
        if strictRoute != nil { keys.insert(.strictRoute) }
        if routeAddress != nil { keys.insert(.routeAddress) }
        if routeExcludeAddress != nil { keys.insert(.routeExcludeAddress) }
        if dnsHijack != nil { keys.insert(.dnsHijack) }
        if udpTimeout != nil { keys.insert(.udpTimeout) }
        if disableIcmpForwarding != nil { keys.insert(.disableIcmpForwarding) }
        if includeInterface != nil { keys.insert(.includeInterface) }
        if excludeInterface != nil { keys.insert(.excludeInterface) }
        if includeUid != nil { keys.insert(.includeUid) }
        if excludeUid != nil { keys.insert(.excludeUid) }
        if excludeSrcPort != nil { keys.insert(.excludeSrcPort) }
        if excludeDstPort != nil { keys.insert(.excludeDstPort) }
        return keys
    }

    func yamlPairs(for keys: Set<CustomProfileTunKey>) -> [(String, CustomProfileYamlValue)] {
        var out: [(String, CustomProfileYamlValue)] = []
        if keys.contains(.enable), let value = enable { out.append(("enable", .bool(value))) }
        if keys.contains(.stack), let value = stack { out.append(("stack", .string(value))) }
        if keys.contains(.mtu), let value = mtu { out.append(("mtu", .int(value))) }
        if keys.contains(.congestionController), let value = congestionController {
            out.append(("congestion-controller", .string(value)))
        }
        if keys.contains(.strictRoute), let value = strictRoute { out.append(("strict-route", .bool(value))) }
        if keys.contains(.routeAddress), let value = routeAddress { out.append(("route-address", .strings(value))) }
        if keys.contains(.routeExcludeAddress), let value = routeExcludeAddress {
            out.append(("route-exclude-address", .strings(value)))
        }
        if keys.contains(.dnsHijack), let value = dnsHijack { out.append(("dns-hijack", .strings(value))) }
        if keys.contains(.udpTimeout), let value = udpTimeout { out.append(("udp-timeout", .int(value))) }
        if keys.contains(.disableIcmpForwarding), let value = disableIcmpForwarding {
            out.append(("disable-icmp-forwarding", .bool(value)))
        }
        if keys.contains(.includeInterface), let value = includeInterface {
            out.append(("include-interface", .strings(value)))
        }
        if keys.contains(.excludeInterface), let value = excludeInterface {
            out.append(("exclude-interface", .strings(value)))
        }
        if keys.contains(.includeUid), let value = includeUid { out.append(("include-uid", .ints(value))) }
        if keys.contains(.excludeUid), let value = excludeUid { out.append(("exclude-uid", .ints(value))) }
        if keys.contains(.excludeSrcPort), let value = excludeSrcPort { out.append(("exclude-src-port", .ints(value))) }
        if keys.contains(.excludeDstPort), let value = excludeDstPort { out.append(("exclude-dst-port", .ints(value))) }
        return out
    }
}

/// The per-profile overrides (upstream ProfileOverrides). Provider
/// options live on CustomProfileProviderRef.options instead of a
/// separate map here — same data, keyed the same way (by provider
/// name) when the YAML is built.
struct CustomProfileOverrides: Codable, Equatable {
    var dns: CustomProfileDns
    var dnsKeys: Set<CustomProfileDnsKey>
    var ntp: CustomProfileNtp
    var ntpKeys: Set<CustomProfileNtpKey>
    var sniffer: CustomProfileSniffer
    var snifferKeys: Set<CustomProfileSnifferKey>
    var tun: CustomProfileTun
    var tunKeys: Set<CustomProfileTunKey>

    init(dns: CustomProfileDns = CustomProfileDns(),
         dnsKeys: Set<CustomProfileDnsKey> = [],
         ntp: CustomProfileNtp = CustomProfileNtp(),
         ntpKeys: Set<CustomProfileNtpKey> = [],
         sniffer: CustomProfileSniffer = CustomProfileSniffer(),
         snifferKeys: Set<CustomProfileSnifferKey> = [],
         tun: CustomProfileTun = CustomProfileTun(),
         tunKeys: Set<CustomProfileTunKey> = []) {
        self.dns = dns
        self.dnsKeys = dnsKeys
        self.ntp = ntp
        self.ntpKeys = ntpKeys
        self.sniffer = sniffer
        self.snifferKeys = snifferKeys
        self.tun = tun
        self.tunKeys = tunKeys
    }

    enum CodingKeys: String, CodingKey {
        case dns, dnsKeys, ntp, ntpKeys, sniffer, snifferKeys, tun, tunKeys
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dns = try c.decodeIfPresent(CustomProfileDns.self, forKey: .dns) ?? CustomProfileDns()
        dnsKeys = try c.decodeIfPresent(Set<CustomProfileDnsKey>.self, forKey: .dnsKeys) ?? []
        ntp = try c.decodeIfPresent(CustomProfileNtp.self, forKey: .ntp) ?? CustomProfileNtp()
        ntpKeys = try c.decodeIfPresent(Set<CustomProfileNtpKey>.self, forKey: .ntpKeys) ?? []
        sniffer = try c.decodeIfPresent(CustomProfileSniffer.self, forKey: .sniffer) ?? CustomProfileSniffer()
        snifferKeys = try c.decodeIfPresent(Set<CustomProfileSnifferKey>.self, forKey: .snifferKeys) ?? []
        tun = try c.decodeIfPresent(CustomProfileTun.self, forKey: .tun) ?? CustomProfileTun()
        tunKeys = try c.decodeIfPresent(Set<CustomProfileTunKey>.self, forKey: .tunKeys) ?? []
    }

    /// Upstream ProfileOverridesExt.customDnsEnabled: a custom
    /// profile runs on the baseline DNS keys unless its own
    /// `enable` turns DNS off.
    var dnsEnabled: Bool { !dnsKeys.contains(.enable) || dns.enable == true }
    /// Upstream customNtpEnabled / customSnifferEnabled: NTP and
    /// the sniffer are OFF unless the profile explicitly enables
    /// them.
    var ntpEnabled: Bool { ntpKeys.contains(.enable) && ntp.enable == true }
    var snifferEnabled: Bool { snifferKeys.contains(.enable) && sniffer.enable == true }

    var hasAnyOverride: Bool {
        !dnsKeys.isEmpty || !ntpKeys.isEmpty || !snifferKeys.isEmpty || !tunKeys.isEmpty
    }

    /// Number of override keys actually in effect, for the
    /// upstream overview row "更多 N项生效" (custom.dart:330-420).
    var activeOverrideCount: Int {
        dnsKeys.count + ntpKeys.count + snifferKeys.count + tunKeys.count
    }
}

// MARK: - The custom profile (upstream Profile.type == custom)

/// One issue in a custom profile, for the editor's validation
/// banner / save-blocked dialog (upstream
/// customProfileIssuesProvider, clash_config.dart:973-980).
/// `scope` names what the issue is about ("group", "rule",
/// "dialer", "provider", "profile"); `subjectId` is the group /
/// rule / provider id when the issue belongs to one item, so the
/// editor can jump to it. `message` is user-facing Chinese.
struct CustomProfileIssue: Equatable, Identifiable {
    var id: String { "\(scope)-\(subjectId ?? "")-\(message)" }
    var scope: String
    var subjectId: String?
    var message: String

    init(scope: String, subjectId: String? = nil, message: String) {
        self.scope = scope
        self.subjectId = subjectId
        self.message = message
    }
}

/// A custom profile: the upstream-shaped replacement for the old
/// CustomSubscription. Persisted by CustomProfileStore in the App
/// Group file `custom-profiles.json` (a NEW file — never
/// `custom-subscriptions.json`).
struct CustomProfile: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var groups: [CustomProfileGroup]
    /// Proxy providers, referenced by name (upstream
    /// CustomProfileData.proxyProviders). Only the ones a group
    /// `use:`s are injected into the built YAML.
    var proxyProviders: [CustomProfileProviderRef]
    /// Rule providers, referenced by label (upstream
    /// CustomProfileData.ruleProviders / ClashProvider records).
    /// Only the ones a RULE-SET rule names are injected.
    var ruleProviders: [CustomProfileProviderRef]
    var rules: [CustomProfileRule]
    var subRules: [CustomProfileSubRule]
    /// Per-proxy dialer (upstream CustomProfileData.dialers,
    /// clash_config.dart:988): proxy name -> dialer group/proxy
    /// name. Applied to local proxy entries at build time.
    var dialers: [String: String]
    var overrides: CustomProfileOverrides
    /// Per-group selected node (upstream Profile.selectedMap,
    /// profile.dart:77). Apply-time data: passed to the core as
    /// the selection when the profile is applied, NOT a YAML key.
    var selectedMap: [String: String]
    /// Extend-script library id (upstream Profile.scriptId).
    /// iOS ids are Strings (MitmScript.id), not upstream's ints.
    var scriptId: String?
    /// Per-exit outbound target (upstream Profile.exitTargets,
    /// profile.dart:80). Apply-time data, not a YAML key.
    var exitTargets: [String: String]
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), name: String = "", groups: [CustomProfileGroup] = [],
         proxyProviders: [CustomProfileProviderRef] = [],
         ruleProviders: [CustomProfileProviderRef] = [],
         rules: [CustomProfileRule] = [], subRules: [CustomProfileSubRule] = [],
         dialers: [String: String] = [:],
         overrides: CustomProfileOverrides = CustomProfileOverrides(),
         selectedMap: [String: String] = [:], scriptId: String? = nil,
         exitTargets: [String: String] = [:],
         createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.groups = groups
        self.proxyProviders = proxyProviders
        self.ruleProviders = ruleProviders
        self.rules = rules
        self.subRules = subRules
        self.dialers = dialers
        self.overrides = overrides
        self.selectedMap = selectedMap
        self.scriptId = scriptId
        self.exitTargets = exitTargets
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, groups, proxyProviders, ruleProviders, rules,
             subRules, dialers, overrides, selectedMap, scriptId,
             exitTargets, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        groups = try c.decodeIfPresent([CustomProfileGroup].self, forKey: .groups) ?? []
        proxyProviders = try c.decodeIfPresent([CustomProfileProviderRef].self, forKey: .proxyProviders) ?? []
        ruleProviders = try c.decodeIfPresent([CustomProfileProviderRef].self, forKey: .ruleProviders) ?? []
        rules = try c.decodeIfPresent([CustomProfileRule].self, forKey: .rules) ?? []
        subRules = try c.decodeIfPresent([CustomProfileSubRule].self, forKey: .subRules) ?? []
        dialers = try c.decodeIfPresent([String: String].self, forKey: .dialers) ?? [:]
        overrides = try c.decodeIfPresent(CustomProfileOverrides.self, forKey: .overrides) ?? CustomProfileOverrides()
        selectedMap = try c.decodeIfPresent([String: String].self, forKey: .selectedMap) ?? [:]
        scriptId = try c.decodeIfPresent(String.self, forKey: .scriptId)
        exitTargets = try c.decodeIfPresent([String: String].self, forKey: .exitTargets) ?? [:]
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    // MARK: Overview counts (upstream custom.dart _Overview)

    /// Rule count (+ issue count comes from validate()).
    var ruleCount: Int { rules.count }
    /// External resources: proxy + rule providers actually
    /// referenced by groups / rules (upstream counts referenced
    /// providers, not defined ones).
    var referencedProxyProviders: Set<String> {
        Set(groups.flatMap(\.useProviders))
    }
    var referencedRuleProviders: Set<String> {
        Set(rules.compactMap(\.ruleProvider))
    }
    var externalResourceCount: Int {
        referencedProxyProviders.count + referencedRuleProviders.count
    }
    /// Referenced providers with no definition in this profile.
    var missingProviders: [String] {
        let definedProxy = Set(proxyProviders.map(\.name))
        let definedRule = Set(ruleProviders.map(\.name))
        let missingProxy = referencedProxyProviders.subtracting(definedProxy).sorted()
        let missingRule = referencedRuleProviders.subtracting(definedRule).sorted()
        return missingProxy + missingRule
    }

    // MARK: Validation (upstream customProfileIssuesProvider)

    /// Issues that would make the core reject the built config or
    /// leave a group/rule dangling. The editor shows these in the
    /// banner and blocks save while any exist (upstream
    /// showSaveBlocked lists all issues). This is a local check —
    /// the core's configValidate is still the final gate at
    /// apply time (Package B).
    func validate() -> [CustomProfileIssue] {
        var issues: [CustomProfileIssue] = []
        let groupNames = groups.map(\.name)
        var seenGroups = Set<String>()
        for group in groups {
            if group.name.isEmpty {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组名称为空"))
            } else if !seenGroups.insert(group.name).inserted {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组名称「\(group.name)」重复"))
            }
            if group.type == .relay {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组「\(group.name)」是 relay 类型，核心已移除 relay（请改用拨号代理）"))
            }
            if group.type == .urlTest && group.url.isEmpty {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组「\(group.name)」是 url-test 类型，但没有填写测速地址"))
            }
            let hasSource = !group.members.isEmpty || !group.useProviders.isEmpty
                || group.includeAllProxies || group.includeAllProviders
            if !hasSource {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组「\(group.name)」未选择任何代理或代理集，内核会拒绝该策略组"))
            }
            if let fallback = group.emptyFallback, !fallback.isEmpty,
               fallback != "COMPATIBLE" && !CustomProfileGroup.reservedTargets14.contains(fallback)
               && !groupNames.contains(fallback) && !group.useProviders.contains(fallback) {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组「\(group.name)」的 empty-fallback「\(fallback)」不是已知的策略组或内置目标"))
            }
            for provider in group.useProviders where !proxyProviders.contains(where: { $0.name == provider }) {
                issues.append(CustomProfileIssue(scope: "group", subjectId: group.id, message: "策略组「\(group.name)」引用的代理提供方「\(provider)」不存在"))
            }
        }
        // Dialer loops (upstream dialerLoopsOf): a proxy dialing
        // through itself, or a chain that comes back.
        for (proxy, dialer) in dialers {
            if proxy == dialer {
                issues.append(CustomProfileIssue(scope: "dialer", message: "拨号代理「\(proxy)」经由自身，会形成循环"))
            } else if dialers[dialer] == proxy {
                issues.append(CustomProfileIssue(scope: "dialer", message: "拨号代理「\(proxy)」与「\(dialer)」互相经由对方，会形成循环"))
            }
            if !groupNames.contains(dialer) && !CustomProfileGroup.reservedTargets14.contains(dialer) {
                issues.append(CustomProfileIssue(scope: "dialer", message: "拨号代理「\(proxy)」经由的「\(dialer)」不是策略组或内置目标"))
            }
        }
        let subRuleNames = Set(subRules.map(\.name))
        let allTargets = Set(groupNames).union(CustomProfileGroup.reservedTargets14)
        func checkRule(_ rule: CustomProfileRule, inSubRule: String? = nil) {
            let whereText = inSubRule.map { "（子规则「\($0)」内）" } ?? ""
            if rule.action.needsContent && (rule.realContent ?? "").isEmpty {
                issues.append(CustomProfileIssue(scope: "rule", subjectId: rule.id, message: "规则\(whereText)缺少匹配内容"))
            }
            if rule.action == .ruleSet, let provider = rule.ruleProvider,
               !ruleProviders.contains(where: { $0.name == provider }) {
                issues.append(CustomProfileIssue(scope: "rule", subjectId: rule.id, message: "规则\(whereText)引用的规则集「\(provider)」不存在"))
            }
            if rule.action == .subRule, let name = rule.subRule, !subRuleNames.contains(name) {
                issues.append(CustomProfileIssue(scope: "rule", subjectId: rule.id, message: "规则\(whereText)引用的子规则「\(name)」不存在"))
            }
            if rule.action != .subRule, rule.action != .match,
               let target = rule.realTarget, !target.isEmpty, !allTargets.contains(target) {
                issues.append(CustomProfileIssue(scope: "rule", subjectId: rule.id, message: "规则\(whereText)的分流目标「\(target)」不是策略组或内置目标"))
            }
        }
        for rule in rules { checkRule(rule) }
        for sub in subRules {
            if sub.name.isEmpty {
                issues.append(CustomProfileIssue(scope: "subRule", subjectId: sub.id, message: "子规则名称为空"))
            }
            for rule in sub.rules { checkRule(rule, inSubRule: sub.name) }
        }
        var seenProviders = Set<String>()
        for provider in proxyProviders + ruleProviders {
            if provider.name.isEmpty {
                issues.append(CustomProfileIssue(scope: "provider", subjectId: provider.id, message: "提供方名称为空"))
            } else if !seenProviders.insert(provider.name).inserted {
                issues.append(CustomProfileIssue(scope: "provider", subjectId: provider.id, message: "提供方名称「\(provider.name)」重复"))
            }
            if provider.kind == .http && (provider.url ?? "").isEmpty && provider.linkedProfileId == nil {
                issues.append(CustomProfileIssue(scope: "provider", subjectId: provider.id, message: "提供方「\(provider.name)」没有填写链接"))
            }
        }
        return issues
    }
}
