# 下一轮待办 · next_tasks.md

> 排序维度（指令要求）：用户价值 · 严重度 · 性能收益 · 难度 · 风险。优先高收益、风险可控。

## 待用户拍板才能动（阻塞项）
- [x] **自主度边界**（round 41 已拍板）：①形态=无人值守定时任务（qoder_cron id `0ffa13bb-01aa-4f70-bef2-c00135e2ad54`，每日 03:00，本机 local，独立会话，Full Access）；②发版=分级门禁（CI 可验证非 UI 自动合 main+暂存包；UI/动效绝不自动合，只留分支+预览+等真机点头）。协议见 `AUTONOMOUS_DEV.md`。
- [ ] **方案A 真机复验**（round 39 欠）：截屏任意 app → 双击背面 → 不点添加/选图直接 OCR 最近截图并钉锁屏；首次弹一次相册权限；拒绝/无截图回退手动选图不卡死；SideStore 重装后品牌图标需重 pin 才刷新。

## 候选优化（按收益/风险）
### A. 性能（P2/P3，round 40 顺延）
- [ ] **P2 卡片墙每帧 ~200 卡重建 + 每卡阴影** —— 仅当真机实测卡顿时才动；动前必出预览（脆弱、用户精调过）。可能手段：`catalogue.prefix(N)` 限流、把阴影换成预渲染、`drawingGroup()`。
- [x] ~~P3 方案A 双次有损 JPEG（PHImageManager 出图再 jpegData）~~ **round 43 已做**：`ScreenshotFetcher` 直接返回相册原始 data，HEIC/PNG→JPEG+缩放统一交 `ImagePreparer` 单次做（commit `e12caea`，分支 run `49706247451` 三 job 全绿）。
- [ ] P3 `PassStore.setField` 每次整文件 JSON 重写 → 防抖/合并写。
- [x] ~~P3 删除时 `rejectImportKey` O(n²)（读整个 Set→insert→写回）→ 增量。~~ **round 42 已做**：`AutoCollect.rejectImportKeys(_:)` 批量一次读改写，`delete(ids:)`/`deleteAllCompleted()` 改用；导入过滤改为一次读集合。实测写 349.9x、读 48.7x（CI 日志）。
- [x] ~~**P3 拒绝键集合只增不减**~~ **round 44 已做**：`rejectedImportKeys` 改插入有序数组 + 上限 `maxRejectedKeys=500`、超限淘汰最旧（安全：导入只检验即将发生事件的 key，旧 key 属已过去事件不会再拉取）；存储格式不变、旧数据免迁移；补 `testRejectKeysAreBoundedAndEvictOldest`。commit `7bfd938`，分支 run `49710317014` 三 job 全绿、**88 tests / 0 failures**（实测日志）。

### B. 功能（需研究 + 预览 + 拍板）
- [ ] 一屏多凭证（后端能力，deferred）。
- [ ] 按短信归类品牌（后端能力，deferred）。
- [ ] 天气卡（⏸️ 暂停：Open-Meteo 国内网络不通，需用户自备 key 的国内天气 API）。

### C. 工程质量
- [ ] 补自动化测试覆盖：持久化/导入拒绝键 round 42 补（6 个，81→87）、拒绝键有界化 round 44 补（87→88）、**ImagePreparer 图像归一化 round 45 补（5 个，88→93）**、**anchorDate/已过期分桶 round 46 补（2 个，93→95）**；仍缺 `RecognitionClient` 网络错误映射（URLError→unreachable / 非 HTTP→decoding / 状态码→http，需先注入 URLSession 才可测，属结构改动）、AutoCollect 前台同步编排、LiveActivity 编排。
- [ ] `NSAppTransportSecurity` 里的 `NSAllowsArbitraryLoads` 上架前必须删（见 known_issues）。
- [ ] 研究同类优秀项目（Apple Wallet / 第三方 pass app）→ research_notes.md，对照补差距。

## 本轮（round 46）实际动作
- 落地 round 41 标记「待审」的两项 + 纠正上一版预览对现状的两处误判（详见 research_notes Round 46）：①**锁屏过期兜底**——Widget 加 `isOver`（`isStale` 或 countdownEnd 已过）→ 卡褪中性灰、撤冻结倒计时、显「已过期」，灵动岛同步；②**列表「已过期」分组**——`PassTimeBucket` 加 `.expired`，`bucket()` 改用新 `Pass.anchorDate`（保留过去时间、镜像 countdownEnd 取字段）把过期票从无日期券的「随时」择出单列压暗段，沿用既有左滑核销。
- 属 **UI 档**：按分级门禁**只留分支 + 预览 + 暂存包，不自动合 main**。分支 `auto/r46-lockscreen-expiry`（commit `bddae0c`）dispatch run `49765603593` 被 macOS 容量取消→自动重试 `49768436285` 三 job 全绿、`Executed 95 tests, with 0 failures`，暂存 `喵卡-20261216-18-15.ipa`（3,227,512 B）。**待用户真机点头后才 ff 合 main + tag + 更新 stable_version.md。**
- 回滚：本轮未合 main，无需回滚，分支可直接弃；stable 仍 v1.0.4（`0e58408`）。
- 待真机验证点：锁屏卡过期后是否如期褪灰显「已过期」（钉一张已发车/已开场票观察）；列表「已过期」段是否把过期票从「随时」择出、行压暗、左滑核销可用。

## 上一轮（round 45）实际动作
- 先评估 A 区 P3「`PassStore.setField` 每次整文件 JSON 重写 → 防抖/合并写」：`setField` 是详情页人手速单次编辑、非循环热路径，文件就几十张卡编码毫秒级，**无实测瓶颈**；防抖反而引入「app 被杀前未落盘丢改动」风险并需耦合生命周期 → **判定不做**（先量再优化，不为零收益加风险）。
- 改选 C 区最高价值安全增量：`ImagePreparer.prepare` 是识别链路唯一图像归一化点（每张截图/拍照/相册/封面图都过、v1.0.2 刚改过），却零测试 → 新增 `Tests/ImagePreparerTests.swift` 5 个纯图像契约用例（模拟器可跑、零行为变更、不加抽象）。
- 分支 `auto/r45-imagepreparer-tests`（commit `0e58408`）dispatch run `49713053359` 三 job 全绿、实测 `Executed 93 tests, with 0 failures`，ff 合 main、tag `v1.0.4`、暂存 `喵卡-20261216-11-53.ipa`（3,220,181 B）。**纯测试版，app 二进制同 v1.0.3**。回滚点 tag `pre-r45-20261216` = `83542ba`。
