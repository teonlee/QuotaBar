---
description: Track Claude 5-hour session, weekly and per-model (Opus, Sonnet, Fable) limits plus Extra Usage spend, via `claude /usage` or the OAuth usage API. Use when setting up Claude or when it shows an error.
---

# Claude

Shows your Claude Code 5-hour session and weekly limits, any model-specific weekly limits (Opus, Sonnet, Fable), Extra Usage spend when it's turned on, and today's cost and tokens from your local session logs. Pay-as-you-go API accounts get a cost card instead of quota bars. The badge names your plan: PRO, MAX, ULTRA (the plan that used to be Max 20x), TEAM or ENTERPRISE.

## Setup

1. Install [Claude Code](https://claude.ai/code) and run `claude` once in a terminal to sign in (`claude login`).
2. Settings → Providers → Claude: turn it on (it is on by default).
3. Optional: in the same pane, **Claude Configuration → Data fetching method** picks CLI or API.

## Data sources

| Mode | Needs | Pick it when |
|---|---|---|
| CLI (default) | `claude` on your login shell's `PATH` | Almost always; works with any sign-in method |
| API | OAuth credentials from `claude login` (Keychain or `~/.claude/.credentials.json`) | CLI mode is slow, prompts, or can't see your subscription |
| Gateway | An [ay-gateway](https://github.com/tanguc/ay-gateway) that holds the login, and its client key | The gateway already keeps your Claude logins signed in: AyBar then needs no login of its own |

Each mode falls back to the other when it fails. In API mode, **CLI fallback** (on by default) controls whether `claude /usage` runs when the API can't answer; turn it off if running the CLI causes prompts (e.g. SSH key prompts) and you'd rather see the error. A rate-limit error never triggers the fallback, because the CLI hits the same backend.

## Through the gateway

The **Gateway** mode reads a login's limits from the gateway's `/v1/claude/usage` with the gateway's own login, so the gateway is the only one renewing the token and AyBar never asks you to sign in again while the gateway answers. The login is named by the sha256 of its gateway auth file name (the `gatewayAuth` value it already keeps for its usage history), never by email. The plan badge comes from the profile the gateway adds. It uses the same **ay-gateway** address and **gateway key file** as the API credits below.

When the gateway is down, refuses, or doesn't hold the login (a login with no `gatewayAuth`, or one held by another gateway), the refresh falls back to the **API** mode with AyBar's own login. A rate limit falls back to nothing.

## API credits

A Max, Ultra or Team plan pays a monthly API credit into the Claude Console organization it's linked to. When you run a [ay-gateway](https://github.com/tanguc/ay-gateway) gateway with its `claude-console` accounts set up, a login can show that credit next to its limits: an **API credits** card with what's left, of how much, and when it expires, as the Console itself reports it. Nothing is estimated.

Give the login its **Claude Console account**: the `name` of its `claude-console` entry in the gateway's config. The gateway address (**ay-gateway**, default `http://127.0.0.1:8317`) and the **gateway key file** (a JSON file with the gateway's client key at `$.api_key`, default `~/.config/aybar/gateway.json`) are shared by every login. A login with no Console account makes no request and shows no card, and a failed read leaves the rest of its page as it was. The card is refreshed with the login, at most every 5 minutes.

## CLI location

If AyBar can't find the `claude` program, or finds a different one than you use, set **Settings → Providers → Claude → Configuration → CLI location**. Use **Choose…** to pick the program, or type its full path and press Return. The change takes effect immediately, for every account and for Add Account's sign-in. **Reset** goes back to finding `claude` on its own.

A shell alias or function (`alias c=…`) can't be used: AyBar starts a program, not a shell. Run `which c` (or `type c`) in a terminal to see what the alias runs, and choose that. An alias that only points `claude` at another config folder is a second account, not a different program: add that folder in **Accounts → Add Account**.

## Permissions

- **Keychain.** On macOS, `claude login` stores its token only in the Keychain item `Claude Code-credentials`. API mode reads it through Apple's `/usr/bin/security` tool, so it normally doesn't show a Keychain prompt. When AyBar refreshes an expired token it writes the new one back to the same place.
- **Folder trust.** CLI mode runs `claude` in `~/Library/Application Support/AyBar/Probe`. If Claude Code asks whether you trust that folder, AyBar answers the prompt, and if that fails it marks the folder as trusted in `~/.claude.json` (or `$CLAUDE_CONFIG_DIR/.claude.json`) and tries again.

## Gotchas

- **One session named "AyBar Probe".** The CLI data source reuses a single Claude session instead of creating a new empty one on every refresh, so `~/.claude/projects` and the `/resume` picker stay clean. If you delete that session, the next refresh simply recreates it.
- **`claude setup-token` alone isn't enough.** The `CLAUDE_CODE_OAUTH_TOKEN` it creates can only be used for inference and can't read quota. AyBar uses a full `claude login` credential when one exists, and removes that variable when it runs the CLI.
- **Slow SessionStart hooks can make Claude look unavailable.** AyBar runs `claude /usage` and waits up to 20 seconds for the Usage screen. It opens only after Claude Code has finished its own startup, so hooks that take longer than that (or a very busy machine) make the CLI time out even though you're working in Claude fine. AyBar then falls back to the usage API, so you only see "Claude Unavailable" if that fails too. Run `claude` in a terminal and watch for `(running SessionStart hooks… N/M)`; if that counter is still climbing after ~15 seconds, that is the cause. Speeding up or trimming those hooks fixes it, and the API data source skips the CLI entirely.
- **API mode refreshes at most every 15 minutes.** Anthropic throttles its usage endpoint hard (after a 429 it can refuse requests for up to an hour), so results are cached for 15 minutes and background refresh can't go faster than that. After a 429, AyBar waits for the `Retry-After` time (5 minutes if none is given) and shows "Rate limited. Retrying …".
- **"Claude usage data did not finish loading".** `/usage` shows a loading placeholder before its quota bars arrive. If it never gets past that, the usage endpoint is probably rate limited. Wait a moment, or switch modes.
- **"Per-model breakdown unavailable (rate limited …)" on `/usage`** throttles only the breakdown under the contributing-usage heading ("What's contributing to your usage?" in Claude Code 2.1.316, "What's contributing to your limits usage?" in 2.1.289). AyBar still shows the bars above it. "Rate limited - too many requests" from the CLI means the bars themselves didn't load, or the CLI reported a rate limit outside that section; AyBar then tries the usage API.
- **Max or Pro billed through Apple showing "The Claude CLI did not see this account's subscription".** On some subscriptions `/usage` reports API billing instead of a plan — either the cost panel on its own, or "only available for subscription plans". AyBar sees from `~/.claude.json` that you have a subscription, so it tries the API rather than showing $0.00. If the API also fails, run `claude login` again or switch to API mode.
- **"Authentication required" when you're already signed in** usually means the Keychain read failed. The log records the `security` exit status. See [troubleshooting](../../troubleshooting.md).
- **Account email and organization come from `~/.claude.json`**, because Claude CLI v2.1.79+ no longer shows them on the Usage tab.
- **More than one Claude login?** Use **Accounts → Add Account** in the provider settings to sign in with your browser or choose a `CLAUDE_CONFIG_DIR` folder. See [multiple accounts](../../features/providers/multi-account/README.md). Each account shows its own today's cost and 30-day chart, read from its own folder's logs; guest passes stay with your usual login.
- **Daily cost and token cards** read `~/.claude/projects/*/*.jsonl`. They're only calculated when the popover is open, not during background refreshes.
- **Claude Desktop's tokens** appear as their own **Claude Desktop · Token Usage** card on your usual login, read from Desktop's app-data folder: `~/Library/Application Support/Claude/buddy-tokens.json` on macOS, `%APPDATA%\Claude\buddy-tokens.json` on Windows (or `~/AppData/Roaming/Claude/buddy-tokens.json` if `APPDATA` is empty or unset). It counts Desktop on this computer only, shows no cost, and doesn't change your limits or the menu bar. Your session and weekly limits still need Claude Code: without it, Claude says so in a card with a *Set up Claude Code* button, with the Desktop card below it.
- **No session bar on Ultra.** A verified Ultra account has no 5-hour limit, so Claude shows only the weekly and model limits, and so does AyBar. An Ultra account Anthropic hasn't verified yet still has a temporary session limit, and AyBar shows it.
- **Share Claude Code** (guest passes) only appears for Max and Ultra accounts.
- **Claude API Budget** in the same pane only applies to pay-as-you-go API accounts, not to Max or Pro Extra Usage.

## See also

[design.md](design.md) · [troubleshooting](../../troubleshooting.md) · [Notch](../../features/activity/notch/README.md)
