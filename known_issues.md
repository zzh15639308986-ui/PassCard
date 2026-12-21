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
- 凭据：`git credential fill`（空格），token 用 `line.split('=',1)[1]` 解析；**绝不 `git credential reject`**（会清空 store，GCM 弹窗在云 VM 渲染不出）。

## 代码/配置待办
- **超时预算错配（round 49 实测发现，待用户拍板，本轮未擅自改）**：手机 `RecognitionClient.timeout = 90s`（`Sources/Networking/RecognitionClient.swift:67`，注释写「两次模型调用 + 可能的 repair」），而后端 `ArkClient` 默认 `timeout=45 / retries=2 / backoff=1.5` → **单次** Ark 调用最坏 `(2+1)×45 + 1 + 1.5 = 137.5s`，`pipeline.recognize` 最多 3 次调用（classify → extract/fallback → repair）→ 最坏约 **412.5s**。即一次瞬时 5xx/429 重试就足以让后端超过手机的 90s。
  - 用户可见后果：手机在 90s 时 `URLError.timedOut` → `.unreachable`，弹「**连不上后端**：…检查后端进程在跑、同一个 Wi-Fi、防火墙放行」——而后端其实**可达且仍在工作**，属误诊；同时后端继续跑完并继续花 token，结果没人接收。
  - 三个候选（都属行为改动，故未自主执行）：①把手机 timeout 提到 ~180s（用户可见的等待变长，属交互体感，需真机点头）；②压后端预算（如 `timeout=25 / retries=1`，代价是瞬时抖动更容易直接失败）；③给整次识别一个**跨调用共享的截止时间**（最正确，但要改 `pipeline`+`ark` 的调用约定，属结构改动）。round 49 已用 `default-retry-budget` 检查把 (45, 2, 1.5) 钉成「有意为之的常量」，改它 CI 会红，逼改动者重新对照手机的 90s。
- `project.yml` 的 `NSAppTransportSecurity` 含 `NSAllowsArbitraryLoads`（为局域网 HTTP 后端）——**上架 App Store 前必须删**，否则触发审核质询。当前侧载分发不受影响。
- 卡片墙 TimelineView 每帧重建 ~200 卡 + 每卡阴影：round 24 证明能跑，但未在低端机实测帧率；若卡 → prefix 限流（见 next_tasks P2）。
- 方案A 真机复验未完成（round 39）。
- **Live Activity stale / 过期态兜底**：round 46 已在分支 `auto/r46-lockscreen-expiry`（`bddae0c`）实现——Widget `isOver` 命中时锁屏卡褪灰 + 撤冻结倒计时 + 显「已过期」，列表加「已过期」分组；CI run `49768436285` 三 job 全绿、95 tests。**属 UI 档未合 main，待真机点头**。注意：该分支的文档改动（round 46 记忆）只在分支上，main 的状态文件到 round 47 才补记这条待办；将来合并需与 main 的 round 47 文档对齐。

## 数据/隐私边界（指令第九节）
- 不上传源码/用户数据；不把密钥写进代码或日志；截图/OCR 内容属用户隐私，仅本地+局域网后端处理。
- 删数据、改真实用户数据、覆盖原始程序、装高风险依赖、改系统配置、用收费服务、对外发数据、不可逆操作 → **均需人工确认**。
