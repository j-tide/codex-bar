# codex-bar 架构地图

起点为 `f2c20ff`。生产系统包含一个 macOS 应用 target、嵌入包中的通知 helper、安装到 Codex 的 Python hook。Xcode 使用同步目录和默认 MainActor 隔离，Swift 文件夹是逻辑边界。发布名、安装路径、数据位置及 bundle 标识具有跨版本兼容要求。下图箭头表示调用或读取方向。

```mermaid
flowchart TD
  App[codexBarApp / 状态栏控制器] --> Panel[MenuBarView / 平台面板]
  App --> Timer[BackgroundRefresher]
  Panel --> Codex[TokenStore / RefreshService / WhamService]
  Timer --> Codex
  Codex --> Auth[账号池 / 活跃登录 / HTTP / rollout 额度快照]
  Panel --> AG[AntigravityStore]
  Timer --> AG
  AG --> Native[账号库 / 凭证库 / 云额度 / CLI / 桌面 AX]
  Panel --> Tasks[TaskCenterService / AntigravityTaskCenter]
  Tasks --> Inputs[TaskActivityRepository / CodexStatsDB / 桌面会话索引]
  Hook[Python hook] --> Files[版本化会话记录与旧单文件]
  Inputs --> Files
  Tasks --> Notify[TaskNotificationService / NotificationBridge]
  Notify --> Helper[嵌入式通知 helper 与 URL 回调]
  Panel --> Stats[TokenStatsService / NativeOutputMonitor]
  Timer --> Stats
  Stats --> Indices[平台用量索引 / 各平台日志]
  Panel --> Radar[CodexRadarService / GeminiRadarService]
  Radar --> Public[各自的公共数据契约]
  App --> Updates[AppUpdateService / GitHub Release]
```

## 状态所有权与开发入口

| 修改的概念 | 写入与决策所有者 | 读取方、接口、兼容和测试 |
| --- | --- | --- |
| Codex 账号与凭证 | `TokenStore` 管理池、活跃文件同步、账号键和凭证修订。OAuth 与导入构建账号，刷新服务提交带修订的结果 | 外部桌面写入也是输入。身份和仍在运行的请求可能过期。见 AccountRefreshRace、OAuthLifecycle |
| 套餐、额度、订阅 | `CodexQuotaPlan` 决定 Plus 5h；WHAM 解释服务端窗口，live resolver 仅用匹配方案、重置时刻及有效采样进行校正；TokenStore 提交 patch | 7d、无时长旧响应、旧字段迁移、订阅接口缓存分别有语义。见 WeeklyQuota、AccountPlanBadge |
| Antigravity 身份与额度 | `AntigravityStore` 协调桌面证据和操作生命周期；AccountLibrary 写入账号和历史额度，CredentialStore 保存凭证，QuotaReader、CloudQuotaClient 提供观测 | 已选择账号、官方桌面当前账号、缓存读数各有生命周期。见 AntigravityStore、NativeQuotaStore、Switch、CloudQuota |
| Codex 活动与未读 | Python hook 产生记录；Repository 监视并读取，ReadStateMonitor 提供身份作用域，TaskReadState 管理本地确认，TaskCenterService 发布快照 | SQLite、session index、sidebar order、turn reader 补齐显示，任务标题不得进入通知。TaskCenterCore、CodexReadState、Python hook 测试 |
| Antigravity 活动 | TaskCenter 消费 DesktopAccess、ActivityIndex 中可核对的桌面/本机证据 | 扫描、未读和切换期间可见性遵守平台规则。见 AntigravityActivityIndex、ConversationActivity |
| 用量与速度 | 两个 usage index 独占各自 v1 缓存，按各自事件身份去重；TokenStatsService 持有已发布快照。NativeOutputMonitor 和 TokenOutputMeter 管理输出采样 | 日期区间、日分桶、会话并集；速度取连续样本。见 TokenUsageIndex、AntigravityUsage、NativeOutputSample |
| Radar | CodexRadarService 独立刷新重置窗口和四项评测，GeminiRadarService 合并并发请求并有磁盘缓存 | 两者对过期响应和失败的处理有差异。见 CodexRadarCurrentContract、Intelligence、GeminiRadar |
| 面板、状态栏、偏好 | AppStatusBarController 持有 NSStatusItem 和常驻 panel；MenuBarView 管理交互，平台/主题/语言/额度口径等按原键持久化 | PopupGlass/Motion、状态色板、quota presentation 供视图消费。布局、Reduce Motion、明暗语言和旧系统回退受 UI 测试约束 |
| 通知与更新 | TaskNotificationService 管理授权和去重；NotificationBridge 与 helper 跨进程通信。AppUpdateService 管理检查、下载、校验、安装和状态转换 | NotificationCenter、helper URL 路由和更新包签名是系统边界。见 TaskCenterCore、AppUpdateAsset、Python release signing |
| 构建与运维 | Xcode target、helper 构建脚本、restart-local、release、package-dmg 各自负责产物生命周期 | PR CI 构建、签名验证、Python + Xcode 测试。调试副本、发布版本、签名身份选择和 AX 授权相互关联 |

## 当前代码入口与检查

[完整文件依赖图](dependencies.dot) 使用调用文件指向声明文件。节点覆盖 app target 下全部 Swift 源文件，边来自编译器记录的本仓库符号引用。运行时的通知投递、URL 回调、外部进程、Python hook 和数据文件交互见上方架构图。按功能并行修改时，可先从以下所有者开始。

| 改动 | 首选入口 | 行为证据 |
| --- | --- | --- |
| 额度接口增加字段或变更窗口 | WhamAPI 构建请求；WhamPayload 解码；CodexQuotaWindow 统一秒和分钟。WhamService 编排刷新顺序和修订提交 | WeeklyQuotaTests、AccountRefreshRaceTests |
| 桌面身份字段、任务未读作用域 | TokenClaims 读取本地声明；AccountBuilder 保留账号键优先级；CodexReadStateReader 校验三段格式和本地身份作用域 | CodexReadStateTests、OAuthLifecycleTests |
| 用量或会话日志格式 | 各平台解析器维护去重规则；CompleteLineReader 返回最后完整行偏移；UsageDayKey 和 TokenUsageSnapshot 供索引与 UI 共用 | CompleteLineReaderTests、两平台 Usage 测试、TokenUsageHistoryTests |
| 菜单布局、读数、偏好 | PopupLayout、MetricFormat、CodexStatusPalette；PanelPreferences 管理共享持久化键，LanguageSettings 与 RefreshFrequencySettings 发布各自状态 | CompactPopoverTests、MenuBarGlassPanelTests、PanelPreferencesTests |
| 源数据与本地文件路径 | DesktopDataPaths 提供共享桌面目录；两个 usage index 分别管理 v1 缓存；CodexStatsDB 只读线程元数据 | DesktopDataPathsTests、TokenUsageIndexTests、AntigravityUsageTests |
| 评分和更新来源 | CodexRadarFourTaskResults 解释当前网站评分；GeminiRadarRound 解释另一套数据；GitHubReleaseClient 负责 API、Atom 和网页回退 | Radar 系列、GeminiRadarTests、AppUpdateAssetTests |
| 通知、日志与系统权限 | 两个进程共同编译 NotificationIPC；Logger 的分类在 AppLog；TaskNotificationService 控制授权与内容，桌面 AX 权限由适配器报告 | NotificationIPCTests、TaskCenterCoreTests、NativeDesktopWindowTests |
| 版本、构建与安装 | app target 的 build settings 定义产物，build-notifier-helper 构建内嵌 helper。发布脚本选择签名身份；AppUpdateService 检查待安装产物 | AppVersionTests、AppUpdateAssetTests、Python 发布与本地重启测试 |

### 复现

在 macOS 和项目支持的 Xcode 上，从仓库根目录执行。索引检查需要刚构建的同一份 checkout；模块名、符号身份和目录均从实际编译产物取得。

```sh
python3 scripts/check-architecture.py
python3 -m unittest discover -s tests

build_dir="$(mktemp -d)"
xcodebuild test -project codexBar.xcodeproj -scheme codexBar \
  -destination 'platform=macOS' -parallel-testing-enabled NO \
  -derivedDataPath "$build_dir" COMPILER_INDEX_STORE_ENABLE=YES \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
python3 scripts/check-swift-cycles.py "$build_dir/Index.noindex/DataStore" \
  --dot "$build_dir/dependencies.dot"
```

CI 会检查 Models 的直接导入，独立编译 Models，再排除视图和 app 入口编译服务及支撑代码。完整测试构建结束后，检查脚本读取该构建的完整索引，缺少文件或出现文件间引用环会报告相关文件并退出。单个文件内的类型关系和跨进程的运行时依赖采用契约测试验证。

## 基线偏离与处理依据

| 范围 | 核对结果 | 验证依据 |
| --- | --- | --- |
| 工具、路径和配置 | 多处独立解析 passwd home 并拼接同一桌面路径；另有明确使用 Foundation home 的入口。刷新频率有两份相同秒数表 | 核对路径消费者与各自注入点，在临时目录测试，保留进程 home 语义 |
| 领域和数据访问 | 两平台用量快照挂在 Codex SQLite 类型下，SQLite 又调用用量索引。索引重复处理换行、游标、尾行 | 冷启动、轮转、尾行及同会话跨天夹具 |
| 状态和错误处理 | 旧 session status 轮询服务已无消费者，Repository 仍有活跃的旧格式读取分支。网络重试则涉及请求类型、账号修订及服务端状态 | 全局引用、旧文件回退测试；保持现有网络恢复策略 |
| API 与身份 | 业务模型为读取订阅声明反向依赖 OAuth 账号构造器。各入口对声明形状的要求有差异 | 保留格式接受范围、优先级及授权判断的边界 |
| UI 和命名 | 面板通用布局散布于 task、menu 视图；格式化基础代码反向引用功能视图；账号卡片在原工作区也正在迁移 | 优先提取已有被多方使用的定义。布局由现有渲染测试覆盖 |
| 权限与可观测性 | 桌面 AX、通知、更新签名各自具有系统级前提。错误公开程度取决于来源；缓存读取和后台探测允许降级 | 维护用户可见失败/缓存态与无正文、无凭证的通知/索引契约 |
| 模型评分技术方案 | 当前网络路径已经切换为四项评测，旧 RadarBench 解析仍被历史夹具和布局测试使用 | 核对请求契约和历史格式的实际消费者 |
| 模块与 CI | 单 target 的完整构建发现不了同 target 内的依赖倒置。UI 组合、数据访问和领域需要可执行的编译边界 | PR 的架构检查与完整 app 测试互补 |
