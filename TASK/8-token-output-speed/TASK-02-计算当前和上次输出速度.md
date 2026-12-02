# TASK-02　计算当前和上次输出速度

- Issue: #8
- Status: done
- Depends on: TASK-01
- Test: TokenOutputSpeedTests

## 范围

按同一时间窗口计算输出 Token 增量，处理并行会话、重复、回退、空闲和结束。

## 验收标准

- [x] 上次均速只来自同一请求可信的输出量和生成时长。

## 验证方式

集成复查还验证了新回合继承旧计数及最近请求缺少时长的情况。两者均不会重用上一轮的均速。

TokenOutputSpeedTests。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：相同时间窗口的两会话合计、计数回退、首个样本、不可用来源与上次均速过期用例通过。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · TokenOutputSpeedTests | 相同时间窗口的两会话合计、计数回退、首个样本、不可用来源与上次均速过期用例通过。 |
