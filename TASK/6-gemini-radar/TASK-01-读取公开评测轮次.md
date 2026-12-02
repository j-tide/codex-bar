# TASK-01　读取公开评测轮次

- Issue: #6
- Status: done
- Depends on: none
- Test: GeminiRadarTests

## 范围

解析 GeminiRadar 公布的模型、推理档、可空得分、满分及发布时间。

## 验收标准

- [x] 公开样本中空成绩、零分和新模型能正确区分。

## 验证方式

GeminiRadarTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：2 个 Swift 测试验证发布轮次的评分、空档、零分和不兼容结构。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · GeminiRadarTests | 2 个 Swift 测试验证发布轮次的评分、空档、零分和不兼容结构。 |
