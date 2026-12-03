# TASK-02　核对分组额度数据契约

- Issue: #1
- Status: done
- Depends on: TASK-01
- Test: 脱敏契约样本及 Google /usage 视图

## 范围

核对模型组、剩余比例、5h／每周窗口、重置时间和缺失字段，保留脱敏契约样本。

## 验收标准

- [x] 真实零值、未知窗口和逐模型旧数据均可区分。

## 验证方式

脱敏契约样本及 Google /usage 视图。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：2 个契约测试通过。按 Tools v5.0.4 DTO 和 Google /usage 公开定义交叉核对了分组、剩余比例、窗口和真实零值。样本使用合成账号，实机数值对账另行记录。

| 验证 | 结果 |
| --- | --- |
| python3 -m unittest discover -s tests -p test_antigravity_contract.py | 2 个契约测试通过。按 Tools v5.0.4 DTO 和 Google /usage 公开定义交叉核对了分组、剩余比例、窗口和真实零值。样本使用合成账号，实机数值对账另行记录。 |
