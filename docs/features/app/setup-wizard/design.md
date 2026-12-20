# Setup Wizard

A first-time QuotaBar user enables providers, uses their existing connection and account controls, then chooses which logins to pin to the menu bar. Settings → General opens the same window on demand.

| Owner | Rule |
|---|---|
| JSONSettingsRepository | At launch, offer setup if settings did not exist or setup is explicitly unfinished and no providers or slots were configured. A legacy file without a completion flag suppresses the window. A new installation starts with no providers selected and no slots. |
| Setup Wizard | Uses the existing provider settings pane. Slot edits are a draft until Finish. Finish persists the slots and completion flag and enables background refresh on first setup. |
| Compact menu bar | Each slot specifies a label, a provider, and an optional login. Named slots claim their logins first. Automatic slots take the next unclaimed login. |
| Status item driver | Polls every enabled provider and each provider pinned to the compact menu bar, starting immediately when background refresh is enabled. Compact mode defaults to background refresh when the setting is absent. Paused logins remain out of the refresh. |
| Status export | Reads the same watched logins and includes the first visible quota's remaining percentage when available. |

```text
Launch → settings at entry → Setup Wizard → existing Providers controls
                                          → slot editor → settings → status item and refresh
```

macOS registers the new bundle independently for Launch at Login. The General pane reflects the new registration and can enable it again. The app keeps the settings, credential store, and extension directory under `~/.aybar`.
