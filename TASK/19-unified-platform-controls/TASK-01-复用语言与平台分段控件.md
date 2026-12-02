# TASK-01　复用语言与平台分段控件

- Issue: #19
- Status: done
- Depends on: none
- Test: 双语玻璃分段控件渲染和选择测试

## 范围与验收

- [x] 复用语言按钮的玻璃容器、3pt 内边距、6pt 选中圆角、选中文字和背景，并保留键盘及 VoiceOver 选择语义。
- [x] 将平台切换放到底栏最左侧，浏览平台和菜单栏额度来源继续独立。

## 执行结果

- Outcome: passed
- 验证：Swift Testing / PopupSegmentedChoiceTests
- 结果：两组分段控件通过同高、宽度与原生布局检查。
- 本机复验：PlatformPanelLayoutTests 生成 Antigravity 页面截图，确认平台切换位于底栏最左侧。运行版辅助功能树确认 GeminiRadar 显示公开轮次的实际评分。
