# TASK-02　展示平台评分矩阵

- Issue: #6
- Status: done
- Depends on: TASK-01
- Test: 模型矩阵视图与来源测试

## 范围

在 Antigravity 左下接入真实评分矩阵，两平台统一标题、区分来源。

## 验收标准

- [x] 支持新模型和缺档，中英文及半宽布局均能阅读。

## 验证方式

模型矩阵视图与来源测试。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：三个 Swift 用例通过，矩阵只显示来源中存在的档位，保留未评分模型和真实零分。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · GeminiRadarTests | 三个 Swift 用例通过，矩阵只显示来源中存在的档位，保留未评分模型和真实零分。 |
