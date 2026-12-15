# 当前稳定版本 · stable_version.md

## v1.0.1（当前稳定，= round 42 产物，2026-12-16）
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
- 已发布：v1.0.0（round 40 性能记忆化）、**v1.0.1（round 42 数据层性能 + 测试补强，当前稳定）**。
- 下一个候选：拒绝键集合上限 / 其它 P3 性能修复 → v1.0.2；新增功能 → v1.1.0。
