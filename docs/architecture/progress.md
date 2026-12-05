# 架构治理进度与任务池

工作分支从 `f2c20ff` 创建。主工作区同时存在未提交的账号卡片、桌面切换与活动改动。每批以隔离基线验证，合并前应在两套改动的组合上复测。

| 批次 | 选择与替代方案（ADR） | 验收 |
| --- | --- | --- |
| 基线 | 保留现有 Xcode target，先以调用方向、状态所有者和进程契约划分职责。拆成多个 package 会同时改变资源打包和默认 actor 隔离 | CI 同参数，本机 290 通过、1 项原生窗口 UAT 按条件跳过；Python 30 通过 |
| 任务状态 | 移除无调用方的轮询器及其专用文案。聚合灯值归 TaskActivity，实际的旧单文件读取仍由 Repository 处理 | 已核对全库引用，TaskCenterCore 专项通过 |
| 桌面数据目录 | 将 passwd home 的解析和共用目录归 DesktopDataPaths；继续使用原本的 Foundation home 处理 helper IPC 和 live quota。各适配器仍可直接注入测试路径 | 临时 home 路径契约、TaskCenterCore、账号刷新竞态和原生输出采样通过 |
| 用量快照 | 两个平台索引直接生产 TokenUsageSnapshot，界面服务直接选择索引；删除 SQLite 到日志索引的转发和类型反向引用 | 用量索引、跨天去重、冷热缓存、热力图与曲线测试通过 |
| 增量读行 | CompleteLineReader 封装文件范围、换行与恢复偏移。两端保留不同的去重与缓存协议。采样后文件缩短时放弃该文件的局部更新，下一轮重试 | 长行跨块、空记录、半行续读、短读和两套 v1 缓存重载通过 |
| WHAM | 将 HTTP 端点及状态码映射归 WhamAPI，旧响应、窗口与重置机会解析归 WhamPayload。WhamService 只编排刷新、重试和条件提交 | WeeklyQuota 与 AccountRefreshRace 共 65 项通过，包括 Pro、乱序窗口、旧池和部分接口失败 |
| 兼容时间戳 | 共享原 Foundation 宽容解析与带毫秒的 hook 输出，锁保护跨 actor 的缓存 formatter。严格的导入字段和 Codable 自带策略继续使用原契约 | hook 时区、订阅毫秒、实时额度、Radar 与 turn 时间用例通过 |
| 账号声明 | 将本地声明解码从账号构造器移入 TokenClaims，读状态保持三段输入约束，订阅日期、严格过期值与允许字符串的修订日期各自保留。删除两处相同的日期解析 | 账号竞态、OAuth、未读身份隔离与专门的数值字符串回归通过 |
| 编译边界 | Models 独立通过 Swift 类型检查，只导入 Foundation、CryptoKit、Synchronization；再单独编译不含 Views 和 app 入口的服务层。把桌面快照值、回调页面、面板 modal 和本地化归到实际使用层 | 正向检查及渲染/身份专项通过，临时植入 TokenStore 引用时模型编译按预期失败。PR CI 执行同一脚本 |
| 通知进程契约 | 主应用与 helper 编译同一份 NotificationIPC。命令、应答、文件名和目录有唯一来源，未知动作保留原错误回复 | helper 实际构建，线格式夹具及 TaskCenterCore 通过 |
| 面板基础 | PopupLayout 文件拥有跨面板布局、分区和环境值，MetricFormat 拥有数值文本规则。状态栏及面板共用额度颜色阈值，并保留各自明暗配色 | 面板布局、紧凑弹窗、额度边界、Radar 与用量历史渲染用例通过 |

## 优化任务池

- 删除未使用的 Codex 会话状态轮询器，保留 hook 旧文件契约。
- 解除用量模型和 SQLite 的环，归一两套增量读行机制。
- 收拢桌面路径、时间和额度规则，复审各来源特有的格式及历史输入。
- 独立检查 UI 基础组件、Radar 和账号领域依赖方向，将确定的边界加入 CI。
- 待确认：涉及原工作区正在变更的账号交互、破坏性迁移和新增系统权限，随对应产品工作复核。

模块入口、数据所有者和验证入口见 [架构地图](map.md)。
