# 配置顶栏及代理菜单修复

## 交接接口（供 native render 提取）

- `DesignSystem.swift`：新增 `UpstreamBarBackgroundRole`，参数名 `backgroundRole: UpstreamBarBackgroundRole = .legacyTonal`，供 `UpstreamBarButton` / `UpstreamBarButtonGroup` 使用。
- `.pageRaised`：仅默认浅色从 page 抬升为 `ConcordTheme.cardBackground`；`.cardRaised`：默认浅色 block（现有 tonal/page）；暗色、自定义主题两种角色均保留既有 `tonalFill`。未全局修改 tonalFill。
- 配置根 `profilePageBar` 的 88×44 刷新/排序组显式传 `.pageRaised`，ID `profiles.refreshSort`；加号仍为 44×44 circle，ID `profiles.add`。
- 扩展唯一的 `ReferenceScreenshotMenu`，参数 `items` / `width`（兼容默认168）/ `maxHeight` / `identifier`（默认 `reference.menu`）。内有真实 Button 和文本 label，`accessibilityID` 可以逐行指定；动态字体由 `@ScaledMetric(relativeTo: .body)` 提供。
- `ReferenceMenuLayout` 为可直接提取的纯几何：配置根宽169（390pt时43.333%）；行最小47、divider17、上下合计16，四项默认最小221pt；icon20。AX 或更多页可扩展到280，上限始终不超过可用宽减32；高菜单滚动，不裁掉功能。
- `ReferenceAnchoredMenuOverlay(anchor:availableSize:items:identifier:expanded:onDismiss:)` 共享真实 button bounds 锚定、外点关闭、escape dismiss；`overAnchorEnd` 取 `rect.maxX-width`、`rect.minY-8`，不是放在按钮下方。
- 配置行 ID：`profiles.addMenu.qr` / `.file` / `.link` / `.custom`；卡 ID `profiles.addMenu`，外点层 `profiles.addMenu.dismiss`。custom 的 grid-plus 是三格网格加右上 plus（以10pt主题背景覆盖右上格后叠加加号，不是右下 badge；图标整体 accessibilityHidden）。
- 代理行 ID：`proxies.addMenu.add` / `.quickEdit` / `.more` / `.back` / `.customEditor` / `.copyLinks` / `.openVPNLink` / `.openVPNFile` / `.select`。触发器 `proxies.add`，栏 `proxies.pageBar`，菜单 `proxies.addMenu`，外点层 `proxies.addMenu.dismiss`。
- 代理“更多”在同一卡中替换为子菜单，显式“返回”恢复主菜单；叶动作先设 `presentedProxyMenu = nil` 再调用原功能。无节点时主菜单保持添加、快速编辑两行；原空态长按 `auxiliaryActions` 入口保持不动。

## 为什么代理页使用页内栏

原生 toolbar 的 button preference 不保证穿过 UIKit 的 toolbar host，内容 overlay 也无法可靠覆盖位于其上的原生 navigationBar。为让锚点真实且菜单覆盖触发按钮，代理页使用 page-local safeAreaInset 栏和隐藏原生栏，返回动作调用 dismiss；未改共享 navigationChrome / NavBarAppearance / UpstreamNavBarModifier。选择模式的取消、删除、全选动作保留；没有通过保留一个隐藏的 upstreamNavBar 调用来欺骗旧测试。

## 旧测试展示断言注意事项

现有 `test_profiles_reference_layout.py` 的24段业务 SHA 与3模型 SHA 均已通过；随后失败于旧的直接 `ReferenceScreenshotMenu(... width:168)` 调用断言；旧组件的 minHeight46 和直接外点闭包断言也需按新共享 overlay/47 来更新。不要删除或重录业务哈希。

`test_custom_proxies_video.py` 首个失败为要求原生 `Label("添加", systemImage:"plus")`；现已改成共享 `ReferenceScreenshotMenuItem` 的真实 title 和左图标。应仅替换添加/快速编辑两条展示 token，其他业务验证和 shared form chrome SHA 原样保留。

`test_navigation_chrome.py` 若仍要求 CustomProxiesView 必须调用 upstreamNavBar，应把该页变为明确的页内栏例外，检查 safeAreaInset + `proxyPageBar` + 返回 dismiss + 原生栏 hidden，而非增加伪调用；其它页面覆盖要求不变。

## 基线、参考与改动边界

- 隔离目录 `/var/minis/workspace/FlClash-iOS-Swift-ui-repair`，启动时 clean，HEAD `bcbc9fd281c79535b4135b344505bc2be55a48e5`，提交说明为 Exact source snapshot of remote 73df082；没有使用旧 dirty 目录，也没有 commit / push。
- 已读取 `latest-chrome-review/audit.md`，核对原始 `photo_CF74D75B` 为865×1920，菜单 grid-plus 位于右上格；最新 `photo_F840C376` 实际1170×2532，不按聊天缩略图计尺寸。
- `git hash-object latest-chrome-review/prism-button.dart` 再核验为 `f1b812a34a6469cd84ab2cf9a89a63221bcd5b44`；上游 raisedSurfaceLevel(page) → card。`popup.dart` 的图标20、卡 inset8、item padding12、divider17与 overAnchorEnd/overlap8作为本次布局校准依据。
- 本子任务仅修改 ProfilesView.swift、CustomProxiesView.swift、DesignSystem.swift 的角色/按钮相关小块，并新增本说明和 test_profile_menu_repair.py；没有改共享 navigationChrome、CI、pbxproj、业务模型或持久化。工作区其他同时出现的 DNS / navigation / render 文件属于并行任务，不是本子任务修改。

## 验证结果与边界

实际执行并通过：

```text
python3 tools/test_profile_menu_repair.py --source-only
PASS source: 6 complete original ranges + 3 whole models frozen; profile menu and bar canonical SHA unchanged
PASS source: 7 original proxy leaf actions + more/back; disabled, selection, importer and context-menu routes retained
PASS source: page/card surface roles, 44pt add circle, left icons/grid-plus, 169pt/221pt spec, bounded/scrollable AX and overlay contract

python3 tools/test_profiles_video.py --source-only
PASS source: data-driven reorder, navigation handoff, no child-push deletion, real import/edit/update/export wiring

python3 tools/test_upstream_palette.py --source-only
PASS source: exact pinned HCT roles, 10 component bindings, custom/dark guards, dock origin retained, mandatory production UIKit read-back wiring

git diff --check
PASS (no output)
```

新增测试的 SHA 冻结自精确本地 snapshot，不从编辑后 HEAD 重录。覆盖6个完整范围（包含代理 auxiliaryActions 到文件末所有表单、核心校验/导出/保存/协议处理）、3个完整 store；配置四项菜单与顶栏只精确逆向新加的 role/ID/icon metadata 后比较原 SHA；代理7个叶动作去掉唯一 dismiss 赋值后逐一匹配原功能，另检查 more/back、禁用状态、选择模式与 OS importer。

新增测试默认模式会用 swiftc 编译并执行提取的真实生产 `ReferenceScreenshotMenuItem` 与 `ReferenceMenuLayout`，断言宽度上限、四行221pt、覆盖锚点8pt、边缘 clamp；当前 iSH 无 swiftc，因此本次只运行显式 `--source-only`，未将源码/spec检查冒充 Swift 编译或像素验收。Native render 由父线程单独处理，本子任务没有创建同名 render 测试。

上述旧测试展示 token 的红灯尚需其拥有者最小更新；没有删除任何旧业务 SHA 来强行全绿。

## 仍欠原生/设备验收

1. 390pt 默认浅色实测刷新/排序88×44胶囊为card#FCF8F9，与page#EFEDF0有可见对比；44pt加号circle、默认四项菜单宽43.2–43.5%、高220–222pt。320/430、横屏与分屏检查边缘和真实按钮覆盖。
2. 暗色、自定义 accent/theme 切换回读颜色，确认保留旧语义；大字/AX5、VoiceOver逐行可达、escape/外点关闭、滚动到“更多”末行。
3. 实机 Tools→进阶配置→代理打开后顶栏只一份、返回/边缘返回手势、safe area与转场无额外回归；本任务未修改或声称修复审计中的共享导航闪线。
4. 配置二维码/文件/链接/自定义，以及代理添加/快速编辑/更多→返回/完整编辑器/复制全部链接/OpenVPN链接/.ovpn OS导入/选择，逐项实点；叶动作后菜单不残留。无节点保留两行主菜单和空态长按入口。
5. 多选取消、全选可见/反选、删除所选、raw节点编辑与导出；在线/离线核心校验失败保草稿，OS importer取消和错误路径均需真实运行。没有为验收清空任何用户数据。
