# TASK-01：独立 OAuth 与凭证池

- Issue: #27
- Status: done
- Depends on: none
- Test: `codexBarTests/AntigravityCredentialOAuthTests.swift`、`codexBarTests/NativeAntigravityIdentityTests.swift`、`codexBarTests/AntigravityPlanTests.swift`

## 任务范围
- 新增 `codexBar/Services/AntigravityCredentialStore.swift`，本地 `0600` 持久化存储 Antigravity 多账号 OAuth 凭证（支持内存模式用于单测）。
- 新增 `codexBar/Services/AntigravityOAuthManager.swift`，实现独立浏览器 Google OAuth（PKCE + 本地 loopback 回调 + 用户邮箱读取），不触碰官方桌面端。
- 更新 `codexBar/Services/AntigravityAccountLibrary.swift`，支持将 OAuth 账号和导入 JSON（`[...]` 与 `{"accounts":[...]}`）中的 `refresh_token` 保存到独立凭证池，同时保证 `antigravity-accounts.json` 不泄漏明文 token，`forget` 时同步清除凭证。

## 验收标准

- [x] 添加账号走独立 OAuth 流程存入凭证池，不退出、不切换官方桌面当前账号。
- [x] 导入 JSON 保留 `refresh_token` 至独立 `0600` 凭证文件，`antigravity-accounts.json` 不包含明文 token。
- [x] 支持 `forget` 同步清理凭证与重授权邮箱一致性校验。

## 实现注意事项

- 严禁在源码或测试中硬编码任何真实 Google OAuth `client_secret`；配置通过环境变量或 `~/Library/Application Support/codexAppBar/antigravity-oauth.json`（`0600`）读取。

## 验证方式

- Command: `swiftc` 编译并运行 `AntigravityCredentialOAuthTests`、`NativeAntigravityIdentityTests`、`AntigravityPlanTests`、`AntigravityStoreTests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: passed
- Notes: 已完成独立 Google OAuth、0600 凭证池及导入/入库隔离逻辑，13 项 Swift 测试全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `swiftc`（MacOSX26.5.sdk）编译并运行 `AntigravityCredentialOAuthTests`、`NativeAntigravityIdentityTests`、`AntigravityPlanTests`、`AntigravityStoreTests` | passed（4 个套件共 13 项全部通过） | `codexBarTests/AntigravityCredentialOAuthTests.swift` |
