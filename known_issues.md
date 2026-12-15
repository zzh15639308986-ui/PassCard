# 已知问题 · known_issues.md

## 验证能力缺口（最高优先，结构性）
- **本机无法运行 iOS 程序**：Windows，无 macOS/Xcode/模拟器/真机。编译、单测、打包只能在 GitHub Actions macOS runner 上跑。→ 指令要求的「运行当前程序建立基准」本地做不到，只能用 CI 构建+单测作基准。
- **CI 绿 ≠ 真机可用**：动效/布局/权限类改动只能在用户 iPhone 上验证。历史上卡片墙滚动连续多轮 CI 全绿但真机坏（round 29–38）。→ 任何 UI 改动的「真实可验证」发布门禁，必须有用户在环，自主循环无法独立满足。

## CI / 基础设施
- macOS free-tier runner 并发=1，`ios-build-and-test` 常排队数分钟甚至被取消（rounds 10/15/23/29/31/33），非代码错误；靠 rerun-failed-jobs 恢复。
- 签名产物/日志下载需两步（NoRedirect 拿 302 Location，再无 auth 头 urlopen），否则 403。
- 凭据：`git credential fill`（空格），token 用 `line.split('=',1)[1]` 解析；**绝不 `git credential reject`**（会清空 store，GCM 弹窗在云 VM 渲染不出）。

## 代码/配置待办
- `project.yml` 的 `NSAppTransportSecurity` 含 `NSAllowsArbitraryLoads`（为局域网 HTTP 后端）——**上架 App Store 前必须删**，否则触发审核质询。当前侧载分发不受影响。
- 卡片墙 TimelineView 每帧重建 ~200 卡 + 每卡阴影：round 24 证明能跑，但未在低端机实测帧率；若卡 → prefix 限流（见 next_tasks P2）。
- 方案A 真机复验未完成（round 39）。

## 数据/隐私边界（指令第九节）
- 不上传源码/用户数据；不把密钥写进代码或日志；截图/OCR 内容属用户隐私，仅本地+局域网后端处理。
- 删数据、改真实用户数据、覆盖原始程序、装高风险依赖、改系统配置、用收费服务、对外发数据、不可逆操作 → **均需人工确认**。
