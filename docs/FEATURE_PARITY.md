# 功能核对与本次修改（2026-12-16）

## 结论与范围

三个项目均已拉到 E:/FlClash，包含 .git 和源码。修改落在 E:/FlClash/FlClash-iOS-Swift，分支 codex/ios-feature-parity。concord 与 FlClash 原目录仅用于对照，没有修改。

本次补充了此前缺失的 Tailnet 管理、核心持久流量统计、局域网 ACL 和核心诊断，修复了协议、配置重载、备份和核心补丁兼容问题。但仍存在下文列出的功能差异，不能称为“全部实现”；没有 Xcode 与真机结果，也不能承诺“零 bug”。

核对基准固定为以下本地提交，不把名称相同或 API 被引用视为运行等价：

| 仓库 | 提交 |
| --- | --- |
| Swift 修改前 | 2ec983317986905856cd73522ee3ca89d2f2c81d |
| Concord 核心 | 597a1daa411e65fbe7f4f1d2610ea8c276a20956 |
| Flutter FlClash | dc3f620159197a3bfeb99f6d70185266d314de42 |

## 已有功能与本次补充

“原有”表示此次修改前已存在对应源码和入口；“已补代码”表示本次加入实现，仍需编译与设备验收。

| 功能 | 原有情况 | 本次结果与主要位置 |
| --- | --- | --- |
| VPN、连接生命周期、按需连接 | 原有 PacketTunnel、TunnelManager、OnDemandStore | 迁移核心补丁，补停止时统计收尾；数据面仍需真机 |
| 订阅 URL/文件/二维码/分享链接/加密配置 | 原有 ProfileStore、UnifiedImport、ScanImportView | 保留现有实现，新增备份元数据兼容 |
| 自定义配置、节点、分组、提供方、规则和覆写 | 原有相关 Store/View | 保留现有功能；未把大量已有界面重复算作新增 |
| 节点测速和服务/出口探测 | 原有 ProxyStore、ServiceProbeStore | 去除已不存在的 route.check 调用，以路由 epoch/version 判断探测失效 |
| 代理组选择记忆 | 原有 UserDefaults 与乐观选择 | 新增 App Group 选择文件，启动/重载传 selection，外部修改回写；待验证切配置并发 |
| DNS、Hosts、嗅探、NTP | 原有设置与编辑器 | DNS qtype 改为核心字符串枚举；Hosts 补进 FlClash 备份 |
| 连接、日志、事件、HTTP 抓包 | 原有 Connection/Log/Event/MITM 页面 | 增加 resourceUpdate 回调，外部状态基线同步；流快照继续使用原架构 |
| MITM 证书、模块与脚本 | 原有证书/模块/脚本/抓包能力 | 迁移 iOS MITM 预算；更正旧 README 对解析器缺口的错误描述 |
| Tailnet/Tailscale | 原有静态链接补丁，缺少完整管理链路 | 新增配置、登录/退出、状态、设备列表、出口节点、Ping、计数与卡片；CoreFeatures.swift/View.swift |
| 核心持久流量 | 原有流量曲线依赖 App 采样，未接 usage 三接口 | 新增扩展收集、SQLite 批次去重、先落盘再 ack、停止排空、90 天保留；UsageJournal.swift |
| 历史统计界面与导出 | 缺少基于核心 usage 的页面 | 新增今天/7/30/90 天、域名/主机/节点/应用排行、搜索、直连/代理筛选、详情、趋势图与 CSV |
| 局域网访问控制 | 原有 allowLan，缺少完整绑定/CIDR 管理 | 新增地址与 IPv4/IPv6 CIDR 校验、共享保存、运行时 config.patch；InboundAccessView |
| 内存与规则集诊断 | 原有 RSS 展示和资源操作 | 新增 core.stats detail 与 ruleSet.inspect 页面；修复新版 tun.rxPackets 路径 |
| 备份/WebDAV | 原有 FlClash v1 ZIP/SQLite 与 WebDAV | 数据库 26→27，12 张表；保留 trustInbounds，补 Hosts/Tailnet 非密钥配置/ACL/记录开关 |
| 主题、字体、图标、语言、快捷指令 | 原有相关实现 | 保留；新增页面中文文案尚未全部纳入多语言 |
| HTTP 管理调用 | 原有代理选择、测速等 REST 调用 | 新增认证 POST /ios/features，9 个方法白名单，避免重复重试已可能提交的写操作 |
| 核心释放与构建集成 | 原有 FFI 和 14 个旧版补丁 | 迁移到固定核心，注册 engine.shutdown，适配 ABI 13/14 符号，新增补丁 15/16 与测试工作流 |

## 修复的具体问题

1. RPC DTO 的 camelCase 键被 snake_case 编解码策略改写，可能导致参数静默失效或返回解码失败。改用每次请求独立的普通编码器/解码器，保留 MITM 等有显式 CodingKeys 的特殊对象。
2. 扩展重载 config.apply 时把 overlay/options 放到了信封顶层，核心读不到。改入 params，保留显式 overlay/selection 和已有 option，缺少 profile 时使用共享配置路径；不制造无 profile 的 overlay 请求。
3. 新核心有 usage.take/ack/stop，但 Swift 未消费，App 退出后缺少可靠持久统计。新增事务与批次确认；确认失败可重试，写盘失败不确认，跨 UTC 日分别去重，UInt64 批次 ID 用文本保存。
4. 旧核心补丁与本地核心接口、Limits、Tailscale ABI 不一致。已重放迁移；删除误带的 e.txt 编译日志补丁片段。
5. FlClash 本地基准的备份 schema 是 27，Swift 仍限制 26；新增 trust_inbounds 列与保留逻辑，并验证所有 12 表列集合。
6. API 名称 route.check 已不在核心；删除该调用。engine.shutdown 在引擎已有实现但未注册到 RPC，补注册后由 AppCore 使用。
7. Swift 新文件、扩展共用 SQLite 文件、SQLite 链接标志与工作流命令行覆盖项一并接入，防止只新增文件而未加入 target。

## 仍未完全对齐的项目

以下是真实差异或已知验证缺口，不使用空按钮或虚假成功来填补：

| 项目 | 当前限制 | 后续验收/实现目标 |
| --- | --- | --- |
| Flutter 全套仪表盘布局、状态皮肤、网格/流式布局和 Tailnet 视觉样式 | Swift 有自己的卡片与排序，本次仅补功能卡片 | 按具体布局和交互逐项移植；不能认为像素或交互已等价 |
| 历史统计日历、周期切换、长时间数据分页 | 当前为今天和包含今天的 7/30/90 天，读取保留窗口后后台汇总 | 自定义日期导航、分页/SQL 聚合和大型数据压力测试 |
| 订阅 trustInbounds 行为 | 仅保存/备份第 27 版字段；没有开放订阅额外监听器的信任开关 | 对照 sanitizeSubscriptionConfig 与 iOS listener 策略实现并测试 |
| 旧版备份 version 0 | 原有恢复器明确拒绝 | 增加 legacy 列表格式迁移及旧备份样本测试 |
| 最新 Options/HostSettings 高级项 | 内存 watchdog/limit/safetyMargin/reportOnly、mitmTrustedCa、hostCredential 等没有全部独立设置与完整应用链路 | 对照 schema 与现有证书信任/认证流程完成，避免只加字段 |
| 普通扩展消息通道 | 新增白名单接口绕开旧问题，其他请求仍依赖系统 provider message | 真机验证全部既有操作，按结果定位剩余超时、重载和取消行为 |
| 外部配置同步 | 定期 config.general 基线 + 现有事件刷新 | 连续 stateChanged 序列、漏事件/重启/并发修改场景验收 |
| 多语言 | 原项目部分界面已本地化；新增页面当前中文 | 补语言键与完整翻译验收 |
| 第三方模块格式 | 现有解析器支持常见子集；复杂 Stash YAML、附件及核心不支持的动作仍有限制 | 保留跳过原因，补真实模块样本；不宣称兼容所有方言 |

MITM 的 skip-server-cert-verify-hostname、client-source-address、request-body-mock 已在现有解析/存储/合并链路出现，旧 README 把它们全部描述成“解析器未实现”不准确。

## iOS 与核心能力边界

- iOS 普通 App 的进程归属查询与桌面/Android 不同；应用分类可能为空，不能假造 UID/进程路径或声称支持所有按应用分流。
- 桌面托盘、全局快捷键、提权服务/驱动、系统代理等不能直接照搬到 iOS；原项目已有快捷指令和按需连接作为部分 iOS 入口。
- 证书安装与系统完全信任需要系统交互，App 不能替用户静默完成。
- tun.loopback-address 在固定核心对应路径尚不支持回流路由；增加设置字段不等于实现底层能力。
- Tailnet 仅由 VPN 扩展启动和持有身份；VPN 关闭时只保存配置，不在 AppCore 再启动一套 Tailnet。
- 核心 usage 按 15 分钟时段采样；App 每 15 秒收集，不是逐字节实时账单。强制结束扩展仍可能丢失尚未落盘的批次，开启前不能补录。

## 首次提交前的本机验证

| 检查 | 结果 | 能证明的范围 |
| --- | --- | --- |
| 16 个核心补丁依次 check/apply | 通过 | 能在临时副本应用到固定提交，未编译 |
| schema/registry 与 Swift 方法名 | 82 个名称均有引用（81 上游 + 1 扩展注册） | 仅名称覆盖，不是 82 个方法运行通过 |
| HTTP 白名单 | 9 个 Swift/Rust 方法集合一致 | 静态契约一致，未运行 HTTP |
| 生产 SQLite SQL | 通过 | 去重、事务回滚、计数饱和、UInt64 批次和完整性 |
| FlClash 备份 DDL/INSERT | 通过 | schema 27、12 表列名对齐、trustInbounds 往返、SQLite 完整性 |
| Swift tree-sitter 语法检查 | 121 文件无新增解析问题，8 项与原始基线相同 | 不是 swiftc 类型检查或 Xcode 构建 |
| Xcode 工程与 workflow 解析 | 通过 | 新文件分别注册到 App/扩展、格式可解析 |
| 修改的一方 Rust 源码语法解析 | 通过 | 不是 cargo check/test |
| Swift Foundation/SQLite 行为测试 | 已写，未运行 | 本机无 Swift 工具链，交由 macOS CI |
| Rust 定向回归 | 已写，未运行 | 本机无 Rust 工具链，交由 macOS CI |
| iOS archive/签名/安装/真机 | 未执行 | 本机是 Windows，没有 Xcode/iOS SDK |

新增测试见 tools/test_core_features.py、tests/UsageJournalTests.swift、tools/test_usage_sql.py、tools/test_backup_schema.py、tools/verify_core_integration.py 与 .github/workflows/feature-tests.yml。以上是首次提交前的 Windows 检查记录；后续远端验证以对应提交的 GitHub Actions 和 Release 记录为准，历史版本的构建成功不能充当本次修改的构建结果。

## 设备验收顺序

1. macOS 跑 Swift 行为测试和 feature-tests，接着完成 ios-core-check 与 unsigned archive，先处理编译/链接错误。
2. 使用匹配 App Group、App/扩展 Bundle ID 的描述文件签名安装。
3. 验证首次连接、断开、重连、切换 Wi-Fi/蜂窝、IPv4/IPv6、锁屏与按需连接。
4. 验证已有订阅、节点切换、规则/DNS/提供方更新、配置重载与失败恢复，重点检查旧 provider-message 操作。
5. 验证 Tailnet 设备登录、管理员批准、出口节点、Headscale、LAN 重叠网段和 VPN 重启后的身份保持。
6. 产生可核对流量，关闭 App、跨日、断网、停止 VPN、模拟确认失败后检查去重与 CSV；对高数量域名进行内存压力测试。
7. 对本地基准 FlClash 导出/导入双向测试，覆盖旧 26/新 27 数据库、Hosts、Tailnet 非密钥字段与仅恢复配置策略。

本报告是对照本地版本的源码核对与可执行检查记录，保留未完成项，不能替代完整产品验收。
