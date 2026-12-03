# TASK-02：修复 Antigravity 打开弹窗强刷

- Issue: #29
- Status: done
- Depends on: TASK-01
- Test: `codexBarTests/NativeQuotaStoreTests.swift`、`codexBarTests/PlatformPanelTests.swift`、`codexBarTests/PlatformPanelLayoutTests.swift`

## 任务范围
- 更新 `codexBar/Views/AntigravityPanel.swift` 的 `.task`，移除 `force: true` 强刷，改为先按 `refreshFrequency.selection.visibleInterval` 防抖触发非强制刷新（仅当无账号或超间隔时执行）。
- 更新 `codexBar/Services/AntigravityStore.swift` 的 `refresh(...)`，支持传入 `minimumInterval: TimeInterval?` 并优先尊重用户刷新频率，确保已有额度且未超间隔时打开弹窗直接秒开展示缓存，不重刷接口。
- 更新 `codexBar/Views/MenuBarView.swift` 的定时刷新逻辑，同步传入 `minimumInterval: refreshFrequency.selection.visibleInterval`。
- 在 `codexBarTests/NativeQuotaStoreTests.swift` 增加测试验证未超间隔的非强制刷新不会重复请求 `desktop` / `quotaSource`。

## 验收标准

- [x] 已有额度且在刷新间隔内打开弹窗或切换至 Antigravity 标签页时，不触发刷新接口与加载态。
- [x] 首次无账号发现、超过刷新间隔或手动点击右上角刷新按钮仍正常刷新。
- [x] 自动化测试全部通过。

## 实现注意事项

- 不影响 `refresh(force: true)`（如手动点击刷新按钮）的强制刷新语义。

## 验证方式

- Command: `swiftc` 编译并运行全部 22 个 Swift Testing 套件及 `python3 -m unittest discover -s tests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: passed
- Notes: 已修复 Antigravity 打开弹窗与切换标签页时的强制刷新，22 个 Swift 套件（77 项）与 26 项 Python 测试全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `swiftc`（MacOSX26.5.sdk）编译并运行全部 22 个 Swift 套件 + `python3 -m unittest discover -s tests` | passed（77 项 Swift 测试 + 26 项 Python 测试全部通过） | `codexBarTests/NativeQuotaStoreTests.swift` |
