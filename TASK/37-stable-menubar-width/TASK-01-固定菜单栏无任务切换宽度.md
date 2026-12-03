# TASK-01：固定菜单栏无任务切换宽度

- Issue: #37
- Status: done
- Depends on: none
- Test: codexBarTests/MenuQuotaPresentationTests.swift

## 任务范围

重构 `StatusQuotaBarsView` 宽度计算：
- 定义统一基准宽度 `standardContentWidth`（取标准 `5h`/`7d` 单行与双行自然宽度的最大值）。
- 令非空时 `contentWidth = max(standardContentWidth, natural)`，轨道宽度 `trackWidth` 自适应填充剩余空间（不低于 `minTrackWidth = 44`）。
- 当 `rows.count` 在单双行间切换导致字号改变时同步重算 `labelWidth`；`rows.isEmpty` 仍返回 `0`。

## 验收标准

- [x] 单行 `7d`、单行空标签 `""` 与双行 `5h`/`7d` 下 `StatusQuotaBarsView.contentWidth` 完全一致
- [x] 长标签场景仍按自然宽度撑开不截断，有任务时状态灯正常按需展开
- [x] 新增等宽单测，全量 Swift / Python 单测通过

## 实现注意事项

- `StatusQuotaBarsView.columnWidth` 为 `static` 方法，可直接复用计算 `standardContentWidth`。
- 保持 `MenuQuotaPresentationTests.nativeTracksAlignAndFillFromTheReadingWhenTheModeChanges` 兼容。

## 验证方式

- Command: `python3 .../run_swift_tests.py && python3 -m unittest discover -s tests`
- Expected: 全部测试通过

## 执行结果

- Outcome: passed
- Notes: 已统一 `StatusQuotaBarsView` 标准基准宽度并自适应轨道宽度；80 项 Swift 单测与 26 项 Python 单测全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `python3 .../run_swift_tests.py` | passed（80 tests / 22 suites） | 新增 `singleDualAndEmptyQuotaStatesKeepStableMenuBarWidth` 通过 |
| 2026-12-03 | `python3 -m unittest discover -s tests` | passed（26 tests） | 全部用例通过 |
