# TASK-01　确认切换桌面账号

- Issue: #4
- Status: done
- Depends on: none
- Test: AntigravitySwitchTests

## 范围

展示目标账号、可能的重启及共享登录影响，提供确认和取消。

## 验收标准

- [x] 取消不发送切换请求。

## 验证方式

AntigravitySwitchTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：原生确认行为测试通过。取消或不可用账号均不执行，确认仅提交所选稳定 ID。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravitySwitchTests | 原生确认行为测试通过。取消或不可用账号均不执行，确认仅提交所选稳定 ID。 |
