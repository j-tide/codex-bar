# TASK-01：菜单栏服务商 Logo 与去 AG 前缀

- Issue: #29
- Status: done
- Depends on: none
- Test: `codexBarTests/PlatformQuotaSummaryTests.swift`、`codexBarTests/AntigravityQuotaTests.swift`、`codexBarTests/MenuQuotaPresentationTests.swift`、`codexBarTests/CompactPopoverTests.swift`

## 任务范围
- 更新 `codexBar/Support/CodexBrandMark.swift`（或拆出 `ProviderMenuBarMark`），提供 OpenAI 与 Antigravity 的 16×16 单色矢量模板图标（`isTemplate = true`），移除原自有 `codex-bar` 菜单栏图标展示。
- 更新 `codexBar/codexBarApp.swift` 中的 `AppStatusBarController` 与 `StatusBarCapsuleView`，Codex 使用 OpenAI Logo，Antigravity 统一使用 Antigravity Logo。
- 更新 `codexBar/Support/PlatformQuotaSummary.swift`，移除 `A` 前缀与 `G·`/`3P·` 组合前缀，仅保留 `5h` / `7d` 窗口标签（Tooltip 保持完整说明）。
- 更新 `codexBar/Support/MenuQuotaPresentation.swift` 避免空标签时出现前导空格。
- 更新 `PlatformQuotaSummaryTests.swift`、`AntigravityQuotaTests.swift`、`MenuQuotaPresentationTests.swift` 对应断言。

## 验收标准

- [x] Codex 菜单栏展示 OpenAI Logo，Antigravity 菜单栏统一展示 Antigravity Logo。
- [x] Antigravity 菜单栏进度条前不再显示 `A`、`G·`、`3P·` 或 `AG` 前缀，仅保留 `5h` / `7d`（无读数显示 `—`）。
- [x] 相关单元测试全部通过。

## 实现注意事项

- 保留 `StatusBarCapsuleView.statusIcon(systemName: "codexappbar")` 向后兼容映射至 OpenAI 图标，避免破坏既有 `CompactPopoverTests` 调用。

## 验证方式

- Command: `swiftc` 编译并运行 `PlatformQuotaSummaryTests`、`AntigravityQuotaTests`、`MenuQuotaPresentationTests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: passed
- Notes: 已替换菜单栏图标为 OpenAI / Antigravity 矢量模板 Logo 并移除 AG 前缀，3 个套件共 16 项测试全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `swiftc`（MacOSX26.5.sdk）编译并运行 `PlatformQuotaSummaryTests`、`AntigravityQuotaTests`、`MenuQuotaPresentationTests` | passed（3 个套件共 16 项全部通过） | `codexBarTests/PlatformQuotaSummaryTests.swift` |
