# 下一轮待办 · next_tasks.md

> 排序维度（指令要求）：用户价值 · 严重度 · 性能收益 · 难度 · 风险。优先高收益、风险可控。

## 待用户拍板才能动（阻塞项）
- [x] **自主度边界**（round 41 已拍板）：①形态=无人值守定时任务（qoder_cron id `0ffa13bb-01aa-4f70-bef2-c00135e2ad54`，每日 03:00，本机 local，独立会话，Full Access）；②发版=分级门禁（CI 可验证非 UI 自动合 main+暂存包；UI/动效绝不自动合，只留分支+预览+等真机点头）。协议见 `AUTONOMOUS_DEV.md`。
- [ ] **方案A 真机复验**（round 39 欠）：截屏任意 app → 双击背面 → 不点添加/选图直接 OCR 最近截图并钉锁屏；首次弹一次相册权限；拒绝/无截图回退手动选图不卡死；SideStore 重装后品牌图标需重 pin 才刷新。
- [ ] **round 46 的 UI 改动等真机点头**（分支 `auto/r46-lockscreen-expiry`，commit `bddae0c`，CI run `49768436285` 三 job 全绿 / 95 tests，已暂存 `喵卡-20261216-18-15.ipa`）：锁屏过期兜底（卡褪灰 + 撤冻结倒计时 + 显「已过期」，灵动岛同步）+ 列表「已过期」分组。复验点：钉一张已发车/已开场票看锁屏是否褪灰显「已过期」；列表「已过期」段是否把过期票从「随时」择出、行压暗、左滑核销可用。**按分级门禁绝不自动合 main**，点头后才 ff 合并 + tag。注意该分支基于 v1.0.4，合并时要与 main 上 round 47 的文档改动对齐。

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
- [x] ~~补 `RecognitionClient` 网络错误映射~~ **round 47 已做**：注入 `session: URLSession = .shared` 后补 12 个传输契约用例（93→105），覆盖请求形状 / 200 与 422 都算可用 / 5xx→`.http` 带后端 message / 空 body→「（空响应）」/ 超长 body 截断 300 / 坏 JSON→`.decoding` / `URLError`→`.unreachable` + LAN 排查文案 / `checkHealth` 四分支。commit `5aec2c8`，分支 run `49891996848` 三 job 全绿。
- [ ] 补自动化测试覆盖：持久化/导入拒绝键 round 42 补（6 个，81→87）、拒绝键有界化 round 44 补（87→88）、ImagePreparer 图像归一化 round 45 补（5 个，88→93）、RecognitionClient 传输层 round 47 补（12 个，93→105）、**后端 server.py HTTP 层 round 48 补（13 个契约检查，与 iOS 侧互为镜像，本地+CI 双实测全绿）**；仍缺 AutoCollect 前台同步编排（剪贴板拾取 / 日历静默导入 / 回 App 自动钉 / 每日定时钉的去重与拒绝键交互，需先给 EventKit、UserDefaults 抽注入点）、LiveActivity 编排、`ark.py` 传输层（同 round 47 思路给 `urlopen` 开注入点，本机可全量验证）。
- [ ] `NSAppTransportSecurity` 里的 `NSAllowsArbitraryLoads` 上架前必须删（见 known_issues）。
- [ ] 研究同类优秀项目（Apple Wallet / 第三方 pass app）→ research_notes.md，对照补差距。

## 本轮（round 48）实际动作
- 选 C 区剩余缺口中唯一「本机可全量验证」的项：后端 `server.py` HTTP 层（手机唯一后端入口）此前零覆盖，而它的响应形状（422 带结果体、5xx 带 `error`、401 文案）与 iOS `RecognitionClientTests` 互为镜像——只钉一端拦不住两端一起漂移。新增 `backend/test_server.py` 13 个契约检查（真实 `ThreadingHTTPServer` 临时端口 + 假 pipeline，离线、无 Ark key、全局状态用后还原），并挂进 `test_pipeline.py` 的 `__main__`（PAT 无 `workflow` scope 改不了 ci.yml，CI 入口保持不变）。
- **验证顺序**：本地 `py test_pipeline.py` 先跑绿（30 用例 + 13 检查、失败路径 exit 1、compileall 过）→ 推分支 dispatch → CI **一次过**三 job 全绿（run `50778260918`，实测日志 iOS `Executed 105 tests, with 0 failures` + 后端 `13 checks: 13 passed, 0 failed`），没有触发容量取消。
- ff 合 main（`38231c6`）、tag `v1.0.6`、暂存 `喵卡-20261221-18-23.ipa`（3,220,370 B，sha256 前缀 `e102956a38b6ef0e`）到 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`。回滚点 tag `pre-r48-20261221` = `47fcbb4`（本地）。
- **纯后端测试改动**：Swift 源码零变更、后端不进 ipa → app 二进制同 v1.0.5，无任何视觉/交互变化，不触发「等真机点头」。
- **评估过但没做**：AutoCollect 编排测试（需先抽 EventKit/UserDefaults 注入点，结构改动大，收益待评估）；`ark.py` 传输层注入点（候选下一轮，同法本机可验）；round 46 UI 项（门禁禁止自动合，仍等点头）。

## 上一轮（round 47）实际动作
- 选 C 区最高价值的非 UI 项：`RecognitionClient` 是手机↔后端**唯一**网络通道，「后端没跑 / 不在同一 Wi-Fi / 防火墙拦了 / 地址填错」是真机最常见失败，而既有测试只覆盖 JSON 解码、传输层零覆盖 → 先给它加可注入的 `session: URLSession = .shared`（默认值不变、两个既有调用点不动，属最小结构改动），再补 `Tests/RecognitionClientTests.swift` 12 个契约用例（stub 走 ephemeral config 的 `protocolClasses`，不注册全局协议、不需要真后端）。
- **评估过但没做**：给 `PassStore.setField` 加防抖（round 45 已判定不做）；卡片墙 P2（UI 档 + 需真机实测帧率）；round 46 的 UI 项（门禁禁止自动合，仍等点头）。
- CI 三次尝试才拿到绿：`49881585179`、`49885014705` attempt 1 两个 macOS job 排队 **15m02s、`steps=0`** 被容量取消（非代码错）；attempt 2（rerun-failed-jobs）真跑起来，测试文件两处 `XCTAssertEqual(try await …)` 编译失败（autoclosure 不支持并发）→ 把 await 提到局部变量（commit `5aec2c8`）→ dispatch run `49891996848` 三 job 全绿、实测 `Executed 105 tests, with 0 failures`。
- ff 合 main（`5aec2c8`）、tag `v1.0.5`、暂存 `喵卡-20261217-04-15.ipa`（3,220,365 B，sha256 前缀 `bab2b142ce6e0d56`）到 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`。回滚点 tag `pre-r47-20261217` = `22ff7c7`（本地）。
- 本版 app 二进制与 v1.0.4 **不同**（多一个存储属性），但行为一致（默认 `.shared`），无任何视觉/交互变化 → 不触发「等真机点头」。
