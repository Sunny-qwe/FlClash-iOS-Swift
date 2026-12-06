# 完整 App 导航验证：边界、真实入口与独立执行路线

## 当前结论

完整 App 的导航验证应当在 Apple Silicon macOS + Xcode + iOS Simulator 上运行生产 `ConcordiOSApp`，不能以抽取 SwiftUI 页面、导航 stub、示例 Core 或 device framework 链接到 Simulator 代替。此文及新增设施的本地验证环境是 Linux/iSH，没有 Xcode/Swift SDK；**尚未验证 SDK 编译、Simulator 启动、实际 UI 或黑线修复，绝不宣称 UI/黑线 PASS**。

源码存在真实的 VPN-off 应用内 Core：`AppCore.ensureStarted()` 在没有活动配置时写入 `MinimalConfig.yaml`，随后执行 `core.init → config.apply → engine.start`。`ConcordClient` 默认 `.live`，示例模式仅为显式选择。导航 smoke 不需要启动 VPN，也不应调用任何 VPN 开关。

## 既有设施的不足与阻塞门槛

- `.github/workflows/ios.yml` 固定 upstream `Vialibrex/concord@9c417da522cd7931714fc1e86205816c9cd49002`，顺序应用 `patches/*.patch`；实际构建命令使用 `aarch64-apple-ios`。
- `tools/build-tsnet-ios.sh` 固定 `iphoneos`、`arm64-apple-ios`，不能作为 Simulator 产物。
- patch 13 的 `crates/tsnet/build.rs` 只匹配 `aarch64-apple-ios`。独立设施只在隔离 upstream 副本将此 gate 扩展到 `aarch64-apple-ios-sim`，保留完整业务实现，记录 diff；不改仓库补丁或生产逻辑。
- 生产 pbxproj 的 FFI 库路径和 framework 为 device 路径。只在工程副本更换为 Simulator 库，保留生产 Swift/资源逐字不变，移除副本中不在本 smoke 范围内的 PacketTunnel target/embed/dependency；不会证明 NE/VPN 可在 Simulator 工作。
- 既有 `test_navigation_chrome_render.py` / dock render 是局部渲染 fixture，并非整个 App 导航证据。
- 必须验证 Go archive 的 Mach-O platform、CTS ABI，Core framework 的 `IOSSIMULATOR` load command、导出符号、FFI archive、App 实际加载 framework、App Group 和真实 Core 成功启动；任何门槛失败均 **BLOCKED**，不得自动切换假实现。

## 11 个进阶配置真实入口

路径共同前缀：App → 底部「工具」→「进阶配置」。HTTPS 解密是开关，不是第 12 个 push 入口，不得为测导航而启用。

| ID | 入口 | 真实目的页面 | 目标页确认与无提交 trailing 操作 |
|---|---|---|---|
| A01 | 网络 | `NetworkSettingsView` / `.advancedNetwork` | MTU；打开 MTU 输入后取消，不改值 |
| A02 | DNS | `DnsSettingsView` / `.advancedDns` | `dns.addOverride` → `dns.addSheet` → `dns.closeAddSheet` |
| A03 | 附加规则 | `AddedRulesView` / `.advancedRules` | 添加规则 → 当前 `AddedRuleVideoFormSheet` → 关闭，不保存 |
| A04 | 脚本 | `ScriptsView` / `.advancedScripts` | 添加脚本 → 通过URL导入原生 alert → 取消 |
| A05 | 代理 | `CustomProxiesView` / `.advancedProxies` | `proxies.add` → 添加 → 添加代理 → 关闭，不保存 |
| A06 | 规则集 | `ProvidersView`（在 SettingsView.swift）/ `.advancedProviders` | 添加规则集 → 通过URL导入 sheet → 关闭 |
| A07 | 筛选 | `FiltersView` / `.advancedFilters` | 添加筛选 → 标题“添加”的表单 → 取消；全新安装会自动安装上游默认筛选，不能硬断言为空 |
| A08 | 图标集 | `IconSetsView` / `.iconSets` | 添加 → 通过URL导入 sheet → 取消 |
| A09 | 模块 | `MitmModulesView` / 直接 NavigationLink | 导入模块 → 通过URL导入自绘 dialog → 取消；不是原生 alert |
| A10 | 主机名 | `MitmHostnameEditorView` / 直接 NavigationLink | 添加菜单 → 添加自绘 dialog → 点击遮罩取消；源码没有“取消”按钮，不能假造 |
| A11 | 选项 | `MitmOptionsView` / 直接 NavigationLink | 等待证书/信任检查后的真实内容；不生成/安装/导出证书，不切换 MITM 设置；此页没有必须存在的 trailing 按钮，不造一个 |

每一项：确认父页 → push → 确认标题及独有内容 → 系统截图/颜色采样 → 执行存在的无提交 trailing 操作并取消 → 真实返回 → 确认进阶配置 → 再次 push/截图/返回。末尾从 hub 返回工具页，确认底部工具按钮可点。不能仅凭存在同名静态文字就认定 push 成功。

## 4 个新建自定义配置真实入口

路径：App →「配置」→ 添加配置（空列表为正文按钮，不保证有 `profiles.add` ID）→ `profiles.addMenu.custom`「自定义」→ 生产 `customStore.addProfile(name: "未命名")` → `CustomProfileView(profileID:isNew:true)`。

| ID | 入口 | 真实目的页面 | 确认/取消路线 |
|---|---|---|---|
| C01 | 规则 | `CustomRulesView` | 规则页及 `customRules.pageBar`；添加规则 → 表单取消；不提交 |
| C02 | 外部资源 | `CustomProvidersView` | 外部资源页及 `customProviders.pageBar`；添加代理提供方 → 取消；不保存 |
| C03 | DNS | `CustomProfileDnsView` | `profileDns.addSetting` → `profileDns.addSheet` → `profileDns.closeAddSheet` |
| C04 | 更多 | `CustomProfileMoreView` | “更多”及拨号代理/NTP/域名嗅探；无 trailing 按钮时只读，不造按钮；可进入拨号代理再返回 |

四个子页都必须返回同一新配置编辑器，确认未出现“配置不存在”。不可把进入子页触发的 `onDisappear` 当作退出新配置而删除草稿。最后才点击编辑器根返回：未改动草稿按生产 PopGuard 丢弃。测试只允许在新建专用 Simulator 的容器中创建该草稿，不读取/写入真机、既有 Simulator 或用户配置。**“无数据写入”指不提交编辑、不改变用户数据；生产首次启动/默认安装/新增临时草稿/日志必然会写专用临时容器，不能承诺文件系统零写入。**

## AX、暗色、取消手势与视觉证据

- 生产当前使用 page-owned chrome；不能假设 `navigationBars["网络"]` 存在，不能用 fixture 的 `push-proxies`、`chrome-state` 等标识。
- `UpstreamBackButton` 的图像不保证 AX 名字为“返回”；测试优先真实“返回”按钮，否则限定顶部左侧 44pt 可点按钮，失败就保存 AX tree，不添加生产 ID 或硬点不存在控件。
- SwiftUI 组合行 AX label 可能合并标题和值；应选择含入口名称的可点 Button，同时用目标页独有 marker 和返回后的父页 marker 交叉确认。滚动只为找真实入口，次数有上限。
- 使用专用模拟器 `simctl ui <udid> appearance light/dark`。ThemeStore 默认 `.system`；如 App 主题锁定则应通过真实主题页设“系统”，不能只传无人读取的 `--dark`。
- 最少 light/dark 各跑 11+4；每页首次进入、取消表单、返回、再次进入截图。整轮 `simctl io recordVideo` 必须在测试前启动、测试结束发送 SIGINT 收尾。
- 取消返回手势是另一层验收：只有生产真实安装的手势可测，不额外包 `FullScreenDragBack`。三个 MITM 直接链接确实安装该 modifier；其距离/速度阈值约为 `translation + velocity*0.35 >= width*0.4665`。短拖后停住才能可靠取消；仅标题仍在不证明手势被识别。未实现/未识别应如实单列，不能伪报已覆盖。
- 截图留存原始系统 PNG；采样顶部与正文同一边缘背景 ROI 并记录色值/方差，不把正文卡片、状态栏文字、黑色纯黑主题或合法分割线误判为黑线。颜色差和视频是待审阅证据，不自动等于视觉 PASS。

## 独立设施与阶段命令

新增文件只使用 `FullAppNavigation` / `full_app_navigation` 前缀：Python runner、Swift UITest、独立构建/工程生成辅助文件。命令无需改 CI：

```sh
# 任意 Python 3 主机：只校验源清单/设施，不调用 Xcode
python3 tools/test_full_app_navigation.py --source-only

# Apple Silicon macOS：先安装 Xcode + Simulator runtime、Ruby xcodeproj gem、
# upstream 所需固定 Rust toolchain、Go 1.27.3、cmake/ninja/libclang。
gem install xcodeproj --no-document
python3 tools/test_full_app_navigation.py --stage core --artifacts-dir build/full-app-navigation
python3 tools/test_full_app_navigation.py --stage build --artifacts-dir build/full-app-navigation
python3 tools/test_full_app_navigation.py --stage test --artifacts-dir build/full-app-navigation
# 一次执行全部；独立 scratch、副本、模拟器和产物均位于上述 artifacts 目录
python3 tools/test_full_app_navigation.py --stage all --artifacts-dir build/full-app-navigation
```

runner 必须在 manifest 中逐阶段记录真实命令、hash、状态、日志、平台校验、截图/视频/xcresult。只有真实执行测试成功才能标 `UI_SMOKE_COMPLETED_VISUAL_REVIEW_REQUIRED`；源码检查只能标 `SOURCE_ONLY`。任一外部工具、SDK、ABI、AppGroup、Core、AX、测试步骤未满足则 `BLOCKED` 并非 PASS。完整 App 可启动与用户报告的黑线是否修复是两个结论；此设施不自动宣判黑线修复。

## 本次已实现设施与本地实测结果

新增文件（均不改生产、旧测试、原 pbxproj 或 CI）：

- `tools/test_full_app_navigation.py`：分阶段 `core/build/test/all`；固定 SHA/补丁/CA；真实 Go c-archive、Rust Core cdylib、真实 FFI；逐个 Mach-O object 校验 arm64 **且** LC_BUILD_VERSION=IOSSIMULATOR(7)，拒绝 device(2) 和无法证明平台的 legacy iPhoneOS 记录；隔离产物 hash；原样 App 源码复制；真实 AppGroup/Core 启动报告门槛；临时模拟器 light/dark XCTest、系统录像、附件导出及逐入口 RGB 样本完整性校验。
- `tools/full_app_navigation_project.rb`：使用 xcodeproj gem 打开生产工程副本，保留原 App 的全部 sources/resources/frameworks；仅副本移除 extension target/embed/dependency，加入真正 `bundle.ui-testing` target 和 shared scheme，保留 AppGroup entitlement。需要 `gem install xcodeproj --no-document`。
- `tools/fixture/FullAppNavigationUITests.swift`：真实 `XCUIApplication(bundleIdentifier: "com.lumen.ios")`，全部 11+4 入口每项进入两次、真实返回、存在的真实按钮展开/取消，记录系统 PNG/AX tree/像素 ROI。无 `@main`、无 SwiftUI 页面构造、无 mock、无保存/导入/激活/VPN 点击。没有实现或声称取消返回手势验收；本 smoke 的“取消”是实际表单/dialog 取消。
- `tools/fixture/FullAppNavigationContractTests.py`：8 项本地 source/设施契约，包含同为 arm64 的 device slice 拒绝、混入 device object 的 archive 拒绝、legacy 平台拒绝。

实际执行：

```sh
python3 tools/test_full_app_navigation.py --source-only --artifacts-dir build/full-app-navigation-source
python3 tools/fixture/FullAppNavigationContractTests.py
python3 -m py_compile tools/test_full_app_navigation.py tools/fixture/FullAppNavigationContractTests.py
ruby -c tools/full_app_navigation_project.rb
```

结果：源清单为 8 enum + 3 直接链接 + 4 新配置入口；8 项设施契约通过；Python 编译语法检查、Ruby 语法检查通过。另在 Linux 的一次隔离生产工程副本实际运行 Ruby generator 并以 xcodeproj 重读，得到 `ConcordiOS(application,117 sources,0 dependencies)` 与 `FullAppNavigationUITests(bundle.ui-testing,1 source,1 app dependency)`。这只证明工程文件生成/解析，不证明 Xcode 能编译。

负向门槛实测：

```sh
python3 tools/test_full_app_navigation.py --stage test --artifacts-dir build/full-app-navigation-linux-blocked
# exit 2；manifest.status=BLOCKED
# Real run requires Apple Silicon macOS, Xcode and Simulator
```

**未执行 Swift SDK 编译、真实 Go/Rust Simulator 构建、Core Simulator 运行、XCTest 或黑线验收。** 云端第一次运行仍可能在 Go 对 Simulator 的平台元数据、BoringSSL/SDK、签名/AppGroup、真实 Core 初始化或 AX 行为处 BLOCKED；设施不会改生产 Swift、隐藏链接错误或切换假 Core 规避这些阻塞。构建成功也不会标 UI PASS。

底层关键命令由 runner 逐条写入 manifest/日志，核心形式如下（`CC` 为其生成的 `xcrun --sdk iphonesimulator clang --target=arm64-apple-ios17.0-simulator -isysroot ...` 包装器；不是 device clang）：

```sh
CGO_ENABLED=1 GOOS=ios GOARCH=arm64 GOTOOLCHAIN=local CC="$SIM_CLANG" \
  go build -buildmode=c-archive -trimpath -buildvcs=false -tags "$OMIT_TAGS" \
  -ldflags '-s -w -buildid=' -o "$OUT/core/tsnet/libconcord_tsnet.a" .
# 在固定 SHA 且应用完整补丁的隔离 upstream 中；设置 CONCORD_TSNET_LIB_DIR、
# SDKROOT、BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios_sim、sim linker 和 iossim compiler-rt：
cargo build --release --target aarch64-apple-ios-sim -p concord-ios
# 在真实薄转发 FFI 的副本中：
cargo build --release --target aarch64-apple-ios-sim
xcodebuild -project "$OUT/project/ConcordiOS.xcodeproj" -scheme FullAppNavigation \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$OUT/DerivedData" ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build-for-testing
xcodebuild test-without-building -xctestrun "$GENERATED_XCTESTRUN" \
  -destination "platform=iOS Simulator,id=$DEDICATED_UDID" \
  -resultBundlePath "$OUT/light/FullAppNavigation.xcresult" \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -only-testing:FullAppNavigationUITests/FullAppNavigationUITests/testFullAppNavigation
```

正常 smoke 完成状态为 `UI_SMOKE_COMPLETED_VISUAL_REVIEW_REQUIRED`；每个主题包含完整 xcresult、系统 screen.mov、所有步骤 PNG/AX/JSON 附件和 `background-samples.json`。应人工审阅视频及颜色样本，再与同设备/同系统上的旧版本真实 App 对照；不得以单帧样本差小于阈值代替 push 过程黑线验收。

## 冻结候选、native 二级风险及 CI 接线说明

父线程报告的生产候选：`a102337410aad62cb7acd7b6dd9d153bfbabd524`，分支 `fix/ios-ui-chrome-profile-repair`，main 未改；这些新增 FullApp 设施不在该生产发布中。子代理当前 Git HEAD 仍为原 snapshot `bcbc9fd281c79535b4135b344505bc2be55a48e5`（生产修补作为工作区文件可见），因此不伪称本地 HEAD 已等于候选；runner 会同时记录实际 `source_head`、报告的候选和全部生产文件 SHA-256。云端可加 `--expected-source-revision a102337410aad62cb7acd7b6dd9d153bfbabd524`，来源不符直接 BLOCKED。若设施随后单独提交导致 HEAD 改变，请传实际设施提交 SHA，并以 manifest 中生产源码 hash 追溯，不能乱填旧 HEAD。

hidden 一级页面 → native 二级页面风险：

1. `NetworkSettingsView` → 路由地址 → `NetworkRouteListPage` 仍用 `upstreamNavBar`。本次 XCTest 增加真实进入、可见 native navigation bar、添加菜单/原生输入取消、真实返回检查，截图 `native-network-route-list`。不改生产 `.visible`。
2. `IconSetsView` → 点击空态“暂无图标集”（本身是真实预览 Button）→ `IconSetPreviewView`，默认标题“预览：默认”。本次 XCTest 增加真实 native bar 恢复、搜索按钮开/关、真实返回检查，截图 `native-iconset-preview`。不改生产 `.visible`。
3. `ProvidersView` → `ProviderDetailView`：`openProviderPreview` 明确以 `TunnelManager.shared.isRunning || client.mode == .sample` gate 该路径；**live + VPN-off 的本 smoke 无法进入它**。仅写入规则集 fixture 也不能绕过此 gate。应列为 NOT_COVERED/BLOCKED（需真机真实运行隧道另测），不能开 VPN、改 gate、切 sample 或注入假详情制造“完整覆盖”。本 smoke 仍覆盖规则集首级真实按钮及 URL sheet。

CI 前置：Apple Silicon macOS（不要 Intel runner）；选中完整 Xcode，安装兼容 >=iOS17 iPhone Simulator runtime，Xcode 内 `libclang_rt.iossim.a`/libclang；Python >=3.9、Ruby+`xcodeproj`、git/curl/ripgrep/cmake/ninja、rustup/cargo。Go 必须与固定 upstream `crates/tsnet/go/go.mod` 的 `toolchain` 逐字匹配（既有 CI 安装 1.27.3）；Rust 工具链遵循固定 upstream 的 `rust-toolchain.toml`，runner 在该目录执行 `rustup target add aarch64-apple-ios-sim`，不擅自改 pinned toolchain。网络需能访问 GitHub、Rust/Go modules、curl.se、生产 GeoSeed 下载地址；不需要开发者证书/发布凭证，副本 Simulator App 使用 ad-hoc 签名并保留 AppGroup。AppGroup 或签名无效就 BLOCKED。

云端独立完整命令：

```sh
# checkout 生产候选并叠放这5个独立设施文件后，在仓库根运行：
gem install xcodeproj --no-document
python3 tools/test_full_app_navigation.py --stage all \
  --expected-source-revision a102337410aad62cb7acd7b6dd9d153bfbabd524 \
  --artifacts-dir "$RUNNER_TEMP/full-app-navigation"
```

可选 `--runtime com.apple.CoreSimulator.SimRuntime.iOS-...`、`--device-type com.apple.CoreSimulator.SimDeviceType.iPhone-...` 指定实际已安装组合；从不使用 `booted` 或用户现有 UDID。每次必须为新证据目录，现有 xcresult 会拒绝覆盖。默认结束删除本次创建的专用模拟器；`--keep-simulator` 只保留该专用实例，供诊断。产物应 always 上传整个 `$RUNNER_TEMP/full-app-navigation` 中日志、`manifest*.json`、core来源戳/diff、build.json、xcresult、screen.mov、attachments、background-samples；Core/DerivedData 很大，可按需要单独留存但不要丢失败日志。

## 父线程集成复核（2026-12-06）

- 独立只读审查确认初版 archive gate 会略过未知或 fat Mach-O 成员；它不是当前真实产物已错误的证据，但不能据此证明“所有对象均为 Simulator”。父线程已将 gate 加严：仅跳过精确白名单符号/文件名索引；逐成员检查长度、BSD 名称、padding、完整消费；其余成员必须是支持的 thin Mach-O64。fat、bitcode、未知对象一律 BLOCKED，不篡改平台标记。还补齐 Mach-O 命令表、LC_BUILD_VERSION 和工具表边界检查。
- 原8项契约保留，新增15项正负例（fat 内 device、未知/bitcode、截断/缺padding、BSD 名称、合法元数据与伪装前缀、短命令/工具表越界），**23项纯Python设施契约实际通过**。仍不是SDK构建或UI通过。
- 在既有 `ios.yml` 增加可选 `full_app_only` 输入和独立 `full-app-navigation` job，避免新增仅在分支的 workflow 无法 dispatch。为 true 时旧组件诊断和unsigned-IPA均跳过，signed因依赖unsigned而跳过；不会重建IPA或使用发行凭据。
- 先比较当前 HEAD 与冻结生产候选 a102337 的 App、PacketTunnel、整个 xcodeproj、Rust、patches、build-tsnet-ios.sh Git blob 清单。来源一致才进入固定Go、真实Simulator Core、完整App编译和真实light/dark UI三个阶段；`--expected-source-revision`传实际设施提交 `$GITHUB_SHA`，不冒称其等于a102337。
- 本地逐文件核对相对真实a102337源码ZIP，只有这5份新增设施和workflow共6条路径有差异；**生产文件和旧测试逐字不变**。main不动。新设施提交不是新的IPA身份，已交付包继续以a102337和原SHA为准。
- 使用实际已有 `macos-latest` 调度标签（先前真实日志为macos-26-arm64），且通过 `uname -m == arm64`强门槛拒绝Intel。始终上传manifest、所有阶段日志、provenance、Core来源diff、xcresult/视频/系统附件；不以source-only、缺采样或BLOCKED假装视觉通过。

## 扩展全页面候选的验证合同（不覆盖上述历史）

- a102337 是已经交付的旧生产候选；全页面共享修补是后续候选，不能把设施提交或工作区源码冒充旧 IPA 的内容。`production_candidate` 必须是实际40位生产提交；CI仍对完整生产树逐字比较。运行器记录输入候选及实际设施 HEAD，不硬编码旧 SHA。
- e7243e4 的真实 Go/Rust/FFI 和完整 App/UI target 已成功编译，但 post-build verifier只看 Xcode Debug stub 而误判 Core未链接。隔离工程设 `ENABLE_DEBUG_DYLIB=NO` 并保留真实 executable 的严格直接Core依赖检查；原23契约不变，新增5项负例。7794384第二次运行也失败，须以该次真实日志另行定位，不沿用第一次原因。
- 扩展 fixture 保留11+4每条两轮，增加Tools可达native根页、路由地址/排除路由地址、默认图标预览、配置DNS/更多的native子页、脚本dirty取消和主机名无效编辑取消/丢弃/重进。仅在新建可销毁 Simulator/容器执行，不保存脚本/有效主机名、不启VPN/CA/导入、不切sample造覆盖。
- `full_app_navigation_evidence.py` 检查扩展checkpoint、两轮enter/back/settled-post-back、真实ROI与时间戳，缺项/重复不能由旧 completion marker掩盖。Tools不可见项与ProviderDetail live+VPN-off仍必须明确BLOCKED，记录逐路原因。
- 取消拖动只在held窗口内完成系统截图、标题纹理实际移动、释放后同页控件和位置恢复都成立时记 `OBSERVED_CANCEL_RETURN`；无真实运动/截图排队/标题不可判定均BLOCKED。自定义content-offset+dismiss不等于原生percent-driven pop。汇总保留 `native_percent_driven_pop_verified:false`、`black_line_fix_verified:false` 和 `visual_acceptance:REVIEW_REQUIRED`。
- 每主题保留 `coverage-summary.json`、系统PNG/AX/JSON、xcresult与compositor视频。逐路smoke完成不等于所有页面/有数据详情/主题修改/VPN/真机黑线通过；背景均值不是动画黑线检测器。必须审阅实际中间帧，并列明未覆盖项。

## bc37b30 首次完整 App 运行及设施重跑

run47643348742 / job146062526399 的真实 Go/Rust/FFI、App/UI target SDK build、实际可执行文件权限、AppGroup容器和预启动Core门禁已通过；之后light在首次“工具”按钮查找超时，零导航checkpoint，dark未执行。artifact15985104233 (87,063,488 bytes；SHA-256 `7b16f474ea378616904d67a070f5ee8d2ce93a22854b4f37de9ba81331b0c5a2`) 的失败截图为正常中文仪表盘，无欢迎页/权限框；真实AX第211行已有屏内“工具”Button。原查询先遍历整个App的buttons并逐一解析hittability，屏外tab页也在AX中；log记录大量无关元素查找耗尽等待窗口。只将 `button()` 改为先按identifier/exact label/可选contains过滤AX query，再对命中元素保留原 `exists && isHittable`；不猜坐标、不延长时间、不改生产或添加hook。截图是teardown时刻，不能提前证明超时瞬间hittability或修补有效，必须真实重跑。

13项纯Python逐路证据契约保留原8项并收紧：所有原有弹窗/取消、pre-back及更多native子页不可缺；中途截图必须与最终取消记录是同一触摸、capture/AX worker已完成且时间线真实一致；完成拖返须有明确post-back或BLOCKED+按钮fallback。仍不将内容偏移视作native percent-driven pop，不以终态回到原页当手势成功。

生产候选冻结为 `bc37b30772ff2488e00228f12902f61abf280f0e`；设施提交只重跑验证，不改该IPA或以新设施SHA冒充新包。预启动boot报告成功不证明setup重启后的Core持续运行；失败首屏“未运行”及屏外 `IPC failed` 另作未决背景，证据不足以把它定为此次按钮查询超时根因，也未因此修改生产Core。

