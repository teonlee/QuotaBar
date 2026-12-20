<div align="center">

<img src="docs/assets/quotabar-logo.png" alt="QuotaBar logo" width="140" />

# QuotaBar

### Native macOS Menu Bar AI Quota Monitor & Encrypted API Keys Vault

<p>
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white" />
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" />
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-arm64-555555" />
  <img alt="License: Apache-2.0" src="https://img.shields.io/badge/License-Apache--2.0-blue" />
  <img alt="Release" src="https://img.shields.io/github/v/release/teonlee/QuotaBar?label=Release&color=success" />
</p>

**See how much of every AI plan you have left, right in your menu bar, and keep your API keys in an encrypted macOS Keychain vault, one click away.**
Claude, Codex, Gemini, Copilot, Cursor and 30+ more providers, with multiple accounts side by side and zero cloud telemetry.

<p>
  <a href="https://github.com/teonlee/QuotaBar/releases/latest"><b>Download for macOS</b></a> ·
  <a href="#-key-features">Features</a> ·
  <a href="#-build-from-source">Build from source</a>
</p>

<img src="docs/assets/quotabar-showcase.png" alt="QuotaBar menu bar quota labels, Subscriptions view and API Keys vault (illustrative demo with sample data)" width="100%" />

<sub>Illustrative UI preview rendered with sample data.</sub>

</div>

---

## ✨ Key Features

### 📊 Live menu bar quota tracking
- Track **Claude, Codex, Gemini, Copilot, Cursor, Antigravity, DeepSeek, OpenRouter** and 30+ providers from the macOS menu bar.
- Show several logins per provider side by side (for example a personal and a work Claude account).
- **Customizable `% + subscript` status bar labels**: each compact slot shows the remaining percentage (or balance) with a small label underneath, such as `C1`, `X1` or `DS`.
- 5-hour, weekly and monthly windows, reset countdowns, usage forecasts, daily usage charts and alerts.

### ⚡ 5-minute Claude background refresh
- Claude can refresh in the background as often as **every 5 minutes**.
- **No battery-mode slowdown**: the battery interval multiplier is `1`, so running on battery no longer doubles the refresh interval.
- Smart rate-limit (HTTP 429) handling and the pause while the display sleeps are preserved, so the app stays polite to providers and light on energy.

### 🔐 Built-in Encrypted API Keys Vault
- One popover, two tabs: **`Subscriptions | API Keys`**.
- Secrets are stored in the **macOS Keychain**, never in plain-text files.
- Tag each key with a **Purpose / Note** so you always know which key belongs to which project.
- Supported providers: DeepSeek, OpenRouter, Soniox, Claude API, Gemini, OpenAI and Custom.
- **Touch ID (or your password) is required to copy** a key.
- **The clipboard auto-clears after 30 seconds** (only if it still holds the copied key).
- **Live balance** for DeepSeek and OpenRouter keys.
- Keys are always shown masked (for example `sk-••••a8f2`).

### 🛡️ Zero cloud telemetry
- **100% local on your Mac.** QuotaBar reads usage from provider APIs, local CLIs and local files, and keeps vault keys in your Keychain.
- No analytics, no tracking, no QuotaBar account.

---

## 🆚 Why QuotaBar?

| | QuotaBar | Browser dashboards | Plain `.env` / text files |
|---|:---:|:---:|:---:|
| Quotas visible at a glance in the menu bar | ✅ | ❌ open a tab per provider | ❌ |
| Multiple accounts per provider side by side | ✅ | ⚠️ log in and out repeatedly | ❌ |
| Compact `% + subscript` labels for several logins | ✅ | ❌ | ❌ |
| Claude background refresh every 5 minutes | ✅ | ❌ manual reload | ❌ |
| API keys encrypted in the macOS Keychain | ✅ | n/a | ❌ plain text on disk |
| Touch ID before copying a key | ✅ | ❌ | ❌ |
| Clipboard auto-clear after 30 s | ✅ | ❌ | ❌ |
| Live DeepSeek / OpenRouter balance | ✅ | ⚠️ provider site only | ❌ |
| Cloud telemetry | None | Varies by site | None |

---

## 👥 Several logins per provider

QuotaBar checks saved Claude and Codex sessions shortly after launch and about
every 45 minutes while it runs, even when background quota refresh is off.
It renews credentials when their provider's existing rule says they are due,
including saved plain and added logins in the background.

The [Notify! Live Activity and Home Screen widget](docs/features/alerting/notify/README.md)
show one limiting quota per reporting account, up to six in lineup order.

---

## ⬇ Download & Install

1. Download **`QuotaBar-v1.0.0-macOS-arm64.zip`** from the [latest GitHub Release](https://github.com/teonlee/QuotaBar/releases/latest).
2. (Optional) Verify the download against `SHA256SUMS.txt` from the same release:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
3. Unzip it and move **QuotaBar.app** to `/Applications`.
4. This build is ad-hoc signed (not notarized). If macOS says the app "can't be opened" or is "damaged", clear the quarantine flag once:
   ```bash
   xattr -cr /Applications/QuotaBar.app
   ```
   Then open QuotaBar from `/Applications`.
5. Click the QuotaBar icon in the menu bar, then enable or add providers in **Settings → Providers**.

**Requirements:** macOS 15 or later on Apple silicon.

---

## 🛠 Build from Source

QuotaBar builds with SwiftPM and the Xcode Command Line Tools only (no full Xcode or Tuist needed):

```bash
git clone https://github.com/teonlee/QuotaBar.git
cd QuotaBar
xcode-select --install        # if the Command Line Tools are not installed yet
scripts/build-spm-app.sh      # builds build/QuotaBar.app
scripts/build-spm-app.sh --install   # builds and installs to /Applications/QuotaBar.app
```

The SwiftPM build leaves out the AWS SDK, so Amazon Bedrock usage is unavailable in builds made this way.

---

## 🔒 Privacy

- QuotaBar does not send telemetry.
- API keys in the vault live in the macOS Keychain.
- Provider credentials are read from each provider's own local login, CLI or files, or from a key you save in the app.

---

## 🪜 Companion Tool

Need automatic failover when a Claude or Codex account hits a rate limit? [RungRelay](https://github.com/teonlee/RungRelay) routes requests to the next available account while the limited one cools down.

---

## 📄 License

QuotaBar is released under the **Apache License 2.0**. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

---

<sub>QuotaBar includes portions based on [AyBar](https://github.com/tanguc/aybar) (Apache-2.0).</sub>
