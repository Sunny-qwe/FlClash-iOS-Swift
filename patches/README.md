# Concord iOS 补丁

本目录全部 14 个补丁针对 concord-net/concord 的固定提交：

    597a1daa411e65fbe7f4f1d2610ea8c276a20956

来源为本次提供的本地 concord 仓库；它不是对远端最新分支的承诺。两个 iOS 构建工作流必须使用同一提交。按文件名排序应用，后面的补丁可能依赖前面的结果。

| 顺序 | 内容 |
| --- | --- |
| 01-bins-ios | 上游 bins/ios 之上：cdylib、MITM+script 开（官方 iOS profile 为 mitm 关）、tun.channel 能力、socketpair bridge 与 C 头文件；小内存 limits 保持官方 iOS profile |
| 02-packet-channel | 将 NetworkExtension IP 包送入核心的生产 packet channel |
| 04-nix-ios-fix | vendored nix 的 iOS 兼容与工作区注册 |
| 05-rquickjs-ios-fix | iOS 生成 QuickJS 绑定 |
| 07-sock-cloexec-ios-fix | Apple socketpair 标志兼容 |
| 08-quic-ipv4-fallback | QUIC DNS 按握手结果尝试多个地址 |
| 09-ios-resident-memory | Mach task_info 读取 iOS RSS |
| 10-controller-services-route | GET /services 使用核心固定节点服务探测 |
| 11-zombie-lock-timeout | config.general 最长等待 5 秒，超时返回核心错误 |
| 12-ios-mitm-budget | 在新版 Limits::ios_defaults 中设置 iOS MITM 预算及回归测试 |
| 13-tsnet-ios-static | iOS 静态链接 Tailscale，ABI 13，14 个 CTS 符号 |
| 14-memory-release | 注册 engine.shutdown 并在 release_memory 时清理 DNS 缓存 |
| 15-ios-host-features | 受认证的 iOS 本机管理接口及参数验证测试 |
| 16-ios-local-prefixes | 使用 NativePlatform 查询本机地址/前缀并刷新网络缓存 |

03/06 已被上游吸收（hosted/created 设备拆分），删除。11 保留原文件名，但已使用当前核心的有界读取实现；不再应用旧版本的大范围锁修改。12 在新版 Limits 结构内增加独立的 iOS 默认预算，不覆盖其他平台默认值。16 保留 iOS 的网络保护、进程查询和系统 DNS 行为。

## 重放检查

在 Swift 项目目录运行，传入原始核心仓库路径：

    python tools/verify_core_integration.py --upstream ../concord

该脚本创建临时副本，检出固定提交，逐个 git apply --check 后应用补丁；核对 schema/registry、Swift 方法名引用、HTTP 白名单、Cargo 清单及 Tailscale 静态链接符号，不修改传入的核心仓库。

macOS/Linux 手动应用：

    git clone https://github.com/concord-net/concord.git upstream
    git -C upstream checkout --detach 597a1daa411e65fbe7f4f1d2610ea8c276a20956
    cd upstream
    for patch in ../patches/*.patch; do git apply --check "$patch" && git apply "$patch" || exit 1; done

不要再次对已应用过补丁的目录执行此循环。建议直接使用工作流的全新检出。

## 构建约束

核心 rust-toolchain.toml 固定 Rust 1.100.0；crates/tsnet/go/go.mod 指定 Go 1.27.3。工作流先调用 tools/build-tsnet-ios.sh 构建 libconcord_tsnet.a，并检查 cts_abi_version、cts_rx_ring_layout、cts_start、cts_rx_ring_acquire、cts_rx_ring_release、cts_rx_space、cts_send、cts_query_dns、cts_control、cts_serve_peerapi、cts_conn_ready、cts_runtime_bytes、cts_link_changed 和 cts_stop。

实际符号名以 build-tsnet-ios.sh 和固定版本 cts.h 为准。需要 iOS SDK、相应 Rust target、QuickJS bindgen 的 iOS sysroot，以及 Xcode 链接阶段的 SQLite3 和 Apple frameworks。

## 新增本机接口

POST /ios/features 复用控制器现有 Bearer 校验，仅 iOS 编译，要求当前监听设置为 127.0.0.1:9090 且 secret 非空。请求为 {method, params}；响应使用 JSON-RPC 风格的 result/error 信封。

白名单为 config.general、config.patch、core.stats、ruleSet.inspect、mesh.status、mesh.login、mesh.logout、mesh.setExitNode、mesh.ping。流订阅继续由扩展持有，App 不能通过此接口消费 usage.take/ack/stop，避免与扩展收集器争抢同一批次。

本次已完成 14 个补丁重放和静态核对；没有执行 Rust 编译、iOS 链接或真机测试。CI 中新增的定向 Rust 测试也尚未在本次会话执行。
