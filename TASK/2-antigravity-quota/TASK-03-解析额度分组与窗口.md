# TASK-03　解析额度分组与窗口

- Issue: #2
- Status: done
- Depends on: TASK-02
- Test: AntigravityQuotaTests

## 范围

解析服务返回的分组与窗口，处理真正的零值、缺组、单窗口和逐模型读数。

## 验收标准

- [x] 可逐项核对剩余百分比及重置时间，未知值显示缺失。

## 验证方式

AntigravityQuotaTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：两个 Swift 用例通过，验证剩余值口径、缺组、真实零、重置时间和非法读数。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravityQuotaTests | 两个 Swift 用例通过，验证剩余值口径、缺组、真实零、重置时间和非法读数。 |
