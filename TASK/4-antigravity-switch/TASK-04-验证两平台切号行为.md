# TASK-04　验证两平台切号行为

- Issue: #4
- Status: done
- Depends on: TASK-03
- Test: 隔离服务的真实 HTTP 往返与 Codex 激活路径对照

## 范围

按当前验收约定，在独立环回服务和测试账号中执行 A→B→A，区分管理器选择与桌面实际身份，并回归 Codex 原有两种切换路径。

## 验收标准

- [x] 隔离环境完成双向切换并保留真实 HTTP 证据，Codex 登录文件与重启操作独立。真实桌面双账号验收按本轮用户选择延后。

## 验证方式

隔离验收也实际调用 macOS lsof，把本次监听端口对应到模拟桌面服务的 PID。错误 PID 被拒绝，正确 PID 完成双向 HTTP 切换。

隔离服务的真实 HTTP 往返与 Codex 激活路径对照。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：隔离的环回 HTTP 服务完成 A→B→A。401、正确桌面目标、已受理仍待核对及两次实际身份确认通过。Codex 激活和重启方法与原版逐字相同。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravityLoopbackTests | 隔离的环回 HTTP 服务完成 A→B→A。401、正确桌面目标、已受理仍待核对及两次实际身份确认通过。Codex 激活和重启方法与原版逐字相同。 |
