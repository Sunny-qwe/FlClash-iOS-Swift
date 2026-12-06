# 导航顶部动态验证设施（首版冻结，待 macOS runtime）

## 父线程可直接接入的命令

```sh
# Linux/无 Xcode 仅做提取检查：不代表渲染通过
python3 tools/test_navigation_chrome_render.py --source-only --artifacts-dir build/navigation-chrome-source

# macOS / Xcode / installed Simulator：真正 xcodebuild test，缺 xcrun 必须失败
python3 tools/test_navigation_chrome_render.py --verify-regression --artifacts-dir build/navigation-chrome-render
```

默认 OLD 基线为隔离仓库初始提交 `bcbc9fd281c79535b4135b344505bc2be55a48e5`，它是远程 `73df082` 精确 local snapshot；DesignSystem.swift SHA256 `b9c22129c9fc3f3a3bf36f6b35731b29395033e41006c11573f515c159ce2a0e`。候选读取运行时工作树；不需要 commit、不需要 Rust/VPN，不改生产 pbxproj/CI。

预定输出 `manifest.json`（source-only/runtime 分开）、`comparison.json`（OLD_A/FIXED/OLD_B）、每轮 `*.xcresult`、`xcodebuild.log`、`screen.mov`、`evidence/`（每帧 JSON、导航边缘 PNG、原始截图）。

实现契约：真正提取 NavBarAppearance、NavigationChromeModifier、NavigationChromeResolver、OpaqueNavBarBackgroundModifier、UpstreamNavBarModifier、UpstreamBackButton 及生产主题完整 ThemeStore 和依赖；不写导航 stub。公开 View 扩展按方法提取。新候选的导航辅助类型请嵌套在现有声明中，或使用 `--extra-declaration '声明精确签名'`；未声明依赖会真实编译失败，绝不 fallback 到假实现。

真实无注入 push/pop loop 和明确标记的可控 UINavigationItem appearance 替换注入分开记录。后者只证明生命周期处理能力，不能冒充用户录像中系统 race 已复现。结构逐帧含全部 4 个 item/bar appearance、transition percent/cancel/interactivity、from/to owner；像素 ROI 从真实 bar.maxY 计算，不硬编码录像 y207。正常移动视图阴影与固定 bar 边缘 separator 分开统计。

覆盖目标：AdvancedConfig 风格 ScrollView -> 代理 List/规则集 ScrollView（非空/空）、返回按钮、真实 FullScreenDragBack 取消/完成、dark/theme change、320/390/430 logical width 与 16:9/notch。fixture 是最小页面，不是完整业务页面；生产导航和主题必须原样提取。

状态（首版已生成）：精确 OLD 已冻结到 `tools/fixture/NavigationChromeBaseline73df082.swift`（SHA256 `27f55be274ae353dc2322f183d8275676c6e8b51139319c3c37578f8874cf041`），其 `.json` 有逐声明原始哈希与行号。`python3 tools/test_navigation_chrome_render.py --source-only --verify-regression --artifacts-dir build/navigation-chrome-source` 已成功生成 OLD_A/FIXED/OLD_B 三个独立 `ChromeRender.xcodeproj`，manifest 状态为 `SOURCE_ONLY_NOT_RENDERED`、`rendered:false`。父线程现在可接入上述独立 macOS UI workflow。首版已冻结，source 契约与 Swift 语法审查已完成；本地没有 Swift/Xcode，未编译/未跑 runtime，不能据此称修复通过。


## 冻结文件清单与复核命令

- `tools/test_navigation_chrome_render.py`：源码提取、最小项目生成、Simulator 选择、真正 `xcodebuild test`、录像/xcresult 导出、逐帧证据审计和 ABA 比较。
- `tools/fixture/NavigationChromeBaseline73df082.swift`：精确 OLD 的导航/主题/返回与 press 依赖；不是改后代码倒推旧实现。
- `tools/fixture/NavigationChromeBaseline73df082.json`：原始文件、18 个提取声明/方法、snapshot 哈希、来源与行号。
- `tools/fixture/NavigationChromeRenderHarness.swift`：真实 SwiftUI NavigationStack + List/ScrollView 宿主、CADisplayLink、像素与明确标注的受控注入。
- `tools/fixture/NavigationChromeRenderUITests.swift`：所有 OLD/FIXED 共用的原生 UI 测试。
- `tools/fixture/NavigationChromeRenderContractTests.py`：10 个 source/runner 契约测试；其中 synthetic data 仅单元测试比较器，不生成 runtime 证据。
- 本文档。

```sh
python3 tools/fixture/NavigationChromeRenderContractTests.py
python3 tools/test_navigation_chrome_render.py --source-only --verify-regression --artifacts-dir build/navigation-chrome-source
# 上两条不是渲染成功；macOS 必须实际执行下条：
python3 tools/test_navigation_chrome_render.py --verify-regression --artifacts-dir build/navigation-chrome-render --timeout 1800
# 可指定已安装 runtime（默认最新 iOS >=17；有 iOS26 会选择26）：
# ... --runtime 26.0 --device-type 'iPhone 16 Pro Max'
```

macOS 不需第三方 Python 包/xcodegen/Rust/网络业务服务。运行器会创建自己的 Simulator，默认结束 shutdown/delete；保留请加 `--keep-simulator`。Xcode/Simulator 不可用、测试失败、缺帧/PNG/真实转场、缺无注入轮次、OLD 无法重复显示受控差异，均非零退出；绝不自动降级到 source-only。

## 精确 evidence 路径

以 `--artifacts-dir build/navigation-chrome-render` 为例：

```text
build/navigation-chrome-render/manifest.json
build/navigation-chrome-render/comparison.json
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/fixture/ChromeRender.xcodeproj
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/fixture/{ProductionChrome,Harness,RenderTests}.swift
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/ChromeRender.xcresult
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/xcodebuild.log
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/screen.mov
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/attachments/
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/summary.json
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/evidence/<session>/summary.json
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/evidence/<session>/frames.jsonl
build/navigation-chrome-render/{OLD_A,FIXED,OLD_B}/evidence/<session>/frame-000001.png
```

session 命名为 `w<width>-h<height>-<empty|populated>-<dark|light>-<controlled|natural>`。六个无注入组合：320x568 populated/light、320x568 empty/dark、390x844 populated/light、390x844 empty/dark、430x932 populated/light、430x932 empty/dark；另有 390x844 populated/light 和 empty/dark 两个 controlled 组合。每组合都经过代理 List push/back、规则集 ScrollView push、主题切换、真实 FullScreenDragBack 短拖取消/长拖完成，并检查 title 存在与两个 trailing toolbar clicks。

逐帧 JSON 记录 timestamp/targetTimestamp/wallTimeUnix、真实 barRect 与 actualNavigationWindowRect、安全区/scale、top/from/to owner、coordinator percent/interactivity/cancelled、bar/item 全部 4 个 appearance 的 identity/shadowColor/shadowImageSize/backgroundColor/backgroundEffect；PNG 是真实 `window.drawHierarchy(afterScreenUpdates:false)` 导航带裁图，包含标题和 bar.maxY 上下。它是 in-process hierarchy 像素，不等于物理屏幕/系统 compositor；`screen.mov` 是独立 simctl compositor 录像。逐帧目标 60Hz，实际 cadence 会在 summary 记录并审计，不能保证 CI 负载下每个60Hz物理帧都被采到。

## 比较规则与结论边界

- Natural 与 controlled 不混淆。controlled 在每次真实 native transition 中只执行一次公开 item appearance copy/override，故意恢复黑色 shadow；不改生产代码、不抢 delegate、不用私有层级。注入帧及随后两次 display callback 允许恢复，之后仍错误即计数。
- FIXED 的 eligible appearance/pixel failure 必须为 0。OLD_A 和 OLD_B 在每个 controlled session 都必须有至少3个持续的错误结构帧，且 FIXED 至少改善3帧；同一 OLD 填到 FIXED 槽位会失败。
- 固定 bar.maxY 附近的高对比细线覆盖宽度 >=80% 才算 long separator；bar 内底部留白行背景不匹配 >=50% 另报。下方较宽/移动阴影仅单独计量 `belowBarBandMismatchFraction`，不自动当 separator。
- controlled 结构恢复差异不等于用户录像中的系统 race 已复现；即便注入改变 shadow 状态，也不能假定 UIKit 动画中缓存的 bar snapshot 必然出现对应分隔线像素。自然轮次/原始 PNG/独立录像需另行对齐。
- 320/390/430 是实际 >=430pt Simulator 内的逻辑容器宽；高度会按宿主可用空间截断。320x568 提供16:9内容容器，不冒充已测旧款无刘海物理设备；真实 bar/容器 bounds 与宿主 safeArea 原样记录，notch 由所选实体 Simulator 决定。
- 生产 FullScreenDragBack 不是 UIKit percent-driven interactive transition：手指期间仅内容平移，取消会回弹，达到阈值才 dismiss 并启动 native pop。所以手指期间 percentComplete=0/无 coordinator 是可预期语义，不伪造 UIKit 交互返回取消测试。

## 已完成的本地检查（不包含 runtime）

1. 10/10 source/runner 契约测试通过，包括精确 OLD、防篡改、真实声明逐字提取、完整 ThemeStore、项目/XCTest scheme、同旧代码不能冒充 FIXED、缺 OLD_B 复现不能通过、natural 像素错误不能被 control 改善掩盖。
2. `--source-only --verify-regression` 生成三轮工程成功，manifest 为 `SOURCE_ONLY_NOT_RENDERED`、`rendered:false`。
3. 默认无 `--source-only` 在本地缺 xcrun/Xcode 环境真实返回 exit 1，manifest 为 `FAIL`，未偷偷跳过。
4. tree-sitter Swift grammar 对 fixture harness、UITests 和生成的完整 Harness.swift 做语法解析，0 ERROR；这不是 Swift typecheck，也不是 SDK API 校验。
5. 本地不存在 Swift/Xcode/iOS Simulator，未执行 `xcodebuild`、XCUITest 或 runtime ABA，不宣称顶部闪线已修好。

## 有界异步采样管线（后续设施修补，不是渲染通过）

旧a102337诊断首次确定失败在OLD_A `w320-h568-empty-dark-natural` 的原cadence门槛；FIXED/OLD_B未执行，不能据此判断候选视觉回归。现保留主线程UIKit `drawHierarchy`、display-link时钟、appearance检查与受控注入，仅将immutable CGImage和value metadata交给串行worker做ImageIO编码、原像素算法及增量PNG/JSONL写盘。最多8个in-flight快照、32MiB实际bytesPerRow×height；满载/超大帧明确失败并drain，不静默跳帧。

`finish()` 先显示saving，异步排空并同步日志；只有所有PNG/record/callback计数匹配、pending为0、无错误且phase generation一致才saved。无主线程同步等待，旧completion不能标新轮次saved。`frame-timings.jsonl` 与每帧identity/timestamp/wallTime关联，分别记录capture、queue、encode、analysis、PNG/JSONL落盘及worker耗时和内存high-water。主线程UIKit抓图仍可能昂贵，容量也未runtime测量。

严格过滤后upper-median >50ms仍失败（不是平均数，不放宽阈值），OLD_A/FIXED/OLD_B、原pixel/controlled算法和失败语义保留。候选抽取额外包含真实 `NavigationChromeColors` 与 `concordNativeNavigationChrome()`；冻结OLD字节与SHA不变。12项纯Python契约及三工程生成/语法通过不代表Swift SDK、cadence、吞吐、内存或黑线PASS；仍以云端真实结果和视频为准。

## bc37b30 队列满载实测与等价像素扫描优化

run47643392136 / native job146062660284 的OLD_A在frame26发生 `evidence queue saturated (8/8)`，callbacks26、records/PNGs25，不是FIXED视觉回归。artifact15986011553 (99,111,196 bytes) 25帧侧车实测analysis中位53.952ms/最高100.514ms，encode中位15.367ms，worker中位78.178ms，queue最终585.715ms；analysis累计占worker约71.4%。主线程capture中位49.209ms/最高413.089ms，仍可能成为独立cadence瓶颈。

设施仅将 `chromeAnalyze` 的每像素RGB数组/zip/map/重复距离运算改为同RGBA缓冲上的标量最大通道差；完整扫描原有所有行与像素，保留>12/>6、>=0.80/>=0.50、PNG与指标字段，新增RGBA转换/扫描分项计时。不换JPEG/编码器、不降图质、不扩8帧/32MiB、不跳帧、不放宽50ms或ABA。

25张真实PNG新旧算法的Python模型指标全部一致并匹配已存证据；160组随机/6-7及12-13阈值对抗缓冲一致。该等价检查与12项契约、三路source-only工程生成/语法通过不是Swift优化后SDK/typecheck或原生吞吐实测；真实rerun必须继续核验capacity、cadence、PNG/record数及中间帧，不能提前记PASS。

## 根因建议（非唯一断言）

精确 OLD 的生产结构确实同时存在 bar/UIAppearance 默认 appearance 与 SwiftUI destination item-specific appearance；resolver 只处理当时 top owner，而且 update 走异步队列、主要依赖 appear 回调。因而可证伪的候选机制是：SwiftUI toolbar preference/item 重新安装与 transition 的 from/to ownership 切换，让某个中间帧使用未经 sanitize 的 item appearance。父线程的同步 attachment/layout + 双 transition item + bounded display-link 候选是针对这一生命周期机制，fixture 的 controlled ABA 可以检查它是否真正改善恢复能力。录像的下移灰带、title 双影、普通 navigation transition shadow 还可能另有正常动画成分；不能仅凭录像 y207 或结构 shadow 非空就断言唯一根因。
