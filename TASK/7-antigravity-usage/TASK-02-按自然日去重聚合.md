# TASK-02　按自然日去重聚合

- Issue: #7
- Status: done
- Depends on: TASK-01
- Test: AntigravityUsageTests

## 范围

按实际调用去重，统计今天、本周、本月及每日数据，处理缺失、跨日和续接。

## 验收标准

- [x] 重复读取不会增加累计量，未知和可核实为零分别显示。

## 验证方式

AntigravityUsageTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：三个 Swift 用例通过，跨本地午夜、文件尾未写完、重复步骤以及简版／完整版镜像均已覆盖。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravityUsageTests | 三个 Swift 用例通过，跨本地午夜、文件尾未写完、重复步骤以及简版／完整版镜像均已覆盖。 |
