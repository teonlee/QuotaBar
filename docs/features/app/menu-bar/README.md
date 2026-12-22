---
description: Show quota percentage and reset countdown for up to three providers right in the menu bar, one or two windows each, single-line or stacked. Use when choosing what the menu bar label shows.
---

# Menu Bar

The menu bar item can show a live readout for up to three providers, so you can check a quota without opening the popover. With the readout off, it shows a status icon tinted by the selected provider's overall status.

Apple calls an app's item on the right of the menu bar a **menu bar extra** (in AppKit code, an `NSStatusItem`). What AyBar draws in it is its **label**: one readout per selected provider, like `5h 81% · 2:58 | Fable 100% · 16:58`.

## Compact six-account layout in the local build

In QuotaBar, open Settings → General → **Setup Wizard…** to choose the slots for a single row of bold, colour-coded numbers. Each slot has a label for the tooltip, a provider, and an optional account. Automatic slots follow the login order and skip logins already claimed.

The row shows whole percentages remaining, with fractional digits dropped, and balances with up to two decimal places. Slots without a reading stay hidden. If every slot is empty, the item shows **QB**.

Claude uses orange, Codex uses mint, Grok uses sky blue, and DeepSeek uses lavender. The numbers use darker shades on a light menu bar. Hover for a line per slot, including hidden slots, with the provider, account, exact reading and reset time when available. Stale readings are marked in the tooltip. **Hide account email** also applies to this tooltip.

When two or more readings from the same provider are visible, a tiny badge distinguishes their accounts. The app uses the profile folder, email domain, or account label to suggest a letter. For example, a Gmail account gets \`g\` and a profile with UTM in its name gets \`u\`. If a letter is missing or shared, the badge uses the slot’s position among the provider’s visible readings.

The slots come from `app.menuBarCompactSlots` in `~/.aybar/settings.json`. Each entry has a `label`, `providerId`, and optional `account`. An account name or email matches case-insensitively. An entry without an account takes the next unclaimed login for that provider. An empty array restores the Menu Bar settings described below. Quit AyBar before editing the file and relaunch it afterward.

With compact slots on, an account you add or sign into gets its own slot at the end once it is signed in and shows a real quota. An account that needs setup, isn't signed in, or shows *Usage unknown* doesn't get a slot. Your slots are never moved, renamed or removed. When you remove a slot with **Remove** in the setup wizard, that account is saved in `app.menuBarDismissedSlots` (`<providerId>|<login id or email>`) and isn't added back. Turning compact slots off doesn't count as removing them. Deleting an account removes its slots and its entry in that list.

## Quick start

1. Settings → **Menu Bar**.
2. Turn on **Show Percentage in Menu Bar**, **Show Duration in Menu Bar**, or both.
3. Under **Providers**, pick up to three (`n / 3 selected`). Each one then gets its own card below.
4. In each provider's card, pick the **Quota** to show and, if you like, a **Secondary Quota**.

The Providers card only appears once percentage or duration is on. Only providers enabled under Settings → Providers are offered.

## What the label shows

| Setting | Label |
|---|---|
| Both off | Status icon only (bar chart, triangle when critical), no numbers |
| Percentage | `62%` |
| Duration | `4:40` |
| Both | `62% · 4:40` |
| With a secondary quota | `5h 62% · 4:40 \| 7d 34% · 2d` |

- **Quota Display** (top of the pane) picks what the percentage means: remaining or used. The third, gauge-icon choice is Pace: popover cards show "Running hot" / "On track" / "Room to spare", and the menu bar shows the remaining percentage.
- With two windows, each one starts with a short name: `5h` for a session window, `7d` for a weekly one, or the quota's own name (`Fable`, `Opus`) — see [Name your own label](#name-your-own-label). The label takes the worse of the two statuses, and **Stack in Menu Bar** draws them as two smaller lines with their own colors. Stacked text comes in Small, Medium or Large.
- With more than one provider, each readout starts with that provider's logo, separated by `|`. Hover the item to see a tooltip with the provider names.
- With a single provider and a single account there's nothing to tell apart, so by default the readout has no logo, only the numbers. Turn on **Show Provider Logo** (Settings → Menu Bar) to start it with the logo anyway. A logo always appears with a second provider, or when the provider has several enabled accounts (with the account's short name when **Show Names for Multiple Accounts** is on). [Native menu bar icons](#native-menu-bar-icons) changes which logo is drawn, not whether one is.
- **Show Names for Multiple Accounts** shows short account names beside provider icons when the same provider has more than one enabled account. Turn it off to hide those names and save space. Single accounts never show an account name, regardless of this setting. The hover tooltip shows provider names and quota information; it does not identify a single account.
- The color of each readout follows its quota status; see [status colors](../../quota/status-colors/README.md).

## Name your own label

The readout is built from your choices, so "your own label" is two things: which quotas it shows, and what they're called.

**What it shows** — Settings → **Menu Bar**: turn on percentage and/or duration, pick up to three providers, and give each a **Quota** and an optional **Secondary Quota**. For example, Claude's 5-hour window plus its Fable weekly window gives `5h 81% · 2:58 | Fable 100% · 16:58`.

**What each window is called** comes from the quota's kind, the same for every provider:

| Quota kind | Shown as |
|---|---|
| session | `5h` |
| weekly | `7d` |
| a model's quota | its name, capitalised (`Fable`, `Opus`) |
| any other time limit | its name |

A few built-in providers give a window a clearer name of their own (Antigravity shows `Gemini` / `Gemini Weekly` instead of `5h` / `7d`).

**For a provider you add yourself**, the names come from how its quotas are declared, so keep them short — the menu bar has little room:

- **Add Provider** (a JSON definition): each quota's `type` (`session`, `weekly`, `model`, `time`) and, for `model` and `time`, its `name`.
- **An extension**: each quota's `type` — `session`, `weekly`, `model:<name>`, or any other text, which becomes its own time-limited quota ([manifest](../../providers/extensions/manifest.md)).

The colour follows each quota's status; the label as a whole takes the worse of its two windows.

## Under the Pop theme

With the [Pop theme](../themes/README.md), each provider's readout is drawn as a **candy chip**: a pill in its status colour (mint, butter, coral) with an ink outline and ink text, readable on a light or a dark menu bar. Chips stand on their own, so there's no `|` between providers. A stacked (two-line) readout has no room for a chip and stays as text.

## Native menu bar icons

Settings → **Appearance** → **Native menu bar icons** replaces colored provider tiles with monochrome marks for every account in the menu bar. It is off by default. The marks switch between dark and light ink using the menu bar's actual appearance, including when the wallpaper gives the bar a different appearance from the app's theme.

Quota/status colors, account labels, and the popover's provider artwork keep their current appearance. Providers without a prepared logo mask, including custom providers and extensions, use their configured SF Symbol in the same monochrome ink.

![Native provider icons and two-account readouts on light and dark backgrounds](native-icons.png)

*Examples rendered with the menu bar drawing code at 16 pt, using sample quotas; these are not screenshots of the macOS menu bar.*

### Maintaining icon artwork

The renderer looks for `<iconAssetName>MenuBar` in the asset catalog, then falls back to the provider's existing SF Symbol. This also covers added account IDs through the shared visual identity lookup; no provider-specific rendering code is needed.

Masks remove colored tile backgrounds and preserve the mark's transparent holes. Marking a full-color tile as a template would produce a solid square. The prepared assets are generated by [`scripts/generate-menu-bar-icons.py`](../../../../scripts/generate-menu-bar-icons.py) from existing artwork, with a small-size Copilot vector from GitHub Primer Octicons (license included). Regenerate with Pillow installed and inspect the results in both appearances when updating a source. OpenCode's two-tone window uses a prepared outline. Runtime rendering performs no foreground detection.

The final status item image includes colored quota text, so it remains non-template. The renderer tints just the prepared mark before compositing, using the status button's appearance already observed by `StatusItemLabelDriver`. Setting and appearance changes invalidate the rendered content immediately.

## Countdown format

The duration is the time until the quota window resets:

| Time left | Shown as |
|---|---|
| A day or more | `2d` |
| 1 to 24 hours | `4:40` (hours:minutes) |
| 1 to 59 minutes | `45m` |
| Under a minute | `soon` |
| Unknown | `—` |

While a duration is shown the countdown refreshes itself, and in the `H:MM` range the colon pulses so you can see it's live. Label redraws are coalesced to at most one per second, so the pulse beats at 1 Hz — a limit that keeps a stream of tiny updates from overwhelming the system's status-item service ([#281](https://github.com/tanguc/aybar/issues/281)). The design is in [countdown-colon.md](countdown-colon.md).

## Several providers

- The first provider you select is the primary one. You can't deselect the last one, and a fourth can't be added until you remove one.
- Each provider keeps its own quota, secondary quota and stacking choice. Removing a provider from the menu bar doesn't clear them; select it again and they come back.
- A selected provider that you turn off under Settings → Providers stays selected but drops out of the label. Its card says "Enable this provider in Providers to show its usage."
- A provider that's selected but has no data yet shows `—`. Its card says "Waiting for quota data… Your choices are saved."
- If the saved quota disappears from a provider (a plan change, a renamed window), the card says "The saved quota is unavailable. Choose another quota below."

## Gotchas

- **Compact slots refresh every three minutes by default**, including on battery while the display is awake, subject to provider refresh limits. QuotaBar uses your saved cadence when you choose one. With Settings → **Sync & Alerts** → Refresh Interval set to Off, the numbers update only when you open the popover. QuotaBar refreshes all enabled providers and any provider pinned to a compact slot. To wait less only while a quota is being used, turn on [Refresh faster while a quota moves](../../monitoring/adaptive-refresh/README.md).
- The countdown ticks between refreshes, but the percentage only changes when a refresh arrives.
- With **Warn when a quota will run out before it resets** on (Settings → General), a quota turns warning when, at its pace, it runs out before it refills, not at the fixed 50%. See [Status colors](../../quota/status-colors/README.md).
- While a Claude Code session is working, a terminal glyph appears in front of the readout. It needs [session hooks](../../activity/session-hooks/README.md).

## See also

[countdown-colon.md](countdown-colon.md) · [status colors](../../quota/status-colors/README.md) · [themes](../themes/README.md) · [Touch Bar](../../alerting/touch-bar/README.md) · [notch](../../activity/notch/README.md)
