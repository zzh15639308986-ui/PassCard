# 历史优化记录 · improvement_history.md

>  condensed；完整逐轮细节在 Qoder auto-memory `project-floato-clone-evaluation.md`。

| 轮 | commit | 类型 | 内容 | 结果 |
|---|---|---|---|---|
| 21–23 | c684260→1f78981 | 品牌 | 品牌目录 75→90→100（iTunes 取图标 + 用户补 10 个 logo） | 100 家上墙 |
| 24 | beaf135→1b1de2b | 新功能 | 3D 卡片墙 CardWall（TimelineView 传送带） | 编译错 `\.reduceMotion`→`\.accessibilityReduceMotion`，已修 |
| 25 | 956184a/62c9dd4 | 动效 | 去掉 3D 倾斜（真机变形）+ 慢漂；空态卡片避让胶囊栏 | 真机反馈驱动 |
| 26 | 725ba48 | 视觉 | 卡片墙去标题；品牌 tint 对齐真实图标（umetrip/tongcheng/eleme） | 全绿 |
| 27 | 2b38e50 | 视觉/逻辑 | 高级黑+一行一张+遍历全目录上墙；漂移改绝对时间修切后台跳顶；pickupParcel 字段序 | 全绿 |
| 28 | 8b5316d | 视觉 | 回退高级黑→浅色渐变直角卡 | 全绿 |
| 29 | 5301f47→248ca37 | 交互 | 卡片墙改可拖拽 UIScrollView(UIViewRepresentable) | **真机失败**：fitting-size 塌成窄条 + contentOffset 抢占拖不动 |
| 30/31 | d819b12 | 交互 | 弃 UIViewRepresentable，改原生 ScrollView+LazyVGrid+scrollPosition | 真机：漂移停 + 非连续循环 |
| 32 | 8fde4cd | 交互 | 回 UIScrollView + 补 `sizeThatFits` 返回 proposed | 真机仍拉不动 |
| 33 | 366ba0b | 交互 | gate isTracking/isDragging | 真机仍拉不动；FAB 撞胶囊 |
| 34 | 2a8d5ca | 交互 | **彻底弃 UIScrollView**，回原生 ScrollView+LazyVStack；逐行 scrollTo 漂移 | 教训定稿：手写 UIScrollView-in-SwiftUI 不可靠 |
| 35 | 54e7a19 | 交互 | 每帧 @State currentOffset | 破坏 onReceive(Timer) → 漂移死 |
| 36 | 77bb715 | 交互 | **TimelineView(.animation) 传送带**：doubled VStack + offset 取模连续无缝循环 + DragGesture | 定稿方案 |
| 37 | 130b633 | 布局 | GeometryReader 给传送带真实视口 + clipped 裁进安全区 | 修溢出盖标题 |
| 38 | c15d5e6 | 动效 | 松手惯性（predictedEndTranslation + exp 衰减并入匀速）+ 虚化减轻 0.12/0.88 | 全绿，真机认可 |
| 39 | 654bca7 | 新功能 | **方案A**：双击背面自动取最近系统截图 OCR（ScreenshotFetcher），删手动选图步 | 全绿；真机复验欠 |
| 40 | 398f398(+67b7daf) | 性能 | **日期解析 + 品牌图标记忆化**（NSCache，跨时区失效）；计时探针量完即撤 | 实测 514.5x，82 测试 0 失败，全绿 |
| 42 | 2bc142d | 性能/测试 | **导入拒绝键批量写**：删 n 张卡从 n 次「读整个数组→建 Set→写回」改为 1 次；`importFromSystem`/`autoImportFromSystem` 的拒绝过滤只读一次集合；`PassStore` 加 `init(directory:)` 做测试隔离，补 6 个持久化/拒绝键正确性测试 | 实测写 **349.9x**（400 键 258.95ms→0.74ms）、读 **48.7x**（60 事件/400 键 7.02ms→0.14ms）；**87 tests / 0 failures** |
| 43 | e12caea | 质量 | **方案A 截图去重复有损编码**：`ScreenshotFetcher.imageData` 不再 `UIImage→jpegData(0.9)`，直接返回相册原始 data，HEIC/PNG→JPEG+缩放统一由下游 `ImagePreparer` 单次做（OCR 前少一代有损）；去冗余 `import UIKit`（改 `import Foundation`） | 分支 dispatch run `49706247451` 三 job 全绿；87 tests（未改测试文件，沿用） |
| 44 | 7bfd938 | 性能/测试 | **拒绝键集合有界化**：`rejectedImportKeys` 由只增不减的 Set 改为插入有序数组 + 上限 `maxRejectedKeys=500`、超限淘汰最旧（安全：导入只检验即将发生事件的 key，旧 key 属已过去事件不再拉取）；存储格式不变免迁移；补 `testRejectKeysAreBoundedAndEvictOldest` | 分支 dispatch run `49710317014` 三 job 全绿；**88 tests / 0 failures**（实测日志 `Executed 88 tests`） |
| 45 | 0e58408 | 测试 | **ImagePreparer 契约测试**：给识别链路唯一图像归一化点（每张图都过、v1.0.2 刚改过却零覆盖）补 5 个纯图像用例——超长边缩放保持比例、不放大、恒输出 JPEG（魔数 FFD8FF 验证）、非图像透传。纯测试，app 二进制同 v1.0.3 | 分支 dispatch run `49713053359` 三 job 全绿；**93 tests / 0 failures**（实测日志 `Executed 93 tests`） |
| 47 | 5aec2c8 | 测试/结构 | **RecognitionClient 传输契约测试 + URLSession 注入**：`RecognitionClient` 加 `session: URLSession = .shared`（`init` 同名默认参数，两个既有调用点不动），`recognize`/`checkHealth` 改用注入的 session；新增 `Tests/RecognitionClientTests.swift` 12 个用例——请求形状（path/POST/GET、`Content-Type` 用 `ImagePreparer` 的 mime、有 token 才发 Bearer、`timeoutInterval` 用客户端值、上传字节就是归一化那份，靠 drain `httpBodyStream` 才看得见）、状态码映射（200 与 **422 都是可用结果**、5xx→`.http` 原样带后端 `error`、非 JSON 用原文、空 body→「（空响应）」、5000 字 body 截断到 300、坏 JSON→`.decoding` 带前 400 字）、`URLError`→`.unreachable` 且用户文案含「连不上后端/同一个 Wi-Fi/防火墙」、`checkHealth` 四分支。stub 走 `URLSessionConfiguration.ephemeral` + `protocolClasses`，不注册全局协议 | 分支 dispatch run `49891996848` 三 job 全绿；**105 tests / 0 failures**（实测日志 `Executed 105 tests`）。前两次 dispatch（`49881585179`、`49885014705` attempt 1）两个 macOS job 排队 15m02s、`steps=0` 被容量取消；attempt 2（rerun-failed-jobs）真跑起来但测试文件两处 `XCTAssertEqual(try await …)` 编译失败 → 把 await 提到局部变量后全绿 |
| 48 | 38231c6 | 测试 | **后端 server.py HTTP 契约测试**：`/healthz` 与 `/recognize` 是手机唯一的后端入口、响应形状与 iOS `RecognitionClientTests` 互为镜像（422 算可用结果、5xx 带 `error` 字段、401 文案），此前零覆盖。新增 `backend/test_server.py` 13 个用例：healthz 200 带 `model`、未知路径 404、原始字节 200 且 pipeline 收到的字节/mime 与请求逐字节一致、`ok=false`→422 仍带完整结果体、JSON+b64 解码（缺省 mime→`image/jpeg`）、坏 JSON/缺 `image_b64`/空图→400（空图不触达 pipeline）、`ArkError`→502 带原文、未捕获异常→500 `internal:` 且 keep-alive 存活后续照常 200、`PASSCARD_TOKEN` 双路由 401/放行、坏 `Content-Length`→400（裸 socket 发畸形头）。真实 `ThreadingHTTPServer` 临时端口 + 假 pipeline，离线无 Ark key；因 PAT 无 `workflow` scope，挂进 `test_pipeline.py` 的 `__main__`（+3 行）保持 CI 入口不变。本地 py3.12 先跑绿（13/13、失败路径 exit 1、compileall 过）再上 CI | 分支 dispatch run `50778260918` 三 job 全绿**一次过**（无容量取消）；iOS **105 tests / 0 failures**（未改 Swift，沿用）；后端实测日志 `30 cases: 30 passed` + `13 checks: 13 passed, 0 failed`。ff 合 main、tag `v1.0.6`、暂存 `喵卡-20261221-18-23.ipa`（3,220,370 B，app 二进制同 v1.0.5） |
| 49 | 3c5969a | 测试/修复/加固 | **后端 ark.py 传输契约测试 + 2 处边界崩溃修复 + 密钥不回泄**：`ark.py` 是唯一花钱的路径（重试次数、瞬时状态码判定、错误详情长度、token 累计口径都直接影响账单与真机成败），此前传输层零覆盖。①`ArkClient` 加 `transport`/`sleep` 带默认值注入点（默认即真函数，`server.py`/`measure.py` 调用点一行没改）；②修 2 处会变裸 500 的边界——顶层非 dict 响应（`_accumulate` 先 `data.get()` 抛 `AttributeError`）、`content: null`（`complete_text` 的 `.strip()` 抛 `AttributeError`，而分类器是每次识别第一跳）→ 均归为 `ArkError`（502 带原文）；③HTTP 错误详情先 `replace(api_key, "[redacted]")` 再截断 400 字（网关可能回显 `Authorization`，该文本会走到服务端日志与手机弹窗）；④新增 `backend/test_ark.py` 15 个用例：请求形状与 Bearer 头/超时透传、`thinking:{disabled}` 必须上线（否则账单与延迟都涨）、endpoint 解析（默认 + `ARK_ENDPOINT` 代理）、成功路径 text/json、usage 跨调用累计且跳过非数字、5 种畸形响应 → ArkError、**400 不重试（1 次调用、0 次等待）**、**429 按 `backoff**attempt`=[1,1.5] 重试满 `retries+1` 次**、**503 后第二次成功仍出卡**、详情截断 400 + 密钥抹除、URLError/TimeoutError 均按 network 重试、默认重试预算 (45,2,1.5) 且 seam 默认真函数、`load_env_file` 现有环境优先/去引号/BOM/`split('=',1)`/只回键名、`encode_image` 字节精确往返 | 分支 dispatch run `50878266030` 三 job 全绿**一次过**（无容量取消）；iOS **105 tests / 0 failures** + `** TEST SUCCEEDED **`（未改 Swift，沿用）；后端实测日志 `30 cases: 30 passed` + `13 checks: 13 passed` + **`15 checks: 15 passed, 0 failed`**，密钥扫描 clean。**变异探针实测 7/7 被抓、exit=1**（429 当致命 / 去密钥抹除 / 少一次重试 / 去非 dict 守卫 / 去 content-str 守卫 / 退避压平 / env 文件覆盖 shell）。ff 合 main、tag `v1.0.7`、暂存 `喵卡-20261222-03-27.ipa`（3,220,368 B，**app 二进制逐字节同 v1.0.6**，实测两包内 Mach-O sha256 前缀均 `dd349e651b849ddf`）。顺带查出**超时预算错配**：手机 `RecognitionClient.timeout=90s`，而后端单次 Ark 调用最坏 137.5s、pipeline 最多 3 次 → 已记入 known_issues 待用户拍板 |

## 沉淀的硬教训
1. iOS 17 无平滑编程滚动 API；卡片墙最终解 = TimelineView 传送带 + DragGesture + 取模无缝。
2. 手写 UIScrollView 嵌 SwiftUI 三连败（fitting-size 塌陷 / contentOffset 抢拖拽）→ 用原生。
3. CI 绿 ≠ 真机可用，尤其动效；macOS free-tier runner 常排队/取消（rounds 10/15/23/29/31/33）。
4. `presentation` 是计算属性会被列表重算多次 → 纯函数结果该记忆化。
5. 量完即撤昂贵计时测试，留廉价正确性测试当门禁（round 40、42 两次都这么做，数字都来自 CI 真实日志）。
6. 分支 ref 用 `workflow_dispatch` 就能跑 CI（push 只对 main/master 触发）；`git branch` 推送本身不会跑 CI。
7. macOS arm64 runner 容量不足时 job 会在 queued/in_progress 阶段被直接取消，注解写「not acquired by Runner of type hosted」——**不是代码错**，rerun-failed-jobs 可能再次被取消，改用新的 dispatch 重试；同一 commit 在分支 ref 上往往能排上。
8. 识别链路里图像编码只能有**一个归一化点**（`ImagePreparer`）；上游若再压一道有损 JPEG，纯属在 OCR 之前多劣化一代文字，且与下游编码重复（round 43 删掉 `ScreenshotFetcher` 的 `jpegData(0.9)`）。
9. **要测传输层就得先有注入点，但注入点可以给默认值**（round 47）：`RecognitionClient` 加 `session: URLSession = .shared` 后，两个既有调用点一行没改、行为一字不变，却换来了 12 个能跑的契约测试。测试侧用 `URLSessionConfiguration.ephemeral` + `protocolClasses` 挂 stub，比 `URLProtocol.registerClass` 干净（不污染全局、不用 teardown 注销）。两个坑：①URLSession 交给 `URLProtocol` 的请求里 `httpBody` 是 nil，上传字节在 `httpBodyStream` 里，要 open/read/close 抽干才看得见；②**XCTAssert 系列的参数是 autoclosure，不支持 `await`**，必须 `let x = try await …` 再断言，否则报 `'async' call in an autoclosure that does not support concurrency`——而且这类错只在 CI 的 `Run unit tests` 步暴露（`Build` 步不编测试 target）。
10. **后端是本仓库唯一能在本机全量验证的部分**（round 48）：`backend/` 纯 stdlib Python，Windows 上 `py test_pipeline.py` 就能跑完整套件（含起真实 HTTP 服务器），迭代不烧 macOS 分钟、不受 runner 容量摆布——测试先本地跑绿再上 CI，本轮 dispatch 一次过。同法可测的下一步候选：`pipeline.py` 更多分支、`ark.py` 传输层（同 round 47 的 URLSession 注入思路，给 `urlopen` 开注入点）。跨端契约要**两端各钉一份镜像测试**（iOS 钉「422 我认」，后端钉「ok=false 我发 422 且带体」），单端测试拦不住两端一起漂移。
11. **写完测试要用变异探针证明它会咬人**（round 49）：新测试全绿不等于有用——可能是永远绿的装饰。做法：把被测代码逐个改坏（去掉 `!= 429` 守卫、去掉密钥抹除、少一次重试、压平退避表、去掉类型守卫、让 env 文件覆盖 shell），每改一次跑一次测试，要求**每个变异都被对应检查抓到且退出码为 1**，跑完立即还原并复跑全套。本轮 7/7 命中。附带收益：探针本身就在读代码的失败分支，round 49 正是这样发现「顶层非 dict 响应」会让 `_accumulate` 抛 `AttributeError` 变裸 500。
12. **厂商边界上的类型守卫要放在字节变成 Python 的那一刻**（round 49）：`ark.py` 的 `_post` 是唯一读到 Ark 原始响应的地方，`isinstance(data, dict)` 与 `isinstance(content, str)` 两个守卫放在这里，`_accumulate`/`_content`/`complete_text` 就全都安全；分散到各调用点则总会漏一个（漏的那个恰好是每次识别的第一跳分类器）。同理，**错误详情要在截断之前抹掉密钥**——先截断再抹除会让跨界的 key 残留在末尾。
