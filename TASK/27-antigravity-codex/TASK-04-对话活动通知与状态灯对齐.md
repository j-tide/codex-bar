# TASK-04：对话活动通知与状态灯对齐

- Issue: #27
- Status: done
- Depends on: TASK-03
- Test: `codexBarTests/AntigravityActivityIndexTests.swift`、`codexBarTests/AntigravityConversationActivityTests.swift`

## 任务范围
- 升级 `codexBar/Models/AntigravityConversationActivity.swift` 与 `codexBar/Services/AntigravityActivityIndex.swift`，跟踪 `RUNNING -> IDLE` 跃迁识别已完成未读（`.ready`）会话并支持标记已读。
- 新增 `codexBar/Services/AntigravityTaskCenter.swift`，独立于弹窗生命周期后台轮询会话状态，计算 `runningCount` / `readyCount` / `aggregateLight`，在新增 `.ready` 会话时通过 `TaskNotificationService` / `NotificationBridge` 发送去重系统通知（不含标题与正文）。
- 更新 `codexBar/Views/AntigravityActivityView.swift` 接入 `ActivitySummaryStrip`、`TaskNotificationControl` 与点击列表行唤起 Antigravity 并标记已读。
- 更新 `codexBar/codexBarApp.swift` 处理 `antigravity-task` 通知点击路由，并让菜单栏状态灯与 tooltip 随选中平台切换。

## 验收标准

- [x] Antigravity 对话从进行中变为 `IDLE` 且 `not_fully_idle == 0` 时展示「已完成待查看」并发送去重系统通知。
- [x] 点击活动行或系统通知唤起 Antigravity 并标记已读；通知开关状态与 Codex 侧共享。
- [x] 菜单栏状态灯与 tooltip 随当前选中平台切换显示对应平台任务状态。

## 实现注意事项

- 通知正文严禁包含对话标题或具体内容，遵守既有隐私约定。

## 验证方式

- Command: `swiftc` 编译并运行 `AntigravityActivityIndexTests`、`AntigravityConversationActivityTests`、`AntigravityStoreTests`、`PlatformPanelLayoutTests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: passed
- Notes: 已完成对话完成未读态跟踪、后台任务中心、系统通知路由及菜单栏状态灯平台联动，4 个套件共 8 项测试全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `swiftc`（MacOSX26.5.sdk）编译并运行 `AntigravityActivityIndexTests`、`AntigravityConversationActivityTests` 等 4 个套件 | passed（4 个套件共 8 项全部通过） | `codexBarTests/AntigravityActivityIndexTests.swift` |
