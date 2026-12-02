# TASK-01 稳定卡住的界面回归

- Issue: #20
- Status: in_progress
- Depends on: none
- Test: codexBarTests/CompactPopoverTests.swift

## 范围

用可控的动画条件与绘制时机验证转圈、弹窗动效和菜单栏重绘。用现有 macOS workflow 验证整套测试与 Release 验收包，再向 PR #9、#13、#15、#16 同步同一修复。

## 验收标准

- [ ] 三项回归在 GitHub 托管 macOS 运行器上实际执行并通过。
- [ ] 完整 XCTest、Python 测试与 Release 验收包构建均通过。
- [ ] 四个受影响的 PR 的新检查均通过。

## 验证方式

- 本地运行 `git diff --check` 和 `python3 -m unittest discover -s tests`。
- GitHub Actions 运行完整 `xcodebuild test`，构建并验签 Release 应用。
- 对照修复提交和四个 PR 的最新成功运行。

## 执行结果

- Outcome: partial
- Notes: 首轮修复在独立 CI 中通过。下游分支的动效截图暴露了固定等待时长的问题，已复测改用最终画面的版本。

| 日期 | 操作 | 实际结果 |
| --- | --- | --- |
| 2026-12-02 | `python3 -m unittest discover -s tests` | 18 项通过。 |
| 2026-12-02 | `swiftc` 构建实际应用模块并在 AppKit 会话执行三个检查 | 3 项通过，共 47 个断言。 |
| 2026-12-02 | `git diff --check` | 通过。 |
| 2026-12-02 · `68b1fb8` | [独立 GitHub Actions](https://github.com/j-tide/codex-bar/actions/runs/46828089999) | 202 项 XCTest、18 项 Python 测试和 Release 验收包构建通过。 |
| 2026-12-02 | [#13](https://github.com/j-tide/codex-bar/actions/runs/46828621344)、[#15](https://github.com/j-tide/codex-bar/actions/runs/46828628326)、[#16](https://github.com/j-tide/codex-bar/actions/runs/46828636087) 首轮分支 CI | 弹窗测试在固定时间点未得到稳定画面。 |
| 2026-12-02 | 本机 AppKit 环境改用最终画面比对，连续执行 3 轮 | 每轮三个检查均通过。 |
