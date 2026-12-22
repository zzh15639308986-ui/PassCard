# 下一轮待办 · next_tasks.md

> 排序维度（指令要求）：用户价值 · 严重度 · 性能收益 · 难度 · 风险。优先高收益、风险可控。

## 待用户拍板才能动（阻塞项）
- [x] **自主度边界**（round 41 已拍板）：①形态=无人值守定时任务（qoder_cron id `0ffa13bb-01aa-4f70-bef2-c00135e2ad54`，每日 03:00，本机 local，独立会话，Full Access）；②发版=分级门禁（CI 可验证非 UI 自动合 main+暂存包；UI/动效绝不自动合，只留分支+预览+等真机点头）。协议见 `AUTONOMOUS_DEV.md`。
- [ ] **方案A 真机复验**（round 39 欠）：截屏任意 app → 双击背面 → 不点添加/选图直接 OCR 最近截图并钉锁屏；首次弹一次相册权限；拒绝/无截图回退手动选图不卡死；SideStore 重装后品牌图标需重 pin 才刷新。
- [ ] **round 46 的 UI 改动等真机点头**（分支 `auto/r46-lockscreen-expiry`，commit `bddae0c`，CI run `49768436285` 三 job 全绿 / 95 tests，已暂存 `喵卡-20261216-18-15.ipa`）：锁屏过期兜底（卡褪灰 + 撤冻结倒计时 + 显「已过期」，灵动岛同步）+ 列表「已过期」分组。复验点：钉一张已发车/已开场票看锁屏是否褪灰显「已过期」；列表「已过期」段是否把过期票从「随时」择出、行压暗、左滑核销可用。**按分级门禁绝不自动合 main**，点头后才 ff 合并 + tag。注意该分支基于 v1.0.4，合并时要与 main 上 round 47 的文档改动对齐。

- [ ] **超时预算错配怎么修**（round 49 实测发现，三个选项都属行为改动，故未自主执行）：手机 `RecognitionClient.timeout=90s` vs 后端单次 Ark 调用最坏 137.5s、`pipeline` 最多 3 次调用 → 最坏约 412.5s；一次瞬时 5xx 重试就会让手机先放弃，而它映射到 `.unreachable`，用户看到「连不上后端，检查 Wi-Fi/防火墙」——后端其实可达且仍在跑、仍在花 token（误诊 + 白花钱）。选项：①手机 timeout 提到 ~180s（等待体感变化，需真机点头）；②压后端预算（如 `timeout=25 / retries=1`，瞬时抖动更易直接失败）；③给整次识别一个跨调用共享的截止时间（最正确，需改 `pipeline`+`ark` 调用约定）。详见 `known_issues.md`；round 49 已用 `default-retry-budget` 检查把 (45, 2, 1.5) 钉住。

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
- [ ] 补自动化测试覆盖：持久化/导入拒绝键 round 42 补（6 个，81→87）、拒绝键有界化 round 44 补（87→88）、ImagePreparer 图像归一化 round 45 补（5 个，88→93）、RecognitionClient 传输层 round 47 补（12 个，93→105）、**后端 server.py HTTP 层 round 48 补（13 个契约检查，与 iOS 侧互为镜像，本地+CI 双实测全绿）**；- [x] ~~`ark.py` 传输层~~ **round 49 已做**：`ArkClient` 加 `transport`/`sleep` 带默认值注入点（两个调用点一行没改）+ 新增 `backend/test_ark.py` 15 个契约用例（400 不重试 / 429·5xx·URLError·Timeout 按 `backoff**attempt`=[1,1.5] 重试满 `retries+1` 次 / 503 后第二次成功仍出卡 / usage 跨调用累计且跳过非数字 / 5 种畸形响应→ArkError / 默认重试预算 / `load_env_file` 现有环境优先·去引号·BOM·只回键名 / `encode_image` 字节往返 / `thinking:{disabled}` 必须上线）。顺带修 2 处会变裸 500 的边界（顶层非 dict 响应、`content: null`）+ 错误详情先抹密钥再截断 400 字。**变异探针 7/7 被抓、exit=1**。commit `3c5969a`，分支 run `50878266030` 三 job 全绿一次过。
- [x] ~~`pipeline.py` 的缓存 TTL/损坏缓存文件分支~~ + ~~`passes.py` 的 `normalise_fields` 全类型覆盖~~ **round 50 已做**：`backend/test_cache.py`（11 检查）与 `backend/test_passes.py`（13 检查），顺带修 6 处实测缺陷（详见「本轮实际动作」）。**变异探针 11/11 被抓、exit=1**。commit `156b0db`，分支 run `51150297179`（attempt 1 `sideload-ipa` 容量取消 → `rerun-failed-jobs` → attempt 2 三 job 全绿）。
- [ ] 仍缺 AutoCollect 前台同步编排（剪贴板拾取 / 日历静默导入 / 回 App 自动钉 / 每日定时钉的去重与拒绝键交互，需先给 EventKit、UserDefaults 抽注入点）、LiveActivity 编排、`prompts.py` 的提示词回归（需真 key 才能验，暂不可本机验）、`measure.py` 的计费口径。
- [ ] `NSAppTransportSecurity` 里的 `NSAllowsArbitraryLoads` 上架前必须删（见 known_issues）。
- [ ] 研究同类优秀项目（Apple Wallet / 第三方 pass app）→ research_notes.md，对照补差距。

## 本轮（round 50）实际动作
- 选 round 48/49 都记下的 C 区剩余缺口里**本机可全量验证**的两项：`pipeline.py` 的缓存分支（TTL / 损坏文件 / 写失败）与 `passes.py` 的 `normalise_fields`+`validate` 全类型覆盖。选它俩的理由和前两轮一样：`backend/` 是仓库里唯一能在 Windows 本机跑完的部分，迭代零 macOS 分钟。
- **先探针后改码**：写一次性 `backend/_probe_r50.py`，把 12 种畸形输入直接喂给现有函数，**实测复现出 6 处真缺陷**才动手（探针跑完即删）：①`validate` 把「空字符串的可选字段」判成结构性错误——模型对截图里没有的字段就是回 `""`，而 `normalise_fields` 本来会丢掉它 → 白花一次付费 repair 调用，修不好就 `ok=False`→HTTP 422→**一张读得懂的卡在手机上显示为识别失败**；②全角 `￥`(U+FFE5) 只有 `normalise_fields` 认、`validate` 判「不是数字」（中文截图最常见写法）；③epoch **毫秒**（模型确实会吐）在 Windows 实测抛 `OSError: [Errno 22]`，而两处调用点只 catch `ValueError` → 逃出 `recognize()` 变**裸 500**；④`bool` 被当 int 时间戳，`True` 静默解析成 1970 年且判合法；⑤缓存文件半写（`JSONDecodeError`）/ 是数组（`TypeError`）/ 是 `{}`（当命中回给手机一份没有 `type`/`fields` 的 body）——**缓存文件不自愈，那张截图从此永久 500**；⑥写缓存失败（`cache_dir` 指向已有文件 → `FileExistsError`）会把**已经付费拿到的好结果**一起丢掉，且 mtime 在未来时 `time.time()-mtime` 是大负数、永远 `> ttl` 不成立 → 过期条目被永久当新鲜。
- **修法选最小结构改动，而不是逐个打补丁**：抽 `is_blank()` 与 `parse_number()` 让 `validate`/`normalise_fields` **共用同一套判决**（否则同一个 bug 会再长回来）；epoch 用显式 `EPOCH_MIN/MAX` 区间兜底并把 `OSError/OverflowError` 统一转 `ValueError`，判决不再依赖平台 C 库；缓存改**临时文件 + `os.replace` 原子落盘**（Windows/POSIX 都原子）、读取全容错退化为 miss、写失败只吞掉不影响主路径、`age<0` 判过期。
- **评估过但故意没做**：按数字位数猜「毫秒→秒」自动换算——猜错会把日期**静默**挪几十年，比一个 500 更难查，宁可明确报错；把 `NUMBER_NOISE` 扩到 `元`/全角逗号——没有实测缺陷，不制造无意义改动（已记进 `research_notes.md` 作未来候选）。
- **一处诚实性返工**：我最初在代码注释里写了「Linux 会接受 epoch 毫秒并得出公元 57871 年」，那是**推断不是实测**。查证官方文档（`fromtimestamp` 接受范围依赖平台）+ 一次独立实测记录后，把注释改成只写「本机 Windows 实测 OSError」+「范围平台相关」，作为 `156b0db` 提交，并**为此重跑了一整个 CI 周期**，保证发布 commit 与门禁 run 一一对应。
- **变异探针证明测试会咬人**：注入 11 个真实变异逐个复跑，**11/11 被点名的检查抓到、退出码均为 1**。第一轮探针有 4 个变异显示 `(none)`——因为变异让某个检查抛异常（traceback 到 stderr）而不是打 FAIL 行，一个检查崩掉会掩盖其余的；修法是给两个新 `run()` 加逐检查 `try/except`，把崩溃也计成 FAIL。M11（把原子写退回直接 `open(path,'w')`）只有 `interrupted-write-keeps-the-previous-entry` 一条抓得到——原子性靠「文件是否存在/内容是否完整」是测不出来的，必须靠「写一半时旧条目还在」。
- **CI 遇到一次容量取消，按新判据处置**：分支 dispatch run `51150297179` attempt 1，`backend-tests` 12s 成功、`ios-build-and-test` steps=12 成功，唯独 `sideload-ipa` `steps=0`、排队 19:33:27→19:48:29=**15m02s** 被取消——这就是 round 47 记下的 macOS 容量取消指纹，且**首次实测到它只打一个 job、同胞 job 照样跑成**。处置用 `POST /actions/runs/<id>/rerun-failed-jobs`（返回 **201**，只重跑被取消的那个 job、保留已绿结论），attempt 2 三 job 全绿（`sideload-ipa` steps=10）。发版脚本随后独立复核：三个点名 job 必须 `status=completed`+`conclusion=success`+`steps>0`，并做 ff 合并的祖先关系检查——第一次尝试发布时被正确拒绝（当时判据只看 completed，被 `cancelled` 漏过；这也是为什么脚本必须自己复核，不能信驱动脚本的退出码：那一轮 bash 退出码是 0，因为管道最后一条命令是 `grep`）。
- **验证顺序**：本地 `py test_pipeline.py` 先跑绿（30 用例 + 13 server + 15 ark + 13 passes + 11 cache = **82 项**，并实测失败路径 exit 1、`py -m compileall -q` exit 0、CI 的密钥/隐私扫描本地预跑 clean）→ 推分支 dispatch → 复核绿 → ff 合 main（`156b0db`）、tag `v1.0.8`、暂存 `喵卡-20261223-03-58.ipa`（3,220,364 B，sha256 前缀 `b1d984830e9584eb`）到 `~/Desktop/PASSCARD`（现 10 个包）与 `~/Desktop/ipa`（现 42 个包），脚本在目标路径已存在时直接拒绝，**历史包一个没动**。回滚点 tag `pre-r50-20261223` = `13aa8aa`（本地）。
- **实测两包内 `Payload/PassCard.app/PassCard` sha256 前缀均为 `dd349e651b849ddf`、均 3,082,784 B → app 二进制与 v1.0.6/v1.0.7 逐字节相同**（Widget `.appex` 在、`Assets.car` 在、222 个 zip 条目），无任何视觉/交互变化，不触发「等真机点头」。
- **评估过但没做**：超时预算错配的三个修法都属行为改动（仍等用户拍板，见顶部）；AutoCollect 编排测试（需先抽 EventKit/UserDefaults 注入点，结构改动大）；round 46 UI 项（门禁禁止自动合，仍等点头）。

## 上一轮（round 49）实际动作
- 选 round 48 自己记下的下一步候选：`ark.py` 是**唯一花钱的路径**，也是真机「识别失败」的最终来源，而它的重试次数、瞬时状态码判定（`<500 且 !=429` 立即放弃）、错误详情长度、token 累计口径（`measure.py` 按它算账）此前**零覆盖**。先加 `transport`/`sleep` 两个带默认值的注入点（默认即真函数，`server.py`/`measure.py` 调用点一行没改），再补 `backend/test_ark.py` 15 个契约用例，挂进 `test_pipeline.py` 入口（PAT 无 `workflow` scope，CI 入口不变）。
- **测试顺手挖出 2 个真 bug 并修掉**：①Ark 返回顶层非 dict（如 JSON 数组）时 `_accumulate` 先 `data.get()` 抛 `AttributeError` → 服务端裸 500；②`content: null` 时 `complete_text` 的 `.strip()` 抛 `AttributeError`，而分类器是每次识别的**第一跳**。两者现在都归为可诊断的 `ArkError`（→502 带原文）。守卫统一放在 `_post`（字节变 Python 的那一刻），一处覆盖所有下游。
- **隐私加固**：HTTP 错误详情改为「先抹 API key、再截断 400 字」（顺序不能反，否则跨界的 key 会残留在末尾）。这段文本的去向是 502 body → iOS 弹窗 + 服务端日志；CI 的 `git grep` 密钥扫描只查已提交内容，查不到运行时回显。
- **变异探针证明测试会咬人**：注入 7 个真实变异逐个复跑，**7/7 被点名的检查抓到、退出码均为 1**，跑完还原并复跑全套（30 cases + 13 checks + 15 checks 全绿）。
- **验证顺序**：本地 `py test_pipeline.py` 先跑绿（并实测失败路径 exit 1、`compileall` 过、CI 的密钥扫描正则本地预跑 clean）→ 推分支 dispatch → CI **一次过**三 job 全绿（run `50878266030`，实测日志 iOS `Executed 105 tests, with 0 failures` + `** TEST SUCCEEDED **`、后端 `15 checks: 15 passed, 0 failed`），没有触发容量取消。
- ff 合 main（`3c5969a`）、tag `v1.0.7`、暂存 `喵卡-20261222-03-27.ipa`（3,220,368 B，sha256 前缀 `942a7cb22a56f9b0`）到 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。回滚点 tag `pre-r49-20261222` = `94e51e9`（本地）。**实测两包内 `Payload/PassCard.app/PassCard` sha256 前缀均为 `dd349e651b849ddf`、均 3,082,784 B → app 二进制与 v1.0.6 逐字节相同**，无任何视觉/交互变化，不触发「等真机点头」。
- **评估过但没做**：超时预算错配的三个修法都属行为改动（详见 `known_issues.md` 与本文件顶部拍板项），按协议不自主执行；AutoCollect 编排测试（需先抽 EventKit/UserDefaults 注入点，结构改动大）；round 46 UI 项（门禁禁止自动合，仍等点头）。

## 上一轮（round 48）实际动作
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
