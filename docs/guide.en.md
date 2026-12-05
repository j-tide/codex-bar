# User guide

[Back to the project](../README_EN.md) · [简体中文](guide.zh-CN.md)

## Features

| Feature | What you can do |
| :--- | :--- |
| **Menu bar status** | See quota bars and task counts together. Zero-count task states hide automatically; right-click for panel, Codex, and refresh shortcuts. |
| **Task activity** | Follow running, compacting, waiting-for-input, and completed-unread states, reconciled with local task metadata and Codex unread state. |
| **System notifications** | Opt in to completion, attention, and app update notifications. Notification content excludes conversation titles and messages. |
| **Multiple accounts** | Add accounts through browser OAuth or import account JSON. View identity, organization, and plan; refresh, reauthorize, or remove accounts. |
| **Quotas and subscriptions** | The current implementation shows 5-hour / 7-day windows for Plus and a 7-day window for Pro. Toggle used / remaining values and inspect reset credits and expiry. Subscription dates come from the subscription endpoint, with stale results labeled. |
| **Account switching** | Update local credentials alone, or switch and restart Codex. Account changes also synchronize with the local authentication file. |
| **Model score matrix** | Follows the four-task weighted scores on Codex Radar's homepage, with the evaluation window and current model/effort catalog. Refreshes every 15 minutes; failures mark and retain the last successful result from the current app session. |
| **Local usage statistics** | Count timestamped token increments by local date, including cached input, with distinct session counts, a 30-day curve, and a 16-week heatmap. |
| **Native appearance** | A two-column panel with light / dark themes and instant English / Chinese switching. Uses Liquid Glass on macOS 26 and system material fallbacks on earlier versions. |
| **In-app updates** | Check GitHub Releases, download, verify, and install an update from the panel, with download progress and completion status. |

## Using both platforms

Use the Codex / Antigravity control at the top right of the panel to switch platforms. The menu bar immediately shows quota bars for the selected platform. The last refresh time appears to the left of the switch. Use the Used / Remaining control in the footer to change what the bars measure.

On the Antigravity page, choose **Add** in the footer. The app opens the official desktop account settings. It can remember the signed-in account, select a saved account in a supported chooser, or initiate Google's sign-in. If Accessibility access is missing, **Add** opens the Accessibility pane in System Settings. Allow codex-bar there, then return to the popup and choose **Add** again. Saved accounts appear in the quota panel. Select an email to view its quota, or choose **Switch** to sign into another account. On a single-account desktop, confirming a switch signs out and starts Google sign-in. The desktop, CLI and IDE can share the resulting login. [Google authentication](https://antigravity.google/docs/install/)

The activity panel reads running conversations visible in the official Antigravity desktop sidebar. It pauses during account switches and resumes when the window and sidebar are readable.

Choose **Import** in the Antigravity footer and select an account JSON export from Antigravity Tools. Each card uses the email prefix as its display name and shows the full address underneath. Duplicate addresses are merged. **Viewing** identifies the expanded card. **Current** identifies the account verified in the official desktop app. A dash marks a quota that has yet to be read.

If the browser returns an authorization code, enter it in the original official sign-in window. When a supported code field is detected, the panel also offers **Authorization code → Submit code**. A code is used only for the current submission. The app marks an account active after the desktop shows the target email. Cancel stops the local attempt. Changes already applied in the desktop remain governed by its observed state.

Choose **Refresh** at the top right to check the quota through the official agy CLI. If the CLI read fails and Accessibility access is available, codex-bar opens Antigravity desktop to verify the account and read its Models settings. Quotas are tied to the account, model group, reset time and observation time. Inactive accounts retain their last observations. Pin a group for the menu bar. [Official quota panel](https://antigravity.google/docs/cli/commands/usage) · [Status line fields](https://antigravity.google/docs/cli/statusline/)

Model intelligence appears at bottom left, and local token usage at bottom right. Live speed uses consecutive generation samples. A completed request can provide a last average when output and timing are both available.

## Quick start

### 1. Install

Requires **macOS 15.6 or later**. Designed to work with the Codex desktop app on this Mac. Account quotas and model scores require an internet connection.

Choose a package from [Releases](https://github.com/j-tide/codex-bar/releases/latest):

| Package | Installation |
| :--- | :--- |
| **DMG** · Recommended | Download `codexAppBar-*-setup.dmg`, open it, and drag the app into **Applications**. |
| **ZIP** | Download `codexAppBar-*-release.zip`, unzip it, and move `codexAppBar.app` into **Applications**. |

Launch the app, then click its menu bar icon to open the panel. Future updates are available in the app.

<details>
<summary>macOS blocked the first launch?</summary>

The release script prefers an available `Developer ID Application` or `Apple Development` certificate (preserving Accessibility and other macOS permissions across updates), falling back to ad-hoc signing only when no unique certificate is found. If a build is not notarized, verify that the package came from this repository's Releases and choose **Open Anyway** in **System Settings → Privacy & Security** on first launch. Release notes include SHA-256 hashes for checking your download.

</details>

<details>
<summary>Why are the packages still named codexAppBar?</summary>

The project and app display name are now **codex-bar**. The `codexAppBar.app` bundle filename, release asset prefix, bundle identifiers, and local data paths retain their existing names for installation and updater compatibility. Older releases may still display CodexAppBar.

</details>

### 2. Add an account

Click **Add** in the footer, complete OAuth sign-in in your browser, and return to the app. You can also **Import** compatible account JSON. If you close the browser page early, cancel the pending attempt or restart sign-in from the panel.

When switching accounts:

- **Switch only** updates the local authentication file. A running Codex instance uses the new account when it next reads its credentials.
- **Switch and restart Codex** updates credentials and restarts Codex to apply them immediately. This interrupts running tasks.

### 3. Connect task activity

Follow the **Install hooks** prompt in the task activity section. The installer backs up `~/.codex/hooks.json`, merges the required entries, and preserves other hooks. The status script uses `/usr/bin/python3`.

For alerts, click the section's notification control and allow macOS notifications. See the [notification reference](notification-prompts.md) for trigger details (Chinese).

### 4. Make it yours

Use the footer to switch **English / Chinese**, **light / dark appearance**, **used / remaining quota**, and **task status visibility**. Choose a refresh interval of **10 seconds, 30 seconds, 1 minute, or 2 minutes**. The top-right refresh button refreshes accounts, quotas, model scores, and local statistics, and checks for updates.

## Data and privacy

codex-bar runs on your Mac without a separate backend. It reads local Codex state and connects directly to account endpoints, Codex Radar, and GitHub Releases.

| Data | Source and purpose |
| :--- | :--- |
| Account pool and active account | `~/.codex/token_pool.json` and `~/.codex/auth.json`; may be written when adding, refreshing, or switching accounts. |
| Quotas and subscriptions | ChatGPT / Codex endpoints for quotas, account identity, subscription dates, and available reset credits. |
| Task activity | Hook state in `~/.codex/codexbar/sessions/`, combined with local SQLite, the task index, and `.codex-global-state.json` for titles, ordering, and unread state. |
| Token statistics | Local SQLite locates session logs; timestamped JSONL usage increments drive the totals. The index cache in `~/Library/Caches/codexAppBar/` does not store prompts, replies, or credentials. |
| Model scores and reset-window hints | Public data from [Codex Radar](https://codexradar.com/). Scores are third-party evaluations; reset-window hints do not replace your account's actual quota. |
| App updates | This repository's [GitHub Releases](https://github.com/j-tide/codex-bar/releases). |

**Treat account files like passwords.** The account pool and exported JSON contain login credentials. Do not commit them, attach them to issues, or expose them in screenshots. Task notifications exclude conversation content; the local usage index caches only the data needed for statistics.

This is a community project, unaffiliated with OpenAI. Some features depend on private endpoints and internal Codex file formats, so upstream changes can affect compatibility.

## FAQ

<details>
<summary>Why are task status or unread counts missing?</summary>

Check that hooks are installed, then start a new task in Codex. Activity depends on local events and readable Codex data. Completed-unread tasks must also match the current account's Codex unread list. Missing events, stale states, or unmatched records are not invented as unread tasks.

</details>

<details>
<summary>Why do token totals differ from quota percentages?</summary>

They come from different sources. Quotas are reported by the server; token usage counts local session input and output, including cached input. It is neither a billing amount nor a conversion of quota percentages. Other devices are not automatically included. Today begins at local midnight, the week on Monday, and the month on its first day.

</details>

<details>
<summary>Why are subscription dates or model scores marked as cached?</summary>

When the network or an upstream endpoint is unavailable, the interface may keep a previous result and label its status. Subscription dates use the subscription endpoint's validity date, never the login token's expiry. You can retry model scores using that section's refresh button.

</details>

## Development

Use **Xcode 26 or later with the macOS 26 SDK**. The app's deployment target remains macOS 15.6. The interface uses SwiftUI / AppKit, with system SQLite for local metadata.

```sh
git clone https://github.com/j-tide/codex-bar.git
cd codex-bar
open codexBar.xcodeproj
```

Build and run the `codexBar` scheme, or use the helper script:

```sh
# Build and launch the local development app
./scripts/restart-local.sh

# Build without launching or replacing a running instance
./scripts/restart-local.sh --build-only
```

The script builds into the repository's `DerivedData/` by default. Before each launch, it validates the app metadata, executable, hook script, and signature, then copies the entire app into a unique directory under `build/local-run/`. Even with `--derived-data /tmp/...`, temporary cleanup or a later clean build cannot remove the running copy's resources. Validation failures leave the current instance running. Relative build paths resolve from the repository root.

When the keychain contains one valid Apple Development identity, the script uses it to sign the app and its notification helper. With multiple identities, set `CODEXBAR_SIGNING_IDENTITY` to the certificate you intend to keep using. An ad hoc signature changes when the build changes, so macOS may request Accessibility access again. If the switch is already on for a different build, use **Show this app** in the popup to locate the running copy and select it in Accessibility settings.

`--run-only` validates and copies existing build output; omit it to rebuild damaged output. `--build-only` neither copies the app nor affects running instances. Normal restarts also stop the old notification helper; `--skip-kill` preserves existing instances. Both output directories are ignored by Git. Runtime copies are retained; quit the relevant apps and notification helpers before cleaning `build/local-run/`.

For everyday use, install the release app into `/Applications` before opening it. Avoid running directly from `/tmp`, build output, or a mounted DMG.

Run the tests:

```sh
xcodebuild test \
  -project codexBar.xcodeproj \
  -scheme codexBar \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
```

Run launcher and hook regression tests with `python3 -m unittest discover -s tests -v`.

### Code map and releases

| Directory | Responsibility |
| :--- | :--- |
| `codexBar/Views/` | The panel, account list, model matrix, usage charts, and update components. |
| `codexBar/Services/` | OAuth, account storage, quotas, task synchronization, notifications, and updates. |
| `codexBar/Models/` | Account, task state, and metadata models. |
| `codexBar/Support/` | Native menu bar artwork, panel behavior, and the Python hook. |
| `NotificationHelper/` | The macOS notification helper app. |
| `codexBarTests/` | Quota, concurrent account refresh, task state, statistics, and interface regression tests. |
| `scripts/` | Local builds, icon generation, DMG packaging, and releases. |

Before publishing, sign in to GitHub CLI and check the working tree and target commit:

```sh
./scripts/release.sh --dry-run
./scripts/release.sh
```

The script creates `vYYYY.MM.DD[.N]` versions, builds, signs, and validates ZIP / DMG packages, then uploads them through GitHub CLI and verifies their SHA-256 digests. See `./scripts/release.sh --help` for options.
