# TASK-01　复用语言与平台分段控件

- Issue: #19
- Status: done
- Depends on: none
- Test: 双语玻璃分段控件渲染和选择测试

## 范围与验收

- [x] 复用语言按钮的玻璃容器、3pt 内边距、6pt 选中圆角、选中文字和背景，并保留键盘及 VoiceOver 选择语义。
- [x] 在标题栏刷新按钮左边展示平台切换，上次更新时间显示在切换控件的左边。
- [x] 语言、平台和用量时段共用玻璃分段控件。浏览平台和菜单栏额度来源分别设置。

## 执行结果

- Outcome: passed
- 验证：Swift Testing / PopupSegmentedChoiceTests
- 结果：语言和平台分段控件同高，用量时段保持紧凑尺寸。双平台布局测试覆盖无账号时的紧凑状态。
