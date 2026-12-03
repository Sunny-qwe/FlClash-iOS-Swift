import Foundation
import Combine

// MARK: - Added rules (FlClash: Tools -> 进阶配置 -> 附加规则)
// Extra Clash rules the user adds on top of the profile's own
// rules. They are stored in the App Group as added-rules.json (a
// JSON array of rule strings) and the PacketTunnel extension merges
// them into config.apply's overlay — the core prepends overlay
// rules before the profile's own rules (upstream
// crates/config/src/merge.rs), so they take effect at the next VPN
// start or live re-apply, without touching the profile YAML.

/// Rule presets (FlClash features/form/rule_preset.dart):
/// the same seven quick actions, same raw rule strings.
enum RulePreset: String, CaseIterable {
    case blockQuic = "拦截 QUIC"
    case blockStun = "拦截 STUN"
    case blockDot = "拦截 DoT (853)"
    case blockLoopback = "防止代理回环"
    case lanDirect = "局域网直连"
    case systemServicesDirect = "系统服务直连"
    case bittorrentDirect = "BT 直连"

    var rawRules: [String] {
        switch self {
        case .blockQuic: return ["AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP"]
        case .blockStun: return ["AND,((NETWORK,UDP),(DST-PORT,3478/19302)),REJECT-DROP"]
        case .blockDot: return ["DST-PORT,853,REJECT"]
        case .blockLoopback: return AddedRulesStore.loopbackPresetRules
        case .lanDirect: return ["GEOSITE,private,DIRECT", "GEOIP,LAN,DIRECT,no-resolve"]
        case .systemServicesDirect: return ["GEOSITE,apple,DIRECT", "GEOSITE,microsoft,DIRECT"]
        case .bittorrentDirect: return [
            "GEOSITE,category-public-tracker,DIRECT",
            "GEOSITE,category-pt,DIRECT",
            "PROCESS-NAME-REGEX,(?i)^(qbittorrent|transmission.*|deluge.*|aria2c|motrix|utorrent|bitcomet)(\\.exe)?$,DIRECT",
        ]
        }
    }
}

final class AddedRulesStore: ObservableObject {
    @Published var rules: [String] = []
    /// Global rules disabled per profile (FlClash
    /// profileDisabledRuleIdsProvider / _EditGlobalAddedRules):
    /// a disabled rule is moved OUT of the active list into this
    /// persisted list, so the tunnel overlay (which reads only
    /// `rules`) never sees it — disabling is real, not a UI flag.
    /// Stored in added-rules-disabled.json next to added-rules.json.
    @Published var disabledRules: [String] = []

    private var fileURL: URL? {
        ConfigStore.sharedFileURL(name: ConfigStore.addedRulesFileName)
    }

    private var disabledFileURL: URL? {
        ConfigStore.sharedFileURL(name: "added-rules-disabled.json")
    }

    init() { load() }

    func load() {
        if let url = fileURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            rules = decoded
        }
        if let url = disabledFileURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            disabledRules = decoded
        }
    }

    func save() {
        guard let url = fileURL,
              let data = try? JSONEncoder().encode(rules) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        if let disabledURL = disabledFileURL,
           let disabledData = try? JSONEncoder().encode(disabledRules) {
            try? disabledData.write(to: disabledURL, options: .atomic)
        }
    }

    /// Move a rule between the active list and the disabled list.
    func setRule(_ rule: String, disabled: Bool) {
        if disabled {
            rules.removeAll { $0 == rule }
            if !disabledRules.contains(rule) { disabledRules.append(rule) }
        } else {
            disabledRules.removeAll { $0 == rule }
            if !rules.contains(rule) { rules.append(rule) }
        }
        save()
    }

    func isRuleDisabled(_ rule: String) -> Bool { disabledRules.contains(rule) }

    // MARK: - Loopback protection (FlClash rule preset "防止代理回环")

    /// FlClash's blockLoopback preset (rule_preset.dart): traffic to
    /// the device itself must never be proxied — 0.0.0.0 / :: also
    /// reach a local listener — and a TUN-originated DNS request on
    /// port 853 is looped traffic too.
    static let loopbackPresetRules: [String] = [
        "IP-CIDR,127.0.0.0/8,REJECT,no-resolve",
        "IP-CIDR,0.0.0.0/32,REJECT,no-resolve",
        "IP-CIDR6,::1/128,REJECT,no-resolve",
        "IP-CIDR6,::/128,REJECT,no-resolve",
        "AND,((IN-TYPE,TUN),(DST-PORT,853)),REJECT",
    ]

    /// A rule is "TYPE,VALUE,POLICY" with an optional ",no-resolve".
    /// Known types come from Clash's rule grammar, plus the two
    /// upstream 165154c types: URL-REGEX (a regex over the request
    /// URL) and USER-AGENT (a *? glob, case-sensitive, over the
    /// User-Agent header — from an HTTP proxy CONNECT when there is
    /// one). Both are undecided before the request is read: they do
    /// not match a fresh connection, and NOT around them does not
    /// turn them into a match; inside a decrypted session each
    /// request is routed on URL + UA after rewrites. The core does
    /// the actual matching — the app only recognizes, validates and
    /// offers them. Their payloads may be quoted (the core's
    /// QUOTED_PAYLOAD), because a regex or glob may contain commas.
    /// All 40 rule types the pin core accepts (rule.rs build_cond
    /// + parse.rs T0/T1), plus FINAL (a legacy editor alias).
    /// Moved here in v0.2.247 from the deleted CustomRule
    /// (CustomSubscriptionStore.swift) — the 附加规则 feature owns
    /// this list now; the custom-profile editor has its own picker
    /// list (CustomRulesView). Before v0.2.188 only 20 were listed,
    /// so the other 21 could not be imported or picked in the
    /// editor (G6).
    static let ruleTypes = [
        "DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-REGEX",
        "DOMAIN-WILDCARD", "GEOSITE", "GEOIP", "SRC-GEOIP",
        "IP-CIDR", "IP-CIDR6", "IP-ASN", "SRC-IP-ASN",
        "IP-SUFFIX", "SRC-IP-SUFFIX", "SRC-IP-CIDR",
        "SRC-PORT", "DST-PORT", "IN-PORT", "DSCP",
        "PROCESS-NAME", "PROCESS-PATH",
        "PROCESS-NAME-REGEX", "PROCESS-PATH-REGEX",
        "PROCESS-NAME-WILDCARD", "PROCESS-PATH-WILDCARD",
        "NETWORK", "UID", "IN-TYPE", "IN-USER", "IN-NAME",
        "AND", "OR", "NOT", "SUB-RULE", "RULE-SET",
        "MATCH", "FINAL", "REMATCH-NAME", "SCRIPT",
        // Pin 0a3bd24 rule.rs build_cond: URL-REGEX (regex over
        // the request URL) and USER-AGENT (*? glob,
        // case-sensitive, over the User-Agent header). Both are
        // undecided before the request is read; inside a
        // decrypted session each request is routed on URL + UA
        // after rewrites.
        "URL-REGEX", "USER-AGENT",
    ]

    /// Types whose payload is everything between the type and
    /// the final target (core split_rule: the payload itself
    /// holds commas). Plain types split on the first two commas
    /// only (content = middle, target = next, flags = rest).
    /// Moved here in v0.2.247 from the deleted CustomRule.
    static let commaPayloadTypes: Set<String> = [
        "AND", "OR", "NOT", "SUB-RULE",
        "DOMAIN-REGEX", "PROCESS-NAME-REGEX", "PROCESS-PATH-REGEX",
    ]

    /// (v0.2.188, G6/G21): the set is ruleTypes above — all 40
    /// core types plus FINAL — so validation and the structured
    /// form accept exactly what the core accepts.
    static let knownTypes: Set<String> = Set(ruleTypes)

    /// Flags a rule line may carry after its target (core
    /// split_rule params): no-resolve / src, plus
    /// extended-matching (domain types) and requires-resolve
    /// (SCRIPT). The core ignores any other param; the form
    /// drops it on save, so validation rejects unknown flags
    /// rather than silently losing them.
    static let knownFlags: Set<String> = ["no-resolve", "src", "extended-matching", "requires-resolve"]

    /// Returns an error message when the rule text is malformed, or
    /// nil when it parses.
    static func validationError(for text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "规则不能为空" }
        let parts = trimmed.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return "规则格式应为 类型,值,策略，例如 DOMAIN-SUFFIX,example.com,PROXY" }
        let type = parts[0].uppercased()
        guard knownTypes.contains(type) else {
            return "未知规则类型 \(parts[0])"
        }
        if type == "MATCH" || type == "FINAL" {
            // The core takes items[1] as the target and ignores
            // the rest — extras are not an error here either.
            guard !parts[1].isEmpty else { return "MATCH / FINAL 只有策略一个参数" }
            return nil
        }
        if type == "URL-REGEX" || type == "USER-AGENT" {
            // The payload may be quoted and may contain commas, so
            // re-split quote-aware (the core's QUOTED_PAYLOAD).
            let qparts = quotedParts(trimmed)
            guard qparts.count >= 3, !qparts[1].isEmpty, !qparts[2].isEmpty else {
                return "规则格式应为 类型,值,策略，例如 URL-REGEX,^https://example\\.com/,PROXY"
            }
            for flag in qparts.dropFirst(3) where !knownFlags.contains(flag) {
                return "无法识别的标志 \(flag)"
            }
            if type == "URL-REGEX" {
                let pattern = qparts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                guard (try? NSRegularExpression(pattern: pattern)) != nil else { return "正则表达式无效" }
            }
            return nil
        }
        if commaPayloadTypes.contains(type) {
            // AND / OR / NOT / SUB-RULE / DOMAIN-REGEX /
            // PROCESS-NAME-REGEX / PROCESS-PATH-REGEX (v0.2.188,
            // G21): the payload is everything between the type
            // and the final target (core split_rule) — the old
            // code required exactly 3 comma parts (and stripped
            // only one trailing no-resolve), so the preset AND
            // rules could never be saved. These types carry no
            // flags: a trailing flag would be taken as the
            // target by the core and fail the whole config.
            if let last = parts.last, knownFlags.contains(last) {
                return "逻辑规则（\(type)）不能带标志「\(last)」，最后一项是策略"
            }
            guard parts.count >= 3, !parts[parts.count - 1].isEmpty else {
                return "规则格式应为 类型,负载,策略，例如 AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP"
            }
            return nil
        }
        guard parts.count >= 3, !parts[1].isEmpty, !parts[2].isEmpty else {
            return "规则格式应为 类型,值,策略，例如 DOMAIN-SUFFIX,example.com,PROXY"
        }
        for flag in parts.dropFirst(3) where !knownFlags.contains(flag) {
            return "无法识别的标志 \(flag)"
        }
        return nil
    }

    /// Splits a rule line on commas outside double quotes (the core
    /// accepts quoted payloads for URL-REGEX / USER-AGENT, whose
    /// regex or glob may contain commas).
    private static func quotedParts(_ text: String) -> [String] {
        var parts: [String] = []
        var quoted = false
        var start = text.startIndex
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c == "\"" {
                quoted.toggle()
            } else if c == "," && !quoted {
                parts.append(String(text[start..<i]).trimmingCharacters(in: .whitespaces))
                start = text.index(after: i)
            }
            i = text.index(after: i)
        }
        parts.append(String(text[start...]).trimmingCharacters(in: .whitespaces))
        return parts
    }
}
