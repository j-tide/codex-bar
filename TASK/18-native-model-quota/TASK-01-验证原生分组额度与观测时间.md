# TASK-01　验证原生分组额度与观测时间

- Issue: #18
- Status: done
- Depends on: none
- Test: 原生模型额度样本及日期／窗口解析测试

## 范围与验收

- [x] 读取受支持的原生额度数据，展示组、窗口、剩余量、重置时间，有账号和采样时间依据。

## 执行结果

- Outcome: passed
- 验证：Swift Testing / AntigravityNativeQuotaTests
- 结果：对照官方公开状态行字段与 /usage 面板结构，覆盖剩余比例、零值、未报告的比例、重置时间与账号不一致。
