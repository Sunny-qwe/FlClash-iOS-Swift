# FlClash iOS Swift 真实功能完整性审计

## 1. 结论与审计口径

**不是只有界面的空壳，但也不能判定为“已完整复刻、所有功能可用”。** 项目确有本地持久化、真实 Concord 动态库、JSON-RPC/FFI、NetworkExtension VPN 与原生 utun 数据面。默认使用实时核心，示例数据是显式分离模式。与此同时，发现数个足以使“页面有数据、配置已保存、甚至返回应用成功”与“实际核心生效”脱节的跨层缺陷。最应优先处理的是 **provider 在配置投影中丢失、实时 overlay 写错 JSON-RPC 层级、原生 utun 热重载恢复分支失效**。

本报告只读审计，不修改生产源码、不提交、不推送、不启动或重跑远程任务。源码接线可以静态确认；签名、VPN 权限、utun 收发、协议互通、DNS/规则真实命中、MITM 解密与 iOS 后台可靠性不能凭编译或页面确认。

### 状态定义

- **接线完整但未真机**：已找到该行能力从入口到其适用后端的实现，不代表其他路径、所有协议组合及真机均已通过。
- **部分**：存在真实实现，但有明确断点、错误合同、适用范围限制或未闭合分支。
- **仅界面**：相应子能力仅有显示/预留状态，没有实际数据来源或消费者；不泛指整个页面。
- **未实现**：源码未发现该能力的实际入口/调用管线；不把未调用包装方法视为实现。
- **平台不适用**：iOS 无对应权限或桌面运行语义，不计为缺失。
- **无法判定**：静态材料不足，必须通过运行证据判断。

## 2. 固定版本、材料与可重复性

| 材料 | 实际审计版本 |
|---|---|
| 用户仓库 | `Sunny-qwe/FlClash-iOS-Swift`，远端基线 **`6d869c1190874144263c1af27f21f2a2ac7118b6`**，tree `2626b89e60bf66d120a888e8bb53892a1c8bb900` |
| 本地工作树 | `/var/minis/workspace/FlClash-iOS-Swift-rules-scripts`；本地 HEAD `5c1a04a05a6cbc3d197cc9b7577eda7cf25eeefa`，另有已远端编译的 UI/测试差异 |
| 基线核验 | 用 GitHub tree 与本地文件的 Git blob SHA-1 逐项核验，远端 tree 未截断，**0 个文件不同/缺失**；随后将 157 个文本源码/构建/测试文件冻结到审计独立目录，避免其他代理后续 UI 改动影响结论 |
| FlClash 参考 | `concord-net/FlClash` main **`deba70d80d2af509171f9c6465de9d14719f0399`**，提交时间 2026-11-26T07:55:33Z |
| 用户指定核心参考 | `concord-net/concord` main **`39f7d9d71ba7b26a62f0ae9fda3763f50ea75355`**，提交时间 2026-12-04T20:21:06Z |
| 项目实际嵌入核心 | **`Vialibrex/concord@9c417da522cd7931714fc1e86205816c9cd49002` + 项目 `patches/01…14`**，并非上述参考 main；见 `U .github/workflows/ios.yml:21-27,56-73,108-143` |
| 既有构建证据 | 本地保存的 run `47542694399` / #576 对应基线 `6d869c1`，结论 success；这是已有材料，本轮未触发远程构建。不能据此推导真机联网成功 |

两上游与实际 pinned 核心已下载到 `/var/minis/workspace/function-audit-upstreams/`。FlClash tar 解包遇到一个开发工具 `.claude/skills` 符号链接创建失败，其余实际审计 Dart/Rust 源文件均可读；不影响本文列出的源码证据。

**下文证据前缀：**

- `U`：用户基线文件；行号按冻结的 `user-6d869c1-source/`，与核验时生产快照一致。
- `F`：上述固定 SHA 的 `concord-net/FlClash`。
- `P`：实际构建用的 pinned `9c417da…` 核心；涉及补丁时另列 U patch。
- `C`：用户指定最新 `39f7d9d…` 核心。

最新核心 schema 有 **80** 个方法，实际 pinned 核心有 **77** 个；新增为 `usage.take / usage.ack / usage.stop`（`C schema/api.json:481-513`）。Swift 文件头仍写“72 methods / snake_case”（`U ConcordiOS/Models/ConcordClient.swift:6-11,32-39`），不能拿这段注释当兼容性证明。真实核心 DTO 是 **camelCase**（`P crates/proto/src/types/mod.rs:1-10`）。不以 RPC 个数计算“功能完成百分比”。

## 3. 各层是否真实存在

1. **UI → Store/文件**：订阅 `ProfileStore`、自定义配置 `CustomProfileStore`、覆写 `OverrideStore`、规则 `AddedRulesStore`、脚本 `MitmScriptStore` 等均有实际 IO；App Group 路径集中在 `U ConcordiOS/Models/ConfigStore.swift:27-81`。
2. **AppCore / ConcordClient**：`ConcordClient` 默认 live，只有显式 sample 才走 mock（`U …/ConcordClient.swift:1958-1986`）；VPN 关闭时另有 AppCore 核心会话与测速/验证（`U …/AppCore.swift:903-1027`）。
3. **RPC / FFI**：实时传输构造 envelope.params 并调用 `sendProviderMessage`（`U …/ConcordClient.swift:1899-1921`）；Rust wrapper 调用真实外部 `concord_start/open_callback/send/adopt_fd`，不是固定成功 stub（`U rust/concord-ios-ffi/src/lib.rs:58-82,92-130`）。Cargo.toml/build.rs 的旧“placeholder”注释已过时，不能据此说项目没接核心。
4. **PacketTunnel**：真实 `core.init → config.apply → engine.start`（`U PacketTunnel/PacketTunnelProvider.swift:1200-1244`）、系统网络设置（`:1360-1415`）、扫描 utun fd、adopt、`tun.start`（`:1423-1450`）。当前主数据面是 inherited utun，**不是**仍有部分遗留代码的 Swift packet-channel pump。
5. **核心能力**：两版核心均有代理解析、组、规则、DNS、MITM 与 tun API。多数问题在宿主参数投影/调用合同，而不是底层完全没有对应功能。

## 4. 高风险与明确缺陷

### H1 · 高：provider 及部分逐配置设置在 `config.apply` 投影中丢失——确实是 bug

**合同与调用链：**

- `P crates/config/src/merge.rs:11` 的保留表只有 `proxies / proxy-groups / sub-rules`；`:126-176` 以 **overlay 为新根**，仅从 profile 搬回这三节和 rules。不是通常意义上“保留全部 profile、只覆写几个键”。`proxy-providers / rule-providers / dns / ntp / sniffer / tun` 不会自动保留。
- `P crates/api/src/control/config.rs:110-130` 将 `Some(profile)` 转为 `ProfileSource::Merged`；`P crates/engine/src/apply/profile.rs:29-38,58-62` 确实调用上述 merge，不存在“空 overlay 就自动全量保留 profile”的补救。
- `U PacketTunnel/PacketTunnelProvider.swift:1209-1233` 启动时传 profile.path + `buildApplyOverlay`；后者 `:2822-2879` **没有注入 proxy-providers**。
- `U ConcordiOS/Models/CustomProfileStore.swift:894-935` 却仅把 provider 写到生成的 YAML，`…:975-998` 把逐自定义配置 DNS/NTP/sniffer/tun 也仅写到 YAML；这些并未自动转入本次 overlay。
- AppCore 的 overlay `U …/AppCore.swift:985-1017` 只有监听端口、少量 DNS、Geo 设置，**两类 provider 均未传递**。因此有 provider 的订阅在 VPN 关闭测速/启动 AppCore 时也有相同结构断点。

**必须区分：** 隧道的 `rule-providers` 有部分补救：`U …/MitmModuleStore.swift:649-655` 会把 profile 和模块的 rule provider 合并到 module-mitm.json；`U PacketTunnel/PacketTunnelProvider.swift:3352-3373` 在 digest 相符时带回 overlay，`U ConcordiOS/ConcordiOSApp.swift:115-120` 有 profile 应用刷新 hook。**不能说所有场景下两类 provider 都必丢。** 但 proxy-providers 没有对应补救，AppCore 也不读这份规则提供方补救。

**可复现路径：** 新建无本地节点、只含 `proxy-providers.remote` 和 `proxy-groups.PROXY.use: [remote]` 的合法配置；激活后启动 VPN，或关闭 VPN 做测速。比较原 YAML 与 effective config/provider.list。结构上 provider 会在上述投影处消失，use 引用仍保留；最终表现可为核心拒绝缺失引用、空组或无可用节点，具体错误需运行记录。再用 inline 节点 + `rule-providers.ad` + `RULE-SET,ad,REJECT` 对比 AppCore 与隧道路径。核心缺失规则集会导致规则构建失败，见 `P crates/engine/src/apply.rs:149-168`。

**验证/阻断：** 本轮已用保留表和实际 schema 做离线投影夹具验证 provider 丢失；未运行生产 Rust parser/真机。应优先补全 profile→overlay 合同，并用最终 effective config 而非原始 YAML 校验；仅 UI 提示“已保存”或 config.validate 原文件通过不能消除此缺陷。

### H2 · 高：实时 overlay/options 写入 JSON-RPC 错误层级，可产生“已立即生效”的假成功

- App 真正发的是 `{"method":"config.apply","params":{…}}`：`U ConcordiOS/Models/ConcordClient.swift:1906-1911,2033-2034`。
- 隧道却检查并修改 **envelope 顶层** `request["overlay"] / request["options"]`：`U PacketTunnel/PacketTunnelProvider.swift:1633-1650`；`:1737-1750` 将该对象直接送给 FFI，没有将它们移入 params。
- 核心 `Envelope` 仅解码 id/method/params（`P crates/rpc/src/envelope.rs:8-15`），dispatch 只解码 params（`P …/dispatch.rs:78-82`）。顶层额外字段不会成为 ConfigApplyParams。
- `U …/OverrideStore.swift:595-596` 与 `U …/SettingsStore.swift:1501-1502` 在 RPC 成功后显示“立即生效”。这只能证明某次配置重载成功，不能证明 DNS/hosts/sniffer/NTP/全局附加规则/MITM 模块/抓包开关的新 overlay 被应用。

**复现：** VPN 启动后添加 `DOMAIN,audit.example,REJECT` 并点应用，检查 rule.list/真实命中；修改 DNS nameserver 后读取 effective config；启用 MITM capture 后检查捕获状态。追踪发给 FFI 的 JSON 可直接看到新增 overlay 在 params 外面。与完全重启 VPN 后对比，启动 bootCore 是直接用正确 params，故两条路径可能行为不同。

**注意修复条件：** 不能只把键机械移进 params：当前很多重载使用 profile=nil，而 `P crates/api/src/control/config.rs:123-127` 明确拒绝“有 overlay 却无 profile”。需要同时设计稳定的 profile 来源和合并方式。本轮只报告，不实施修改。

### H3 · 高：当前 inherited utun 路径不受所谓热重载恢复保护

- 启动用 `concord_ios_adopt_fd`（`U PacketTunnel/PacketTunnelProvider.swift:1431-1446`），`channelHandle` 初始为 0（`:220`），启动未赋 packet-channel handle。
- `maybeRestartChannelTun` 要求 `channelHandle != 0` 才执行（`:2634-2639`），因此原生 utun 路径会直接返回，连重启提示都不会由该分支产生。
- 核心在 tun / tun_inet4 / ipv6 变化后 vacate 旧 runner，并按 Create 路径尝试重建（`P crates/engine/src/engine/tun.rs:78-103`）；iOS 宿主本应继续提供 inherited fd，不能把桌面创建设备逻辑视为可用的恢复。
- 备用 `restartChannelTun` 又调用 `packet_channel_open`（`U PacketTunnel/PacketTunnelProvider.swift:2677-2684`），但 `tunStartParams` 将任何 handle 一律编码为 `kind: inherited`（`:2532-2546`）。补丁中的 channel 与 inherited 是不同注册/分发路径（`U patches/02-packet-channel.patch:59-94,159-178,399-410`），不能混用。
- watchdog 在零流量 90 秒后也会调用这个备用路径（`U PacketTunnel/PacketTunnelProvider.swift:2344-2357`）。

**复现与边界：** 真机 VPN 保持有持续 TCP/UDP 流量，切换 ipv6/影响 fake-ip-range 或 TUN 的配置并应用；核对 tun.start/engine.state、每秒收发与系统“已连接”。静态已确认恢复保护分支不覆盖当前主路径和句柄类型错误；“每次热重载必断流”不是本报告的结论，因为是否进入核心 tun reconcile 还取决于实际变更、H2 及当时 runner 状态。

### H4 · 高：扩展脚本/逐订阅规则是手动写回，不是持续构建阶段

参考 `F lib/providers/actions/setup.dart:594-611` 在构建配置时读取并执行选定脚本；`F lib/providers/state/profile.dart:138-160,211-217` 把脚本与逐配置附加规则带入构建。

本项目：

- `U ConcordiOS/Views/ExtendConfigView.swift:432-456` 只有“立即应用”才运行脚本或把 profileRules/matchTarget 写回当前 YAML。
- `U …/ExtendConfigStore.swift:287-321` 运行 `main(config)` 后调用 `saveActiveProfileYAML`，是实际执行，不是仅有编辑框。
- 但订阅更新 `U …/ProfileStore.swift:1382-1422` 下载覆盖文件，重建函数 `:3507-3512` **只恢复自定义节点和 filterOverrides**，没有脚本、profileRules、matchTarget。
- `activateCustomProfile` 的 `:3141-3158` 只是复制脚本 ID/文本/启用状态，没有执行变换。非活动订阅保存设置后切换，也没有统一执行入口。
- 脚本编辑后尝试重跑，但结果被 `_ = await …runScript` 丢弃（`U …/Views/ScriptsView.swift:392-403,1139-1150`），脚本保存成功不等于重新应用成功。

**复现：** 让扩展脚本给 rules 加入可识别拒绝规则，手动应用确认；更新订阅或切换未活动配置再切回，比较保存的 extend-config.json 与 effective config。逐订阅标准规则同样测试。`JSContext` 同步执行且无时间预算（`U …/ExtendConfigStore.swift:327-345`），不能将不可信/无限循环脚本在主线程运行视为可靠隔离。

### H5 · 中高：规则烘焙有可直接复现的顺序/flow YAML 错误

`U …/ExtendConfigStore.swift:158-172` 把逐配置规则插在原 rules 节尾部；`:189-250` 再追加 MATCH，却不替换原 YAML 已有的 MATCH。若原配置末尾已有 `MATCH,DIRECT`，新增逐配置规则及新 MATCH 落在无条件匹配之后，不会按预期命中。

另外 `:255-260` 直接拼接 flow 列表，空列表变为 `rules: [MATCH,DIRECT]`。标准 YAML 解析结果是 **两个元素 `MATCH`、`DIRECT`**，而不是一个规则字符串 `MATCH,DIRECT`。`bakeProfileRules` 对 `rules: [...]` 更会直接返回原文（`:158`），没有写入任何新增规则。

**复现：** 分别用 `rules:\n  - MATCH,DIRECT`、`rules: []`、`rules: ["MATCH,DIRECT"]` 作为基础，在扩展页追加拒绝规则并更改匹配目标；核对最终 rules 与实际命中。本轮 flow 输出的 YAML 解析夹具已复现；没有冒充运行 Swift 烘焙方法。

### H6 · 中：手动 DNS 查询的 qtype 类型错误，VPN 开/关两条路径皆受影响

`U ConcordiOS/Views/DnsQueriesView.swift:1646-1671` 用 1/28 等整数；`U …/ConcordClient.swift:2445-2447` 和 `U …/AppCore.swift:2034-2037` 都发整数 qtype。实际 pinned 核心要求 `Option<String>`，例如 A/AAAA（`P crates/proto/src/types/live.rs:279-284`），且 `P crates/api/src/control/network.rs:90-99` 按字符串处理。用 pinned schema 验证，数值 1/28 被拒绝，字符串 A/AAAA 通过。**这不是 DNS 历史/整个解析器都没实现，而是“手动查询”操作接错合同。**

### H7 · 中：共享 snake_case 编码器仍有未修字段；网络切换包装方法无消费者

`U …/ConcordClient.swift:1971-1977` 仍用 `.convertToSnakeCase`。`config.patch` 已在 `:2041-2069` 专门改成 plain encoder，`mitm.query` 也有专用编码，**不能把这些已修分支仍报作错误**。但：

- `profileClearEffect`（`:2257-2259`）把 required `profileId` 发成 profile_id；`P …/types/config.rs:310-312` 和 schema 要 camelCase。开发页 `U …/DeveloperView.swift:432-437` 吞此错误，不过随后有本地删目录补救，不能说清理完全无效。
- `networkUpdate`（`:2305-2307`）把 dnsServers/interfaceChanged 发成蛇形，核心会忽略并采用默认（`P …/types/live.rs:349-355`）。更根本的是全树只找到这一个定义，**没有实际 networkUpdate 调用者**；现有 `NWPathMonitor` 在 SSID 直连控制器中只服务 SSID 状态，不能代替核心网络更新。

**复现：** 用 recording transport 记录这两方法的原始 JSON，对照 pinned schema；真机 Wi-Fi/蜂窝切换需检查 DNS 来源与旧连接是否正确刷新。当前静态不能断言任何网络切换都失败。

### 其他已确认的范围限制

- **控制器设置被启动强制覆盖**：`U PacketTunnel/PacketTunnelProvider.swift:1299-1320` 无条件 patch 到 127.0.0.1:9090 + 独立随机 secret，覆盖 general.json 先前 patch 的用户控制器选择。这是测速 HTTP 回退的设计，但用户“外部控制器关闭/自定义地址/secret”不能被当作原样生效。
- **节点订阅混合协议丢项**：`U …/ProfileStore.swift:934-951` 只有本地解析结果完全为空时才整批转核心解析。一个 SS/VMess 节点本地成功、另一个本地不支持的协议失败时，后者不会被核心补解。单独导入路径有不同 fallback，不能笼统说只支持四种协议。
- **仅预留的显示位**：`U …/Views/HostsView.swift:28-31,50-53` 的 MITM takeover 字段没有数据源；它不影响 hosts 基础编辑，但不应算已实现覆盖提示。

## 5. 广覆盖功能矩阵

矩阵路径缩写：`M/` = `ConcordiOS/Models/`，`V/` = `ConcordiOS/Views/`，`T/` = `PacketTunnel/`。前缀 U/F/P/C 的版本含义见第 2 节。每行结论限于该行子能力，不等于整页可用性保证。H1–H7 是前述已定位阻断。

### 5.1 配置、订阅、代理、规则、脚本

| ID / 能力 | 上游源码依据 | 本项目链路依据（入口/持久化/执行） | 状态 | 阻断与应验证项 |
|---|---|---|---|---|
| 01 真实核心而非默认 mock | P `crates/rpc/src/dispatch.rs:78-82` | U `M/ConcordClient.swift:1958-1986`；`rust/concord-ios-ffi/src/lib.rs:58-130`；`.github/workflows/ios.yml:108-143` | 接线完整但未真机 | 真符号/框架链接存在；仍需签名包运行与 FFI 回调验证 |
| 02 本地 YAML 导入、编辑、导出 | F `lib/providers/actions/profiles.dart:206-232` | U `M/UnifiedImport.swift:274-285`；`M/ProfileStore.swift:1307-1337,1916-1933,3667-3755` | 接线完整但未真机 | 文件操作是真实 IO；复杂 YAML 和最终合并有效性另见 H1/H5 |
| 03 URL 订阅、流量/到期信息、手动更新 | F `lib/providers/actions/profiles.dart:156-194,370-421` | U `M/ProfileStore.swift:75-95,419-450,1069-1170,1382-1442` | 接线完整但未真机 | 下载/头解析/落盘/重新应用均有实现；provider 型内容仍受 H1，不保证所有机场格式 |
| 04 订阅自动更新 | F `lib/providers/actions/profiles.dart:60-75` | U `ContentView.swift:450-483`；`M/ProfileStore.swift:1358-1380` | 部分 | 启动与前台 20 分钟 Timer；无 BGTask 持久后台调度；更新覆盖扩展内容 H4 |
| 05 age 加密配置解密 | P `schema/api.json:144-154` | U `M/ProfileStore.swift:493-552,1386-1394`；`M/AppCore.swift:1822-1840` | 接线完整但未真机 | 真核心 decrypt 与错误返回存在；用错误密钥/离线/更新后的密钥实测 |
| 06 自定义配置与 provider 引用生成 | F `lib/providers/state/profile.dart:129-143,199-218` | U `M/CustomProfileStore.swift:837-1001` → `M/ProfileStore.swift:3108-3244` | 部分 | 全量 YAML 生成真实，但 provider 及 DNS/NTP/sniffer/tun 不自动进 overlay，H1 |
| 07 校验、警告、预览 effective config | P `schema/api.json:133-143,155-209` | U `M/ProfileStore.swift:3173-3217,3332-3374,3774-3799`；`M/ConcordClient.swift:2180-2194,2312-2318` | 部分 | 校验原文件≠校验最终投影；预览 overlay 默认为空；不可据“校验通过”消除 H1 |
| 08 全局/逐配置 general、DNS、tun、sniffer、NTP 覆写 | F `lib/providers/state/profile.dart:90-103`；`lib/providers/actions/setup.dart:631-634` | U `M/OverrideStore.swift:349-457,483-511,584-625` → `T/PacketTunnelProvider.swift:3440-3499` | 部分 | 有 scope 持久化/优先级；启动读取真实，实时应用 H2，tun 多键平台边界见下表 |
| 09 原始 YAML 代理协议/传输参数 | C `crates/config/src/proxy/parse.rs:27-84,180-203`；P 同路径同段 | U `M/CustomProxyStore.swift:1131-1225`；`M/CustomProfileStore.swift:873-890`；`M/ConcordClient.swift:2197-2199` | 接线完整但未真机 | 已有原始定义通路；SS/VMess/VLESS/Trojan/HY2/TUIC/AnyTLS/WG/SSH 等须逐协议互通，不把 T2 隔离类型当已支持 |
| 10 代理协议结构化表单 | P `crates/config/src/proxy/parse.rs:27-55` | U `M/CustomProxyStore.swift:402-403,421-567,671-976` | 部分 | 表单列 19 种；MASQUE/Naive/Gost-relay 等须走原始定义，不能声称所有核心协议都有完整可视化字段 |
| 11 节点链接、二维码、批量/订阅转换 | F `lib/providers/actions/profiles.dart:396-473` | U `M/NodeLinkParser.swift:70-77`；`M/UnifiedImport.swift:374-418`；`M/ProfileStore.swift:928-951,3821-3848`；`V/ScanImportView.swift` | 部分 | 本地四协议 + 核心 fallback 真实；混合协议订阅部分失败不补解，H7 后“其他限制”；相机权限/全协议 URI 需测 |
| 12 Select/URL-test/Fallback/Load-balance/Smart 组 | C `crates/config/src/group.rs:15-31,235-268` | U `M/CustomProfile.swift:204-210,349-410` → `M/CustomProfileStore.swift:938-943` → `M/ProxyStore.swift:893-895` | 接线完整但未真机 | 核心与表单五组类型一致；relay 核心明确拒绝，不记作 Swift 独缺；provider 组另见 13 |
| 13 proxy-provider 更新、引用、缓存 | F `lib/providers/actions/clash_providers.dart:218-245`；P `schema/api.json:354-408` | U `M/ProfileStore.swift:1455-1494`；`M/ProxyStore.swift:1945-2027`；`M/AppCore.swift:1285-1340,1771-1786` | 部分 | update/list/缓存有真实实现，但启动/切配置丢 provider 定义 H1；必须 provider.list 与节点数闭环 |
| 14 选节点、记忆选择、VPN 开关后恢复 | F `lib/providers/actions/profiles.dart:10-38`；P `crates/api/src/control/proxy.rs:22-57` | U `M/ProxyStore.swift:519-540,1306-1309,1377-1408`；`M/TunnelController.swift:246-281` | 接线完整但未真机 | VPN-on 有 HTTP 选择回退；需测自动选择、切配置/重连、失败回滚，不能只看勾选图标 |
| 15 筛选库、正则校验、组 filter 持久化 | P `crates/config/src/group.rs:281-287`；F `lib/views/config/filters.dart:20-58` | U `V/FiltersView.swift:45-70,422-446,531-555`；`M/CustomProxyStore.swift:1290-1321` | 接线完整但未真机 | 保存与 YAML 组重写存在；本地 regex 与核心 filter 的语法差异、空/多段表达式需测 |
| 16 规则类型与布尔/HTTP/SCRIPT 规则语法入口 | C `crates/config/src/rule.rs:292-306,526-633` | U `M/AddedRulesStore.swift:133-175,179-226`；`V/AddedRulesView.swift` | 接线完整但未真机 | 已识别 40 个核心类型 + FINAL→MATCH；PROCESS/UID 类型在 iOS 的可观测性另列平台边界；SCRIPT 还需对应脚本资源 |
| 17 全局附加规则、停用、出口映射 | F `lib/providers/state/profile.dart:142,159,214`；P `crates/config/src/merge.rs:93-106` | U `M/AddedRulesStore.swift:60-97`；`M/ProfileStore.swift:1812-1858` → `T/PacketTunnelProvider.swift:2953-3017,3192-3245` | 部分 | 启动规则优先合并/出口解析真实；实时 H2；disabledRules 是全局文件，不等于上游逐配置 disabledRuleIds |
| 18 逐订阅规则、匹配目标 | F `lib/providers/state/profile.dart:211-217`；`lib/providers/actions/setup.dart:639-648` | U `V/ExtendConfigView.swift:432-456` → `M/ExtendConfigStore.swift:141-260` | 部分 | H4 更新不恢复；H5 原 MATCH 遮蔽/flow YAML；非活动配置保存不自动执行 |
| 19 规则集资源：导入、远程同步、编译、dump | F `lib/providers/actions/clash_providers.dart:68-146`；C `schema/api.json:409-452` | U `M/ClashProviderStore.swift:191-272,295-354`；`M/RuleStore.swift:291-308,337-374` | 部分 | 实际 IO/RPC 存在；基线新建/URL导入误用sideLoad注册新name，见第6节；H1 AppCore规则provider丢失、H2重载；离线dump/compile依赖隧道RPC |
| 20 脚本资源库：建/改/导入/同步/删/排序 | F `lib/providers/actions/scripts.dart:8-44` | U `M/MitmScriptStore.swift:91-289`；`V/ScriptsView.swift:370-403,1114-1150` | 接线完整但未真机 | 不是仅编辑器；脚本执行与应用成功另见 21，远端脚本错误/超时与磁盘失败应测试 |
| 21 扩展脚本 `main(config)` | F `lib/providers/actions/setup.dart:594-611`；`lib/common/javascript.dart:15-31` | U `M/ExtendConfigStore.swift:287-345` → `M/ProfileStore.swift:3667-3755` | 部分 | 本地 JavaScriptCore 确实执行；H4 未成为构建阶段，写回污染原文件且更新丢变换；无执行时间限制 |
| 22 图标集管理、导入/同步/预览 | F `lib/providers/actions/icon_sets.dart:8-79` | U `V/IconSetsView.swift:171-298,305-347,787-807` | 接线完整但未真机 | 网络下载/解析/持久化/图片预览是真实客户端功能，无需 FFI |
| 23 图标集“选中”到代理图标消费 | F `lib/views/config/icon_sets.dart:118-184,261-287` | U `V/IconSetsView.swift:79-116,352-366`；`M/ProxyStyleStore.swift:294-310,356-428` | 部分 | selected imported pack 不被代理列表消费，icon()仍 SF Symbol；另有独立 ProxyIconPackStore 可给组图标，不能说全部自定义图标都是假的 |

### 5.2 DNS、网络、VPN、观测

| ID / 能力 | 上游源码依据 | 本项目链路依据（入口/持久化/执行） | 状态 | 阻断与应验证项 |
|---|---|---|---|---|
| 24 DNS/DoH/DoT/Fake-IP/policy/缓存覆写 | F `lib/views/config/dns.dart:128-155`；P `crates/config/src/dns.rs:121-132,434-459`；C `schema/api.json:564-596` | U `V/DnsSettingsView.swift` → `M/OverrideStore.swift:200-239`；`M/SettingsStore.swift:936-990,1484-1505` → `T/PacketTunnelProvider.swift:2840-2842` | 部分 | 启动配置接线真实；实时 H2、AppCore 覆写少、逐自定义配置 H1；需看真实 DNS 出口而非 UI 值 |
| 25 hosts 本地编辑/订阅只读/模块 edits | F `lib/views/config/general.dart:104-110`；P `crates/config/src/hosts.rs` | U `V/HostsView.swift:37-53,449-484,625-657` → hosts.json → `T/PacketTunnelProvider.swift:2855-2856,3318-3335` | 部分 | 真 IO 与启动合并；实时 H2；MITM 接管提示只有空状态，是该子能力“仅界面” |
| 26 Sniffer HTTP/TLS/QUIC 与强制域名配置 | F `lib/views/config/sniffer.dart`；P `crates/config/src/raw.rs` | U `M/SnifferStore.swift:96-162` → sniffer.json/overrides → `T/PacketTunnelProvider.swift:2848-2850` | 部分 | 配置入口/启动真实；H2 实时与 H1 自定义 YAML 丢段；需抓包证明命中及 QUIC 行为 |
| 27 NTP 服务与出站代理 | F `lib/views/config/ntp.dart`；P `crates/engine/src/ntp.rs` | U `M/NtpStore.swift:48-101` → ntp.json → `T/PacketTunnelProvider.swift:2844-2846` | 部分 | 普通 NTP 接线，实时 H2；写系统时间属于 iOS 禁止能力，不应声称设置系统时间成功 |
| 28 TUN/网络：IPv4、IPv6、MTU、虚拟 DNS、排除网段 | F `lib/views/config/network.dart:149-169,381-413`；P `crates/engine/src/tun.rs:190-219` | U `M/SettingsStore.swift:870-884` → tunnel.json → `T/PacketTunnelProvider.swift:1360-1395,2532-2546,2759-2797` | 接线完整但未真机 | DNS 硬编码虚拟地址是避免回环的合理设计，不是假 DNS；测 IPv6 泄漏、UDP、私网排除、MTU；热重载另见 H3 |
| 29 TUN 覆写中桌面设备创建专属项 | P `crates/config/src/tun.rs:7-18,59-78`；`crates/engine/src/tun.rs:190-219` | U `M/OverrideStore.swift:241-282,615-625`；`T/PacketTunnelProvider.swift:2759-2797` | 平台不适用 | SO_MARK/auto-detect设备/桌面自动路由不能直接套 iOS inherited；MTU/拥塞有接线。route-address 等 OS可实现的路由愿望仍须宿主映射，不能全以平台不适用掩盖 |
| 30 iOS include/excludeAllNetworks/APNs/本地网络/路由约束 | F `lib/views/config/network.dart` 的网络配置；属 iOS 宿主扩展项 | U `M/TunnelManager.swift:999-1010`；`M/SettingsStore.swift` 持久化六开关 | 接线完整但未真机 | 对 NE 协议真实赋值，含 iOS17.4 条件；须有合法 provisioning/App Group/NetworkExtension entitlement |
| 31 unified-delay：保存、启动、动态写入/读回 | C `crates/config/src/raw.rs`；P `crates/proto/src/types/config.rs` 的 ConfigPatchParams | U `M/ConcordClient.swift:2041-2074`；`M/AppCore.swift:706-734`；`T/PacketTunnelProvider.swift:1273-1288`；`M/ProxyStore.swift:1762-1790` | 接线完整但未真机 | camelCase 专用 patch 与读回存在，不再按旧注释误判；覆盖/切 profile 仍受 H2；需真测首包/二阶段延迟语义 |
| 32 VPN 建立/停止/重连/出错恢复 | P `crates/engine/src/engine/tun.rs:121-149`；P `schema/api.json:649-692` | U `M/TunnelManager.swift:540-680,960-990,1302-1345` → `T/PacketTunnelProvider.swift:1049-1099,1423-1450,1558-1592` | 接线完整但未真机 | 真 NE 管理/等待/停止/清理存在；不等于持续流量通过；原生 TUN 热重载 H3 单独阻断 |
| 33 按需连接、SSID 断开/直连/手动停止 | F `lib/providers/on_demand.dart`；iOS 使用 NE 原生按需规则 | U `M/OnDemandStore.swift:189-235,248-305`；`M/TunnelManager.swift:1384-1422`；`T/SsidDirectController.swift:108-124,199-331` | 接线完整但未真机 | NE 规则及隧道内 SSID 控制真实；需 Location/Hotspot 权限、屏幕锁定/主 App 杀死、模式恢复与不反复重连实测 |
| 34 网络切换/系统 DNS 同步 | P `crates/api/src/control/network.rs:65-77` | U `M/ConcordClient.swift:2305-2307`；`T/SsidDirectController.swift:112-118`；`T/PacketTunnelProvider.swift:1595-1600` | 部分 | networkUpdate 只有包装，无调用者且字段错 H7；sleep/wake 是空生命周期钩子，不把 iOS 自动处理部分等同显式刷新 |
| 35 节点/批量/分组延迟测试（内嵌节点路径） | P `crates/api/src/control/proxy.rs:90-139`；C `schema/api.json:271-298` | U `M/ProxyStore.swift:1750-1858`；`M/TunnelController.swift:151-203`；`M/AppCore.swift:1378-1441` | 接线完整但未真机 | VPN开 HTTP回退、关闭 AppCore、批量流累积均有实现；provider配置受H1；并发、超时、真实目标与结果归属须测 |
| 36 实时流量与仅统计代理 | C `schema/api.json:453-480` | U `T/PacketTunnelProvider.swift:1840-1855,1953-1962,2115,2261-2285` → `M/ConcordClient.swift:1871-1901` → `M/TrafficStore.swift:1710-1787` | 接线完整但未真机 | 真实 traffic.watch/credit/快照；随机抖动仅在显式sample分支；需与系统/核心字节数对账 |
| 37 连接列表、结束原因、关闭单条/全部 | C `schema/api.json:514-541`；P `crates/api/src/control/network.rs:35-58` | U `M/ConnectionStore.swift:958-1003`；`M/AppCore.swift:1605-1669`；`T/PacketTunnelProvider.swift:2248-2250` | 接线完整但未真机 | 真实连接流与 close RPC；VPN-on 无 HTTP通用回退，IPC故障时管理操作仍失败；验证结束记录和关闭确实断开 |
| 38 日/周/月及逐节点历史统计 | C `schema/api.json:481-513` 新增 usage 消费合同 | U `M/TrafficStore.swift:1035-1091,1337-1356,1792-1814` | 部分 | 应用内增量采样和持久化真实，但未采用新核 usage.take/ack/stop；后台错过的短连接/逐节点归属无法据静态保证完整 |
| 39 日志、DNS历史、事件/脚本通知 | C `schema/api.json:597-648` | U `M/LogStore.swift`；`M/DnsStore.swift:139-215,225-243`；`M/EventStore.swift:139-211`；`T/PacketTunnelProvider.swift:2251-2257`；`M/ConcordClient.swift:1860-1891` | 接线完整但未真机 | 有真实流与VPN-off AppCore缓冲，快照10秒过期/列表有上限；脚本通知为App内banner，不等于后台系统推送 |
| 40 手动 DNS 查询/清缓存/释放 Fake-IP | P `crates/api/src/control/network.rs:80-99`；P `crates/proto/src/types/live.rs:279-310` | U `V/DnsQueriesView.swift:1646-1671`；`M/DnsStore.swift:247-306`；`M/AppCore.swift:2034-2043` | 部分 | clear/flush 是真实方法；查询 qtype Int 错 H6，两种核心路径都受影响 |
| 41 出站IP/服务解锁探测/IP质量 | C `schema/api.json:798-819`；F `lib/providers/service_status.dart` | U `M/ServiceProbeStore.swift:184-288`；`M/TunnelController.swift:208-244`；`M/AppCore.swift:1355-1364,1746-1750`；`V/IPQualityView.swift:480-566` | 接线完整但未真机 | 核心/HTTP服务探测与URLSession多源查询真实；IP质量来自第三方字段/推导，不是可证明的信誉绝对值；出口需独立核验 |

### 5.3 资源、计划/备份、MITM、系统集成

| ID / 能力 | 上游源码依据 | 本项目链路依据（入口/持久化/执行） | 状态 | 阻断与应验证项 |
|---|---|---|---|---|
| 42 GeoIP/ASN/GeoSite 内置与更新 | F `lib/providers/actions/resources.dart:40-78,113-147`；C `schema/api.json:442-452` | U `M/GeoSeed.swift:124-168`；`M/RuleStore.swift:380-387`；`ContentView.swift:484-503` | 部分 | 真实内置资源/复制/下载/geo.update；UI“更新已开始”不是完成；VPN-off手动更新缺 AppCore同等RPC；损坏库/断网/自动更新应测 |
| 43 规则资源自动刷新/失败保留 | F `lib/providers/actions/resources.dart:113-147` | U `M/ClashProviderStore.swift:212-247,295-354` → `ContentView.swift:469-481,524-528` | 部分 | 真实下载与按due调度；依赖前台Timer，应用挂起不保证；新文件不等于核心引用已注册/生效 |
| 44 计划备份（无界面承诺的额外能力） | F `lib/providers/actions/backup.dart:14-20,64-90` 为手动备份 | U `M/BackupStore.swift:514-520`；`V/BackupView.swift:528-572` 只找到手动触发 | 未实现 | 双方均未找到持久计划备份调度，不计作已证明的上游移植退步；iOS后台保证不能靠普通Timer补足 |
| 45 本地 ZIP/FlClash 格式备份、范围/合并恢复 | F `lib/providers/actions/backup.dart:20-39,64-90,92-155` | U `M/BackupStore.swift:227-302,514-558,601-760`；`M/FlClashBackup.swift:1537-1604,2844-2932` | 接线完整但未真机 | 真ZIP/CRC/路径检查/SQLite格式转换/回滚代码；未实际做整库往返或上游版本兼容恢复，不承诺无损 |
| 46 WebDAV 备份/恢复 | F `lib/providers/actions/backup.dart:3-20` 的delivery/fetch；客户端功能 | U `M/WebDAVClient.swift:39-100` → `V/BackupView.swift:528-548,644` | 接线完整但未真机 | 真PROPFIND/PUT/GET及HTTP错误检查；未连用户服务器，Basic凭证与备份敏感内容安全另需评估 |
| 47 MITM模块导入/更新/脚本授权/资源落盘 | F `lib/providers/actions/mitm_modules.dart:20-36`；C `schema/api.json:844-891` | U `M/MitmModuleStore.swift:463-493,597-663,1114-1148,1170-1379`；`M/MitmModuleParser.swift:3936-3995` | 部分 | 不是本地假解析而已，有核心判定/资源处理/授权；启动overlay真实，实时H2，模块依赖rule-provider仍受H1差异 |
| 48 MITM URL/header/body rewrite、map-local、规则/网络edits | P `crates/mitm/src/config.rs`；C `schema/api.json:856-891` | U `T/PacketTunnelProvider.swift:2913-2942,2959-3014,3273-3350`；`M/MitmModuleStore.swift:624-660` | 部分 | 合并和exit映射存在；H2使热更新不可信；模块route-address写入tun overlay不等于NE路由已映射，需抓包验证 |
| 49 MITM CA生成/镜像/安装引导/本机信任检测 | C `schema/api.json:820-843,892-903`；P `crates/mitm/src/engine.rs:199-228` | U `M/AppCore.swift:1958-1999,2174-2240`；`M/MobileConfigInstaller.swift:83-121`；`V/MitmCertificateView.swift:153-183`；`M/SettingsStore.swift:319-345` | 接线完整但未真机 | 真CA文件/RPC/SecTrust与profile引导，用户必须手动安装并完全信任；没有宣称App能静默信任系统CA；证书固定App仍可能拒绝 |
| 50 MITM 抓包查询/明细/body 与 capture 开关 | C `schema/api.json:916-963` | U `M/MitmStore.swift:111-236`；`M/ConcordClient.swift:2603-2631`；`T/PacketTunnelProvider.swift:1223-1230,1639-1650` | 部分 | 真query/exchanges/body接口，启动mitmCapture正确；热开关H2，VPN-off bare CA session不能冒充隧道抓包来源 |
| 51 MITM cron/手动脚本运行 | P `crates/mitm/src/cron.rs:37-38,110-158`；C `schema/api.json:904-915` | U `M/MitmModuleParser.swift:3936-3995`；`V/MitmModulesView.swift:1932`；`M/ConcordClient.swift:2614-2616` | 部分 | 核心有cron/手动执行；模块需真正应用且VPN核心存活；不是App被杀仍有通用定时作业保证，受H2与iOS生命周期限制 |
| 52 快捷指令 VPN/模式控制 | F `lib/providers/actions/system.dart` 的系统操作；iOS适用替代 | U `M/ConcordIntents.swift:55-132,153-230` → `M/TunnelManager.swift` | 接线完整但未真机 | 真AppIntents调用并检查失败；系统独立运行权限和快捷指令进程启动仍需验证，模式受IPC可用性影响 |
| 53 URL Scheme、文件/批量导入、系统扫码 | F `lib/providers/actions/profiles.dart:370-473` | U `ConcordiOSApp.swift:231-279`；`Info.plist:26`；`M/UnifiedImport.swift:260-285,296-370`；`V/ScanImportView.swift` | 接线完整但未真机 | 有真实路由与import；需相机授权/安全作用域文件/回到App实测，不能把图形入口当已通过全部格式 |
| 54 外部控制器、HTTP测速回退 | P `crates/api/src/control/config.rs:145-150`；P `crates/controller/src/routes.rs:34-75` | U `M/SettingsStore.swift:1447-1456` → `T/PacketTunnelProvider.swift:1299-1320`；`M/TunnelController.swift:122-203` | 部分 | 真实loopback服务/随机secret，但启动固定9090覆盖用户设置；HTTP回退只覆盖少数操作，不是所有RPC的备用通道 |
| 55 Hosts MITM接管提示位 | F `lib/views/config/general.dart:104-110` | U `V/HostsView.swift:28-31,50-53` | 仅界面 | 字段始终空，无数据源；不扩大为“hosts编辑只有界面” |
| 56 托盘/全局热键/管理员服务/桌面系统代理 | F 桌面system actions；非iOS运行模型 | U `M/ConcordIntents.swift:4-30` 给出iOS适用替代 | 平台不适用 | 不算Swift缺失；不应在普通iOS上要求Windows/macOS托盘、提权或全局键盘钩子 |
| 57 系统时钟写入/路由SO_MARK/跨App进程UID归因 | P `crates/config/src/tun.rs:7-18`；C `crates/config/src/rule.rs:98-138` 的语法支持 | U `M/NtpStore.swift:12-14`；`M/OverrideStore.swift:186,306-307`；`M/SettingsStore.swift:1450-1451` | 平台不适用 | iOS权限不允许任意修改系统时钟或通用跨App PID/UID枚举；保留规则类型/配置键不表示可获取这些信息 |
| 58 全协议真实互通、锁屏/后台稳定性、MITM实际解密 | C/P 有底层实现不等于当前签名包运行证明 | U 所有静态调用与已有编译材料 | 无法判定 | 本轮未安装/启动VPN、未接真实代理服务器、未导入CA、未做耗时/内存/断流真机验收；不能填“全部完成” |

## 6. `provider.sideLoad` 是否能作为“新增规则提供方”入口

**不能。实际方法名是 `provider.sideLoad`；没有 `ruleSet.sideLoad` 这个 RPC。它只能替换已注册提供方的数据，不是新建注册接口。**

- `P crates/api/src/control/provider.rs:44-53` 转调 engine.providers.side_load。
- `P crates/engine/src/engine/providers.rs:89-114` 先按 name 在已应用 rule_providers 查找，且要求 is_listed；找不到时转已有 proxy_provider(name)。`:117-120` 最终找不到就失败。
- 规则 sideLoad 还要求该现有 provider 有外部路径（`P crates/engine/src/resources/rule_providers.rs:509-518`）。
- 最新 `C crates/engine/src/engine/providers.rs:116-147` 同一语义，升级到指定最新版并不会让“任意新 name 直接 sideLoad 注册”成立。
- `ruleSet.compile` 的API调用在 `P crates/api/src/control/provider.rs:101-114`；它负责资源编译，不等于把一条rule-provider定义加入正在应用的配置。

**基线UI确实误用了这条API，而不是只有理论担忧：** `U ConcordiOS/Views/SettingsView.swift:1356-1363` 的“新建”直接调用 `RuleStore.sideLoadProvider`；从URL批量导入 `:1582-1595` 下载后用新文件名调用 `client.providerSideLoad`；`U ConcordiOS/Models/RuleStore.swift:428-443` 只转发该RPC，没有先写ClashProviderStore record/content或向配置加入provider定义。因此对从未注册的新name，这些基线入口不能完成真正的新增注册；既有provider同名内容替换则是另一种有效用途。`P crates/engine/src/engine/resource_ops.rs:23-51` 也证明ruleSet.compile只落资源及.mrs文件，没有加入provider表。

**新增链的边界与验收：**

1. 本地资源管理应先创建/更新 `ClashProviderStore` record，落盘真实内容。基线有 `contentFileURL`（`U M/ClashProviderStore.swift:93-95`）、upsert（`:127-136`）、原子内容写入（`:153-159`）和 URL 下载创建（`:254-260`）。但 `writeContent` 是private，不能把“record保存成功”冒充“本地内容已写”。
2. 让 CustomProfile.ruleProviders 明确引用该record，产生有效 type/file/path 或 http/url provider 定义（`U M/CustomProfileStore.swift:916-935,1004-1024`）。**本地资源条目本来可以先于核心注册存在，这不构成假成功，只要提示准确。**
3. 最终 config.apply 的有效 overlay/profile 必须真正带有该provider定义，provider.list / rule.list / RULE-SET命中均能看到它。H1/H2没有解决前，单凭新建UI或sideLoad不能宣称此闭环已修复。
4. 最小负向验收：对一个从未注册过的随机name调用provider.sideLoad，必须返回失败而不是本地“创建成功”；本地records新建则应在VPN关闭、重启App后仍可读取内容，并能在配置引用/核心应用后形成正向闭环。

## 7. 本轮UI补齐与基线审计分离

本报告**全部结论冻结于 `6d869c1`**。委派方后续另有UI分支在补 ProvidersView 的真正新建、URL、批量和本地records保存链；这些在审计进行时仍在修改，**不计入本报告“已实现”，也不据此宣称 H1–H7 已解决**。

本轮没有把高风险核心修复偷偷塞进UI改版；新UI分支应另做代码差异审查、持久化测试与上述sideLoad负向测试，合并后再按新SHA复审最终配置与隧道闭环。当前report的行号只引用冻结的基线，不引用其他代理的临时改动。

## 8. 本轮实际运行的测试与边界

### 已运行（本地、安全、无生产数据写入）

1. **远端基线逐blob核验：通过。** 固定远端 `6d869c1` 的完整Git tree（非截断），逐文件计算Git blob SHA-1，与本地快照对照为0个不同/缺失；冻结157个文本文件，生成SHA-256清单。结果：`function-audit-upstreams/baseline-verification.json`。
2. **既有源码回归三项：通过，但仅 source-only。** 在冻结基线运行：
   ```sh
   python3 tools/test_dns_override_presentation.py --source-only
   python3 tools/test_added_rules_video.py --source-only
   python3 tools/test_scripts_video.py --source-only
   ```
   输出分别确认DNS 8/2/5分组与15键、规则编辑/保存调用、脚本原生编辑器调用。**这些是源码断言，不能证明配置投影、真实规则命中、UI无卡顿或VPN数据面有效。** 日志：`function-audit-upstreams/existing-source-tests.log`。
3. **新增只读合同/夹具10项：通过。**
   ```sh
   PYTHONDONTWRITEBYTECODE=1 python3 \
     /var/minis/workspace/function-audit-upstreams/test_function_contracts.py
   ```
   测试内容：
   - 基线blob一致性；
   - JSON-RPC overlay/options错误层级的结构复现；
   - 直接使用pinned核心保留表的provider/逐配置section丢失投影夹具；
   - 用pinned实际schema验证DNS qtype数值拒绝/字符串接受；
   - camelCase合同下clearEffect缺字段、networkUpdate字段被忽略；
   - 订阅update构建路径没有扩展脚本/逐配置规则恢复；
   - flow MATCH拼接结果被标准YAML解析为两个元素；
   - inherited路径不进入channel恢复，备用句柄kind不匹配；
   - networkUpdate只有定义、没有生产调用者；
   - pinned与最新两核心的sideLoad都只找已有provider，没有新增注册路径。

   结果：`function-audit-upstreams/audit-contract-test-results.json` 与 `audit-contract-tests.log`；provider投影输入/结果：`provider-projection-fixture.json`。测试是**源码断言、权威schema校验和明确标注的Python结构夹具**；**没有执行生产Swift方法、没有执行Rust核心parser，也不是真机测试**。“PASS”意指成功复现/验证所述合同现象，不意指这些功能可用。

### 未运行，不应对外冒称已验收

- 当前Linux环境无swiftc/cargo/xcodebuild，**未跑本轮Swift编译、Rust单元测试、`test_unified_delay.py`的Swift运行部分**；只审阅了其源码。既有macOS CI success不等于本轮动态测试。
- 未解锁设备安装新IPA，未验证实际签名、App Group与NetworkExtension授权、VPN启动、utun真实收发、IPv6/UDP/QUIC、私网和DNS泄漏。
- 未使用用户订阅/真实代理账号，不知道任意特定机场/协议能否互通；未连WebDAV，未做完整备份恢复往返。
- 未安装CA/信任根，未验证MITM对HTTPS/HTTP2/QUIC降级/固定证书App的实际效果；未让脚本访问真实业务。
- 未做后台/锁屏/蜂窝切换/杀App/扩展内存压力长稳测试；快照有数据或系统VPN显示“已连接”都不是流量通过证明。

## 9. 推荐复验顺序与验收门槛

1. **先冻结后续新SHA，再测最终配置而非页面。** 保留本报告基线；后续UI分支单独核验本地record/content落盘，不直接宣称H1–H7修复。
2. **H1最小夹具**：inline节点控制组 / 纯proxy-provider组 / RULE-SET / 自定义DNS与sniffer，分别比较AppCore和隧道启动的effective config、provider.list、实际规则命中。没有用户订阅也能先做配置级集成测试。
3. **H2录包级验收**：recording transport或调试日志只记录去敏JSON的字段结构，断言overlay/options位于params，且有合法profile；变更前后读取rule.list/DNS配置/抓包状态，不能只查RPC返回{}。
4. **H3真机流量验收**：持续TCP/UDP，热改ipv6/fake-ip-range/tun配置；记录tun.start/tun.stop、fd/handle类别、真实收发与系统状态。失败必须显示需重启，不能继续显示“立即生效”。
5. **扩展脚本与规则往返**：保存未活动配置→切换→自动更新→重启App→VPN启停，各阶段确认同一语义；覆盖flow/block规则、已有MATCH、异常/无限循环脚本（后者应在可控测试环境，不在用户生产进程直接执行）。
6. **sideLoad正反对照**：不存在name失败；存在外部provider成功；本地新增record/content在VPN关闭时仍能恢复，只有应用配置注册后才做sideLoad；新增未引用资源不应谎称核心已生效。
7. **逐协议最小互通矩阵**：至少SS/VMess/VLESS/Trojan/HY2/TUIC/AnyTLS/SSH/WG及所用传输，分VPN开/关测速、真实TCP/UDP、多provider/规则集。表单可保存不能替代互通。
8. **再测MITM/后台/备份**：CA轮换与信任、本机抓包开关、规则模块、cron生命周期、WebDAV失败回滚、完整备份恢复内容对比，最后长稳/内存预算。

## 10. 最终判定

项目有大量真实底层实现，**“仅做了界面”不符合源码事实**；但基线 `6d869c1` 的主配置管线存在明确断点，**“已经完整实现所有功能”同样不符合事实**。可交付的正确表述应是：**已接真实核心与iOS VPN，覆盖广，但provider配置投影、实时覆写、utun热重载、扩展脚本持续构建、部分RPC合同仍需修复及真机验收。** 本轮UI补齐与这些核心缺陷严格分开记录，不计算完成百分比。
