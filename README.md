<h1 align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/brand-zh-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/brand-zh-light.svg">
  <img src="docs/assets/brand-zh-light.svg" width="900" alt="Gauge — 任务、额度、用量。抬眼就知道。">
</picture>
</h1>

<p align="center">在 macOS 菜单栏管理 Codex 与 Antigravity 账号，查看额度、对话活动、模型智商和本机 Token 用量。</p>

<p align="center">
  <a href="https://github.com/j-tide/gauge/releases/latest"><img src="docs/assets/download-zh.svg" width="224" height="48" alt="下载 macOS 版"></a>
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> · <a href="docs/guide.zh-CN.md">使用指南</a> · <a href="https://github.com/j-tide/gauge/issues">反馈问题</a> · <a href="README_EN.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/j-tide/gauge/releases/latest"><img src="https://img.shields.io/github/v/release/j-tide/gauge?style=flat&amp;label=release&amp;color=16705f" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/macOS-15.6%2B-667b75?style=flat" alt="macOS 15.6 或更高版本">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-667b75?style=flat" alt="MIT License"></a>
</p>

## 界面预览

<p align="center"><sub>原生 SwiftUI · 浅色 / 深色 · 中文 / English<br>截图中的账号、任务、额度、用量和评分均为示例数据。</sub></p>

### Codex

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/overview-zh-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/overview-zh-light.png">
  <img src="docs/assets/overview-zh-light.png" width="900" alt="Codex 面板，显示任务状态、Plus 和 Pro 账号额度、模型智商和本机 Token 用量">
</picture>

### Antigravity

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/overview-antigravity-zh-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/overview-antigravity-zh-light.png">
  <img src="docs/assets/overview-antigravity-zh-light.png" width="900" alt="Antigravity 面板，显示对话活动、当前账号、模型组额度、GeminiRadar 评分和本机 Token 用量">
</picture>

<details>
<summary>查看两种语言和主题的原图</summary>

| 界面 | 简体中文 · 浅色 | 简体中文 · 深色 | English · Light | English · Dark |
| --- | --- | --- | --- | --- |
| Codex | [原图](docs/assets/overview-zh-light.png) | [原图](docs/assets/overview-zh-dark.png) | [原图](docs/assets/overview-en-light.png) | [原图](docs/assets/overview-en-dark.png) |
| Antigravity | [原图](docs/assets/overview-antigravity-zh-light.png) | [原图](docs/assets/overview-antigravity-zh-dark.png) | [原图](docs/assets/overview-antigravity-en-light.png) | [原图](docs/assets/overview-antigravity-en-dark.png) |

</details>

在面板右上角切换 **Codex / Antigravity**，菜单栏的额度和任务计数也会跟随切换。底栏可选择显示已用或剩余额度。

## 跟上每个任务的进展

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/tasks-zh-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/tasks-zh-light.png">
  <img align="right" src="docs/assets/tasks-zh-light.png" width="400" alt="Codex 任务活动，包含等待输入、处理中、压缩上下文和完成未读">
</picture>

- **Codex** 安装 hooks 后，按桌面侧栏顺序查看进行中、等待输入、压缩上下文和完成未读的任务，点击即可回到对话。
- **Antigravity** 获得辅助功能权限后，读取官方桌面当前账号侧栏中可见的进行中和完成未读对话，点击即可打开。切号期间暂停显示，确认新账号后恢复读取。
- **系统通知** 可在「对话活动」中开启。两边都支持完成提醒，Codex 还支持待处理提醒。通知只提示任务状态。

[连接任务状态 →](docs/guide.zh-CN.md#3-连接任务状态)

<br clear="both">

## 切换账号之前，先看清额度

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/accounts-zh-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/accounts-zh-light.png">
  <img align="right" src="docs/assets/accounts-zh-light.png" width="400" alt="Antigravity 账号卡片，显示订阅有效期、模型组图钉、重置倒计时和备用账号切换入口">
</picture>

两个平台都用账号卡片展示当前和备用账号。额度条可显示重置倒计时，悬停可查看具体的重置时间。

- **Codex** 支持浏览器 OAuth 登录或导入账号 JSON。Plus 可查看 5h 和 7d 额度，Pro 可查看 7d 额度。可选择仅切换账号，或切换并重启 Codex。
- **Antigravity 账号** 支持从官方桌面识别已登录的 Google 账号、发起登录，或导入 Antigravity Tools 导出的 JSON 文件和文本。面板顶部显示已核对的当前账号或核对状态。要从卡片直接切换，请先在本机的 Antigravity Tools 中添加并授权目标账号，Gauge 会在官方桌面核对邮箱后确认切换。
- **Antigravity 额度** 按账号和模型组展示，可用图钉选择菜单栏关注的模型组。手动刷新优先读取官方 `agy` CLI，失败时可通过获授权的桌面客户端核对账号并读取额度。
- **订阅有效期** 在 Codex 由订阅接口提供。在 Antigravity 可点卡片上的订阅有效期一栏手动填写，日期按账号独立保存。

[Codex 添加与切换账号](docs/guide.zh-CN.md#2-添加账号) · [Antigravity 登录、切号和额度](docs/guide.zh-CN.md#双平台用量和切号)

<br clear="both">

## 选模型有参考，用多少有记录

- **模型智商** 随平台切换。Codex 使用 Codex Radar 的第三方评测，Antigravity 使用 GeminiRadar 的公开评分，可按模型和推理档位比较。
- **本机 Token 用量** 按今天、本周、本月查看 Token 总量与去重会话数，另有 30 天用量曲线和 16 周热力图。有可用的生成样本时会显示输出速度。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/insights-zh-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/insights-zh-light.png">
  <img src="docs/assets/insights-zh-light.png" width="900" alt="GeminiRadar 模型智商矩阵与 Antigravity 本机 Token 用量、输出均速、30 天曲线和 16 周热力图">
</picture>

## 快速开始

1. 从 GitHub Releases 下载 DMG，将应用拖入「应用程序」。也提供 ZIP 包。[下载安装包](https://github.com/j-tide/gauge/releases/latest)
2. 打开菜单栏面板，在右上角选择 Codex 或 Antigravity，再用底栏的「添加」或「导入」接入账号。
3. 在 Codex 页按提示安装 hooks 以查看任务。在 Antigravity 页按提示为 Gauge 授予 macOS 辅助功能权限，以核对桌面账号和读取对话侧栏。

需要 **macOS 15.6+**。桌面账号核对和对话活动需要在本机使用相应的桌面客户端。后续更新可直接在应用内完成。

功能介绍以 `main` 分支为准。各安装包提供的功能见对应的发布说明。

[首次打开与安装帮助](docs/guide.zh-CN.md#1-安装) · [完整功能说明](docs/guide.zh-CN.md#功能一览) · [常见问题](docs/guide.zh-CN.md#常见问题)

## 本地运行，数据由你掌握

任务状态和 Token 用量来自本机客户端的状态与日志。Gauge 直接访问相关账号服务、评分来源及 GitHub Releases，无需部署后端。账号文件含登录凭证，请妥善保管。[数据与隐私](docs/guide.zh-CN.md#数据与隐私)

这是社区项目，与 OpenAI 或 Google 无隶属关系。部分功能依赖客户端内部文件或非公开接口。

## 一起完善 Gauge

欢迎提交 [Issue](https://github.com/j-tide/gauge/issues) 或 Pull Request。界面改动请同时检查中英文和浅深主题。

[本地开发](docs/guide.zh-CN.md#本地开发) · [代码导航与发布](docs/guide.zh-CN.md#代码导航与发布) · [通知说明](docs/notification-prompts.md) · [架构地图](docs/architecture/map.md)

---

<p align="center">
  <img src="codexBar/Assets.xcassets/AppIcon.appiconset/icon_64.png" width="32" height="32" alt="Gauge logo"><br>
  <sub>基于 <a href="https://github.com/xmasdong/codexbar">xmasdong/codexbar</a> 发展 · 评分数据来自 <a href="https://codexradar.com/">Codex Radar</a> 和 <a href="https://geminiradar.com/model-iq/">GeminiRadar</a> · <a href="LICENSE">MIT License</a></sub>
</p>
