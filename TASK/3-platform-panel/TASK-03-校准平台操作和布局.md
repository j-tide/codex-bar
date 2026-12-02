# TASK-03　校准平台操作和布局

- Issue: #3
- Status: done
- Depends on: TASK-02
- Test: 双平台切页和中英文检查

## 范围

刷新、账号操作与来源跟随当前面板，核对中英文、长名称和窗口约束。

## 验收标准

- [x] 打开各平台会显示属于该平台的操作和数据。

## 验证方式

双平台切页和中英文检查。执行结果在验证后记录。

## 执行结果

- Outcome: passed
- 记录：三个原生 Swift 测试通过。两页均按 736pt 渲染，隔离账号长名称可用，平台选择、额度与用量操作各自归属正确。

| 验证 | 结果 |
| --- | --- |
| Swift Testing · PlatformPanelTests 和 PlatformPanelLayoutTests | 三个原生 Swift 测试通过。两页均按 736pt 渲染，隔离账号长名称可用，平台选择、额度与用量操作各自归属正确。 |
