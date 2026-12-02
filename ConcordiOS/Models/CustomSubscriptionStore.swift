import Foundation
import Combine

// MARK: - Custom subscription (FlClash: lib/views/profiles/custom/)
// A full custom subscription: proxy groups (+ members), per-proxy
// dialers, proxy/rule providers and rules — beyond the node-only
// editing in CustomProxiesView. Stored as JSON in the App Group
// (custom-subscriptions.json), one entry per subscription; the
// editor bakes the chosen subscription into the ACTIVE profile's
// YAML (proxy-groups / proxy-providers / rule-providers / rules /
// dialer-proxy on proxies, plus the per-profile scoped sections
// dns / ntp / sniffer / tun — v0.2.55, each replacing the
// profile's own section of the same key) through the existing
// profile apply path (ProfileStore.saveActiveProfileYAML +
// reapplyActive), so a subscription refresh of the underlying
// profile does not wipe it any more than the custom proxies it
// already re-bakes.

struct CustomGroup: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var type: String
    /// Member names: node names, other group names, DIRECT / REJECT…
    var members: [String]
    /// Provider names used by this group (`use:`).
    var useProviders: [String]
    /// Per-provider member positions (`use-position:`, v0.2.188):
    /// provider name -> index among the group's own `proxies`
    /// (upstream effectiveUsePosition; core group.rs
    /// `use_position: IndexMap<String, i32>`). Nil = unset.
    var usePosition: [String: Int]?
    var url: String
    var interval: Int
    var timeout: Int
    var tolerance: Int
    /// Tri-state lazy (v0.2.188, G12): nil = unset (bake nothing,
    /// core defaults to true — lazy), true = `lazy: true`,
    /// false = `lazy: false` (test immediately). Before 188 this
    /// was a plain Bool defaulting to false and bake only wrote
    /// `lazy: true`, so an imported `lazy: false` never reached
    /// the core — the group silently became lazy.
    var lazy: Bool?
    /// Migration marker for `lazy` (v0.2.188): true when the
    /// user (or importer) explicitly set a lazy value. Old files
    /// store `lazy: false` for every untouched group (it was the
    /// Bool default), so without this marker a stored false
    /// decodes as nil (unset) — preserving the old effective
    /// behaviour (bake omitted it, core defaulted to lazy).
    var lazyExplicit: Bool
    var hidden: Bool
    var disableUDP: Bool
    var filter: String
    var excludeFilter: String
    /// Exclude a proxy type from `use:` providers (core
    /// `exclude-type:`, a plain string, v0.2.188). Empty = unset.
    var excludeType: String
    /// Include every node / every provider's nodes as members
    /// (core `include-all-proxies:` / `include-all-providers:`,
    /// v0.2.188; the legacy `include-all` folds into both).
    var includeAllProxies: Bool
    var includeAllProviders: Bool
    var strategy: String
    /// Group icon URL (FlClash custom/icon.dart IconPickerView):
    /// baked as `icon:` on the group. Empty = no icon (the group's
    /// icon then comes from the profile icon / icon pack).
    var icon: String
    /// Upstream _GroupOption extras (custom/groups.dart:30-56):
    /// maxFailedTimes (default 5), expectedStatus (default ''),
    /// emptyFallback (default 'COMPATIBLE'), defaultSelected
    /// (default '', selector only), hashKey (default '', load-balance
    /// non-round-robin only). Stored as optionals so "unset" (nil)
    /// bakes nothing and round-trips old files.
    var maxFailedTimes: Int?
    var expectedStatus: String?
    var emptyFallback: String?
    var defaultSelected: String?
    var hashKey: String?
    /// Smart-group only (v0.2.60, upstream c4bc31d): the
    /// `policy-priority:` string — `pattern:factor` pairs separated
    /// by `;` (e.g. `hk:1.5; (?i)jp.*:0.5`), weighting the
    /// per-site pick toward matching members. Nil = unset, bakes
    /// nothing. Stored verbatim; the core parses it leniently
    /// (invalid pairs are skipped with a warning).
    var policyPriority: String?

    init(id: String = UUID().uuidString, name: String = "", type: String = "select",
         members: [String] = [], useProviders: [String] = [],
         usePosition: [String: Int]? = nil,
         url: String = "", interval: Int = 0, timeout: Int = 0, tolerance: Int = 0,
         lazy: Bool? = nil, lazyExplicit: Bool = false, hidden: Bool = false, disableUDP: Bool = false,
         filter: String = "", excludeFilter: String = "", excludeType: String = "",
         includeAllProxies: Bool = false, includeAllProviders: Bool = false,
         strategy: String = "",
         icon: String = "", maxFailedTimes: Int? = nil, expectedStatus: String? = nil,
         emptyFallback: String? = nil, defaultSelected: String? = nil, hashKey: String? = nil,
         policyPriority: String? = nil) {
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
        self.lazyExplicit = lazyExplicit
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
    }

    // Tolerant decode: files saved before v0.2.54 have no `icon`
    // key (and no option keys); decodeIfPresent keeps them loading
    // instead of dropping the whole subscription list.
    enum CodingKeys: String, CodingKey {
        case id, name, type, members, useProviders, usePosition, url, interval, timeout,
             tolerance, lazy, lazyExplicit, hidden, disableUDP, filter, excludeFilter,
             excludeType, includeAllProxies, includeAllProviders,
             strategy, icon, maxFailedTimes, expectedStatus, emptyFallback,
             defaultSelected, hashKey, policyPriority
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "select"
        members = try c.decodeIfPresent([String].self, forKey: .members) ?? []
        useProviders = try c.decodeIfPresent([String].self, forKey: .useProviders) ?? []
        usePosition = try c.decodeIfPresent([String: Int].self, forKey: .usePosition)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 0
        timeout = try c.decodeIfPresent(Int.self, forKey: .timeout) ?? 0
        tolerance = try c.decodeIfPresent(Int.self, forKey: .tolerance) ?? 0
        // Lazy migration (v0.2.188, see `lazyExplicit`): a stored
        // `false` without the marker is the pre-188 untouched
        // default, i.e. unset — not an explicit "test now".
        lazyExplicit = try c.decodeIfPresent(Bool.self, forKey: .lazyExplicit) ?? false
        let lazyRaw = try c.decodeIfPresent(Bool.self, forKey: .lazy)
        lazy = lazyExplicit ? lazyRaw : (lazyRaw == true ? true : nil)
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        disableUDP = try c.decodeIfPresent(Bool.self, forKey: .disableUDP) ?? false
        filter = try c.decodeIfPresent(String.self, forKey: .filter) ?? ""
        excludeFilter = try c.decodeIfPresent(String.self, forKey: .excludeFilter) ?? ""
        excludeType = try c.decodeIfPresent(String.self, forKey: .excludeType) ?? ""
        includeAllProxies = try c.decodeIfPresent(Bool.self, forKey: .includeAllProxies) ?? false
        includeAllProviders = try c.decodeIfPresent(Bool.self, forKey: .includeAllProviders) ?? false
        strategy = try c.decodeIfPresent(String.self, forKey: .strategy) ?? ""
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? ""
        maxFailedTimes = try c.decodeIfPresent(Int.self, forKey: .maxFailedTimes)
        expectedStatus = try c.decodeIfPresent(String.self, forKey: .expectedStatus)
        emptyFallback = try c.decodeIfPresent(String.self, forKey: .emptyFallback)
        defaultSelected = try c.decodeIfPresent(String.self, forKey: .defaultSelected)
        hashKey = try c.decodeIfPresent(String.self, forKey: .hashKey)
        policyPriority = try c.decodeIfPresent(String.self, forKey: .policyPriority)
    }

    /// Group types the core accepts (group.rs GroupKind):
    /// select / url-test / fallback / load-balance / smart.
    /// `relay` is refused by the core ("was removed, use
    /// dialer-proxy instead") and `direct` / `reject` never
    /// existed as group types — all three were offered by the
    /// editor before v0.2.188 (G9) and baked straight into a
    /// config the core rejected whole.
    static let types = ["select", "url-test", "fallback", "load-balance", "smart"]
    /// Load-balance strategies the core accepts (group.rs
    /// LbStrategy): "" (default, consistent-hashing) /
    /// consistent-hashing / round-robin / sticky-sessions.
    static let strategies = ["consistent-hashing", "round-robin", "sticky-sessions"]
    static let reservedTargets = ["DIRECT", "REJECT", "REJECT-DROP", "PASS"]
    /// All 14 built-in targets (v0.2.189, G39): the 7 BASE
    /// names in builtin.rs (DIRECT, REJECT, REJECT-DROP, PASS,
    /// PASS-RULE, COMPATIBLE, GLOBAL) + the 7 REJECT_REPLIES
    /// (REJECT-NO-DROP, REJECT-TINYGIF, REJECT-IMG, REJECT-DICT,
    /// REJECT-ARRAY, REJECT-200, REJECT-VIDEO). `is_builtin`
    /// covers all 14, so a rule / group member / dialer may
    /// target any of them. NOTE: this is the TARGET list, not
    /// the NAME-reservation list — a proxy may still be NAMED
    /// e.g. REJECT-200 (profile.rs:488 exempts builtins from
    /// the proxy duplicate check), while a GROUP may not
    /// (group.rs:295 has no exemption).
    static let reservedTargets14 = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "PASS-RULE",
                                    "COMPATIBLE", "GLOBAL", "REJECT-NO-DROP", "REJECT-TINYGIF",
                                    "REJECT-IMG", "REJECT-DICT", "REJECT-ARRAY", "REJECT-200",
                                    "REJECT-VIDEO"]
}

/// One proxy's dialer: traffic from `proxy` goes out through
/// `dialer` (FlClash custom/dialers.dart). Baked as `dialer-proxy:`
/// on the proxy's entry in the profile's `proxies:` section.
struct CustomDialer: Codable, Equatable, Identifiable {
    var id: String
    var proxy: String
    var dialer: String

    init(id: String = UUID().uuidString, proxy: String = "", dialer: String = "") {
        self.id = id
        self.proxy = proxy
        self.dialer = dialer
    }
}

/// One `proxy-name:` rewrite entry in a provider override
/// (core OverrideDef.proxy_name): a regex `pattern` and its
/// replacement `target`, applied to node names in order.
struct CustomNameRewrite: Codable, Equatable {
    var pattern: String
    var target: String

    init(pattern: String = "", target: String = "") {
        self.pattern = pattern
        self.target = target
    }
}

/// A proxy-provider or rule-provider (FlClash custom/providers.dart).
struct CustomProvider: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    /// "http" or "file".
    var kind: String
    var url: String
    /// Fetch proxy for an http source (core HttpSource.proxy,
    /// v0.2.188, G4): the upstream proxy the provider is fetched
    /// through. Empty = unset.
    var proxy: String
    var path: String
    var interval: Int
    var healthCheck: Bool
    var filter: String
    var excludeFilter: String
    /// Exclude a proxy type from the provider (core
    /// ProxyProviderDef.exclude_type, a plain string, v0.2.188).
    /// Empty = unset. Rule providers do NOT read this key
    /// (core RuleProviderDef has no exclude-type) — stored, but
    /// not baked for rule providers.
    var excludeType: String
    /// The dialer proxy this provider's nodes connect through
    /// (core ProxyProviderDef.dialer_proxy, v0.2.188). Empty =
    /// unset. Same rule-provider caveat as excludeType.
    var dialerProxy: String
    /// Upstream _ProviderOption extras (custom/providers.dart:257-291):
    /// health-check url / interval / timeout / lazy / expectedStatus, and proxy
    /// overrides udp / skip-cert-verify / ip-version /
    /// additional-prefix / additional-suffix. Nil = unset (bakes
    /// nothing); healthCheckURL etc. only bake inside the
    /// `health-check:` map, the overrides only under
    /// `override:` — both standard mihomo provider keys.
    /// (The old bake key `proxy-override` was never read by the
    /// core; fixed in v0.2.188, G3/G11.)
    var healthCheckURL: String?
    var healthCheckInterval: Int?
    var healthCheckTimeout: Int?
    var healthCheckLazy: Bool?
    var expectedStatus: String?
    var udp: Bool?
    var skipCertVerify: Bool?
    var ipVersion: String?
    var additionalPrefix: String?
    var additionalSuffix: String?
    /// Override options, second half (core OverrideDef,
    /// v0.2.188, G5). All optional: nil = the core's own
    /// default, baked only when set.
    var tfo: Bool?
    var mptcp: Bool?
    var udpOverTcp: Bool?
    /// Speed limits in bytes/s (core OverrideDef.up/down, strings).
    var up: String?
    var down: String?
    /// Per-node dialer proxy (core OverrideDef.dialer_proxy).
    var overrideDialerProxy: String?
    var nameCertVerify: String?
    var interfaceName: String?
    var routingMark: Int?
    /// An expression list (core `override-expr:`): when present
    /// the core empties the provider with a warning, so it is
    /// stored and baked verbatim — never silently dropped.
    var overrideExpr: [String]?
    /// Name rewrites (core `proxy-name:`, each {pattern, target}).
    var proxyName: [CustomNameRewrite]?
    /// Rule-provider only (v0.2.148): mihomo `behavior`
    /// (domain / ipcidr / classical) and `format` (yaml / text /
    /// mrs). Nil = unset — the importer stores the source value
    /// verbatim when present; bake emits
    /// `behavior: <stored ?? classical>` for every rule provider,
    /// because the core REQUIRES behavior (parse_rule_provider
    /// requires type+behavior and finish() errors on missing
    /// keys, so a rule provider baked without behavior is
    /// rejected outright). The core itself has NO classical
    /// default — the default comes from bake. Proxy providers
    /// never set these (mihomo proxy providers have no
    /// behavior/format).
    var behavior: String?
    var format: String?
    /// Rule-provider only (v0.2.148): `type: inline` payload —
    /// the rule lines. Empty = not inline.
    var payload: [String]

    init(id: String = UUID().uuidString, name: String = "", kind: String = "http",
         url: String = "", proxy: String = "", path: String = "", interval: Int = 0,
         healthCheck: Bool = false, filter: String = "", excludeFilter: String = "",
         excludeType: String = "", dialerProxy: String = "",
         healthCheckURL: String? = nil, healthCheckInterval: Int? = nil, healthCheckTimeout: Int? = nil,
         healthCheckLazy: Bool? = nil, expectedStatus: String? = nil,
         udp: Bool? = nil, skipCertVerify: Bool? = nil, ipVersion: String? = nil,
         additionalPrefix: String? = nil, additionalSuffix: String? = nil,
         tfo: Bool? = nil, mptcp: Bool? = nil, udpOverTcp: Bool? = nil,
         up: String? = nil, down: String? = nil, overrideDialerProxy: String? = nil,
         nameCertVerify: String? = nil, interfaceName: String? = nil,
         routingMark: Int? = nil, overrideExpr: [String]? = nil,
         proxyName: [CustomNameRewrite]? = nil,
         behavior: String? = nil, format: String? = nil, payload: [String] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.url = url
        self.proxy = proxy
        self.path = path
        self.interval = interval
        self.healthCheck = healthCheck
        self.filter = filter
        self.excludeFilter = excludeFilter
        self.excludeType = excludeType
        self.dialerProxy = dialerProxy
        self.healthCheckURL = healthCheckURL
        self.healthCheckInterval = healthCheckInterval
        self.healthCheckTimeout = healthCheckTimeout
        self.healthCheckLazy = healthCheckLazy
        self.expectedStatus = expectedStatus
        self.udp = udp
        self.skipCertVerify = skipCertVerify
        self.ipVersion = ipVersion
        self.additionalPrefix = additionalPrefix
        self.additionalSuffix = additionalSuffix
        self.tfo = tfo
        self.mptcp = mptcp
        self.udpOverTcp = udpOverTcp
        self.up = up
        self.down = down
        self.overrideDialerProxy = overrideDialerProxy
        self.nameCertVerify = nameCertVerify
        self.interfaceName = interfaceName
        self.routingMark = routingMark
        self.overrideExpr = overrideExpr
        self.proxyName = proxyName
        self.behavior = behavior
        self.format = format
        self.payload = payload
    }

    // Tolerant decode (CustomSubscription pattern, v0.2.147):
    // synthesized decode REQUIRES every key, and files saved
    // before v0.2.148 have no behavior / format / payload keys —
    // without this the whole subscription list would fail to load
    // when one provider lacks them. Every field decodes with
    // decodeIfPresent and the init's defaults.
    enum CodingKeys: String, CodingKey {
        case id, name, kind, url, proxy, path, interval, healthCheck, filter,
             excludeFilter, excludeType, dialerProxy, healthCheckURL,
             healthCheckInterval, healthCheckTimeout,
             healthCheckLazy, expectedStatus, udp, skipCertVerify,
             ipVersion, additionalPrefix, additionalSuffix,
             tfo, mptcp, udpOverTcp, up, down, overrideDialerProxy,
             nameCertVerify, interfaceName, routingMark, overrideExpr,
             proxyName, behavior, format, payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "http"
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        proxy = try c.decodeIfPresent(String.self, forKey: .proxy) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 0
        healthCheck = try c.decodeIfPresent(Bool.self, forKey: .healthCheck) ?? false
        filter = try c.decodeIfPresent(String.self, forKey: .filter) ?? ""
        excludeFilter = try c.decodeIfPresent(String.self, forKey: .excludeFilter) ?? ""
        excludeType = try c.decodeIfPresent(String.self, forKey: .excludeType) ?? ""
        dialerProxy = try c.decodeIfPresent(String.self, forKey: .dialerProxy) ?? ""
        healthCheckURL = try c.decodeIfPresent(String.self, forKey: .healthCheckURL)
        healthCheckInterval = try c.decodeIfPresent(Int.self, forKey: .healthCheckInterval)
        healthCheckTimeout = try c.decodeIfPresent(Int.self, forKey: .healthCheckTimeout)
        healthCheckLazy = try c.decodeIfPresent(Bool.self, forKey: .healthCheckLazy)
        expectedStatus = try c.decodeIfPresent(String.self, forKey: .expectedStatus)
        udp = try c.decodeIfPresent(Bool.self, forKey: .udp)
        skipCertVerify = try c.decodeIfPresent(Bool.self, forKey: .skipCertVerify)
        ipVersion = try c.decodeIfPresent(String.self, forKey: .ipVersion)
        additionalPrefix = try c.decodeIfPresent(String.self, forKey: .additionalPrefix)
        additionalSuffix = try c.decodeIfPresent(String.self, forKey: .additionalSuffix)
        tfo = try c.decodeIfPresent(Bool.self, forKey: .tfo)
        mptcp = try c.decodeIfPresent(Bool.self, forKey: .mptcp)
        udpOverTcp = try c.decodeIfPresent(Bool.self, forKey: .udpOverTcp)
        up = try c.decodeIfPresent(String.self, forKey: .up)
        down = try c.decodeIfPresent(String.self, forKey: .down)
        overrideDialerProxy = try c.decodeIfPresent(String.self, forKey: .overrideDialerProxy)
        nameCertVerify = try c.decodeIfPresent(String.self, forKey: .nameCertVerify)
        interfaceName = try c.decodeIfPresent(String.self, forKey: .interfaceName)
        routingMark = try c.decodeIfPresent(Int.self, forKey: .routingMark)
        overrideExpr = try c.decodeIfPresent([String].self, forKey: .overrideExpr)
        proxyName = try c.decodeIfPresent([CustomNameRewrite].self, forKey: .proxyName)
        behavior = try c.decodeIfPresent(String.self, forKey: .behavior)
        format = try c.decodeIfPresent(String.self, forKey: .format)
        payload = try c.decodeIfPresent([String].self, forKey: .payload) ?? []
    }

    static let kinds = ["http", "file"]
}

/// One rule (FlClash custom/rules.dart): "TYPE,CONTENT,TARGET"
/// with optional ",no-resolve" / ",src".
struct CustomRule: Codable, Equatable, Identifiable {
    var id: String
    var type: String
    var content: String
    var target: String
    var noResolve: Bool
    var src: Bool
    /// Core-only flags (v0.2.188, G6): `extended-matching`
    /// (domain types: also match the subdomain suffixes) and
    /// `requires-resolve` (SCRIPT: resolve the domain before
    /// running the script). Imported and baked; the structured
    /// rule forms do not offer them yet (they survive edits via
    /// struct copy, like the new override fields).
    var extendedMatching: Bool
    var requiresResolve: Bool

    init(id: String = UUID().uuidString, type: String = "DOMAIN-SUFFIX",
         content: String = "", target: String = "DIRECT",
         noResolve: Bool = false, src: Bool = false,
         extendedMatching: Bool = false, requiresResolve: Bool = false) {
        self.id = id
        self.type = type
        self.content = content
        self.target = target
        self.noResolve = noResolve
        self.src = src
        self.extendedMatching = extendedMatching
        self.requiresResolve = requiresResolve
    }

    /// All 40 rule types the pin core accepts (rule.rs build_cond
    /// + parse.rs T0/T1), plus FINAL (a legacy editor alias —
    /// baked as MATCH, see `text`). Before v0.2.188 only 20 were
    /// listed, so the other 21 could not be imported or picked in
    /// the editor (G6).
    static let types = [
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
    static let commaPayloadTypes: Set<String> = [
        "AND", "OR", "NOT", "SUB-RULE",
        "DOMAIN-REGEX", "PROCESS-NAME-REGEX", "PROCESS-PATH-REGEX",
    ]

    var text: String {
        // FINAL has no core branch (build_cond) — a FINAL line
        // makes the core reject the whole config. Bake it as
        // MATCH (same "last rule wins" position); the stored
        // type stays FINAL so the editor still shows what the
        // author wrote (G8).
        if type == "MATCH" || type == "FINAL" { return "MATCH,\(target)" }
        var content = self.content
        // A regex or glob may contain commas; the core accepts
        // quoted payloads for these two types (QUOTED_PAYLOAD).
        if (type == "URL-REGEX" || type == "USER-AGENT") && content.contains(",") && !content.hasPrefix("\"") {
            content = "\"\(content)\""
        }
        var line = "\(type),\(content),\(target)"
        // v0.2.190 (G41): src implies no-resolve in the core, so
        // don't write a redundant `,no-resolve` after `,src` —
        // `...,src` round-trips verbatim. (mapRule sets
        // noResolve = true whenever src is set, so the model
        // still reflects the core's behaviour.)
        if noResolve && !src { line += ",no-resolve" }
        if src { line += ",src" }
        if extendedMatching { line += ",extended-matching" }
        if requiresResolve { line += ",requires-resolve" }
        return line
    }
}

// MARK: - Per-profile scoped sections (v0.2.55, FlClash
// custom.dart _MoreSectionsView: DnsView.profile / NtpView /
// SnifferView / TunView per profile)
//
// Each section is optional on CustomSubscription: nil = unset,
// and an unset section bakes nothing (no empty sections, no
// defaults injected). Inside a section every field is optional
// too: nil = that key is not baked, so a profile only overrides
// the keys the user actually set — the rest keep the
// subscription's own values. An explicit false IS baked: nil vs
// false is the difference between "follow the profile" and
// "turn this off for this profile".
//
// Field shapes mirror the global pages (DnsSettingsView /
// NtpStore / SnifferStore / TunOverrideView + OverrideStore's
// dns / ntp / sniffer / tun key specs) and upstream
// lib/models/clash_config.dart (Dns / Ntp / Sniffer / Tun).
// TUN leaves out device / auto-route: on iOS the device is the
// packet channel, owned by the extension (TunOverrideView).
//
// Codable is tolerant like CustomGroup's v0.2.54 `icon`
// fallback: files saved before v0.2.55 have none of these keys,
// and every field decodes with decodeIfPresent, so old
// custom-subscriptions.json files keep loading.

/// The fallback-filter map inside a DNS section (upstream
/// FallbackFilter: geoip / geoip-code / geosite / ipcidr /
/// domain). All optional: a filter that sets nothing bakes no
/// `fallback-filter:` map at all.
struct CustomDnsFallbackFilter: Codable, Equatable {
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

    enum CodingKeys: String, CodingKey {
        case geoip, geoipCode, geosite, ipcidr, domain
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        geoip = try c.decodeIfPresent(Bool.self, forKey: .geoip)
        geoipCode = try c.decodeIfPresent(String.self, forKey: .geoipCode)
        geosite = try c.decodeIfPresent([String].self, forKey: .geosite)
        ipcidr = try c.decodeIfPresent([String].self, forKey: .ipcidr)
        domain = try c.decodeIfPresent([String].self, forKey: .domain)
    }
}

/// Per-profile DNS (baked under the top-level `dns:` key).
struct CustomDnsSection: Codable, Equatable {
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
    /// "normal" / "fake-ip" / "redir-host" (no "hosts": the core
    /// rejects it as an enhanced-mode — DnsSettingsView).
    var enhancedMode: String?
    var fakeIpRange: String?
    var fakeIpRange6: String?
    var fakeIpFilter: [String]?
    /// "blacklist" / "whitelist" / "rule".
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
    var fallbackFilter: CustomDnsFallbackFilter?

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
         fallbackFilter: CustomDnsFallbackFilter? = nil) {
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

    enum CodingKeys: String, CodingKey {
        case enable, listen, listenRoutingMark, preferH3, useHosts, useSystemHosts,
             respectRules, ipv6, ipv6Timeout, cacheAlgorithm, cacheMaxSize,
             defaultNameserver, enhancedMode, fakeIpRange, fakeIpRange6,
             fakeIpFilter, fakeIpFilterMode, fakeIpTtl, nameserverPolicy,
             nameserver, fallback, fallbackLazyQuery, proxyServerNameserver,
             proxyServerNameserverPolicy, directNameserver,
             directNameserverFollowPolicy, fallbackFilter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enable = try c.decodeIfPresent(Bool.self, forKey: .enable)
        listen = try c.decodeIfPresent(String.self, forKey: .listen)
        listenRoutingMark = try c.decodeIfPresent(Int.self, forKey: .listenRoutingMark)
        preferH3 = try c.decodeIfPresent(Bool.self, forKey: .preferH3)
        useHosts = try c.decodeIfPresent(Bool.self, forKey: .useHosts)
        useSystemHosts = try c.decodeIfPresent(Bool.self, forKey: .useSystemHosts)
        respectRules = try c.decodeIfPresent(Bool.self, forKey: .respectRules)
        ipv6 = try c.decodeIfPresent(Bool.self, forKey: .ipv6)
        ipv6Timeout = try c.decodeIfPresent(Int.self, forKey: .ipv6Timeout)
        cacheAlgorithm = try c.decodeIfPresent(String.self, forKey: .cacheAlgorithm)
        cacheMaxSize = try c.decodeIfPresent(Int.self, forKey: .cacheMaxSize)
        defaultNameserver = try c.decodeIfPresent([String].self, forKey: .defaultNameserver)
        enhancedMode = try c.decodeIfPresent(String.self, forKey: .enhancedMode)
        fakeIpRange = try c.decodeIfPresent(String.self, forKey: .fakeIpRange)
        fakeIpRange6 = try c.decodeIfPresent(String.self, forKey: .fakeIpRange6)
        fakeIpFilter = try c.decodeIfPresent([String].self, forKey: .fakeIpFilter)
        fakeIpFilterMode = try c.decodeIfPresent(String.self, forKey: .fakeIpFilterMode)
        fakeIpTtl = try c.decodeIfPresent(Int.self, forKey: .fakeIpTtl)
        nameserverPolicy = try c.decodeIfPresent([String: String].self, forKey: .nameserverPolicy)
        nameserver = try c.decodeIfPresent([String].self, forKey: .nameserver)
        fallback = try c.decodeIfPresent([String].self, forKey: .fallback)
        fallbackLazyQuery = try c.decodeIfPresent(Bool.self, forKey: .fallbackLazyQuery)
        proxyServerNameserver = try c.decodeIfPresent([String].self, forKey: .proxyServerNameserver)
        proxyServerNameserverPolicy = try c.decodeIfPresent([String: String].self, forKey: .proxyServerNameserverPolicy)
        directNameserver = try c.decodeIfPresent([String].self, forKey: .directNameserver)
        directNameserverFollowPolicy = try c.decodeIfPresent(Bool.self, forKey: .directNameserverFollowPolicy)
        fallbackFilter = try c.decodeIfPresent(CustomDnsFallbackFilter.self, forKey: .fallbackFilter)
    }
}

/// Per-profile NTP (baked under the top-level `ntp:` key).
struct CustomNtpSection: Codable, Equatable {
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

    enum CodingKeys: String, CodingKey {
        case enable, server, port, interval, dialerProxy, writeToSystem
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enable = try c.decodeIfPresent(Bool.self, forKey: .enable)
        server = try c.decodeIfPresent(String.self, forKey: .server)
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        interval = try c.decodeIfPresent(Int.self, forKey: .interval)
        dialerProxy = try c.decodeIfPresent(String.self, forKey: .dialerProxy)
        writeToSystem = try c.decodeIfPresent(Bool.self, forKey: .writeToSystem)
    }
}

/// Per-profile sniffer (baked under the top-level `sniffer:`
/// key). The per-protocol configs reuse SniffProtocolConfig
/// (SnifferStore): ports (empty = the protocol's standard port)
/// and override-destination (nil = inherit the section's).
/// A protocol with no ports and no override bakes nothing.
struct CustomSnifferSection: Codable, Equatable {
    var enable: Bool?
    var overrideDestination: Bool?
    var forceDnsMapping: Bool?
    var parsePureIp: Bool?
    var forceDomain: [String]?
    var skipDomain: [String]?
    var skipSrcAddress: [String]?
    var skipDstAddress: [String]?
    var sniffHttp: SniffProtocolConfig
    var sniffTls: SniffProtocolConfig
    var sniffQuic: SniffProtocolConfig

    init(enable: Bool? = nil, overrideDestination: Bool? = nil,
         forceDnsMapping: Bool? = nil, parsePureIp: Bool? = nil,
         forceDomain: [String]? = nil, skipDomain: [String]? = nil,
         skipSrcAddress: [String]? = nil, skipDstAddress: [String]? = nil,
         sniffHttp: SniffProtocolConfig = SniffProtocolConfig(),
         sniffTls: SniffProtocolConfig = SniffProtocolConfig(),
         sniffQuic: SniffProtocolConfig = SniffProtocolConfig()) {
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
        sniffHttp = try c.decodeIfPresent(SniffProtocolConfig.self, forKey: .sniffHttp) ?? SniffProtocolConfig()
        sniffTls = try c.decodeIfPresent(SniffProtocolConfig.self, forKey: .sniffTls) ?? SniffProtocolConfig()
        sniffQuic = try c.decodeIfPresent(SniffProtocolConfig.self, forKey: .sniffQuic) ?? SniffProtocolConfig()
    }
}

/// Per-profile TUN (baked under the top-level `tun:` key).
/// Keys mirror OverrideStore's tun specs plus the base
/// enable / stack / mtu from NetworkSettingsView. No device /
/// auto-route (extension-owned). iOS note (TunOverrideView):
/// only mtu + congestion-controller reach tun.start; the other
/// keys only enter the core's TUN device-create path, which the
/// iOS packet-channel TUN never runs — they are stored and
/// baked, but have no effect on this platform.
struct CustomTunSection: Codable, Equatable {
    var enable: Bool?
    /// "gvisor" / "system" / "lwip" (NetworkSettingsView).
    var stack: String?
    var mtu: Int?
    var congestionController: String?
    var strictRoute: Bool?
    var routeAddress: [String]?
    var routeExcludeAddress: [String]?
    var dnsHijack: [String]?
    var udpTimeout: Int?
    var disableIcmpForwarding: Bool?
    var gso: Bool?
    var includeInterface: [String]?
    var excludeInterface: [String]?
    var includeUid: [Int]?
    var excludeUid: [Int]?
    var excludeSrcPort: [Int]?
    var excludeDstPort: [Int]?
    var loopbackAddress: [String]?

    init(enable: Bool? = nil, stack: String? = nil, mtu: Int? = nil,
         congestionController: String? = nil, strictRoute: Bool? = nil,
         routeAddress: [String]? = nil, routeExcludeAddress: [String]? = nil,
         dnsHijack: [String]? = nil, udpTimeout: Int? = nil,
         disableIcmpForwarding: Bool? = nil, gso: Bool? = nil,
         includeInterface: [String]? = nil, excludeInterface: [String]? = nil,
         includeUid: [Int]? = nil, excludeUid: [Int]? = nil,
         excludeSrcPort: [Int]? = nil, excludeDstPort: [Int]? = nil,
         loopbackAddress: [String]? = nil) {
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
        self.gso = gso
        self.includeInterface = includeInterface
        self.excludeInterface = excludeInterface
        self.includeUid = includeUid
        self.excludeUid = excludeUid
        self.excludeSrcPort = excludeSrcPort
        self.excludeDstPort = excludeDstPort
        self.loopbackAddress = loopbackAddress
    }

    enum CodingKeys: String, CodingKey {
        case enable, stack, mtu, congestionController, strictRoute,
             routeAddress, routeExcludeAddress, dnsHijack, udpTimeout,
             disableIcmpForwarding, gso, includeInterface, excludeInterface,
             includeUid, excludeUid, excludeSrcPort, excludeDstPort,
             loopbackAddress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enable = try c.decodeIfPresent(Bool.self, forKey: .enable)
        stack = try c.decodeIfPresent(String.self, forKey: .stack)
        mtu = try c.decodeIfPresent(Int.self, forKey: .mtu)
        congestionController = try c.decodeIfPresent(String.self, forKey: .congestionController)
        strictRoute = try c.decodeIfPresent(Bool.self, forKey: .strictRoute)
        routeAddress = try c.decodeIfPresent([String].self, forKey: .routeAddress)
        routeExcludeAddress = try c.decodeIfPresent([String].self, forKey: .routeExcludeAddress)
        dnsHijack = try c.decodeIfPresent([String].self, forKey: .dnsHijack)
        udpTimeout = try c.decodeIfPresent(Int.self, forKey: .udpTimeout)
        disableIcmpForwarding = try c.decodeIfPresent(Bool.self, forKey: .disableIcmpForwarding)
        gso = try c.decodeIfPresent(Bool.self, forKey: .gso)
        includeInterface = try c.decodeIfPresent([String].self, forKey: .includeInterface)
        excludeInterface = try c.decodeIfPresent([String].self, forKey: .excludeInterface)
        includeUid = try c.decodeIfPresent([Int].self, forKey: .includeUid)
        excludeUid = try c.decodeIfPresent([Int].self, forKey: .excludeUid)
        excludeSrcPort = try c.decodeIfPresent([Int].self, forKey: .excludeSrcPort)
        excludeDstPort = try c.decodeIfPresent([Int].self, forKey: .excludeDstPort)
        loopbackAddress = try c.decodeIfPresent([String].self, forKey: .loopbackAddress)
    }
}

/// A proxy-provider's link to its real URL Profile (v0.2.148,
/// upstream importCustomProfile: a proxy-provider with a URL
/// becomes a real Profile). Keyed by provider name in
/// CustomSubscription.providerProfileMap. fileToken is
/// md5("name@url") at import time (upstream confineProviders
/// key) — the confined file's stable name, so bake needs no
/// Profile lookup. The profile's ageSecretKey is NOT duplicated
/// here: it lives only on the Profile (age-encrypted provider
/// content falls back to http at bake time until the profile
/// update decrypts it).
struct ProviderProfileRef: Codable, Equatable {
    var profileId: UUID
    var fileToken: String
}

/// A rule-provider's link to its ClashProvider record
/// (v0.2.148, upstream ClashProvider). Keyed by provider name
/// in CustomSubscription.ruleProviderMap. fileToken is
/// md5("name@url") at import time (upstream confineProviders
/// key). Bake resolves the record via ClashProviderStore to
/// find its downloaded content file.
struct RuleProviderRef: Codable, Equatable {
    var clashProviderId: UUID
    var fileToken: String
}

/// One named sub-rule list (core `sub-rules:`, v0.2.188, G7):
/// `SUB-RULE,<cond>,<name>` rules jump into the named list when
/// their condition matches. Stored as structured CustomRules so
/// targets follow renames and bake reuses CustomRule.text.
/// Synthesized Codable: all three properties have init defaults
/// (plain `var`, not `let`), so files saved before v0.2.188
/// without this section decode fine.
struct CustomSubRule: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var rules: [CustomRule]

    init(id: String = UUID().uuidString, name: String = "", rules: [CustomRule] = []) {
        self.id = id
        self.name = name
        self.rules = rules
    }
}

struct CustomSubscription: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var groups: [CustomGroup]
    var dialers: [CustomDialer]
    var proxyProviders: [CustomProvider]
    var ruleProviders: [CustomProvider]
    var rules: [CustomRule]
    /// Named sub-rule lists (core `sub-rules:`, v0.2.188, G7):
    /// `SUB-RULE,<cond>,<name>` rules jump into the named list
    /// when their condition matches. Stored as structured rules
    /// so targets follow renames and bake reuses CustomRule.text.
    var subRules: [CustomSubRule]
    /// Per-profile scoped sections (v0.2.55, FlClash custom.dart
    /// _MoreSectionsView: DnsView.profile / NtpView / SnifferView /
    /// TunView per profile). Nil = unset: the section bakes
    /// nothing for this profile. A set section replaces the
    /// profile's own section of the same key when baked (see
    /// bakeScopedSection); the profile's original is preserved
    /// inside the marker block and restored on unset.
    var dns: CustomDnsSection?
    var ntp: CustomNtpSection?
    var sniffer: CustomSnifferSection?
    var tun: CustomTunSection?
    /// Per-group selected node (upstream Profile.selectedMap,
    /// lib/models/profile.dart:77 — group name -> selected proxy
    /// name; passed to the core as the selection at apply time).
    /// On iOS the selection lives in ProxyStore's pending
    /// selections; this map is the persisted copy that survives a
    /// re-bake (a fresh config load resets the core's picks, so
    /// refresh() re-fills missing pendings from here). Empty =
    /// no stored pick for that group.
    var selectedMap: [String: String]
    /// The extend-script library id chosen for this subscription
    /// (upstream Profile.scriptId; the iOS script library uses
    /// String ids — MitmScript.id — not upstream's ints). When
    /// the subscription is applied to a profile, applyNow copies
    /// this into that profile's ExtendSettings.scriptId. Nil =
    /// no library script chosen.
    var scriptId: String?
    /// Per-exit outbound target (upstream Profile.exitTargets,
    /// lib/models/profile.dart:80 — exit name -> group/proxy
    /// name; resolves added-rule custom exits and MITM module
    /// policies at build time). Stored only in v0.2.147: iOS has
    /// no structured exit concept yet (added rules are raw
    /// strings, modules carry no exit policies), so no bake step
    /// reads it — the map is persisted so a future exit surface
    /// can use it without a migration.
    /// (v0.2.155 audit N7: values are group/proxy names, NOT
    /// provider references — renameProviderReferences must not
    /// rewrite them, same coincidence reasoning as selectedMap:
    /// a value merely equalling a provider name is a group or
    /// proxy name, not a reference to the provider.)
    var exitTargets: [String: String]
    /// Provider-name → real URL Profile (v0.2.148): a
    /// proxy-provider with a URL is a real Profile (created at
    /// import, downloaded there); bake rewrites the mapped entry
    /// to `type: file` with the profile's content confined under
    /// providers/<sub-id>/proxies/. Unmapped entries bake as
    /// today (the core downloads them itself).
    var providerProfileMap: [String: ProviderProfileRef]
    /// Provider-name → ClashProvider record (v0.2.148): a
    /// rule-provider with a URL is a ClashProvider record
    /// (downloaded at import); bake rewrites the mapped entry to
    /// `type: file` with the record's content confined under
    /// providers/<sub-id>/rules/. Unmapped entries bake as today.
    var ruleProviderMap: [String: RuleProviderRef]

    init(id: UUID = UUID(), name: String = "", groups: [CustomGroup] = [],
         dialers: [CustomDialer] = [], proxyProviders: [CustomProvider] = [],
         ruleProviders: [CustomProvider] = [], rules: [CustomRule] = [],
         subRules: [CustomSubRule] = [],
         dns: CustomDnsSection? = nil, ntp: CustomNtpSection? = nil,
         sniffer: CustomSnifferSection? = nil, tun: CustomTunSection? = nil,
         selectedMap: [String: String] = [:], scriptId: String? = nil,
         exitTargets: [String: String] = [:],
         providerProfileMap: [String: ProviderProfileRef] = [:],
         ruleProviderMap: [String: RuleProviderRef] = [:]) {
        self.id = id
        self.name = name
        self.groups = groups
        self.dialers = dialers
        self.proxyProviders = proxyProviders
        self.ruleProviders = ruleProviders
        self.rules = rules
        self.subRules = subRules
        self.dns = dns
        self.ntp = ntp
        self.sniffer = sniffer
        self.tun = tun
        self.selectedMap = selectedMap
        self.scriptId = scriptId
        self.exitTargets = exitTargets
        self.providerProfileMap = providerProfileMap
        self.ruleProviderMap = ruleProviderMap
    }

    // Tolerant decode (CustomGroup pattern): the struct has no
    // custom decoder today, and synthesized decode REQUIRES every
    // key — files saved before v0.2.147 have no selectedMap /
    // scriptId / exitTargets keys, so without this the whole
    // subscription list would fail to load. Every field decodes
    // with decodeIfPresent and the init's defaults.
    enum CodingKeys: String, CodingKey {
        case id, name, groups, dialers, proxyProviders, ruleProviders,
             rules, subRules, dns, ntp, sniffer, tun, selectedMap, scriptId,
             exitTargets, providerProfileMap, ruleProviderMap
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        groups = try c.decodeIfPresent([CustomGroup].self, forKey: .groups) ?? []
        dialers = try c.decodeIfPresent([CustomDialer].self, forKey: .dialers) ?? []
        proxyProviders = try c.decodeIfPresent([CustomProvider].self, forKey: .proxyProviders) ?? []
        ruleProviders = try c.decodeIfPresent([CustomProvider].self, forKey: .ruleProviders) ?? []
        rules = try c.decodeIfPresent([CustomRule].self, forKey: .rules) ?? []
        subRules = try c.decodeIfPresent([CustomSubRule].self, forKey: .subRules) ?? []
        dns = try c.decodeIfPresent(CustomDnsSection.self, forKey: .dns)
        ntp = try c.decodeIfPresent(CustomNtpSection.self, forKey: .ntp)
        sniffer = try c.decodeIfPresent(CustomSnifferSection.self, forKey: .sniffer)
        tun = try c.decodeIfPresent(CustomTunSection.self, forKey: .tun)
        selectedMap = try c.decodeIfPresent([String: String].self, forKey: .selectedMap) ?? [:]
        scriptId = try c.decodeIfPresent(String.self, forKey: .scriptId)
        exitTargets = try c.decodeIfPresent([String: String].self, forKey: .exitTargets) ?? [:]
        providerProfileMap = try c.decodeIfPresent([String: ProviderProfileRef].self, forKey: .providerProfileMap) ?? [:]
        ruleProviderMap = try c.decodeIfPresent([String: RuleProviderRef].self, forKey: .ruleProviderMap) ?? [:]
    }
}

final class CustomSubscriptionStore: ObservableObject {
    @Published var subscriptions: [CustomSubscription] = []

    /// Which custom subscription was last baked into which profile
    /// (profile UUID string → custom-subscription UUID string).
    /// ProfileStore reads this when a subscription updates or when
    /// the user switches to a profile, so the baked blocks are
    /// re-applied from the store instead of being wiped (B9/B10).
    /// Persisted in UserDefaults (not in custom-subscriptions.json,
    /// whose shape must keep decoding old files).
    private static let bakeMapKey = "ConcordiOS.customBakeMap.v1"

    private static func bakeMap() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: bakeMapKey) as? [String: String] ?? [:]
    }

    private static func saveBakeMap(_ map: [String: String]) {
        UserDefaults.standard.set(map, forKey: bakeMapKey)
    }

    /// Records that `subscriptionID` was baked into `profileID`
    /// (called by the editor's "应用到当前配置").
    static func noteBaked(subscriptionID: UUID, into profileID: UUID) {
        var map = bakeMap()
        map[profileID.uuidString] = subscriptionID.uuidString
        saveBakeMap(map)
    }

    /// The custom subscription baked into `profileID`, if any.
    static func bakedSubscriptionID(for profileID: UUID) -> UUID? {
        guard let raw = bakeMap()[profileID.uuidString] else { return nil }
        return UUID(uuidString: raw)
    }

    /// Drops the mapping for `profileID` (the mapped subscription
    /// was deleted).
    static func clearBakedSubscription(for profileID: UUID) {
        var map = bakeMap()
        map.removeValue(forKey: profileID.uuidString)
        saveBakeMap(map)
    }

    private var fileURL: URL? {
        ConfigStore.sharedFileURL(name: "custom-subscriptions.json")
    }

    init() { load() }

    func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([CustomSubscription].self, from: data) else { return }
        subscriptions = decoded
    }

    func save() {
        guard let url = fileURL,
              let data = try? JSONEncoder().encode(subscriptions) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func create(name: String) -> CustomSubscription {
        let sub = CustomSubscription(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自定义订阅" : name)
        subscriptions.append(sub)
        save()
        return sub
    }

    func update(_ sub: CustomSubscription) {
        if let index = subscriptions.firstIndex(where: { $0.id == sub.id }) {
            subscriptions[index] = sub
        } else {
            subscriptions.append(sub)
        }
        save()
    }

    func delete(_ sub: CustomSubscription) {
        // v0.2.152 (audit j): a deleted subscription leaves its
        // confined files + mapped ClashProvider records orphaned
        // — clean them up the same way provider delete does.
        // Confined files are per-sub-UUID, so they can never be
        // shared; records are deleted only when no OTHER sub
        // references them (same-sub duplicates delete once —
        // provider(id:) returns nil the second time). Runs BEFORE
        // the sub leaves the list, so the stillUsed check can see
        // the other subs. Orphaned files/records cannot resurrect
        // anything (the bake map is dropped below), so this is a
        // storage leak fix, not a correctness fix.
        for ref in sub.providerProfileMap.values {
            Self.deleteConfinedFile(relative: "providers/\(sub.id.uuidString)/proxies/\(ref.fileToken).yaml")
        }
        for ref in sub.ruleProviderMap.values {
            Self.deleteConfinedFile(relative: "providers/\(sub.id.uuidString)/rules/\(ref.fileToken)")
            let clashId = ref.clashProviderId
            let stillUsed = subscriptions.contains {
                $0.id != sub.id && $0.ruleProviderMap.values.contains { $0.clashProviderId == clashId }
            }
            if !stillUsed {
                let clashStore = ClashProviderStore()
                if let record = clashStore.provider(id: clashId) { clashStore.delete(record) }
            }
        }
        subscriptions.removeAll { $0.id == sub.id }
        save()
        // Drop bake-map entries pointing at the deleted
        // subscription: the next update of an affected profile
        // falls back to the blocks already in its file instead of
        // resurrecting a deleted subscription (see ProfileStore).
        var map = Self.bakeMap()
        for (profileID, subID) in map where subID == sub.id.uuidString {
            map.removeValue(forKey: profileID)
        }
        Self.saveBakeMap(map)
    }

    // MARK: - Baking into the active profile YAML

    static let groupsBegin = "# concord-ios 自定义分组 开始"
    static let groupsEnd = "# concord-ios 自定义分组 结束"
    static let proxyProvidersBegin = "# concord-ios 自定义代理提供方 开始"
    static let proxyProvidersEnd = "# concord-ios 自定义代理提供方 结束"
    static let ruleProvidersBegin = "# concord-ios 自定义规则提供方 开始"
    static let ruleProvidersEnd = "# concord-ios 自定义规则提供方 结束"
    static let rulesBegin = "# concord-ios 自定义规则 开始"
    static let rulesEnd = "# concord-ios 自定义规则 结束"
    /// Sub-rule markers (v0.2.188, G7): the `sub-rules:` block
    /// holds the named sub-rule lists (one mapping per name,
    /// each a list of rule strings).
    static let subRulesBegin = "# concord-ios 自定义子规则 开始"
    static let subRulesEnd = "# concord-ios 自定义子规则 结束"
    /// Scoped-section markers (v0.2.55). The block between them
    /// holds the baked section PLUS the profile's own section
    /// preserved as `#~ `-prefixed lines (see bakeScopedSection).
    static let dnsBegin = "# concord-ios 自定义 DNS 开始"
    static let dnsEnd = "# concord-ios 自定义 DNS 结束"
    static let ntpBegin = "# concord-ios 自定义 NTP 开始"
    static let ntpEnd = "# concord-ios 自定义 NTP 结束"
    static let snifferBegin = "# concord-ios 自定义嗅探 开始"
    static let snifferEnd = "# concord-ios 自定义嗅探 结束"
    static let tunBegin = "# concord-ios 自定义 TUN 开始"
    static let tunEnd = "# concord-ios 自定义 TUN 结束"
    /// Note line inside every scoped block, above the preserved
    /// original: tells a reader (or a hand-editor) the block is
    /// managed and the original comes back when the section is
    /// unset. parseScopedBlock skips comment lines here.
    static let scopedNote = "# 取消自定义后恢复订阅原有配置（请勿手动编辑此块）"
    /// Prefix for a preserved original-section line inside a
    /// scoped block. A blank original line encodes as "#~".
    static let scopedPreservePrefix = "#~ "

    /// Bake a custom subscription into profile YAML text: custom
    /// groups / providers / rules replace any previously baked
    /// block (marker-delimited, so re-baking never duplicates),
    /// and dialers set `dialer-proxy:` on the matching proxy
    /// entries. Sections that do not exist yet are created.
    /// The scoped sections (dns / ntp / sniffer / tun) replace
    /// the profile's own section of the same key instead of
    /// appending into it (bakeScopedSection): appending the same
    /// keys would create duplicate keys in one mapping, which the
    /// core's YAML parser rejects. A section that sets nothing
    /// bakes nothing — the profile's own section is left alone
    /// (or restored, when a previous bake replaced it).
    static func bake(_ sub: CustomSubscription, into text: String) -> String {
        var result = text
        result = bakeSection(
            result, key: "proxy-groups:", begin: groupsBegin, end: groupsEnd,
            lines: sub.groups.flatMap { groupYAML($0) },
            dedupeNames: Set(sub.groups.map { $0.name })
        )
        result = bakeSection(
            result, key: "proxy-providers:", begin: proxyProvidersBegin, end: proxyProvidersEnd,
            lines: sub.proxyProviders.flatMap { providerYAML($0, in: sub, isRuleProvider: false) },
            dedupeNames: Set(sub.proxyProviders.map { $0.name })
        )
        result = bakeSection(
            result, key: "rule-providers:", begin: ruleProvidersBegin, end: ruleProvidersEnd,
            lines: sub.ruleProviders.flatMap { providerYAML($0, in: sub, isRuleProvider: true) },
            dedupeNames: Set(sub.ruleProviders.map { $0.name })
        )
        result = bakeSection(
            result, key: "rules:", begin: rulesBegin, end: rulesEnd,
            lines: sub.rules.map { "  - \(CustomProxy.quote($0.text))" }
        )
        result = bakeSection(
            result, key: "sub-rules:", begin: subRulesBegin, end: subRulesEnd,
            lines: sub.subRules.flatMap { subRuleYAML($0) }
        )
        result = bakeDialers(sub.dialers, into: result)
        result = bakeScopedSection(
            result, key: "dns:", begin: dnsBegin, end: dnsEnd,
            lines: sub.dns.map { dnsYAML($0) } ?? []
        )
        result = bakeScopedSection(
            result, key: "ntp:", begin: ntpBegin, end: ntpEnd,
            lines: sub.ntp.map { ntpYAML($0) } ?? []
        )
        result = bakeScopedSection(
            result, key: "sniffer:", begin: snifferBegin, end: snifferEnd,
            lines: sub.sniffer.map { snifferYAML($0) } ?? []
        )
        result = bakeScopedSection(
            result, key: "tun:", begin: tunBegin, end: tunEnd,
            lines: sub.tun.map { tunYAML($0) } ?? []
        )
        // v0.2.220 (P0): repair rule providers from the model
        // BEFORE the merge below. bakeSection only replaces
        // entries for names THIS subscription defines, so a
        // stale confined-file entry for another name (a block
        // baked pre-212, when file was first — the 2026-12-02
        // YouTube failure) and a RULE-SET rule whose provider
        // lives in a different subscription would both survive
        // into the merged text untouched. repairRuleProviders
        // rewrites confined-file entries to http when the model
        // has the provider as http, and appends providers for
        // RULE-SET rules that have none. The subscription
        // itself goes first (freshest copy — the caller may
        // pass unsaved edits); the rest of the store follows.
        // (Disk load: the store is a small JSON file; callers
        // already load it right before baking.)
        var repairSubs = CustomSubscriptionStore().subscriptions
        repairSubs.removeAll { $0.id == sub.id }
        repairSubs.insert(sub, at: 0)
        result = Self.repairRuleProviders(in: result, using: repairSubs)
        // v0.2.219 (P0): single-map merge. bakeSection removes a
        // host entry only when the section it sees is the one
        // bakeSection found first — a stale file with two
        // `rule-providers:` sections, or a block carried in by
        // reapplyBakedBlocks (which bakes without dedupeNames),
        // could still hand the core two entries for one name
        // ("mapping key already defined" / a file entry the core
        // cannot resolve while the host http entry sits beside
        // it). Consolidating here means EVERY bake caller gets
        // one section, one entry per name — the upstream
        // single-map shape — instead of relying on the last
        // reapply step to catch it.
        result = Self.consolidateProviderSections(result)
        result = bakeProfileStoreSelected(result)
        return result
    }

    /// Repair rule-provider entries against the stored models
    /// (v0.2.220, P0 — the YouTube failure). Two repairs, both
    /// idempotent (a second run finds nothing to do):
    ///   1. REWRITE: a `type: file` entry whose `path:` is a
    ///      confined path this app wrote (`providers/<sub-id>/
    ///      rules/<fileToken>`, pre-212 file-first bake) is
    ///      rewritten to the provider's http form when ANY
    ///      known subscription holds the same-named provider
    ///      as http with a URL. The confined file behind such
    ///      an entry may be gone (record deleted, subscription
    ///      re-imported under a new id with the old files
    ///      cleaned) while the stale block lives on in the
    ///      profile file — and the core rejects the WHOLE
    ///      config for one unresolvable file ("rule set [X]
    ///      not found"), while a failed http fetch only empties
    ///      that provider. Hand-written file entries (any other
    ///      path) are left alone — the gate flags them when
    ///      unusable instead of rewriting the user's choice.
    ///   2. APPEND: every `RULE-SET,<name>,…` rule (host rules
    ///      included — a rule the user typed by hand may name a
    ///      provider that lives only in a custom subscription)
    ///      whose name has NO entry in `rule-providers:` gets
    ///      one appended from the first subscription holding
    ///      it as http (YouTube in the split-file sub;
    ///      category-ads in the DIY sub). Only http providers
    ///      are appended — a file entry is the failure mode
    ///      being removed, so a model provider that can only
    ///      bake as file is left missing and the gate names it.
    /// Lookup is exact (case-sensitive, like the core):
    /// DIY's lowercase `youtube` does NOT satisfy `YouTube`.
    /// The first subscription in `subscriptions` wins a name;
    /// callers put the baked subscription first. Appended
    /// entries go inside the custom marker block when one
    /// exists (the next bake re-derives the block and this
    /// repair re-appends them), otherwise after the last host
    /// entry, otherwise into a new plain section at EOF.
    private static let canonicalRuleProviderURLs: [String: String] = [
        "12306": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/12306/12306.yaml",
        "Advertising": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Advertising/Advertising.yaml",
        "AliPay": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/AliPay/AliPay.yaml",
        "Alibaba": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Alibaba/Alibaba.yaml",
        "Anthropic": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Anthropic/Anthropic.yaml",
        "Apple": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Apple/Apple.yaml",
        "Baidu": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Baidu/Baidu.yaml",
        "BiliBili": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/BiliBili/BiliBili.yaml",
        "Claude": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Claude/Claude.yaml",
        "Copilot": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Copilot/Copilot.yaml",
        "DiDi": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/DiDi/DiDi.yaml",
        "Discord": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Discord/Discord.yaml",
        "Disney": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Disney/Disney.yaml",
        "DouBan": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/DouBan/DouBan.yaml",
        "DouYin": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/DouYin/DouYin.yaml",
        "Eleme": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Eleme/Eleme.yaml",
        "Facebook": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Facebook/Facebook.yaml",
        "GaoDe": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/GaoDe/GaoDe.yaml",
        "Gemini": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Gemini/Gemini.yaml",
        "GitHub": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/GitHub/GitHub.yaml",
        "Google": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Google/Google.yaml",
        "Instagram": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Instagram/Instagram.yaml",
        "JingDong": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/JingDong/JingDong.yaml",
        "KuaiShou": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/KuaiShou/KuaiShou.yaml",
        "Line": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Line/Line.yaml",
        "LinkedIn": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/LinkedIn/LinkedIn.yaml",
        "MeiTuan": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/MeiTuan/MeiTuan.yaml",
        "Microsoft": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Microsoft/Microsoft.yaml",
        "NetEaseMusic": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/NetEaseMusic/NetEaseMusic.yaml",
        "Netflix": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Netflix/Netflix.yaml",
        "OpenAI": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/OpenAI/OpenAI.yaml",
        "Pinduoduo": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Pinduoduo/Pinduoduo.yaml",
        "Pinterest": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Pinterest/Pinterest.yaml",
        "Reddit": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Reddit/Reddit.yaml",
        "Spotify": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Spotify/Spotify.yaml",
        "Steam": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Steam/Steam.yaml",
        "Telegram": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Telegram/Telegram.yaml",
        "TencentVideo": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/TencentVideo/TencentVideo.yaml",
        "TikTok": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/TikTok/TikTok.yaml",
        "Twitter": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Twitter/Twitter.yaml",
        "WeChat": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/WeChat/WeChat.yaml",
        "Weibo": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Weibo/Weibo.yaml",
        "Whatsapp": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Whatsapp/Whatsapp.yaml",
        "XiaoHongShu": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/XiaoHongShu/XiaoHongShu.yaml",
        "YouTube": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/YouTube/YouTube.yaml",
        "Youku": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Youku/Youku.yaml",
        "Zhihu": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Zhihu/Zhihu.yaml",
        "iQIYI": "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/iQIYI/iQIYI.yaml",
    ]

    static func repairRuleProviders(in text: String, using subscriptions: [CustomSubscription]) -> String {
        // Name -> http provider (first subscription wins).
        var httpProviders: [String: (provider: CustomProvider, sub: CustomSubscription)] = [:]
        for sub in subscriptions {
            for provider in sub.ruleProviders {
                guard httpProviders[provider.name] == nil,
                      provider.kind == "http",
                      !provider.url.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                httpProviders[provider.name] = (provider, sub)
            }
        }
        // v0.2.222: canonical fallback — the standard blackmatrix7
        // rule sets, so a stale confined-file entry is repaired even
        // when no custom subscription carries the provider as http
        // (the 2026-12-02 YouTube failure: the repair existed but the
        // on-disk config was never rewritten, because the model had
        // no http copy to rewrite from). The model always wins a name.
        for (name, url) in Self.canonicalRuleProviderURLs where httpProviders[name] == nil {
            httpProviders[name] = (
                provider: CustomProvider(name: name, kind: "http", url: url),
                sub: CustomSubscription()
            )
        }
        guard !httpProviders.isEmpty else { return text }
        // One entry of a `rule-providers:` section: the header
        // line index, the exclusive end index (next header /
        // marker / section end), and whether it is a confined
        // file entry. Comment lines before a header belong to
        // no entry; blank lines trailing an entry are trimmed
        // from its range so a rewrite never eats one.
        typealias RuleProviderEntry = (name: String, start: Int, end: Int, isFile: Bool, confinedPath: String?)
        func entries(in lines: [String], range: Range<Int>) -> [RuleProviderEntry] {
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            var out: [RuleProviderEntry] = []
            var currentName: String?
            var currentStart = 0
            func close(end: Int) {
                guard let name = currentName else { return }
                var closeEnd = end
                while closeEnd > currentStart + 1, lines[closeEnd - 1].isEmpty { closeEnd -= 1 }
                let fieldLines = Array(lines[(currentStart + 1)..<closeEnd])
                let isFile = fieldLines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("type: file") }
                var confined: String?
                if let path = fieldValue(fieldLines, key: "path"),
                   path.hasPrefix("providers/"), path.contains("/rules/") {
                    confined = path
                }
                out.append((name: name, start: currentStart, end: closeEnd, isFile: isFile, confinedPath: confined))
                currentName = nil
            }
            for idx in (range.lowerBound + 1)..<range.upperBound {
                let line = lines[idx]
                if line.hasPrefix("# concord-ios") {
                    // Any bake marker closes the current entry
                    // and is never part of a provider block.
                    close(end: idx)
                    continue
                }
                if let name = mappingKeyName(of: line, indent: indent) {
                    close(end: idx)
                    currentName = name
                    currentStart = idx
                }
            }
            close(end: range.upperBound)
            return out
        }
        var lines = text.components(separatedBy: "\n")
        // --- Rewrite stale confined-file entries (bottom-up so
        // earlier indices stay valid). ---
        var rewrites: [(start: Int, end: Int, replacement: [String])] = []
        for range in topLevelSectionRanges(in: lines, key: "rule-providers:") {
            guard isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:") else { continue }
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            for entry in entries(in: lines, range: range) {
                guard entry.isFile, entry.confinedPath != nil,
                      let found = httpProviders[entry.name] else { continue }
                let fresh = providerYAML(found.provider, in: found.sub, isRuleProvider: true)
                rewrites.append((start: entry.start, end: entry.end,
                                 replacement: shiftLines(fresh, by: indent - 2)))
            }
        }
        for rewrite in rewrites.sorted(by: { $0.start > $1.start }) {
            lines.replaceSubrange(rewrite.start..<rewrite.end, with: rewrite.replacement)
        }
        // v0.2.231: real-YAML verification. The line parser above
        // can count a provider the core's YAML parser does not see
        // (the 2026-12-02 YouTube failure: the profile file declares
        // YouTube as http, the repair's `defined` set contains it,
        // yet the core reports `rule set [YouTube] not found` on
        // every boot, and "修复记录" stays empty because the repair
        // returns false). Parse the repaired text with YamlParser
        // (a real YAML parser — the same mapping-key semantics as
        // the core) and make sure every RULE-SET the parsed `rules:`
        // references is defined in the parsed `rule-providers:`
        // mapping. The LAST `rule-providers:` section is the one
        // a lenient YAML parser reads, so a missing name is fixed
        // there: an entry that already sits in the last section
        // but YAML cannot see is REPLACED with a clean http block
        // (appending a second entry with the same name would be a
        // duplicate key, which the core rejects); a name with no
        // entry in the last section is APPENDED to it (a copy in
        // an earlier section does not count — YAML reads the
        // last). A parse failure returns the text unchanged: the
        // line-parser repair already did its best, and a broken
        // YAML is the core's problem to report, not this repair's
        // to guess. Validated in Python (PyYAML) against a normal
        // config (no-op), an undefined set (append), and duplicate
        // sections (append to the last one) before shipping.
        func verifyByRealYAML(_ text: String) -> String {
            guard let parsed = try? YamlParser.parse(text),
                  case .object(let root) = parsed else { return text }
            var defined = Set<String>()
            if case .object(let providers) = root["rule-providers"] {
                defined = Set(providers.keys)
            }
            var referenced: [String] = []
            if case .array(let rules) = root["rules"] {
                for item in rules {
                    guard case .string(let raw) = item else { continue }
                    let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    guard parts.count >= 2, parts[0] == "RULE-SET" else { continue }
                    let name = parts[1]
                    if !name.isEmpty, !referenced.contains(name) { referenced.append(name) }
                }
            }
            let missing = referenced.filter { !defined.contains($0) && httpProviders[$0] != nil }
            guard !missing.isEmpty else { return text }
            var outLines = text.components(separatedBy: "\n")
            guard let lastRange = topLevelSectionRanges(in: outLines, key: "rule-providers:").last,
                  isSectionHeaderLine(outLines[lastRange.lowerBound], key: "rule-providers:") else {
                // No section at all: append a plain one at EOF.
                if let last = outLines.last, !last.isEmpty { outLines.append("") }
                outLines.append("rule-providers:")
                for name in missing {
                    guard let found = httpProviders[name] else { continue }
                    outLines.append(contentsOf: providerYAML(found.provider, in: found.sub, isRuleProvider: true))
                }
                return outLines.joined(separator: "\n")
            }
            // A flow-empty / commented header cannot take mapping
            // entries below it — normalise it first (same as the
            // line-parser append above).
            let head = YamlParser.stripComment(outLines[lastRange.lowerBound])
            let headRest = String(head.dropFirst("rule-providers:".count))
                .trimmingCharacters(in: .whitespaces)
            if !headRest.isEmpty {
                outLines[lastRange.lowerBound] = "rule-providers:"
            }
            let indent = sectionContentIndent(in: outLines, after: lastRange.lowerBound)
            // Replace (bottom-up) any entry already in the last
            // section; the rest are appended to it.
            var replacements: [(start: Int, end: Int, replacement: [String])] = []
            var toAppend: [String] = []
            let lastEntries = entries(in: outLines, range: lastRange)
            for name in missing {
                guard let found = httpProviders[name] else { continue }
                let fresh = shiftLines(providerYAML(found.provider, in: found.sub, isRuleProvider: true), by: indent - 2)
                if let entry = lastEntries.first(where: { $0.name == name }) {
                    replacements.append((entry.start, entry.end, fresh))
                } else {
                    toAppend.append(name)
                }
            }
            for rep in replacements.sorted(by: { $0.start > $1.start }) {
                outLines.replaceSubrange(rep.start..<rep.end, with: rep.replacement)
            }
            guard !toAppend.isEmpty else { return outLines.joined(separator: "\n") }
            var generated: [String] = []
            for name in toAppend {
                guard let found = httpProviders[name] else { continue }
                generated.append(contentsOf: shiftLines(
                    providerYAML(found.provider, in: found.sub, isRuleProvider: true),
                    by: indent - 2))
            }
            guard !generated.isEmpty else { return outLines.joined(separator: "\n") }
            // After the last entry of the last section (trailing
            // blank lines stay trailing). The replacements above
            // can change the line count, so re-find the last
            // section instead of reusing the pre-replacement range.
            let freshRange = topLevelSectionRanges(in: outLines, key: "rule-providers:").last
                .flatMap { isSectionHeaderLine(outLines[$0.lowerBound], key: "rule-providers:") ? $0 : nil }
                ?? lastRange
            let sectionEntries = entries(in: outLines, range: freshRange)
            let insertAt = sectionEntries.last?.end ?? freshRange.upperBound
            outLines.insert(contentsOf: generated, at: insertAt)
            return outLines.joined(separator: "\n")
        }
        // --- Append providers for referenced-but-undefined sets. ---
        var defined = Set<String>()
        for range in topLevelSectionRanges(in: lines, key: "rule-providers:") {
            guard isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:") else { continue }
            for entry in entries(in: lines, range: range) { defined.insert(entry.name) }
        }
        // v0.2.227: every referenced set, any rule style (block, flow,
        // quoted, commented) — the old parseRuleLine loop saw block
        // lines only, so a flow-style rule appended nothing.
        var missing: [String] = []
        for name in ruleSetNamesReferenced(in: lines) {
            guard !defined.contains(name), httpProviders[name] != nil,
                  !missing.contains(name) else { continue }
            missing.append(name)
        }
        guard !missing.isEmpty else { return verifyByRealYAML(lines.joined(separator: "\n")) }
        var generated: [String] = []
        // The indent of the section the entries go into (2 when
        // a new section is created at EOF).
        var targetIndent = 2
        if let range = topLevelSectionRanges(in: lines, key: "rule-providers:").last,
           isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:") {
            targetIndent = sectionContentIndent(in: lines, after: range.lowerBound)
        }
        for name in missing {
            guard let found = httpProviders[name] else { continue }
            generated.append(contentsOf: shiftLines(
                providerYAML(found.provider, in: found.sub, isRuleProvider: true),
                by: targetIndent - 2))
        }
        guard !generated.isEmpty else { return verifyByRealYAML(lines.joined(separator: "\n")) }
        // Prefer the custom marker block of the last section.
        if let range = topLevelSectionRanges(in: lines, key: "rule-providers:").last,
           isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:"),
           let endIndex = lines[range].lastIndex(of: ruleProvidersEnd),
           let beginIndex = lines[range].lastIndex(of: ruleProvidersBegin),
           beginIndex < endIndex {
            lines.insert(contentsOf: generated, at: endIndex)
            return verifyByRealYAML(lines.joined(separator: "\n"))
        }
        if let range = topLevelSectionRanges(in: lines, key: "rule-providers:").last,
           isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:") {
            // After the last entry of the section (trailing
            // blank lines stay trailing).
            // v0.2.227: a flow-empty header (`rule-providers: []`)
            // cannot take mapping entries below it — replace it
            // with a plain header first, or the insert produces
            // invalid YAML.
            let head = YamlParser.stripComment(lines[range.lowerBound])
            let headRest = String(head.dropFirst("rule-providers:".count))
                .trimmingCharacters(in: .whitespaces)
            if !headRest.isEmpty {
                lines[range.lowerBound] = "rule-providers:"
            }
            let sectionEntries = entries(in: lines, range: range)
            let insertAt = sectionEntries.last?.end ?? range.upperBound
            lines.insert(contentsOf: generated, at: insertAt)
            return verifyByRealYAML(lines.joined(separator: "\n"))
        }
        // No section at all: append a plain one at EOF.
        if let last = lines.last, !last.isEmpty { lines.append("") }
        lines.append("rule-providers:")
        lines.append(contentsOf: generated)
        return verifyByRealYAML(lines.joined(separator: "\n"))
    }

    /// Writes `profile: {store-selected: false}` into a
    /// custom-subscription YAML (v0.2.189, G34): the core
    /// defaults store-selected to true (keys.rs:478), which
    /// makes the core persist the user's selected node per
    /// group into the profile file — but a custom
    /// subscription's YAML is re-baked from the editor model
    /// on every save, so the core's persisted selections
    /// would be overwritten anyway. With store-selected:
    /// false the core never writes selections into the
    /// profile; the app's own pending-selections replay
    /// owns the selection instead (ProxyStore,
    /// UserDefaults `concord.pendingSelections`, re-applied
    /// on the connect edge + refresh — v0.2.167 durable
    /// memory, survives a full app relaunch). ON-DEVICE
    /// CHECK STILL OWED: confirm selections survive a
    /// restart/reload on 189 (the replay was verified
    /// pre-flip, not with store-selected: false). Targeted
    /// text edit only: insert or replace just the
    /// `store-selected:` line inside an existing `profile:`
    /// section, else append the section. An overlay
    /// `profile:` section would REPLACE the profile's whole
    /// `profile:` map (merge_document, profile.rs/merge.rs),
    /// so this is done in bake, not via overlay. URL/file
    /// profiles keep the core default true (their YAML is
    /// never baked here).
    private static func bakeProfileStoreSelected(_ text: String) -> String {
        var out = text.components(separatedBy: "\n")
        guard let profileIndex = out.firstIndex(where: { $0 == "profile:" || $0.hasPrefix("profile: ") }) else {
            // No profile section — append one at the end.
            if let last = out.last, !last.isEmpty { out.append("") }
            out.append("profile:")
            out.append("  store-selected: false")
            return out.joined(separator: "\n")
        }
        // Inline value (e.g. `profile: {store-selected: false}`)
        // — the profile already carries its own profile map.
        guard out[profileIndex] == "profile:" else { return text }
        // The section body's indent: the first indented line's
        // leading whitespace, else two spaces.
        var bodyIndent = "  "
        var idx = profileIndex + 1
        while idx < out.endIndex {
            let line = out[idx]
            if line.isEmpty || line.hasPrefix("#") { idx += 1; continue }
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") { break }
            bodyIndent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            break
        }
        // Scan the body for an existing store-selected line at
        // the section's indent (a deeper-indented one would
        // belong to a nested map, not the profile map).
        idx = profileIndex + 1
        while idx < out.endIndex {
            let line = out[idx]
            if line.isEmpty || line.hasPrefix("#") { idx += 1; continue }
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") { break }
            let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if indent == bodyIndent && trimmed.hasPrefix("store-selected:") {
                out[idx] = "\(bodyIndent)store-selected: false"
                return out.joined(separator: "\n")
            }
            idx += 1
        }
        out.insert("\(bodyIndent)store-selected: false", at: profileIndex + 1)
        return out.joined(separator: "\n")
    }

    /// Carries the marker-delimited custom blocks (groups /
    /// providers / rules) and the inline `dialer-proxy:` lines from
    /// an OLD profile text into a fresh download, verbatim. Used
    /// when no bake-map entry exists for the profile (bakes made
    /// before the map existed). The fresh text never has the blocks
    /// already, so this is a pure re-insert; a block missing from
    /// the old text is simply not carried over.
    static func reapplyBakedBlocks(from oldText: String, into newText: String) -> String {
        var result = newText
        for (key, begin, end) in [
            ("proxy-groups:", groupsBegin, groupsEnd),
            ("proxy-providers:", proxyProvidersBegin, proxyProvidersEnd),
            ("rule-providers:", ruleProvidersBegin, ruleProvidersEnd),
            ("rules:", rulesBegin, rulesEnd),
            ("sub-rules:", subRulesBegin, subRulesEnd),
        ] {
            let oldLines = oldText.components(separatedBy: "\n")
            guard let beginIndex = oldLines.firstIndex(of: begin),
                  let endIndex = oldLines.firstIndex(of: end),
                  endIndex > beginIndex else { continue }
            let inner = Array(oldLines[(beginIndex + 1)..<endIndex])
            guard !inner.isEmpty else { continue }
            result = bakeSection(result, key: key, begin: begin, end: end, lines: inner)
        }
        // Scoped sections carry differently: the old block's baked
        // lines are kept, but the preserved original is replaced
        // by the fresh text's own section (if any) — the
        // subscription author's current section, not the stale one
        // stored in the old block (carryScopedBlock).
        for (key, begin, end) in [
            ("dns:", dnsBegin, dnsEnd),
            ("ntp:", ntpBegin, ntpEnd),
            ("sniffer:", snifferBegin, snifferEnd),
            ("tun:", tunBegin, tunEnd),
        ] {
            let oldLines = oldText.components(separatedBy: "\n")
            guard let beginIndex = oldLines.firstIndex(of: begin),
                  let endIndex = oldLines.firstIndex(of: end),
                  endIndex > beginIndex else { continue }
            let block = Array(oldLines[beginIndex...endIndex])
            result = carryScopedBlock(block, key: key, begin: begin, end: end, into: result)
        }
        let dialers = extractDialers(from: oldText)
        if !dialers.isEmpty {
            result = bakeDialers(dialers, into: result)
        }
        return result
    }

    /// Preserve hand-added proxy-groups across a subscription
    /// update. A group the user typed into the profile by hand
    /// (not via a custom-subscription bake, so it carries no
    /// markers) would otherwise be wiped when the subscription
    /// re-downloads: the fresh text has no such group, and
    /// reapplyLocalOverrides only restores marker-delimited
    /// blocks. This re-inserts every group that is in `oldText`
    /// but not in `newText`, at the end of the new text's
    /// proxy-groups: section, reindented to the new section's
    /// item indent. Groups the provider still ships are
    /// untouched; a provider-removed group lingers until the
    /// user deletes it by hand. (v0.2.210)
    static func preserveHandAddedGroups(from oldText: String, into newText: String) -> String {
        let oldLines = oldText.components(separatedBy: "\n")
        let oldGroups = proxyGroupBlocks(in: oldLines)
        guard !oldGroups.isEmpty else { return newText }
        let newLines = newText.components(separatedBy: "\n")
        let newNames = Set(proxyGroupBlocks(in: newLines).map { $0.name })
        let missing = oldGroups.filter { !newNames.contains($0.name) }
        guard !missing.isEmpty else { return newText }
        guard let oldKeyIndex = oldLines.firstIndex(where: { $0 == "proxy-groups:" || $0.hasPrefix("proxy-groups: ") }) else { return newText }
        let oldIndent = sectionContentIndent(in: oldLines, after: oldKeyIndex)
        var out = newLines
        guard let keyIndex = out.firstIndex(where: { $0 == "proxy-groups:" || $0.hasPrefix("proxy-groups: ") }),
              out[keyIndex] == "proxy-groups:" else {
            // The fresh text has no proxy-groups: section at all:
            // append a new section at the end with the missing
            // groups (kept at their original indent).
            var block: [String] = []
            if let last = out.last, !last.isEmpty { block.append("") }
            block.append("proxy-groups:")
            for group in missing { block.append(contentsOf: group.lines) }
            out.append(contentsOf: block)
            return out.joined(separator: "\n")
        }
        let newIndent = sectionContentIndent(in: out, after: keyIndex)
        let shift = newIndent - oldIndent
        var insertAt = out.endIndex
        for idx in (keyIndex + 1)..<out.endIndex {
            let line = out[idx]
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") { continue }
            insertAt = idx
            break
        }
        var block: [String] = []
        for group in missing {
            block.append(contentsOf: shiftLines(group.lines, by: shift))
        }
        out.insert(contentsOf: block, at: insertAt)
        return out.joined(separator: "\n")
    }

    /// v0.2.211: preserve hand-added rule-providers. Same shape
    /// as preserveHandAddedGroups (v0.2.210) but for the
    /// `rule-providers:` mapping: a provider the user typed into
    /// the profile by hand is wiped when the custom-subscription
    /// bake replaces the section (bakeSection dedupes by name —
    /// a host provider sharing a custom-sub name is removed so
    /// the custom definition wins). Re-insert providers that are
    /// in the old file but not in the fresh text. When the old
    /// provider is a live `http` URL and the baked one is a
    /// `file` reference, the host's http entry replaces the
    /// baked file entry — an explicit URL the user typed
    /// resolves directly, while a local file can be stale or
    /// missing (the YouTube case: the rule survived, the file
    /// provider did not resolve, core said "rule set not
    /// found"). Bake markers close the current provider and
    /// are never part of a provider block.
    static func preserveHandAddedRuleProviders(from oldText: String, into newText: String) -> String {
        let oldLines = oldText.components(separatedBy: "\n")
        let oldProviders = ruleProviderBlocks(in: oldLines)
        guard !oldProviders.isEmpty else { return newText }
        var out = newText.components(separatedBy: "\n")
        let newProviders = ruleProviderBlocks(in: out)
        let newNames = Set(newProviders.map { $0.name })
        var toInsert: [(name: String, lines: [String])] = []
        var replaceNames = Set<String>()
        for provider in oldProviders {
            if !newNames.contains(provider.name) {
                toInsert.append((name: provider.name, lines: provider.lines))
            } else if provider.isHttp,
                      let baked = newProviders.first(where: { $0.name == provider.name }),
                      baked.isFile {
                replaceNames.insert(provider.name)
                toInsert.append((name: provider.name, lines: provider.lines))
            }
        }
        guard !toInsert.isEmpty else { return newText }
        // Drop the baked file entries being replaced (same-name
        // http wins), so the section never holds two keys.
        if !replaceNames.isEmpty,
           let keyIndex = out.firstIndex(where: { $0 == "rule-providers:" || $0.hasPrefix("rule-providers: ") }),
           out[keyIndex] == "rule-providers:" {
            removeNamedEntries(&out, after: keyIndex, named: replaceNames)
        }
        guard let oldKeyIndex = oldLines.firstIndex(where: { $0 == "rule-providers:" || $0.hasPrefix("rule-providers: ") }) else { return newText }
        let oldIndent = sectionContentIndent(in: oldLines, after: oldKeyIndex)
        guard let keyIndex = out.firstIndex(where: { $0 == "rule-providers:" || $0.hasPrefix("rule-providers: ") }),
              out[keyIndex] == "rule-providers:" else {
            // The fresh text has no rule-providers: section at
            // all: append a new section at the end with the
            // missing providers (kept at their original indent).
            var block: [String] = []
            if let last = out.last, !last.isEmpty { block.append("") }
            block.append("rule-providers:")
            for provider in toInsert { block.append(contentsOf: provider.lines) }
            out.append(contentsOf: block)
            return out.joined(separator: "\n")
        }
        let newIndent = sectionContentIndent(in: out, after: keyIndex)
        let shift = newIndent - oldIndent
        var insertAt = out.endIndex
        for idx in (keyIndex + 1)..<out.endIndex {
            let line = out[idx]
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") { continue }
            insertAt = idx
            break
        }
        var block: [String] = []
        for provider in toInsert {
            block.append(contentsOf: shiftLines(provider.lines, by: shift))
        }
        out.insert(contentsOf: block, at: insertAt)
        return out.joined(separator: "\n")
    }

    /// Extract the rule-providers: section's entries: each
    /// provider's name, its full lines (the `  Name:` line plus
    /// its deeper-indented children, plus blank/comment lines in
    /// between), and whether it is a live http provider or a
    /// local file provider. Entries whose name cannot be read
    /// are skipped. Bake markers close the current provider and
    /// are never part of a provider block. Returns [] when the
    /// section is absent or inline.
    private static func ruleProviderBlocks(in lines: [String]) -> [(name: String, lines: [String], isHttp: Bool, isFile: Bool)] {
        guard let keyIndex = lines.firstIndex(where: { $0 == "rule-providers:" || $0.hasPrefix("rule-providers: ") }),
              lines[keyIndex] == "rule-providers:" else { return [] }
        let indent = sectionContentIndent(in: lines, after: keyIndex)
        var out: [(name: String, lines: [String], isHttp: Bool, isFile: Bool)] = []
        var current: (name: String, lines: [String])?
        var idx = keyIndex + 1
        while idx < lines.endIndex {
            let line = lines[idx]
            if !line.isEmpty, !line.hasPrefix("#"),
               !line.hasPrefix(" "), !line.hasPrefix("\t") {
                break
            }
            if line.hasPrefix("# concord-ios") {
                if let cur = current { out.append((name: cur.name, lines: cur.lines, isHttp: isHttpProvider(cur.lines), isFile: isFileProvider(cur.lines))) }
                current = nil
                idx += 1
                continue
            }
            if let name = mappingKeyName(of: line, indent: indent) {
                if let cur = current { out.append((name: cur.name, lines: cur.lines, isHttp: isHttpProvider(cur.lines), isFile: isFileProvider(cur.lines))) }
                current = (name: name, lines: [line])
            } else if var cur = current {
                cur.lines.append(line)
                current = cur
            }
            idx += 1
        }
        if let cur = current { out.append((name: cur.name, lines: cur.lines, isHttp: isHttpProvider(cur.lines), isFile: isFileProvider(cur.lines))) }
        return out
    }

    /// True when a provider block declares `type: http` (a live
    /// URL the core can fetch directly).
    private static func isHttpProvider(_ lines: [String]) -> Bool {
        lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("type: http") }
    }

    /// True when a provider block declares `type: file` (a local
    /// file the core reads — stale or missing when the download
    /// never landed).
    private static func isFileProvider(_ lines: [String]) -> Bool {
        lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("type: file") }
    }

    /// v0.2.212: drop duplicate mapping keys in a provider
    /// section, keeping the FIRST occurrence. A stale profile
    /// file (baked before the v0.2.200 dedupe) or the
    /// reapplyBakedBlocks path can leave the same provider name
    /// twice in one section (host http + custom file), and the
    /// core's YAML parser rejects the whole config ("mapping key
    /// already defined"). The first entry wins — the host's own
    /// provider outranks a baked duplicate. Marker comments and
    /// blank lines are kept; only the duplicate entry and its
    /// children are dropped.
    ///
    /// v0.2.219 (P0): this now delegates to the single-map
    /// merge (consolidateProviderSections): the old body only
    /// scanned the FIRST top-level section, kept the first
    /// occurrence unconditionally (so a verified downloaded file
    /// lost to a host http entry, and an unverified file entry
    /// could survive when it was first), and never touched
    /// proxy-groups. See consolidateMappingSection for the
    /// precedence that replaces "first wins".
    static func dedupeSectionKeys(_ text: String, key: String) -> String {
        switch key {
        case "rule-providers:":
            return consolidateMappingSection(text, key: key, begin: ruleProvidersBegin, end: ruleProvidersEnd)
        case "proxy-providers:":
            return consolidateMappingSection(text, key: key, begin: proxyProvidersBegin, end: proxyProvidersEnd)
        case "proxy-groups:":
            return consolidateProxyGroups(text)
        default:
            // Any other mapping section: first wins, no
            // file/http ranking (no provider semantics here).
            return consolidateMappingSection(text, key: key, begin: "", end: "")
        }
    }

    // MARK: - v0.2.219 single-map merge (P0, bake fix)
    //
    // Upstream FlClash has no bake layer at all: a profile is
    // one YAML document whose `rule-providers:` /
    // `proxy-providers:` / `proxy-groups:` is a single map /
    // list the core reads as-is (Dart downloads the profile,
    // the core fetches http providers itself, FlClash only
    // rewrites `path` to profiles/<id>/<type>/<md5(name@url)>).
    // iOS adds bake() on top, and bake could emit the same name
    // twice in one map (host http + custom file — the 2026-12-01
    // failure: the baked config held 68 rule-provider entries
    // with Apple / Google / Microsoft / Disney / TikTok /
    // Netflix / Telegram / OpenAI / Gemini / Copilot / Claude
    // twice, and YouTube only as an unverified `type: file`
    // whose confined file the core could not resolve, so
    // rules[0] failed and the whole config was rejected).
    // The merge below is the last step of bake() and of
    // reapplyLocalOverrides, so no caller can hand the core a
    // duplicated map again, whatever path produced the text.
    //
    // Merge rule (one entry per name, per section):
    //   1. RULE-PROVIDERS (v0.2.220): an http entry ALWAYS wins
    //      over a file entry. A failed http fetch only empties
    //      that provider, while an unresolvable file entry
    //      rejects the whole config — and the app-side
    //      "verified" check (the file exists under the App
    //      Group) cannot prove the core resolves it: the
    //      2026-12-02 YouTube failure was a confined file entry
    //      the core reported as "rule set [YouTube] not found"
    //      (the file behind the stale pre-212 baked block is
    //      gone; the in-app core's home is seeded from the App
    //      Group, so an existing file would have resolved).
    //      v0.2.219's rank-2-for-verified-file directly
    //      contradicted v0.2.212's http-first bake and
    //      re-introduced the catastrophic mode whenever the
    //      check was wrong. A verified file entry still wins
    //      over an unverified file / bare-type entry.
    //   2. PROXY-PROVIDERS (unchanged): a VERIFIED file entry
    //      wins: `type: file` whose `path:` exists on disk
    //      under the App Group (or an absolute path) and is
    //      non-empty. Confined proxy files are copied from a
    //      live profile file at bake time, and no whole-config
    //      rejection for a proxy provider has been observed —
    //      so the v0.2.219 order stands here. Otherwise an http
    //      entry wins over an unverified file / bare-type entry.
    //   3. Otherwise the first occurrence wins; a tie between
    //      a marker-block (custom-subscription) entry and a host
    //      entry goes to the custom entry (bakeSection's
    //      "custom definition wins").
    // The merged section keeps host entries first (original
    // order), then the surviving custom entries in one canonical
    // marker block at the end — the layout bakeSection already
    // produces, so a later re-bake still finds one block. A
    // flow-style section (`key: {...}`) is left untouched: its
    // entries cannot be split line-by-line without guessing.

    /// One parsed mapping entry (a `  Name:` header plus its
    /// deeper-indented field lines). `prefix` holds non-marker
    /// comment lines that preceded the entry; marker lines
    /// themselves are represented by `inCustom` instead.
    private struct ParsedMappingEntry {
        var name: String
        var lines: [String]
        var prefix: [String]
        var rank: Int
        var inCustom: Bool
    }

    /// One parsed proxy-groups item (a `  - name: X` line, or a
    /// flow `- { name: X, ... }` line, plus deeper children).
    private struct ParsedGroupEntry {
        var name: String
        var lines: [String]
        var prefix: [String]
        var inCustom: Bool
    }

    /// Merge every top-level `rule-providers:` /
    /// `proxy-providers:` section into one, dedupe
    /// `proxy-groups:` by group name, and return the text.
    /// Idempotent: merging an already-merged text changes
    /// nothing except dropping blank lines inside the merged
    /// sections (cosmetic).
    static func consolidateProviderSections(_ text: String) -> String {
        var result = text
        result = consolidateMappingSection(result, key: "rule-providers:", begin: ruleProvidersBegin, end: ruleProvidersEnd)
        result = consolidateMappingSection(result, key: "proxy-providers:", begin: proxyProvidersBegin, end: proxyProvidersEnd)
        result = consolidateProxyGroups(result)
        return result
    }

    /// Line ranges of every top-level occurrence of `key:`
    /// (header line plus following blank / comment / indented
    /// lines, up to the next column-0 non-comment line or EOF).
    private static func topLevelSectionRanges(in lines: [String], key: String) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var idx = 0
        while idx < lines.endIndex {
            let line = lines[idx]
            if isSectionHeaderLine(line, key: key) {
                var end = idx + 1
                while end < lines.endIndex {
                    let next = lines[end]
                    if next.isEmpty || next.hasPrefix("#") || next.hasPrefix(" ") || next.hasPrefix("\t") {
                        end += 1
                    } else {
                        break
                    }
                }
                out.append(idx..<end)
                idx = end
            } else {
                idx += 1
            }
        }
        return out
    }

    /// A top-level `key:` header line (v0.2.227). Tolerates a trailing
    /// comment, a trailing CR, or a tab after the colon — the repair
    /// and the gate used exact `== "rule-providers:"` checks and
    /// skipped a whole section when its header carried a comment
    /// (the 2026-12-02 YouTube failure: the shared config was
    /// rejected for a set the repair never saw). Column 0 only: an
    /// indented `  rule-providers:` is a nested key, not a section,
    /// and `rule-providers-extra:` still does not match.
    private static func isSectionHeaderLine(_ line: String, key: String) -> Bool {
        let stripped = line.replacingOccurrences(of: "\r", with: "")
        guard stripped.hasPrefix(key) else { return false }
        let rest = String(stripped.dropFirst(key.count))
        return rest.isEmpty || rest.hasPrefix(" ") || rest.hasPrefix("\t")
    }

    /// The unquoted value of a `key: value` field line
    /// (single/double quotes stripped, trailing inline comment
    /// stripped when the value is unquoted). Nil when the line
    /// carries no such field.
    private static func fieldValue(_ lines: [String], key: String) -> String? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(key + ":") else { continue }
            var value = String(trimmed.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") || value.hasPrefix("'") {
                return unquoteYAMLString(value)
            }
            if let hash = value.firstIndex(of: "#") {
                value = String(value[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            return value.isEmpty ? nil : value
        }
        return nil
    }

    /// Strip one pair of surrounding single/double quotes.
    private static func unquoteYAMLString(_ value: String) -> String {
        let v = value.trimmingCharacters(in: .whitespaces)
        if (v.hasPrefix("\"") && v.hasSuffix("\"") && v.count >= 2) ||
            (v.hasPrefix("'") && v.hasSuffix("'") && v.count >= 2) {
            return String(v.dropFirst().dropLast())
        }
        return v
    }

    /// True when a baked `path:` points at a file the core can
    /// actually read: it exists and is non-empty. Relative paths
    /// resolve under the App Group container (the extension
    /// core's home); absolute paths are checked as-is. False
    /// when the App Group is unavailable and the path is
    /// relative — unverifiable, so the entry must not outrank
    /// an http one.
    private static func providerFileIsUsable(path: String) -> Bool {
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else if path.hasPrefix("~") {
            return false
        } else {
            guard let root = appGroupURL else { return false }
            url = root.appendingPathComponent(path)
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.intValue > 0
    }

    /// Precedence rank of one provider entry's lines (see the
    /// merge rule above). Rule providers (`preferHttp`): 2 = http,
    /// 1 = verified file, 0 = unverified file / bare type /
    /// anything else — v0.2.220: http must outrank file, because
    /// a failed fetch only empties the provider while an
    /// unresolvable file rejects the whole config, and the
    /// app-side existence check cannot prove the core resolves
    /// the path. Proxy providers keep the v0.2.219 order:
    /// 2 = verified file, 1 = http, 0 = the rest.
    private static func providerEntryRank(_ lines: [String], preferHttp: Bool) -> Int {
        var isFile = false
        var isHttp = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("type: file") { isFile = true }
            if trimmed.hasPrefix("type: http") { isHttp = true }
        }
        var fileVerified = false
        if isFile, let path = fieldValue(lines, key: "path") {
            fileVerified = providerFileIsUsable(path: path)
        }
        if preferHttp {
            if isHttp { return 2 }
            if fileVerified { return 1 }
            return 0
        }
        if fileVerified { return 2 }
        if isHttp { return 1 }
        return 0
    }

    /// Parse every entry of every top-level occurrence of a
    /// mapping section, merged by name with the v0.2.219 rule.
    /// Returns the winning entries in first-appearance order,
    /// the total entry count (unique count < total means
    /// duplicates existed), and the section ranges found.
    private static func mergedMappingEntries(
        in lines: [String], key: String, begin: String, end: String
    ) -> (order: [String], best: [String: ParsedMappingEntry], total: Int, ranges: [Range<Int>]) {
        let ranges = topLevelSectionRanges(in: lines, key: key)
        var order: [String] = []
        var best: [String: ParsedMappingEntry] = [:]
        var total = 0
        for range in ranges {
            guard lines[range.lowerBound] == key else { continue }
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            var inCustom = false
            var prefix: [String] = []
            var current: ParsedMappingEntry?
            func flush() {
                guard var entry = current else { return }
                // Rank now: the entry's lines are complete at
                // flush time, so the comparison below sees the
                // real ranks (for rule providers http outranks
                // file even when the file entry came first —
                // v0.2.220; for proxy providers a verified file
                // still outranks http — v0.2.219).
                entry.rank = providerEntryRank(entry.lines, preferHttp: key == "rule-providers:")
                total += 1
                if let existing = best[entry.name] {
                    if entry.rank > existing.rank ||
                        (entry.rank == existing.rank && entry.inCustom && !existing.inCustom) {
                        best[entry.name] = entry
                    }
                } else {
                    best[entry.name] = entry
                    order.append(entry.name)
                }
                current = nil
            }
            for idx in (range.lowerBound + 1)..<range.upperBound {
                let line = lines[idx]
                if line.isEmpty { continue }
                if line.hasPrefix("#") {
                    if !begin.isEmpty, line == begin {
                        flush()
                        inCustom = true
                        prefix = []
                        continue
                    }
                    if !end.isEmpty, line == end {
                        flush()
                        inCustom = false
                        prefix = []
                        continue
                    }
                    // Any other comment belongs to the next entry.
                    prefix.append(line)
                    continue
                }
                if let name = mappingKeyName(of: line, indent: indent) {
                    flush()
                    current = ParsedMappingEntry(
                        name: name, lines: [line], prefix: prefix,
                        rank: 0, inCustom: inCustom)
                    prefix = []
                } else if var entry = current {
                    entry.lines.append(line)
                    current = entry
                }
                // A line at/below the section indent that is
                // neither a header nor a child (e.g. a stray
                // flow line) is dropped with its entry — it
                // cannot be attributed to any provider.
            }
            flush()
        }
        return (order, best, total, ranges)
    }

    /// Merge all top-level occurrences of one mapping section
    /// (`rule-providers:` / `proxy-providers:`) into a single
    /// section at the first occurrence, one entry per name.
    /// A flow-style occurrence with a non-empty value bails out
    /// unchanged — its entries cannot be split safely.
    private static func consolidateMappingSection(_ text: String, key: String, begin: String, end: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let ranges = topLevelSectionRanges(in: lines, key: key)
        guard !ranges.isEmpty else { return text }
        for range in ranges {
            let header = lines[range.lowerBound]
            guard header == key else {
                let inline = String(header.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
                if !["", "[]", "{}", "null", "~"].contains(inline), !inline.hasPrefix("#") {
                    return text
                }
                // Empty / comment flow value: this occurrence is
                // harmless, move on to the next range. (CI run
                // 46685498458: a guard-else must not fall through.)
                continue
            }
        }
        let merged = mergedMappingEntries(in: lines, key: key, begin: begin, end: end)
        var section: [String] = [key]
        var hostLines: [String] = []
        var customLines: [String] = []
        for name in merged.order {
            guard let entry = merged.best[name] else { continue }
            let block = entry.prefix + entry.lines
            if entry.inCustom {
                customLines.append(contentsOf: block)
            } else {
                hostLines.append(contentsOf: block)
            }
        }
        section.append(contentsOf: hostLines)
        if !customLines.isEmpty, !begin.isEmpty, !end.isEmpty {
            section.append(begin)
            section.append(contentsOf: customLines)
            section.append(end)
        }
        // Remove every occurrence (last first, so earlier
        // indices stay valid), then insert the merged section
        // where the first one was.
        for range in ranges.reversed() {
            lines.removeSubrange(range)
        }
        lines.insert(contentsOf: section, at: ranges[0].lowerBound)
        return lines.joined(separator: "\n")
    }

    /// The name of a flow-style group item (`- { name: X, ... }`).
    /// Nil when the line is not a flow item with a readable name.
    private static func flowGroupName(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("- {") || trimmed.hasPrefix("-{"),
              trimmed.hasSuffix("}") else { return nil }
        guard let range = trimmed.range(of: "name:") else { return nil }
        var value = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\"") || value.hasPrefix("'") {
            let quote = value.first!
            let afterOpen = value.dropFirst()
            guard let close = afterOpen.firstIndex(of: quote) else { return nil }
            return String(afterOpen[..<close])
        }
        if let comma = value.firstIndex(of: ",") {
            value = String(value[..<comma]).trimmingCharacters(in: .whitespaces)
        } else if let brace = value.firstIndex(of: "}") {
            value = String(value[..<brace]).trimmingCharacters(in: .whitespaces)
        }
        return value.isEmpty ? nil : value
    }

    /// True when the line is a flow-style sequence item
    /// (`- { name: X, ... }`, with or without a space after `-`).
    private static func isFlowSequenceItem(_ line: String, indent: Int) -> Bool {
        guard !line.isEmpty, !line.hasPrefix("#") else { return false }
        var count = 0
        for ch in line {
            if ch == " " || ch == "\t" { count += 1 } else { break }
        }
        guard count == indent else { return false }
        let rest = String(line.dropFirst(count))
        return rest.hasPrefix("- {") || rest.hasPrefix("-{")
    }

    /// Merge all top-level `proxy-groups:` sections into one,
    /// one item per group name. A marker-block (custom) item
    /// wins a tie with a host item; otherwise the first
    /// occurrence wins (group order is display order, so host
    /// items keep their relative order, custom items move to
    /// the end in one marker block — the layout bakeSection
    /// already produces). A flow-style section bails out
    /// unchanged.
    private static func consolidateProxyGroups(_ text: String) -> String {
        let key = "proxy-groups:"
        var lines = text.components(separatedBy: "\n")
        let ranges = topLevelSectionRanges(in: lines, key: key)
        guard !ranges.isEmpty else { return text }
        for range in ranges {
            let header = lines[range.lowerBound]
            guard header == key else {
                let inline = String(header.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
                if !["", "[]", "{}", "null", "~"].contains(inline), !inline.hasPrefix("#") {
                    return text
                }
                // Empty / comment flow value: this occurrence is
                // harmless, move on to the next range. (CI run
                // 46685498458: a guard-else must not fall through.)
                continue
            }
        }
        var order: [String] = []
        var best: [String: ParsedGroupEntry] = [:]
        for range in ranges {
            guard lines[range.lowerBound] == key else { continue }
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            var inCustom = false
            var prefix: [String] = []
            var current: ParsedGroupEntry?
            func flush() {
                guard let entry = current else { return }
                if let existing = best[entry.name] {
                    if entry.inCustom && !existing.inCustom {
                        best[entry.name] = entry
                    }
                } else {
                    best[entry.name] = entry
                    order.append(entry.name)
                }
                current = nil
            }
            for idx in (range.lowerBound + 1)..<range.upperBound {
                let line = lines[idx]
                if line.isEmpty { continue }
                if line.hasPrefix("#") {
                    if line == groupsBegin {
                        flush()
                        inCustom = true
                        prefix = []
                        continue
                    }
                    if line == groupsEnd {
                        flush()
                        inCustom = false
                        prefix = []
                        continue
                    }
                    prefix.append(line)
                    continue
                }
                if isSequenceItem(line, indent: indent) || isFlowSequenceItem(line, indent: indent),
                   let name = sequenceItemName(of: line, indent: indent) ?? flowGroupName(of: line) {
                    flush()
                    current = ParsedGroupEntry(name: name, lines: [line], prefix: prefix, inCustom: inCustom)
                    prefix = []
                } else if var entry = current {
                    entry.lines.append(line)
                    current = entry
                }
            }
            flush()
        }
        var section: [String] = [key]
        var hostLines: [String] = []
        var customLines: [String] = []
        for name in order {
            guard let entry = best[name] else { continue }
            let block = entry.prefix + entry.lines
            if entry.inCustom {
                customLines.append(contentsOf: block)
            } else {
                hostLines.append(contentsOf: block)
            }
        }
        section.append(contentsOf: hostLines)
        if !customLines.isEmpty {
            section.append(groupsBegin)
            section.append(contentsOf: customLines)
            section.append(groupsEnd)
        }
        for range in ranges.reversed() {
            lines.removeSubrange(range)
        }
        lines.insert(contentsOf: section, at: ranges[0].lowerBound)
        return lines.joined(separator: "\n")
    }

    /// Pre-apply text gate (v0.2.219, P0 standard 3): the problems
    /// `config.validate` CANNOT see, checked on the baked bytes
    /// before anything is handed to the core. Each string names
    /// the missing / duplicated thing, so the caller can surface
    /// it verbatim instead of letting the core reject the whole
    /// config with one opaque error. Empty = clean. Checks:
    ///   - duplicate top-level sections (`rule-providers:` twice);
    ///   - duplicate entry names inside one section;
    ///   - every RULE-SET referenced by `rules:` defined in
    ///     `rule-providers:` (the YouTube failure);
    ///   - every rule's target (group / proxy / DIRECT / …)
    ///     exists, and every SUB-RULE target is a defined
    ///     sub-rule list;
    ///   - every `type: file` rule provider has a `path:` that
    ///     exists and is non-empty where it can be checked
    ///     (relative paths need the App Group; without it the
    ///     check is skipped, never a false block).
    /// A flow-style section yields no entries for its own kind
    /// and is skipped for that check rather than guessed at.
    static func bakedTextIssues(_ text: String) -> [String] {
        var issues: [String] = []
        let lines = text.components(separatedBy: "\n")
        // Duplicate top-level sections.
        for key in ["rule-providers:", "proxy-providers:", "proxy-groups:", "rules:"] {
            let ranges = topLevelSectionRanges(in: lines, key: key)
            if ranges.count > 1 {
                issues.append("配置里有 \(ranges.count) 个 \(key) 段（应为 1 个），核心会拒绝重复的顶层键")
            }
        }
        // Duplicate entries + unusable file providers.
        let ruleProviders = mergedMappingEntries(in: lines, key: "rule-providers:", begin: ruleProvidersBegin, end: ruleProvidersEnd)
        if ruleProviders.total > ruleProviders.order.count {
            var counts: [String: Int] = [:]
            for range in ruleProviders.ranges {
                guard isSectionHeaderLine(lines[range.lowerBound], key: "rule-providers:") else { continue }
                let indent = sectionContentIndent(in: lines, after: range.lowerBound)
                for idx in (range.lowerBound + 1)..<range.upperBound {
                    if let name = mappingKeyName(of: lines[idx], indent: indent) {
                        counts[name, default: 0] += 1
                    }
                }
            }
            let dupes = counts.filter { $0.value > 1 }.map { $0.key }.sorted()
            if !dupes.isEmpty {
                issues.append("rule-providers 里重复定义：\(dupes.joined(separator: "、"))")
            }
        }
        let proxyProviders = mergedMappingEntries(in: lines, key: "proxy-providers:", begin: proxyProvidersBegin, end: proxyProvidersEnd)
        if proxyProviders.total > proxyProviders.order.count {
            var counts: [String: Int] = [:]
            for range in proxyProviders.ranges {
                guard isSectionHeaderLine(lines[range.lowerBound], key: "proxy-providers:") else { continue }
                let indent = sectionContentIndent(in: lines, after: range.lowerBound)
                for idx in (range.lowerBound + 1)..<range.upperBound {
                    if let name = mappingKeyName(of: lines[idx], indent: indent) {
                        counts[name, default: 0] += 1
                    }
                }
            }
            let dupes = counts.filter { $0.value > 1 }.map { $0.key }.sorted()
            if !dupes.isEmpty {
                issues.append("proxy-providers 里重复定义：\(dupes.joined(separator: "、"))")
            }
        }
        // File providers that the core cannot read.
        for name in ruleProviders.order {
            guard let entry = ruleProviders.best[name] else { continue }
            let trimmed = entry.lines.map { $0.trimmingCharacters(in: .whitespaces) }
            guard trimmed.contains(where: { $0.hasPrefix("type: file") }) else { continue }
            guard let path = fieldValue(entry.lines, key: "path") else {
                issues.append("规则提供方「\(name)」是 file 类型但没有 path，核心无法加载")
                continue
            }
            if path.hasPrefix("/") {
                if !providerFileIsUsable(path: path) {
                    issues.append("规则提供方「\(name)」的文件不存在或为空：\(path)")
                }
            } else if !path.hasPrefix("~"), appGroupURL != nil, !providerFileIsUsable(path: path) {
                issues.append("规则提供方「\(name)」的文件不存在或为空：\(path)（核心会报 rule set [\(name)] not found）")
            }
        }
        // Referenced rule sets / rule targets.
        let definedRuleSets = Set(ruleProviders.order)
        let (groupNames, proxyNames, subRuleNames) = bakedNameSets(in: lines)
        let targets: Set<String> = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "COMPATIBLE"]
        guard let rulesRange = topLevelSectionRanges(in: lines, key: "rules:").first,
              isSectionHeaderLine(lines[rulesRange.lowerBound], key: "rules:") else {
            return issues
        }
        var missingSets: [String] = []
        var missingTargets: [String] = []
        for idx in (rulesRange.lowerBound + 1)..<rulesRange.upperBound {
            guard let parsed = parseRuleLine(lines[idx]) else { continue }
            if parsed.type == "RULE-SET" {
                if !definedRuleSets.contains(parsed.name) && !missingSets.contains(parsed.name) {
                    missingSets.append(parsed.name)
                }
            } else if parsed.type == "SUB-RULE" {
                if !subRuleNames.contains(parsed.target) && !missingTargets.contains(parsed.target) {
                    missingTargets.append("子规则「\(parsed.target)」")
                }
            }
            if parsed.type != "RULE-SET", parsed.type != "SUB-RULE", !parsed.target.isEmpty,
               !targets.contains(parsed.target),
               !groupNames.contains(parsed.target), !proxyNames.contains(parsed.target),
               !missingTargets.contains(parsed.target) {
                missingTargets.append(parsed.target)
            }
            // A RULE-SET rule's target is a group/proxy too.
            if parsed.type == "RULE-SET", !parsed.target.isEmpty,
               !targets.contains(parsed.target),
               !groupNames.contains(parsed.target), !proxyNames.contains(parsed.target),
               !missingTargets.contains(parsed.target) {
                missingTargets.append(parsed.target)
            }
        }
        // v0.2.227: the block-line loop above cannot see a flow-style
        // `rules: [RULE-SET,Name,T, ...]` line — name any set it
        // references that is still undefined, so the gate and the
        // repair can never both stay silent about the same reference.
        for name in ruleSetNamesReferenced(in: lines) {
            if !definedRuleSets.contains(name), !missingSets.contains(name) {
                missingSets.append(name)
            }
        }
        for name in missingSets {
            issues.append("规则引用了未定义的规则集「\(name)」（rule-providers 里没有它，核心会拒绝整个配置）")
        }
        for name in missingTargets {
            issues.append("规则指向了不存在的分组/节点「\(name)」")
        }
        return issues
    }

    /// Group names, proxy names and sub-rule-list names defined
    /// in `text` (block and flow styles; a flow-style section
    /// yields nothing for its own kind).
    private static func bakedNameSets(in lines: [String]) -> (groups: Set<String>, proxies: Set<String>, subRules: Set<String>) {
        var groups = Set<String>()
        var proxies = Set<String>()
        var subRules = Set<String>()
        if let range = topLevelSectionRanges(in: lines, key: "proxy-groups:").first,
           isSectionHeaderLine(lines[range.lowerBound], key: "proxy-groups:") {
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            for idx in (range.lowerBound + 1)..<range.upperBound {
                let line = lines[idx]
                if isSequenceItem(line, indent: indent) || isFlowSequenceItem(line, indent: indent) {
                    if let name = sequenceItemName(of: line, indent: indent) ?? flowGroupName(of: line) {
                        groups.insert(name)
                    }
                }
            }
        }
        if let range = topLevelSectionRanges(in: lines, key: "proxies:").first,
           isSectionHeaderLine(lines[range.lowerBound], key: "proxies:") {
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            for idx in (range.lowerBound + 1)..<range.upperBound {
                let line = lines[idx]
                if isSequenceItem(line, indent: indent) || isFlowSequenceItem(line, indent: indent) {
                    if let name = sequenceItemName(of: line, indent: indent) ?? flowGroupName(of: line) {
                        proxies.insert(name)
                    }
                }
            }
        }
        if let range = topLevelSectionRanges(in: lines, key: "sub-rules:").first,
           isSectionHeaderLine(lines[range.lowerBound], key: "sub-rules:") {
            let indent = sectionContentIndent(in: lines, after: range.lowerBound)
            for idx in (range.lowerBound + 1)..<range.upperBound {
                if let name = mappingKeyName(of: lines[idx], indent: indent) {
                    subRules.insert(name)
                }
            }
        }
        return (groups, proxies, subRules)
    }

    /// Parse one `rules:` line into (type, name, target): the
    /// RULE-SET / SUB-RULE name is field 2, the target is field
    /// 3 (field 2 for MATCH / FINAL). Quoted lines are
    /// unquoted first. Nil for blank / comment / non-rule lines.
    private static func parseRuleLine(_ rawLine: String) -> (type: String, name: String, target: String)? {
        // v0.2.227: strip a trailing comment (quote-aware) first, so a
        // quoted rule with a comment after it parses like a plain one.
        let trimmed = YamlParser.stripComment(rawLine).trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("- ") else { return nil }
        var rest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        if (rest.hasPrefix("\"") && rest.hasSuffix("\"") && rest.count >= 2) ||
            (rest.hasPrefix("'") && rest.hasSuffix("'") && rest.count >= 2) {
            rest = String(rest.dropFirst().dropLast())
        }
        let fields = rest.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let type = fields.first, !type.isEmpty else { return nil }
        let upper = type.uppercased()
        if upper == "MATCH" || upper == "FINAL" {
            return (type: upper, name: "", target: fields.count > 1 ? fields[1] : "")
        }
        guard fields.count >= 3 else { return nil }
        return (type: upper, name: fields[1], target: fields[2])
    }

    /// Every rule-set name referenced anywhere in `lines`, in
    /// first-reference order, deduped (v0.2.227). Unlike parseRuleLine
    /// this sees every shape: block `- RULE-SET,Name,Target`, flow
    /// `rules: [RULE-SET,Name,T, ...]` (quoted items or not), quoted
    /// whole-lines, and lines with trailing comments (stripped
    /// quote-aware first). Detection only — it never edits the rules
    /// themselves, so a flow-style `rules:` line is safe to read here
    /// even though it is not safely editable line-by-line. Used by
    /// the repair's append branch and the baked-text gate, so a
    /// reference can never hide from both at once (the 2026-12-02
    /// YouTube failure: a flow-style rule was invisible to the
    /// repair, which appended nothing, and the core rejected the
    /// whole config for the undeclared set).
    private static func ruleSetNamesReferenced(in lines: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in lines {
            let code = YamlParser.stripComment(raw)
            var searchFrom = code.startIndex
            while let range = code.range(of: "RULE-SET", options: .caseInsensitive, range: searchFrom..<code.endIndex) {
                // The char before must not extend the token (XRULE-SET).
                if range.lowerBound > code.startIndex {
                    let prev = code[code.index(before: range.lowerBound)]
                    if prev.isLetter || prev.isNumber || prev == "_" || prev == "-" {
                        searchFrom = range.upperBound
                        continue
                    }
                }
                var idx = range.upperBound
                while idx < code.endIndex, code[idx] == " " || code[idx] == "\t" {
                    idx = code.index(after: idx)
                }
                guard idx < code.endIndex, code[idx] == "," else {
                    searchFrom = range.upperBound
                    continue
                }
                idx = code.index(after: idx)
                while idx < code.endIndex, code[idx] == " " || code[idx] == "\t" {
                    idx = code.index(after: idx)
                }
                var end = idx
                while end < code.endIndex, code[end] != ",", code[end] != "]",
                      code[end] != "}", code[end] != "\"", code[end] != "'" {
                    end = code.index(after: end)
                }
                let name = String(code[idx..<end]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !seen.contains(name) {
                    seen.insert(name)
                    out.append(name)
                }
                searchFrom = range.upperBound
            }
        }
        return out
    }

    /// Download-first for rule providers (v0.2.219, P0
    /// standard 2): before a config that bakes `sub` is handed
    /// to the core, every mapped rule provider's content must
    /// already be downloaded and confined to the path the baked
    /// YAML points at. Providers whose ClashProvider content
    /// file AND confined file both exist non-empty are skipped
    /// (steady state: stat checks only, no download). Anything
    /// else throws an NSError naming the provider and the
    /// failure — the caller must surface it and abort the
    /// switch/apply instead of baking a file entry the core
    /// cannot resolve and falling back to the no-proxy default.
    /// Unmapped providers (http / inline / hand-written file
    /// path) are untouched: http is fetched natively by the
    /// core (a failed fetch only empties that provider), inline
    /// needs no file.
    @MainActor
    static func ensureRuleProviderFiles(for sub: CustomSubscription) async throws {
        guard let root = appGroupURL else {
            throw NSError(domain: "ConcordiOS", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "App Group 容器不可用，无法为规则提供方准备本地文件"])
        }
        let clashStore = ClashProviderStore()
        for provider in sub.ruleProviders {
            guard let ref = sub.ruleProviderMap[provider.name] else { continue }
            // v0.2.220: bake emits http (not file) for an http
            // provider with a URL, and never consults the map
            // for an inline provider — neither needs a confined
            // file, so a missing download record for one must
            // not abort the switch (the bake works fine without
            // it). Only providers bake can emit as `type: file`
            // need their content downloaded + confined here.
            if provider.kind == "inline" { continue }
            if provider.kind == "http", !provider.url.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            guard let record = clashStore.provider(id: ref.clashProviderId) else {
                throw NSError(domain: "ConcordiOS", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "规则提供方「\(provider.name)」的下载记录已丢失，请重新导入该提供方后再切换"])
            }
            let confinedRelative = "providers/\(sub.id.uuidString)/rules/\(ref.fileToken)"
            let confinedURL = root.appendingPathComponent(confinedRelative)
            let confinedUsable: Bool = {
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: confinedURL.path),
                      let size = attrs[.size] as? NSNumber else { return false }
                return size.intValue > 0
            }()
            let contentUsable: Bool = {
                guard let url = ClashProviderStore.contentFileURL(for: record),
                      let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                      let size = attrs[.size] as? NSNumber else { return false }
                return size.intValue > 0
            }()
            if confinedUsable && contentUsable { continue }
            do {
                guard try await clashStore.downloadContentIfStillExists(for: record) != nil else {
                    throw NSError(domain: "ConcordiOS", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "规则提供方「\(provider.name)」的下载记录在下载过程中被删除"])
                }
            } catch {
                throw NSError(domain: "ConcordiOS", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "规则提供方「\(provider.name)」下载失败：\(error.localizedDescription)，配置未应用"])
            }
            guard confinedRuleProviderFile(ref: ref, subID: sub.id) != nil,
                  providerFileIsUsable(path: confinedRelative) else {
                throw NSError(domain: "ConcordiOS", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "规则提供方「\(provider.name)」内容已下载，但无法写入核心读取路径 \(confinedRelative)，配置未应用"])
            }
        }
    }


    /// Extract the proxy-groups: section's items: each item's
    /// name and its full lines (the `- name:` line plus its
    /// deeper-indented children, plus blank/comment lines in
    /// between). Items whose name cannot be read (flow style, or
    /// a name that is not the first key) are skipped — they cannot
    /// be matched against the fresh text, so they are not
    /// preserved. Bake markers (`# concord-ios ...`) close the
    /// current group and are never part of a group block.
    /// Returns [] when the section is absent or inline.
    private static func proxyGroupBlocks(in lines: [String]) -> [(name: String, lines: [String])] {
        guard let keyIndex = lines.firstIndex(where: { $0 == "proxy-groups:" || $0.hasPrefix("proxy-groups: ") }),
              lines[keyIndex] == "proxy-groups:" else { return [] }
        let indent = sectionContentIndent(in: lines, after: keyIndex)
        var out: [(name: String, lines: [String])] = []
        var current: (name: String, lines: [String])?
        var idx = keyIndex + 1
        while idx < lines.endIndex {
            let line = lines[idx]
            if !line.isEmpty, !line.hasPrefix("#"),
               !line.hasPrefix(" "), !line.hasPrefix("\t") {
                break
            }
            if line.hasPrefix("# concord-ios") {
                if let cur = current { out.append(cur) }
                current = nil
                idx += 1
                continue
            }
            if isSequenceItem(line, indent: indent) {
                if let name = sequenceItemName(of: line, indent: indent) {
                    if let cur = current { out.append(cur) }
                    current = (name: name, lines: [line])
                } else {
                    if let cur = current { out.append(cur) }
                    current = nil
                }
            } else if var cur = current {
                cur.lines.append(line)
                current = cur
            }
            idx += 1
        }
        if let cur = current { out.append(cur) }
        return out
    }

    /// True when the line is a sequence item (`- ...`) at exactly
    /// `indent` leading spaces.
    private static func isSequenceItem(_ line: String, indent: Int) -> Bool {
        guard !line.isEmpty, !line.hasPrefix("#") else { return false }
        var count = 0
        for ch in line {
            if ch == " " || ch == "\t" { count += 1 } else { break }
        }
        guard count == indent else { return false }
        let rest = String(line.dropFirst(count))
        return rest.hasPrefix("- ") || rest == "-"
    }

    /// Shift block lines by `shift` spaces (positive adds,
    /// negative removes up to that many leading spaces). Empty
    /// and comment lines are left alone.
    private static func shiftLines(_ lines: [String], by shift: Int) -> [String] {
        guard shift != 0 else { return lines }
        if shift > 0 {
            let pad = String(repeating: " ", count: shift)
            return lines.map { line in
                line.isEmpty || line.hasPrefix("#") ? line : pad + line
            }
        }
        let n = -shift
        return lines.map { line in
            guard !line.isEmpty, !line.hasPrefix("#") else { return line }
            var count = 0
            for ch in line {
                if (ch == " " || ch == "\t") && count < n { count += 1 } else { break }
            }
            return String(line.dropFirst(count))
        }
    }

    /// Reads `dialer-proxy:` lines out of a profile's `proxies:`
    /// section, paired with the `- name:` line above each one.
    /// Exact-name matching: a dialer for "US" must not land on
    /// "US-2" (the old contains() match did exactly that).
    static func extractDialers(from text: String) -> [CustomDialer] {
        var out: [CustomDialer] = []
        let lines = text.components(separatedBy: "\n")
        guard let proxiesIndex = lines.firstIndex(where: { $0 == "proxies:" || $0.hasPrefix("proxies: ") }) else {
            return out
        }
        var currentName: String?
        for line in lines[(proxiesIndex + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") && !trimmed.isEmpty { break }
            if trimmed.hasPrefix("- name:") {
                currentName = Self.exactName(from: trimmed)
            } else if trimmed.hasPrefix("dialer-proxy:"), let name = currentName {
                let value = Self.exactName(from: trimmed, key: "dialer-proxy:")
                if !value.isEmpty {
                    out.append(CustomDialer(proxy: name, dialer: value))
                }
            }
        }
        return out
    }

    /// The value after `- name:` / `dialer-proxy:` with quotes
    /// stripped — the whole value, not a substring match.
    private static func exactName(from line: String, key: String = "- name:") -> String {
        guard let range = line.range(of: key) else { return "" }
        var value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) ||
            (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }

    /// Leading-space count of the first content line of the section
    /// starting after `keyIndex` (v0.2.196): the host's item indent.
    /// Empty and comment lines are skipped; a non-indented line
    /// means the section is empty (the next top-level key) and the
    /// default 2 is returned. A host that indents its sequence
    /// items at 4 spaces (良心云） needs the baked block shifted by
    /// 2, or the 2-space items dedent out of the host's sequence
    /// and the parser fails at the first custom item ("did not
    /// find expected key", line-87 — proven on the real 良心云
    /// host, 2026-11-30). A 2-space host (我的订阅） returns 2, so
    /// the shift is 0 and the bake is unchanged there.
    private static func sectionContentIndent(in lines: [String], after keyIndex: Int) -> Int {
        for idx in (keyIndex + 1)..<lines.endIndex {
            let line = lines[idx]
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                var count = 0
                for ch in line {
                    if ch == " " || ch == "\t" { count += 1 } else { break }
                }
                return count
            }
            return 2
        }
        return 2
    }

    /// Re-indent generated block lines by `shift` extra spaces
    /// (v0.2.196): every generator uses 2 as the base indent
    /// (groupYAML `  - name:`, providerYAML `  Name:`, rules
    /// `  - ...`, subRuleYAML `  Name:`); a host whose items sit
    /// deeper needs the whole block shifted or it dedents out of
    /// the host's sequence. Empty and comment lines are left
    /// alone; the begin/end marker comments are never passed
    /// through here.
    private static func reindent(_ lines: [String], by shift: Int) -> [String] {
        guard shift > 0 else { return lines }
        let pad = String(repeating: " ", count: shift)
        return lines.map { line in
            line.isEmpty || line.hasPrefix("#") ? line : pad + line
        }
    }

    /// Extract the mapping key name from a line that sits at
    /// exactly `indent` leading spaces (e.g. `  Apple:` or
    /// `  'Apple':` in a provider section). Returns the unquoted
    /// name, or nil when the line is not a mapping entry at that
    /// indent (blank, comment, a deeper child, or a sequence
    /// item). Handles a quoted name that itself contains `:`.
    private static func mappingKeyName(of line: String, indent: Int) -> String? {
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        var count = 0
        for ch in line {
            if ch == " " || ch == "\t" { count += 1 } else { break }
        }
        guard count == indent else { return nil }
        let rest = String(line.dropFirst(count))
        guard !rest.hasPrefix("-") else { return nil }
        if rest.hasPrefix("'") || rest.hasPrefix("\"") {
            let quote = rest.first!
            let afterOpen = rest.dropFirst()
            guard let close = afterOpen.firstIndex(of: quote) else { return nil }
            let name = String(afterOpen[..<close])
            let tail = afterOpen[afterOpen.index(after: close)...]
                .trimmingCharacters(in: .whitespaces)
            guard tail.hasPrefix(":") else { return nil }
            return name.isEmpty ? nil : name
        }
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let name = String(rest[..<colon]).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Extract the group name from a sequence-item line at exactly
    /// `indent` leading spaces (e.g. `  - name: Apple` or
    /// `  - name: "Apple"` in a proxy-groups section). Returns the
    /// unquoted name, or nil when the line is not a `- name:` item
    /// at that indent. (v0.2.207: removeNamedEntries only handled
    /// mapping entries, so proxy-groups dedupe was a no-op — the
    /// `- name:` lines were invisible to mappingKeyName.)
    private static func sequenceItemName(of line: String, indent: Int) -> String? {
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        var count = 0
        for ch in line {
            if ch == " " || ch == "\t" { count += 1 } else { break }
        }
        guard count == indent else { return nil }
        let rest = String(line.dropFirst(count))
        guard rest.hasPrefix("-") else { return nil }
        let afterDash = rest.dropFirst().trimmingCharacters(in: .whitespaces)
        guard afterDash.hasPrefix("name:") else { return nil }
        var value = String(afterDash.dropFirst("name:".count)).trimmingCharacters(in: .whitespaces)
        if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) ||
            (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
            value = String(value.dropFirst().dropLast())
        }
        return value.isEmpty ? nil : value
    }

    /// Remove host entries (and their child lines) whose mapping
    /// key is in `names`, inside the section that starts at
    /// `keyIndex` (the `key:` line). The section ends at the first
    /// non-empty, non-comment line at column 0 after the key (the
    /// next top-level key) or at end of file. Only entries at the
    /// section's own item indent are considered; deeper lines are
    /// children of the preceding entry and are removed with it.
    /// Blank and comment lines are kept (they belong to no entry).
    /// (v0.2.200: a host that defines a provider with the same
    /// name as a custom provider would otherwise produce two
    /// identical mapping keys in one section, and the core's YAML
    /// parser rejects the baked config — "mapping key already
    /// defined". The custom definition wins.)
    private static func removeNamedEntries(
        _ lines: inout [String], after keyIndex: Int, named names: Set<String>
    ) {
        let indent = sectionContentIndent(in: lines, after: keyIndex)
        var kept: [String] = []
        var idx = keyIndex + 1
        while idx < lines.endIndex {
            let line = lines[idx]
            // Section ends at the first non-empty, non-comment line at column 0.
            if !line.isEmpty, !line.hasPrefix("#"),
               !line.hasPrefix(" "), !line.hasPrefix("\t") {
                break
            }
            if let name = mappingKeyName(of: line, indent: indent) ?? sequenceItemName(of: line, indent: indent), names.contains(name) {
                // Skip this entry and its child lines (deeper
                // indent). Blank/comment lines are not children —
                // leave them for the outer loop to keep.
                idx += 1
                while idx < lines.endIndex {
                    let child = lines[idx]
                    if child.isEmpty || child.hasPrefix("#") { break }
                    var childIndent = 0
                    for ch in child {
                        if ch == " " || ch == "\t" { childIndent += 1 } else { break }
                    }
                    if childIndent > indent { idx += 1 } else { break }
                }
                continue
            }
            kept.append(line)
            idx += 1
        }
        lines.replaceSubrange((keyIndex + 1)..<idx, with: kept)
    }

    /// Insert (or re-insert) a marker-delimited block at the END
    /// of the `key:` section (after the section's own entries, so
    /// baked content never outranks them); when the key is missing,
    /// append the whole section at the end. An empty block just
    /// removes the stale one.
    private static func bakeSection(
        _ text: String, key: String, begin: String, end: String,
        lines: [String], dedupeNames: Set<String>? = nil
    ) -> String {
        var out = text.components(separatedBy: "\n")
        if let beginIndex = out.firstIndex(of: begin),
           let endIndex = out.firstIndex(of: end), endIndex >= beginIndex {
            out.removeSubrange(beginIndex...endIndex)
        }
        guard !lines.isEmpty else { return out.joined(separator: "\n") }
        if let keyIndex = out.firstIndex(where: { $0 == key || $0.hasPrefix(key + " ") }) {
            if out[keyIndex] == key {
                // B26-sub: the block belongs at the END of the
                // section, not right after the `key:` line — the old
                // position made custom rules outrank the
                // subscription author's own rules (first match
                // wins). The section ends at the first non-empty,
                // non-comment line at column 0 after the key (the
                // next top-level key); the block goes just before
                // it, or at the end of file.
                // v0.2.196: match the host's item indent — a
                // 4-space host takes a 2-space shift (see
                // sectionContentIndent / reindent above).
                // v0.2.200: dedupe — a host that already defines
                // a provider with a name the custom subscription
                // also defines would otherwise produce two
                // identical mapping keys in one section, and the
                // core's YAML parser rejects the baked config
                // ("mapping key already defined"). Remove the
                // host's entry first; the custom definition wins.
                // The provider sections and proxy-groups pass
                // dedupeNames (v0.2.207: groups too — a host group
                // with the same name would otherwise be baked a
                // second time and trap the launch Dictionary).
                if let names = dedupeNames, !names.isEmpty {
                    removeNamedEntries(&out, after: keyIndex, named: names)
                }
                let shift = max(0, sectionContentIndent(in: out, after: keyIndex) - 2)
                var block = [begin]
                block.append(contentsOf: reindent(lines, by: shift))
                block.append(end)
                var insertAt = out.endIndex
                for idx in (keyIndex + 1)..<out.endIndex {
                    let line = out[idx]
                    if line.isEmpty || line.hasPrefix("#") { continue }
                    if line.hasPrefix(" ") || line.hasPrefix("\t") { continue }
                    insertAt = idx
                    break
                }
                out.insert(contentsOf: block, at: insertAt)
            } else {
                // Inline value (e.g. `rules: []`): a block
                // inserted after a flow value is invalid YAML —
                // the parser is in block-mapping context, expects
                // a key, and finds a sequence/mapping start
                // instead ("did not find expected key"; v0.2.194
                // line-87 failure — both hosts fail at the same
                // line, i.e. a shared structural quirk, not a
                // host-specific entry). An EMPTY inline value
                // ([], {}, null, ~) carries no entries, so replace
                // the line with the bare key and fall through to
                // the section-end insert below. A NON-empty inline
                // value keeps the old behaviour (insert after the
                // line): still invalid YAML, but replacing the line
                // would silently drop the host's entries, and the
                // validation gate keeps refusing instead.
                let inlineValue = String(out[keyIndex].dropFirst(key.count))
                    .trimmingCharacters(in: .whitespaces)
                if ["[]", "{}", "null", "~", ""].contains(inlineValue) {
                    out[keyIndex] = key
                    // v0.2.196: same host-indent match as the
                    // bare-key branch — the section is empty here,
                    // so the shift is 0 unless the host has content
                    // lines after the (now bare) key.
                    let shift = max(0, sectionContentIndent(in: out, after: keyIndex) - 2)
                    var block = [begin]
                    block.append(contentsOf: reindent(lines, by: shift))
                    block.append(end)
                    var insertAt = out.endIndex
                    for idx in (keyIndex + 1)..<out.endIndex {
                        let line = out[idx]
                        if line.isEmpty || line.hasPrefix("#") { continue }
                        if line.hasPrefix(" ") || line.hasPrefix("\t") { continue }
                        insertAt = idx
                        break
                    }
                    out.insert(contentsOf: block, at: insertAt)
                } else {
                    var block = [begin]
                    block.append(contentsOf: lines)
                    block.append(end)
                    out.insert(contentsOf: block, at: keyIndex + 1)
                }
            }
        } else {
            if let last = out.last, !last.isEmpty { out.append("") }
            out.append(key)
            var block = [begin]
            block.append(contentsOf: lines)
            block.append(end)
            out.append(contentsOf: block)
        }
        return out.joined(separator: "\n")
    }

    // MARK: - Scoped map sections (dns / ntp / sniffer / tun)
    //
    // A scoped section is a YAML *map*, not a list, so the
    // append-into-the-profile's-section trick bakeSection uses
    // for groups / providers / rules does not work here:
    // appending `enable: true` under a profile that already has
    // `enable: false` creates duplicate keys in one mapping, and
    // the core's YAML parser rejects duplicate keys. A scoped
    // section therefore REPLACES the profile's own section, in
    // place, inside a marker block that also preserves the
    // profile's original section verbatim (as `#~ `-prefixed
    // lines) — so un-setting the section restores the original
    // exactly, and a subscription refresh re-preserves the
    // author's current section instead of a stale copy.
    //
    // Block layout (all comment lines at column 0 are legal YAML
    // anywhere):
    //   # concord-ios 自定义 DNS 开始
    //   # 取消自定义后恢复订阅原有配置（请勿手动编辑此块）
    //   #~ dns:
    //   #~   enable: false
    //   dns:
    //     enable: true
    //     ...
    //   # concord-ios 自定义 DNS 结束
    // With no original section there are simply no `#~ ` lines.

    /// The line range of a top-level `key:` section: the key line
    /// plus following blank / comment / indented lines, up to (not
    /// including) the next column-0 non-comment line or EOF. Nil
    /// when the key is absent. Matches bakeSection's rule for
    /// where a section ends.
    private static func topLevelSectionRange(in lines: [String], key: String) -> Range<Int>? {
        for idx in lines.indices {
            let line = lines[idx]
            guard line == key || line.hasPrefix(key + " ") else { continue }
            var end = idx + 1
            while end < lines.endIndex {
                let next = lines[end]
                if next.isEmpty || next.hasPrefix("#") || next.hasPrefix(" ") || next.hasPrefix("\t") {
                    end += 1
                } else {
                    break
                }
            }
            return idx..<end
        }
        return nil
    }

    /// The line range of a marker block, markers included. Nil
    /// when either marker is missing or the end precedes the begin.
    private static func markerBlockRange(in lines: [String], begin: String, end: String) -> Range<Int>? {
        guard let beginIndex = lines.firstIndex(of: begin),
              let endIndex = lines.firstIndex(of: end),
              endIndex >= beginIndex else { return nil }
        return beginIndex..<(endIndex + 1)
    }

    /// Splits a scoped marker block into its preserved original
    /// section lines (the `#~ `-prefixed lines, prefix stripped)
    /// and its baked lines (the `key:` line plus its indented
    /// content). Nil when the block is malformed (no `key:` line
    /// inside): the caller then rebuilds the block from scratch
    /// instead of trusting it.
    private static func parseScopedBlock(_ block: [String], key: String) -> (preserved: [String], baked: [String])? {
        guard block.count >= 3 else { return nil }
        var preserved: [String] = []
        var idx = 1
        while idx < block.count - 1 {
            let line = block[idx]
            if line.hasPrefix(scopedPreservePrefix) {
                preserved.append(String(line.dropFirst(scopedPreservePrefix.count)))
                idx += 1
            } else if line == "#~" {
                preserved.append("")
                idx += 1
            } else if line.hasPrefix("#") {
                // The note line (or any other comment): skip.
                idx += 1
            } else {
                break
            }
        }
        guard idx < block.count - 1,
              block[idx] == key || block[idx].hasPrefix(key + " ") else { return nil }
        return (preserved, Array(block[idx..<(block.count - 1)]))
    }

    /// Bake one scoped map section into profile YAML text.
    /// `lines` are the section's content lines (indented two
    /// spaces, without the `key:` line). When `lines` is empty
    /// the section is un-baked: any marker block is removed and
    /// the preserved original is put back; with no block at all
    /// the profile's own section is left untouched. Baking is
    /// idempotent: re-baking the same lines rebuilds the same
    /// block with the same preserved original.
    private static func bakeScopedSection(
        _ text: String, key: String, begin: String, end: String,
        lines: [String]
    ) -> String {
        var out = text.components(separatedBy: "\n")
        // 1. An existing marker block: take its preserved
        // original, then drop the block.
        var preserved: [String] = []
        var insertAt: Int? = nil
        if let blockRange = markerBlockRange(in: out, begin: begin, end: end) {
            let block = Array(out[blockRange])
            if let parsed = parseScopedBlock(block, key: key) {
                preserved = parsed.preserved
            }
            insertAt = blockRange.lowerBound
            out.removeSubrange(blockRange)
        }
        // 2. A live top-level section for this key is the current
        // original (a fresh download after a carried block, or the
        // profile's own section on first bake): preserve it and
        // remove it from the text. Fresh wins over the stored
        // copy from step 1 when both exist.
        if let sectionRange = topLevelSectionRange(in: out, key: key) {
            preserved = Array(out[sectionRange])
            if insertAt == nil { insertAt = sectionRange.lowerBound }
            out.removeSubrange(sectionRange)
        }
        // 3. Unset: put the preserved original back (or nothing
        // when there never was one).
        guard !lines.isEmpty else {
            if !preserved.isEmpty {
                out.insert(contentsOf: preserved, at: insertAt ?? out.endIndex)
            }
            return out.joined(separator: "\n")
        }
        // 4. Build the block and insert it where the section was
        // (or at the old block's place, or at end of file).
        var block = [begin, scopedNote]
        for line in preserved {
            block.append(line.isEmpty ? "#~" : scopedPreservePrefix + line)
        }
        block.append(key)
        block.append(contentsOf: lines)
        block.append(end)
        if let insertAt = insertAt {
            out.insert(contentsOf: block, at: insertAt)
        } else {
            if let last = out.last, !last.isEmpty { out.append("") }
            out.append(contentsOf: block)
        }
        return out.joined(separator: "\n")
    }

    /// Carries a scoped marker block from an old profile text into
    /// a fresh download. The old block's baked lines are kept, but
    /// the preserved original is replaced by the fresh text's own
    /// section (if any) — the subscription author's current
    /// section, not the stale one stored in the old block. A
    /// malformed old block (no `key:` line inside) is dropped
    /// rather than carried.
    private static func carryScopedBlock(
        _ blockLines: [String], key: String, begin: String, end: String,
        into text: String
    ) -> String {
        guard let parsed = parseScopedBlock(blockLines, key: key),
              !parsed.baked.isEmpty else { return text }
        var out = text.components(separatedBy: "\n")
        if let existing = markerBlockRange(in: out, begin: begin, end: end) {
            out.removeSubrange(existing)
        }
        var preserved = parsed.preserved
        var insertAt: Int? = nil
        if let sectionRange = topLevelSectionRange(in: out, key: key) {
            preserved = Array(out[sectionRange])
            insertAt = sectionRange.lowerBound
            out.removeSubrange(sectionRange)
        }
        var block = [begin, scopedNote]
        for line in preserved {
            block.append(line.isEmpty ? "#~" : scopedPreservePrefix + line)
        }
        block.append(contentsOf: parsed.baked)
        block.append(end)
        if let insertAt = insertAt {
            out.insert(contentsOf: block, at: insertAt)
        } else {
            if let last = out.last, !last.isEmpty { out.append("") }
            out.append(contentsOf: block)
        }
        return out.joined(separator: "\n")
    }

    // MARK: - Scoped-section YAML (keys are the core's kebab-case
    // RawConfig keys — SettingsStore's dns dict, NtpStore's
    // overlayDict, SnifferStore's overlayDict, OverrideStore's tun
    // specs). Only set fields emit lines; a section that sets
    // nothing returns [] and bakes nothing.

    /// `key:` followed by `  - value` items (2-space key indent,
    /// 4-space items). Empty / nil values emit nothing.
    private static func yamlStringList(_ key: String, _ values: [String]?) -> [String] {
        guard let values = values, !values.isEmpty else { return [] }
        var lines = ["  \(key):"]
        lines.append(contentsOf: values.map { "    - \(CustomProxy.quote($0))" })
        return lines
    }

    /// `key:` followed by `  - number` items.
    private static func yamlIntList(_ key: String, _ values: [Int]?) -> [String] {
        guard let values = values, !values.isEmpty else { return [] }
        var lines = ["  \(key):"]
        lines.append(contentsOf: values.map { "    - \($0)" })
        return lines
    }

    /// `key:` followed by sorted `  name: value` lines.
    private static func yamlStringMap(_ key: String, _ values: [String: String]?) -> [String] {
        guard let values = values, !values.isEmpty else { return [] }
        var lines = ["  \(key):"]
        for mapKey in values.keys.sorted() {
            lines.append("    \(CustomProxy.quote(mapKey)): \(CustomProxy.quote(values[mapKey] ?? ""))")
        }
        return lines
    }

    private static func dnsYAML(_ section: CustomDnsSection) -> [String] {
        var lines: [String] = []
        if let enable = section.enable { lines.append("  enable: \(enable)") }
        if let listen = section.listen, !listen.isEmpty { lines.append("  listen: \(CustomProxy.quote(listen))") }
        if let mark = section.listenRoutingMark { lines.append("  listen-routing-mark: \(mark)") }
        if let preferH3 = section.preferH3 { lines.append("  prefer-h3: \(preferH3)") }
        if let useHosts = section.useHosts { lines.append("  use-hosts: \(useHosts)") }
        if let useSystemHosts = section.useSystemHosts { lines.append("  use-system-hosts: \(useSystemHosts)") }
        if let respectRules = section.respectRules { lines.append("  respect-rules: \(respectRules)") }
        if let ipv6 = section.ipv6 { lines.append("  ipv6: \(ipv6)") }
        if let timeout = section.ipv6Timeout { lines.append("  ipv6-timeout: \(timeout)") }
        if let algorithm = section.cacheAlgorithm, !algorithm.isEmpty { lines.append("  cache-algorithm: \(CustomProxy.quote(algorithm))") }
        if let maxSize = section.cacheMaxSize { lines.append("  cache-max-size: \(maxSize)") }
        lines.append(contentsOf: yamlStringList("default-nameserver", section.defaultNameserver))
        if let mode = section.enhancedMode, !mode.isEmpty { lines.append("  enhanced-mode: \(CustomProxy.quote(mode))") }
        if let range = section.fakeIpRange, !range.isEmpty { lines.append("  fake-ip-range: \(CustomProxy.quote(range))") }
        if let range6 = section.fakeIpRange6, !range6.isEmpty { lines.append("  fake-ip-range6: \(CustomProxy.quote(range6))") }
        lines.append(contentsOf: yamlStringList("fake-ip-filter", section.fakeIpFilter))
        if let filterMode = section.fakeIpFilterMode, !filterMode.isEmpty { lines.append("  fake-ip-filter-mode: \(CustomProxy.quote(filterMode))") }
        if let ttl = section.fakeIpTtl { lines.append("  fake-ip-ttl: \(ttl)") }
        lines.append(contentsOf: yamlStringMap("nameserver-policy", section.nameserverPolicy))
        lines.append(contentsOf: yamlStringList("nameserver", section.nameserver))
        lines.append(contentsOf: yamlStringList("fallback", section.fallback))
        if let lazy = section.fallbackLazyQuery { lines.append("  fallback-lazy-query: \(lazy)") }
        lines.append(contentsOf: yamlStringList("proxy-server-nameserver", section.proxyServerNameserver))
        lines.append(contentsOf: yamlStringMap("proxy-server-nameserver-policy", section.proxyServerNameserverPolicy))
        lines.append(contentsOf: yamlStringList("direct-nameserver", section.directNameserver))
        if let follow = section.directNameserverFollowPolicy { lines.append("  direct-nameserver-follow-policy: \(follow)") }
        if let filter = section.fallbackFilter {
            let filterLines = dnsFallbackFilterYAML(filter)
            if !filterLines.isEmpty {
                lines.append("  fallback-filter:")
                lines.append(contentsOf: filterLines)
            }
        }
        return lines
    }

    /// The `fallback-filter:` map's content lines (4-space keys,
    /// 6-space list items). Empty when the filter sets nothing.
    private static func dnsFallbackFilterYAML(_ filter: CustomDnsFallbackFilter) -> [String] {
        var lines: [String] = []
        if let geoip = filter.geoip { lines.append("    geoip: \(geoip)") }
        if let code = filter.geoipCode, !code.isEmpty { lines.append("    geoip-code: \(CustomProxy.quote(code))") }
        if let geosite = filter.geosite, !geosite.isEmpty {
            lines.append("    geosite:")
            lines.append(contentsOf: geosite.map { "      - \(CustomProxy.quote($0))" })
        }
        if let ipcidr = filter.ipcidr, !ipcidr.isEmpty {
            lines.append("    ipcidr:")
            lines.append(contentsOf: ipcidr.map { "      - \(CustomProxy.quote($0))" })
        }
        if let domain = filter.domain, !domain.isEmpty {
            lines.append("    domain:")
            lines.append(contentsOf: domain.map { "      - \(CustomProxy.quote($0))" })
        }
        return lines
    }

    private static func ntpYAML(_ section: CustomNtpSection) -> [String] {
        var lines: [String] = []
        if let enable = section.enable { lines.append("  enable: \(enable)") }
        if let server = section.server, !server.isEmpty { lines.append("  server: \(CustomProxy.quote(server))") }
        if let port = section.port { lines.append("  port: \(port)") }
        if let interval = section.interval { lines.append("  interval: \(interval)") }
        if let dialerProxy = section.dialerProxy, !dialerProxy.isEmpty { lines.append("  dialer-proxy: \(CustomProxy.quote(dialerProxy))") }
        if let writeToSystem = section.writeToSystem { lines.append("  write-to-system: \(writeToSystem)") }
        return lines
    }

    private static func snifferYAML(_ section: CustomSnifferSection) -> [String] {
        var lines: [String] = []
        if let enable = section.enable { lines.append("  enable: \(enable)") }
        if let overrideDest = section.overrideDestination { lines.append("  override-destination: \(overrideDest)") }
        if let forceDnsMapping = section.forceDnsMapping { lines.append("  force-dns-mapping: \(forceDnsMapping)") }
        if let parsePureIp = section.parsePureIp { lines.append("  parse-pure-ip: \(parsePureIp)") }
        lines.append(contentsOf: yamlStringList("force-domain", section.forceDomain))
        lines.append(contentsOf: yamlStringList("skip-domain", section.skipDomain))
        lines.append(contentsOf: yamlStringList("skip-src-address", section.skipSrcAddress))
        lines.append(contentsOf: yamlStringList("skip-dst-address", section.skipDstAddress))
        var sniffLines: [String] = []
        sniffLines.append(contentsOf: sniffProtocolYAML("HTTP", section.sniffHttp))
        sniffLines.append(contentsOf: sniffProtocolYAML("TLS", section.sniffTls))
        sniffLines.append(contentsOf: sniffProtocolYAML("QUIC", section.sniffQuic))
        if !sniffLines.isEmpty {
            lines.append("  sniff:")
            lines.append(contentsOf: sniffLines)
        }
        return lines
    }

    /// One protocol's sniff config (`    HTTP:` + `      ports:` /
    /// `      override-destination:`). Empty when the protocol
    /// sets nothing (ports empty + override nil): an empty ports
    /// list is the protocol's standard port, so emitting it
    /// would inject a default.
    private static func sniffProtocolYAML(_ name: String, _ config: SniffProtocolConfig) -> [String] {
        var inner: [String] = []
        if !config.ports.isEmpty {
            inner.append("      ports:")
            // Port strings ("8080", "8000-9000") are quoted:
            // unquoted they would parse as numbers, and the
            // core reads them as strings.
            inner.append(contentsOf: config.ports.map { "        - \(CustomProxy.quote($0))" })
        }
        if let overrideDest = config.overrideDest { inner.append("      override-destination: \(overrideDest)") }
        guard !inner.isEmpty else { return [] }
        var lines = ["    \(name):"]
        lines.append(contentsOf: inner)
        return lines
    }

    private static func tunYAML(_ section: CustomTunSection) -> [String] {
        var lines: [String] = []
        if let enable = section.enable { lines.append("  enable: \(enable)") }
        if let stack = section.stack, !stack.isEmpty { lines.append("  stack: \(CustomProxy.quote(stack))") }
        if let mtu = section.mtu { lines.append("  mtu: \(mtu)") }
        if let congestion = section.congestionController, !congestion.isEmpty { lines.append("  congestion-controller: \(CustomProxy.quote(congestion))") }
        if let strictRoute = section.strictRoute { lines.append("  strict-route: \(strictRoute)") }
        lines.append(contentsOf: yamlStringList("route-address", section.routeAddress))
        lines.append(contentsOf: yamlStringList("route-exclude-address", section.routeExcludeAddress))
        lines.append(contentsOf: yamlStringList("dns-hijack", section.dnsHijack))
        if let udpTimeout = section.udpTimeout { lines.append("  udp-timeout: \(udpTimeout)") }
        if let disableIcmp = section.disableIcmpForwarding { lines.append("  disable-icmp-forwarding: \(disableIcmp)") }
        if let gso = section.gso { lines.append("  gso: \(gso)") }
        lines.append(contentsOf: yamlStringList("include-interface", section.includeInterface))
        lines.append(contentsOf: yamlStringList("exclude-interface", section.excludeInterface))
        lines.append(contentsOf: yamlIntList("include-uid", section.includeUid))
        lines.append(contentsOf: yamlIntList("exclude-uid", section.excludeUid))
        lines.append(contentsOf: yamlIntList("exclude-src-port", section.excludeSrcPort))
        lines.append(contentsOf: yamlIntList("exclude-dst-port", section.excludeDstPort))
        lines.append(contentsOf: yamlStringList("loopback-address", section.loopbackAddress))
        return lines
    }

    private static func groupYAML(_ group: CustomGroup) -> [String] {
        var lines = ["  - name: \(CustomProxy.quote(group.name))", "    type: \(group.type)"]
        if !group.members.isEmpty {
            lines.append("    proxies:")
            lines.append(contentsOf: group.members.map { "      - \(CustomProxy.quote($0))" })
        }
        if !group.useProviders.isEmpty {
            lines.append("    use:")
            lines.append(contentsOf: group.useProviders.map { "      - \(CustomProxy.quote($0))" })
        }
        // use-position: (v0.2.188, G2) a mapping provider ->
        // index among the group's own `proxies` (upstream
        // effectiveUsePosition: only providers that are also in
        // `use:` count, positions clamped >= 0 — the core reads
        // the map as-is, so bake it verbatim).
        if let usePosition = group.usePosition, !usePosition.isEmpty {
            lines.append("    use-position:")
            for (provider, position) in usePosition.sorted(by: { $0.key < $1.key }) {
                lines.append("      \(CustomProxy.quote(provider)): \(position)")
            }
        }
        if !group.url.isEmpty { lines.append("    url: \(CustomProxy.quote(group.url))") }
        if group.interval > 0 { lines.append("    interval: \(group.interval)") }
        if group.timeout > 0 { lines.append("    timeout: \(group.timeout)") }
        // v0.2.190 (G42): upstream `definition` gates these keys
        // by group type (clash_config.dart:138-153) — tolerance
        // url-test/smart only, policy-priority smart only,
        // default-selected selector only, hash-key load-balance
        // non-round-robin only. The core ignores out-of-type
        // keys, but baking them is a fidelity gap; the model
        // keeps the values, so switching the type back restores
        // them (same as upstream).
        if (group.type == "url-test" || group.type == "smart") && group.tolerance > 0 { lines.append("    tolerance: \(group.tolerance)") }
        if group.type == "smart", let policyPriority = group.policyPriority, !policyPriority.isEmpty { lines.append("    policy-priority: \(CustomProxy.quote(policyPriority))") }
        if group.type == "load-balance" && !group.strategy.isEmpty { lines.append("    strategy: \(group.strategy)") }
        // Tri-state lazy (v0.2.188, G12): nil = unset (bake
        // nothing — the core defaults to lazy), otherwise the
        // stored value, INCLUDING false (test immediately).
        // Baking `lazy: false` when the user asked for it is the
        // whole point; the old code only ever wrote `lazy: true`.
        if let lazy = group.lazy { lines.append("    lazy: \(lazy)") }
        if group.hidden { lines.append("    hidden: true") }
        if group.disableUDP { lines.append("    disable-udp: true") }
        if !group.icon.isEmpty { lines.append("    icon: \(CustomProxy.quote(group.icon))") }
        if let maxFailedTimes = group.maxFailedTimes { lines.append("    max-failed-times: \(maxFailedTimes)") }
        if let expectedStatus = group.expectedStatus, !expectedStatus.isEmpty { lines.append("    expected-status: \(CustomProxy.quote(expectedStatus))") }
        if let emptyFallback = group.emptyFallback, !emptyFallback.isEmpty { lines.append("    empty-fallback: \(CustomProxy.quote(emptyFallback))") }
        if group.type == "select", let defaultSelected = group.defaultSelected, !defaultSelected.isEmpty { lines.append("    default-selected: \(CustomProxy.quote(defaultSelected))") }
        if group.type == "load-balance" && group.strategy != "round-robin", let hashKey = group.hashKey, !hashKey.isEmpty { lines.append("    hash-key: \(CustomProxy.quote(hashKey))") }
        if !group.filter.isEmpty { lines.append("    filter: \(CustomProxy.quote(group.filter))") }
        if !group.excludeFilter.isEmpty { lines.append("    exclude-filter: \(CustomProxy.quote(group.excludeFilter))") }
        // (v0.2.188, G2) exclude-type / include-all-*.
        if !group.excludeType.isEmpty { lines.append("    exclude-type: \(CustomProxy.quote(group.excludeType))") }
        if group.includeAllProxies { lines.append("    include-all-proxies: true") }
        if group.includeAllProviders { lines.append("    include-all-providers: true") }
        return lines
    }

    /// One named sub-rule list (v0.2.188, G7): the name as a
    /// mapping key, then the rules as a list of rule strings
    /// (CustomRule.text — FINAL already rewritten to MATCH there).
    private static func subRuleYAML(_ subRule: CustomSubRule) -> [String] {
        var lines = ["  \(CustomProxy.quote(subRule.name)):"]
        lines.append(contentsOf: subRule.rules.map { "    - \(CustomProxy.quote($0.text))" })
        return lines
    }

    /// App Group root — where the app writes shared files. The
    /// EXTENSION core's home is this directory (PacketTunnel
    /// core.init {"home": <app-group dir>}); the IN-APP core's
    /// home is separate (ApplicationSupport/ConcordAppCore) and is
    /// seeded from here before boot (AppCore.seedProviderCache).
    /// Confined provider files are written under here, but the
    /// baked YAML carries RELATIVE providers/... paths so
    /// HomeDir::confine resolves them under EACH core's home.
    private static var appGroupURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID)
    }

    /// Age-encrypted marker sniff (ProfileStore.looksAgeEncrypted
    /// equivalent, local so bake stays self-contained): the first
    /// 64 bytes contain the age header.
    private static func isAgeEncryptedData(_ data: Data) -> Bool {
        let head = data.prefix(64)
        guard let text = String(data: head, encoding: .ascii) else { return false }
        return text.contains("age-encryption.org/v1")
    }

    /// The stored age private key for one URL profile
    /// (v0.2.157): read straight from the persisted profiles
    /// list instead of instantiating ProfileStore — its init
    /// runs migrations + Combine sinks, which must not run
    /// inside the synchronous bake path. profiles.v1 is plain
    /// JSON in UserDefaults (ProfileStore.storageKey); a
    /// missing or undecodable list just means no key.
    private static func ageSecretKey(forProfileId profileId: UUID) -> String? {
        guard let data = UserDefaults.standard.data(forKey: "ConcordiOS.profiles.v1"),
              let profiles = try? JSONDecoder().decode([Profile].self, from: data) else { return nil }
        return profiles.first { $0.id == profileId }?.ageSecretKey
    }

    /// Whether an age secret key is well-formed (v0.2.157,
    /// behaviour-audit B3): the core runs
    /// crypt::verify_secret_key on every non-empty
    /// `age-secret-key:` at parse time (provider.rs:247-249)
    /// and rejects the WHOLE config on a malformed key — so a
    /// typo'd stored key baked here would break the VPN
    /// entirely, not just that provider. The check is the age
    /// identity format: HRP `age-secret-key-` (15 chars,
    /// trailing dash — age-0.11.5 x25519.rs
    /// SECRET_KEY_PREFIX) + `1` separator + 58 bech32 chars
    /// (32-byte X25519 secret → 52 data + 6 checksum chars;
    /// 74 chars total, e.g. `AGE-SECRET-KEY-1…`), verified
    /// with the BIP-173 bech32 polymod (chk == 1).
    /// Post-quantum keys (`AGE-SECRET-KEY-PQ-1…`) fail the hrp
    /// check, matching the core's explicit rejection. A
    /// well-formed but wrong-identity key still passes — only
    /// the core can tell it decrypts nothing — and fails
    /// per-provider at pull time, exactly like before 157. The
    /// algorithm was validated in Python against BIP-173
    /// vectors + 200 generated age keys (round-trip encode →
    /// verify, typo rejection) before porting; Swift's UInt32
    /// arithmetic matches bit-for-bit (all values stay under
    /// 2^30 after masking, so no overflow trap can fire).
    /// (An earlier draft used the 14-char HRP `age-secret-key`
    /// — no trailing dash — which rejected every genuine key;
    /// caught by the behaviour re-audit against the core's
    /// SECRET_KEY_PREFIX. The Python validator now encodes
    /// with the correct HRP and checks the auditor's sample
    /// genuine-format key.)
    private static func isValidAgeSecretKey(_ key: String) -> Bool {
        // bech32 is case-insensitive but not mixed-case; keys
        // are stored upper-case, lower-case is accepted too.
        guard key == key.uppercased() || key == key.lowercased() else { return false }
        let lower = key.lowercased()
        guard let sep = lower.lastIndex(of: "1") else { return false }
        let hrp = String(lower[..<sep])
        let dataPart = String(lower[lower.index(after: sep)...])
        guard hrp == "age-secret-key-", dataPart.count == 58 else { return false }
        let charset = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
        var values: [UInt32] = []
        values.reserveCapacity(15 + 1 + 15 + 58)
        for scalar in hrp.unicodeScalars { values.append(UInt32(scalar.value >> 5)) }
        values.append(0)
        for scalar in hrp.unicodeScalars { values.append(UInt32(scalar.value & 31)) }
        for ch in dataPart {
            guard let idx = charset.firstIndex(of: ch) else { return false }
            values.append(UInt32(charset.distance(from: charset.startIndex, to: idx)))
        }
        return bech32Polymod(values) == 1
    }

    /// The BIP-173 bech32 checksum polymod (v0.2.157, for
    /// isValidAgeSecretKey): generator constants per the spec.
    private static func bech32Polymod(_ values: [UInt32]) -> UInt32 {
        let gen: [UInt32] = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
        var chk: UInt32 = 1
        for v in values {
            let top = chk >> 25
            chk = ((chk & 0x1ffffff) << 5) ^ v
            for i in 0..<5 where ((top >> i) & 1) == 1 {
                chk ^= gen[i]
            }
        }
        return chk
    }

    /// Confined file for a mapped proxy provider (upstream
    /// confineProviders shape): copies the URL Profile's
    /// downloaded file (profiles/<profileId>.yaml —
    /// ProfileStore.profilesDirectory) to
    /// providers/<subID>/proxies/<fileToken>.yaml and returns the
    /// RELATIVE path for the baked YAML (see appGroupURL: an
    /// absolute App Group path fails confine in the in-app core,
    /// whose home is separate; the relative path resolves under
    /// both homes). Nil when the App Group is unavailable, the
    /// profile file is missing, or its content is age-encrypted
    /// — then the bake falls back to `type: http` and the mapped
    /// profile's stored ageSecretKey is baked as `age-secret-key:`
    /// (v0.2.157; the engine passes def.age_secret_key into
    /// parse_provider_content for both file and http sources —
    /// group provider/mod.rs:147,602 — so the core decrypts the
    /// download itself). The file holds the full subscription YAML;
    /// parse_provider_content takes the `proxies:` list from it
    /// and ignores the other keys.
    private static func confinedProxyProviderFile(ref: ProviderProfileRef, subID: UUID) -> String? {
        guard let root = appGroupURL else { return nil }
        let source = root.appendingPathComponent("profiles/\(ref.profileId.uuidString).yaml")
        guard let data = try? Data(contentsOf: source), !isAgeEncryptedData(data) else { return nil }
        let relative = "providers/\(subID.uuidString)/proxies/\(ref.fileToken).yaml"
        let dest = root.appendingPathComponent(relative)
        do {
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)
        } catch { return nil }
        return relative
    }

    /// Confined file for a mapped rule provider: copies the
    /// ClashProvider record's downloaded content to
    /// providers/<subID>/rules/<fileToken> and returns the
    /// RELATIVE path for the baked YAML (same two-homes reason as
    /// confinedProxyProviderFile). Nil when the record or its
    /// content file is missing (the http fallback then applies).
    private static func confinedRuleProviderFile(ref: RuleProviderRef, subID: UUID) -> String? {
        guard let root = appGroupURL else { return nil }
        let store = ClashProviderStore()
        guard let record = store.provider(id: ref.clashProviderId),
              let contentURL = ClashProviderStore.contentFileURL(for: record),
              let data = try? Data(contentsOf: contentURL), !data.isEmpty else { return nil }
        let relative = "providers/\(subID.uuidString)/rules/\(ref.fileToken)"
        let dest = root.appendingPathComponent(relative)
        do {
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)
        } catch { return nil }
        return relative
    }

    // MARK: - Provider delete cleanup (v0.2.152, C20-b3)

    /// Deletes one confined file under the app group home
    /// (providers/<subID>/proxies|rules/<fileToken>[.yaml]).
    /// Missing file = already gone; never an error.
    private static func deleteConfinedFile(relative: String) {
        guard let root = appGroupURL else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(relative))
    }

    /// Resolves a core-reported provider path to the custom
    /// subscription + rule-provider definition that owns it, when
    /// the path is a confined file this app wrote. The core
    /// confines relative paths against its home (platform/home
    /// confine: relative → home.join), so provider.path is the
    /// ABSOLUTE path <home>/providers/<uuid>/rules/<token> — match
    /// the trailing four components, then confirm the token in
    /// the owning sub's ruleProviderMap (the map key is the
    /// provider name). Nil for any other path: profile-defined /
    /// http-cache providers have no delete here (upstream
    /// proxies/providers.dart has no delete either). Takes the
    /// subscriptions to scan so a list page does not re-read the
    /// file once per row.
    static func ownerOfConfinedRuleProvider(path: String, in subscriptions: [CustomSubscription]) -> (sub: CustomSubscription, provider: CustomProvider)? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 4,
              parts[parts.count - 4] == "providers",
              parts[parts.count - 2] == "rules",
              let subID = UUID(uuidString: parts[parts.count - 3]) else { return nil }
        let token = parts[parts.count - 1]
        guard let sub = subscriptions.first(where: { $0.id == subID }),
              let name = sub.ruleProviderMap.first(where: { $0.value.fileToken == token })?.key,
              let provider = sub.ruleProviders.first(where: { $0.name == name }) else { return nil }
        return (sub, provider)
    }

    /// Deletes the confined proxy files whose providerProfileMap
    /// entry pointed at `profileID` (v0.2.152; 148 leftover #3).
    /// Call BEFORE stripping those map entries — afterwards the
    /// fileTokens are gone. The bake already falls back to http
    /// for a deleted profile (ProfileStore.delete); this only
    /// stops the orphaned files accumulating under
    /// providers/<subID>/proxies/.
    static func deleteConfinedProxyFiles(forProfileID profileID: UUID) {
        let store = CustomSubscriptionStore()
        for sub in store.subscriptions {
            for ref in sub.providerProfileMap.values where ref.profileId == profileID {
                deleteConfinedFile(relative: "providers/\(sub.id.uuidString)/proxies/\(ref.fileToken).yaml")
            }
        }
    }

    /// After a subscription is saved, removes the leftovers of
    /// every provider definition that disappeared between `old`
    /// and `new` (diffed by stable provider `id`, per kind) and
    /// returns the cleaned-up names. Deleted = the id is gone:
    /// a RENAMED provider (same id, new name — v0.2.155) is never
    /// "deleted", so its map entry + confined file survive the
    /// rename (the map key moves in the draft instead; see
    /// CustomSubscriptionEditorView.renameProviderReferences).
    /// Name-based diffing (pre-155) misread a rename as a delete
    /// and also deleted BOTH of two same-named providers when
    /// only one was removed. Proxy provider: strip its
    /// providerProfileMap entry (the mapped URL Profile itself is
    /// NOT deleted — it is a standalone profile) and delete its
    /// confined file. Rule provider: strip its ruleProviderMap
    /// entry, delete its confined file, and delete the
    /// ClashProvider record (record + content file) only when no
    /// other subscription still references the same record.
    /// The running engine drops the provider at the next
    /// config.apply — apply rebuilds both provider sets fresh
    /// from the profile and carry_rule_sets only carries
    /// providers in the new list (core apply.rs:578/601-602/
    /// 695-705). No core RPC exists or is needed: the engine has
    /// no provider registry independent of the applied config
    /// (providers.rs: list/get/update/sideLoad/healthCheck only),
    /// and the core http cache (proxies/<md5(url)>) is keyed by
    /// URL and shared across profiles, so it must NOT be deleted
    /// — initial() only loads it for providers in the current
    /// config, so a stale cache file cannot resurrect a deleted
    /// provider.
    @discardableResult
    static func cleanupDeletedProviders(old: CustomSubscription, new: CustomSubscription) -> [String] {
        let store = CustomSubscriptionStore()
        guard var saved = store.subscriptions.first(where: { $0.id == new.id }) else { return [] }
        var cleaned: [String] = []
        for provider in old.proxyProviders where !new.proxyProviders.contains(where: { $0.id == provider.id }) {
            // v0.2.155 audit B1: the map is name-keyed, so two
            // same-named providers share ONE entry + one confined
            // file. Only strip/delete when no same-named provider
            // survives in `new` — otherwise the survivor loses
            // its map entry and file.
            if !new.proxyProviders.contains(where: { $0.name == provider.name }) {
                if let ref = saved.providerProfileMap[provider.name] {
                    saved.providerProfileMap.removeValue(forKey: provider.name)
                    deleteConfinedFile(relative: "providers/\(saved.id.uuidString)/proxies/\(ref.fileToken).yaml")
                }
            }
            cleaned.append(provider.name)
        }
        for provider in old.ruleProviders where !new.ruleProviders.contains(where: { $0.id == provider.id }) {
            // Same B1 guard as above: only strip the shared map
            // entry / confined file / ClashProvider record when
            // no same-named rule provider survives in `new`.
            if !new.ruleProviders.contains(where: { $0.name == provider.name }) {
                if let ref = saved.ruleProviderMap[provider.name] {
                    saved.ruleProviderMap.removeValue(forKey: provider.name)
                    deleteConfinedFile(relative: "providers/\(saved.id.uuidString)/rules/\(ref.fileToken)")
                    let clashId = ref.clashProviderId
                    // stillUsed reads the store snapshot taken at the
                    // top of this function (pre-update): the same-sub
                    // clause uses the already-stripped local `saved`
                    // map, and other subs are excluded from `saved`
                    // by id — so a record shared with another sub
                    // (or with a second provider in this sub) survives.
                    // Do not reorder the strip above this check.
                    let stillUsed = store.subscriptions.contains {
                        $0.id != saved.id && $0.ruleProviderMap.values.contains { $0.clashProviderId == clashId }
                    } || saved.ruleProviderMap.values.contains { $0.clashProviderId == clashId }
                    if !stillUsed {
                        let clashStore = ClashProviderStore()
                        if let record = clashStore.provider(id: clashId) { clashStore.delete(record) }
                    }
                }
                // v0.2.157: strip the scoped DNS / sniffer
                // `rule-set:` references (the 152 gap — the
                // delete mirror of 156's rename-path strip).
                // Both callers persist the edited copy before
                // calling this, so `saved` (reloaded here)
                // normally already carries the draft strip; this
                // makes cleanup self-contained if a future caller
                // forgets it. The strip is idempotent.
                stripRuleSetPolicyReferences(in: &saved, deletedName: provider.name)
            }
            cleaned.append(provider.name)
        }
        guard !cleaned.isEmpty else { return [] }
        store.update(saved)
        return cleaned
    }

    /// Providers renamed between `old` and `new` (v0.2.155):
    /// matched by stable provider `id`, name differs. The rename
    /// itself (references + map-key move) happens in the editor
    /// draft (CustomSubscriptionEditorView.renameProviderReferences)
    /// as soon as the sheet saves; this only detects that a
    /// rename happened so saveDraft can re-apply the active
    /// profile — the baked YAML key changes, so the running
    /// engine must re-apply, exactly like a delete cleanup.
    static func renamedProviders(old: CustomSubscription, new: CustomSubscription) -> [(kind: String, oldName: String, newName: String)] {
        var renamed: [(kind: String, oldName: String, newName: String)] = []
        for provider in old.proxyProviders {
            if let current = new.proxyProviders.first(where: { $0.id == provider.id }),
               current.name != provider.name {
                renamed.append((kind: "proxy", oldName: provider.name, newName: current.name))
            }
        }
        for provider in old.ruleProviders {
            if let current = new.ruleProviders.first(where: { $0.id == provider.id }),
               current.name != provider.name {
                renamed.append((kind: "rule", oldName: provider.name, newName: current.name))
            }
        }
        return renamed
    }

    // MARK: - Cross-subscription rename (v0.2.156, upstream parity)

    /// RULE-SET rule content, matched after trimming (same
    /// predicate as the editor's ruleSetNames, v0.2.155 audit
    /// N1). Case is NOT folded — the core / YAML keys are
    /// case-sensitive.
    private static func ruleSetNameMatches(_ content: String, _ name: String) -> Bool {
        content.trimmingCharacters(in: .whitespacesAndNewlines) == name
    }

    /// Renames a provider inside one subscription (v0.2.155,
    /// moved here verbatim from the editor so the cross-sub
    /// rename paths share the same reference set): rewrites
    /// every reference to the old name and moves the map key.
    /// The reference set is the same one removeProviders strips
    /// on delete: groups' `use:` AND member entries, dialers
    /// naming the provider on either end, RULE-SET rules naming
    /// a deleted rule provider.
    /// - The map key moves, the value is kept: the confined file
    ///   is named by fileToken, not by name, so no file moves
    ///   and no re-download is needed.
    /// - The shared ClashProvider record is NOT renamed by this
    ///   helper (see renameClashProviderRecord): other
    ///   subscriptions may reference the same record under the
    ///   old name; only this sub's map key moves.
    /// - The provider definition itself is replaced by the caller
    ///   (by id) after this runs.
    static func renameProviderReferences(in copy: inout CustomSubscription, kind: String, oldName: String, newName: String) {
        if kind == "proxy" {
            for index in copy.groups.indices {
                copy.groups[index].useProviders = copy.groups[index].useProviders.map { $0 == oldName ? newName : $0 }
                copy.groups[index].members = copy.groups[index].members.map { $0 == oldName ? newName : $0 }
                // use-position keys are provider names too
                // (v0.2.188, G2): follow the rename, unless the
                // new name already has a position (then leave
                // the old key — upstream filters it out since
                // the provider is no longer in `use:`).
                if var usePosition = copy.groups[index].usePosition,
                   usePosition[newName] == nil,
                   let position = usePosition.removeValue(forKey: oldName) {
                    usePosition[newName] = position
                    copy.groups[index].usePosition = usePosition
                }
            }
            for index in copy.dialers.indices {
                if copy.dialers[index].proxy == oldName { copy.dialers[index].proxy = newName }
                if copy.dialers[index].dialer == oldName { copy.dialers[index].dialer = newName }
            }
            // v0.2.155 audit N6: when the old name is duplicated
            // within the kind, the single map entry may belong to
            // the other twin — leave the key alone rather than
            // reassign shared state on ambiguous data (the
            // duplicate is already flagged by validationIssues).
            if copy.proxyProviders.filter({ $0.name == oldName }).count <= 1,
               let ref = copy.providerProfileMap.removeValue(forKey: oldName) {
                copy.providerProfileMap[newName] = ref
            }
        } else {
            for index in copy.rules.indices where copy.rules[index].type == "RULE-SET" && ruleSetNameMatches(copy.rules[index].content, oldName) {
                copy.rules[index].content = newName
            }
            // Same N6 guard as the proxy branch.
            if copy.ruleProviders.filter({ $0.name == oldName }).count <= 1,
               let ref = copy.ruleProviderMap.removeValue(forKey: oldName) {
                copy.ruleProviderMap[newName] = ref
            }
        }
    }

    /// Rewrites `rule-set:NAME` references to a rule provider
    /// inside one subscription's scoped DNS / sniffer sections
    /// (v0.2.156; upstream `renamedRuleSets`,
    /// references.dart:285-309). Policy keys are `rule-set:NAME`
    /// (case-insensitive prefix, the remainder is the name — a
    /// comma list names several sets); fake-ip-filter entries
    /// are RULE-SET,... rule text; sniffer lists hold
    /// `rule-set:a,b` entries. Anything that does not name the
    /// old provider passes through untouched.
    /// `rule-set:a,b` → names renamed inside the list
    /// (v0.2.156; upstream `_renamedRuleSetsIn`). The prefix
    /// match is case-insensitive; the prefix itself is preserved
    /// verbatim, and each renamed item keeps its surrounding
    /// whitespace (logic-audit N3). A second colon after the
    /// list is not a provider reference (upstream truncates the
    /// range there) — such keys pass through unchanged. Hoisted
    /// out of renameRuleSetPolicyReferences so the validator
    /// (renameClashProviderIssue) can preview collisions
    /// (logic-audit B2).
    private static func renamedRuleSetList(_ text: String, oldName: String, newName: String) -> String {
        let lower = text.lowercased()
        guard lower.hasPrefix("rule-set:") else { return text }
        let prefix = String(text.prefix("rule-set:".count))
        let rest = String(text.dropFirst("rule-set:".count))
        let renamed = rest.split(separator: ",", omittingEmptySubsequences: false)
            .map { part -> String in
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard trimmed == oldName else { return String(part) }
                let leading = part.prefix(while: { $0.isWhitespace })
                let trailing = part.reversed().prefix(while: { $0.isWhitespace })
                return String(leading) + newName + String(trailing.reversed())
            }
        return prefix + renamed.joined(separator: ",")
    }

    /// Removes one provider name from a `rule-set:` list
    /// (v0.2.157, the delete mirror of renamedRuleSetList): nil
    /// when the whole entry names only the deleted provider (or
    /// the list empties once it is removed), otherwise the list
    /// with that name dropped. Same matching as the rename path
    /// — case-insensitive `rule-set:` prefix (preserved verbatim),
    /// each list item compared after trimming (core keys are
    /// case-sensitive, so no folding), survivors keep their
    /// surrounding whitespace. Non-`rule-set:` text passes
    /// through unchanged (the caller handles the `RULE-SET,`
    /// rule-text form separately).
    private static func strippedRuleSetList(_ text: String, deletedName: String) -> String? {
        let lower = text.lowercased()
        guard lower.hasPrefix("rule-set:") else { return text }
        let prefix = String(text.prefix("rule-set:".count))
        let rest = String(text.dropFirst("rule-set:".count))
        let kept = rest.split(separator: ",", omittingEmptySubsequences: false)
            .filter { $0.trimmingCharacters(in: .whitespaces) != deletedName }
        guard kept.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        return prefix + kept.joined(separator: ",")
    }

    /// Whether text is a leading `RULE-SET, NAME` rule naming
    /// one provider (v0.2.157): the delete-side predicate for
    /// fake-ip-filter entries, mirroring the leading pass of
    /// renamedRuleText (same regex, same name-span rules — the
    /// name ends at `,` or `)`, surrounding whitespace ignored).
    private static func isRuleSetRuleText(_ text: String, name: String) -> Bool {
        guard let range = text.range(of: #"^\s*RULE-SET\s*,\s*"#, options: [.regularExpression, .caseInsensitive]) else { return false }
        let after = text[range.upperBound...]
        let nameEnd = after.firstIndex(where: { $0 == "," || $0 == ")" }) ?? after.endIndex
        return after[..<nameEnd].trimmingCharacters(in: .whitespaces) == name
    }

    /// Strips `rule-set:NAME` references to a deleted rule
    /// provider from one subscription's scoped DNS / sniffer
    /// sections (v0.2.157; the delete mirror of 156's
    /// renameRuleSetPolicyReferences — the 152 gap). Policy-dict
    /// keys naming only the deleted provider are removed; list
    /// keys drop the name (and go away when the list empties — a
    /// rewritten key that already exists keeps ITS value, the
    /// removed entry's value served the deleted set only);
    /// fake-ip-filter entries naming the provider go away (both
    /// the `rule-set:` list form and the leading `RULE-SET,`
    /// rule-text form); sniffer list entries drop the name.
    /// Nested `(RULE-SET, NAME)` occurrences inside a larger
    /// rule text are left alone: the rename path could rewrite
    /// them in place, but a delete has no valid in-place
    /// rewrite that preserves the rest of the rule.
    /// Callers run this only when no same-named provider
    /// survives (the same B1 guard as the map/file/record
    /// cleanup) — a surviving twin still owns these references.
    static func stripRuleSetPolicyReferences(in sub: inout CustomSubscription, deletedName: String) {
        if var dns = sub.dns {
            if var policy = dns.nameserverPolicy {
                // Two-phase (v0.2.157, logic-audit B3): dict
                // iteration order is unspecified, so inserting a
                // rewrite while other keys still stand resolves a
                // collision nondeterministically — two keys can
                // strip to the same target ("rule-set:A,B" and
                // "rule-set:B,A" both become "rule-set:B" when A
                // is deleted) and whichever is visited first
                // would win. Compute all rewrites first, drop
                // every key that changes or empties, then insert
                // each rewrite only when its target is absent
                // from the FINAL key set: a pre-existing survivor
                // keeps ITS value, and ties between two rewrites
                // resolve by sorted original key (first wins),
                // deterministically. (Iterating Array(policy.keys)
                // — a snapshot — because phase 1 mutates the dict.)
                var rewrites: [(key: String, stripped: String, value: String)] = []
                for key in Array(policy.keys) {
                    guard let stripped = strippedRuleSetList(key, deletedName: deletedName) else {
                        policy.removeValue(forKey: key)
                        continue
                    }
                    guard stripped != key, let value = policy.removeValue(forKey: key) else { continue }
                    rewrites.append((key: key, stripped: stripped, value: value))
                }
                for rewrite in rewrites.sorted(by: { $0.key < $1.key }) {
                    if policy[rewrite.stripped] == nil { policy[rewrite.stripped] = rewrite.value }
                }
                dns.nameserverPolicy = policy
            }
            if var policy = dns.proxyServerNameserverPolicy {
                // Two-phase, same as nameserverPolicy above
                // (logic-audit B3): same nondeterministic
                // collision when two keys strip to one target.
                var rewrites: [(key: String, stripped: String, value: String)] = []
                for key in Array(policy.keys) {
                    guard let stripped = strippedRuleSetList(key, deletedName: deletedName) else {
                        policy.removeValue(forKey: key)
                        continue
                    }
                    guard stripped != key, let value = policy.removeValue(forKey: key) else { continue }
                    rewrites.append((key: key, stripped: stripped, value: value))
                }
                for rewrite in rewrites.sorted(by: { $0.key < $1.key }) {
                    if policy[rewrite.stripped] == nil { policy[rewrite.stripped] = rewrite.value }
                }
                dns.proxyServerNameserverPolicy = policy
            }
            if let filter = dns.fakeIpFilter {
                dns.fakeIpFilter = filter.compactMap { entry -> String? in
                    guard let stripped = strippedRuleSetList(entry, deletedName: deletedName) else { return nil }
                    return isRuleSetRuleText(stripped, name: deletedName) ? nil : stripped
                }
            }
            sub.dns = dns
        }
        if var sniffer = sub.sniffer {
            if let list = sniffer.forceDomain { sniffer.forceDomain = list.compactMap { strippedRuleSetList($0, deletedName: deletedName) } }
            if let list = sniffer.skipDomain { sniffer.skipDomain = list.compactMap { strippedRuleSetList($0, deletedName: deletedName) } }
            if let list = sniffer.skipSrcAddress { sniffer.skipSrcAddress = list.compactMap { strippedRuleSetList($0, deletedName: deletedName) } }
            if let list = sniffer.skipDstAddress { sniffer.skipDstAddress = list.compactMap { strippedRuleSetList($0, deletedName: deletedName) } }
            sub.sniffer = sniffer
        }
    }

    /// The scoped DNS / sniffer `rule-set:` references naming
    /// one rule provider (v0.2.157), as confirm labels: the
    /// delete confirms list them alongside the RULE-SET rules,
    /// so "这些引用会一并移除" stays honest now that the delete
    /// path strips them too. Reuses the strip predicate — an
    /// entry lists when the strip would change or remove it.
    static func ruleSetPolicyReferenceLabels(in sub: CustomSubscription, name: String) -> [String] {
        var labels: [String] = []
        if let dns = sub.dns {
            for key in (dns.nameserverPolicy ?? [:]).keys where strippedRuleSetList(key, deletedName: name) != key {
                labels.append("DNS 名称服务器策略「\(key)」")
            }
            for key in (dns.proxyServerNameserverPolicy ?? [:]).keys where strippedRuleSetList(key, deletedName: name) != key {
                labels.append("DNS 代理服务器名称服务器策略「\(key)」")
            }
            for entry in dns.fakeIpFilter ?? [] {
                if strippedRuleSetList(entry, deletedName: name) != entry || isRuleSetRuleText(entry, name: name) {
                    labels.append("DNS 假 IP 过滤「\(entry)」")
                }
            }
        }
        if let sniffer = sub.sniffer {
            for (field, list) in [
                ("嗅探强制域名", sniffer.forceDomain),
                ("嗅探跳过域名", sniffer.skipDomain),
                ("嗅探跳过源地址", sniffer.skipSrcAddress),
                ("嗅探跳过目标地址", sniffer.skipDstAddress),
            ] {
                for entry in list ?? [] where strippedRuleSetList(entry, deletedName: name) != entry {
                    labels.append("\(field)「\(entry)」")
                }
            }
        }
        return labels
    }

    private static func renameRuleSetPolicyReferences(in sub: inout CustomSubscription, oldName: String, newName: String) {
        /// Leading `RULE-SET, NAME` or nested `(RULE-SET, NAME)`
        /// inside rule text (upstream `_renamedRuleText`).
        func renamedRuleText(_ text: String) -> String {
            var result = text
            // Leading RULE-SET,NAME (case-insensitive keyword).
            // `after` MUST stay a Substring: it shares `result`'s
            // indices, so the name span is valid in the
            // replaceSubrange below. Wrapping it in String(...)
            // would rebase the indices and corrupt (or trap on)
            // the replacement (compile-audit B1). Only the name
            // itself is replaced, so surrounding whitespace is
            // preserved (behaviour-audit N3).
            if let range = result.range(of: #"^\s*RULE-SET\s*,\s*"#, options: [.regularExpression, .caseInsensitive]) {
                let after = result[range.upperBound...]
                var nameEnd = after.firstIndex(where: { $0 == "," || $0 == ")" }) ?? after.endIndex
                let nameStart = after.firstIndex(where: { !$0.isWhitespace }) ?? after.endIndex
                while nameEnd > nameStart && after[after.index(before: nameEnd)].isWhitespace {
                    nameEnd = after.index(before: nameEnd)
                }
                let name = String(after[nameStart..<nameEnd])
                if name == oldName {
                    result.replaceSubrange(nameStart..<nameEnd, with: newName)
                }
            }
            // Nested (RULE-SET, NAME) occurrences.
            let pattern = #"\(\s*RULE-SET\s*,\s*([^,()]+?)\s*[,)]"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return result }
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            // Replace back-to-front so earlier ranges stay valid.
            for match in matches.reversed() where match.numberOfRanges > 1 {
                let nameRange = match.range(at: 1)
                let name = ns.substring(with: nameRange).trimmingCharacters(in: .whitespaces)
                guard name == oldName else { continue }
                let mutable = NSMutableString(string: result)
                mutable.replaceCharacters(in: nameRange, with: newName)
                result = mutable as String
            }
            return result
        }
        if var dns = sub.dns {
            if var policy = dns.nameserverPolicy {
                // Snapshot the keys first: renaming a key mutates
                // the dictionary being iterated (compile-audit N1).
                // Never silently drop a value: if the target key
                // already exists (a stale key — the delete path
                // never strips policy refs), keep the existing
                // value and leave the old key dangling rather
                // than destroying data (logic-audit B2; the
                // validator blocks this at the UI).
                for key in Array(policy.keys) {
                    let renamed = renamedRuleSetList(key, oldName: oldName, newName: newName)
                    guard renamed != key, policy[renamed] == nil else { continue }
                    policy[renamed] = policy.removeValue(forKey: key)
                }
                dns.nameserverPolicy = policy
            }
            if var policy = dns.proxyServerNameserverPolicy {
                // Never silently drop a value: if the target key
                // already exists (a stale key — the delete path
                // never strips policy refs), keep the existing
                // value and leave the old key dangling rather
                // than destroying data (logic-audit B2; the
                // validator blocks this at the UI).
                for key in Array(policy.keys) {
                    let renamed = renamedRuleSetList(key, oldName: oldName, newName: newName)
                    guard renamed != key, policy[renamed] == nil else { continue }
                    policy[renamed] = policy.removeValue(forKey: key)
                }
                dns.proxyServerNameserverPolicy = policy
            }
            if let filter = dns.fakeIpFilter {
                // Upstream applies BOTH transforms to fake-ip-filter
                // entries: a `rule-set:a,b` entry by the list pass,
                // a `RULE-SET,...` rule text by the text pass
                // (behaviour-audit B2).
                dns.fakeIpFilter = filter.map { renamedRuleText(renamedRuleSetList($0, oldName: oldName, newName: newName)) }
            }
            sub.dns = dns
        }
        if var sniffer = sub.sniffer {
            if let list = sniffer.forceDomain { sniffer.forceDomain = list.map { renamedRuleSetList($0, oldName: oldName, newName: newName) } }
            if let list = sniffer.skipDomain { sniffer.skipDomain = list.map { renamedRuleSetList($0, oldName: oldName, newName: newName) } }
            if let list = sniffer.skipSrcAddress { sniffer.skipSrcAddress = list.map { renamedRuleSetList($0, oldName: oldName, newName: newName) } }
            if let list = sniffer.skipDstAddress { sniffer.skipDstAddress = list.map { renamedRuleSetList($0, oldName: oldName, newName: newName) } }
            sub.sniffer = sniffer
        }
    }

    /// Why a ClashProvider record rename to `newLabel` cannot
    /// run (v0.2.156). Nil = the rename is safe. Checks, in
    /// order: empty; duplicate label across ALL ClashProvider
    /// records (upstream `_reservedLabels`, exact match — the
    /// core's YAML keys are case-sensitive, so a case-only
    /// difference is a different provider); the new label
    /// collides with a rule-provider name in an affected
    /// subscription (other than the renamed one(s) — baking two
    /// providers under one YAML key would drop one); one
    /// affected subscription maps the record under TWO different
    /// local names (both would have to become the same label).
    static func renameClashProviderIssue(recordId: UUID, newLabel: String) -> String? {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请填写提供方名称" }
        let clashStore = ClashProviderStore()
        guard let record = clashStore.provider(id: recordId) else { return "找不到该提供方记录" }
        guard trimmed != record.label else { return nil }
        if clashStore.providers.contains(where: { $0.id != recordId && $0.label == trimmed }) {
            return "已有同名提供方「\(trimmed)」"
        }
        let store = CustomSubscriptionStore()
        for sub in store.subscriptions {
            let localNames = sub.ruleProviderMap
                .filter { $0.value.clashProviderId == recordId }
                .map { $0.key }
            guard !localNames.isEmpty else { continue }
            if localNames.count > 1 {
                return "订阅「\(sub.name)」里该提供方有两个不同的本地名称（\(localNames.joined(separator: "、"))），请先在订阅内统一名称再重命名"
            }
            let localName = localNames[0]
            if sub.ruleProviders.contains(where: { $0.name == trimmed && $0.name != localName }) {
                return "订阅「\(sub.name)」里已有规则提供方「\(trimmed)」"
            }
            // Logic-audit B2: a policy-key rename must not
            // silently overwrite an existing key. Check both the
            // local-name rewrite and the old-label heal (same
            // condition as the heal in renameClashProviderRecord:
            // only when no provider still owns the old label).
            let healsOldLabel = record.label != localName
                && !sub.ruleProviders.contains(where: { $0.name == record.label })
            let oldNames = healsOldLabel ? [localName, record.label] : [localName]
            for policy in [sub.dns?.nameserverPolicy, sub.dns?.proxyServerNameserverPolicy].compactMap({ $0 }) {
                for key in policy.keys {
                    for old in oldNames {
                        let renamed = Self.renamedRuleSetList(key, oldName: old, newName: trimmed)
                        if renamed != key, policy[renamed] != nil {
                            return "订阅「\(sub.name)」的 DNS 策略里已有「\(renamed)」"
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Renames a ClashProvider record's label and rewrites every
    /// custom subscription that maps the record (v0.2.156;
    /// upstream `ClashProviders.put` → `rulesDao.
    /// renameRuleProvider`). Matching is by `clashProviderId`,
    /// NOT by name — a 155 local rename may have diverged the
    /// sub-local provider name from the record label, and the
    /// record is still found. Per affected subscription: the
    /// definition(s) named by the map key are renamed, RULE-SET
    /// rules are rewritten, the map key moves (value kept — the
    /// confined file is fileToken-named, no file moves), and the
    /// scoped DNS / sniffer `rule-set:` policy references are
    /// rewritten (upstream `renamedRuleSets`). The map-key move
    /// has NO 155-N6 guard here: the entry is known to belong to
    /// this record by id. Callers validate with
    /// renameClashProviderIssue first; this returns [] when the
    /// label is unchanged or the record is gone. Returns the ids
    /// of the subscriptions that changed, so the caller can
    /// re-apply the active profile when it bakes one of them —
    /// the running engine drops the old name at the next
    /// config.apply, exactly like a delete / 155 rename.
    @discardableResult
    static func renameClashProviderRecord(id: UUID, newLabel: String) -> [UUID] {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        // Logic-audit N5: validate first so a blocked rename is
        // atomic — the label must not move while a sub is skipped
        // by a defensive guard below.
        guard renameClashProviderIssue(recordId: id, newLabel: trimmed) == nil else { return [] }
        let clashStore = ClashProviderStore()
        guard var record = clashStore.provider(id: id),
              !trimmed.isEmpty, trimmed != record.label else { return [] }
        // Capture the old label BEFORE the update (behaviour-audit
        // B1): after a 155 sub-local rename, DNS/sniffer policy
        // refs still carry the old record label while the local
        // name diverged — the policy rewrite below must heal
        // those refs too, not just the local-name ones.
        let oldLabel = record.label
        record.label = trimmed
        clashStore.update(record)
        let store = CustomSubscriptionStore()
        var affected: [UUID] = []
        for var sub in store.subscriptions {
            let localNames = sub.ruleProviderMap
                .filter { $0.value.clashProviderId == id }
                .map { $0.key }
            // Defensive: the validator blocks a sub mapping the
            // record under two local names (both would have to
            // become the same label) — if this ever runs
            // unvalidated, skip the sub rather than half-renaming
            // it.
            guard localNames.count <= 1, let localName = localNames.first else { continue }
            // Definitions named by the map key take the new label.
            for index in sub.ruleProviders.indices where sub.ruleProviders[index].name == localName {
                sub.ruleProviders[index].name = trimmed
            }
            for index in sub.rules.indices where sub.rules[index].type == "RULE-SET" && ruleSetNameMatches(sub.rules[index].content, localName) {
                sub.rules[index].content = trimmed
            }
            if let ref = sub.ruleProviderMap.removeValue(forKey: localName) {
                sub.ruleProviderMap[trimmed] = ref
            }
            renameRuleSetPolicyReferences(in: &sub, oldName: localName, newName: trimmed)
            // Behaviour-audit B1 (refined): references still
            // carrying the OLD record label — left dangling by a
            // 155 sub-local rename, which never touched DNS /
            // sniffer — are healed too, but ONLY when no rule
            // provider in this sub is still named the old label.
            // A surviving provider of that name (pre-existing
            // duplicate) owns those references; rewriting them
            // would break it, so they stay as they are — no worse
            // than before this rename. Definitions are never
            // renamed by the old label (that would duplicate a
            // YAML key at bake).
            if oldLabel != localName,
               !sub.ruleProviders.contains(where: { $0.name == oldLabel }) {
                for index in sub.rules.indices where sub.rules[index].type == "RULE-SET" && ruleSetNameMatches(sub.rules[index].content, oldLabel) {
                    sub.rules[index].content = trimmed
                }
                renameRuleSetPolicyReferences(in: &sub, oldName: oldLabel, newName: trimmed)
            }
            store.update(sub)
            affected.append(sub.id)
        }
        return affected
    }

    /// Why a URL Profile rename from `oldName` to `newName`
    /// cannot run (v0.2.156). Nil = the rename is safe. Checks:
    /// empty; the new name collides with another Profile's name
    /// (exact match — upstream auto-dedups labels with
    /// optimizeLabel, the app blocks instead, the 155 pattern);
    /// the new name collides with a proxy-provider name in an
    /// affected subscription (other than the renamed one(s)).
    /// The caller supplies the profile names; the store cannot
    /// see ProfileStore from here without a new dependency.
    static func renameProviderProfileIssue(profileId: UUID, oldName: String, newName: String, otherProfileNames: [String]) -> String? {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请填写名称" }
        guard trimmed != oldName else { return nil }
        if otherProfileNames.contains(trimmed) {
            return "已有同名配置「\(trimmed)」"
        }
        let store = CustomSubscriptionStore()
        for sub in store.subscriptions {
            let mappedNames = sub.providerProfileMap
                .filter { $0.value.profileId == profileId }
                .map { $0.key }
            guard mappedNames.contains(oldName) else { continue }
            // Logic-audit B1: two definitions sharing oldName
            // would leave the map-key move skipped (155-N6) while
            // the definitions are renamed by name — an orphaned
            // map entry. Block it; the user renames one twin
            // first.
            if sub.proxyProviders.filter({ $0.name == oldName }).count > 1 {
                return "订阅「\(sub.name)」里代理提供方「\(oldName)」重名，请先在订阅内重命名其中一个再改名"
            }
            if sub.proxyProviders.contains(where: { $0.name == trimmed && $0.name != oldName }) {
                return "订阅「\(sub.name)」里已有代理提供方「\(trimmed)」"
            }
        }
        return nil
    }

    /// Rewrites proxy-provider references after a URL Profile is
    /// renamed (v0.2.156; upstream `Profiles.put` → `renameUse`
    /// + `renamedProxyProviders`). Only subscriptions whose
    /// providerProfileMap contains the profile are touched
    /// (matched by `profileId`, NOT by name — the provider may
    /// have been locally renamed in 155 and diverged from the
    /// profile label). For each mapped provider whose name still
    /// equals the old profile label, the provider is renamed to
    /// the new label via the 155 proxy path (definition +
    /// groups' `use:`/members + dialers + map-key move with the
    /// 155-N6 guard). A mapped provider whose name already
    /// diverged keeps its name — upstream has no key/use left to
    /// rewrite for it either (`renameUse` is name-based).
    /// Subscriptions NOT mapping the profile are untouched: a
    /// deliberate, documented divergence from upstream's global
    /// name-based `renameUse` — upstream cannot distinguish a
    /// `use:` entry naming an unrelated same-named provider, but
    /// the id-based map can, and rewriting it would break that
    /// subscription's own provider. Returns the ids of the
    /// subscriptions that changed, so the caller can re-apply
    /// the active profile when it bakes one of them.
    @discardableResult
    static func renameProviderProfileReferences(profileId: UUID, oldName: String, newName: String) -> [UUID] {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return [] }
        let store = CustomSubscriptionStore()
        var affected: [UUID] = []
        for var sub in store.subscriptions {
            let mappedNames = sub.providerProfileMap
                .filter { $0.value.profileId == profileId }
                .map { $0.key }
            guard mappedNames.contains(oldName) else { continue }
            // Defensive (logic-audit B1): the UI validator blocks
            // duplicate oldName definitions and newName collisions;
            // if this ever runs unvalidated, skip the sub rather
            // than orphaning the map entry (N6-skipped move +
            // by-name definition rename would disagree) or
            // overwriting an unrelated map entry.
            guard sub.proxyProviders.filter({ $0.name == oldName }).count <= 1,
                  !sub.proxyProviders.contains(where: { $0.name == trimmed }) else { continue }
            renameProviderReferences(in: &sub, kind: "proxy", oldName: oldName, newName: trimmed)
            // The definition itself: renameProviderReferences
            // rewrites references + moves the map key; the sheet
            // closure replaces the definition in the editor flow,
            // but here there is no sheet — rename it directly.
            for index in sub.proxyProviders.indices where sub.proxyProviders[index].name == oldName {
                sub.proxyProviders[index].name = trimmed
            }
            store.update(sub)
            affected.append(sub.id)
        }
        return affected
    }

    private static func providerYAML(_ provider: CustomProvider, in sub: CustomSubscription, isRuleProvider: Bool) -> [String] {
        var lines = ["  \(CustomProxy.quote(provider.name)):"]
        if isRuleProvider {
            // Inline payload providers bake verbatim (core
            // RuleSource::Inline): type + behavior + payload.
            if provider.kind == "inline" {
                lines.append("    type: inline")
                lines.append("    behavior: \(provider.behavior ?? "classical")")
                if let format = provider.format, !format.isEmpty { lines.append("    format: \(format)") }
                if !provider.payload.isEmpty {
                    lines.append("    payload:")
                    lines.append(contentsOf: provider.payload.map { "      - \(CustomProxy.quote($0))" })
                }
                // Fall through to the shared tail below: the core
                // reads `interval` before the source match
                // (provider.rs parse_rule_provider), so an inline
                // provider with interval > 0 needs the line too.
                // (health-check / override / filter are
                // ignored by the core's rule parse — finish()
                // only errors on missing fields — so emitting
                // them here is harmless and matches the old bake.)
            } else {
                // v0.2.212: an http provider bakes as http (its
                // live URL) FIRST; the confined file is only a
                // fallback when there is no URL. The file path
                // depends on the download cache + a copy step +
                // the core resolving a relative path, and when
                // any of those breaks the core reports the rule
                // set as not found and rejects the whole config
                // (the YouTube case: the custom sub's YouTube
                // baked as type: file, the core could not resolve
                // it, rules[0] failed and no proxies loaded).
                // The core fetches an http provider natively
                // (standard Clash behaviour, same as upstream
                // FlClash) and a failed fetch only leaves the
                // provider empty — it never rejects the config.
                if provider.kind == "http", !provider.url.isEmpty {
                    lines.append("    type: http")
                    lines.append("    url: \(CustomProxy.quote(provider.url))")
                    // Fetch proxy (v0.2.188, G4): the core's
                    // HttpSource.proxy — the upstream proxy the
                    // provider file is fetched through.
                    if !provider.proxy.isEmpty { lines.append("    proxy: \(CustomProxy.quote(provider.proxy))") }
                } else if let ref = sub.ruleProviderMap[provider.name],
                          let confined = confinedRuleProviderFile(ref: ref, subID: sub.id) {
                    lines.append("    type: file")
                    lines.append("    path: \(CustomProxy.quote(confined))")
                } else if provider.kind == "file", !provider.path.isEmpty {
                    lines.append("    type: file")
                    lines.append("    path: \(CustomProxy.quote(provider.path))")
                } else {
                    // No usable source (the importer requires url
                    // for http and path for file) — bake the kind
                    // line alone rather than dropping the provider
                    // silently; the core reports it.
                    lines.append("    type: \(provider.kind)")
                }
                // behavior is REQUIRED by the core
                // (parse_rule_provider requires type+behavior and
                // finish() errors on missing keys): classical is
                // the default. Before v0.2.148 bake emitted no
                // behavior line at all, so every
                // custom-subscription rule provider produced a
                // config the core rejected.
                lines.append("    behavior: \(provider.behavior ?? "classical")")
                if let format = provider.format, !format.isEmpty { lines.append("    format: \(format)") }
            }
        } else if let ref = sub.providerProfileMap[provider.name],
                  let confined = confinedProxyProviderFile(ref: ref, subID: sub.id) {
            lines.append("    type: file")
            lines.append("    path: \(CustomProxy.quote(confined))")
        } else if provider.kind == "http", !provider.url.isEmpty {
            lines.append("    type: http")
            lines.append("    url: \(CustomProxy.quote(provider.url))")
            // Fetch proxy (v0.2.188, G4) — see the rule-provider
            // branch above.
            if !provider.proxy.isEmpty { lines.append("    proxy: \(CustomProxy.quote(provider.proxy))") }
            // v0.2.157 (VPN-on age decrypt): when the mapped
            // profile's stored file is age-encrypted, confine
            // refuses it and this http fallback downloads the
            // ciphertext — without a key the engine calls
            // parse_provider_content(bytes, key: None) and the
            // provider comes out empty (stale). The stored
            // ciphertext arises when the profile was added while
            // the VPN was off: config.decrypt runs in the
            // extension core, so decryptAgeDataIfNeeded fails and
            // addFromURL saves the ciphertext WITH the key for a
            // later update to decrypt. Baking the stored key lets
            // the core decrypt the download itself — pure in-core
            // crypto, no tunnel needed, so the provider works with
            // the VPN on or off. Decrypting at bake time instead
            // was rejected: bake is synchronous, decrypt is async
            // AND needs the live tunnel, and the core already
            // supports the key natively (decrypt_config passes
            // plaintext through unchanged, so the key is harmless
            // when the file was already decrypted).
            // The key is emitted ONLY when it passes
            // isValidAgeSecretKey (behaviour-audit B3): the core
            // rejects the WHOLE config on a malformed
            // `age-secret-key:` (provider.rs:247-249), so a
            // typo'd stored key would break the VPN entirely,
            // not just this provider. A malformed key is skipped
            // instead — the provider falls back to the pre-157
            // no-key behaviour (empty until the profile update
            // decrypts it). Input-side validation (EditProfileView
            // / addFromURL) is a follow-up, not done here.
            // Exposure note (behaviour-audit note 3, corrected):
            // baking the key DOES widen where it rests — profiles.v1
            // is per-bundle-ID UserDefaults, while the baked
            // config.yaml lives in the App Group shared container
            // the extension reads, and the key is visible in the
            // runtime-config preview (which bakes the full text).
            // Mitigations: it is baked only on this fallback
            // branch (not for confined plaintext providers), only
            // in validated form, and Profiles export exports the
            // profile file, never the baked config.
            if let ref = sub.providerProfileMap[provider.name],
               let key = Self.ageSecretKey(forProfileId: ref.profileId), !key.isEmpty,
               Self.isValidAgeSecretKey(key) {
                lines.append("    age-secret-key: \(CustomProxy.quote(key))")
            }
        } else if provider.kind == "file", !provider.path.isEmpty {
            lines.append("    type: file")
            lines.append("    path: \(CustomProxy.quote(provider.path))")
        } else {
            lines.append("    type: \(provider.kind)")
        }
        if provider.interval > 0 { lines.append("    interval: \(provider.interval)") }
        if provider.healthCheck || provider.healthCheckURL != nil || provider.healthCheckInterval != nil || provider.healthCheckTimeout != nil
            || provider.healthCheckLazy != nil || provider.expectedStatus != nil {
            var parts: [String] = []
            if provider.healthCheck { parts.append("enable: true") }
            if let url = provider.healthCheckURL, !url.isEmpty { parts.append("url: \(CustomProxy.quote(url))") }
            if let interval = provider.healthCheckInterval { parts.append("interval: \(interval)") }
            if let timeout = provider.healthCheckTimeout { parts.append("timeout: \(timeout)") }
            if let lazy = provider.healthCheckLazy { parts.append("lazy: \(lazy)") }
            if let expected = provider.expectedStatus, !expected.isEmpty { parts.append("expected-status: \(CustomProxy.quote(expected))") }
            lines.append("    health-check: {\(parts.joined(separator: ", "))}")
        }
        // Override (v0.2.188, G3/G5): the key is `override`
        // (upstream + core OverrideDef). The old bake key
        // `proxy-override` was never read by the core, so every
        // override the user set was silently ignored at apply
        // time. Fields bake in OverrideDef order; only set
        // fields are emitted.
        if provider.udp != nil || provider.skipCertVerify != nil || provider.ipVersion != nil
            || provider.additionalPrefix != nil || provider.additionalSuffix != nil
            || provider.tfo != nil || provider.mptcp != nil || provider.udpOverTcp != nil
            || provider.up != nil || provider.down != nil || provider.overrideDialerProxy != nil
            || provider.nameCertVerify != nil || provider.interfaceName != nil
            || provider.routingMark != nil || provider.overrideExpr != nil || provider.proxyName != nil {
            lines.append("    override:")
            if let tfo = provider.tfo { lines.append("      tfo: \(tfo)") }
            if let mptcp = provider.mptcp { lines.append("      mptcp: \(mptcp)") }
            if let udp = provider.udp { lines.append("      udp: \(udp)") }
            if let udpOverTcp = provider.udpOverTcp { lines.append("      udp-over-tcp: \(udpOverTcp)") }
            if let up = provider.up, !up.isEmpty { lines.append("      up: \(CustomProxy.quote(up))") }
            if let down = provider.down, !down.isEmpty { lines.append("      down: \(CustomProxy.quote(down))") }
            if let dialerProxy = provider.overrideDialerProxy, !dialerProxy.isEmpty { lines.append("      dialer-proxy: \(CustomProxy.quote(dialerProxy))") }
            if let skip = provider.skipCertVerify { lines.append("      skip-cert-verify: \(skip)") }
            if let nameCertVerify = provider.nameCertVerify, !nameCertVerify.isEmpty { lines.append("      name-cert-verify: \(CustomProxy.quote(nameCertVerify))") }
            if let interfaceName = provider.interfaceName, !interfaceName.isEmpty { lines.append("      interface-name: \(CustomProxy.quote(interfaceName))") }
            if let routingMark = provider.routingMark { lines.append("      routing-mark: \(routingMark)") }
            if let version = provider.ipVersion, !version.isEmpty { lines.append("      ip-version: \(CustomProxy.quote(version))") }
            if let prefix = provider.additionalPrefix, !prefix.isEmpty { lines.append("      additional-prefix: \(CustomProxy.quote(prefix))") }
            if let suffix = provider.additionalSuffix, !suffix.isEmpty { lines.append("      additional-suffix: \(CustomProxy.quote(suffix))") }
            // override-expr: a list of expressions. NOTE: when
            // present the core empties the provider with a
            // warning (profile.rs) — baked verbatim, never
            // silently dropped, so the user can see the effect.
            if let expr = provider.overrideExpr, !expr.isEmpty {
                lines.append("      override-expr:")
                lines.append(contentsOf: expr.map { "        - \(CustomProxy.quote($0))" })
            }
            if let proxyName = provider.proxyName, !proxyName.isEmpty {
                lines.append("      proxy-name:")
                for rewrite in proxyName {
                    lines.append("        - pattern: \(CustomProxy.quote(rewrite.pattern))")
                    lines.append("          target: \(CustomProxy.quote(rewrite.target))")
                }
            }
        }
        if !provider.filter.isEmpty { lines.append("    filter: \(CustomProxy.quote(provider.filter))") }
        if !provider.excludeFilter.isEmpty { lines.append("    exclude-filter: \(CustomProxy.quote(provider.excludeFilter))") }
        // exclude-type / dialer-proxy (v0.2.188, G4): proxy
        // providers only — the core's RuleProviderDef has no
        // such keys, so baking them for a rule provider would
        // be dead config (stored, not baked; the importer
        // notes it).
        if !isRuleProvider {
            if !provider.excludeType.isEmpty { lines.append("    exclude-type: \(CustomProxy.quote(provider.excludeType))") }
            if !provider.dialerProxy.isEmpty { lines.append("    dialer-proxy: \(CustomProxy.quote(provider.dialerProxy))") }
        }
        return lines
    }

    /// Set `dialer-proxy:` on the matching proxy entries inside
    /// the `proxies:` section (inserted after the entry's `name:`
    /// line, replacing an existing one).
    private static func bakeDialers(_ dialers: [CustomDialer], into text: String) -> String {
        guard !dialers.isEmpty else { return text }
        var lines = text.components(separatedBy: "\n")
        guard let proxiesIndex = lines.firstIndex(where: { $0 == "proxies:" || $0.hasPrefix("proxies: ") }) else {
            return text
        }
        for dialer in dialers where !dialer.proxy.isEmpty && !dialer.dialer.isEmpty {
            guard let nameIndex = lines[(proxiesIndex + 1)...].firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces).hasPrefix("- name:") &&
                Self.exactName(from: $0.trimmingCharacters(in: .whitespaces)) == dialer.proxy
            }) else { continue }
            var end = lines.count
            for i in (nameIndex + 1)..<lines.count {
                let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("- name:") || (!lines[i].hasPrefix(" ") && !trimmed.isEmpty) {
                    end = i
                    break
                }
            }
            if let dialerIndex = (nameIndex..<end).first(where: {
                lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("dialer-proxy:")
            }) {
                lines[dialerIndex] = "    dialer-proxy: \(CustomProxy.quote(dialer.dialer))"
            } else {
                lines.insert("    dialer-proxy: \(CustomProxy.quote(dialer.dialer))", at: nameIndex + 1)
            }
        }
        return lines.joined(separator: "\n")
    }
}
