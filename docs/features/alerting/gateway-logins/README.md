---
description: The red dot and the dropdown card that tell you an ay-gateway login is broken, read from the login watcher's status file. Use when the dot shows, never shows, or the card says the watcher is not reporting.
---

# Gateway logins

An ay-gateway login can break without anything in AyBar going red: a
refresh token is revoked, an account is signed out, the gateway answers
`503 auth_unavailable`. A separate login watcher checks every login every few
minutes and writes what it found to:

```
~/Library/Application Support/ay-watch/status.json
```

AyBar reads that file every 30 seconds. It never calls the gateway or the
providers for this, and never reads the Keychain.

## What you see

- **A red dot** after the menu bar readout while any login is `failing`,
  `dead` or `error`. The tooltip names the broken logins.
- **A red card** at the top of the dropdown, one row per broken login: its
  name, the reason, since what time, and the command that fixes it with a copy
  button.
- **A grey line**, *Login watch not reporting since …*, when the file is more
  than 20 minutes old. The watcher has stopped, so nothing is marked broken
  until it writes again.
- **Nothing** when every login is fine, or when there is no file at all.

With **Hide account email** on, email addresses in login names and reasons
are masked, in the dropdown and in the tooltip.

## Gotchas

- **The dot stays after a fix**: the file only changes at the watcher's next
  check, a few minutes later.
- **Never anything**: the file is missing. AyBar stays silent on purpose;
  start the watcher.
