# FlClash iOS Swift

基于 Concord 核心、参照 FlClash 实现的 SwiftUI iOS 客户端。主 App 负责配置和界面，PacketTunnel 扩展负责 VPN 数据面；VPN 关闭时，AppCore 提供配置校验、节点检测等离线管理能力。

当前功能差异与验证边界见 [功能核对报告](docs/FEATURE_PARITY.md)。构建结果以对应提交的 GitHub Actions 和 Release 记录为准；CI 编译成功不等于签名安装和 iPhone 真机验收，也不代表已与 FlClash 完全等价或没有 bug。

## 对照版本

| 项目 | 本次对照的本地提交 |
| --- | --- |
| Sunny-qwe/FlClash-iOS-Swift | 修改前 2ec983317986905856cd73522ee3ca89d2f2c81d |
| concord-net/concord | 3eb1c48768551095ed85057169bfd1ab760c0261 |
| concord-net/FlClash | dc3f620159197a3bfeb99f6d70185266d314de42（v0.9.6，备份数据库 27） |

核心固定到上述提交，16 个 iOS 补丁按文件名顺序应用。修改核心版本时需要同时重放补丁、核对协议和重建 Tailscale 静态库；不要只改工作流中的提交号。说明见 [patches/README.md](patches/README.md)。

## 功能

原项目已有订阅导入、二维码与分享链接、自定义配置和节点、代理组、测速、规则与提供方、DNS/Hosts、嗅探和 NTP、MITM/模块/脚本/证书/HTTP 抓包、实时连接和日志、主题、备份/WebDAV、按需连接和快捷指令等能力。这些功能的源码存在不等于全部运行场景已经验证。

本次补充和修复：

- Tailnet：配置、登录链接、退出、网络与设备状态、出口节点、Ping、流量计数，随 VPN 核心运行。
- 持久流量统计：扩展每 15 秒收集核心 usage 批次，先持久化再确认；按 UTC 日存 SQLite，保留 90 天，支持时间范围、搜索、直连/代理筛选、分类排行和 CSV 分享。
- 仪表盘增加今日核心流量和可选 Tailnet 卡片；工具页增加 Tailnet、流量统计、局域网访问控制和核心诊断入口。
- 局域网绑定地址与允许/拒绝 CIDR；详细内存诊断与规则集格式检查。
- 备份数据库升级到 27，保留 trustInbounds 元数据，补充 Hosts、Tailnet 非密钥配置、局域网 ACL 和统计开关。
- 修正 JSON-RPC camelCase 编解码、DNS 类型参数、配置重载参数层级、选择记忆、外部状态同步、路由变化后的探测失效与核心释放。
- 迁移 iOS 核心补丁，适配 Tailscale ABI 13 的 14 个符号，补充 iOS 本机网络前缀查询和受认证的本地功能接口。

## 通信与文件

主 App 与扩展通过 App Group 共享配置与快照。流式接口使用扩展保存的快照；普通请求使用系统扩展消息，部分管理接口使用本机控制器 127.0.0.1:9090 的 Bearer 认证接口。新增 HTTP 接口只在 iOS、固定回环监听地址且密钥非空时启用，使用显式方法白名单。

JSON-RPC DTO 的键遵循核心 schema/api.json 的 camelCase。配置 overlay、YAML 以及部分 MITM 返回对象使用各自定义的 kebab-case 键，不能整体套用 snake_case 策略。

关键新增文件：

| 文件 | 用途 |
| --- | --- |
| ConcordiOS/Models/CoreFeatures.swift | Tailnet、局域网控制、统计读取、管理调用 |
| ConcordiOS/Models/UsageJournal.swift | App/扩展共用的 SQLite 统计和批次确认 |
| ConcordiOS/Views/CoreFeaturesView.swift | 新页面、统计图表、CSV 与仪表盘卡片 |
| PacketTunnel/PacketTunnelProvider.swift | 数据面、流订阅、统计收集和停止时排空 |
| ConcordiOS/Models/FlClashBackup.swift | FlClash v1 ZIP/SQLite 备份兼容 |

mesh.json 保存 Tailnet 配置，usage-settings.json 保存记录开关，usage/*.sqlite 保存统计，inbound-access.json 保存局域网访问控制，selections.json 保存各配置的节点选择。Tailnet 的 Auth Key 目前保存在 App Group 配置文件；FlClash v1 备份不导出该字段，恢复时保留设备原有的 key。

## 构建与验证

需要 macOS、Xcode/iOS SDK，以及核心固定版本要求的 Rust 和 Go 工具链。项目工作流会构建 Tailscale archive、ConcordCore.framework、FFI wrapper，再归档 App 与扩展：

- .github/workflows/ios.yml：未签名/签名归档。
- .github/workflows/ios-core-check.yml：完整 iOS 核心集成构建。
- .github/workflows/feature-tests.yml：Swift 行为、备份/统计 SQL、补丁重放与 Rust 定向回归。

签名设置见 [SIGNING.md](SIGNING.md)。Bundle ID、扩展 ID、App Group 和描述文件必须互相匹配；签名材料通过工作流 Secrets 配置。

Windows 可以执行的检查（Python 3.11+）：

    python tools/verify_core_integration.py --upstream ../concord
    python tools/test_usage_sql.py
    python tools/test_backup_schema.py --flclash ../FlClash

macOS 还需要执行：

    python3 tools/test_core_features.py
    python3 tools/test_unified_delay.py

补丁可应用、协议名称有引用、SQL 测试通过，都不能替代 Swift/Rust 编译、完整 archive 和真机数据面测试。实际已执行与未执行项目见功能核对报告。
