# b3b02d5 同生产树的 UI 证据设施修补

## 范围

生产候选固定为 `b3b02d5b1628bd2ab60ac8ad992fff1ca40fbde5`。本候选不改 ConcordiOS、PacketTunnel、工程、Rust、patches 或 build-tsnet。已交付 IPA 仍为该 SHA 的 unsigned 测试包，不能为本次设施 SHA 另称新 IPA。main 不动。

## 本轮精确证据

- 原组件 artifact15997865104 为完整 ZIP，服务端 SHA/整 ZIP CRC 已核。结果8/9、35/41图；唯一 overlay 失败为首项 AX Y=0、容器 Y=59，录屏两项完整。未证明一定是短暂竞争，故不改生产布局。
- FullApp47670897650/job146149506314 最终 failure，实际115个 light checkpoint；T1–T8各两次进出，网络完整、DNS部分；其他9 Advanced、4 custom、dark未到。失败AX与115AX都显示关闭 Button identifier=dns.addSheet、label=关闭，而fixture查dns.closeAddSheet。只读新source核252productionhash和268项实际Git tree listing一致。407MB artifact仅Range选取212成员并逐项CRC，未验证whole ZIP SHA/CRC。
- native47671035449/job146149956376 官方annotation明确超过35m0s。OLD_A/FIXED各8会话完整导出；OLD_B第一会话完成、第二会话保存等待时取消，18启动/17流程完成/16有完整导出；未生成comparison。原50ms upper-median及8frame/32MiB过，但FIXED有一帧live-theme像素旧深色，仍严格失败；shadow-null与getRed失败旧字段合并，不能据此改生产或null当clear。

## 设施修改

1. Overlay仅UIRepairRenderUITests：三个ID均严格唯一；原5秒内需有限非空、连续两次一致的AX frame且满足原边界/7pt底留白；保留所有原XCTAssert、9测试名、41图及真实tap/count1。失败保存当前图、完整AX、时间序列、frames JSON。使用项目已SDK验证过的 `NSCoder.string(for:)`；不使用旧SDK曾拒绝的NSStringFromCGRect。等待不能吞掉持续错误或稳定后退化。
2. FullApp仅global DNS取消：真实Button标识与关闭label同时匹配、exists+hittable、count严格1后才tap。不猜坐标、不firstMatch、不泛化全局关闭，不放宽guard。旧44+13合同不动，另加11项source/model合同。未扩大到尚未测到的custom DNS。
3. Legacy仅增加shadowDiagnostics：nil/getRed成功状态、原生CGColor alpha/components/colorspace、shadowImage存在/尺寸，非有限数记unknown。原chromeRGBA/appearanceIsWrong/像素/eligibility/grace/队列/50ms逐字不动；没有一次性UIColor控制或compositor同帧对齐结果。额外回读开销须过原门槛。
4. 原生job总预算35→75分钟，避免原三腿被整体预算截断；每腿xcodebuild1800秒和全部验收阈值不变。early与combined原证据上传保留。

## 精确保护与验收边界

新UIEvidenceFacilityReviewB3b02d5独立冻结真实b3 ZIP及精确设施差异；旧所有manifest与Python SHA字面集合不动。仅历史bytechecks使用固定SHA+whole-current-SHA+UTF8偏移span逆回真实b3，再走原0d保护。真实SDK/render runner读取当前生产和当前测试，不导入inverse。全生产文件集合与字节均校验，新增/删除路径拒绝；独审发现preflight漏检新增生产路径，父已补集合等式并强制完整设施guard。

原所有source合同保留；新增overlay15、DNS11、shadow5项source/model测试不是Swift执行。Linux仅parser/Ruby/actionlint/Python/source-only通过，不等Swift SDK、AX、41图、滚动/点击、FullApp或黑线通过。下一轮必须真实重跑9项及41图、完整FullApp/真实Core/AppGroup、三腿ABA。ProviderDetail VPN-off BLOCKED、手势未观测及视觉REVIEW_REQUIRED继续保留，不能用无缺陷审查或编译成功冒充全App验收。
