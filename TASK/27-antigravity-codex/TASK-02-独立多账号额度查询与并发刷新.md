# TASK-02：独立多账号额度查询与并发刷新

- Issue: #27
- Status: done
- Depends on: TASK-01
- Test: `codexBarTests/AntigravityCloudQuotaTests.swift`、`codexBarTests/AntigravityStoreTests.swift`、`codexBarTests/NativeQuotaStoreTests.swift`

## 任务范围
- 新增 `codexBar/Services/AntigravityCloudQuotaClient.swift`，支持使用 `refresh_token` 静默换取 `access_token`，调用 Cloud Code `v1internal:loadCodeAssist` 与 `v1internal:fetchAvailableModels` 解析套餐与各模型组剩余额度（处理 proto3 零值省略逻辑）。
- 升级 `codexBar/Services/AntigravityStore.swift`，支持 `refreshingAccounts` 单卡独立刷新态、`backupAccounts` 排序、`commitOAuthAccount` 存入账号池不改 `verified`、单卡刷新 `refreshAccount` 与全局并发刷新。
- 凭证失效（`invalid_grant`）标记 `tokenExpired`，不再对持有凭证的备用账号报 `mismatchedAccount`。

## 验收标准

- [x] 单卡刷新只更新目标账号状态与自身 `refreshingAccounts` 标记，不再触发 `mismatchedAccount`。
- [x] 全局刷新并发更新所有持有有效凭证的账号额度，当前桌面账号与 `agy` statusLine 保持兼容。
- [x] `remainingFraction` 被 proto3 省略时按 `0.0` 处理；`refresh_token` 失效时标记过期并允许重新授权。

## 实现注意事项

- 当前桌面账号无本地凭证时，依然保留 `agy` CLI 与官方桌面读取兜底，不破坏既有测试契约。

## 验证方式

- Command: `swiftc` 编译并运行 `AntigravityCloudQuotaTests`、`AntigravityStoreTests`、`NativeQuotaStoreTests`、`AntigravityCredentialOAuthTests`、`NativeAntigravityIdentityTests`、`AntigravityPlanTests`
- Expected: 全部测试通过。

## 执行结果

- Outcome: passed
- Notes: 已完成 Cloud Code 多账号额度查询、单卡独立刷新及并发刷新，6 个套件共 26 项测试全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `swiftc`（MacOSX26.5.sdk）编译并运行 `AntigravityCloudQuotaTests` 等 6 个套件 | passed（6 个套件共 26 项全部通过） | `codexBarTests/AntigravityCloudQuotaTests.swift` |
