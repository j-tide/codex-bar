# TASK-01：替换官方高清等高菜单栏 Logo

- Issue: #33
- Status: done
- Depends on: none
- Test: codexBarTests/MenuQuotaPresentationTests.swift

## 任务范围

将 `CodexBrandMark` 中的手绘单色路径替换为官方高清等高图标：
- `openAIMenuImage`：使用 `https://openai.com/favicon.svg` 官方矢量路径并通过 CoreGraphics 原生绘制（`isTemplate = true`，`16×16 pt`）。
- `antigravityMenuImage`：使用 `https://antigravity.google/assets/image/antigravity-logo.png` 裁剪透明边距并按 `@4x`（`64×64 px`）高质量重采样后的透明四色图（`isTemplate = false`，`16×16 pt`）。
- 两个图标在 `16×16 pt` 画布中的可视区高度严格对齐为 `14.0 pt`（`87.5%`）。

## 验收标准

- [x] `openAIMenuImage` 使用官方矢量路径（`isTemplate == true`，`size == 16×16`）
- [x] `antigravityMenuImage` 使用官方四色 PNG（`isTemplate == false`，`size == 16×16`）
- [x] 两者 `64×64` 渲染可视高度均在 `54...58 px` 且高度差 `<= 2 px`
- [x] 全量 Swift / Python 单测通过

## 实现注意事项

- 使用 `NSImage(size: NSSize(width: 16, height: 16), flipped: true)` 让 CoreGraphics 坐标系与 SVG（y 向下）一致，并使用 `.evenOdd` 填充规则。
- 保留 `static var menuImage: NSImage { openAIMenuImage }` 兼容现有引用。

## 验证方式

- Command: `python3 .../run_swift_tests.py && python3 -m unittest discover -s tests`
- Expected: 全部测试通过，新增清晰度、等高与彩色像素校验全部通过

## 执行结果

- Outcome: passed
- Notes: 已替换为 OpenAI 官方 SVG 矢量与 Antigravity `@4x` 等高四色 PNG，77 项 Swift 单测与 26 项 Python 单测全部通过。

### 当前阻塞

无。

### 验证记录

| 日期 / 修订 | 命令或操作 | 实际结果 | 证据 |
| --- | --- | --- | --- |
| 2026-12-03 | `python3 .../run_swift_tests.py` | passed（77 tests / 22 suites） | `providerMenuImagesUseOfficialSharpEqualHeightMarks()` 通过 |
| 2026-12-03 | `python3 -m unittest discover -s tests` | passed（26 tests） | 全部用例通过 |
