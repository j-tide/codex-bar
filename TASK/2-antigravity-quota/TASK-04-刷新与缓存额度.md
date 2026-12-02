# TASK-04　刷新与缓存额度

- Issue: #2
- Status: done
- Depends on: TASK-03
- Test: AntigravityStoreTests

## 范围

接入按需、定时刷新、断连后的上次成功时间、请求去重和旧响应丢弃。

## 验收标准

- [x] 切换连接或切号时，旧请求不会覆盖新状态。

## 验证方式

AntigravityStoreTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：授权成功后的持久化、断连缓存、钥匙串边界及断开连接后晚到响应均已验证。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · AntigravityStoreTests | 授权成功后的持久化、断连缓存、钥匙串边界及断开连接后晚到响应均已验证。 |
