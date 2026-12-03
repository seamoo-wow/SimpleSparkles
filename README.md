# Simple Sparkles

Simple Sparkles is based on **Simple Loot Sparkles** by DharanEmpire, which restores the classic loot sparkles and keeps them enabled across graphics changes. Simple Sparkles keeps that loot sparkle behaviour and adds gold sparkles on gathering and skinning targets:

- **Herbs**, **ore veins** and **skinnable corpses**: seven gold glints on each node or corpse.
- **Loot / quest items**: the built-in loot sparkle stays visible, as in Simple Loot Sparkles.

The soft-target icon feature has been removed. No libraries, no node database, no custom artwork.

## Use

- `/ss` toggles everything on/off (`/sns` still works).
- `/ss debug` prints what the addon sees.
- Options > AddOns > **Simple Sparkles** has checkboxes for loot sparkles, herbs, ore and skinning.

## Notes

- Disable the old `SimpleLootSparkles`, `Forever Loot Sparkles - Herbs & Ores` and `NodeSight Sparkles` addons; their work is built in here. The addon will warn at login if it detects them.
- Settings from the old `SimpleNodeSparkles` / `SimpleSparklesAndIcons` names are carried over automatically.
- All CVars it changes are saved and restored when you switch it off or log out. No CVars are written during combat.
- Graphics preset changes are re-applied automatically after a short delay.

## Credits

- Based on Simple Loot Sparkles by DharanEmpire.
