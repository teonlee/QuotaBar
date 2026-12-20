---
description: Drive AyBar from Raycast, Alfred, Shortcuts, BetterTouchTool or a terminal with aybar://open, aybar://refresh, aybar://settings, aybar://use and aybar://show-anyway. Use when scripting AyBar.
---

# URL Schemes

AyBar registers the `aybar://` URL scheme, so anything that can open a URL can trigger it.

| URL | Does | From a terminal |
|---|---|---|
| `aybar://open` | Opens the popover and brings AyBar to the front | `open aybar://open` |
| `aybar://refresh` | Refreshes every enabled provider now | `open aybar://refresh` |
| `aybar://settings` | Opens the Settings window | `open aybar://settings` |
| `aybar://use?provider=<id>&account=<name>` | New terminal sessions of that provider start on that login ([In use](../../in-use/README.md)). `account` is its name, its email or `default` | `open "aybar://use?provider=claude&account=work"` |
| `aybar://show-anyway?provider=<id>` | Draws a resting provider as usual until it has room again, the button in its notification ([Rest when empty](../../monitoring/rest-when-empty/README.md)) | `open "aybar://show-anyway?provider=claude"` |

There are no other actions, and only `use` and `show-anyway` take parameters: exactly the documented ones, each once. Anything else, such as `aybar://foo`, `aybar://open/` or `aybar://refresh?now=1`, is ignored and logged as "Received unhandled URL" in the [log](../../../troubleshooting.md).

## Examples

- **Raycast / Alfred**: add a quicklink or web search pointing at `aybar://refresh`.
- **Shortcuts**: an *Open URLs* action with `aybar://open`.
- **BetterTouchTool / MTMR**: set a widget's tap action to `aybar://open`. The [Touch Bar](../../alerting/touch-bar/README.md) guide has full widget configs.
- **Shell or cron**: `open aybar://refresh`.

## Gotchas

- `aybar://open` only opens the popover. It doesn't toggle it, so running it again while the popover is open doesn't close it.
- AyBar must be installed where macOS can find it (normally `/Applications`). If the URL opens nothing, launch AyBar once by hand so macOS registers the scheme.
- The action can also be given as a path: `aybar:///refresh` works the same as `aybar://refresh`.
- Links from before the rename, `tosun-bar://…`, still work for one release. Switch scripts and quicklinks to `aybar://`.
- `refresh` is a full refresh, the same as opening the popover: it covers every enabled provider, not only the menu bar ones, and includes the daily usage cards.

## See also

[Touch Bar](../../alerting/touch-bar/README.md) · [menu bar](../menu-bar/README.md) · [troubleshooting](../../../troubleshooting.md)
