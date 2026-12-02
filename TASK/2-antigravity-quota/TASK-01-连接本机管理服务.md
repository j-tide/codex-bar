# TASK-01　连接本机管理服务

- Issue: #2
- Status: done
- Depends on: none
- Test: AntigravityToolsClientTests

## 范围

以显式授权的本机管理连接访问 Tools 接口，密钥存入本应用的 macOS 钥匙串。

## 验收标准

- [x] 本机地址、鉴权失败和断连可区分，凭据只发给指定的本机服务。

## 验证方式

AntigravityToolsClientTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：两个真实 Swift 用例通过。请求只使用指定环回端口，拒绝非法设置和路径，重定向不转发管理密钥。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravityToolsClientTests · macOS 26.5 SDK | 两个真实 Swift 用例通过。请求只使用指定环回端口，拒绝非法设置和路径，重定向不转发管理密钥。 |
