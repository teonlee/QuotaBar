---
description: OpenUncensored's definition, credits mapping, settings, key lookup and usage history. Use when changing its connection.
---

# OpenUncensored: design

`Modules/Providers/Resources/Providers/openuncensored.json` runs on the generic [engine](../../architecture/ENGINE_DESIGN.md); no Swift names OpenUncensored.

## Source

`GET https://api.openuncensored.com/v1/credits` with `Authorization: Bearer <key>` and `Accept: application/json` ([docs](https://openuncensored.com/docs)). The answer:

```json
{"object": "credits", "data": {"remaining_usd": 9.95, "balance_usd": 9.97, "pending_usage_usd": 0.02, "currency": "usd", "top_up_url": "https://openuncensored.com/credits"}}
```

- `remaining_usd`: what can still be spent (`balance_usd` − `pending_usage_usd`).
- `balance_usd`: the prepaid credit.
- `pending_usage_usd`: usage not yet charged.
- `currency`: always `usd`; the definition fixes USD.
- `top_up_url`: the credits page, which is the provider's dashboard link.

The endpoint is free and read-only. There is no usage-history or per-model spend endpoint and no subscription quota: credit is prepaid and billed per token. A refused key answers 401 or 403, which is *Authentication required*; a 429 is a rate limit; any other non-2xx is "HTTP error: N".

The API drops a request now and then: no answer, and the connection closes after 30 s (seen 2026-12-17, about 1 in 5 in bursts, while the next request answers in 0.1 s). The definition waits 8 s, and the engine asks a timed-out read once more, so a dropped request costs one retry instead of a *Couldn't connect*.

## Mapping

`remaining_usd` maps to `left: { money }` with **no ceiling**, so the card shows dollars and no percentage, and the balance never sets a status colour. `balance_usd` and `pending_usage_usd` are notes (`Balance`, `Pending usage`, unit `USD`, two decimals). The numbers are JSON numbers: the engine reads each from its shortest round-trip text, so `9.95` is exactly `9.95` (`NSNumber.stringValue` would give `9.949999999999999`). A response with no `remaining_usd` fails at the mapping step.

## As data

| Setting | Kind · scope | Kept at | Used as |
|---|---|---|---|
| `apiKey` | secret · account | vault `provider.openuncensored.apiKey` | `{"setting": "apiKey"}` |
| `authEnvVar` | text, default `OPENUNCENSORED_API_KEY` · provider | `openuncensored.authEnvVar` | `{"environment": "{{setting.authEnvVar}}"}` |
| `keyFile` | text, default `~/.config/aybar/openuncensored.json` · provider | `openuncensored.keyFile` | `{"jsonFile": {"path": "{{setting.keyFile}}", "token": "$.api_key"}}` |

The default login looks in the environment variable, then the key file, then its saved key. An added account's lookup keeps only the account-scope `apiKey` setting: the variable and the key file are this Mac's, so an added account can't read them.

## Usage history

The [gateway](../../../README.md#configuration) writes one line per request to its usage file. The definition's `usageHistory` keeps the lines whose `$.base_url` is `https://api.openuncensored.com/v1` (the gateway's provider for these requests is `openai-compatible-openuncensored`), not `auth_ref`: the gateway's id for an API key hashes the key, so a rotation would change it. The lines carry tokens but no cost, so only tokens are shown.
