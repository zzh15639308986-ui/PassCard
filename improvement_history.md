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
