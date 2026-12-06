# 配置专用规则 / 外部资源页面修复

日期：2026-12-06。工作区 `FlClash-iOS-Swift-ui-repair`；本地 HEAD `bcbc9fd` 是精确 `73df082` 快照；保留本轮开始时已有的已发布 `7a63101` 与并发 dirty 修改。本轮不提交、不推送、不调 CI、不改工程注册。

## 范围与真实路由

仅修改生产 `ConcordiOS/Views/CustomRulesView.swift`、`ConcordiOS/Views/CustomProvidersView.swift`；新增 `tools/test_custom_profile_pages_repair.py`、本文档。没有改 Store、模型、DesignSystem、ProfilesView、其他生产页、既有测试或 workflow。

真实入口是 `CustomProfileView -> CustomRulesView(profileID: profile.id)` / `CustomProvidersView(profileID: profile.id)`，不是全局 `AddedRulesView` / `RuleProviders`。父线程负责全局导航，本修复仅用当前已有 safeAreaInset + 隐藏原生 navigationBar 的模式，不增加 appearance 假设。

## 已实际打开的证据与定位纠正

- 当前问题原图：`/var/minis/attachments/uploads/photo_8133F441.png`：规则旧灰 list 空态、原生居中粗标题、排序/选择/加号；`photo_6DB68E4E.png`：外部资源旧灰 square.stack，顶栏灰、正文白。
- 已打开 `/var/minis/workspace/latest-profiles-review/uploads-contact.jpg`、`profiles-video-reference/target.jpg` / `target-full.jpg`，并查看相关原图。**photo_CF74D75B 是配置根添加菜单，photo_A168C5FD 是 iOS 链接导入表单，photo_AC3476FB 实际是 DNS 蓝色服务器空态；都不能冒充本次外部资源目标。**
- 真正目标原视频：`/var/minis/attachments/uploads/video_44A4EB1E.mov`，ffprobe 时长 `121.572100s`。已从原文件重新抽帧并真实查看：
  - `27s`：配置专用规则页，蓝色归档插画、标题「规则为空」、底部胶囊搜索；加号菜单「添加 / 快捷操作 / 快速编辑」，左图标、窄圆角面板。没有旧空态说明文案，也没有空页排序/选择文字。
  - `29s`、`37s`：半高「添加规则」表单，左关闭 / 中标题 / 右确认，区标题「基础信息」，字段「代理类型 / 内容 / 分流策略」。`target.jpg` 的 `31/33/35s` 显示规则类型列表，`39s` 显示分流策略基础策略列表。
  - `43s`：规则页完整蓝色归档空态与底部搜索。
  - **`46s`：真正的「外部资源」页，蓝色地球/轨道装饰插画、标题「暂无外部资源」，无旧正文说明。不是归档或 DNS 服务器图。**
- 本轮关键帧：`/var/minis/workspace/custom-profile-pages-review/target-{27,29,37,43,46}s.jpg`（实际各文件名对应数字，非花括号字面路径），总图 `contact.jpg`。只用于审阅，不加入 App 资源或项目。

## 实际改动

### 配置规则

1. 主页面使用 `ReferenceWhitePageBar`（56pt、20pt regular、圆形返回），自身 safe-area 顶栏并隐藏 native bar。顶栏、正文、底部搜索及安全区统一 `ConcordTheme.pageBackground`；非空 List 关闭系统滚动底色。未硬写白色或重采截图颜色。
2. 旧 `ContentUnavailableView(list.bullet)` 改蓝色归档静态矢量 +「规则为空」，删去参考没有的旧说明。保留目标底部胶囊搜索，仍绑定原 query，搜索算法原文不变。
3. 加号改自有真实锚点菜单：前三项完全对应参考并打开原添加 / 七组快捷操作 / 快速编辑。非空时追加排序、选择入口；排序的原 onMove、完成、逐行选择、取消、多选复制/删除确认全部保留。批量操作条改本页底部 safeAreaInset，不再依赖原生 toolbar。
4. 添加/编辑规则表单只改展示：关闭/确认圆钮、自绘标题栏、主题底色、regular 字体、基础信息/代理类型标签；保留 9/16 初始、0.9 上拉 detent。原字段、参数条件、type/provider/target pickers、错误与删除确认、save/解析/ID保持原文。没有把全局表单或全局停用存储接进本页。

### 配置外部资源

1. 同一参考顶栏 / 主题正文 / 安全区，隐藏 native bar，非空 List 去除系统底色；不改既有代理/规则分区、更新时间/来源摘要、编辑及缺失提供方红色提示。
2. 旧 square.stack 空态改为视频 `46s` 的蓝色地球静态矢量 +「暂无外部资源」，没有错用 DNS 服务器图或规则归档图。
3. 原有「添加代理提供方 / 添加规则提供方」CRUD 入口保留，改同一锚定菜单与可访问加号。目标视频外部资源是只读形态、没有展示添加菜单/提供方表单，因此这里不宣称其 CRUD 菜单或表单为参考一比一复刻；保留 Swift 现有可编辑能力，不伪造目标。
4. 两空态的图文区域可点/有 VoiceOver「添加」动作，调用各自已有添加菜单；没有添加参考不存在的常驻说明、第二个炫技按钮或假数据。

### 共享展示与编译依赖

新增的 `CustomProfilePages*` 插画、空态、加号/锚点及规则表单栏放在已注册 `CustomRulesView.swift`，没有新 Swift target 文件/pbxproj 变更。只做展示、不持有 Store 或做 IO。依赖当前 `ProfilesView.swift` 的 `ReferenceWhitePageBar`、`ReferenceScreenshotMenuItem`、`ReferenceAnchoredMenuOverlay`（内部使用 ReferenceScreenshotMenu），以及 DesignSystem 的主题/搜索组件、既有 formSheetChrome。父线程完整构建需一并包含这些已有文件。

## 业务保留与独立测试

新测试的 **44 个固定 SHA-256 字面量全部由 `git show bcbc9fd:<path>` 原文生成**，没有从改后源码录 hash，也不在运行时动态认可 HEAD。保护规则过滤、问题校验、列表拖动、行编辑/复制/删除、多选函数、全部 sheet/action、快捷批量添加、表单字段绑定与条件/验证/保存、三类策略目标、三套选择器/快速编辑；保护提供方分组/缺失、列表删除、全部原业务尾部（HTTP/file/链接 fallback、CRUD、behavior/format、十选项）；完整保护 CustomProfile 模型、CustomProfileStore、AddedRulesStore，及 CustomProfileView 的 autosave/live-apply 块。仅两处可见字段标签在比较前还原为原标签，不归一化业务。

默认模式不是 token-only：提取真实生产的 38 种规则 action/model/parse/yamlLine/exit、query filter、七预设、提供方分组/缺失/source-summary/readability/YAML、十选项 isSet/reset/clear，编译并执行独立 Foundation Swift harness。fixture 只供数据/宿主，不用 Python 重写算法，不访问用户文件/网络/VPN。SwiftUI 展示仍需完整 iOS target 编译及设备验收。

## 本机实跑与边界

- `python3 tools/test_custom_profile_pages_repair.py --source-only`：PASS，44 项固定原业务 SHA + 路由/主题/菜单/表单接线；明确只做源码保护，非编译或状态执行。
- `python3 tools/test_custom_profile_pages_repair.py`：预期环境失败，`swiftc unavailable`，退出 2；**没有执行 Swift 算法，不计编译/算法 PASS**。
- tree-sitter Swift：两修改生产文件及实际提取的算法 harness 均无 ERROR/missing，PASS syntax-only；不是类型检查或 Xcode 编译。
- `test_profiles_reference_layout.py --source-only`、`test_profiles_video.py --source-only`、`test_dns_profile_presentation.py --source-only`：PASS（均有各自非编译限制）。
- 既有 `test_secondary_editors_chrome.py --source-only`：Hosts 块通过，但 `RouteQuickEditSheet: changes outside the authorized standalone sheet` 失败；对应父线程正在修改的 NetworkSettingsView，超出本任务文件范围，本轮未改该文件或放宽既有测试，不能当作全套回归通过。
- 本轮文件 `git diff --check`：通过。

**没有 swiftc/Xcode，没有原生/设备/完整 App 构建或像素 PASS。** 插画是按真实参考重画的静态主题矢量，非原动画资源；未验证菜单 safe-area/键盘锚定、不同字号/小屏、真实拖动/多选/弹层堆叠、深色像素、表单保存/实时 apply、profileID 多配置切换等运行时流程。父线程需完整构建后在真实路由核验空/非空、明暗色、返回、菜单外点/VoiceOver、所有编辑/删除/排序/快捷批量与 file/URL/缺失提供方行为。未扩展原模型未有的配置规则停用字段，未把全局 disabledRules 混入配置规则。
