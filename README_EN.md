<h1 align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/brand-en-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/brand-en-light.svg">
  <img src="docs/assets/brand-en-light.svg" width="900" alt="Gauge — Activity, quotas, and usage at a glance.">
</picture>
</h1>

<p align="center">Manage Codex and Antigravity accounts and see quotas, task activity, Model IQ, and local token usage from the macOS menu bar.</p>

<p align="center">
  <a href="https://github.com/j-tide/gauge/releases/latest"><img src="docs/assets/download-en.svg" width="252" height="48" alt="Download for macOS"></a>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> · <a href="docs/guide.en.md">User guide</a> · <a href="https://github.com/j-tide/gauge/issues">Report an issue</a> · <a href="README.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/j-tide/gauge/releases/latest"><img src="https://img.shields.io/github/v/release/j-tide/gauge?style=flat&amp;label=release&amp;color=16705f" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-15.6%2B-667b75?style=flat" alt="macOS 15.6 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-667b75?style=flat" alt="MIT License"></a>
</p>

## Screenshots

<p align="center"><sub>Native SwiftUI · Light / dark · English / Chinese<br>Accounts, tasks, quotas, usage, and scores are sample data.</sub></p>

### Codex

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/overview-en-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/overview-en-light.png">
  <img src="docs/assets/overview-en-light.png" width="900" alt="Codex panel with task activity, Plus and Pro quotas, Model IQ, and local token usage">
</picture>

### Antigravity

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/overview-antigravity-en-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/overview-antigravity-en-light.png">
  <img src="docs/assets/overview-antigravity-en-light.png" width="900" alt="Antigravity panel with task activity, the current account, model group quotas, GeminiRadar scores, and local token usage">
</picture>

<details>
<summary>View full-size screenshots in both languages and themes</summary>

| Panel | 简体中文 · 浅色 | 简体中文 · 深色 | English · Light | English · Dark |
| --- | --- | --- | --- | --- |
| Codex | [Full size](docs/assets/overview-zh-light.png) | [Full size](docs/assets/overview-zh-dark.png) | [Full size](docs/assets/overview-en-light.png) | [Full size](docs/assets/overview-en-dark.png) |
| Antigravity | [Full size](docs/assets/overview-antigravity-zh-light.png) | [Full size](docs/assets/overview-antigravity-zh-dark.png) | [Full size](docs/assets/overview-antigravity-en-light.png) | [Full size](docs/assets/overview-antigravity-en-dark.png) |

</details>

Select **Codex / Antigravity** at the top right of the panel to switch the quotas and task counts shown in the menu bar. Choose used or remaining quota in the footer.

## Keep up with every task

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/tasks-en-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/tasks-en-light.png">
  <img align="right" src="docs/assets/tasks-en-light.png" width="400" alt="Codex task activity showing waiting for input, processing, compacting, and completed-unread states">
</picture>

- **Codex** uses hooks to show running, waiting-for-input, compacting, and completed-unread tasks in desktop sidebar order. Click a task to return to its conversation.
- **Antigravity** uses Accessibility access to read active and completed-unread conversations visible in the current account's desktop sidebar. Click a conversation to open it. Activity pauses during a switch and resumes once the new account is verified.
- **System notifications** are optional. Both platforms can notify you when a task finishes. Codex can also notify you when a task needs attention. Notifications show only the task status.

[Connect task activity →](docs/guide.en.md#3-connect-task-activity)

<br clear="both">

## Check your quota before switching

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/accounts-en-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/accounts-en-light.png">
  <img align="right" src="docs/assets/accounts-en-light.png" width="400" alt="Antigravity account cards with subscription validity, model group pins, reset countdowns, and backup account switching">
</picture>

Both platforms show current and backup accounts in cards. Quota bars can show a reset countdown. Hover over a bar to see the reported reset time.

- **Codex** supports browser OAuth and account JSON import. Plus shows 5-hour and 7-day quotas. Pro shows the 7-day quota. You can switch accounts or switch and restart Codex.
- **Antigravity accounts** can be added from the official desktop app, through Google sign-in, or from an Antigravity Tools JSON export you select or paste. The panel header shows the verified current account or the verification status. To switch from a card, first add and authorize the target account in Antigravity Tools on this Mac. Gauge verifies the target email in the official desktop app before confirming the switch.
- **Antigravity quotas** are shown by account and model group. Pin a model group to track it in the menu bar. A manual refresh tries the official `agy` CLI first. If that fails and Accessibility is enabled, it can verify the account and read quotas in the desktop app.
- **Subscription dates** come from the subscription service for Codex. In Antigravity, click the subscription field on a card to set a date for that account.

[Add and switch Codex accounts](docs/guide.en.md#2-add-an-account) · [Antigravity sign-in, switching, and quotas](docs/guide.en.md#using-both-platforms)

<br clear="both">

## Compare models. Understand your usage.

- **Model IQ** follows the selected platform. Codex uses third-party Codex Radar evaluations and Antigravity uses published GeminiRadar scores. Compare models across reasoning levels.
- **Local token usage** shows token totals and distinct session counts for today, this week, and this month, plus a 30-day usage curve and a 16-week heatmap. Output speed appears when generation samples are available.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/insights-en-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/insights-en-light.png">
  <img src="docs/assets/insights-en-light.png" width="900" alt="GeminiRadar Model IQ beside Antigravity token totals, output speed, a 30-day usage curve, and a 16-week heatmap">
</picture>

## Quick start

1. Download the DMG from GitHub Releases and drag the app into Applications. A ZIP is also available. [Download Gauge](https://github.com/j-tide/gauge/releases/latest)
2. Open the menu bar panel, choose Codex or Antigravity at the top right, then use **Add** or **Import** in the footer to connect an account.
3. In Codex, follow the prompt to install hooks for task activity. In Antigravity, grant macOS Accessibility access when prompted so Gauge can verify the desktop account and read the conversation sidebar.

Requires **macOS 15.6+**. Desktop account verification and task activity use the corresponding desktop client on this Mac. You can install future updates within the app.

This README describes the `main` branch. See the release notes for features included in each download.

[First launch and installation help](docs/guide.en.md#1-install) · [All features](docs/guide.en.md#features) · [FAQ](docs/guide.en.md#faq)

## Runs locally. Keeps you in control.

Task activity and token usage come from local client state and logs. Gauge connects directly to account services, score providers, and GitHub Releases. Account files contain credentials and should be kept private. [Data and privacy](docs/guide.en.md#data-and-privacy)

A community project unaffiliated with OpenAI or Google. Some features depend on internal client files or private APIs.

## Help shape Gauge

[Issues](https://github.com/j-tide/gauge/issues) and pull requests are welcome. For UI changes, check both languages and both themes.

[Development](docs/guide.en.md#development) · [Code map and releases](docs/guide.en.md#code-map-and-releases) · [Notification behavior](docs/notification-prompts.md) · [Architecture map (Chinese)](docs/architecture/map.md)

---

<p align="center">
  <img src="codexBar/Assets.xcassets/AppIcon.appiconset/icon_64.png" width="32" height="32" alt="Gauge logo"><br>
  <sub>Built on <a href="https://github.com/xmasdong/codexbar">xmasdong/codexbar</a> · Scores by <a href="https://codexradar.com/">Codex Radar</a> and <a href="https://geminiradar.com/model-iq/">GeminiRadar</a> · <a href="LICENSE">MIT License</a></sub>
</p>
