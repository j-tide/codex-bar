# TASK-02　移除 Tools 并接入账号额度缓存

- Issue: #18
- Status: done
- Depends on: TASK-01
- Test: 跨账号、缓存、过期和切换后旧响应回归

## 范围与验收

- [x] 移除代理连接、端口和管理密钥，关联正确账号，区分缺组、离线、已用尽和旧响应。

## 执行结果

- Outcome: passed
- 验证：Swift Testing 全套、官方额度格式与数据源隔离
- 结果：原生 CLI 状态行与 /usage、官方界面主动读取、账号归属、来源失效、缓存与切换后的竞态均已本地验证。
