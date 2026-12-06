# 配置内 DNS 展示漏改修复

## 范围与结果

基准是精确已交付 73df082 ZIP 的隔离本地快照（初始提交 `bcbc9fd`），不是旧的 profile-white 工作树。此次只写以下四个文件：

- `ConcordiOS/Views/CustomProfileDnsView.swift`
- `ConcordiOS/Views/DnsSettingsView.swift`
- `tools/test_dns_profile_presentation.py`（新增）
- `docs/dns-profile-repair.md`（本文，新增）

未修改 DesignSystem、Profiles、CI、pbxproj、模型/Store 或既有测试基线；共享工作树中其他代理的修改不属于本补丁。未提交、推送、编译、签名、安装或操作真实 DNS/VPN 数据。

配置 DNS 仍走 `CustomProfileView → CustomProfileDnsView(profileID:) → CustomProfileStore.setDns(..., in: profile)`。全局仍走 `Tools → AdvancedConfigView → DnsSettingsView → OverrideStore(scope: nil)`，没有把配置 UUID 映射成全局/URL scope。

## 展示与操作

- 两入口共享现有全局文件里的 internal 纯展示组件 `DnsEmptyState`、`DnsAddButton`、`DnsEmptyIllustration`。空态是页面底色上的主题强调色双服务器，不包旧 List 白卡。
- 只有配置 DNS 调用显式传 `presentation: .dns`；通用列表默认 `.standard`。不通过 `title == "DNS"` 判断。NTP/嗅探维持原 List、顶栏添加、原添加 sheet、原字段编辑器。
- 配置 DNS 去掉重复顶部 `+`，空态只留一个正文添加按钮；非空列表添加与说明行透明。顶部 YAML 编辑 `square.and.pencil` 及原快速编辑 sheet 保持可达。
- 配置文案保持原文「覆盖只对该配置生效；没有覆盖的项用全局设置。」；全局仍是「添加的项覆写 URL 和文件配置的 DNS。」。
- 新配置 DNS 添加面板显示完整 31 键原顺序，以 label/key/description 搜索，复用底部 `DockedSearchBar`，有关闭按钮与零结果态。候选来自原 profile 字段绑定，不套全局 15 键白名单。
- 只有显式点选行才写入该字段原默认值并插入 key。重复/过期/未知候选不写入；按未过滤候选总数决定是否关闭，搜索仅剩一条不会误关面板，真正最后一项才关闭。NTP/嗅探旧选择闭包未改。
- 打开、搜索、关闭添加面板均不设置 DNS、不落盘、不 apply；新增面板没有 onAppear/onChange 写入钩子。配置页面原 load/onChange → setDns、父页面原活动配置 onDisappear 应用时机，以及全局原 apply/error 链均保持。

## 稳定接口与渲染测试

```swift
struct DnsEmptyState<AddButton: View>: View {
    init(title: String, description: String,
         @ViewBuilder addButton: () -> AddButton)
}
struct DnsAddButton: View {
    let title: String
    let action: () -> Void
}
struct DnsEmptyIllustration: View { /* 无参数 */ }
```

供父线程单独 UIRepairRender 提取真实组件；本补丁不另写同名渲染测试。

- 插画：`dns.emptyIllustration`。仍保留 `accessibilityHidden(true)`，它是装饰图；此 ID 不承诺会出现在 VoiceOver/XCTest 可访问元素树，插画视觉应以截图检查。
- 共享按钮：`dns.shared.addButton`。实际页面外层分别设置 `profileDns.addSetting` / `dns.addOverride`，页面 UI 测试优先用作用域 ID。
- 空态：`profileDns.emptyState` / `dns.emptyState`。
- 配置面板：`profileDns.addSheet`、`profileDns.closeAddSheet`、`profileDns.add.<原 key>`。

## 默认值与业务原文保持证据

新测试冻结的 23 个 SHA-256 均从初始 `bcbc9fd`（原 73df082 内容）提取，不在测试时从当前 HEAD/工作树生成。除搬进 else 的原通用选择闭包只归一化行首缩进外，均按原字节保护；原 enabledFields/remainingFields 过滤及该选择闭包也单独冻结。保护原字段表/绑定、导入、类型转换、字段值编辑与 flatten、文本/选项行、旧通用 List/添加面板、全部 YAML/列表/映射/嗅探编辑器、DNS 模型及序列化、setDns/profile/updateProfile、全部原 OverrideStore specs/全局白名单、全局算法/添加面板/apply/历史键行、NTP/嗅探整文件、父配置应用时机。

关键固定摘要：

- `CustomProfileDnsFields`：`71224e9b0697b21a5146b99188ab973cde06c3be58387f043e1bfe9793fabe74`
- 原字段类型/值转换：`e04cb5c8b241687cbef8e4d50462a7e6ea7e209b23398729ee6d1534579dda02`
- 全部原 Store specs（含 31 键 kind/default/options/optionLabels/min/max）：`eabb9da09353de2b0c9738ab02111c9f848f1ccc63e8680cb546de26eb54bee2`
- DNS 键/值模型/序列化：`c0aa76b75742a92dc79a06a685aeb17f42b09cf9bf562fc918ee1b24d2079dc5`
- setDns 与查询/更新作用域：`0f2a22857a4813d551a76a2d343a173bc1108afffc03363fdad449ea137a74ff`

31 键仍取自 `OverrideStore.specs(for: .dns)`，没有新硬编码默认值。主要实际默认值逐组为：

| 键 | 原默认值（保持） |
|---|---|
| enable / ipv6 / respect-rules / prefer-h3 | false |
| listen / fake-ip-range6 / fallback-filter.geoip-code | 空字符串 |
| listen-routing-mark | 0 |
| use-hosts / use-system-hosts | true |
| ipv6-timeout | 100 |
| cache-algorithm / cache-max-size | lru / 1024 |
| enhanced-mode | redir-host（选项 normal / fake-ip / redir-host / hosts 不变） |
| fake-ip-range / fake-ip-ttl | 198.18.0.1/16 / 1 |
| fake-ip-filter | dns.msftncsi.com、www.msftncsi.com、www.msftconnecttest.com |
| fake-ip-filter-mode | blacklist（选项 blacklist / whitelist / rule 不变） |
| default-nameserver | 114.114.114.114、223.5.5.5、8.8.8.8、1.0.0.1 |
| nameserver | https://doh.pub/dns-query、tls://223.5.5.5:853 |
| nameserver-policy / proxy-server-nameserver-policy | 空映射 |
| fallback / proxy-server-nameserver / direct-nameserver | 空列表 |
| fallback-lazy-query / direct-nameserver-follow-policy | false |
| fallback-filter.geoip | true |
| fallback-filter.geosite / fallback-filter.ipcidr / fallback-filter.domain | 空列表 |

全局新增仍仅原 8/2/5 分组的 15 键。历史已启用的其余键仍归「其他」并通过全 31 specs 的原行编辑/删除，不被新增白名单过滤。

## 测试分层与本机实跑

```sh
PYTHONDONTWRITEBYTECODE=1 python3 tools/test_dns_profile_presentation.py --source-only
PYTHONDONTWRITEBYTECODE=1 python3 tools/test_dns_override_presentation.py --source-only
git diff --check
```

上述两项 source-only 检查及 diff 检查通过。另做了仅内存的负向突变：改字段默认值来源、把 setDns 保存目标换为另一 profile，均被固定业务保护拒绝；真实 Swift 提取可组装（约 65 KB），但没有编译。它们只是源码/固定字节合同，不代表 Swift 编译、运行时状态或设备视觉通过。

新测试无参数模式要求 **macOS + swiftc + SwiftUI**，没有偷偷降级为 source-only：

```sh
python3 tools/test_dns_profile_presentation.py
python3 tools/test_dns_override_presentation.py
```

新测试逐块原样提取真实生产 `CustomProfileDnsFields`、DNS 模型/转换/YAML 方法、`CustomProfileDnsPresentation` 搜索/选择、全局展示规则以及 `setDns`、`profile(id:)`、`updateProfile`、全局 state/setValue/addKey/removeKey。Swift 测试覆盖 31 个字段的 kind/default/options 对齐及实际默认写入、全局 31 metadata 保持/15 新增、稳定顺序/大小写/空白/零结果搜索、搜索一项不误关闭、最后一项关闭、重复/未知候选无写入、删除再添加默认重置、配置 A/B/全局隔离、查询零写入、历史全局键可读/可删除、YAML 嵌套与 nil/false 区别。

**运行时算法测试边界**：只把 IO/ObservableObject 宿主替换为内存计数 sink 和最小 profile 身份/section 宿主，算法本身不改写；它不测试真实 JSON 文件保存、真实 CustomProfile 全模型 Codable、VPN apply，亦不启动 SwiftUI 导航或 sheet。正常模式与设备测试由父线程 CI/验收执行，本机没有 swiftc，未编译。

## 旧 OUTSIDE 哈希冲突：仅报告，不在此改基线

本机另外执行既有 `tools/test_override_editors_chrome.py --source-only`，前面的保存/校验断言均通过，随后在第 44 行报：

```text
AssertionError: unrelated region changed: CustomProfileDnsView.swift
```

该旧测试把四个文档编辑器以外的**整个文件**锁成 `b9e7c5add10766a3cdc3485a03a886304712a405cf072f97e21f0017011eb500`，其中正包含这次获准修复的 DNS 展示。本补丁没有删断言、跳过文件，也没有把该值改为当前全文件 hash。

给父线程的精确变动区（当前行号仅辅助，应用时用唯一源码锚点）：

1. 配置入口字段参数后新增 `presentation: .dns`（43–44）；原 stringKeys/onAppear/onChange 保存块未变。
2. 新增 `CustomOverrideListPresentation`、`CustomProfileDnsPresentation`（290–322），不替换原字段表/默认值来源。
3. 通用列表新增默认 `.standard` 参数（328），body 由原 List 改成显式 Group 分派（340–349）。原 List 原样搬到 `standardList`（460–489），有固定原字节 hash 保护。
4. 原顶栏加号仅包上 `if presentation == .standard`（356–370）；YAML 按钮未改。
5. 单一添加 sheet host 中新增 DNS 面板分支（383–392），原通用选择闭包放入 else，除缩进外原样（393–403）。
6. 新增 `dnsPage` / `dnsAddButton` / `dnsList`（408–458）及上述 `standardList` 搬迁。其后的 `fieldRow`、摘要、flatten 完整原样。
7. 新增 `CustomProfileDnsAddSheet` 及两行说明（711–788）。原 CustomOverrideAddSheet 和后续快速 YAML/列表/映射/嗅探编辑器完整原样。

建议对这七处使用**固定的新旧源码片段**进行反向归一化，再验证旧 OUTSIDE 值；每一处先断言预期新片段只出现一次，额外字节修改必须失败。不能仅按类型名删除整段通用列表（会掩盖 fieldRow/flatten/default selection 的变化），不能运行时从 git HEAD 自动取「基线」，更不能直接接受当前文件的新总 hash。原四个 editor 的 save/validation 固定 hash 继续保留；新测试独立保护上列原业务片段。另一合法方案是有审计依据地把旧 OUTSIDE 收窄为这些固定业务片段加逐个展示合同，但不能整体跳过原文件。

## 尚欠运行时/设备验收

1. macOS 执行两个 DNS 测试的正常模式及父线程合法更新后的完整保护测试；生产 SwiftUI 类型检查/构建尚未执行。
2. 同一安装分别走配置编辑 → DNS 与工具 → 进阶配置 → DNS；空态均为主题色双服务器、无灰 square.stack/空态白卡，配置只有一个正文添加入口且 YAML 入口可点。
3. 两入口添加面板：底部搜索/键盘不挡结果，滚动、关闭/下滑取消、零结果、连续添加、搜索单结果、最后一项关闭、sheet 稳定；配置 31 键与全局 15 键分别验。
4. 添加→真实默认值→编辑→删除最后一项回空态；保留全局历史键显示/编辑/删除，检查配置 YAML 已知/未知/类型错误路径无展示回归（原校验函数字节未动，不宣称新修复其事务语义）。
5. 测试配置 A 不改 B/全局；只打开/搜索/取消不得新增保存/apply。分别覆盖活动/非活动配置及 VPN 开/关，确认原离开页面应用时机、错误提示、序列化与重启持久化不变。
6. NTP/嗅探原列表、添加、文本/列表/映射/协议编辑和 YAML 保存回归；浅色/深色、大字及父线程 UIRepairRender 真组件截图与 tap 验证。
