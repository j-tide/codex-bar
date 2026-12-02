# TASK-01 稳定卡住的界面回归

- Issue: #20
- Status: done
- Depends on: none
- Test: codexBarTests/CompactPopoverTests.swift

## 范围

用可控的动画条件与绘制时机验证转圈、弹窗动效和菜单栏重绘。用现有 macOS workflow 验证整套测试与 Release 验收包，再向 PR #9、#13、#15、#16 同步同一修复。

## 验收标准

- [x] 三项回归在 GitHub 托管 macOS 运行器上实际执行并通过。
- [x] 完整 XCTest、Python 测试与 Release 验收包构建均通过。
- [x] 四个受影响的 PR 的新检查均通过。

## 验证方式

- 本地运行 `git diff --check` 和 `python3 -m unittest discover -s tests`。
- GitHub Actions 运行完整 `xcodebuild test`，构建并验签 Release 应用。
- 对照修复提交和四个 PR 的最新成功运行。

## 执行结果

- Outcome: passed
- Notes: 三个回归实际执行通过。弹窗画面在不同运行器上的结算时间有差别，测试等待画面达到已知的最终状态后检查稳定性。四个开发分支已同步修复。

| 日期 | 操作 | 实际结果 |
| --- | --- | --- |
| 2026-12-02 | `python3 -m unittest discover -s tests` | 18 项通过。 |
| 2026-12-02 | `swiftc` 构建实际应用模块并在 AppKit 会话执行三个检查 | 3 项通过，共 47 个断言。 |
| 2026-12-02 | `git diff --check` | 通过。 |
| 2026-12-02 · `68b1fb8` | [独立 GitHub Actions](https://github.com/j-tide/codex-bar/actions/runs/46828089999) | 202 项 XCTest、18 项 Python 测试和 Release 验收包构建通过。 |
| 2026-12-02 | [#13](https://github.com/j-tide/codex-bar/actions/runs/46828621344)、[#15](https://github.com/j-tide/codex-bar/actions/runs/46828628326)、[#16](https://github.com/j-tide/codex-bar/actions/runs/46828636087) 首轮分支 CI | 弹窗测试在固定时间点未得到稳定画面。 |
| 2026-12-02 | 本机 AppKit 环境改用最终画面比对，连续执行 3 轮 | 每轮三个检查均通过。 |
| 2026-12-02 · `f7fe772` | [最终版独立 CI](https://github.com/j-tide/codex-bar/actions/runs/46831101123) | 202 项 XCTest、8 项 Swift Testing、18 项 Python 测试和 Release 验收包构建通过。 |
| 2026-12-02 · `3e32cea` | [PR #9 最新 CI](https://github.com/j-tide/codex-bar/actions/runs/46831642882) | `test`、`build` 通过。 |
| 2026-12-02 · `2aa3586` | [PR #13 最新 CI](https://github.com/j-tide/codex-bar/actions/runs/46831654996) | `test`、`build` 通过。 |
| 2026-12-02 · `f3711f7` | [PR #15 最新 CI](https://github.com/j-tide/codex-bar/actions/runs/46831659539) | `test` 通过，末尾的 18 项 Python 测试通过。 |
| 2026-12-02 · `7e389e4` | [PR #16 最新 CI](https://github.com/j-tide/codex-bar/actions/runs/46831669626) | 202 项 XCTest、38 项 Swift Testing、18 项 Python 测试通过，Release 验收包成功上传。 |

## 下游分支复查

PR #23、#22、#24 从修复前的分支继续开发，最新红灯来自同一组动效回归。沿 PR 的基础分支顺序同步已有修复后，三个分支各自的 16 项本地 Python 测试和最新远端 `build`、`test` 均通过。

| PR | 修复提交 | 最新 CI |
| --- | --- | --- |
| #23 | `65e6641` | [通过](https://github.com/j-tide/codex-bar/actions/runs/46835681087) |
| #22 | `cf58e14` | [通过](https://github.com/j-tide/codex-bar/actions/runs/46835699837) |
| #24 | `611a9ba` | [通过](https://github.com/j-tide/codex-bar/actions/runs/46836173551) |
