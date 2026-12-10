# sUIte (addon) — v0.1.0, untested

The in-game half of sUIte Designer. It reads exported layout folders and builds the frames.

## Install

1. Copy **`sUIte`** into `World of Warcraft/<your WoW Forever folder>/Interface/AddOns/`.
2. Copy a layout folder (to start with, **`sUIte_Presets`**) into the same place.
3. Start the game (restart it fully if you only just added the files).

## Presets

`sUIte_Presets` holds three ready-made looks. Only one look is shown at a time.

| # | Look | What it is |
|---|---|---|
| 1 | **Lightning** | Health bars that step up like a lightning bolt `_____/-----/‾‾‾‾‾`. The player's rises to the right, the target's is mirrored. |
| 2 | **Classic** | Slanted panels with straight bars. |
| 3 | **Minimal** | Small flat bars with no pictures. It also works if SVG drawing fails. |

All three have an XP bar that shows a percentage, like `27.4%`. Type `/suite layouts` to choose a look in a window, or `/suite list 2` / `/suite list classic` in chat. Switching happens right away, without a reload (not in combat). Folders exported from sUIte Designer (`sUIte_Layout_<Name>`) show up in the same list after a game restart. A layout file can hold several looks if each has its own `id`. Every look remembers its own frame positions.

## Commands

| Command | What it does |
|---|---|
| `/suite` | Help |
| `/suite unlock` / `/suite lock` | Drag frames around / stop |
| `/suite reset` | Put everything back where it was designed |
| `/suite layouts` | Open a window listing every layout (presets and your exports). Click one to use it right away |
| `/suite list` / `/suite list <number or name>` | The same in chat |
| `/suite blizzard` | Hide or show the Blizzard frames a layout replaces, right away |
| `/suite debug` | Extra chat messages |

## Files

- `Core.lua`: the global `sUIte.RegisterLayout` API, start-up, scaling, saved positions and slash commands.
- `Bindings.lua`: live values (health, power, XP, name, level). It is safe with WoW Forever's *secret values*.
- `Render.lua`: builds parents and layers (SVG shapes, bars, text) and handles unlock/move.
- `Picker.lua`: the `/suite layouts` window.
- `EXPORT_FORMAT.md`: the file format the designer must export.

## How shaped bars work

A bar is a normal `StatusBar` with an invisible fill texture. A clipping frame is anchored to that texture, and the full SVG bar shape sits inside the clipping frame. As the game fills the StatusBar, the clip window grows and reveals more of the shape. The addon never does math on health, so this keeps working when values are secret (in combat or PvP).

## First things to test in game

1. Does `SetSVG` load the example SVGs (gradients, strokes, opacity)?
2. Do the bars fill correctly in all four directions (the target bars fill `LEFT`)?
3. Does the bar look right at 0 % and at 100 %?
4. Does `unit.health.percent` show sensible numbers in and out of combat?
5. Left-click a frame to target, right-click for the menu. `/suite unlock`, drag, `/suite lock`, then `/reload`. Does the position stick?
