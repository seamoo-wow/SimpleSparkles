# Simple Sparkles

One small addon that replaces two:

- **SimpleLootSparkles** — keeps the built-in loot/quest-item sparkle visible.
- **SimpleNodeSparkles** — seven gold glints on herbs, ore veins and skinnable corpses.

The soft-target icon feature has been removed. No libraries, no node database, no custom artwork.

## Use

- `/ss` toggles everything on/off (`/sns` still works).
- `/ss debug` prints what the addon sees.
- Options → AddOns → **Simple Sparkles** has checkboxes for loot sparkles, herbs, ore and skinning.

## Notes

- Disable the old `SimpleLootSparkles`, `Forever Loot Sparkles - Herbs & Ores` and `NodeSight Sparkles` addons; their work is built in here. The addon will warn at login if it detects them.
- Settings from the old `SimpleNodeSparkles` / `SimpleSparklesAndIcons` names are carried over automatically.
- All CVars it changes are saved and restored when you switch it off or log out. No CVars are written during combat.
- Graphics preset changes are re-applied automatically after a short delay.
