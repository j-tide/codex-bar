# 使用指南

[返回项目首页](../README.md) · [English](guide.en.md)

## 功能一览

| 功能 | 你可以做什么 |
| :--- | :--- |
| **菜单栏状态** | 同时查看额度进度与任务计数；为零的任务状态自动隐藏，右键菜单提供打开面板、打开 Codex、刷新等快捷操作。 |
| **对话活动** | 识别运行、压缩上下文、等待输入和完成未读状态；结合本地任务元数据与 Codex 未读状态更新列表。 |
| **系统通知** | 开启后接收任务完成、需要处理及应用更新提醒；通知内容不包含对话标题或正文。 |
| **多账号管理** | 通过浏览器 OAuth 添加账号或导入账号 JSON；展示账号身份、组织与套餐，支持刷新、重新授权和移除。 |
| **额度与订阅** | 当前实现为 Plus 展示 5h / 7d 窗口，Pro 展示 7d 窗口；可切换已用 / 剩余口径，查看重置次数与到期时间。订阅日期来自订阅接口，过期缓存会明确标注。 |
| **账号切换** | 选择仅更新登录状态，或切换后重启 Codex；账号变更也会与本机登录文件同步。 |
| **模型评分矩阵** | 与 Codex Radar 首页降智雷达同步四项评测加权成绩，显示本轮测试时间；模型和档位随数据源更新。每 15 分钟刷新，失败时标记并保留本次运行中上次成功的数据。 |
| **本地用量统计** | 按事件发生的本地日期累计 Token，包含缓存输入；查看区间内去重会话数、30 天曲线与 16 周热力图。 |
| **原生外观** | 双列布局、浅色 / 深色主题、中英文即时切换；macOS 26 使用 Liquid Glass，较早版本使用系统材质回退。 |
| **自动更新** | 从 GitHub Releases 检查新版本，在面板内下载、校验并安装，展示下载进度和更新完成状态。 |

## 双平台用量和切号

点击弹窗右上角的 Codex / Antigravity 切换平台，顶部菜单栏的额度进度条会随之切换。上次更新时间显示在切换按钮左侧。底栏的「已用 / 剩余」控制进度条显示的数值。

在 Antigravity 页底栏点「添加」。codex-bar 会打开官方桌面的账号设置，识别当前账号，或发起官方 Google 登录。若缺少辅助功能权限，「添加」会打开系统设置的辅助功能页。允许 codex-bar 后，回到弹窗再点「添加」。已有账号直接显示在额度栏，点邮箱查看对应额度，点「切换」登录其他账号。若当前版本只提供单账号登录，确认切换后会退出原账号并打开 Google 登录页。Google 的登录状态可能同时用于同机 CLI 和 IDE。[Google 登录说明](https://antigravity.google/docs/install/)

Antigravity 页左上角从官方桌面的会话侧栏读取当前窗口可见的进行中对话。切换账号期间暂停显示，窗口和侧栏可读取后会自动更新。

在 Antigravity 页底栏点「导入」，可选择 Antigravity Tools 导出的账号 JSON。账号卡片以邮箱前缀作为显示名，下一行显示完整邮箱。重复邮箱会合并。「查看中」表示正在展开这张卡片，官方桌面核对成功的账号会标记为「当前账号」。待读取的额度显示为「—」。

若浏览器给出一次性授权码，在原登录窗口填写。codex-bar 检测到受支持的授权码输入框时，也可在面板使用「一次性授权码 → 提交授权码」。授权码仅在本次提交使用。待桌面显示目标邮箱，面板才会更新「桌面当前」。取消将停止本次检测；已在官方客户端完成的操作以桌面实际状态为准。

额度按账号和模型组展示。点击右上角刷新时，codex-bar 会先尝试读取官方 agy 的额度。若读取失败且有辅助功能权限，会打开 Antigravity 桌面核对登录账号，再读取模型页的额度。组内窗口可用信息、重置时间和采样时间随来源显示；备用账号显示上次读数。选择图钉即可改变菜单栏关注组。[官方额度面板](https://antigravity.google/docs/cli/commands/usage) · [官方状态行字段](https://antigravity.google/docs/cli/statusline/)

左下显示当前平台的模型智商，右下显示本机 Token 用量。当前速度只使用连续生成样本，完成后有可信生成时间时可显示上次均速。

## 快速开始

### 1. 安装

需要 **macOS 15.6 或更高版本**。与本机 Codex 桌面应用配合使用；账号额度和模型评分需要网络连接。

从 [Releases](https://github.com/j-tide/codex-bar/releases/latest) 选择安装包：

| 安装包 | 安装方式 |
| :--- | :--- |
| **DMG** · 推荐 | 下载 `codexAppBar-*-setup.dmg`，打开后将应用拖入 **Applications**。 |
| **ZIP** | 下载 `codexAppBar-*-release.zip`，解压后将 `codexAppBar.app` 移入 **Applications**。 |

启动后，点击 macOS 菜单栏中的图标打开面板。后续可在应用内更新。

<details>
<summary>首次打开被 macOS 拦截？</summary>

发布脚本会优先使用本机可用的 `Developer ID Application` 或 `Apple Development` 证书签名（跨版本更新可保留辅助功能等系统权限）；无可用证书时才回退到 ad-hoc 签名。若构建未进行 Apple 公证，确认安装包来自本仓库 Releases 后，首次打开可在「系统设置 → 隐私与安全性」中选择「仍要打开」。Release 说明提供安装包的 SHA-256，可用于核对下载文件。

</details>

<details>
<summary>为什么安装包仍叫 codexAppBar？</summary>

项目和应用显示名已更名为 **codex-bar**。为兼容现有安装与自动更新，应用包名 `codexAppBar.app`、发布附件前缀、Bundle ID 和本地数据路径沿用原有命名。旧版本也可能仍显示 CodexAppBar。

</details>

### 2. 添加账号

点击底部的 **添加**，在浏览器中完成 OAuth 登录，再返回应用。也可以通过 **导入** 读取兼容的账号 JSON。授权页面意外关闭时，可在面板中取消等待或重新发起授权。

切换到另一个账号时：

- **仅切换账号**：更新本机登录文件；正在运行的 Codex 在下次读取登录状态时使用新账号。
- **切换并重启 Codex**：更新登录文件并重启 Codex，使新账号立即生效；这会中断正在运行的任务。

### 3. 连接任务状态

在「对话活动」区域按提示 **安装 hooks**。安装器会备份已有 `~/.codex/hooks.json`，合并所需配置，并保留其他 hooks。状态脚本使用 `/usr/bin/python3`。

如需提醒，点击该区域的通知按钮并允许 macOS 通知权限。具体触发场景见 [通知说明](notification-prompts.md)。

### 4. 调整偏好

底部操作栏可切换 **中文 / English**、**浅色 / 深色**、**已用 / 剩余额度**、**任务状态显示**，并在 **10 秒 / 30 秒 / 1 分钟 / 2 分钟**之间调整刷新间隔。右上角刷新按钮会同步刷新账号、额度、模型评分、本地统计并检查更新。

## 数据与隐私

codex-bar 在本机运行，不需要自建后端。它读取本地 Codex 状态，并直接访问账号接口、Codex Radar 和 GitHub Releases。

| 数据 | 来源与用途 |
| :--- | :--- |
| 账号池与当前账号 | `~/.codex/token_pool.json`、`~/.codex/auth.json`；添加、续期或切换账号时可能写入。 |
| 额度与订阅 | ChatGPT / Codex 相关接口；获取额度、账号身份、订阅日期和可用重置次数。 |
| 任务活动 | `~/.codex/codexbar/sessions/` 中的 hook 状态，结合本地 SQLite、任务索引与 `.codex-global-state.json` 解析标题、排序和未读状态。 |
| Token 统计 | 从本地 SQLite 定位会话日志，按 JSONL 中带时间戳的用量增量统计；索引缓存位于 `~/Library/Caches/codexAppBar/`，不保存提示词、回复或凭证。 |
| 模型评分与重置窗口提示 | [Codex Radar](https://codexradar.com/) 的公开数据；评分是第三方评测，重置窗口提示不替代账号实际额度。 |
| 应用更新 | 本仓库的 [GitHub Releases](https://github.com/j-tide/codex-bar/releases)。 |

**请像保护密码一样保护账号文件。** 账号池和导出的 JSON 包含登录凭证，不要提交到仓库、上传到 Issue 或附在截图中。任务通知不携带对话内容；本地用量索引只缓存统计所需的数据。

这是社区项目，与 OpenAI 无隶属关系。部分能力依赖非公开接口和 Codex 内部文件格式，上游变化可能影响兼容性。

## 常见问题

<details>
<summary>为什么没有任务状态或未读计数？</summary>

先确认 hooks 已安装，并在 Codex 中启动一个新任务。任务活动依赖本机事件与可读取的 Codex 数据；完成未读状态还需要与当前账号的 Codex 未读列表匹配。尚未产生事件、已过期或无法关联的状态不会凭空补成未读任务。

</details>

<details>
<summary>为什么用量与额度百分比对不上？</summary>

两者来自不同的数据源。额度由服务端返回；Token 用量统计此设备本地会话中的输入与输出，包含缓存输入，不代表账单金额，也不是额度百分比的换算值。跨设备使用不会自动汇总到本机统计。今天从本地零点开始，本周从周一开始，本月从 1 日开始。

</details>

<details>
<summary>为什么订阅日期或模型评分显示为缓存数据？</summary>

网络或上游接口暂时不可用时，界面可能保留上次结果并标注状态。订阅日期只采用订阅接口返回的有效期，不用登录凭证过期时间代替。模型评分可通过区域内的刷新按钮单独重试。

</details>

## 本地开发

使用带 **macOS 26 SDK 的 Xcode 26 或更新版本**；应用部署目标仍为 macOS 15.6。界面基于 SwiftUI / AppKit，统计使用系统 SQLite。

```sh
git clone https://github.com/j-tide/codex-bar.git
cd codex-bar
open codexBar.xcodeproj
```

选择 `codexBar` scheme 构建运行，或使用脚本：

```sh
# 构建并启动本地开发版
./scripts/restart-local.sh

# 只构建，不启动或替换运行中的实例
./scripts/restart-local.sh --build-only
```

脚本默认构建到仓库内的 `DerivedData/`。每次启动前会检查应用配置、可执行文件、hook 脚本和签名，再将整个应用复制到 `build/local-run/` 下的独立目录运行。即使使用 `--derived-data /tmp/...`，临时文件清理或后续 `clean build` 也不会删除运行副本的资源；校验失败时不会结束当前实例。相对构建路径按仓库根目录解析。

本机只有一张有效的 Apple Development 证书时，脚本会用它给应用和通知助手签名。有多张证书时，可用环境变量 `CODEXBAR_SIGNING_IDENTITY` 指定要持续使用的证书。临时签名随构建内容变化，macOS 可能再次要求辅助功能授权。若已打开权限但开发版仍提示，在弹窗点「定位此应用」找到运行副本，再在辅助功能设置中选择它。

`--run-only` 会检查并复制已有构建产物，不能修复已损坏的产物；遇到资源缺失请去掉该参数重新构建。`--build-only` 不复制应用，也不影响运行中的实例。重启时会同时结束旧的通知 helper；`--skip-kill` 则保留现有实例。`DerivedData/` 与 `build/` 均已被 Git 忽略。历史运行副本不会自动删除，需退出相关应用和通知 helper 后再清理 `build/local-run/`。

日常使用正式版时，将应用安装到 `/Applications` 后启动，避免直接运行 `/tmp`、构建产物或 DMG 挂载卷内的应用。

运行测试：

```sh
xcodebuild test \
  -project codexBar.xcodeproj \
  -scheme codexBar \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
```

启动脚本和 hook 的回归测试：`python3 -m unittest discover -s tests -v`。

### 代码导航与发布

| 目录 | 职责 |
| :--- | :--- |
| `codexBar/Views/` | 双列面板、账号列表、模型矩阵、统计图表与更新组件。 |
| `codexBar/Services/` | OAuth、账号存储、额度刷新、任务同步、通知和更新。 |
| `codexBar/Models/` | 账号、任务状态与元数据模型。 |
| `codexBar/Support/` | 原生菜单栏图标、弹窗行为与 Python hook。 |
| `NotificationHelper/` | macOS 通知辅助应用。 |
| `codexBarTests/` | 额度、账号并发刷新、任务状态、统计与界面回归测试。 |
| `scripts/` | 本地构建、图标生成、DMG 打包与发布工具。 |

发布前配置好 GitHub CLI 登录，并确认工作区与目标提交：

```sh
./scripts/release.sh --dry-run
./scripts/release.sh
```

脚本按 `vYYYY.MM.DD[.N]` 生成版本，构建、签名并校验 ZIP / DMG，通过 GitHub CLI 上传附件并核对 SHA-256。更多参数见 `./scripts/release.sh --help`。
