# 项目状态 · project_state.md

> 自主研发记忆（断点恢复用）。跨会话的权威记忆是 Qoder auto-memory；本文件是仓库内、人可读的当前状态快照，每轮发布后更新。

## 程序是什么
- 名称：**喵卡 / PassCard** —— iOS 17 SwiftUI 应用，「浮屏/Floato」的克隆：截图 → OCR 识别 → 生成凭证卡 → 钉到锁屏 Live Activity。
- 分发：免费签名 + **SideStore** 侧载到用户真实 iPhone（无 App Store、无 App Group）。
- 后端：Python OCR/识别服务（`backend/`），局域网 HTTP。**纯 stdlib，Windows 本机 `py test_pipeline.py` 可全量验证**（round 48 起含 `test_server.py` 的 13 个 HTTP 契约检查，round 49 起含 `test_ark.py` 的 15 个 Ark 传输契约检查，round 50 起含 `test_passes.py` 的 13 个字段校验/强制转换检查 + `test_cache.py` 的 11 个缓存检查；四个模块都挂在 `test_pipeline.py` 入口下，CI 入口不变，共 82 项）。
- 组件：主 App（`Sources/`，33 个 .swift）、锁屏 Widget 扩展（`Widget/`）、工具脚本（`tools/`）。

## 技术栈
- Swift 5.0，部署目标 **iOS 17.0**（`project.yml`，MARKETING_VERSION 0.1.0）。
  - 注意：`scrollPosition(y:)` / `ScrollPosition` / `onScrollGeometryChange` 是 **iOS 18 only**，本项目用不了。
- 由 XcodeGen（`project.yml`）生成工程。
- CI：**GitHub Actions**（`.github/workflows/ci.yml`），3 个 job：`ios-build-and-test`（macOS，跑 Swift 单测）、`sideload-ipa`（产出可侧载 `PassCard-unsigned-ipa`）、`backend-tests`。推 main 自动触发。（想加 `paths-ignore` 让纯文档 push 跳过 macOS，但当前 PAT 无 `workflow` scope、推不了 `ci.yml`，见 `known_issues.md`。）

## 构建/验证的现实约束（关键）
- **本机是 Windows，没有 macOS/Xcode/模拟器/设备** → 任何编译、单测、打包都只能在 CI 上跑；本地无法「运行当前程序建立基准」。
- **CI 绿 ≠ 真机可用**：UI/动效类改动只能在用户的 iPhone 上验证。round 29–38 的卡片墙滚动就是反复「CI 全绿但真机坏」。这是自主发版门禁的最大缺口。

## 当前稳定版本
见 `stable_version.md`。**v1.0.8**：main `156b0db`（tag `v1.0.8`，回滚点 tag `pre-r50-20261223`=`13aa8aa`），侧载包 `喵卡-20261223-03-58.ipa`（3,220,364 B，**app 二进制与 v1.0.6/v1.0.7 逐字节相同**，实测 Mach-O sha256 前缀均 `dd349e651b849ddf`、3,082,784 B——round 49/50 都是纯后端改动），分支 dispatch CI run `51150297179`（attempt 1 的 `sideload-ipa` 被 macOS 容量取消 steps=0，`rerun-failed-jobs`→201，attempt 2 三 job 全绿），iOS **105 tests / 0 failures** + 后端 **82 项全绿**（30 用例 + 13 server + 15 ark + 13 passes + 11 cache，实测日志）。上一版 v1.0.7 = `3c5969a`（round 49，ark.py 传输契约测试）。
- **后端在途**：round 50 修的是 `passes.py`（`is_blank`/`parse_number`/epoch 区间/拒绝 bool）与 `pipeline.py`（缓存原子写 + 全容错读 + 写失败不丢结果）——两者都只影响识别判决，不动 HTTP 契约，故 iOS 侧无需改动。
- **在途（未发布）**：round 46「锁屏过期兜底 + 列表『已过期』分组」仍在分支 `auto/r46-lockscreen-expiry`（commit `bddae0c`，CI run `49768436285` 三 job 全绿、95 tests，已暂存 `喵卡-20261216-18-15.ipa`）。**属 UI 档，按门禁未合 main、未打 tag，待用户真机点头后才发布**。该分支基于 v1.0.4，合并时需与 main 上 round 47 的文档改动对齐；round 46 的详细记忆（含研究结论）也只在分支上。

## 核心模块地图
- 识别入口：`Sources/Views/PassListView.swift`（`recognize(_:)`）、`Sources/Models/ScreenshotFetcher.swift`（方案A 取最近截图；round 43 起直接返回相册原始 data，不再自己压 JPEG）、`Sources/Networking/RecognitionClient.swift`（round 47 起有可注入的 `session: URLSession = .shared`，`Tests/RecognitionClientTests.swift` 12 个用例覆盖请求形状与全部错误映射）、`ImagePreparer.swift`（**唯一归一化点**：HEIC/PNG→JPEG + 长边 1600 缩放 + jpeg 0.85）。
- 数据/呈现：`Sources/Shared/Pass.swift`、`PassPresentation.swift`（计算属性，列表每渲染重算 5–6 次）、`JSONValue.swift`（`PassDateParser` 已记忆化）、`PassBrand.swift`（100 家品牌，`image` 已记忆化）、`PassType.swift`。
- 自动化通道：`Sources/App/AutoCollect.swift`（剪贴板拾取 / 日历提醒静默导入 / 回到 App 自动钉 / 每日定时钉 / 导入拒绝去重；round 42 起拒绝键走 `rejectImportKeys(_:)` 一次批量读改写；round 44 起 `rejectedImportKeys` 有界化——插入有序数组 + 上限 `maxRejectedKeys=500`、淘汰最旧）。
- 锁屏：`Sources/Models/LiveActivityController.swift`、`Sources/Shared/PassActivityAttributes.swift`、`PassActivityIntents.swift`、`Widget/`。
- App Intents 桥：`Sources/App/PassIntents.swift`（`AddPassIntent`，openAppWhenRun，仅 String/Bool 跨进程经 UserDefaults）。
- 卡片墙：`Sources/Views/CardWall.swift`（round 38：TimelineView(.animation) 传送带 + 松手惯性 + 轻虚化）。
- 后端（`backend/`，与 iOS 一一对应的另一半契约）：`server.py`（HTTP 入口，`/healthz` + `/recognize`，状态码与 iOS `RecognitionClientTests.swift` 互为镜像）、`pipeline.py`（分类→抽取/兜底→校验→归一化，含结果缓存，`CACHE_VERSION` 改动即让旧缓存失效）、`passes.py`（9 种票型目录 + `validate`/`normalise_fields`，**两者必须同一个判决**，共用 `is_blank`/`parse_number`）、`ark.py`（唯一花钱的路径，火山 Ark VLM，`transport`/`sleep` 可注入）、`prompts.py`、`measure.py`。
- 其它：`PassStore`（持久化；round 42 起有 `init(directory:)` 测试隔离入口，`Tests/PassStorePersistenceTests.swift` 覆盖存取/字段编辑/损坏文件隔离/删除与拒绝键）、`PassReminders`、`PassEventKit`、`PassHistory`、`PassSearch`、`PassSeatMap`、`PassImport`、`TextSnapshot`。

## 自主运行（round 41 起）
- 用户已拍板：①形态=**无人值守定时任务**（qoder_cron，本机 local，id `0ffa13bb-01aa-4f70-bef2-c00135e2ad54`，cron `0 3 * * *` Asia/Shanghai，独立会话，Full Access）；②发版=**分级门禁**（CI 可验证的非 UI 改动 CI 全绿后自动合 main+暂存侧载包；UI/动效类绝不自动合，只留分支+预览+等真机点头）。
- 运行协议见仓库内 `AUTONOMOUS_DEV.md`；每次定时运行先读它 + 本套状态文件做断点恢复。
- 控制成本/暂停：让主对话用 qoder_cron disable/remove 该 id，或改 schedule 频率。通知落在该自动化自己的 Automations 会话，不回主对话。
