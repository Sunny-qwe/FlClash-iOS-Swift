import Foundation

// MARK: - Custom profile migration (v0.2.247, Package A)
//
// One-time converter: old custom subscriptions
// (App Group `custom-subscriptions.json`, the deleted system's
// file) -> new upstream-shaped CustomProfile values, saved into
// CustomProfileStore (`custom-profiles.json`).
//
// RULES OF THIS FILE:
//   - It NEVER imports CustomSubscriptionStore or any deleted
//     type. The old JSON is decoded with LOCAL tolerant structs
//     below (decodeIfPresent everywhere, unknown keys ignored),
//     so the old store can be deleted later without breaking
//     this converter. The converter runs BEFORE that deletion.
//   - It NEVER deletes `custom-subscriptions.json` — the file
//     stays as a safety net; a later agent handles the old
//     system once migration is confirmed.
//   - It runs once: `hasRun` is persisted in UserDefaults
//     (key below). `migrateAll(force:)` re-runs when asked.
//   - Per-item results: converted cleanly / converted with
//     warnings / failed. A single bad item never blocks the
//     others (the file is decoded item-by-item, not as one
//     array — one corrupt entry must not drop the whole list).
//
// FIELD MAPPING (inventory §"Is migration feasible?", upstream
// refs in CustomProfile.swift):
//   CustomGroup      -> CustomProfileGroup: every field has an
//                       upstream counterpart. `lazy` follows the
//                       old lazyExplicit rule (a stored `false`
//                       without the marker is the pre-188 untouched
//                       default = unset). `policyPriority` /
//                       `excludeType` are preserved in the model
//                       but have NO form UI upstream (editor
//                       won't show them). memberLayout is NOT
//                       carried (editor layout; rebuilt by the
//                       editor). Unknown group type -> select +
//                       warning; unknown strategy -> nil + warning.
//   CustomRule       -> CustomProfileRule: FINAL -> MATCH
//                       (warning); URL-REGEX / USER-AGENT rules
//                       DROPPED with a warning (no upstream
//                       RuleAction); extendedMatching /
//                       requiresResolve DROPPED with a warning
//                       (no upstream Rule fields); RULE-SET
//                       content -> ruleProvider; SUB-RULE target
//                       -> subRule. SCRIPT is kept (core accepts
//                       it; see CustomProfile.swift header).
//   CustomSubRule    -> CustomProfileSubRule, rules converted
//                       with the same drop rules; the item is
//                       warned that upstream's own import reports
//                       dropped sub-rules, so the user must check
//                       them after applying.
//   CustomDialer     -> CustomProfile.dialers map, direct.
//   proxy CustomProvider -> CustomProfileProviderRef:
//                       mapped (providerProfileMap) = `type:
//                       file` via linkedProfileId (build resolves
//                       to App Group profiles/<id>.yaml —
//                       upstream's injection); unmapped http =
//                       `type: http` + url (core fetches it,
//                       warning); unmapped file = stored path
//                       (warning). Upstream's 10 provider options
//                       are kept; the Swift-only extras (TCP Fast
//                       Open, MPTCP, UDP over TCP, up/down limits,
//                       interface, routing-mark, override-expr,
//                       proxy-name rewrites, provider-level
//                       healthCheck toggle / exclude-type /
//                       dialer-proxy) are DROPPED with a warning.
//   rule CustomProvider  -> CustomProfileProviderRef:
//                       mapped (ruleProviderMap) = `type: file`
//                       via linkedClashProviderId + the content
//                       path resolved from clash-providers.json
//                       (FlClashHash.md5Hex("<id>@<url>"));
//                       unmapped http/file as above; INLINE
//                       payload lines are written to an App Group
//                       file (custom-rule-providers/<name>.txt)
//                       and referenced as `type: file` (warning);
//                       `domain-set` format -> `text` + warning
//                       (upstream RuleProviderFormat is yaml /
//                       text / mrs only).
//   CustomDnsSection -> overrides.dns + dnsKeys (keys present
//                       = override keys, all 31). Same for NTP
//                       (6 keys) and sniffer (11 keys).
//   CustomTunSection -> overrides.tun + tunKeys, WITH a warning:
//                       TUN is stored but has NO iOS surface
//                       (upstream shows it desktop-only).
//   selectedMap / scriptId / exitTargets -> direct.
//   Bake machinery (providerProfileMap fileTokens, confined
//   files, bake map) -> deleted by design, not user data.

/// One migrated subscription's outcome.
enum CustomProfileMigrationItemStatus: String, Codable {
    case clean
    case warned
    case failed
}

struct CustomProfileMigrationItemResult: Codable, Equatable {
    /// The old subscription's name (or its id when unnamed).
    var sourceName: String
    var status: CustomProfileMigrationItemStatus
    /// What was dropped / changed, one line per warning, in
    /// user-facing Chinese. Shown by the UI that runs the
    /// migration so the user can check the result.
    var warnings: [String]
    /// Set only when status == .failed.
    var error: String?
    /// The new profile's id when converted.
    var profileId: UUID?
}

struct CustomProfileMigrationReport: Codable, Equatable {
    var total: Int
    var clean: Int
    var warned: Int
    var failed: Int
    var items: [CustomProfileMigrationItemResult]
    /// True when custom-subscriptions.json did not exist at all
    /// (nothing to migrate — not an error).
    var sourceMissing: Bool
    /// True when hasRun was already set and force was false.
    var alreadyRan: Bool
    /// A top-level problem (e.g. the file is not a JSON array);
    /// per-item failures are on the items instead.
    var topLevelError: String?

    init(total: Int = 0, clean: Int = 0, warned: Int = 0, failed: Int = 0,
         items: [CustomProfileMigrationItemResult] = [], sourceMissing: Bool = false,
         alreadyRan: Bool = false, topLevelError: String? = nil) {
        self.total = total
        self.clean = clean
        self.warned = warned
        self.failed = failed
        self.items = items
        self.sourceMissing = sourceMissing
        self.alreadyRan = alreadyRan
        self.topLevelError = topLevelError
    }
}

enum CustomProfileMigration {
    static let hasRunKey = "ConcordiOS.customProfileMigration.v1"
    /// Legacy subscription ids (LegacyCustomSubscription.id) that
    /// already migrated cleanly or with warnings (S-P11 retry):
    /// a later launch retries ONLY the items not in this set, so
    /// a failed item is not lost and a successful one is never
    /// duplicated. Cleared when migrateAll(force:) runs.
    private static let migratedIDsKey = "ConcordiOS.customProfileMigration.v1.migratedIDs"

    private static func migratedIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: migratedIDsKey) ?? [])
    }

    private static func recordMigrated(_ id: UUID) {
        var ids = migratedIDs()
        ids.insert(id.uuidString)
        UserDefaults.standard.set(Array(ids), forKey: migratedIDsKey)
    }
    private static let legacyFileName = "custom-subscriptions.json"
    private static let clashProvidersFileName = "clash-providers.json"
    private static let inlineRuleProviderDirectory = "custom-rule-providers"

    static var hasRun: Bool {
        get { UserDefaults.standard.bool(forKey: hasRunKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasRunKey) }
    }

    /// Run the one-time migration. Reads the old file, converts
    /// each subscription, appends the converted profiles to
    /// `store` (names de-duplicated there), and sets `hasRun`
    /// only when nothing failed. When `hasRun` is already set and
    /// `force` is false, returns an empty report with
    /// `alreadyRan == true` and does nothing. When the old file
    /// does not exist, returns a report with `sourceMissing ==
    /// true` and does NOT set `hasRun` (a file restored later can
    /// still be migrated).
    ///
    /// S-P11 retry: a failed item does NOT set `hasRun`, and the
    /// ids of items that did migrate are recorded (migratedIDs),
    /// so the next launch retries only the failures instead of
    /// duplicating the successes or losing the failures. A file
    /// that is not a JSON array likewise leaves `hasRun` unset
    /// and is retried on the next launch.
    @discardableResult
    static func migrateAll(into store: CustomProfileStore = .shared, force: Bool = false) -> CustomProfileMigrationReport {
        if hasRun && !force {
            return CustomProfileMigrationReport(alreadyRan: true)
        }
        if force {
            UserDefaults.standard.removeObject(forKey: migratedIDsKey)
        }
        guard let url = ConfigStore.sharedFileURL(name: legacyFileName) else {
            return CustomProfileMigrationReport(sourceMissing: true,
                                                topLevelError: "App Group 容器不可用，无法读取旧的自定义订阅文件")
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return CustomProfileMigrationReport(sourceMissing: true)
        }
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return CustomProfileMigrationReport(topLevelError: "旧的自定义订阅文件不是 JSON 数组，无法迁移（文件已保留，请手动导出）")
        }
        let clashProviders = loadClashProviderPaths()
        let done = migratedIDs()
        var report = CustomProfileMigrationReport(total: raw.count)
        var attempted = 0
        for (index, element) in raw.enumerated() {
            guard let itemData = try? JSONSerialization.data(withJSONObject: element),
                  let legacy = try? JSONDecoder().decode(LegacyCustomSubscription.self, from: itemData) else {
                attempted += 1
                report.failed += 1
                report.items.append(CustomProfileMigrationItemResult(
                    sourceName: "第 \(index + 1) 项",
                    status: .failed,
                    warnings: [],
                    error: "该订阅无法解析（字段损坏），已跳过；原文件已保留"))
                continue
            }
            // Already migrated on an earlier launch (S-P11):
            // skip it — re-appending would duplicate the profile.
            guard !done.contains(legacy.id.uuidString) else { continue }
            attempted += 1
            var warnings: [String] = []
            let converted = convert(legacy, clashProviders: clashProviders, warnings: &warnings)
            let saved = store.appendProfile(converted)
            recordMigrated(legacy.id)
            if warnings.isEmpty {
                report.clean += 1
                report.items.append(CustomProfileMigrationItemResult(
                    sourceName: legacy.name.isEmpty ? "未命名订阅" : legacy.name,
                    status: .clean, warnings: [], profileId: saved.id))
            } else {
                report.warned += 1
                report.items.append(CustomProfileMigrationItemResult(
                    sourceName: legacy.name.isEmpty ? "未命名订阅" : legacy.name,
                    status: .warned, warnings: warnings, profileId: saved.id))
            }
        }
        // total = what this run actually attempted (already-
        // migrated items are not re-counted); the heartbeat log
        // and the report sheet both read total == clean + warned
        // + failed.
        report.total = attempted
        // Only mark done when nothing failed: failures stay
        // retryable on the next launch (their ids are not in
        // migratedIDs, and unparseable items have no id at all).
        if report.failed == 0 {
            hasRun = true
        }
        return report
    }

    /// True when the old file exists on disk (used by the UI to
    /// decide whether to offer migration at all).
    static func legacyFileExists() -> Bool {
        guard let url = ConfigStore.sharedFileURL(name: legacyFileName) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: - ClashProvider content paths (local decode)

    /// clashProviderId -> absolute content path, from
    /// `clash-providers.json` + FlClashHash.md5Hex("<id>@<url>")
    /// (ClashProvider.fileName). Only entries whose content file
    /// actually exists on disk are returned.
    private static func loadClashProviderPaths() -> [UUID: String] {
        guard let url = ConfigStore.sharedFileURL(name: clashProvidersFileName),
              let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([LegacyClashProvider].self, from: data) else {
            return [:]
        }
        var out: [UUID: String] = [:]
        for record in records {
            let fileName = FlClashHash.md5Hex("\(record.id.uuidString)@\(record.url)")
            guard let fileURL = ConfigStore.sharedFileURL(name: "clash-providers/\(fileName)"),
                  FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            out[record.id] = fileURL.path
        }
        return out
    }

    // MARK: - Conversion

    private static func convert(_ legacy: LegacyCustomSubscription,
                                clashProviders: [UUID: String],
                                warnings: inout [String]) -> CustomProfile {
        var profile = CustomProfile(name: legacy.name)

        for legacyGroup in legacy.groups {
            profile.groups.append(convertGroup(legacyGroup, warnings: &warnings))
        }
        for legacyRule in legacy.rules {
            if let rule = convertRule(legacyRule, warnings: &warnings) {
                profile.rules.append(rule)
            }
        }
        if !legacy.subRules.isEmpty {
            warnings.append("子规则已转为新版的子规则列表；上游导入本身也会报告丢弃子规则，应用后请检查子规则是否生效")
            for legacySub in legacy.subRules {
                var sub = CustomProfileSubRule(name: legacySub.name)
                for legacyRule in legacySub.rules {
                    if let rule = convertRule(legacyRule, warnings: &warnings) {
                        sub.rules.append(rule)
                    }
                }
                profile.subRules.append(sub)
            }
        }
        for dialer in legacy.dialers where !dialer.proxy.isEmpty {
            profile.dialers[dialer.proxy] = dialer.dialer
        }
        for provider in legacy.proxyProviders {
            profile.proxyProviders.append(convertProxyProvider(
                provider, legacy: legacy, warnings: &warnings))
        }
        for provider in legacy.ruleProviders {
            if let ref = convertRuleProvider(
                provider, legacy: legacy, clashProviders: clashProviders, warnings: &warnings) {
                profile.ruleProviders.append(ref)
            }
        }

        // Overrides: keys present = override keys.
        if let dns = legacy.dns {
            profile.overrides.dns = convertDns(dns)
            profile.overrides.dnsKeys = profile.overrides.dns.setKeys
        }
        if let ntp = legacy.ntp {
            profile.overrides.ntp = CustomProfileNtp(
                enable: ntp.enable, server: ntp.server, port: ntp.port,
                interval: ntp.interval, dialerProxy: ntp.dialerProxy,
                writeToSystem: ntp.writeToSystem)
            profile.overrides.ntpKeys = profile.overrides.ntp.setKeys
        }
        if let sniffer = legacy.sniffer {
            profile.overrides.sniffer = CustomProfileSniffer(
                enable: sniffer.enable, overrideDestination: sniffer.overrideDestination,
                forceDnsMapping: sniffer.forceDnsMapping, parsePureIp: sniffer.parsePureIp,
                forceDomain: sniffer.forceDomain, skipDomain: sniffer.skipDomain,
                skipSrcAddress: sniffer.skipSrcAddress, skipDstAddress: sniffer.skipDstAddress,
                sniffHttp: CustomProfileSniffProtocol(ports: sniffer.sniffHttp.ports, overrideDestination: sniffer.sniffHttp.overrideDest),
                sniffTls: CustomProfileSniffProtocol(ports: sniffer.sniffTls.ports, overrideDestination: sniffer.sniffTls.overrideDest),
                sniffQuic: CustomProfileSniffProtocol(ports: sniffer.sniffQuic.ports, overrideDestination: sniffer.sniffQuic.overrideDest))
            profile.overrides.snifferKeys = profile.overrides.sniffer.setKeys
        }
        if let tun = legacy.tun {
            profile.overrides.tun = CustomProfileTun(
                enable: tun.enable, stack: tun.stack, mtu: tun.mtu,
                congestionController: tun.congestionController, strictRoute: tun.strictRoute,
                routeAddress: tun.routeAddress, routeExcludeAddress: tun.routeExcludeAddress,
                dnsHijack: tun.dnsHijack, udpTimeout: tun.udpTimeout,
                disableIcmpForwarding: tun.disableIcmpForwarding,
                includeInterface: tun.includeInterface, excludeInterface: tun.excludeInterface,
                includeUid: tun.includeUid, excludeUid: tun.excludeUid,
                excludeSrcPort: tun.excludeSrcPort, excludeDstPort: tun.excludeDstPort)
            profile.overrides.tunKeys = profile.overrides.tun.setKeys
            warnings.append("TUN 设置已保存，但 iOS 上游界面不显示 TUN（仅桌面端有），迁移后无法在界面上查看或修改")
        }

        profile.selectedMap = legacy.selectedMap
        profile.scriptId = legacy.scriptId
        profile.exitTargets = legacy.exitTargets
        // S-N8: exitTargets are carried over AND take effect now
        // — custom-exit rules resolve against them in
        // buildConfigYAML, and the map is editable in the
        // custom profile's 更多 → 出口 (plus 附加规则 → 出口
        // for the active profile). The MITM module-policy half
        // still rides the extension's overlay build (see
        // ProfileStore.refreshExitTargetsFile): until that
        // follow-up lands, a module policy's mapping is stored
        // but the module's own rules keep their raw policy name.
        if !legacy.exitTargets.isEmpty {
            warnings.append("出口目标（\(legacy.exitTargets.count) 个）已保存，可在「更多 → 出口」里查看和修改；自定义规则的出口目标在激活时按此分流")
        }
        return profile
    }

    private static func convertGroup(_ legacy: LegacyCustomGroup, warnings: inout [String]) -> CustomProfileGroup {
        let type: CustomProfileGroupType
        if let parsed = CustomProfileGroupType(rawValue: legacy.type) {
            type = parsed
        } else {
            type = .select
            warnings.append("策略组「\(legacy.name)」的类型「\(legacy.type)」无法识别，已转为 select")
        }
        var strategy: CustomProfileLoadBalanceStrategy?
        if !legacy.strategy.isEmpty {
            if let parsed = CustomProfileLoadBalanceStrategy(rawValue: legacy.strategy) {
                strategy = parsed
            } else {
                warnings.append("策略组「\(legacy.name)」的负载均衡策略「\(legacy.strategy)」无法识别，已忽略")
            }
        }
        // Old lazy rule (CustomSubscriptionStore, v0.2.188): a
        // stored `false` without the lazyExplicit marker is the
        // pre-188 untouched default = unset, not "test now".
        let lazy: Bool?
        if legacy.lazyExplicit {
            lazy = legacy.lazy
        } else {
            lazy = legacy.lazy == true ? true : nil
        }
        return CustomProfileGroup(
            id: legacy.id, name: legacy.name, type: type,
            members: legacy.members, useProviders: legacy.useProviders,
            usePosition: legacy.usePosition,
            url: legacy.url, interval: legacy.interval, timeout: legacy.timeout,
            tolerance: legacy.tolerance, lazy: lazy,
            hidden: legacy.hidden, disableUDP: legacy.disableUDP,
            filter: legacy.filter, excludeFilter: legacy.excludeFilter,
            excludeType: legacy.excludeType,
            includeAllProxies: legacy.includeAllProxies,
            includeAllProviders: legacy.includeAllProviders,
            strategy: strategy, icon: legacy.icon,
            maxFailedTimes: legacy.maxFailedTimes, expectedStatus: legacy.expectedStatus,
            emptyFallback: legacy.emptyFallback, defaultSelected: legacy.defaultSelected,
            hashKey: legacy.hashKey, policyPriority: legacy.policyPriority)
    }

    /// Convert one old rule. Returns nil when the rule must be
    /// dropped (no upstream counterpart); the drop is always
    /// recorded in `warnings`.
    private static func convertRule(_ legacy: LegacyCustomRule, warnings: inout [String]) -> CustomProfileRule? {
        switch legacy.type {
        case "URL-REGEX", "USER-AGENT":
            warnings.append("规则「\(legacy.type),\(legacy.content)」已丢弃：上游没有对应的规则类型")
            return nil
        case "FINAL":
            warnings.append("规则 FINAL 已转为 MATCH（两者含义相同：最后一条兜底规则）")
            return CustomProfileRule(action: .match, target: legacy.target)
        default:
            break
        }
        if legacy.extendedMatching {
            warnings.append("规则「\(legacy.type),\(legacy.content)」的 extended-matching 已丢弃：上游规则没有该字段")
        }
        if legacy.requiresResolve {
            warnings.append("规则「\(legacy.type),\(legacy.content)」的 requires-resolve 已丢弃：上游规则没有该字段")
        }
        guard let action = CustomProfileRuleAction(rawValue: legacy.type) else {
            warnings.append("规则「\(legacy.type),\(legacy.content)」的类型无法识别，已丢弃")
            return nil
        }
        return CustomProfileRule(
            action: action, content: legacy.content, target: legacy.target,
            ruleProvider: action == .ruleSet ? legacy.content : nil,
            subRule: action == .subRule ? legacy.target : nil,
            noResolve: legacy.noResolve, src: legacy.src)
    }

    private static func convertProxyProvider(_ legacy: LegacyCustomProvider,
                                             legacy sub: LegacyCustomSubscription,
                                             warnings: inout [String]) -> CustomProfileProviderRef {
        var ref = CustomProfileProviderRef(name: legacy.name)
        ref.interval = legacy.interval == 0 ? nil : legacy.interval
        ref.options = upstreamOptions(from: legacy, warnings: &warnings, providerName: legacy.name)
        if let mapped = sub.providerProfileMap[legacy.name] {
            ref.kind = .file
            ref.linkedProfileId = mapped.profileId
            if let profileURL = ConfigStore.sharedFileURL(name: "profiles/\(mapped.profileId.uuidString).yaml"),
               !FileManager.default.fileExists(atPath: profileURL.path) {
                if !legacy.url.isEmpty {
                    ref.kind = .http
                    ref.url = legacy.url
                    ref.linkedProfileId = nil
                    warnings.append("代理提供方「\(legacy.name)」关联的订阅文件不存在，已改由核心直接拉取链接")
                } else {
                    warnings.append("代理提供方「\(legacy.name)」关联的订阅文件不存在，且没有可用的链接，应用时可能失败")
                }
            }
        } else if legacy.kind == "file" {
            ref.kind = .file
            ref.path = legacy.path.isEmpty ? nil : legacy.path
            if legacy.path.isEmpty {
                warnings.append("代理提供方「\(legacy.name)」是文件类型但没有保存文件路径，应用时可能失败")
            }
        } else {
            ref.kind = .http
            ref.url = legacy.url.isEmpty ? nil : legacy.url
            if legacy.url.isEmpty {
                warnings.append("代理提供方「\(legacy.name)」没有填写链接，应用时可能失败")
            } else {
                warnings.append("代理提供方「\(legacy.name)」未关联到已有订阅，将由核心直接拉取链接")
            }
        }
        return ref
    }

    /// Returns nil when the provider must be dropped outright
    /// (inline payload that could not be written to a file).
    private static func convertRuleProvider(_ legacy: LegacyCustomProvider,
                                            legacy sub: LegacyCustomSubscription,
                                            clashProviders: [UUID: String],
                                            warnings: inout [String]) -> CustomProfileProviderRef? {
        var ref = CustomProfileProviderRef(name: legacy.name)
        ref.interval = legacy.interval == 0 ? nil : legacy.interval
        // Inline payload: the old system stored rule lines
        // inside the provider. Upstream has no inline rule
        // provider — write the lines to a file and reference it.
        if !legacy.payload.isEmpty {
            let fileName = sanitizedFileName(legacy.name) + ".txt"
            if let dir = ConfigStore.sharedFileURL(name: inlineRuleProviderDirectory),
               let fileURL = ConfigStore.sharedFileURL(name: "\(inlineRuleProviderDirectory)/\(fileName)") {
                let text = legacy.payload.joined(separator: "\n") + "\n"
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try Data(text.utf8).write(to: fileURL, options: .atomic)
                    ref.kind = .file
                    ref.path = fileURL.path
                    warnings.append("规则提供方「\(legacy.name)」的内联规则已写入文件并转为文件提供方（\(fileName)）")
                } catch {
                    warnings.append("规则提供方「\(legacy.name)」的内联规则写入文件失败，该提供方已被丢弃")
                    return nil
                }
            } else {
                warnings.append("规则提供方「\(legacy.name)」的内联规则无法写入文件（App Group 容器不可用），该提供方已被丢弃")
                return nil
            }
            ref.behavior = legacy.behavior
            ref.format = convertedRuleFormat(legacy.format, providerName: legacy.name, warnings: &warnings)
            return ref
        }
        if let mapped = sub.ruleProviderMap[legacy.name] {
            ref.kind = .file
            ref.linkedClashProviderId = mapped.clashProviderId
            if let contentPath = clashProviders[mapped.clashProviderId] {
                ref.path = contentPath
            } else {
                warnings.append("规则提供方「\(legacy.name)」关联的规则集记录不存在或内容文件已丢失，应用时可能失败")
            }
        } else if legacy.kind == "file" {
            ref.kind = .file
            ref.path = legacy.path.isEmpty ? nil : legacy.path
        } else {
            ref.kind = .http
            ref.url = legacy.url.isEmpty ? nil : legacy.url
            if legacy.url.isEmpty {
                warnings.append("规则提供方「\(legacy.name)」没有填写链接，应用时可能失败")
            } else {
                warnings.append("规则提供方「\(legacy.name)」未关联到已有规则集记录，将由核心直接拉取链接")
            }
        }
        ref.behavior = legacy.behavior
        ref.format = convertedRuleFormat(legacy.format, providerName: legacy.name, warnings: &warnings)
        return ref
    }

    /// `domain-set` is not an upstream RuleProviderFormat
    /// (yaml / text / mrs only). A domain-set payload is a plain
    /// domain list, so `text` + behavior domain reads it the
    /// same way. Unknown formats are dropped (core auto-detects).
    private static func convertedRuleFormat(_ format: String?, providerName: String,
                                            warnings: inout [String]) -> String? {
        guard let format, !format.isEmpty else { return nil }
        switch format {
        case "yaml", "text", "mrs":
            return format
        case "domain-set":
            warnings.append("规则提供方「\(providerName)」的格式 domain-set 上游不支持，已转为 text")
            return "text"
        default:
            warnings.append("规则提供方「\(providerName)」的格式「\(format)」无法识别，已忽略（由核心自动识别）")
            return nil
        }
    }

    /// The upstream 10 provider options (health-check url /
    /// interval / timeout / lazy / expected-status, filter /
    /// exclude-filter, override additional-prefix / suffix /
    /// udp / skip-cert-verify / ip-version). Everything else the
    /// old model stored is Swift-only and is dropped, listed by
    /// name so the user can see what went away.
    private static func upstreamOptions(from legacy: LegacyCustomProvider,
                                        warnings: inout [String],
                                        providerName: String) -> CustomProfileProviderOptions? {
        var dropped: [String] = []
        if legacy.tfo == true { dropped.append("TCP Fast Open") }
        if legacy.mptcp == true { dropped.append("MPTCP") }
        if legacy.udpOverTcp == true { dropped.append("UDP over TCP") }
        if let up = legacy.up, !up.isEmpty { dropped.append("上行限速") }
        if let down = legacy.down, !down.isEmpty { dropped.append("下行限速") }
        if let value = legacy.overrideDialerProxy, !value.isEmpty { dropped.append("出站拨号代理") }
        if let value = legacy.nameCertVerify, !value.isEmpty { dropped.append("证书校验名") }
        if let value = legacy.interfaceName, !value.isEmpty { dropped.append("出站网卡") }
        if let mark = legacy.routingMark { dropped.append("路由标记 \(mark)") }
        if let expr = legacy.overrideExpr, !expr.isEmpty { dropped.append("override-expr") }
        if let rewrites = legacy.proxyName, !rewrites.isEmpty { dropped.append("名称重写（proxy-name）") }
        if legacy.healthCheck { dropped.append("health-check 开关（上游用 health-check 地址代替）") }
        if !legacy.excludeType.isEmpty { dropped.append("exclude-type") }
        if !legacy.dialerProxy.isEmpty { dropped.append("dialer-proxy") }
        if !dropped.isEmpty {
            warnings.append("提供方「\(providerName)」的以下设置上游没有，已丢弃：\(dropped.joined(separator: "、"))")
        }
        let healthCheck = CustomProfileProviderHealthCheck(
            url: legacy.healthCheckURL, interval: legacy.healthCheckInterval,
            timeout: legacy.healthCheckTimeout, lazy: legacy.healthCheckLazy,
            expectedStatus: legacy.expectedStatus)
        let proxyOverride = CustomProfileProviderOverride(
            additionalPrefix: legacy.additionalPrefix,
            additionalSuffix: legacy.additionalSuffix,
            udp: legacy.udp, skipCertVerify: legacy.skipCertVerify,
            ipVersion: legacy.ipVersion)
        let options = CustomProfileProviderOptions(
            healthCheck: healthCheck,
            filter: legacy.filter.isEmpty ? nil : legacy.filter,
            excludeFilter: legacy.excludeFilter.isEmpty ? nil : legacy.excludeFilter,
            proxyOverride: proxyOverride)
        return options.isEmpty ? nil : options
    }

    private static func convertDns(_ legacy: LegacyCustomDnsSection) -> CustomProfileDns {
        var filter: CustomProfileDnsFallbackFilter?
        if let legacyFilter = legacy.fallbackFilter {
            filter = CustomProfileDnsFallbackFilter(
                geoip: legacyFilter.geoip, geoipCode: legacyFilter.geoipCode,
                geosite: legacyFilter.geosite, ipcidr: legacyFilter.ipcidr,
                domain: legacyFilter.domain)
        }
        return CustomProfileDns(
            enable: legacy.enable, listen: legacy.listen,
            listenRoutingMark: legacy.listenRoutingMark, preferH3: legacy.preferH3,
            useHosts: legacy.useHosts, useSystemHosts: legacy.useSystemHosts,
            respectRules: legacy.respectRules, ipv6: legacy.ipv6,
            ipv6Timeout: legacy.ipv6Timeout, cacheAlgorithm: legacy.cacheAlgorithm,
            cacheMaxSize: legacy.cacheMaxSize, defaultNameserver: legacy.defaultNameserver,
            enhancedMode: legacy.enhancedMode, fakeIpRange: legacy.fakeIpRange,
            fakeIpRange6: legacy.fakeIpRange6, fakeIpFilter: legacy.fakeIpFilter,
            fakeIpFilterMode: legacy.fakeIpFilterMode, fakeIpTtl: legacy.fakeIpTtl,
            nameserverPolicy: legacy.nameserverPolicy, nameserver: legacy.nameserver,
            fallback: legacy.fallback, fallbackLazyQuery: legacy.fallbackLazyQuery,
            proxyServerNameserver: legacy.proxyServerNameserver,
            proxyServerNameserverPolicy: legacy.proxyServerNameserverPolicy,
            directNameserver: legacy.directNameserver,
            directNameserverFollowPolicy: legacy.directNameserverFollowPolicy,
            fallbackFilter: filter)
    }

    /// A file-system-safe name for a migration-written payload
    /// file (alphanumerics / - / _ kept, the rest becomes `_`,
    /// capped so the full path stays short).
    private static func sanitizedFileName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let joined = String(cleaned)
        let trimmed = joined.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let base = trimmed.isEmpty ? "rule-provider" : trimmed
        return String(base.prefix(48))
    }
}

// MARK: - Legacy structs (LOCAL tolerant decode of the old file)
//
// These mirror the stored JSON shapes of CustomSubscriptionStore
// just closely enough to convert them. They are intentionally
// separate types: when the old store is deleted, this file keeps
// working. Every field is decodeIfPresent + default; unknown keys
// are ignored.

private struct LegacyCustomGroup: Decodable {
    var id: String = UUID().uuidString
    var name: String = ""
    var type: String = "select"
    var members: [String] = []
    var useProviders: [String] = []
    var usePosition: [String: Int]?
    var url: String = ""
    var interval: Int = 0
    var timeout: Int = 0
    var tolerance: Int = 0
    var lazy: Bool?
    var lazyExplicit: Bool = false
    var hidden: Bool = false
    var disableUDP: Bool = false
    var filter: String = ""
    var excludeFilter: String = ""
    var excludeType: String = ""
    var includeAllProxies: Bool = false
    var includeAllProviders: Bool = false
    var strategy: String = ""
    var icon: String = ""
    var maxFailedTimes: Int?
    var expectedStatus: String?
    var emptyFallback: String?
    var defaultSelected: String?
    var hashKey: String?
    var policyPriority: String?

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
        lazyExplicit = try c.decodeIfPresent(Bool.self, forKey: .lazyExplicit) ?? false
        lazy = try c.decodeIfPresent(Bool.self, forKey: .lazy)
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
}

private struct LegacyCustomDialer: Decodable {
    var proxy: String = ""
    var dialer: String = ""

    enum CodingKeys: String, CodingKey { case proxy, dialer }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        proxy = try c.decodeIfPresent(String.self, forKey: .proxy) ?? ""
        dialer = try c.decodeIfPresent(String.self, forKey: .dialer) ?? ""
    }
}

private struct LegacyNameRewrite: Decodable {
    var pattern: String = ""
    var target: String = ""

    enum CodingKeys: String, CodingKey { case pattern, target }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern) ?? ""
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? ""
    }
}

private struct LegacyCustomProvider: Decodable {
    var id: String = UUID().uuidString
    var name: String = ""
    var kind: String = "http"
    var url: String = ""
    var proxy: String = ""
    var path: String = ""
    var interval: Int = 0
    var healthCheck: Bool = false
    var filter: String = ""
    var excludeFilter: String = ""
    var excludeType: String = ""
    var dialerProxy: String = ""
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
    var tfo: Bool?
    var mptcp: Bool?
    var udpOverTcp: Bool?
    var up: String?
    var down: String?
    var overrideDialerProxy: String?
    var nameCertVerify: String?
    var interfaceName: String?
    var routingMark: Int?
    var overrideExpr: [String]?
    var proxyName: [LegacyNameRewrite]?
    var behavior: String?
    var format: String?
    var payload: [String] = []

    // Manual tolerant decode (synthesized Decodable REQUIRES
    // every key — files saved before v0.2.148 have no behavior /
    // format / payload keys, so the whole item would fail).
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
        proxyName = try c.decodeIfPresent([LegacyNameRewrite].self, forKey: .proxyName)
        behavior = try c.decodeIfPresent(String.self, forKey: .behavior)
        format = try c.decodeIfPresent(String.self, forKey: .format)
        payload = try c.decodeIfPresent([String].self, forKey: .payload) ?? []
    }
}

private struct LegacyCustomRule: Decodable {
    var id: String = UUID().uuidString
    var type: String = "DOMAIN-SUFFIX"
    var content: String = ""
    var target: String = "DIRECT"
    var noResolve: Bool = false
    var src: Bool = false
    var extendedMatching: Bool = false
    var requiresResolve: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, type, content, target, noResolve, src, extendedMatching, requiresResolve
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "DOMAIN-SUFFIX"
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? "DIRECT"
        noResolve = try c.decodeIfPresent(Bool.self, forKey: .noResolve) ?? false
        src = try c.decodeIfPresent(Bool.self, forKey: .src) ?? false
        extendedMatching = try c.decodeIfPresent(Bool.self, forKey: .extendedMatching) ?? false
        requiresResolve = try c.decodeIfPresent(Bool.self, forKey: .requiresResolve) ?? false
    }
}

private struct LegacyCustomSubRule: Decodable {
    var id: String = UUID().uuidString
    var name: String = ""
    var rules: [LegacyCustomRule] = []

    enum CodingKeys: String, CodingKey { case id, name, rules }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        rules = try c.decodeIfPresent([LegacyCustomRule].self, forKey: .rules) ?? []
    }
}

private struct LegacyDnsFallbackFilter: Decodable {
    var geoip: Bool?
    var geoipCode: String?
    var geosite: [String]?
    var ipcidr: [String]?
    var domain: [String]?
}

private struct LegacyCustomDnsSection: Decodable {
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
    var fallbackFilter: LegacyDnsFallbackFilter?
}

private struct LegacyCustomNtpSection: Decodable {
    var enable: Bool?
    var server: String?
    var port: Int?
    var interval: Int?
    var dialerProxy: String?
    var writeToSystem: Bool?
}

private struct LegacySniffProtocolConfig: Decodable {
    var ports: [String] = []
    var overrideDest: Bool?

    init(ports: [String] = [], overrideDest: Bool? = nil) {
        self.ports = ports
        self.overrideDest = overrideDest
    }

    enum CodingKeys: String, CodingKey { case ports, overrideDest }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ports = try c.decodeIfPresent([String].self, forKey: .ports) ?? []
        overrideDest = try c.decodeIfPresent(Bool.self, forKey: .overrideDest)
    }
}

private struct LegacyCustomSnifferSection: Decodable {
    var enable: Bool?
    var overrideDestination: Bool?
    var forceDnsMapping: Bool?
    var parsePureIp: Bool?
    var forceDomain: [String]?
    var skipDomain: [String]?
    var skipSrcAddress: [String]?
    var skipDstAddress: [String]?
    var sniffHttp: LegacySniffProtocolConfig = LegacySniffProtocolConfig()
    var sniffTls: LegacySniffProtocolConfig = LegacySniffProtocolConfig()
    var sniffQuic: LegacySniffProtocolConfig = LegacySniffProtocolConfig()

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
        sniffHttp = try c.decodeIfPresent(LegacySniffProtocolConfig.self, forKey: .sniffHttp) ?? LegacySniffProtocolConfig()
        sniffTls = try c.decodeIfPresent(LegacySniffProtocolConfig.self, forKey: .sniffTls) ?? LegacySniffProtocolConfig()
        sniffQuic = try c.decodeIfPresent(LegacySniffProtocolConfig.self, forKey: .sniffQuic) ?? LegacySniffProtocolConfig()
    }
}

private struct LegacyCustomTunSection: Decodable {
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
    var gso: Bool?
    var includeInterface: [String]?
    var excludeInterface: [String]?
    var includeUid: [Int]?
    var excludeUid: [Int]?
    var excludeSrcPort: [Int]?
    var excludeDstPort: [Int]?
    var loopbackAddress: [String]?
}

private struct LegacyProviderProfileRef: Decodable {
    var profileId: UUID = UUID()
    var fileToken: String = ""

    enum CodingKeys: String, CodingKey { case profileId, fileToken }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileId = try c.decodeIfPresent(UUID.self, forKey: .profileId) ?? UUID()
        fileToken = try c.decodeIfPresent(String.self, forKey: .fileToken) ?? ""
    }
}

private struct LegacyRuleProviderRef: Decodable {
    var clashProviderId: UUID = UUID()
    var fileToken: String = ""

    enum CodingKeys: String, CodingKey { case clashProviderId, fileToken }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clashProviderId = try c.decodeIfPresent(UUID.self, forKey: .clashProviderId) ?? UUID()
        fileToken = try c.decodeIfPresent(String.self, forKey: .fileToken) ?? ""
    }
}

private struct LegacyCustomSubscription: Decodable {
    var id: UUID = UUID()
    var name: String = ""
    var groups: [LegacyCustomGroup] = []
    var dialers: [LegacyCustomDialer] = []
    var proxyProviders: [LegacyCustomProvider] = []
    var ruleProviders: [LegacyCustomProvider] = []
    var rules: [LegacyCustomRule] = []
    var subRules: [LegacyCustomSubRule] = []
    var dns: LegacyCustomDnsSection?
    var ntp: LegacyCustomNtpSection?
    var sniffer: LegacyCustomSnifferSection?
    var tun: LegacyCustomTunSection?
    var selectedMap: [String: String] = [:]
    var scriptId: String?
    var exitTargets: [String: String] = [:]
    var providerProfileMap: [String: LegacyProviderProfileRef] = [:]
    var ruleProviderMap: [String: LegacyRuleProviderRef] = [:]

    // Manual tolerant decode: files saved before v0.2.147 have
    // no selectedMap / scriptId / exitTargets / provider maps /
    // subRules keys — synthesized decode would throw and the
    // whole item would fail.
    enum CodingKeys: String, CodingKey {
        case id, name, groups, dialers, proxyProviders, ruleProviders,
             rules, subRules, dns, ntp, sniffer, tun, selectedMap, scriptId,
             exitTargets, providerProfileMap, ruleProviderMap
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        groups = try c.decodeIfPresent([LegacyCustomGroup].self, forKey: .groups) ?? []
        dialers = try c.decodeIfPresent([LegacyCustomDialer].self, forKey: .dialers) ?? []
        proxyProviders = try c.decodeIfPresent([LegacyCustomProvider].self, forKey: .proxyProviders) ?? []
        ruleProviders = try c.decodeIfPresent([LegacyCustomProvider].self, forKey: .ruleProviders) ?? []
        rules = try c.decodeIfPresent([LegacyCustomRule].self, forKey: .rules) ?? []
        subRules = try c.decodeIfPresent([LegacyCustomSubRule].self, forKey: .subRules) ?? []
        dns = try c.decodeIfPresent(LegacyCustomDnsSection.self, forKey: .dns)
        ntp = try c.decodeIfPresent(LegacyCustomNtpSection.self, forKey: .ntp)
        sniffer = try c.decodeIfPresent(LegacyCustomSnifferSection.self, forKey: .sniffer)
        tun = try c.decodeIfPresent(LegacyCustomTunSection.self, forKey: .tun)
        selectedMap = try c.decodeIfPresent([String: String].self, forKey: .selectedMap) ?? [:]
        scriptId = try c.decodeIfPresent(String.self, forKey: .scriptId)
        exitTargets = try c.decodeIfPresent([String: String].self, forKey: .exitTargets) ?? [:]
        providerProfileMap = try c.decodeIfPresent([String: LegacyProviderProfileRef].self, forKey: .providerProfileMap) ?? [:]
        ruleProviderMap = try c.decodeIfPresent([String: LegacyRuleProviderRef].self, forKey: .ruleProviderMap) ?? [:]
    }
}

/// One ClashProvider record, decoded only to resolve a mapped
/// rule provider's content file (id + url -> fileName).
private struct LegacyClashProvider: Decodable {
    var id: UUID = UUID()
    var url: String = ""

    enum CodingKeys: String, CodingKey { case id, url }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
    }
}
