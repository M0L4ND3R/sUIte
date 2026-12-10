# sUIte layout export format — version 1

This is the contract between **sUIte Designer's Export** and the **sUIte** addon. The designer writes this. The addon reads it.

## Why an addon folder and not one `.svg`

WoW Forever can *draw* SVG files (`Frame:CreateVectorGraphics()` → `:SetSVG(path)`), but addon Lua **cannot read a file's contents**. An addon only runs the `.lua` files listed in its `.toc`. An `.svg` alone can't tell the game which shape is the health bar, which unit it follows or which way it fills.

So an export is a **small addon folder**:

```
sUIte_<ProjectName>/
├── sUIte_<ProjectName>.toc   ← tells WoW this is an addon that needs sUIte
├── layout.lua                ← positions, parents/layers, bindings
└── svg/
    ├── <parent>_<layer>.svg  ← one SVG per visual layer / bar fill / bar background
    └── ...
```

The user copies this folder into `Interface/AddOns/` next to `sUIte/`. A brand-new file usually needs a full game restart; a changed one only needs `/reload` (to be verified on WoW Forever).

## The `.toc`

```
## Interface: 16001
## Title: sUIte Layout - <Project Name>
## Dependencies: sUIte

layout.lua
```

## `layout.lua`

```lua
sUIte.RegisterLayout((...), {          -- (...) = this folder's name; always write it like this
    format = 1,
    name   = "<Project Name>",
    design = { width = 1920, height = 1080 },
    parents = { <parent>, <parent>, ... },  -- drawn in this order (first = bottom)
})
```

Only one layout is shown at a time. The player picks it with `/suite preset`. One folder may call `RegisterLayout` several times (one file each) to ship several looks, but then every layout needs its own `id = "..."` field. An exporter that writes one layout per folder can leave `id` out.

### Coordinates

The coordinates are **design pixels**, the same as the designer canvas: `(0,0)` is the top-left of the 1920×1080 area and **y grows downwards**.
- The parent `x, y` is the top-left of the parent's bounding box on the design screen.
- The layer `x, y` is the top-left of the layer's box **relative to its parent**.
- `w, h` are sizes in design pixels.

The addon scales the whole 1920×1080 design to fit the game window, keeping its proportions.

### Parent

| Field | Type | Meaning |
|---|---|---|
| `id` | string | Unique within the layout. Used to remember where the player moved it. **Keep it stable between exports.** |
| `name` | string | Shown when unlocked (`/suite unlock`). |
| `type` | string | The designer's component type ("Player Frame", "Custom", …). Informational in v1. |
| `unit` | string | Optional. `player`, `target`, `focus`, `pet`, `targettarget`, `focustarget`, `party1`–`4`, `raid1`–`40`, `boss1`–`8`, `arena1`–`5`. This makes the parent clickable (left = target, right = menu) and hides it when the unit doesn't exist. |
| `click` | bool | `false` turns off clicking for a unit parent. |
| `replaces` | string or list | Global names of Blizzard frames to hide, for example `{ "PlayerFrame" }`. |
| `x, y, w, h` | numbers | Bounding box (see Coordinates). |
| `strata` | string | `BACKGROUND`, `LOW`, `MEDIUM` (default), `HIGH`, `DIALOG`. |
| `alpha` | number | 0–1. |
| `layers` | list | Its layers, **bottom first**. |

### Layer

All layers have `id`, `name`, `kind`, `x, y, w, h`, and optionally `alpha` and `hidden`.

**`kind = "shape"`**: a visual (the designer's *Vis Layer* / Region / Stroke).

| Field | Meaning |
|---|---|
| `svg` | Path inside the export folder, for example `"svg/player_bg.svg"`. |
| `color` | Fallback `#RRGGBB[AA]` box, used if there is no SVG or it can't load. |

**`kind = "bar"`**: a progress bar (the designer's *Use as progress bar* + Pathing).

| Field | Meaning |
|---|---|
| `bind` | What it tracks, for example `"unit.health"`. See Bindings. |
| `direction` | `RIGHT` (default), `LEFT`, `UP` or `DOWN`: the way the bar grows when filling. The exporter derives it from the Pathing start → end points, picking the main axis. |
| `svg` | The **full** bar shape. The addon reveals it from the start edge as the value grows. |
| `bg` | Optional SVG drawn behind, always fully visible (the empty bar). |
| `color`, `bgColor` | Fallbacks when there is no SVG. |
| `smooth` | `false` turns off animated filling. |

**`kind = "text"`**: text (the designer's *Element* boxes, or static text).

| Field | Meaning |
|---|---|
| `bind` | A value to show (see Bindings), **or** use `text`. |
| `text` | Static text. |
| `font` | `"Fonts\\FRIZQT__.TTF"`, or a path inside the export folder. |
| `size` | Font size in design pixels (default 14). |
| `outline` | `OUTLINE` (default), `THICKOUTLINE` or `NONE`. |
| `color` | `#RRGGBB[AA]`. |
| `justifyH` | `LEFT`, `CENTER` (default) or `RIGHT`. |
| `justifyV` | `TOP`, `MIDDLE` (default) or `BOTTOM`. |

### Bindings

The form is `"<unit>.<value>[.<format>]"`. `unit` means "the parent's unit".

| Value | Bar | Text formats |
|---|---|---|
| `health` | ✅ | *(none)* = `cur / max`, `percent`, `current`, `max`, `full` = `cur / max  (69%)` |
| `power` | ✅ | same as health |
| `xp` (player only) | ✅ | *(none)* = `cur / max`, `percent` (one decimal, e.g. `27.4%`), `full` = `cur / max  (27.4%)` |
| `name` | — | name |
| `level` | — | level (`??` for skull-level units) |

The designer's Element menu maps to these:

| Element | Binding |
|---|---|
| Element → Texts → Health Percent (layer "Health Percent") | text `unit.health.percent` |
| Element → Texts → Health Number (layer "Health Number") | text `unit.health` |
| Element → Bars → Player HP Bar (Action Layer "Health Bar") | bar `unit.health`; its parent becomes a Player Frame with `unit = "player"` |
| Element → Bars → XP Bar (Action Layer "XP Bar") | bar `player.xp` |

### SVG files

- Write **one SVG per layer**. `width`/`height` equal the layer's `w`/`h`, and `viewBox="0 0 w h"` is in layer-local coordinates.
- A bar's `svg` and `bg` must have the **same size** as the bar layer.
- Keep to basic SVG: `path` (M, L, H, V, C, Q, Z), `rect`, `circle`, `ellipse`, `linearGradient`, `radialGradient`, `fill`, `fill-opacity`, `stroke`, `stroke-width`. Avoid CSS, filters, `<text>` and external images. WoW Forever's SVG support has **not been tested** yet, so test these first.
- Designer path nodes map to SVG like this. Each segment from node *A* to node *B* becomes `C A.outgoing B.incoming B` (absolute coordinates). A straight node uses its own position for both handles. A closed Region ends with `Z`. A Stroke uses `fill="none"`.

### Not in format 1 (ignored if present)

Per-line **Stretch** modes, curved Pathing bars (filling along a curve), cast bars, auras and click actions other than target and menu are planned for format 2. An exporter may still write `stretch = {...}` or `path = {...}` on layers. Version 1 ignores them, so later versions can use them without breaking old exports.
