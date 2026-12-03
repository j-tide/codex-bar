# TASK-01　核对输出计数的采样能力

- Issue: #8
- Status: done
- Depends on: none
- Test: 平台原生事件字段与采样能力检查

## 范围

为两端核对连续输出样本、完成后的用量与生成时长、不可测速三种能力。

## 验收标准

- [x] 对无实时采样的来源不声称当前速度。

## 验证方式

平台原生事件字段与采样能力检查。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：三个 Swift 用例通过。与本机原生事件对照，Codex 的单次纯生成可得到完成后均速，Antigravity 普通 DONE 事件只含最终计数。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · NativeOutputSampleTests | 三个 Swift 用例通过。与本机原生事件对照，Codex 的单次纯生成可得到完成后均速，Antigravity 普通 DONE 事件只含最终计数。 |
