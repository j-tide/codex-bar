# TASK-01：移除历史遗留 TASK 目录

- Issue: #31
- Status: done
- Depends on: none
- Test: 通过 `git status --short`、`ls -la TASK` 与合入后 `idd status` 验证仅清理历史遗留的 11 个 `TASK/` 目录，零业务代码改动

## 任务范围

移除历史提交 `2343f29` 误合入 `main` 的 11 个过期 `TASK/` 目录（`#1`–`#8`、`#17`–`#19`），不改动任何源码、测试或文档。

## 验收标准

- [x] 删除 `TASK/` 下上述 11 个历史子目录
- [x] `git status --short` 仅包含上述目录删除及本单 `TASK/31-clean-legacy-tasks/TASK-01-移除历史遗留TASK目录.md`

## 实现注意事项

- 保留本单 `TASK/31-clean-legacy-tasks/` 供 `idd sync` / `idd pr` / `idd land` 同步并在 Squash 合入前自动清理。

## 验证方式

- Command: `git status --short && ls -la TASK`
- Expected: 仅存在 11 个历史 `TASK/` 目录删除与本单 `TASK-01` 文件，无其他改动

## 执行结果

- Outcome: passed
- Notes: 已删除 `2343f29` 遗留的 11 个 `TASK/` 目录（31 个历史任务文件），确认零业务代码改动。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `rm -rf TASK/{1..8,17..19}-* && git status --short` | passed；仅删除 31 个历史 `TASK` 文件，零业务文件改动 | `TASK/` 下仅剩 `31-clean-legacy-tasks/` |
