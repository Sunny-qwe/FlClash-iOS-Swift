# 进阶配置一级导航与配置专用页面补漏

日期：2026-12-06。本轮依据用户 16:33 真机截图继续修复；上一实包提交为 `7a63101bd7becb57a82e02eaa846b11f796b7ee1`。本地 Git HEAD `bcbc9fd` 是更早的精确源码快照，不可把 HEAD 误当新发布提交。

## 本轮问题与结论边界

- `photo_6DB68E4E.png`、`photo_8133F441.png` 对应自定义配置里的 `CustomProvidersView` / `CustomRulesView`，并不是全局规则集和附加规则。两图原始尺寸1170×2532；背景实测顶部RGB(239,237,240)，正文RGB(255,255,255)。旧版确有上下不同色和旧灰空态。
- 目标视频 `video_44A4EB1E.mov` 的27/43秒是蓝色归档“规则为空”＋底部搜索；46秒是蓝色地球“暂无外部资源”。本轮实际重看这些帧，并补齐专用页面，不用DNS图冒充外部资源图。
- 用户报告进阶配置除代理外所有入口仍闪线。已确认旧结构混用了父页原生栏、部分目标页内栏、外层统一 native appearance 装饰。它们是结构问题/候选机制，**没有证明唯一像素根因**。
- 原生 appearance 的同步/转场补设没有解决用户实测；不再只在代理页打补丁，也不拿旧抽取 fixture 的 native-bar 结果代表完整 App。

## 已修改的覆盖范围

1. 新共享 `upstreamPageBar`：真实返回、regular leading title、原 trailing actions，56pt最小高度，只背景延伸安全区。
2. 进阶配置父页及全部11个一级入口使用 page-owned chrome。原本已拥有自绘栏的代理/筛选不重复套栏。
3. `ToolsDestination.usesPageOwnedChrome` 绕开这些目标外层 native appearance；MITM三个直接入口移除重复 native 装饰。
4. 清理 ExtendConfigView 四个复用 AddedRules/Scripts 入口的重复native装饰，保留真实拖动返回。
5. 明确环境colorScheme与ThemeStore的依赖；在实际scheme对应traits下解析原ConcordTheme背景/文字，不改变配色/偏好/纯黑/自定义主题存储。返回按钮补读屏名称，actions保留理想触点宽度。
6. 配置专用规则/外部资源的空态、顶部/正文同色、菜单及规则表单补漏详见 `custom-profile-pages-repair.md`。

| 一级入口 | 目标 | 处理 |
|---|---|---|
| 网络 | NetworkSettingsView | 新共享页内栏 |
| DNS | DnsSettingsView | 新共享页内栏 |
| 附加规则 | AddedRulesView | 原规则操作View迁入页内栏 |
| 脚本 | ScriptsView | 原菜单/条件排序转ViewBuilder，动作不变 |
| 代理 | CustomProxiesView | 保留上一版真实锚点页内栏 |
| 规则集 | SettingsView中的ProvidersView | 原libraryMenu/三导入动作迁入页内栏 |
| 筛选 | FiltersView | 保留既有页内栏，修正incoming父页路径 |
| 图标集 | IconSetsView | 原URL/文件导入迁入页内栏 |
| 模块 | MitmModulesView | 原三导入/条件排序迁入页内栏 |
| 主机名 | MitmHostnameEditorView | 原添加/快速编辑/删除/全选保留 |
| 选项 | MitmOptionsView | 仅迁移栏，CA/信任/配对逻辑不变 |

HTTPS解密为开关而非第12个push入口，没有为导航测试切换它。

## 明确不包含的承诺

这是父页+11个一级入口的迁移，不是所有深层后代自动native-free。NetworkRouteList、DNS值编辑器、ProviderDetail、IconSetPreview、部分模块详情、主机名快速编辑等仍保留自己的栏策略。不能根栈一刀切隐藏，否则标题/保存/取消会丢失。独立sheet仍保留原取消/完成或已有代码编辑栏；没有全局setNavigationBarHidden、delegate替换、永久timer、第二份导航path。

## 原业务保护与本地检查

- `tools/fixture/AdvancedPageChromeBaseline7a63101.json` 固定实际已交付源码的14份完整文件SHA-256，以及唯一、逐字、固定的展示逆变换片段；不从运行时HEAD获取基线。
- 新 `test_advanced_page_chrome.py --source-only` 检查所有真实一级入口、父页、无重复native wrapper、AX、安全区及原业务逐字保留；action/save负向突变须拒绝。
- 专用规则/外部资源另有44项来自更早精确快照的业务冻结区和默认真实Swift算法执行模式。
- 旧DNS23份、secondary8份、MITM7份/信任保护等原SHA字面量全部保留。只有授权UI元数据在历史hash比较前按固定片段逆转；实际UI合同与Swift算法提取继续读取当前生产源码。没有简单把旧hash换成新文件hash。
- 已执行24套source-only回归全部通过，结果在工作区 `page-repair-source-checks/summary.json`。Swift tree-sitter对14份文件没有新增解析错误；DesignSystem中原来已编译过的换行乘法有2个相同parser误判，未为了parser改业务。
- `git diff --check`通过。上述**不是Swift typecheck、Xcode归档、完整App或真机验收**。

## 真正运行验收门槛

需要真实完整生产App、真实simulator Core/Go/FFI和专用临时Simulator；不可把device arm64框架强链Simulator，也不可降级为假core/导航stub后称完整AppPASS。先验证框架平台、App Group和Core启动，再从真实Tools入口逐个进/退11页面，并走Profiles→新建自定义→规则/外部资源/DNS/更多，保留系统录像/截图。重点覆盖标题/触点、菜单外点、空非空、主题/纯黑、大字号、键盘、独立sheet及边缘取消/完成。**在这些结果出来之前，顶部闪线未验收，也没有可称已验证的新IPA。**
