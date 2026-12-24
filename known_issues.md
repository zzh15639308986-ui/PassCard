# 已知问题 · known_issues.md

## 验证能力缺口（最高优先，结构性）
- **本机无法运行 iOS 程序**：Windows，无 macOS/Xcode/模拟器/真机。编译、单测、打包只能在 GitHub Actions macOS runner 上跑。→ 指令要求的「运行当前程序建立基准」本地做不到，只能用 CI 构建+单测作基准。
- **CI 绿 ≠ 真机可用**：动效/布局/权限类改动只能在用户 iPhone 上验证。历史上卡片墙滚动连续多轮 CI 全绿但真机坏（round 29–38）。→ 任何 UI 改动的「真实可验证」发布门禁，必须有用户在环，自主循环无法独立满足。

## CI / 基础设施
- macOS free-tier runner 并发=1，`ios-build-and-test` 常排队数分钟甚至被取消（rounds 10/15/23/29/31/33），非代码错误；靠 rerun-failed-jobs 恢复。
- **round 42（2026-12-16）实测**：main ref 的 `ios-build-and-test` + `sideload-ipa` 连续 **3 次**被取消（push attempt 1、rerun attempt 2、workflow_dispatch attempt 3），job 注解写明
  `The job was not acquired by Runner of type hosted even after multiple attempts` +
  `Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.`
  同一 commit（`2bc142d`）在**分支 ref** 上两次 dispatch 都排上并三 job 全绿 → 纯属 macOS arm64 runner 容量，与代码无关。
  处置顺序：①rerun-failed-jobs（可能再次被取消）②对同一 ref 发新的 workflow_dispatch ③仍拿不到 main run 时，用**同一 commit sha** 的分支 run 产物暂存侧载包，并在版本记录里写明产物来自哪个 run。
- **main 的 HEAD run 可能只是被容量取消而显示红色，别当成代码回归**：round 42 的文档提交 `a68ba63`（run `49653323050`，只改 .md）同样两个 macOS job 被取消、`backend-tests` 绿。判断标准永远是「发布那个 commit 的 run 是否三 job 全绿」——v1.0.1 的依据是 run `49651308115`（`2bc142d`，87 tests / 0 failures）。
- **`ci.yml` 改动推不上去（PAT 缺 `workflow` scope）**：round 43 想加 `paths-ignore`（`**.md`/`versions/**`）让纯文档 push 跳过 10x 计费的 macOS job，但 `git push` 被远端拒（`refusing to allow a Personal Access Token to create or update workflow ... without workflow scope`）。要启用需用户给 PAT 补 `workflow` scope；在那之前纯文档 push 仍会触发 macOS job（常被容量取消，非代码错）。代码/配置改动仍走完整三 job。v1.0.2 的依据是分支 dispatch run `49706247451`（`e12caea`）三 job 全绿。
- **round 47（2026-12-17）实测：容量取消的判据是 `steps=0` + 排队恰好 ~15 分钟**。同一 commit（`9bc1acf`）连续两次全新 dispatch（run `49881585179`、`49885014705` attempt 1）的两个 macOS job 都在 queued 状态被取消，job 的 `steps` 数组为空、`started_at`→`completed_at` 正好 15m02s（19:29:38Z→19:44:40Z），而 ubuntu 的 `backend-tests` 4 秒跑完绿。→ 这是 hosted macOS runner 的**排队超时**，一行代码都没跑，别当代码错。第三次改用 `rerun-failed-jobs` 才排上（并且真的暴露了测试文件的编译错）。**结论：一次 dispatch 被取消不要紧，交替用「全新 dispatch」和「rerun-failed-jobs」重试即可，本轮第 3 次拿到绿。**
- **测试 target 的编译错只在 `Run unit tests` 步暴露**：CI 的 `Build` 步只编 app scheme，不编 `PassCardTests`，所以「Build 绿 + Run unit tests 红」可能是**测试文件编译失败**而不是断言失败。round 47 就是这样：`XCTAssertEqual(try await …)` 报 `'async' call in an autoclosure that does not support concurrency`——**XCTAssert 系列参数是 autoclosure，不支持 async**，必须先 `let x = try await …` 再断言。查失败先看日志里的 `error:` 行（编译错），再看 `Executed N tests`（断言错）。
- **round 49（2026-12-22）实测：`cancelled` 有两种完全不同的成因，别一律当容量问题**。`ci.yml` 顶部有 `concurrency: group: ci-${{ github.ref }}` + `cancel-in-progress: true`，所以**同一 ref 上后一个 push 会抢占前一个在途 run**。本轮 ff 合并后 main 的 run `50880481186`（commit `3c5969a`）显示 cancelled，逐 job 一看：`sideload-ipa` 是 `steps=0`、19:27:05→19:33:38（从没排上 runner），而 `ios-build-and-test` 是 **`steps=12`（步骤全在）**、19:32:09→19:34:10 被砍——取消时刻正好是我 19:33:37 推文档提交后 1 秒。
  - **判据**：①容量取消 = `steps=0` + 排队约 15 分钟（round 47 的指纹）；②自我抢占 = 取消时刻 ≈ 同 ref 下一个 run 的 `created_at` + 1~2 秒，且 job 可能带着**完整 steps** 被砍。
  - **后果与处置**：发布依据永远是「被发布那个 commit 的**分支** dispatch run 三 job 是否全绿」（本轮 = `50878266030`），main ref 被自己抢占成红**不影响发布合法性**，也不是代码回归。想让 main 也留一条绿：合并后**等 main 的 run 跑完再推文档**（round 48 同样被自己的文档 push 抢占过：`50779578589` cancelled、文档 run `50780328002` success）。
- 签名产物/日志下载需两步（NoRedirect 拿 302 Location，再无 auth 头 urlopen），否则 403。**另外：`py ci.py log` 重定向到文件时必须 `export PYTHONIOENCODING=utf-8`**，否则 Windows 控制台默认 gbk，日志里的 BOM/中文会让打印抛 `UnicodeEncodeError`（round 49 白跑了一次）。
- **round 50（2026-12-23）实测：容量取消可以只打中同一 run 里的一个 macOS job**。run `51150297179`（分支 `156b0db`）attempt 1：`backend-tests`（ubuntu）12 秒 success；`ios-build-and-test`（macos-15）真跑完，**steps=12、success、19:33:31→19:38:02**，日志实测 `Executed 105 tests, with 0 failures` + `** TEST SUCCEEDED **`；而 `sideload-ipa`（同样 macos-15）**steps=0、19:33:27→19:48:29 = 15m02s** 被 cancelled——完全符合 round 47 记下的容量指纹（从没排上 runner）。
  - **判据补充**：不要因为「另一个 macOS job 绿了」就以为取消是代码问题；两个 macOS job 各自独立排队，免费层并发=1 时一个排上一个排不上很正常。
  - **处置**：`POST /actions/runs/<id>/rerun-failed-jobs`（本轮返回 **201**）只重跑被取消的那个 job，已绿的 `ios-build-and-test`/`backend-tests` 结论保留——比重新 dispatch 整个 run 省一半 macOS 分钟。
  - **门禁脚本要认 conclusion，不能认「跑完了」**：本轮驱动脚本 exit code 与 `ALL_GREEN` 不一致（bash 管道最后一条是 grep，退出码被它覆盖），发布脚本改成自己向 GitHub 复核「三 job 全部 `status=completed` 且 `conclusion=success` 且 `steps>0`」，因此正确拒绝了这次发布。这个「steps>0」条件正是用来挡住容量取消被误当成绿的。
- **round 51（2026-12-24）实测：发布脚本自己踩了两个下载坑，都发生在发版当口**（门禁与 push 都已完成，只是 stage 子命令崩了，补跑即成功）：
  - ①`GET /repos/<repo>/actions/runs/<id>/logs` 返回的是 **gzip 压缩包**，不是 JSON。脚本对所有响应统一 `json.loads(raw.decode())` → `UnicodeDecodeError: 'utf-8' codec can't decode byte 0xec in position 48`（`0xec` 正是 gzip 魔数 `1f 8b` 之后的字节流）。→ 下载二进制/压缩包的路径**不要走 JSON 解析分支**，按 Content-Type 或调用点分开。
  - ②定义了 `NoRedirect` handler 却**忘了 `urllib.request.build_opener(NoRedirect)` 安装它**，于是 `urlopen` 直接跟着 302 走、还带着 `Authorization` 头（GitHub 会拒），拿回的 `Location` 是 `None` → 下载 ipa 时报 `ValueError: unknown url type: 'None'`。这正是第 21 行那条「两步下载」规则的失效形态：**规则写在文档里不等于代码里装了 opener**。
  - ③`release.py` 各子命令是**顺序执行、崩一个就断链**的（verify → logs → merge → stage），所以「merge/tag/push 都成功了但 stage 没做」是可能的中间态。→ 下一轮把 stage 做成可独立重入（幂等 + 目标已存在则拒绝），或让 logs 失败不阻断后续。
- **round 51 复证：main HEAD 的 run 红了不等于回归**。main 上 `6f74212` 的 run `51158141476` 显示 `failure`，逐 job 一看 `ios-build-and-test` 是 `steps=0`、20:10:32→20:25:35（**15m03s**）+ 注解 `The job was not acquired by Runner of type hosted` —— round 47 记下的容量指纹，一行代码没跑。v1.0.8 的发布依据仍是分支 run `51150297179`（attempt 2 三 job 全绿）。同轮 `537c4517` 的分支 run `51418672323` 三 job 全绿一次过，而合并后 main 自己的 run `51419914159`（同一 sha）里 `ios-build-and-test` 又是 `steps=0`、19:32:47→19:47:48（**15m01s**）被容量取消（`sideload-ipa` steps=10 绿、`backend-tests` steps=8 绿）——**这次不是自我抢占**：我按 round 49/50 的教训等到它 settled 才推文档提交。→ v1.0.9 的发布依据是分支 run `51418672323`。连续两轮 main ref 的 macOS job 排不上而同一 sha 的分支 ref 能排上，说明「用分支 dispatch 拿发布证据、别指望 main 的自动 run」应当作**默认做法**而不是兜底。
- 凭据：`git credential fill`（空格），token 用 `line.split('=',1)[1]` 解析；**绝不 `git credential reject`**（会清空 store，GCM 弹窗在云 VM 渲染不出）。
- **round 50（2026-12-23）实测：`GET /actions/runs?head_sha=<完整40位>` 会返回空，即使 run 确实存在**。本轮 dispatch 拿到 204 accepted，随后 4 分钟内用 `head_sha` 过滤轮询 24 次全部为空、驱动脚本放弃；改用 `GET /actions/runs?branch=<分支>&per_page=10` 一次就列出了那个 run（`51148137227`，`head_sha` 字段与我传入的完全一致）。→ **判据**：找 run 用 `branch` 列出后在客户端比对 `head_sha`，别指望服务端的 `head_sha` 过滤。这个坑本轮白烧了一整个 CI 周期。
- **round 50 实测：git bash 的 `/tmp/...` 与 Python 的 `/tmp/...` 不是同一个路径**。bash 里 `> /tmp/x.log` 落在 `C:\Users\<user>\AppData\Local\Temp\x.log`，而 Windows Python 的 `open("/tmp/x.log")` 解析成当前盘符根下的 `C:\tmp\x.log` → `FileNotFoundError`。→ 跨 bash/Python 传文件路径时，要么传 `os.path.expanduser("~")` 拼出来的绝对路径，要么干脆把值当**命令行参数**传（本轮改成让发布脚本直接收 run id，并自己向 GitHub 复核门禁，而不是读日志文件）。

## 代码/配置待办
- **超时预算错配（round 49 实测发现，待用户拍板，本轮未擅自改）**：手机 `RecognitionClient.timeout = 90s`（`Sources/Networking/RecognitionClient.swift:67`，注释写「两次模型调用 + 可能的 repair」），而后端 `ArkClient` 默认 `timeout=45 / retries=2 / backoff=1.5` → **单次** Ark 调用最坏 `(2+1)×45 + 1 + 1.5 = 137.5s`，`pipeline.recognize` 最多 3 次调用（classify → extract/fallback → repair）→ 最坏约 **412.5s**。即一次瞬时 5xx/429 重试就足以让后端超过手机的 90s。
  - 用户可见后果：手机在 90s 时 `URLError.timedOut` → `.unreachable`，弹「**连不上后端**：…检查后端进程在跑、同一个 Wi-Fi、防火墙放行」——而后端其实**可达且仍在工作**，属误诊；同时后端继续跑完并继续花 token，结果没人接收。
  - 三个候选（都属行为改动，故未自主执行）：①把手机 timeout 提到 ~180s（用户可见的等待变长，属交互体感，需真机点头）；②压后端预算（如 `timeout=25 / retries=1`，代价是瞬时抖动更容易直接失败）；③给整次识别一个**跨调用共享的截止时间**（最正确，但要改 `pipeline`+`ark` 的调用约定，属结构改动）。round 49 已用 `default-retry-budget` 检查把 (45, 2, 1.5) 钉成「有意为之的常量」，改它 CI 会红，逼改动者重新对照手机的 90s。
- **fallback 分支白花一次付费重抽取（round 51 实测，round 52 复核后判定「不该省」）**：round 51 记的是「fallback 已给出可用卡、唯一缺陷是缺必填字段时，pipeline 仍会再花一次 typed 重抽取，且最终字段与 fallback 那次完全一样」。**round 52 复核发现这条结论的证据不成立**：那个「完全一样」来自探针作者自己排队的假响应，不是对模型的实测；离线条件下（无 key、不许自主花钱）**量不到模型行为，只能量决策逻辑与调用次数**。而两边的证据强度本来就不同——repair 轮的提示词已经列过必填字段且明确要求「截图里没有的保持省略」，所以省略是强证据；fallback 提示词是通用的、**从没列过该类型的必填字段**（`prompts.FALLBACK_USER` 只举了 `train_no / depart_at / code …` 的例子），所以省略是弱证据，typed 重问正是唯一能把它读回来的机制（`test_pipeline.py` 既有用例 `fallback-invalid-triggers-typed-extract` 钉的就是这条：calls=3 且补回了 `train_no`）。→ **决定保留第三次调用**，改为保证它**不可能让卡变差**（round 52 已修，见 `improvement_history.md`）。若将来要真省这次调用，需要用户授权花真 key 做 A/B 实测，不能靠离线探针拍板。
- **空卡被当成功交付（round 52 实测，属用户可见行为改动，未擅自改）**：typed 抽取回一个空对象 `{}` 时（探针 P11：`calls=2 ok=True type=train fields={} errors=[] warnings=["accepted without 'train_no'", "accepted without 'depart_at'"]`），手机会插入一张什么字段都没有的火车票卡，且 `ok=True` → `PassStore.recognize` 走 `lastResultNote = nil`，**用户得不到任何解释**，这张空卡还被缓存 24h。这是 round 51「缺必填降级为 warning」政策的边界情形：政策本意是「截图真的没有某个字段」，不是「一个字段都没读到」。
  - 为什么不自主改：把「零个非空字段」判成 `ok=False` 必须同时给一条 error 文案，而 `PassStore.swift:84` 是 `"识别不完整：\(result.errors.joined(separator: "；"))"`——错误串会**直接显示在手机上**，属用户可见文案，按分级门禁需真机点头。
  - 建议改法（待点头）：`_finish` 里加一条不变式「`pass_type in SPEC` 且 `fields` 无任何非空值 → `ok=False` 且 errors 补一条人话」，并在 iOS 侧确认空 errors 不会渲染出「识别不完整：」这种断尾文案。
- **跨端契约错位：`type=unknown` 时 `ok` 的语义与 iOS 的分支对不上（round 52 实测发现，未擅自改）**：`PassStore.swift:80` 写了 `else if result.type == .unknown { lastResultNote = "这张截图里没有认出可用的凭证。已按「未识别」保存，你可以手动删掉。" }`，而这条分支要求 `ok == false`；后端却只在 **fallback 传输失败/payload 不可解析**（`pipeline.py` 的 `fatal=True` 路径）时才发 `ok=false` + `unknown`，「截图里确实没有凭证」的正常路径（分类器答 `unknown`、或 fallback 没声明类型）发的是 `ok=True` + 空 fields。后果是双向的：**该显示那句解释时不显示**（用户拿到一张空白「未识别」卡、没有任何说明），而**显示它的那唯一场合语义又是错的**（那是网络/响应故障，不是「没有凭证」）。
  - 属用户可见文案的触达变化（后端一改，手机上就会多出这句话），且本机无法验证观感 → 按门禁等真机点头。
  - 建议改法（待点头）：`type=unknown` 且非 fatal 时也判 `ok=False`，errors 用「这张截图里没有认出可用的凭证」这类人话；fatal 路径的 errors 保持传输原文，让 iOS 的两条分支各归其位。改前需同步确认 `Tests/` 与 `backend/test_pipeline.py` 里 `unknown-short-circuits` / `fallback-without-type-becomes-unknown` 两条既有用例的 ok 断言。
- `project.yml` 的 `NSAppTransportSecurity` 含 `NSAllowsArbitraryLoads`（为局域网 HTTP 后端）——**上架 App Store 前必须删**，否则触发审核质询。当前侧载分发不受影响。
- 卡片墙 TimelineView 每帧重建 ~200 卡 + 每卡阴影：round 24 证明能跑，但未在低端机实测帧率；若卡 → prefix 限流（见 next_tasks P2）。
- 方案A 真机复验未完成（round 39）。
- **Live Activity stale / 过期态兜底**：round 46 已在分支 `auto/r46-lockscreen-expiry`（`bddae0c`）实现——Widget `isOver` 命中时锁屏卡褪灰 + 撤冻结倒计时 + 显「已过期」，列表加「已过期」分组；CI run `49768436285` 三 job 全绿、95 tests。**属 UI 档未合 main，待真机点头**。注意：该分支的文档改动（round 46 记忆）只在分支上，main 的状态文件到 round 47 才补记这条待办；将来合并需与 main 的 round 47 文档对齐。

## 数据/隐私边界（指令第九节）
- 不上传源码/用户数据；不把密钥写进代码或日志；截图/OCR 内容属用户隐私，仅本地+局域网后端处理。
- 删数据、改真实用户数据、覆盖原始程序、装高风险依赖、改系统配置、用收费服务、对外发数据、不可逆操作 → **均需人工确认**。
