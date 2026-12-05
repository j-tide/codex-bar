# README visual assets

The READMEs use the Gauge glass dial and native macOS interface. All accounts, task titles, quotas, subscription dates, token totals, and model scores in the screenshots are demonstration data. They are not live account information or published benchmark results.

## Native screenshots

| Prefix | Captured content |
| --- | --- |
| `overview` | Full Codex panel |
| `overview-antigravity` | Full Antigravity panel |
| `tasks` | Codex task activity close-up |
| `accounts` | Antigravity account cards, model group quotas, and reset countdowns |
| `insights` | Antigravity Model IQ, token totals, output speed, and usage history |

Each prefix has `zh-light`, `zh-dark`, `en-light`, and `en-dark` variants. The overview images capture the native panels built from the `v2026.12.05.1` source with sample data and live refresh disabled. The feature images are crops of those same captures.

When updating screenshots, use sample data and capture the native window compositor so AppKit controls and glass render correctly. Check both languages and themes. Keep credentials and private task content out of every image.

## Brand assets

`brand-*.svg` and `download-*.svg` provide scalable wordmarks and download links. The wordmarks embed the Gauge app icon rendered from the layered Icon Composer source in `codexBar/AppIcon.icon`. Regenerate them from the repository root:

```sh
scripts/generate-app-icon.sh
python3 scripts/generate-readme-brand.py
```

The app icon is also shown in the README footer directly from `codexBar/Assets.xcassets/AppIcon.appiconset/icon_64.png`.

## Presentation

`<picture>` selects the appropriate language and light/dark image. Feature captures are paired with concise descriptions; full overview variants remain available in the screenshot disclosure. The root READMEs link to `docs/guide.zh-CN.md` and `docs/guide.en.md` for installation details, privacy, troubleshooting, and development.
