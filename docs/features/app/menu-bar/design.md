---
description: QuotaBar's compact menu bar readout, tooltip and refresh ownership.
---

# Compact menu bar

| Piece | Owns |
|---|---|
| `QuotaMonitor.compactMenuBarCells` | One cell per configured slot, in order. Each cell holds an optional quota readout and a tooltip line. Badge suggestions use the resolved login’s profile folder name, email domain, or account label. |
| `MenuBarCompactCell` | Whole percentages remaining, dropping fractional digits. Balances use up to two decimal places. Tooltip details keep the precise percentage or formatted currency, account, stale indication and reset time. The cells assign badges only within groups of two or more visible readings for the same provider. A one-character slot override takes precedence. Otherwise `gmail` and `utm` suggest `g` and `u`, and other metadata suggests its first letter. A missing or shared suggestion uses the visible slot’s position within that provider. |
| `StatusItemLabelDriver` | The tooltip keeps all slots and applies account masking. The status image and its accessible readout use the values with readings, or one QB when none have readings. |
| `StatusBarCompactCellRenderer` | One line at 14 pt in bold tabular figures, with a 9 pt gap and provider colours matched to the menu bar's appearance. An 8.5 pt semibold grey subscript sits 1.5 pt after the value. |
| `JSONSettingsRepository` and `RefreshInterval` | Unset compact cadence is 180 seconds. Stored choices still take precedence. The picker offers Off, 1, 3, 5, 10 and 15 minutes. |

[Appearance mockup](../../../../design-concept/menu-bar/compact-labels.html)
