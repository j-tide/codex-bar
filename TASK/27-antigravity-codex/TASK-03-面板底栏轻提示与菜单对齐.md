# TASK-03：面板底栏轻提示与菜单对齐

- Issue: #27
- Status: planned
- Depends on: TASK-02
- Test: `codexBarTests/AntigravitySwitchTests.swift`、`codexBarTests/PlatformPanelTests.swift`、`codexBarTests/PlatformPanelLayoutTests.swift`

## 任务范围
- 更新 `codexBar/Support/AntigravitySwitchPrompt.swift`，移除「添加」账号时强退桌面端的弹窗提示，增加缺少 OAuth 客户端配置时的配置引导窗，仅在点击备用账号「切换」时保留桌面切号二次确认。
- 更新 `codexBar/Views/AntigravityPanel.swift`，当前账号置顶固定、备用账号放入 `AccountPoolScrollView`、单卡独立刷新态与过期「重新授权」按钮。
- 更新 `codexBar/Views/MenuBarView.swift`，统一双平台底栏「添加 / 重新授权 / 取消授权」、统一底部 `showSuccess` / `showError` 轻提示条、移除阻塞式导入 `NSAlert`、补齐下排栏 `.clipped()` 边界保护。
- 更新 `codexBar/Services/CodexApplicationActivator.swift` 与 `codexBar/codexBarApp.swift`，新增 `AntigravityApplicationActivator.activate()` 并让右键菜单支持按当前平台打开 Antigravity。

## 验收标准

- [ ] Antigravity 面板当前账号置顶固定，>=3 账号时备用账号在 `AccountPoolScrollView` 紧凑滚动。
- [ ] 底栏授权中显示「重新授权 / 取消授权」，导入与错误统一走底部轻提示条，无阻塞导入弹窗。
- [ ] 右键菜单可按当前平台打开 Antigravity；左下角雷达列无边界溢出，不新增左侧粗竖条样式。

## 实现注意事项

- `AntigravityPanel(store:)` 需为 `onReauth` 提供默认空实现以保持现有单测和预览调用兼容。

## 验证方式

- Command: `swiftc` 编译并运行 `AntigravitySwitchTests`、`PlatformPanelTests`、`PlatformPanelLayoutTests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: pending
- Notes: 尚未执行。

### 当前阻塞

无。

### 验证记录

尚未执行，不预填通过记录。
