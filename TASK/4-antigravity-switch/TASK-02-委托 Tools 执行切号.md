# TASK-02　委托 Tools 执行切号

- Issue: #4
- Status: done
- Depends on: TASK-01
- Test: AntigravitySwitchTests

## 范围

用明确的账号 ID 和桌面目标委托本机管理服务，串行化操作并区分拒绝、超时。

## 验收标准

- [x] 重复点击只发起一次目标切换。

## 验证方式

AntigravitySwitchTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：端口归属未知时零切换请求。并发点击和响应超时均只提交一次目标账号，测试完全使用隔离传输。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravitySwitchTransportTests | 端口归属未知时零切换请求。并发点击和响应超时均只提交一次目标账号，测试完全使用隔离传输。 |
