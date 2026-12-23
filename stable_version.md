# 当前稳定版本 · stable_version.md

## v1.0.9（当前稳定，= round 51 产物，2026-12-24）
- **Git**：`main` @ `537c451`，tag `v1.0.9`（已推 origin，与 v1.0.4…v1.0.8 同惯例）；本轮回滚检查点 tag `pre-r51-20261224` = `6f74212`（本地）。分支 `auto/r51-repair-field-loss` 保留（单 commit `537c451`）。
- **侧载包**：`喵卡-20261224-03-34.ipa`，3,220,359 B，sha256 前缀 `fdcc815bf24e17da`，已落 `~/Desktop/PASSCARD`（现 11 个包）与 `~/Desktop/ipa`（现 41 个包），历史包一个没动（脚本在目标路径已存在时直接拒绝）。**app 二进制与 v1.0.6/v1.0.7/v1.0.8 逐字节相同**——实测该包内 `Payload/PassCard.app/PassCard` sha256 前缀 `dd349e651b849ddf`、3,082,784 B；Widget `.appex` 在位、`Assets.car` 在位、包内 222 个条目。本轮纯后端改动，后端不进 ipa。命名沿用目录里既有的 `yyyymmdd-hh-mm` 风格。
- **CI**：分支 ref dispatch run `51418672323`，**一次过三 job 全绿、无容量取消**（`ios-build-and-test` steps=12、`sideload-ipa` steps=10、`backend-tests` steps=8，均 attempt 1 `status=completed`/`conclusion=success`）。发版脚本**独立复核**了「三 job `conclusion=success` 且 `steps>0`」+「main 是 `537c451` 的祖先（可 ff）」，`GATE_VERDICT=GREEN` 后才合并——不信驱动脚本的退出码（round 50 的教训）。侧载包取自该 run 的 `PassCard-unsigned-ipa` 产物（zip 3,176,628 B）；main 为 fast-forward 合并，tree 与该 run 完全一致。合并后 main 自己的 run `51419914159`（同一 sha）已排队，按 round 49 的教训**等它跑完再推文档**，避免 `concurrency` 自我抢占把 main 弄成红。
- **测试**：iOS 侧 **105 tests / 0 failures** + `** TEST SUCCEEDED **`（实测自 `ios-build-and-test` 日志；未改 Swift 故计数与 v1.0.8 相同）；后端侧 **30 个 pipeline 用例 + 13 个 server + 15 个 ark + 13 个 passes + 11 个 cache + 新增 16 个 repair 契约检查 = 98 项全部通过**（实测自 `backend-tests` 日志，本地 py3.12 与 CI ubuntu 3.12 双重实测；日志里那条 `Traceback` 是 round 48 `test_server.py` 假管线故意抛的 `synthetic crash`）。
- **本轮改动（后端 `pipeline.py`：1 处实测缺陷修复 + 16 个新契约检查）**——先探针实测复现，不是推测：
  - **付费的 repair 轮会把第一次已正确读出的字段整份删掉，而且这份残缺卡还会被缓存**。实测：第一次抽取拿到 `{train_no:"G102", depart_at:"11月28日下午两点半", from_station:"上海虹桥", seat:"07车09F号"}`（只有日期是结构性错误 → 该修），repair 只回 `{depart_at:"2026-11-28T14:00:00"}`；旧代码用「结构错误条数 1→0」判接受，然后 `fields = repaired` **整份替换** → 卡片只剩一个日期，`ok=true`，并被写进缓存（第二次直接 `cache_hit` 回同一份残缺卡，24h 内不会自愈）。同一实测在 subscription 上更隐蔽：`price:"￥25.00"` 被 repair 丢掉后**连一条 warning 都没有**。
  - 这不是罕见畸形输入：`prompts.repair_user` 自己就写着「只修正上面列出的问题；**截图里没有的字段保持省略**，不要为了凑齐字段而编造值」——模型在第二轮重读不到某个字段时，按指令就会省略它。也就是说**提示词的正确行为会触发管线的错误处理**。
  - **修法**：新增 `merge_repair(original, repaired)`——repaired 的**非空**值覆盖、原值填补它漏掉的键（合并是并集，repair 只能「加/改」不能「删」）；验收判据改为**对合并后真正要交付的那个对象**跑 `validate`，只有结构错误**净减少**才接受；被恢复的键写进 warnings（`repair omitted train_no, from_station, seat, kept the first extraction`）便于在 `measure.py` 报告里观测。顺带把「missing required field」前缀抽成 `MISSING_PREFIX` 常量 + `split_errors()`，消掉三处字符串字面量重复（前缀一旦漂移，缺字段就会被当结构性错误 → 白花 repair 调用，现在 `every-type-splits-its-own-errors-the-same-way` 会红）。
- **测试**：新增 `backend/test_repair.py` 16 个契约检查——repair 不得删/不得置空已读对的字段（含必填与数字字段）、恢复的字段必须在 warnings 里点名、repair **可以**新增字段也可以替换它被要求修的值（防止修过头变成「忽略 repair」）、无净改进一律拒绝（省略坏字段 = 没改进；修好一个又弄坏另一个 = 没改进）、传输失败与不可解析载荷都不得损坏原结果、缺失必填字段单独出现永不触发付费 repair、9 种票型的空对象都只产生 missing 类错误、`merge_repair` 单元语义（并集 + 不被空值覆盖 + 不改入参）、以及**被缓存的那份必须是完整卡**。核心不变式由 `the-served-object-is-the-one-that-was-validated` 在 8 个场景上统一钉住：`ok=true` ⟹ 交付出去的 fields 再无结构性错误。harness 逐检查 `try/except`，单个检查崩溃不会掩盖其余。因 PAT 无 `workflow` scope，照旧挂进 `test_pipeline.py` 的 `__main__`（+3 行），CI 入口不变。
- **测试有效性已用变异探针实测**：注入 10 个真实变异，**10/10 都被点名的检查抓到、退出码均为 1**，还原后连跑 3 次全套仍 98 项全绿（确定性已验）。M1（交付 repaired 而非合并结果）、M2（对 repaired 而非合并结果做验收）各被 4 条检查抓到；M4（合并时不过滤空值）被 `repair-cannot-blank-a-required-field` + `merge-repair-is-a-union-that-never-blanks` 抓到；M7（接受 repair 后沿用旧的 missing 清单）只有新增的 `a-repair-that-fills-a-missing-field-is-not-reported-as-missing` 抓得到——它钉的是「响应里说某字段缺失、而卡上其实有它」这种自相矛盾的诊断。**探针本身也踩到一个坑**：M4 第一版的替换串少写一个 `}`，生成的是语法错而不是合法变异（exit=1 但一条 FAIL 都没打印），修正后才算数——变异探针必须先确认变异体能跑起来，否则「被抓到」是假的。
- **质量理由**：repair 是整条识别管线里**唯一「已经花钱、还要再花一次钱」的分支**，它的验收判据同时决定两件事：手机上那张卡显示什么、以及这张截图接下来 24h 是否免费（被接受的结果会进缓存）。旧判据判的是模型回来的原始载荷、交付的也是那份载荷，两者一致但**允许信息净丢失**；新判据判的就是交付物本身。
- **质量门禁**：纯后端改动（app 二进制逐字节同 v1.0.6/v1.0.7/v1.0.8，实测 Mach-O sha256 前缀一致），无任何视觉/交互/app 行为变化 → 不触发「等真机点头」；iOS 既有 105 测试仍绿；后端 98 项全绿（本地 + CI 双实测，失败路径 exit 1 也验过）；`compileall` exit 0；CI 的密钥/隐私扫描本地预跑 clean（`git ls-files` 无 `.env`/`*-real.json`、`git grep` 无 `ark-` 密钥模式）；构建与打包正常（widget 扩展 + Assets.car 校验步全过）；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率；round 46 的 UI 改动仍在分支 `auto/r46-lockscreen-expiry` 等真机点头；**超时预算错配**（手机 90s vs 后端最坏 137.5s × 最多 3 次）仍待用户拍板。**本轮新实测出一个下一轮候选**：fallback 分支的重抽取政策与 repair 分支相反——通用提示词已给出可用卡、唯一问题是「截图确实没有的必填字段」时，管线仍会多花一次付费重抽取（实测 calls=3，最终字段与 fallback 那份完全相同），详见 `research_notes.md`；这是行为改动 + 需要先定政策，本轮刻意没动。

## v1.0.8（= round 50 产物，2026-12-23）
- **Git**：`main` @ `156b0db`，tag `v1.0.8`；本轮回滚检查点 tag `pre-r50-20261223` = `13aa8aa`（本地）。分支 `auto/r50-coercion-cache-hardening` 保留（含 `a9563e6` 代码 + `156b0db` 注释修正两个 commit）。
- **侧载包**：`喵卡-20261223-03-58.ipa`，3,220,364 B，sha256 前缀 `b1d984830e9584eb`，已落 `~/Desktop/PASSCARD`（现 10 个包）与 `~/Desktop/ipa`（现 42 个包），历史包一个没动。**app 二进制与 v1.0.6/v1.0.7 逐字节相同**——实测该包内 `Payload/PassCard.app/PassCard` sha256 前缀 `dd349e651b849ddf`、3,082,784 B；Widget `.appex` 在位、`Assets.car` 在位、包内 222 个条目。本轮纯后端改动，后端不进 ipa。
- **CI**：分支 ref dispatch run `51150297179`。attempt 1：`backend-tests`（ubuntu，steps=8）12 秒 success、`ios-build-and-test`（macos-15，steps=12）success，而 `sideload-ipa` **steps=0、19:33:27→19:48:29=15m02s 被容量取消**（round 47 记下的指纹，非代码错）→ `POST rerun-failed-jobs`（返回 **201**，只重跑被取消的 job、已绿结论保留）→ attempt 2 `sideload-ipa` steps=10 **success**。**三 job 全绿，无空 job**。侧载包取自该 run 产物；main 为 fast-forward 合并，tree 与该 run 完全一致。
- **测试**：iOS 侧 **105 tests / 0 failures** + `** TEST SUCCEEDED **`（实测自 `ios-build-and-test` 日志 `Executed 105 tests, with 0 failures`；未改 Swift 故计数与 v1.0.7 相同）；后端侧 **30 个 pipeline 用例 + 13 个 server HTTP 契约检查 + 15 个 ark 传输契约检查 + 新增 13 个 passes 强制转换契约检查 + 新增 11 个 pipeline 缓存契约检查 = 82 项全部通过**（实测自 `backend-tests` 日志，本地 py3.12 与 CI ubuntu 3.12 双重实测）。
- **本轮改动（后端 `passes.py` + `pipeline.py`：6 处实测缺陷修复 + 24 个新契约检查）**——全部由一次性探针**实测复现**后才修，不是推测：
  - ①**空字符串可选字段白花一次付费 repair 调用**：模型对截图里没有的字段常回 `""`，`validate` 把 `arrive_at: ""` 判成结构性错误（不以 `missing required field` 开头）→ `pipeline` 触发一轮 repair（花钱），修不好就 `ok=False` → 422，而 `normalise_fields` 本来就会把这个字段直接丢掉。现在 `validate` 的 required/enum/datetime/number 四支统一走新的 `is_blank`。
  - ②**全角 `￥`(U+FFE5) 被判非数字**：`validate` 只抹半角 `¥`(U+00A5)，`normalise_fields` 两个都抹 → `"￥39.9"`（中文截图常见写法）两侧判决相反，代价同上。两侧改用同一个 `parse_number`（噪声集 = 两侧原有的并集 `,`/`¥`/`￥`，不扩大）。
  - ③**epoch 毫秒在 Windows 抛 `OSError` 变裸 500**：实测 `parse_datetime(1764300000000)` → `OSError: [Errno 22] Invalid argument`，而两个调用点只 `except ValueError` → 逃出 `recognize()` → 服务端 500 `internal:`。官方文档明确 `fromtimestamp` 的可接受范围**依赖平台**，故加显式 `EPOCH_MIN=0`/`EPOCH_MAX=4102444800`（2100-01-01）区间，并把 `OSError`/`OverflowError` 统一转成 `ValueError`，判决不再依赖平台。**没有**采用「按位数猜单位自动换算」——猜错会把日期悄悄挪到另一天，比 500 更坏；改为落入既有的「结构性错误 → repair 一轮」让模型自己重述。
  - ④**`bool` 被当成 int 时间戳**：`depart_at: true` 此前静默变成 1970-01-01 且 `validate` 判它合法。现在显式拒绝。
  - ⑤**半写缓存文件让该截图永久 500**：实测截断文件 → `json.load` 抛 `JSONDecodeError` 逃出 `recognize()`；顶层非 dict（数组/字符串）→ `dict(cached)` 抛 `TypeError`；`{}`/缺 `type` → 不抛异常但被当命中回给手机，那份 body 没有 `type`/`fields`，iOS 侧解码失败。缓存文件不会自愈，用户只能手删 `backend/.cache`。改为**写临时文件 + `os.replace` 原子落盘**，读取全容错、形状不对就退化为 miss。
  - ⑥**写缓存失败会连好结果一起丢 + mtime 在未来算「永远新鲜」**：实测 `cache_dir` 指向一个已存在的文件 → `os.makedirs` 抛 `FileExistsError` → 已付费的好结果被丢弃变 500；现在写失败只吞掉（缓存是优化，不能毁掉主路径）。时钟回拨/拷贝来的缓存目录让 `time.time()-mtime` 成大负数、永远不大于 ttl → 加 `age < 0` 判为过期。
- **测试**：新增 `backend/test_passes.py`（13 个契约检查，含 `currency-text-agrees-between-validate-and-normalise` 直接钉住「validate 不报错 ⟺ normalise 出 float」这条不变式、9 种凭证类型逐个全字段往返、中文日期格式表逐项、epoch/bool/垃圾值不得抛异常）与 `backend/test_cache.py`（11 个，含 `interrupted-write-keeps-the-previous-entry`：把 `pipeline.json` 换成写一半就抛的替身，断言磁盘上旧条目**逐字节不变**）。两个 harness 都 per-check 捕获异常，单个检查崩溃不会带走其余检查。因 PAT 无 `workflow` scope，照旧挂进 `test_pipeline.py` 的 `__main__`（+6 行），CI 入口不变。
- **测试有效性已用变异探针实测**：注入 11 个真实变异，**11/11 都被点名的检查抓到、退出码均为 1**，还原后全套复跑仍 82 项全绿。其中 M11（把原子写改回直接写目标文件）**只有** `interrupted-write-keeps-the-previous-entry` 抓得到——`write-is-atomic-and-leaves-no-temp-file` 抓不到，说明「不留 .tmp」不是原子性的证据。M5（去掉 epoch 区间）在 Windows 上由 `out-of-range-numbers-rejected` 抓到，正说明单靠平台异常类型不足以做门禁。
- **质量理由**：`passes.py` 的 `validate`/`normalise_fields` 决定「一张卡算不算识别成功」，`pipeline.py` 的缓存决定「同一张截图第二次要不要再花钱」——两者都在唯一花钱的路径上，而此前 `passes.py` 的强制转换与 `pipeline.py` 的缓存分支**零覆盖**。这 6 处不是理论风险：①②每次遇到空字段/全角￥都白花一次 repair 调用并把好卡打成 422；③在用户实际运行后端的 Windows 上是裸 500；⑤一旦发生就永久坏且用户无法自愈。
- **质量门禁**：纯后端改动（app 二进制逐字节同 v1.0.6/v1.0.7，实测 Mach-O sha256 前缀一致），无任何视觉/交互/app 行为变化 → 不触发「等真机点头」；iOS 既有 105 测试仍绿；后端 82 项全绿（本地 + CI 双实测，失败路径 exit 1 也验过）；`compileall` 过、CI 密钥/隐私扫描 clean；构建与打包正常（widget 扩展 + Assets.car 校验步全过）；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率；round 46 的 UI 改动仍在分支 `auto/r46-lockscreen-expiry` 等真机点头；**超时预算错配**（手机 90s vs 后端最坏 137.5s × 最多 3 次）仍待用户拍板，见 `known_issues.md`。本轮新记两个小候选：`NUMBER_NOISE` 是否该再收 `元`/全角逗号（本轮刻意不扩大，因无实测缺陷支撑）；epoch 毫秒是否值得做「按位数换算」（本轮刻意拒绝，理由见上）。

## v1.0.7（= round 49 产物，2026-12-22）
- **Git**：`main` @ `3c5969a`，tag `v1.0.7`；本轮回滚检查点 tag `pre-r49-20261222` = `94e51e9`（本地）。
- **侧载包**：`喵卡-20261222-03-27.ipa`，3,220,368 B，sha256 前缀 `942a7cb22a56f9b0`，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。**app 二进制与 v1.0.6 逐字节相同**——实测两包内 `Payload/PassCard.app/PassCard` 的 sha256 前缀均为 `dd349e651b849ddf`、均 3,082,784 B；本轮纯后端改动，后端不进 ipa。
- **CI**：分支 ref dispatch run `50878266030` 三 job 全绿（`ios-build-and-test` / `sideload-ipa` / `backend-tests`，无失败步骤，一次过、无容量取消）；侧载包取自该 run 产物。main 为 fast-forward 合并，tree 与该 run 完全一致。
- **测试**：iOS 侧 **105 tests / 0 failures** + `** TEST SUCCEEDED **`（实测自 `ios-build-and-test` 日志，未改 Swift 故计数不变）；后端侧 **30 个 pipeline 用例 + 13 个 server HTTP 契约检查 + 新增 15 个 ark 传输契约检查，全部通过**（实测自 `backend-tests` 日志 `15 checks: 15 passed, 0 failed`），仓库密钥/隐私扫描 `clean`。
- **本轮改动（后端 `ark.py`：2 处边界崩溃修复 + 1 处隐私加固 + 可测性注入点）**：
  - ①`ArkClient` 加 `transport` / `sleep` 两个**带默认值的注入点**（默认就是 `urllib.request.urlopen` 与 `time.sleep`，`server.py`/`measure.py` 两个调用点一行没改，运行时行为一字不变），换来离线可测的重试策略。
  - ②**修 2 处会让服务端变成裸 500 的边界**：Ark 返回顶层非 dict（如 JSON 数组）时 `_accumulate` 先 `data.get()` 抛 `AttributeError`；`content: null` 时 `complete_text` 的 `.strip()` 抛 `AttributeError`——而**分类器是每次识别的第一跳**，这两种情况现在都归为可诊断的 `ArkError`（→ 502 带原文），不再是 500 `internal:`。
  - ③**隐私加固**：HTTP 错误详情先抹掉 API key 再截断 400 字。网关可能把 `Authorization` 回显在错误体里，而这段文本会一路走到服务端日志和手机弹窗。
  - ④新增 `backend/test_ark.py` 15 个契约用例（假 transport 回放脚本化响应 + 假 sleep 记录退避表，离线、无 key、无网络），挂进 `test_pipeline.py` 的 `__main__`（PAT 无 `workflow` scope 改不了 ci.yml，CI 入口不变）。
- **质量理由**：`ark.py` 是**唯一花钱的路径**，也是真机上「识别失败」的最终来源。此前它的重试次数、哪些状态码算瞬时（`<500 且 !=429` 立即放弃 / 429·5xx 重试）、错误详情回传多少、token 怎么累计（`measure.py` 直接按它算账）全都零覆盖——改一个字符就能悄悄把账单翻三倍、或把一次限流变成一张失败卡。
- **测试有效性已用变异探针实测**（不是「写了测试就当有用」）：对 `ark.py` 注入 7 个真实变异，**7/7 都被对应检查抓到、退出码均为 1**——429 当致命（去掉 `!= 429`）→ `http-429-retried-on-backoff-schedule`；去掉密钥抹除 → `error-detail-truncated-and-redacted`；少一次重试（`retries+1`→`retries`）→ 429 + `network-error-retried`；去掉非 dict 守卫 / 去掉 content-is-string 守卫 → `malformed-response-is-ark-error`；退避表压平成常数 1s → 429 + network；`load_env_file` 让文件覆盖 shell → `load-env-file-existing-env-wins`。探针跑完即还原，还原后全套复跑仍 30+13+15 全绿。
- **质量门禁**：纯后端改动（app 二进制逐字节同 v1.0.6），无任何视觉/交互/app 行为变化 → 不触发「等真机点头」；iOS 既有 105 测试仍绿；后端 30+13+15 全绿（本地 py3.12 与 CI ubuntu 3.12 双重实测，失败路径 exit 1 也验过）；构建与打包正常；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率；round 46 的 UI 改动（锁屏过期兜底 + 列表「已过期」分组）仍在分支 `auto/r46-lockscreen-expiry` 等真机点头；**新发现的超时预算错配**（手机 90s vs 后端单次 Ark 调用最坏 137.5s × 最多 3 次）待用户拍板，见 `known_issues.md`。

## v1.0.6（= round 48 产物，2026-12-21）
- **Git**：`main` @ `38231c6`，tag `v1.0.6`；本轮回滚检查点 tag `pre-r48-20261221` = `47fcbb4`（本地）。
- **侧载包**：`喵卡-20261221-18-23.ipa`，3,220,370 B，sha256 前缀 `e102956a38b6ef0e`，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。**本轮纯后端测试改动，Swift 源码零变更、后端不进 ipa，故 app 二进制与 v1.0.5 完全一致**；18-23 是同源码的重新构建。
- **CI**：分支 ref dispatch run `50778260918` 三 job 全绿（`ios-build-and-test` / `sideload-ipa` / `backend-tests`，无失败步骤，一次过、无容量取消）；侧载包取自该 run 产物。main 为 fast-forward 合并，tree 与该 run 完全一致。
- **测试**：iOS 侧 **105 tests / 0 failures**（实测自 `ios-build-and-test` 日志，未改 Swift 故计数不变）；后端侧 **30 个 pipeline 用例 + 新增 13 个 server HTTP 契约检查，全部通过**（实测自 `backend-tests` 日志 `13 checks: 13 passed, 0 failed`）。
- **本轮改动（纯后端测试，无 app 代码变更）**：新增 `backend/test_server.py`，给 `server.py` 的 HTTP 层（手机唯一后端入口，此前零覆盖）补 13 个契约用例：`/healthz` 200 带 `model`（iOS `checkHealth` 显示用）、未知路径 404、`/recognize` 原始字节 200（pipeline 收到的字节与 mime 与请求逐字节一致）、`ok=false`→**422 仍带完整结果体**（与 iOS 侧 `testRecognizeAccepts422AsAUsableResult` 互为镜像）、JSON+b64 解码（含缺省 mime→`image/jpeg`）、坏 JSON/缺 `image_b64` 键/空图→400（空图不得触达 pipeline）、`ArkError`→502 带原文、未捕获异常→500 `internal:` 且 **keep-alive 连接存活、后续请求照常 200**（`_fail` 的「永远应答」承诺）、`PASSCARD_TOKEN` 双路由 401/放行、坏 `Content-Length`→400。测试起真实 `ThreadingHTTPServer` 于临时端口 + 假 pipeline，离线、无 Ark key、不碰全局环境（`server.PIPELINE`/`AUTH_TOKEN` 用后即还原）。因 PAT 无 `workflow` scope 改不了 ci.yml，挂进 `test_pipeline.py` 的 `__main__`（+3 行），CI 入口不变。
- **质量理由**：后端响应形状（状态码语义、`error` 字段、422 带体）是 iOS `RecognitionClient` 错误映射的另一半契约；此前只有 iOS 侧被钉住，后端一改状态码判断两端就悄悄漂移，用户看到的是空白卡或错误的「连不上后端」弹窗。现在两端各有镜像测试，任何一端违约 CI 立刻红。
- **质量门禁**：纯后端测试改动，无任何视觉/交互/app 行为变化 → 不触发「等真机点头」；iOS 既有 105 测试仍绿；后端 30+13 全绿（本地 py3.12 与 CI ubuntu 3.12 双重实测，失败路径 exit 1 也验过）；构建与打包正常（widget 扩展 + Assets.car 校验步全过）；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率；round 46 的 UI 改动（锁屏过期兜底 + 列表「已过期」分组）仍在分支 `auto/r46-lockscreen-expiry` 等真机点头。

## v1.0.5（= round 47 产物，2026-12-17）
- **Git**：`main` @ `5aec2c8`，tag `v1.0.5`；本轮回滚检查点 tag `pre-r47-20261217` = `22ff7c7`（本地）。
- **侧载包**：`喵卡-20261217-04-15.ipa`，3,220,365 B，sha256 前缀 `bab2b142ce6e0d56`，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。**本版 app 二进制与 v1.0.4 不同**（`RecognitionClient` 多了一个注入用的存储属性），但行为一致：默认值仍是 `.shared`。
- **CI**：分支 ref dispatch run `49891996848` 三 job 全绿（`ios-build-and-test` / `sideload-ipa` / `backend-tests`，无失败步骤）；侧载包取自该 run 产物。main 为 fast-forward 合并，tree 与该 run 完全一致。
- **测试**：**105 tests / 0 failures**（实测自 `ios-build-and-test` 日志 `Executed 105 tests, with 0 failures`；= 上版 93 + 本轮新增 12 个 `RecognitionClientTests`）。
- **本轮改动（全部非 UI）**：①`RecognitionClient` 加可注入的 `session: URLSession = .shared`（`init` 加同名默认参数，两处 `URLSession.shared.data(for:)` 改用注入的 session；两个既有调用点无需改动）；②新增 `Tests/RecognitionClientTests.swift` 12 个传输契约用例——请求形状（URL 拼 `recognize`/`healthz`、POST/GET、`Content-Type` 用 `ImagePreparer` 给的 mime、有 token 才发 `Authorization: Bearer`、`timeoutInterval` 用客户端自己的值、上传字节就是归一化后那份），状态码映射（200 与 **422 都算可用结果**不抛错、5xx→`.http` 并原样带后端 JSON 里的 `error`、非 JSON body 用原文、空 body→「（空响应）」、5000 字 body 截断到 300 才进弹窗、坏 JSON→`.decoding` 带后端原文前 400 字），传输失败（`URLError`→`.unreachable`，且用户看到的是含「连不上后端 / 同一个 Wi-Fi / 防火墙」的可操作文案，不是 URLError 原文），`checkHealth`（200 取 `model`、无 model 或非 JSON 回退「已连接」、非 200→`.http`、超时→`.unreachable`）。测试用 `URLSessionConfiguration.ephemeral` + `protocolClasses` 注入 `StubURLProtocol`，不碰全局状态、不需要真后端。
- **质量理由**：`RecognitionClient` 是手机与后端之间**唯一**的网络通道，而「后端没跑 / 不在同一 Wi-Fi / 防火墙拦了 / 地址填错」正是真机最常见的失败；此前测试只覆盖 JSON 解码，传输层（请求形状 + 错误映射）零覆盖，改一处状态码判断没人拦得住。
- **质量门禁**：纯网络层 + 测试改动，无任何视觉/交互/权限文案变化 → 不触发「等真机点头」；既有 93 测试仍绿且 +12（93→105）；构建与打包正常（widget 扩展 + Assets.car 校验步全过）；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率；round 46 的 UI 改动（锁屏过期兜底 + 列表「已过期」分组）仍在分支 `auto/r46-lockscreen-expiry` 等真机点头。

## v1.0.4（= round 45 产物，2026-12-16）
- **Git**：`main` @ `0e58408`，tag `v1.0.4`；本轮回滚检查点 tag `pre-r45-20261216` = `83542ba`。
- **侧载包**：`喵卡-20261216-11-53.ipa`，3,220,181 B，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。**注：本轮纯测试改动，测试在独立 `PassCardTests` bundle、不进 ipa，故 app 二进制与 v1.0.3 完全一致**；11-53 是同源码的重新构建，装 11-38（v1.0.3）或 11-53 效果相同。
- **CI**：分支 ref dispatch run `49713053359` 三 job 全绿（`ios-build-and-test` / `sideload-ipa` / `backend-tests`，无失败步骤）。
- **测试**：**93 tests / 0 failures**（实测自 `ios-build-and-test` 日志 `Executed 93 tests, with 0 failures`；= 上版 88 + 本轮新增 5 个 `ImagePreparerTests`）。
- **本轮改动（纯测试，无 app 代码变更）**：新增 `Tests/ImagePreparerTests.swift`，给识别链路唯一的图像归一化点 `ImagePreparer.prepare`（每张截图/拍照/相册/封面图都过它，v1.0.2 刚改过却零覆盖）补 5 个纯图像契约用例：超长边按 `maxDimension` 缩放并保持长宽比（3000×2000→1600×1067、2000²→1600²）、小于上限不放大（800×600 原尺寸）、恒输出 `image/jpeg`（小 PNG 也重编码，用 JPEG 魔数 FFD8FF 证明非透传）、非图像字节原样透传。
- **质量门禁**：纯测试改动，无任何视觉/交互/app 行为变化 → 不触发「等真机点头」；既有 88 测试仍绿且 +5（88→93）；构建与打包正常；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率。

## v1.0.3（= round 44 产物，2026-12-16）
- **Git**：`main` @ `7bfd938`，tag `v1.0.3`；本轮回滚检查点 tag `pre-r44-20261216` = `f97c1a0`。
- **侧载包**：`喵卡-20261216-11-38.ipa`，3,220,172 B，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。
- **CI**：分支 ref dispatch run `49710317014` 三 job 全绿（`ios-build-and-test` / `sideload-ipa` / `backend-tests`，无失败步骤）；侧载包取自该 run 产物。main 为 fast-forward 合并，tree 与该 run 一致。
- **测试**：**88 tests / 0 failures**（实测自 `ios-build-and-test` 日志 `Executed 88 tests, with 0 failures`；= 上版 87 + 本轮新增 `testRejectKeysAreBoundedAndEvictOldest`）。
- **本轮改动（全部非 UI）**：`AutoCollect.rejectedImportKeys` 由「只增不减的 Set」改为「插入有序数组 + 上限 `maxRejectedKeys=500`，超限淘汰最旧」。`rejectImportKeys` 仍一次读改写/批，新键追加、重复忽略，再 trim 到最近 N 条；`rejectedImportKeys` 仍暴露为 Set 供导入侧 O(1) 命中。存储格式（`stringArray`）不变，旧数据无需迁移。
- **质量理由**：每删一条日程永久追加一个 dedupe key，几年后到几千条 → 撑大 UserDefaults + 每次导入全量解码越来越大的数组。淘汰最旧是安全的：导入过滤只检验「即将发生」事件的 key，被淘汰的旧 key 属于已过去、不会再被拉取的事件，不会被错误重新导入。
- **质量门禁**：纯数据层改动，无任何视觉/交互变化 → 不触发「等真机点头」；既有测试全绿且 +1（87→88）；构建与打包正常；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；v1.0.2 的 OCR 输入画质提升仍待真机 + 后端实测识别准确率。

## v1.0.2（= round 43 产物，2026-12-16）
- **Git**：`main` @ `e12caea`，tag `v1.0.2`；本轮回滚检查点 tag `pre-r43-20261216` = `296fc2e`。
- **侧载包**：`喵卡-20261216-11-09.ipa`，3,219,804 B，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。
- **CI**：分支 ref dispatch run `49706247451` 三 job 全绿（`backend-tests` / `ios-build-and-test` / `sideload-ipa`，无失败步骤）；侧载包即取自该 run 产物。main 为 fast-forward 合并，tree 与该 run 完全一致。
- **测试**：`ios-build-and-test` 绿；本轮未改任何测试文件，计数沿用 **87 tests / 0 failures**（推断，非本轮日志重新计数）。
- **本轮改动（全部非 UI）**：`ScreenshotFetcher.imageData` 删掉多余的 `UIImage→jpegData(0.9)`，直接返回相册原始数据；HEIC/PNG→JPEG 与按长边缩放统一由下游 `ImagePreparer.prepare` 单次完成。去掉冗余 `import UIKit`（改 `import Foundation`）。（另想给 `ci.yml` 加 `paths-ignore` 省文档 push 的 macOS 分钟，但 PAT 无 `workflow` scope 推不上，未落地，见 `known_issues.md`。）
- **质量理由**：方案A 自动取截图后，原代码先压一道 0.9 JPEG、进 `ImagePreparer` 又压一道 0.85——系统截图本是无损 PNG，OCR 之前被有损连压两代，白白劣化文字锐度且第一道编码与第二道完全重复。修复后识别输入少一代有损压缩。
- **质量门禁**：识别数据层改动，无任何视觉/交互变化 → 不触发「等真机点头」；既有 87 测试仍绿；构建与打包正常；无新增严重错误；关键文件完整；版本记录完整。
- **未决**：方案A 真机复验仍欠（round 39 起）；本轮 OCR 输入质量提升 CI 不可测（CI 无设备/后端），属严格更少的有损代际，需真机+后端实测识别准确率确认。

## v1.0.1（= round 42 产物，2026-12-16）
- **Git**：`main` @ `2bc142d`，tag `v1.0.1`；本轮回滚检查点 tag `pre-r42-20261216` = `7518ec1`。
- **侧载包**：`喵卡-20261216-05-33.ipa`，3,219,955 B，已落 `~/Desktop/PASSCARD` 与 `~/Desktop/ipa`（历史包一个没动）。
- **CI**：main run `49651308115` 三 job 全绿；`ios-build-and-test` = **87 tests / 0 failures**。
  - 合并前的门禁跑在分支 ref（同一 commit）：`49624860133` 含计时探针 88 tests 全绿 → `49635503054` 撤探针后 87 tests 全绿。
  - main ref 前两次 macOS job 被 runner 容量取消（push `49641461148` attempt 1/2、dispatch `49647894317`），第三次 dispatch `49651308115` 成功；原始注解与处置顺序见 `known_issues.md`。
- **本轮改动（全部非 UI）**：`AutoCollect.rejectImportKeys(_:)` 批量写替换逐条 `rejectImportKey`；`PassStore.delete(ids:)`/`deleteAllCompleted()` 改批量；`importFromSystem`/`autoImportFromSystem` 的拒绝过滤改为一次读集合；`PassStore` 加 `init(directory:)` 让测试用临时目录、不碰真实存储；新增 `Tests/PassStorePersistenceTests.swift` 6 个测试。
- **性能实测（CI 真实日志，探针量完即撤）**：写 400 键 `perItem=258.95ms → batch=0.74ms`，**349.9x**；读 60 事件/400 键 `perEvent=7.02ms → hoisted=0.14ms`，**48.7x**。
- **质量门禁**：数据层 + 测试改动，无任何视觉/交互变化 → 不触发「等真机点头」；既有 81 个测试全部仍绿（81→87）；构建与打包正常；无新增严重错误；关键文件完整（33 Swift + backend + widget）；版本记录完整。
- **未决**：方案A（双击背面自动取截图识别）**真机复验仍欠**（round 39 起），属设备验证，CI 覆盖不到。

## v1.0.0（基线，= round 40 产物）
- **Git**：`main` @ `67b7daf`（测试清理）；App 实际构建自 `398f398`（perf 记忆化）。
- **侧载包**：`喵卡-20261214-11-28.ipa`，3,221,756 B，已落 `~/Desktop/PASSCARD` 和 `~/Desktop/ipa`。
- **CI**：run `49204684027`，三 job 全绿一次过；`ios-build-and-test` 跑 **82 tests / 0 failures**（round 42 复核：`67b7daf` 之后 main run `49438592279` 实测为 **81 tests**，当时计数含已撤的计时探针，以 81 为准）。
- **性能实测**：日期解析记忆化 6 万次 `uncached=11171.6ms cached=21.7ms speedup=514.5x`。
- **质量门禁**：启动正常（CI 构建+单测通过即证编译/启动路径无误）；原有核心功能未破坏（82 测试含既有 78）；构建正常；无新增严重错误；无明显性能退化（实测为正向 514x）；关键文件完整（33 Swift + backend + widget）；版本记录完整。
- **唯一未决**：方案A（双击背面自动取截图识别）**真机复验仍欠**——属设备验证，CI 无法覆盖。

## 版本快照策略
- 本仓库用 **Git tag + 提交历史**保存「完整可运行程序」的权威快照（源码完整、可独立检出构建）。
- `versions/` 目录记录每个正式版本的元数据（版本号、时间、改动、测试结果、对应 commit、侧载包名）。
- 是否要在 `versions/vX.Y.Z/` 里**额外离线复制整棵源码树**（占磁盘、与 git 冗余）——待用户拍板，默认不复制，仅存元数据 + git tag。

## 版本号规则（遵循指令）
- 修 Bug → PATCH；加功能 → MINOR；重大架构变更 → MAJOR。
- 已发布：v1.0.0（round 40 性能记忆化）、v1.0.1（round 42 数据层性能 + 测试补强）、v1.0.2（round 43 方案A 截图去重复有损编码）、v1.0.3（round 44 拒绝键集合有界化）、v1.0.4（round 45 ImagePreparer 契约测试，纯测试、app 二进制同 v1.0.3）、v1.0.5（round 47 RecognitionClient 传输契约测试 + URLSession 注入）、v1.0.6（round 48 后端 server.py HTTP 契约测试，app 二进制同 v1.0.5）、v1.0.7（round 49 后端 ark.py 传输契约测试 + 2 处边界崩溃修复 + 密钥不回泄，app 二进制同 v1.0.6）、v1.0.8（round 50 后端 passes.py 强制转换 + pipeline.py 缓存的 6 处实测缺陷修复 + 24 个契约检查，app 二进制同 v1.0.7）、**v1.0.9（round 51 后端 pipeline.py repair 轮不再删字段 + 16 个契约检查，app 二进制同 v1.0.8，当前稳定）**。
- **版本号补充规则**：纯测试/纯文档/纯后端改动不改变 ipa 里的 app 二进制；为保留 main 绿状态 lineage 仍可打 PATCH tag，但要在记录里写明「app 同上一版」并**实测两包内 Mach-O 的 sha256 佐证**（round 49、50、51 都这么做），避免误以为交付物变了。
- 下一个候选：**fallback 分支的重抽取政策**（round 51 实测：通用提示词已给出可用卡、唯一缺陷是截图确实没有的必填字段时，仍白花一次付费重抽取；与 repair 分支「缺必填不花钱修」的政策相反，需先定政策再改）；`AutoCollect` 前台同步编排测试（剪贴板拾取 / 日历静默导入 / 回到 App 自动钉 / 每日定时钉的去重与拒绝键交互，纯数据编排、CI 可测，但需先把 `EventKit`/`UserDefaults` 依赖抽出注入点，属结构改动，先评估收益）；`measure.py` 的计费口径（`token_parts` 去重、cache hit 排除、cost/accuracy 汇总，本机可全量验证）；`PassStore.setField` 防抖写（**已评估：人手速单次编辑非热路径、无实测瓶颈、防抖引入丢改动风险 → 暂不做**）；新增功能 → v1.1.0。
