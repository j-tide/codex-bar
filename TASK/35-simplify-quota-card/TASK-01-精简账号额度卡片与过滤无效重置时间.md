# TASK-01：精简账号额度卡片与过滤无效重置时间

- Issue: #35
- Status: done
- Depends on: none
- Test: codexBarTests/AntigravityQuotaTests.swift, codexBarTests/PlatformPanelTests.swift, codexBarTests/PlatformPanelLayoutTests.swift

## 任务范围

按方案 1 优化 Antigravity 账号卡片文案密度与视觉层级，并修复满额时 `1970-01-01` 假重置时间问题：
- `AntigravityQuota`：过滤 `1970-01-01` 纪元零点等无效 `resetDate`，提供当天 `HH:mm 重置`、跨天 `MM/dd HH:mm 重置` 的简洁格式函数。
- `AccountRowView`：移除当前账号卡片左侧粗蓝竖条，改为四周均匀 `1px` 细蓝描边；为 `AccountQuotaColumn` 增加 `includeModePrefix` 参数并移除重置行重复的窗口前缀。
- `AntigravityPanel`：模型组每组只显示 1 次组名（含 0.5px 细线轻分隔与常驻图钉），进度条上方只留 `5h`/`7d` + 百分比，「剩余/已用」提示移到右上元数据区（如 `剩余 · 18:54`）。

## 验收标准

- [x] 模型组名每组仅显示 1 次，进度条上方仅显示 `5h` / `7d` 与百分比，「剩余/已用」在卡片右上角提示一次
- [x] 重置时间去掉重复前缀与逗号，且过滤 `1970-01-01` 假重置时间
- [x] 当前账号卡片移除左侧 3pt 粗蓝竖条，改为四周均匀 1px 细蓝描边
- [x] 全量 Swift / Python 单测通过

## 实现注意事项

- 遵循设计一致性约束，不在任何卡片保留左侧粗竖条装饰。
- 固定时区校验 `AntigravityQuota.formatResetDate`，避免 CI 时区差异。

## 验证方式

- Command: `python3 .../run_swift_tests.py && python3 -m unittest discover -s tests`
- Expected: 全部测试通过

## 执行结果

- Outcome: passed
- Notes: 已按方案 1 完成卡片文案精简、纪元零点重置时间过滤及细描边改造；79 项 Swift 单测与 26 项 Python 单测全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `python3 .../run_swift_tests.py` | passed（79 tests / 22 suites） | 新增 `epochZeroResetTimeIsIgnoredAsNil` 与 `formatResetDateFormatsSameDayAndCrossDayConcisely` 通过 |
| 2026-12-03 | `python3 -m unittest discover -s tests` | passed（26 tests） | 全部用例通过 |
