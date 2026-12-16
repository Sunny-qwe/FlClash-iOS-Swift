# concord-ios-ffi

供 Swift 链接的 Rust staticlib 薄封装。src/lib.rs 声明并转发 Concord iOS 核心入口；真正的核心实现来自应用 patches/ 后构建的 ConcordCore.framework，本 crate 本身不再引入另一份核心依赖。

PacketTunnel 和主 App 的 AppCore 都链接该封装。VPN 数据面仅运行在 PacketTunnel；主 App 的核心用于 VPN 关闭时的校验、探测等操作。

先按仓库根目录的工作流构建 Tailscale archive 和 ConcordCore.framework，再构建封装：

    cargo build --release --target aarch64-apple-ios

产物为 target/aarch64-apple-ios/release/libconcord_ios_ffi.a。这一步单独成功不证明核心已正确链接，必须完成 Xcode archive。完整补丁列表、固定版本和验证命令见 ../../patches/README.md。

本次 Windows 环境没有执行 Rust/iOS 构建或真机测试。
