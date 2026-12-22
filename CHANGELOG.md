# Changelog

All notable changes to AyBar (called TosunBar until 0.1.0) are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html), starting at 0.1.0.

## [Unreleased]

### Changed
- With compact slots on, every account you add or sign into (Antigravity, Gemini, Kimi, extensions…) gets a slot at the end once it shows a quota, unless you removed it from the menu bar. Your slot order stays as is, and Antigravity's number is magenta. → [docs](https://github.com/tanguc/aybar/blob/main/docs/features/app/menu-bar/README.md) ([repo](https://github.com/teonlee/QuotaBar))
- Compact slots add tiny account badges when multiple readings from the same provider are visible. → [docs](https://github.com/tanguc/aybar/blob/main/docs/features/app/menu-bar/README.md) ([GOD-204](https://linear.app/issue/GOD-204))
- Compact slots show one row of bold, coloured numbers, hide empty slots, and refresh every three minutes by default. → [docs](https://github.com/tanguc/aybar/blob/main/docs/features/app/menu-bar/README.md) ([GOD-204](https://linear.app/issue/GOD-204))
- The macOS app is now QuotaBar and keeps your existing settings and accounts. → [docs](docs/features/app/setup-wizard/design.md) ([GOD-204](https://linear.app/issue/GOD-204))
- TosunBar is now AyBar: the app, its bundle id (`com.tanguc.aybar`), its URL scheme (`aybar://`), its folders (`~/.aybar`, `~/.config/aybar`, `~/Library/Logs/AyBar`) and the `AYBAR_*` variables. The app icon and logo are still the bull. → [docs](https://github.com/tanguc/aybar/blob/main/README.md#configuration)
- At its first launch AyBar moves `~/.tosun-bar` and `~/.config/tosun-bar` to the new folders and leaves a link at each old path. It never writes over a folder that's already there.
- For this release only, AyBar still opens `tosun-bar://` links, hands extensions their settings under the `TOSUN_BAR_*` names as well, replaces a Claude Code hook or shell block installed under the old name, and reads the gateway logins from `tosun-auth-watch` while `ay-watch` hasn't written its file yet.
- macOS sees a new app: allow its notifications and terminal automation again, and turn on launch at login again.
- A read that times out or loses its connection is asked once more before the provider shows *Couldn't connect*. A write is never sent twice.

### Fixed
- Antigravity (Google AI Pro) accounts signed in with agy 1.6.1 show their Gemini and Claude/GPT quotas instead of "No valid model quotas found", and are labelled with the Google email and plan from agy's login. ([repo](https://github.com/teonlee/QuotaBar))
- When a Terminal sign-in fails, *I've Signed In* now shows the error the CLI printed, such as Antigravity's account verification message, with an *Open Verification Link* button, instead of only "doesn't say you're signed in yet". ([repo](https://github.com/teonlee/QuotaBar))
- Antigravity's *Sign in with Google* no longer fails with "Sign-in didn't finish" after Google says sign-in is complete: `agy login` now runs in Terminal, where you can pick your plan, and QuotaBar adds the account once agy says you're signed in. ([repo](https://github.com/teonlee/QuotaBar))
- Notify!'s Live Activity and Home Screen widget show each reporting account once in lineup order, so multiple windows and duplicate logins no longer crowd out other accounts.
- Compact menu bar labels stay legible on light and dark backgrounds. Background refresh also keeps pinned providers such as Grok up to date. ([GOD-204](https://linear.app/issue/GOD-204))

### Added
- Add subscription logins for 20 providers from Settings, including Google AI Pro through Antigravity. Choose a signed-in folder or use an existing Mac login where supported. → [docs](docs/features/providers/multi-account/README.md)
- Claude and Codex sessions renew when due while QuotaBar runs, including saved added accounts and when background quota refresh is off. → [docs](README.md#several-logins-per-provider)
- Use the Setup Wizard to connect providers and add, reorder, or remove compact menu bar slots. → [docs](docs/features/app/setup-wizard/design.md) ([GOD-204](https://linear.app/issue/GOD-204))
- **Claude through the gateway**: a Gateway mode reads each login's 5-hour and weekly limits from ay-gateway's `/v1/claude/usage` with the gateway's own login, so AyBar has no Claude token to renew. AyBar's own login is the fallback when the gateway can't answer. → [docs](https://github.com/tanguc/aybar/blob/main/docs/providers/claude/README.md#through-the-gateway)
- **OpenUncensored**: the prepaid credit left in dollars, with the balance and the usage not yet charged, read from its credits API with a key from an environment variable, a key file or the Keychain. Off until turned on. → [docs](https://github.com/tanguc/aybar/blob/main/docs/providers/openuncensored/README.md)
- **Gateway logins**: a red dot in the menu bar and a red card at the top of the dropdown when an ay-gateway login is broken, with the reason and the command that fixes it, read from the login watcher's status file. → [docs](https://github.com/tanguc/aybar/blob/main/docs/features/alerting/gateway-logins/README.md)
- **claude-mem**: a dropdown card with claude-mem's model usage, queue, Chroma link and latencies, and its share of the gateway's requests, turning amber or red when the worker drifts, read from its local worker once a minute. → [docs](https://github.com/tanguc/aybar/blob/main/docs/features/alerting/claude-mem/README.md)

## [1.1.1] - 2026-12-21

### Fixed
- Saved Claude accounts pointing to `~/.claude` now use the default Claude Code login, so usage and session renewal work without a separate profile.

## [0.1.0] - 2026-12-05

First release of TosunBar, a macOS menu bar app for AI subscription usage and quotas.

### Added
- **33 built-in providers**: Claude, Codex, Gemini, Antigravity, Z.ai, Copilot, AWS Bedrock, Amp, Kimi, Kiro, Cursor, MiniMax, DeepSeek, OpenRouter, NanoGPT, Vercel Gateway, Alibaba, Mistral, OpenCode Go, Oh My Pi, Grok, Command Code, Cline, Warp, Devin, Windsurf, JetBrains AI, OpenAI API, Claude API credits, Cloudflare AI, Runcrate, UberLLM and Muse Code.
- **Quotas and resets**: each provider's windows (session, weekly, monthly, credits or balance) with the time left until they reset, and a forecast of whether a window lasts at its current pace.
- **Several logins per provider**: Claude and Codex can watch more than one login, each in its own folder, signed in from the app or picked from disk. DeepSeek and any API provider you add yourself hold one key per account. Each account refreshes, pauses and alerts on its own.
- **Data sources**: provider APIs, the provider's own CLI (run in a dedicated folder), local files and databases the tools write, and the usage file written for requests that go through tosun-gateway.
- **tosun-gateway**: a Claude login can show its plan's monthly API credit, read from the gateway's `/v1/claude/credits`. Claude, Copilot and NanoGPT can show daily usage and cost from the gateway's usage file, per gateway account.
- **Daily usage**: today's tokens and cost next to yesterday's, a 30-day chart, and a weekly recap.
- **All providers page**: the tightest quota of every provider on one page.
- **Menu bar**: up to three providers or accounts as a percentage and a reset countdown, or a status icon.
- **Alerts**: notifications at warning, critical and depleted levels, webhooks (Slack or your own URL), Claude Code session notifications through hooks, and status in the MacBook notch and Touch Bar.
- **Local API**: quotas over HTTP on localhost and as an MCP server, and `~/.tosun-bar/status.json` for scripts.
- **Your own providers**: add an API provider from Settings, or write an extension with a manifest and a script in `~/.tosun-bar/extensions/`.
- **Themes**: Dark, Light, CLI, Christmas, Pop, or your terminal's `.itermcolors`.
- **Settings in files**: `~/.tosun-bar/settings.json` for settings, `~/.tosun-bar/credentials.json` (mode 0600) for keys you save in the app.
