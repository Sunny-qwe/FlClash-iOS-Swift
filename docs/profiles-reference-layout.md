# 配置页：安卓参考布局实现与验证

更新：2026-12-06。基线是本地 `e3d1a54`（提交说明：Local source snapshot of b8dd976），不是可直接解析的远端 b8dd976 Git 对象。

## 参考与配色口径

已实际查看安卓/当前 iOS 的四张菜单及链接面板图片、完整 121.5721 秒视频 contact sheet、链接/自定义/末段排序画面；另从原视频抽取 117 秒展开排序帧检查关闭、保存、拖动手柄与高度。没有复制私人订阅名、链接、Android 系统栏、录屏控制或水印。

**采用用户最后确认的上游浅色原值，不是强制纯白，也不是截图取样。** 页面/卡片/弹层/文字/强调色调用 `ConcordTheme.pageBackground/cardBackground/sheetBackground/onSurface/onSurfaceVariant/accent`，具体颜色由主代理维护的 DesignSystem/ThemeStore 及 `docs/upstream-light-palette.md` 决定。`ReferenceWhitePageBar` 是约定接口的历史名称，内部没有硬编码白色背景；新增测试正式名称为 `tools/test_profiles_reference_layout.py`，不再使用 `test_profiles_reference_white.py`。

## 本任务修改文件

1. `ConcordiOS/Views/ProfilesView.swift`
   - 根页改为自身 56pt 顶栏，24pt semibold 标题；不是用于子页的 20pt 标题栏。
   - 保留完整视频里存在的更新、排序、加号。加号 44pt 圆形点击区，圆形底色走 cardBackground。
   - 去掉原生添加 Menu，改为 168pt 窄幅圆角菜单；本页 `@State`、真实控件 anchor preference、GeometryReader 定位、透明外部点击关闭。四项：二维码、文件、链接、自定义；自定义前单条分隔。
   - 根卡片至少 64pt 高，标题 17pt semibold，副标题/时间 14pt regular，横内距 16、竖内距 12、卡片间距 8；移除参考没有的到期日期徽章和浮起阴影，不改订阅数据。
   - 排序保留 data-driven draft、两类配置及原生 onMove/save；按原视频补关闭圆钮、保存圆钮，标题17pt regular、栏高56，初始56.25%/可上拉90%。
   - **真实共享组件已经补齐在文件末尾，internal 跨文件可见，毋须新增 pbxproj 文件：** `ReferenceScreenshotMenuItem`、`ReferenceScreenshotMenu`、`ReferenceWhitePageBar<Actions>`。不要再在 DesignSystem 重复声明同名类型。
2. `ConcordiOS/Views/UnifiedImportView.swift`
   - 默认 detent 56.25%，第二 detent 90%；不再打开就强制键盘。用户聚焦名称/链接/私钥时提升至90%，支持交互收键盘与拖动调整。
   - 独立44pt关闭圆钮，绝对居中17pt regular标题，右侧2×44pt批量/提交胶囊，批量图标含plus；表单16pt regular，行高54、圆角28。
   - 名称/链接/私钥是真实输入；私钥显隐、单批切换、扫码autoImport、await importer.importText、重复检测/校验、失败留页均保留。增加dirty关闭确认和导入中关闭保护。
   - 删除重复警告与底部旧结果的重复呈现，统一在真实失败发生时显示一处错误；不添加常驻说明/功能装饰。
3. `ConcordiOS/Views/CustomProfileView.swift`
   - 56pt参考顶栏、44pt圆形返回、20pt regular左标题、原有导入动作。
   - 标题下拉/导入/策略组更多均改用168pt左图标菜单并由本页持有锚定/dismiss状态；重命名、运行时配置、URL/文件导入、排序、选择仍执行原动作。
   - 删除额外的顶部汇总问题提示（各项真实验证/错误保留）；策略组空态仍只有一个插画与一个标题。
   - 不改自动保存、回退删除新空草稿、active重应用、数据导入器与校验实现。
4. `ConcordiOS/Views/CustomProfileMoreView.swift`
   - 仅配置专用“更多”根页：接入参考56pt顶栏和主题背景、16pt regular行文字；删除 NavigationLink 自带箭头之外的重复手绘箭头。
   - 保留拨号代理/NTP/域名嗅探及真实出口选择；子业务实现未重构。
5. `tools/test_profiles_reference_layout.py`
   - 基于干净源码原文SHA-256保护24个生产块和3个完整模型文件；额外保护更多页selectExitTarget原文。
   - 检查菜单4项真实action、168宽/左图标/46pt行高/分隔/disabled、三个共享类型恰有一处声明、标题/卡片/detent、扫码回根、焦点/dirty/错误与排序连接。
   - 默认无swiftc必须失败；只有显式 `--source-only` 才是受限source检查。没有将Python断言冒充Swift编译。
6. 本文档。

## 共享菜单精确几何

- 外宽168pt，圆角28pt，内容上下各8pt。
- 每行至少46pt；左右内距20pt，图标框22×22、图标19pt regular，图文间距12，文字16pt regular。
- 分隔线0.5pt，水平内收8pt，上下各8pt；disabled状态禁止action且opacity0.38。
- 组件只有内容，无弹层状态、不包原生Menu；外部dismiss与锚定由调用页处理。
- 子页栏56pt，返回44pt圆形，标题20pt regular；用于更多页而非根配置24pt标题。

## 已实际运行

```
python3 tools/test_profiles_video.py --source-only
PASS source: data-driven reorder, navigation handoff, no child-push deletion, real import/edit/update/export wiring
LIMITATION: structural source checks only; no Swift compilation, iOS rendering, device crash reproduction or pixel QA

python3 tools/test_profiles_reference_layout.py --source-only
PASS source: data-driven reorder, navigation handoff, no child-push deletion, real import/edit/update/export wiring
PASS source: 24 exact production blocks and 3 complete model files match baseline SHA-256
PASS source: anchored left-icon menu consumers, reference dimensions, real actions, keyboard/dirty/error handling
PASS source: all 3 shared component types exist exactly once; real menu actions, left icons, divider and disabled state
LIMITATION: SOURCE-ONLY; no Swift compilation/type checking, simulator, runtime import, keyboard, drag/reorder, device crash or pixel verification

python3 tools/test_profiles_reference_layout.py
FAIL: swiftc unavailable. Default mode cannot pass without Swift compilation. Use --source-only explicitly for limited structural/SHA checks.
exit=2 （预期的环境失败，不计为编译通过）

git diff --check
exit=0，无输出
```

旧 `tools/test_profiles_video.py` 无需改token，本任务未修改它。全工作区还有主代理及其他任务并发改动，它们不是本任务的写入范围。

## 未验证与集成注意

- **无Xcode/swiftc，未执行SwiftUI typecheck、完整App编译、模拟器、真机、完整App像素验收。** Source/SHA检查不是像素或运行时通过。
- 真机仍需核验菜单锚定/透明外点、不同屏幕detent、系统键盘、secure/plain焦点交接、导入失败留页、扫码pop后自动导入、拖动排序、配置子页返回与底栏隐藏恢复。
- 主代理可把新正式测试加入自身全量检查/CI；本任务不写workflow，不commit/push/dispatch，不启动构建。
- 三个共享组件目前已在 ProfilesView.swift 真实实现，不再依赖主代理补接口。主代理继续负责统一上游调色、全量检查及发布；不得再次新增同名声明。
