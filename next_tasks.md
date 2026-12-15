# 下一轮待办 · next_tasks.md

> 排序维度（指令要求）：用户价值 · 严重度 · 性能收益 · 难度 · 风险。优先高收益、风险可控。

## 待用户拍板才能动（阻塞项）
- [x] **自主度边界**（round 41 已拍板）：①形态=无人值守定时任务（qoder_cron id `0ffa13bb-01aa-4f70-bef2-c00135e2ad54`，每日 03:00，本机 local，独立会话，Full Access）；②发版=分级门禁（CI 可验证非 UI 自动合 main+暂存包；UI/动效绝不自动合，只留分支+预览+等真机点头）。协议见 `AUTONOMOUS_DEV.md`。
- [ ] **方案A 真机复验**（round 39 欠）：截屏任意 app → 双击背面 → 不点添加/选图直接 OCR 最近截图并钉锁屏；首次弹一次相册权限；拒绝/无截图回退手动选图不卡死；SideStore 重装后品牌图标需重 pin 才刷新。

## 候选优化（按收益/风险）
### A. 性能（P2/P3，round 40 顺延）
- [ ] **P2 卡片墙每帧 ~200 卡重建 + 每卡阴影** —— 仅当真机实测卡顿时才动；动前必出预览（脆弱、用户精调过）。可能手段：`catalogue.prefix(N)` 限流、把阴影换成预渲染、`drawingGroup()`。
- [ ] P3 方案A 双次有损 JPEG（PHImageManager 出图再 jpegData）→ 直接取原始 data 或单次编码。
- [ ] P3 `PassStore.setField` 每次整文件 JSON 重写 → 防抖/合并写。
- [x] ~~P3 删除时 `rejectImportKey` O(n²)（读整个 Set→insert→写回）→ 增量。~~ **round 42 已做**：`AutoCollect.rejectImportKeys(_:)` 批量一次读改写，`delete(ids:)`/`deleteAllCompleted()` 改用；导入过滤改为一次读集合。实测写 349.9x、读 48.7x（CI 日志）。
- [ ] **P3 拒绝键集合只增不减**：每删一条日程就往 `rejectedImports` 永久追加一个键，几年后会到几千条（UserDefaults 体积 + 每次导入一次全量解码）。候选：按写入顺序保留最近 N 条（需要存时间戳）或改成每键一个布尔项。**纯数据层、CI 可验证**，适合下一轮自主做。

### B. 功能（需研究 + 预览 + 拍板）
- [ ] 一屏多凭证（后端能力，deferred）。
- [ ] 按短信归类品牌（后端能力，deferred）。
- [ ] 天气卡（⏸️ 暂停：Open-Meteo 国内网络不通，需用户自备 key 的国内天气 API）。

### C. 工程质量
- [ ] 补自动化测试覆盖：**持久化/导入拒绝键已在 round 42 补上（6 个，81→87）**；仍缺识别管线（RecognitionClient 解码之外的错误路径）、AutoCollect 前台同步编排、LiveActivity 编排。
- [ ] `NSAppTransportSecurity` 里的 `NSAllowsArbitraryLoads` 上架前必须删（见 known_issues）。
- [ ] 研究同类优秀项目（Apple Wallet / 第三方 pass app）→ research_notes.md，对照补差距。

## 本轮（round 42）实际动作
- 选中 A 区 P3「删除时拒绝键 O(n²)」（纯数据层、CI 可验证、不动 UI）+ C 区测试补强，一起做：批量写 API、导入过滤一次读集合、`PassStore.init(directory:)` 测试隔离、6 个新测试 + 1 个计时探针（量完即撤）。
- 分支 `auto/r42-reject-key-batching` 两次 dispatch 全绿（含探针的 88 tests 与撤探针后的 87 tests），据此快进合并到 main `2bc142d`。
- main ref 的 macOS job 连续三次被 runner 容量取消（见 known_issues），侧载包改由**同一 commit** 的分支 run 产物暂存。
