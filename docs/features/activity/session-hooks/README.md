---
description: Let Claude Code push live session events to AyBar through hooks, for Started/Finished notifications, the session indicator in the popover and menu bar, and the notch. Use when turning on session tracking or when it stays silent.
---

# Session Hooks

AyBar can follow your Claude Code sessions as they happen. It adds hooks to Claude Code that POST each session event to a small server AyBar runs on your Mac.

What you get:

- **Notifications**: "Claude Code Started: Session started in *project*" when a session starts, and "Claude Code Finished: *project* — Completed 3 tasks in 12m" (or "Session ended after 12m") when it ends. Once the session has a title, it follows the project: *aybar · Fix the login redirect*.
- **Popover**: a session card at the top with the state (Working, Agents working, In background, Needs you, Done, Ended — the [notch](../notch/README.md)'s words), subagent activity and completed tasks. With several sessions running, the one card keeps a line of coloured squares and a count (*1 needs you · 2 working · 5 done*), a row for each session that isn't Done, the one that most needs you first, and the Done ones behind ▾, one row per repo with when it finished.
- **Work left running**: when Claude ends its turn with a shell, an agent or another task still running in the background, the session isn't Done: it shows **In background** with what runs (*1 shell*, *2 agents*, *3 tasks*), counts as working, and becomes Done when the turn Claude takes after that work finishes ends with nothing running. It needs a Claude Code whose `Stop` hook lists `background_tasks`; an older one shows Done, as before.
- **Session titles**: each session's row has its title on a second line, so two terminals in one repo are told apart: the name you gave it with `/rename`, else the title Claude Code wrote for it. A session that hasn't had a prompt yet has neither and keeps one line. A Done row folding several sessions (*aybar ×3*) shows none.
- **Jump to a session**: click a session in the card, or press its number (**1**–**9**, **0** for the tenth; the small number before each row), and its terminal comes to the front on the tab that runs it. iTerm2 shows the session's tab (and its tmux pane, when it runs in tmux), Ghostty the terminal open in the session's folder; Terminal, Warp and WezTerm come forward as they are. A session in another terminal (an IDE's, kitty, Alacritty) has no number and isn't clickable. A folded Done row (*aybar ×3*) brings forward the one that finished last. The [notch](../notch/README.md)'s panel does the same on click. **⌘1**–**⌘9** still pick providers.
- **Menu bar**: a terminal glyph in front of the readout while Claude is working or subagents are running. With several sessions it follows the one that most needs you: Needs you first, then Agents working, then Working, then In background, then Done.
- **Notch**: the session activity described in [notch](../notch/README.md).

## Quick start

1. Settings → **Hooks** → turn on **Claude Code Hooks**.
2. The pane should then say "Hooks installed in ~/.claude/settings.json".
3. Start a new Claude Code session. Sessions that were already running when you turned hooks on pick them up only after they restart.
4. Allow notifications for AyBar if macOS asks. Without permission you still get the popover, menu bar and notch.

Turning the switch off removes AyBar's hooks and stops the server.

## How it works

- **Hooks**: turning it on adds a hook for `SessionStart`, `SessionEnd`, `UserPromptSubmit`, `Stop`, `StopFailure`, `TaskCompleted`, `SubagentStart`, `SubagentStop`, and `PreToolUse` and `PostToolUse` (for `AskUserQuestion` only, so a question Claude asks shows **Needs you**) to `~/.claude/settings.json`. A permission prompt still shows **Working**: Claude Code says nothing when you answer one, so AyBar couldn't tell when it stops needing you. Hooks from other tools are kept. AyBar recognizes its own entries by the `__aybar_hook` marker in the command and only ever replaces or removes those. For one release it also recognizes `__tosun_bar_hook`, the marker from before the rename, so the first launch replaces an old hook instead of adding a second one.
- **The command**: each hook pipes Claude Code's event JSON to `curl -X POST http://localhost:<port>/hook` in the background, so it never slows Claude Code down. It adds an `X-AyBar-Pid` header with Claude Code's process ID (`CLAUDE_PID`), which is how AyBar notices a session whose process died, and `X-AyBar-Env-…` headers with what your terminal set in Claude Code's environment (`TERM_PROGRAM`, `LC_TERMINAL`, `ITERM_SESSION_ID`, `TMUX`, `TMUX_PANE`), which is how a click finds its terminal. If AyBar isn't running, the request fails silently. Sessions that AyBar spawned itself (quota polls) carry an `AYBAR_PROBE` marker in their environment, and the command exits before POSTing when it sees one — polling never fires session notifications.
- **Server and port**: AyBar listens on the loopback interface only, on port **19847**, and accepts only `POST /hook`. On start it writes the port to `~/.claude/aybar-hook-port`, which the hook reads (falling back to 19847), and deletes the file on stop.
- **Upgrades**: at launch, if hooks are installed, AyBar reinstalls them, so hook events added in newer versions register without toggling the switch.
- **Its own probe is ignored.** AyBar runs the Claude CLI to read your quota. Events from those probe sessions are dropped — AyBar marks the sessions it spawns (`AYBAR_PROBE`) and also filters the working directory ending in `AyBar/Probe` — so they never show up as sessions or notifications.

## Gotchas

- **The switch flips back off with an error**: AyBar won't overwrite a `~/.claude/settings.json` that isn't valid JSON. Fix the file, then turn the switch on again.
- **Port 19847 in use**: the server fails to start and the log records "Hook HTTP server failed". The `hook.port` key in `settings.json` is read but not used yet, so the port can't be changed. Free the port and restart AyBar.
- **A session that was killed lingers for up to 30 seconds**: a crash or a force-quit terminal sends no `SessionEnd`. The hook tells AyBar which Claude Code process it runs in, and every 30 seconds AyBar ends sessions whose process is gone. Hooks installed by an older AyBar don't send it; AyBar reinstalls them at launch, and sessions started after that are covered.
- **A session stuck on Working after the Mac slept**: a turn that ends in an error (the connection dropped during sleep) reports `StopFailure`, not `Stop`. AyBar listens to it since this version; hooks installed by an older AyBar are reinstalled at launch.
- **A new name waits for your next prompt**: `/rename` sends no hook event, so the card picks up the name at the session's next event, usually your next prompt.
- **A row has no number and does nothing on click**: the session hasn't said where it runs yet. Sessions started before this version say so at their next event (your next prompt, or the end of the turn). Sessions in an IDE (VS Code, Zed, JetBrains) aren't brought forward.
- **The terminal comes forward on the wrong tab**: the first click asks whether AyBar may control iTerm2 (or Ghostty). Declined, AyBar can only bring the app forward. Allow it in System Settings → Privacy & Security → Automation → AyBar. The App Store build can only bring the app forward. A tab you closed since brings iTerm2 forward as it is.
- **tmux in a terminal other than iTerm2: the row has no number**: inside tmux only iTerm2 still says which terminal it is, so AyBar can't bring another one forward and leaves the row unclickable.
- **tmux: the pane isn't selected**: AyBar looks for `tmux` in `/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin` and `/usr/bin`. Inside tmux, iTerm2's tab is the one the tmux server was started from.
- **Done after every reply is normal**: `Stop` fires at the end of each turn, and your next prompt makes the session Working again. A session that has just opened is Done too, until its first prompt.
- **Working after you interrupted a turn**: Claude Code fires no `Stop` when you interrupt with Esc or Ctrl-C, so the session stays Working until your next prompt.
- **Nothing arrives**: check that the pane says installed, that `~/.claude/aybar-hook-port` exists, and look for `[hooks]` lines in the [log](../../../troubleshooting.md).

## See also

[Notch](../notch/README.md) · [menu bar](../../app/menu-bar/README.md) · [troubleshooting](../../../troubleshooting.md) · [settings.md](../../../settings.md) for `hook.*`
