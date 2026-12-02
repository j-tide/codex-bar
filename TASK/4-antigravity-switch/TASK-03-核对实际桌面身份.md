# TASK-03　核对实际桌面身份

- Issue: #4
- Status: done
- Depends on: TASK-02
- Test: AntigravitySwitchTests

## 范围

区分请求已受理与桌面真正生效，提供重新核对和人工确认入口。

## 验收标准

- [x] 无法独立核对时菜单栏不声称目标已生效。

## 验证方式

集成复查新增切号前旧目录响应晚到的并发用例。真实 Swift 传输与状态测试 4 项通过。

AntigravitySwitchTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：隔离测试通过。服务受理后清除已核实身份，用户独立核对的账号才用于菜单栏，断开、桌面重启或管理器选择改变会使旧证据失效。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravitySwitchTransportTests | 隔离测试通过。服务受理后清除已核实身份，用户独立核对的账号才用于菜单栏，断开、桌面重启或管理器选择改变会使旧证据失效。 |
