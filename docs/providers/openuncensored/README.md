---
description: Show your OpenUncensored prepaid credit in dollars, using an OpenUncensored API key from an environment variable, a key file or the Keychain. Use when setting up OpenUncensored or when the connection test fails.
---

# OpenUncensored

Shows the [OpenUncensored](https://openuncensored.com) prepaid credit you can still spend, as a dollar balance ("Credits"), with your total balance and the usage not yet charged next to it. OpenUncensored bills per token from prepaid credit, so there is no quota window or reset time, only the balance.

## Setup

1. Create an API key in your OpenUncensored account.
2. Settings → Providers → OpenUncensored → turn it on. It is **off by default**.
3. Give AyBar the key in one of three ways, checked in this order:
   - **Environment variable:** the one named in **Environment variable** (default `OPENUNCENSORED_API_KEY`).
   - **Key file:** the JSON file named in **Key file** (default `~/.config/aybar/openuncensored.json`), with the key at `$.api_key`: `{"api_key": "..."}`. Keep it readable by you only (`chmod 600`).
   - **API key:** paste the key into **API key** and press **Save**. It is stored in the macOS Keychain.
4. Check it with **Test Connection** in **OpenUncensored Configuration**.
5. A second OpenUncensored account: **Accounts → Add Account** asks for that account's own API key.

## What it shows

- **Credits:** the credit left, in dollars: your balance minus the usage not yet charged. This is the number that answers "can I still make requests".
- **Balance:** the balance before that usage is taken off.
- **Pending usage:** the usage not yet charged, in dollars.
- **Daily usage and cost:** today's tokens, from the gateway's usage file (`~/.local/share/llm-archive/usage/*.jsonl`) for requests sent to `api.openuncensored.com`. OpenUncensored's API has no usage history, so only requests that go through the gateway are counted.

## Permissions

- The key is sent only to `api.openuncensored.com`.
- An added account uses only its own saved key, never the environment variable or the key file.

## Gotchas

- **The balance never changes the status color.** There is no total to measure it against, so the card always counts as healthy and no low-balance notification fires. Keep an eye on the number itself.
- **"Authentication required"** means OpenUncensored answered 401 or 403, or no key was found. Check the key and where you put it.
- **The environment variable must be in AyBar's environment**, not only your shell profile. A variable exported in `~/.zshrc` isn't seen when the app starts from Finder or at login. Use the key file or paste the key instead.
- **Pending usage can dip and come back.** The credit left is a little below your balance while requests are still being charged.

## See also

[design.md](design.md) · [troubleshooting](../../troubleshooting.md) · [OpenUncensored credits](https://openuncensored.com/credits)
