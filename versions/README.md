# versions/ · 版本管理

每个正式发布版本在此登记。**完整可运行程序的权威快照 = Git tag + 提交历史**（源码完整、可独立检出并用 CI 构建出侧载包）。

## 登记规则
- 每个版本唯一版本号，遵循 修Bug→PATCH / 加功能→MINOR / 重大架构→MAJOR。
- 记录：创建时间、本轮主要改动、测试结果、对应 Git commit、侧载包文件名与大小。
- 禁止覆盖/删除历史版本；保留明确的「最新稳定版本」（见 `../stable_version.md`）。

## 索引
| 版本 | 时间 | commit | 侧载包 | 测试 | 说明 |
|---|---|---|---|---|---|
| **v1.0.7（当前稳定）** | 2026-12-22 | `3c5969a`（tag `v1.0.7`，回滚点 tag `pre-r49-20261222`=`94e51e9`） | `喵卡-20261222-03-27.ipa` (3,220,368 B，sha256 前缀 `942a7cb22a56f9b0`，**app 二进制逐字节同 v1.0.6**，实测 `dd349e651b849ddf`) | iOS 105 / 0（实测日志）；后端 30 用例 + 13 server 检查 + 15 ark 检查 / 0（实测日志） | round 49：后端 `ark.py`（唯一花钱的路径，此前传输层零覆盖）——加 `transport`/`sleep` 带默认值注入点（两个调用点一行没改）；**修 2 处裸 500**：顶层非 dict 响应（`_accumulate` 先 `data.get` 抛 AttributeError）与 `content: null`（分类器是每次识别第一跳，`.strip()` 抛 AttributeError），现均归为可诊断 ArkError；**隐私加固**：HTTP 错误详情先抹掉 API key 再截断 400 字（网关可能回显 `Authorization`，而该文本会走到日志与手机弹窗）；新增 `backend/test_ark.py` 15 个契约用例（400 不重试 / 429·5xx·URLError·Timeout 按 `backoff**attempt`=[1,1.5] 重试 `retries+1` 次 / 503 后第二次成功仍出卡 / usage 跨调用累计且跳过非数字 / 5 种畸形响应 → ArkError / 默认重试预算 45·2·1.5 / `load_env_file` 现有环境优先·去引号·BOM·只回键名 / `encode_image` 字节精确往返 / `thinking:{disabled}` 必须上线）。**7 个变异探针 7/7 被对应检查抓到、exit=1**；分支 dispatch run `50878266030` 三 job 全绿一次过 |
| v1.0.6 | 2026-12-21 | `38231c6`（tag `v1.0.6`，回滚点 tag `pre-r48-20261221`=`47fcbb4`） | `喵卡-20261221-18-23.ipa` (3,220,370 B，sha256 前缀 `e102956a38b6ef0e`，app 同 v1.0.5) | iOS 105 / 0（实测日志）；后端 30 用例 + 13 契约检查 / 0（实测日志） | round 48：纯后端测试——给 `server.py` HTTP 层（手机唯一后端入口，此前零覆盖）补 13 个契约用例（healthz 带 model / 原始字节与 mime 逐字节透传 / **ok=false→422 仍带结果体**，与 iOS 侧镜像 / b64+JSON 解码 / 坏 JSON·缺键·空图→400 / ArkError→502 / 未捕获异常→500 且 keep-alive 存活 / token 401 / 坏 Content-Length→400）；真实 ThreadingHTTPServer 临时端口 + 假 pipeline，离线无 key；挂进 `test_pipeline.py` 入口（ci.yml 改不了）；分支 dispatch run `50778260918` 三 job 全绿一次过 |
| v1.0.5 | 2026-12-17 | `5aec2c8`（tag `v1.0.5`，回滚点 tag `pre-r47-20261217`=`22ff7c7`） | `喵卡-20261217-04-15.ipa` (3,220,365 B，sha256 前缀 `bab2b142ce6e0d56`) | 105 / 0 失败（实测日志） | round 47：`RecognitionClient` 加可注入 `session`（默认 `.shared`，行为不变）+ 新增 12 个传输契约测试（请求形状 / 200 与 422 都算可用 / 5xx→`.http` 带后端 message / 空 body→「（空响应）」/ 超长 body 截断 / 坏 JSON→`.decoding` / `URLError`→`.unreachable` 且文案含 LAN 排查清单 / `checkHealth` 四种分支）；用 ephemeral config 的 `protocolClasses` 注入 stub，不碰全局状态；分支 dispatch run `49891996848` 三 job 全绿 |
| v1.0.4 | 2026-12-16 | `0e58408`（tag `v1.0.4`，回滚点 tag `pre-r45-20261216`=`83542ba`） | `喵卡-20261216-11-53.ipa` (3,220,181 B，app 同 v1.0.3) | 93 / 0 失败（实测日志） | round 45：纯测试——给识别链路唯一图像归一化点 `ImagePreparer.prepare` 补 5 个契约用例（缩放保持比例/不放大/恒 JPEG/非图像透传）；测试不进 ipa 故 app 二进制同 v1.0.3；分支 dispatch run `49713053359` 三 job 全绿 |
| v1.0.3 | 2026-12-16 | `7bfd938`（tag `v1.0.3`，回滚点 tag `pre-r44-20261216`=`f97c1a0`） | `喵卡-20261216-11-38.ipa` (3,220,172 B) | 88 / 0 失败（实测日志） | round 44：拒绝键集合有界化——`rejectedImportKeys` 改插入有序数组 + 上限 500、淘汰最旧（安全：导入只检验即将发生事件的 key）；存储格式不变免迁移；补淘汰测试；分支 dispatch run `49710317014` 三 job 全绿 |
| v1.0.2 | 2026-12-16 | `e12caea`（tag `v1.0.2`，回滚点 tag `pre-r43-20261216`=`296fc2e`） | `喵卡-20261216-11-09.ipa` (3,219,804 B) | 87 / 0 失败（沿用，未改测试文件） | round 43：方案A 截图去掉多余的 `jpegData(0.9)`，HEIC/PNG→JPEG 与缩放统一交 `ImagePreparer` 单次做（OCR 前少一代有损）；分支 dispatch run `49706247451` 三 job 全绿 |
| v1.0.1 | 2026-12-16 | `2bc142d`（tag `v1.0.1`，回滚点 tag `pre-r42-20261216`=`7518ec1`） | `喵卡-20261216-05-33.ipa` (3,219,955 B) | 87 / 0 失败 | round 42：导入拒绝键批量写（实测 349.9x）+ 导入过滤一次读集合（48.7x）+ `PassStore.init(directory:)` 测试隔离 + 6 个持久化/拒绝键测试；main CI run `49651308115` 三 job 全绿 |
| v1.0.0（基线） | 2026-12-14 | `67b7daf`（构建 `398f398`） | `喵卡-20261214-11-28.ipa` (3,221,756 B) | 81 / 0 失败 | round 40：日期解析+品牌图标记忆化，实测 514.5x |

## 离线整树快照（待定）
是否在 `versions/vX.Y.Z/` 内额外复制整棵源码树（排除 `.git`/缓存/venv）——与 git 冗余且占磁盘，**默认不做**，仅存上表元数据 + git tag。如需离线副本请告知，我会在每次发布时生成。
