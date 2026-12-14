# sUIte export format — version 2

This is the contract between **sUIte Designer's Export** and the **sUIte** addon. The designer writes it and the addon reads it. Format 2 is new in sUIte 0.2.0. The addon still loads format 1 layout folders; see [Format 1](#format-1-older-layout-folders) at the end.

**sUIte 0.3.0** (Export module 2.1.0) added fields to format 2 without changing its number: any page size (`design`), `offscreen` parents ([hidden until opened](#hidden-until-opened)), `alpha` on layers, the cast bar and XP bar extras (`lag`, `spark`, `rested`) and the `casticon` layer. sUIte 0.2.0 ignores them.

**sUIte 0.4.0** (Export module 2.2.0) added more, again without changing the number: `hideOthers`, `disabled`, `skin` and `when` on parents; `bar` and `rows` on action bars (one layer = one Blizzard bar); `filter` and `count` on auras; real meters (`mode`, `rows`); and the layer kinds `chat`, `chatinput`, `questlist`, `button`, `micromenu` and `bags`. sUIte 0.3.0 ignores them. Exports from before 0.4.0 still work: see [Older exports in sUIte 0.4.0](#older-exports-in-suite-040).

**sUIte 0.5.0** (Export module 2.3.0) adds, again without changing the number: the top-level [`style` kit](#style-kit) (the design's own look for every control the addon draws or reskins, with nine-slice pictures), [designed controls](#designed-controls) (`control` on any layer: toggles, sliders, dropdowns, tabs, pages, scroll areas, lists and value texts that work in game, bound to the [settings registry](#setting-keys)), `stack`, `showWhen` and `stretch` on parents ([Stacking, showing and stretching](#stacking-showing-and-stretching)), `nine` on the shape layers of a parent that stretches, `segments` on bars, `style` on auras, `bars` on quest lists, `nameFormat` on texts, [template bars](#template-bars) (`quest.progress`, `aura.time`, `meter.row`), the eight [meter](#meters) modes, the button actions `reset`, `ok`, `cancel` and `profile:<name>`, and the [bag window](#bag-window) kinds `bagitems`, `bagsearch`, `bagmoney`, `bagcurrency`, `bagbar` and `bagtools`. A Bag Window parent is no longer a window skin. sUIte 0.4.0 ignores all of it.

**sUIte 0.6.0** (Export module 2.4.0) adds, again without changing the number: [packs](#packs-and-nested-groups) (top-level `packs`, and `groupId` on parents that sit in a group parent: the designer's nested parents), `colorMode` and colour `variants` on power and health bars, `collapse` on any layer, the `cooldowns` layer kind, `inner` and `mask` on the kit's `slot` part, and `segments` is always written on `uf.player.xp` bars (default 10). sUIte 0.5.0 ignores them. Designer files of format 8 (nested parents) need Export 2.4.0.

The exporter installs or updates the addon in the chosen WoW folder before it writes a design, so the two stay in step (see `sUIteDesigner/objects/modules/sUIteExport/README.md`, "The addon itself").

## Why Lua files and not one `.svg`

WoW Forever can *draw* SVG files (`Frame:CreateVectorGraphics()` → `:SetSVG(path)`), but addon Lua **can't read what is inside a file**. An addon only runs the `.lua` and `.xml` files its `.toc` lists. An `.svg` on its own can't tell the game which shape is the health bar, which unit it follows or which way it fills. So every design comes with a `layout.lua` that describes it, plus one small SVG per picture.

## Where a design goes

From format 2 on, designs go **inside the sUIte addon**, so there is only one addon to install:

```
Interface/AddOns/sUIte/
├── sUIte.toc               ← lists Designs\Designs.xml (the exporter adds the line if it is missing)
├── Core.lua, ...
└── Designs/
    ├── Designs.xml         ← one <Script> line per design folder; rewritten on every export
    ├── <Name>.svg          ← the whole design on its page, design.width × design.height (for looking at, not used in game)
    └── <Name>/
        ├── layout.lua      ← parents, layers, bars, texts, code
        └── parts/          ← one SVG per picture, bar slice, overlay
```

`<Name>` is the design name with only letters, digits, `_` and `-` (spaces become `_`).

`Designs.xml`:

```xml
<Ui xmlns="http://www.blizzard.com/wow/ui/">
    <Script file="My_UI\layout.lua"/>
    <Script file="Raid_Look\layout.lua"/>
</Ui>
```

The exporter rebuilds it from every `Designs\<Name>\` folder that has a `layout.lua`, so if you delete a folder and export anything again, that design is gone from the game. The repository ships an empty `Designs.xml` (just `<Ui>`), so the addon also loads when there are no designs.

A **new** file (a new design, a new part picture) needs a **full game restart**. A changed file only needs `/reload`.

## `layout.lua`

```lua
if not (sUIte and sUIte.RegisterDesign) then
    print("... needs a newer sUIte addon ...")
    return
end

sUIte.RegisterDesign("<Name>", {
    format     = 2,
    name       = "<Design name as typed>",
    exported   = "2026-12-11 11:38",        -- for people
    exportedAt = 1796985490,                -- seconds; the newest export is the default design
    overview   = "Interface\\AddOns\\sUIte\\Designs\\<Name>.svg",
    design     = { width = 1920, height = 1080 },   -- the page: the designer's screen bounds (format 7 screen.width / screen.height)
    packs      = { <pack>, <pack>, ... },     -- 0.6.0: what the design can be chosen as (see "Packs and nested groups")
    parents    = { <parent>, <parent>, ... },  -- drawn in this order (first = bottom)
})
```

### Coordinates

Coordinates are **design pixels**, the same as the designer canvas: `(0,0)` is the top-left of the page (`design.width` × `design.height`, 1920×1080 when `design` is missing) and **y grows downwards**.

- A parent's `x, y` is the top-left of its bounding box on the page.
- A layer's `x, y` is the top-left of its box **relative to its parent**.
- Bar slices (`slices`) are relative to the parent too, not to the layer.
- `w, h` are sizes in design pixels.

The addon scales the whole page to fit the game window and keeps its proportions (a 2560×1080 page on a 16:9 screen is scaled to the screen's width and centred). Designs with different page sizes each get their own page; designs with the same size share one.

### Parent

| Field | Type | Meaning |
|---|---|---|
| `id` | string | Unique in the design. Used to remember where the player moved it and its settings. **Keep it stable between exports** (it comes from the parent's name). |
| `name` | string | Shown when unlocked, in the conflict window and in the settings window. |
| `type` | string | The designer's component type ("Player Frame", "Party Frame", "Settings Window", "Custom"...). |
| `unit` | string | Optional. `player`, `target`, `targettarget`, `focus`, `focustarget`, `pet`, `party1`–`4`, `raid1`–`40`, `boss1`–`8`, `arena1`–`5`. Makes the parent clickable (left = target, right = menu) and hides it when the unit doesn't exist. |
| `group`, `count` | string, number | Group frames: `group` is `party`, `raid`, `boss` or `arena`. The parent is built `count` times, one cell per unit (party/boss/arena in a column, raid in columns of 5). In each cell every id is changed to that cell's unit: `uf.party1.health` becomes `uf.party3.health` in the third cell. `count` is only for group parents; layers never use it (0.4.0). |
| `replaces` | list | Global names of Blizzard frames to hide while this parent is in use, for example `{ "PlayerFrame" }`. A name may have dots (`MinimapCluster.BorderTop`). Names the client doesn't have are skipped. See [Hiding Blizzard frames](#hiding-blizzard-frames). |
| `hideOthers` | bool | 0.4.0. Designer checkbox "Hide other elements like this" (`hide.others`, on by default). `true`: the frames in `replaces` are hidden, and in a [slot conflict](#slots-and-conflicts) this parent wins against one without it. `false`: nothing is hidden (`replaces` is not written). Written on every parent. |
| `disabled` | bool | 0.4.0. The parent's eye was closed in the designer and the player answered **Yes** to the export question. The parent is built but turned off: it shows nothing, hides no Blizzard frame and takes no slot. The settings window lists it with **Show** unticked; ticking it turns it on (saved per character). Layers can have `disabled` too (see [Layer](#layer)). |
| `skin` | table | 0.4.0. Window skin: `{ frames = { "<Blizzard frame>", ... }, strip = true }`. See [Window skins](#window-skins). |
| `when` | string | 0.4.0, Raid Frames parents (`group = "raid"`): `"raid"` (default) or `"always"`. See [Party and raid frames](#party-and-raid-frames). |
| `stack` | number | 0.5.0. Draw order (`stack.level`): `1` is on top of everything, `2` under it, ...; parents without `stack` stay below every stacked one, in their order. Across designs too. Written only when set. See [Stacking, showing and stretching](#stacking-showing-and-stretching). |
| `showWhen` | string | 0.5.0. `"target"`, `"combat"` or `"group"` (`show.when`; not written for `always`). Plain parents only. |
| `stretch` | string | 0.5.0. `"fit"` or `"scroll"` (`stretch`; not written for `none`). Window parents (Settings Window, Bag Window, window skins, Custom / Legacy Window, Map) default to `"fit"`. |
| `groupId` | string | 0.6.0. The `id` of the group parent (a [pack](#packs-and-nested-groups)) this parent sits in directly; not written for parents at the top level. Not the same as `group` (party/raid/boss/arena). |
| `slots` | list | What this parent provides, so two designs that provide the same thing can be spotted. See [Slots](#slots-and-conflicts). |
| `settings` | table | Only for a Settings Window: `{ links = { "<parent id>", ... }, sections = { "<section id>", ... } }`. See [Settings window](#settings-window). |
| `click` | bool | `false` turns off clicking for a unit parent. A parent that is only a cast bar is never clickable (see [Cast bars](#cast-bars)). |
| `offscreen` | bool | `true` when every shape of the parent lies outside the page. The parent is [hidden until opened](#hidden-until-opened). `x, y` stay where it was drawn. |
| `x, y, w, h` | numbers | Bounding box. |
| `strata`, `alpha` | | Optional, as in format 1. The exporter doesn't write a parent `alpha`: a parent's opacity is already in its layers' `alpha`. |
| `layers` | list | Its layers, **bottom first**. |

### Layer

All layers have `id`, `name`, `kind`, `x, y, w, h`. A layer may have `disabled = true` (0.4.0): it is built but hidden, and an action bar layer that is disabled takes no keys. Most have `svg`: a path inside the design folder, for example `"parts/player_background.svg"`. Any layer may have `alpha` (0–1, written only below 1): its effective opacity, the layer's `opacity` × its parent's `opacity` / 100, or only the layer's own when it has Limit Break (`opacity.break`). `alpha = 0` is valid: the layer is built and works, but can't be seen.

0.5.0: any layer may have `control = { ... }` (a [designed control](#designed-controls)), and the `shape` layers of a parent with `stretch = "fit"` have `nine = { file = "parts/<parent>_<layer>_9-%d.svg", l = L, t = T, r = R, b = B }` (the layer's picture cut in nine, see [Nine-slice pictures](#nine-slice-pictures)).

0.6.0: any layer may have `collapse = "nostance" | "nopet" | "empty"` (designer property `collapse`; not written for none). While the condition holds (the player has no stance bar / no forms or stances, has no pet, or the layer has nothing to show), the layer is removed and its parent shrinks: layers **below** it (larger `y`) move up by its height plus the gap above it. Meant for parents with the Stretch tool's shapes.

| `kind` | Made from | Extra fields |
|---|---|---|
| `shape` | a Visual Layer with no role | `svg` |
| `bar` | a layer with role *bar* | see [Bars](#bars) |
| `text` | a layer with role *text* | see [Texts](#texts) |
| `portrait` | role *portrait* | `unit`, `shape` (`circle` or `square`), `svg` (behind), `line` (outline on top) |
| `elite` | role *elite* | `unit`, `svg`: shown only when the unit is elite, rare elite, rare or a world boss |
| `casticon` | role *casticon* | `unit`, `shape` (`circle` or `square`), `svg` (behind), `line` (outline on top): the icon of the spell the unit is casting, clipped to the box. The whole layer is hidden while the unit isn't casting. |
| `minimap` | role *map* / *minimap* | `shape` (`circle` or `square`), `svg`, `line` |
| `actionbar` | role *actionbar* | `bar`, `buttons`, `rows`, `svg` (behind the buttons). See [Action bars](#action-bars) |
| `aura` | role *aura* | `filter`, `count`, `unit`, `svg`. See [Auras](#auras) |
| `meter` | role *meter* | `mode`, `rows`, `svg` (behind the rows). See [Meters](#meters) |
| `chat` | role *chat* | `svg`. The real chat goes in this box. See [Chat](#chat) |
| `chatinput` | role *chatinput* | `svg`. The chat edit box goes in this box |
| `questlist` | role *questlist* | `size`, `color`, `svg`. See [Quest list](#quest-list) |
| `button` | role *button* | `action`, `svg` (the button's picture). See [Buttons](#buttons) |
| `micromenu` | role *micromenu* | `svg`. The real micro buttons go in this box. See [Micro menu and bags](#micro-menu-and-bags) |
| `bags` | role *bags* | `svg`. The real bag buttons go in this box |
| `bagitems`, `bagsearch`, `bagmoney`, `bagcurrency`, `bagbar`, `bagtools` | the bag window roles (0.5.0) | `svg`; `bagsearch` / `bagmoney` / `bagcurrency` also `size`, `color` when the layer has `text.size` / `text.color`. See [Bag window](#bag-window) |
| `cooldowns` | role *cooldowns* (0.6.0) | `svg` (behind), optional `size` (icon size, px) and `gap` (px between icons). sUIte's cooldown tracker: icons of the player's spells with a cooldown over 1.5 s in kit `slot`s, with the time left. Setting `cooldowns.enabled` (default off). |
| `custom` | role *custom* | `code`, optional `svg`. See [Custom code](#custom-code) |

### Action bars

```lua
{ id = "bar1", name = "Main Bar", kind = "actionbar", bar = 1, buttons = 12, rows = 1,
  x = 0, y = 0, w = 480, h = 40, svg = "parts/main_bar.svg" }
```

One layer is one Blizzard action bar. The buttons are real secure action buttons: icon, cooldown swipe, charges or item count, key text, range and mana tint, a border for equipped items, tooltips, and drag and drop to place spells (out of combat, and not while the action bars are locked). While the bar is in use, the keys bound to the Blizzard bar press its buttons (`SetOverrideBindingClick`).

| Field | Meaning |
|---|---|
| `bar` | `1`–`8`, `"pet"` or `"stance"` (designer property `actionbar.bar`). A number may also be written as a string (`"2"`). |
| `buttons` | How many buttons, 1–12 (pet and stance: 1–10). Default: all. |
| `rows` | Rows, 1–12, default 1. The buttons are laid out in `rows` rows of `ceil(buttons / rows)`, square, as big as the box allows, centred, with a small gap. |

| `bar` | Action slots | Keys of |
|---|---|---|
| `1` | 1–12, paged | `ACTIONBUTTON1`–`12` |
| `2` | 61–72 | `MULTIACTIONBAR1BUTTON1`–`12` (Blizzard's MultiBarBottomLeft) |
| `3` | 49–60 | `MULTIACTIONBAR2BUTTON…` (MultiBarBottomRight) |
| `4` | 25–36 | `MULTIACTIONBAR3BUTTON…` (MultiBarRight) |
| `5` | 37–48 | `MULTIACTIONBAR4BUTTON…` (MultiBarLeft) |
| `6`, `7`, `8` | 145–156, 157–168, 169–180 | `MULTIACTIONBAR5/6/7BUTTON…` (MultiBar5/6/7) |
| `"pet"` | pet actions 1–10 | `BONUSACTIONBUTTON…` (Blizzard's name for the pet bar keys), else `PETACTIONBUTTON…` |
| `"stance"` | forms / stances 1–10 | `SHAPESHIFTBUTTON…` |

Bar 1 changes page like Blizzard's: vehicle, override and possess bars, temporary shapeshifts, `[bar:2]`–`[bar:6]` (Shift+number paging), and stances, forms and stealth (`[bonusbar:1]`–`[bonusbar:5]` → pages 7–11). A secure state driver sets the page, so it also works in combat. The pet bar shows only while you have a pet; stance buttons only for the forms you know; right-click on a pet action toggles autocast.

### Auras

```lua
{ id = "debuffs", name = "Debuffs", kind = "aura", filter = "HARMFUL", count = 8, unit = "player",
  x = 0, y = 30, w = 400, h = 30 }
```

| Field | Meaning |
|---|---|
| `filter` | `"HELPFUL"` (buffs) or `"HARMFUL"` (debuffs), designer property `aura.filter`. |
| `count` | Most icons shown (`aura.count`). Never more than fit in the box. |
| `unit` | `aura.unit`. Empty or missing: the parent's unit, else `player`. |
| `style` | 0.5.0. `"bars"` (default) or `"icons"` (`aura.style`). Bars: one row per aura from top to bottom: the icon on the left (square, row height), then the cloned [`aura.time` template bar](#template-bars) of the same parent (or the kit's `row` with an accent fill) with the name on the left and the time on the right, on the bar. `count` is the most rows. The setting `buffs.style` overrides it. |

The icons are as tall as the box, in a row from the left with a small gap. Each shows the icon, a cooldown swipe, the time left (`45m`, `12s`...), the stack count, and a tooltip on hover. Debuffs get a border in the colour of their type (magic blue, curse purple, disease brown, poison green). Right-click on one of your own buffs cancels it (a secure `cancelaura` button; the game decides whether that buff can be cancelled). With secret values the count is shown through the client's display function or left empty, and the border stays dark.

### Chat

The `chat` layer is where the **real** chat goes: `ChatFrame1` and every window docked to it (General, Combat Log...), so scrolling, links, copying and new windows keep working. The Blizzard tabs go along the top edge of the box, or over the parent's layer whose name contains "tab" if there is one (the design's tab picture stays as decoration; then the chat fills the whole box). The Blizzard chat backgrounds and borders get alpha 0, because the design draws them. The edit box goes in the parent's `chatinput` layer (or a `chatinput` layer in another parent of the design that is in use), and without one just under the chat box. When Blizzard moves the chat (Edit Mode, `FCF_RestorePositionAndDimensions`), it is put back. When the design is turned off, the chat goes back to where it was.

### Quest list

A scrollable list of **every** quest in the quest log, grouped by zone, like the Questie tracker:

```
Duskwood
   [25] The Hermit                     (coloured by difficulty)
         0/10 Ghoul Fang               (objectives: "Ghoul Fang: 0/10" is shown as "0/10 Ghoul Fang")
   [24] Worgen in the Woods
         Quest Complete!               (green)
```

| Field | Meaning |
|---|---|
| `size` | Font size (`text.size`, default 12). A line is `size × 1.3` high. |
| `color` | Objective colour, `#RRGGBB` (`text.color`, default `#E6EDF3`). Finished objectives are dimmed. |
| `bars` | 0.5.0. `true` (default) / `false` (`quest.bars`). An objective with numbers ("3/10 Ghoul Fang") gets a progress bar: the cloned [`quest.progress` template bar](#template-bars) of the same parent (or the kit's `row` with an accent fill). The objective's name is drawn above the bar, `3/10` and `30%` on it. The setting `quest.bars` overrides it. |

Mouse wheel scrolls three lines; a thin scrollbar shows when there are more lines than fit. Click a zone to fold it. Click a quest to open it in the quest log; Shift-click tracks or untracks it. Works with `C_QuestLog` and with the older `GetQuestLogTitle` / `GetQuestLogLeaderBoard`.

### Buttons

```lua
{ id = "gear", name = "Settings", kind = "button", action = "settings", x = 0, y = 0, w = 24, h = 24, svg = "parts/gear.svg" }
```

The layer's picture is the button. It brightens on hover, darkens while pressed, and its tooltip is the layer's name.

| `action` | Does |
|---|---|
| `settings` | opens / closes the design's Settings Window (`/suite settings`) |
| `menu` | the game menu (Esc) |
| `character`, `spellbook`, `talents`, `questlog`, `worldmap`, `social`, `guild`, `lfg`, `pvp`, `collections`, `achievements`, `calendar`, `shop`, `help` | that game window |
| `bags` | opens / closes all bags |
| `macros`, `keybinds` | the macro window; the key bindings settings |
| `close` | closes the parent the button is in: a [hidden-until-opened](#hidden-until-opened) parent closes, a [window skin](#window-skins) closes its Blizzard window, anything else hides |
| `open:<parent id>` | opens / closes that hidden-until-opened parent of the same design (the exported parent `id`) |
| `reset` | 0.5.0. Resets the settings of the page / parent the button is in to their defaults |
| `ok` | 0.5.0. Closes the parent (the changes stay) |
| `cancel` | 0.5.0. Undoes the setting changes made since the window opened, then closes it |
| `profile:<name>` | 0.5.0. Loads that settings profile (designer: **Load a profile** + **Profile name**, `button.action = profile` + `button.profile`, or typed `profile:<name>`) |

Game windows open through a secure `/click <MicroButton>` when the client has that micro button (so nothing is tainted), otherwise through the game's own `Toggle...` function.

### Micro menu and bags

`micromenu`: the real Blizzard micro buttons (Character, Spellbook / Professions, Talents, Achievements, Quest Log, Guild, Group Finder, Collections, Shop, Game Menu..., every one the client has and shows) are moved into the box: one row, or one column if the box is taller than wide, scaled to fit. `bags`: the real bag buttons (`CharacterReagentBag0Slot` if it exists, `CharacterBag3Slot`–`0Slot`, `MainMenuBarBackpackButton`) the same way, backpack last (right or bottom). When Blizzard lays them out again they are put back; when the design is turned off they go home.

### Meters

```lua
{ id = "damage", name = "Damage", kind = "meter", mode = "damage", rows = 8, x = 0, y = 0, w = 220, h = 160 }
```

| Field | Meaning |
|---|---|
| `mode` | `damage`, `healing`, `dps`, `hps`, `taken` or `threat` (`meter.mode`; the exporter's default depends on the parent type: Healing Meter → `healing`, Threat Meter → `threat`, else `damage`). 0.5.0: one meter for everything; `mode` is the **default of the setting `meter.mode`**, one of `damage`, `dps`, `taken`, `healing`, `hps`, `mitigation`, `utility`, `impaired` (`threat` is still written for older files that chose it). The title text (`{meter.title}`) is clickable: left-click picks the mode, right-click current/overall, Shift + right-click resets. Rows clone the parent's [`meter.row` template bar](#template-bars). |
| `rows` | Rows shown (`meter.rows`, default 8). |

Each row is a bar in the player's class colour, with `1. Name` on the left and the value on the right: totals, per second for `dps` / `hps`, and threat % against your target for `threat` (you, your party or raid, and pets). The data comes from the client's `C_DamageMeter` if it has one, otherwise from sUIte's own combat log counter (group members only, pets and guardians count for their owner, overkill and overheal left out, a fight runs from entering to leaving combat, plus an overall total). Threat uses `UnitDetailedThreatSituation`. A meter that has nothing to read says "No data on this client". Mouse wheel scrolls the rows; right-click switches between the current fight and overall; Shift + right-click resets.

The text ids `meter.dps` (your dps this fight), `meter.top` (name and value of the first row of the design's first meter) and `meter.title` (mode and segment, for example `Damage - Current`) follow the meters.

### Bars

```lua
{ id = "health_bar", name = "Health Bar", kind = "bar",
  source = "uf.player.health", direction = "RIGHT", preview = 0.9,
  x = 20, y = 0, w = 444, h = 88,
  svg  = "parts/player_health_bar.svg",       -- the full bar (fill colours only)
  bg   = "parts/player_health_bar_bg.svg",    -- the empty bar, drawn darker behind
  line = "parts/player_health_bar_line.svg",  -- outlines, drawn on top
  heal   = { color = "#2E7D32" },             -- incoming heals
  absorb = { color = "#5AB4F0" },             -- shields
  -- rested = { color = "#4C8DFF" },          -- XP bars: rested XP
  -- lag = { color = "#B03A2E" }, spark = true,  -- cast bars: Lag Bar and spark
  slices = { file = "parts/player_health_bar_s%02d.svg",
             heal = "parts/player_health_bar_h%02d.svg",
             absorb = "parts/player_health_bar_a%02d.svg",
             -- rested = "..._r%02d.svg", lag = "..._l%02d.svg",
             length = 460,
             { x = 21, y = 61, w = 13, h = 26, dir = "RIGHT", f0 = 0, f1 = 0.0217 },
             ... } }
```

| Field | Meaning |
|---|---|
| `source` | What it tracks, an id from the designer's `objects/data/bar_sources.txt`: `uf.<unit>.health`, `.power`, `.cast`, `.threat`, `uf.player.xp`, `uf.player.xp.rested`, `uf.player.reputation`, `threat.percent`, `mirror.breath`, `mirror.fatigue`, `meter.row`, and (0.5.0) the template sources `quest.progress` and `aura.time` (see [Template bars](#template-bars)). |
| `direction` | Used when there are no slices: `RIGHT`, `LEFT`, `UP` or `DOWN`, the way the bar grows. Worked out from the Pathing line's start and end. |
| `preview` | 0–1, how full the bar is drawn in previews (conflict window). |
| `heal`, `absorb` | Present when the bar shows incoming heals / shields (on by default for health bars; designer properties `bar.heal`, `bar.absorb`, `bar.heal.color`, `bar.absorb.color`). A bar without slices also gets `svg` here: the bar shape in that colour. |
| `rested` | XP bars (`uf.player.xp`, designer properties `bar.rested`, `bar.rested.color`): rested XP, drawn behind the fill from the start to *XP + rested XP*. Same form as `heal` (`color`, and `svg` without slices; `slices.rested` with slices). |
| `lag` | Cast bars (source ending in `.cast`, `bar.lag`, `bar.lag.color`): the **Lag Bar**. The part of the cast that your latency eats, drawn over the fill: at the end of the bar for a cast, at the start for a channel (a channel empties towards the start). Its length is the world latency from `GetNetStats()` (home latency if there is none) divided by the cast time. Same form as `heal`; `slices.lag` with slices. |
| `spark` | `true`: a bright line across the bar at the fill edge (`bar.spark`; on by default for cast bars). Hidden while the value is secret. |
| `segments` | 0.5.0. 1–20 (`bar.segments`; not written for 0, except on `uf.player.xp` bars, which always have it (0.6.0): their default is 10, and `segments = 0` means off): tick lines that divide the bar into that many equal parts, 1 px in the kit accent, over the fill (along the slices: at fraction k/n). For `uf.player.xp` the setting `xp.segments` (when above 0) overrides it. |
| `colorMode` | 0.6.0. Power bars (`uf.<unit>.power`) and health bars (`uf.<unit>.health`) only: `"auto"` (default, designer property `bar.color`) or `"static"`. Auto power bars take the colour of the unit's power type (`UnitPowerType`), auto health bars go green → yellow → red with the health % (two variants cross-faded). Static keeps the drawn colours. The settings `unitframes.powercolor` / `unitframes.healthgradient` (off) make auto bars static in game. |
| `variants` | 0.6.0. `colorMode = "auto"` bars without slices: `variants = { mana = "parts/<..>_v-mana.svg", ... }`, copies of `svg` with every fill colour (solid and each gradient stop) given the variant colour's hue and saturation, keeping its own lightness. Power bars: `mana`, `rage`, `focus`, `energy`, `runic`, `lunar`, `maelstrom`, `insanity`, `fury`, `pain` (the `PowerBarColor` key in lower case without `_POWER`: MANA, RAGE, FOCUS, ENERGY, RUNIC_POWER, LUNAR_POWER, MAELSTROM, INSANITY, FURY, PAIN, with WoW's PowerBarColor colours). A power type that has no variant uses `svg`. Health bars: `green` (#3FBF3F), `yellow` (#E6C619), `red` (#D93A2B). Sliced bars have `slices.variants = { mana = "parts/<..>_s%02d_v-mana.svg", ... }` instead (one pattern per variant, `string.format(pattern, i)` for slice *i*). |
| `slices` | Present when the bar has a **Pathing line** (an open line in an Action Layer). The bar shape is cut into pieces along the line. Each slice has a box, a `dir` (the way it fills, from the line's direction at that point) and `f0`–`f1` (the part of the bar it covers, 0–1). Slice *i* uses `string.format(file, i)`. `heal`, `absorb`, `rested` and `lag` name the patterns of the overlay slices. |

**How the addon fills a bar along its line.** Each slice is a StatusBar from `f0` to `f1` that fills in its own `dir`. When the bar is at value *v* (0–1), slices with `f1 ≤ v` are full, slices with `f0 ≥ v` are empty and the one in between is partly full. That way the fill follows the line around corners and curves. Slices overlap by less than a pixel so no seams show.

With **secret values** (combat, PvP), the addon may not do math on health. It then gives every slice its own curve (`C_CurveUtil`: 0 below `f0`, 1 above `f1`, a straight line between) and asks `UnitHealthPercent(unit, true, curve)` / `UnitPowerPercent(unit, nil, false, curve)` how full that slice is. If the client has no curves, a single bar that fills in `direction` is shown instead. Heal and shield overlays are hidden while values are secret.

Without slices, the bar fills in `direction`, the way format 1 bars do.

#### Cast bars

A bar whose `source` ends in `.cast` follows `UnitCastingInfo` / `UnitChannelInfo` (on clients that only have `CastingInfo()` / `ChannelInfo()`, those are used for the player). It is **hidden while the unit isn't casting**:

- If the parent holds only cast bars, pictures, texts and cast icons (a "Cast Bar" frame), the **whole parent** is hidden and shown. Such a parent is a plain frame, never a clickable unit button, so it can be hidden in combat too.
- Otherwise only the bar layer is hidden (the other layers of, say, a target frame stay).

Texts with `{uf.<unit>.cast}` and `{uf.<unit>.cast.time}` are empty while the unit isn't casting. While frames are unlocked (`/suite unlock`), idle cast bars and cast icons are shown so they can be moved.

### Texts

```lua
{ id = "hp_text", name = "HP Text", kind = "text",
  text = "{uf.player.health.current} / {uf.player.health.max} ({uf.player.health.percent})",
  preview = "9000 / 10000 (90%)", size = 16, justifyH = "CENTER", color = "#FFEEAA", outline = "OUTLINE",
  x = 20, y = 90, w = 244, h = 26 }
```

`text` is a template: everything in `{ }` is replaced by a live value, and the rest is shown as typed. The ids are the ones in the designer's `objects/data/text_sources.txt`. An id the addon doesn't know, or one the client can't provide, shows nothing (no error). The exporter warns about ids that aren't in `text_sources.txt`.

| Field | Meaning |
|---|---|
| `text` | The template (designer property `text.value`). |
| `preview` | The text with sample values, for previews. |
| `size` | Font size in design pixels (`text.size`, default 14). |
| `justifyH` | `LEFT`, `CENTER` or `RIGHT` (`text.align`). |
| `color` | `#RRGGBB` (`text.color`). |
| `outline` | `OUTLINE`, `THICKOUTLINE` or `NONE` (`text.outline`). |
| `font` | Optional; `Fonts\\FRIZQT__.TTF` by default. |
| `nameFormat` | 0.5.0. `"full"`, `"first"` or `"last"` (`text.name`; not written for `setting`): how `{uf.<unit>.name}` is cut ("Corinne Gruppstam" → "Corinne" / "Gruppstam"). Without it the setting `names.format` decides. |

Unit ids are `uf.<unit>.<value>`, where `<unit>` is one of `player`, `target`, `targettarget`, `focus`, `focustarget`, `pet`, `party1`–`4`, `raid` (each raid cell), `boss1`–`5`, `arena1`–`5`:

| Value | Shows |
|---|---|
| `name`, `guild`, `level`, `class`, `race`, `classification` | name; `<Guild>`; level (`??` for skull level); class; race (or creature type); Elite / Rare / Rare Elite / Boss |
| `health`, `health.current`, `health.max`, `health.percent`, `health.full`, `health.deficit` | `cur / max`; cur; max; `69%`; `cur / max (69%)`; `-missing` |
| `power` and `power.current/max/percent/full` | the same for mana, rage, energy... |
| `heal`, `heal.percent` | incoming heals `+1.2K`; health with heals in % |
| `absorb`, `absorb.percent` | shields; health with heals and shields in % |
| `cast`, `cast.time` | the spell being cast; seconds left |
| `threat` | threat % |
| `xp`, `xp.percent`, `xp.rested`, `money`, `combo` | player only |

Other ids: `map.zone`, `map.subzone`, `map.coords`, `minimap.zone`, `clock.time`, `clock.date`, `system.fps`, `system.latency`, `bags.free`, `quest.title`, `quest.objective`, `quest.count`, `chat.tab`, `chat.channel`, `chat.last`, `threat.percent`, `threat.tank`, `meter.dps`, `meter.top`, `meter.title` (see [Meters](#meters)).

0.5.0: `{setting:<key>}` shows a setting of the [registry](#setting-keys) (the label of a choice, "On" / "Off", or the number) and works in every text; `{value}` shows the value of the slider the text belongs to, `{row.label}` the entry name in a list row, `bags.money` the money in the bag window.

Secret values (health in combat, for example) can't be used in calculations, but they can still be shown. The addon builds one format string per text and passes the values to `FontString:SetFormattedText`, which accepts secret values. Values that need math (`health.deficit` without `UnitHealthMissing`, `heal.percent`, `absorb.percent`, `xp.percent`) stay empty while they are secret.

### Slots and conflicts

Several designs can be in use at once (`/suite designs`). A *slot* is something only one parent should provide:

| Slot | Given by |
|---|---|
| `frame.<unit>` | a parent with that `unit` (not group frames) |
| `group.<group>` | a group parent (`group.party`, `group.raid`...) |
| `uf.<unit>.<stat>` (any bar source) | a bar tracking it |
| `actionbar`, `minimap`, `settings` | a parent with an action bar, a minimap or a Settings Window |
| `actionbar.1`–`actionbar.8`, `actionbar.pet`, `actionbar.stance` | 0.4.0. The addon splits `actionbar` per Blizzard bar from the parent's action bar layers, so two designs that both show bar 1 conflict, but bar 1 in one design and bar 2 in another don't. An exporter may also write these slots itself. |
| `chat`, `micromenu`, `bags` | 0.4.0. A parent with a `chat`, `micromenu` or `bags` layer |
| `skin.<frame>` | 0.4.0. A window skin on that Blizzard window (the first name of `skin.frames`) |
| `onebag` | 0.5.0. A parent with a `bagitems` layer (only one bag window at a time). Template bars (`quest.progress`, `aura.time`, `meter.row`) give no slot. |

A parent that is turned off (`disabled`, not turned on in the settings window) takes no slot. When one of the two parents has `hideOthers = true` and the other doesn't, it wins without asking. Otherwise, when two designs in use share a slot, the addon opens a window that shows both parents next to each other (drawn from their real pictures, scaled down), with a **Use this one** button under each. The choice is saved per slot, and the other parent is hidden. Until the player chooses, the design that was turned on first wins. `/suite conflicts` opens the window again. For format 1 layouts, the slots are worked out from `unit` and the bar bindings.

### Settings window

A parent of type *Settings Window* carries `settings = { links = {...}, sections = {...} }` (designer properties `settings.links` and `settings.sections`, separated by `;`).

- `links`: ids of other parents in the same design. Each gets a row with **Show** and size `-` / `+`. A linked parent that is [hidden until opened](#hidden-until-opened) gets **Open** instead of **Show**.
- `sections`: ids from the designer's `settings_sections.txt`, for example `settings.unit.frames.player.frame` or `settings.maps.mini.map`. A section row shows/hides and resizes every frame in that section. Sections sUIte can't control yet say "coming soon". The sections that work now, as long as a parent in use belongs to them:

| Section | Parents in it |
|---|---|
| `settings.unit.frames.*` (player, target, target of target, focus, focus target, pet, party, raid, boss, arena) | parents with that `unit` or `group` |
| `settings.bars.action.bars`, `settings.bars.pet.bar`, `settings.bars.stance.bar` | parents with action bar layers of bars 1–8, `pet`, `stance` (and parents of type Action Bars, Pet Bar, Stance Bar) |
| `settings.bars.micro.menu`, `settings.bars.bag.bar`, `settings.widgets.bags` | parents with a `micromenu` layer; with a `bags` layer (both bag sections) |
| `settings.bars.buff.bars`, `settings.bars.debuff.bars` | parents with an aura layer of that filter (and types Buff Bar, Debuff Bar) |
| `settings.bars.cast.bar`, `settings.bars.xp.bar`, `settings.bars.reputation.bar` | parents with that kind of bar |
| `settings.widgets.chat`, `settings.widgets.quest.tracker` | parents with `chat` / `chatinput` layers; with a `questlist` layer (and types Chat Widget, Quest Tracker) |
| `settings.widgets.damage.meter`, `settings.widgets.healing.meter`, `settings.widgets.threat.meter` | parents with a meter layer: `healing`/`hps` → healing, `threat` → threat, the other modes → damage |
| `settings.windows.skins` | window skin parents |
| `settings.maps.mini.map`, `settings.widgets.custom.elements` | parents with a minimap layer; with custom code |

- Below the rows, the window also lists the design's parents that are turned off in the design (`disabled`, heading "Turned off in the design") and its window skins (heading "Window skins", marked "(skin)"), each with **Show**, so they can be turned on and off.

`/suite settings` opens and closes it. The design's pictures form the window. The rows go inside a layer whose name contains "content" (if there is none, inside the window with a margin). A real close button goes over a layer whose name contains "close" (if there is none, a standard one goes top right). The title goes in a layer whose name contains "title". If no Settings Window is in use, `/suite settings` opens a plain window that lists every frame on screen, plus turned-off parents (Show unticked) and window skins ("(skin)"). Changes are saved per character and can't be made in combat.

### Hidden until opened

A parent with `offscreen = true` (every shape outside the page; designers draw settings windows and panels there) is hidden at login. When it is opened it is shown **centred on the page**, and it is closed again at the next login or `/reload`:

- a Settings Window opens with `/suite settings`;
- any other such parent opens from the **Open** box of a Settings Window that links it, or from the plain `/suite settings` window when no Settings Window is in use. A layer whose name contains "close" gets a button that closes it. It can be dragged with the mouse.

The exporter warns about an `offscreen` parent that no Settings Window in the design links.

### Window skins

A parent with `skin = { frames = { "CharacterFrame" }, strip = true }` (designer properties `skin.frame`, names separated by `;`, and `skin.strip`) is drawn **behind a Blizzard window** instead of on the page. The exporter writes it with `offscreen = true` when it is drawn outside the page, with no `unit` and no `replaces`.

- It is never shown at login. Whenever the window shows, the parent is put behind it: parented to the window (so it moves, scales and hides with it), stretched over the window (`SetAllPoints`; each layer's box is scaled by window width / parent width and window height / parent height), in the window's strata, and below the window's buttons and content.
- `frames`: the first name that exists is used. Windows of load-on-demand addons (talents, professions, collections...) are found when that addon loads.
- `strip = true` (default): the window's own art (`NineSlice`, `Bg`, `Background`, `TitleBg`, the portrait frame, the inset backgrounds and plain textures of the window itself) gets alpha 0, so the design shows through; buttons and content stay. It is set again every time the window shows. Turning the skin off gives the art back.
- A layer named "close" gets no extra close button: the window's own stays. A `button` layer with `action = "close"` closes the window.
- Two skin parents on one window (Spellbook and Talents both use `PlayerSpellsFrame`): the first one in use is drawn, the other stays out until the first is turned off.
- Skins are listed in the settings windows as "(skin)" and can be turned off there.

### Style kit

0.5.0. The design's own look for **every** control the addon draws or reskins (its own controls, Blizzard windows, menus, tooltips, action and bag slots), so nothing looks like Blizzard. Written at the top level of the design table, after `design`, when the design has at least one part:

```lua
style = {
    accent = "#36A6AA", text = "#F0F6FC", muted = "#9DA7B3",
    -- font = "...",   (not written yet: the designer has no font setting; the addon uses its default)
    parts = {
        ["panel"] = { svg = "parts/style_panel.svg", w = 604, h = 504,
            nine = { file = "parts/style_panel_%d.svg", l = 16, t = 16, r = 16, b = 16 } },
        ["checkbox"] = { svg = "parts/style_checkbox.svg", w = 20, h = 20 },
        ...
    },
},
```

| Part | Is | Part | Is |
|---|---|---|---|
| `panel` | window background (the whole plate) | `inset` | content area background |
| `titlebar` | title strip | `close` | close button picture |
| `button`, `button.hover` | a push button (background only), its hover look | `checkbox`, `checkbox.tick` | the empty box; the tick drawn when on |
| `slider.track`, `slider.fill`, `slider.knob` | slider groove, its filled part, the knob | `dropdown`, `dropdown.arrow` | a closed dropdown box; its arrow |
| `menu`, `menu.highlight` | an open dropdown / context menu; its row highlight | `tab`, `tab.selected` | an unselected / the selected tab |
| `scrollbar.track`, `scrollbar.thumb` | scrollbar | `editbox` | text input background |
| `slot`, `slot.border` | action / item / bag / micro button background; outline over it | `tooltip` | tooltip background |
| `row`, `row.alt` | list row background (meter rows, buff bars, bag sections); alternate row | | |

- A part is drawn from the layer whose designer property `style.part` names it (the Settings Window's layers first, then the other parents in order; the first layer wins, the exporter warns about the others). `svg` is the layer's whole picture, `w` × `h` its box.
- `nine`: only for the stretchable parts `panel`, `inset`, `titlebar`, `button`, `button.hover`, `dropdown`, `menu`, `tab`, `tab.selected`, `editbox`, `row`, `row.alt`, `tooltip`, `slider.track`, `slider.fill`, `scrollbar.track`. See [Nine-slice pictures](#nine-slice-pictures). The others are one picture, stretched.
- When **no layer of the design has `style.part`**, the exporter works the parts out from the Settings Window's [controls](#designed-controls): the box of the first toggle → `checkbox`, its `on` part → `checkbox.tick`; the first slider's `track`, `fill`, `knob`; the first dropdown's box → `dropdown`, its `arrow`; the first tab's box → `tab`, its `selected` part → `tab.selected`; the window's first picture as big as the window (90 %) → `panel`; a layer named "Title Bar" → `titlebar`; "Content Panel" / "Content Inset" → `inset`; the first button with `action = "close"` → `close`; the first other button → `button`.
- `accent`: the stroke colour of the `checkbox.tick` (else its fill), else the fill of the `titlebar`, else `#4C8DFF`. `text` and `muted`: the first two different text colours of the Settings Window (else of the design); defaults `#E6EDF3` and `#8B949E`.
- `slot` (0.6.0) also has `inner = { x =, y =, w =, h = }`: the largest upright rectangle inside the slot's shape (closed filled shapes, less half the widest stroke), in part pixels (0,0 = the part's top left, the box is `w` × `h`). Icons are scaled into it. And, when it has one, `mask = "parts/style_slot_mask.tga"`: a 64×64 32-bit TGA (top-left origin), white where the slot shape is and transparent outside (4×4 samples per pixel for soft edges). It covers the whole part box and is stretched to it. Use it as a MaskTexture for the icon.
- The addon reads it with `S.Style.Get(designKey)` / `S.Style.Active()` and draws parts with `S.Style.Apply(frame, part, kit)`. Without a kit it uses a neutral flat look.

### Nine-slice pictures

**sUIte 0.6.0 ignores `nine`.** The game's vector renderer does not crop by `viewBox`, so every piece drew the whole picture. The addon draws ONE stretched SVG per kit part and per `stretch = "fit"` layer. Nine-slice drawing is used only when `sUIteDB.styleNine = true`. The exporter still writes `nine` (and its nine files).

`nine = { file = "<pattern with %d>", l = L, t = T, r = R, b = B }` (style parts and `shape` layers of a `stretch = "fit"` parent): the picture is also written as nine SVGs, `string.format(file, i)` for i = 1..9, row-major: 1 top left, 2 top, 3 top right, 4 left, 5 centre, 6 right, 7 bottom left, 8 bottom, 9 bottom right. Each is the **whole drawing** with a `viewBox` that shows only its piece (`viewBox="x y w h"`, `preserveAspectRatio="none"`): piece 2 is `viewBox="L 0 (W-L-R) T"`, piece 5 `viewBox="L T (W-L-R) (H-T-B)"`, and so on, where W × H is the picture's box. `l, t, r, b` are the corner sizes in design pixels: `min(24, 30 % of the side)` by default, or the layer's designer property `style.margin` (`"L,T,R,B"`, or one number for all four). Every piece is at least 1 px. Corners never stretch, edges stretch one way, the centre both ways. Pictures smaller than 3 × 3 px get no `nine`.

### Packs and nested groups

0.6.0. In the designer a parent can sit inside another parent (designer format 8). A parent that holds parents is a **group parent**. It has a `pack.kind` (designer property **Pack**). Every group parent becomes a pack: something the design chooser offers as one click, so the player does not have to pick each widget.

```lua
packs = {
    { id = "blade_ui", name = "Blade UI", kind = "UI",
      parents = { "player", "target", "bars", "pet_bar", "settings", ... } },        -- every exported parent inside it, any depth
    { id = "uf_pack", name = "UF Pack", kind = "UF Pack", parent = "blade_ui",
      parents = { "player", "target", "target_of_target", ... } },
    ...
},
```

| Field | Meaning |
|---|---|
| `id` | The group parent's id: unique together with the parent ids, built from its name the same way. |
| `name` | The group parent's name. |
| `kind` | `UI`, `UF Pack`, `Action Bar Pack`, `Widget Pack`, `Window Pack`, `Map Pack`, `Chat Pack`, `Bag Pack` or `Other`. A top-level group without a kind is exported as `UI` (with a warning), a nested one as `Other`. |
| `parent` | The `id` of the pack it sits in; not written for top-level packs. |
| `parents` | The `id`s of every exported parent inside it, at any depth (a nested pack's parents are also in the packs above it). A group parent that has layers of its own is exported as a normal parent too and is listed in its own pack. |

- A design **without** group parents has one pack: `{ id = "ui", name = <design name>, kind = "UI", parents = { every parent } }`.
- A design with groups whose top level also has loose parents gets an extra pack `{ id = "ungrouped", name = "Other frames", kind = "Other", parents = {...} }`. (`ui` / `ungrouped` get a number when a parent already has that id.)
- Group parents without layers of their own are not in `parents`, only in `packs`. Parents are listed in tree order (depth first).
- On parents, `groupId` names the group parent they sit in directly.
- A parent inside a hidden group is hidden too: its `disabled` follows every closed eye above it, and layers' `alpha` multiply the opacity of every parent above them.

### Designed controls

0.5.0. Any layer, in any parent, may be part of a control that works in game:

```lua
{ id = "portraits_box", name = "Portraits box", kind = "shape", x = 50, y = 60, w = 20, h = 20, svg = "...",
  control = { kind = "toggle", bind = "unitframes.portraits", part = "box", page = "General" } }
```

| Field | Designer property | Meaning |
|---|---|---|
| `kind` | `control.kind` | `toggle`, `slider`, `dropdown`, `tab`, `page`, `scroll`, `list` or `value` |
| `bind` | `control.bind` | toggle / slider / dropdown / value: a [setting key](#setting-keys) (unknown keys are kept as plain values). tab / page: a page name. list: `"frames"` or `"profiles"`. |
| `part` | `control.part` | `box` (default, the click area), `on`, `off`, `track`, `fill`, `knob`, `text`, `selected`, `arrow`, `row`. Written whenever `kind` is. |
| `options` | `control.options` (`value=Label\|value=Label`) | dropdowns only, optional: `{ { value = "full", label = "Full name" }, ... }`; without it the key's own choices |
| `page` | `control.page` | the layer is only shown while that page is selected. Any layer may have it, also without a `kind` (`control = { page = "General" }`). |

Empty fields are left out. The layers with the same `kind` and `bind` form one control: toggle `box` (click area) + `on` / `off` (shown when true / false) + `text`; slider `track` + `fill` + `knob` + `text` (texts with `{value}` or `{setting:<key>}` show the value); dropdown `box` + `arrow` + `text` (opens a menu drawn with the kit's `menu` / `menu.highlight`); tab `box` + `selected` + `text` (`bind` = the page it selects; the first tab, lowest then leftmost, is selected at start); `page` (the page's own background); `scroll` (its box becomes a scroll area for the layers of its page that reach below it); `list` (layers with `part = "row"` inside the list box are one row template, cloned per entry; toggles bound to `row.show` / `row.scale` act on the entry); `value` (a text that shows `{setting:<key>}`).

### Setting keys

0.5.0. The settings registry (`S.Config`, per character) that controls bind to and `{setting:<key>}` shows. The designer's list is `objects/data/setting_keys.txt` (written by `presets/tools/make_sources.py`), one line per key: `Section/Label|key|spec`, where spec is `bool;<default>`, `number;<default>;<min>;<max>;<step>`, `choice;<default>;<value>=<Label>,...` or `string;<default>`.

| Keys | |
|---|---|
| `general.scale` (0.5–1.5), `general.opacity` (0.2–1) | numbers |
| `actionbars.activation` (`down`, `up`, `both`), `actionbars.showgrid`, `actionbars.hotkeys`, `actionbars.macronames` | |
| `micromenu.shop`; `chat.fade`, `chat.fontsize` (10–18) | |
| `names.format` (`full`, `first`, `last`) | |
| `unitframes.incomingheal`, `.shield`, `.emptybehind`, `.classcolors`, `.portraits`, `.elite`, `.guild` | on / off |
| `castbar.lag`, `castbar.spark`, `castbar.icon`; `xp.rested`, `xp.text`, `xp.segments` (0–20) | |
| `threat.show` (`always`, `target`); `raid.when` (`raid`, `always`) | |
| `meter.mode` (the 8 modes), `meter.segment` (`current`, `overall`), `meter.rows` (3–20) | |
| `quest.bars`, `quest.zones`; `buffs.style` (`bars`, `icons`), `buffs.sort` (`time`, `name`, `added`) | |
| `bags.onebag`, `bags.separate`, `bags.sort`, `bags.sections`, `bags.sectionorder`, `bags.virtualstack`, `bags.autofill`, `bags.slotcolors`, `bags.newglow`, `bags.junkbutton`, `bags.itemlevel`, `bags.quality`, `bags.columns` (6–24), `bags.slotsize` (28–48), `bags.character`, `bags.location` | see [Bag window](#bag-window) |
| `row.show`, `row.scale` | inside a list row: the entry's own Show and scale |

### Stacking, showing and stretching

0.5.0 parent fields:

- `stack = n`: `1` is drawn on top of everything, `2` under it, and so on; parents without `stack` stay below every stacked one, in tree order (frame levels; children stay above their parent). The complete UIs use Settings Window 1, Bag Window 2, other windows 3.
- `showWhen`: `"target"` = only while the player has a target it can attack (`UnitCanAttack("player", "target")`), `"combat"` = only in combat, `"group"` = only in a party or raid. Plain (non-secure) parents only. For the Threat parent the setting `threat.show` overrides it.
- `stretch = "fit"`: a window skin or Settings Window follows the Blizzard window's (or its content's) size, and its `shape` layers stretch with their `nine` pictures so the corners keep their shape. `"scroll"`: fixed size, the content area scrolls. The exporter writes `nine` for every `shape` layer of a `"fit"` parent.

### Template bars

0.5.0. A `bar` layer whose `source` is `quest.progress` (quest objective rows), `aura.time` (buff / debuff bars, fills with the time left) or `meter.row` (meter rows) is **not drawn itself**: the `questlist`, `aura` or `meter` layer of the same parent clones it for every row (its `svg`, `bg`, `line` and `slices`, scaled to the row size). The exporter warns when the parent has no such layer.

### Bag window

0.5.0. A parent of type "Bag Window" is sUIte's own one-bag window (no longer a skin of a Blizzard bag frame): hidden until opened (the B key, the bag buttons and `OpenAllBags` open it), no `replaces` (the addon hides the Blizzard bag frames itself while it is on). Its layer kinds:

| `kind` | Is |
|---|---|
| `bagitems` | the item area: sections stacked top to bottom, each a heading row (kit `row`) and a grid of slots (kit `slot`); scrolls |
| `bagsearch` | the search box (kit `editbox`) |
| `bagmoney` | the money text (or a text with `{bags.money}`) |
| `bagcurrency` | the tracked currencies, icons and counts |
| `bagbar` | the bag slots row inside the window |
| `bagtools` | where the addon puts the sort dropdown, character switcher, location (bags / bank / reagent bank / keys) and settings dropdown, unless the design places its own controls |

`bagsearch`, `bagmoney` and `bagcurrency` carry `size` and `color` when the layer has `text.size` / `text.color`. Designed controls may bind to the `bags.*` keys.

- **Host parent**: any `bag*` layer above makes its parent the one-bag window. That parent should be [hidden until opened](#hidden-until-opened) (`offscreen`) and must not be a [window skin](#window-skins).
- **Missing layers**: without `bagtools` a tools row goes at the top of the item area (with a search box when there is no `bagsearch`); without money / currency layers a footer goes at the bottom; without `bagitems` the item area is the parent's box minus 36 px at the top and 12 px at the bottom.
- The `bags` kind (0.4.0) is now sUIte's own bag bar (slot buttons drawn with the kit's `slot`); the exporter still writes `replaces = { "BagsBar" }` for it.
- `{bags.money}` shows the money in any text. Commands: `/suite bags` (open / close), `/suite bags on|off` (the one-bag on or off).
- `bags.sectionorder`: a comma list of flag keys in the order wanted; a leading `-` turns a flag off. Flag keys: `new`, `junk`, `equipment`, `sets`, `food`, `potions`, `bandages`, `scrolls`, `buffs`, `quest`, `cloth`, `leather`, `metal`, `herbs`, `enchanting`, `gems`, `engineering`, `cooking`, `elemental`, `reagents`, `recipes`, `ammo`, `classreagents`, `keys`, `hearth`, `mounts`, `containers`, `currency`, `misc`.
- The bags, bank, reagent bank and money of every character are remembered in the account-wide saved variable `sUIteBagsDB`. `sUIteBagsDB.colors[reagent|ammo|soul|profession|keys] = "#RRGGBB"` overrides the special-slot ring colours.

### Party and raid frames

The cells of a party or raid parent live in a holder whose visibility a secure state driver sets, so they switch in combat too:

| Parent | Shown |
|---|---|
| Raid Frames, `when = "raid"` (default) | in a raid (`[group:raid] show; hide`) |
| Raid Frames, `when = "always"` | in a raid; and in a party a second set of cells drawn like the raid cells is shown, for the player and `party1`–`party4` (`[group:raid] hide; [group:party] show; hide`) |
| Party Frames | always, except: hidden in a raid when the same design has Raid Frames in use (`[group:raid] hide; show`), and hidden in any group when those Raid Frames have `when = "always"` (`[group] hide; show`) |

While frames are unlocked, all cells are shown so they can be moved.

### Hiding Blizzard frames

While a parent with `hideOthers` (or an older export, see below) is in use, the frames in its `replaces` are moved into a hidden frame (Edit Mode frames are hidden with their `HideBase`, so Edit Mode is not disturbed). They keep their events, so they still work and come back as they were when the design is turned off or `/suite blizzard` shows them again. sUIte watches every frame it hid: when Blizzard gives it a new parent or shows it again (Edit Mode layouts, the classic action bar code), it is hidden again. Frames that are protected can't be moved in combat: they are made invisible (alpha 0) at once and hidden properly when combat ends. sUIte also looks again after login and after Edit Mode layouts change.

### Older exports in sUIte 0.4.0

- **Action bars without `bar`**: the action bar layers of a parent are bars 1, 2, 3... in order, each with its `buttons` (default 12) in one row. The old `count` that every layer carried (it was the parent's number of bars) is ignored, so each layer is one row of normal-sized buttons again.
- **Auras without `filter`**: debuffs when the parent's type is "Debuff Bar" or the layer's name contains "debuff", else buffs.
- **No `hideOthers`**: the parent hides its `replaces` plus the frames its type replaces (Pet Bar, Stance Bar, Micro Menu, Cast Bar, XP Bar, Reputation Bar, Mini Map decorations, Chat Widget buttons, Quest Tracker, Buff Bar, Debuff Bar), plus the Blizzard action bars its action bar layers show, and Blizzard's raid / party frames for raid / party parents.
- A Quest Tracker parent without a `questlist` layer still hides the Blizzard tracker; its texts (`quest.title`...) work as before.

### Custom code

A layer with role *custom* and a `code` property runs a small Lua script in the game. The exporter refuses to export a design whose code uses a blocked name and says which line it is on. The addon checks again before running the code.

**What the code can use**

| Name | What it is |
|---|---|
| `frame` (or `self`) | The layer's own frame, `w` × `h` design pixels, already in place. |
| `width`, `height` | The layer's size. |
| `unit` | The parent's unit (`"player"`, `"party2"` in the second party cell...), or `""`. |
| `Value(id)` | The text of any [text id](#texts), for example `Value("uf.player.health.percent")`. Empty while the value is secret. |
| `CreateFrame(type [, parent])` | `"Frame"`, `"Button"` or `"StatusBar"`. The parent must be `frame` or a frame the code made (default `frame`). No names, and no templates except `"BackdropTemplate"`. |
| `After(seconds, fn)` | Runs `fn` later. |
| `print(...)` | Prints to chat, with the design name in front. |
| Lua | `math`, `string` (no `string.dump`; `string.rep` is capped), `table`, `pairs`, `ipairs`, `next`, `select`, `type`, `tostring`, `tonumber`, `unpack`, `pcall`, `error`, `setmetatable` (not on frames), `date`, `time`, `GetTime`. |
| Game information | Read-only functions such as `UnitName`, `UnitHealth`, `UnitHealthMax`, `UnitPower`, `UnitClass`, `UnitLevel`, `UnitExists`, `UnitAffectingCombat`, `GetZoneText`, `GetMoney`, `GetFramerate`, `GetNetStats`, `InCombatLockdown`, `IsInGroup`, `IsInRaid`. |

Frames, textures and font strings that the code makes (and `frame`) work as usual (`SetPoint`, `SetSize`, `CreateTexture`, `CreateFontString`, `SetText`, `SetScript`, `RegisterEvent`...). The exceptions are `GetParent`, `GetChildren`, `GetRegions`, `GetScript`, `Click`, `EnableKeyboard` and anything with "Attribute" or "Secure" in its name. Text set with `SetText` or `print` loses links, textures and web addresses (colours stay).

**Blocked names** (the exporter refuses them, and so does the addon): `loadstring`, `load`, `dofile`, `require`, `getfenv`, `setfenv`, `getmetatable`, `rawset`, `rawget`, `debug`, `io`, `os`, `_G`, `RunScript`, `SendChatMessage`, `SendAddonMessage`, `ChatThrottleLib`, `C_ChatInfo`, `BNSendWhisper`, `BNSendGameData`, `hooksecurefunc`, `securecall`, `issecure`, `CreateMacro`, `EditMacro`, `SetBinding`, `SetBindingClick`, `SetOverrideBinding`, `SetOverrideBindingClick`, `GuildRoster`, `InviteUnit`, and the words `http` / `https`. Texts in the code may not contain `://`, `www.`, `.exe`, `.dll`, `..\` or `c:\`. Comments are not checked.

**When something goes wrong**: an error in the code or in one of its scripts is caught and shown once in chat. That layer's code then stops until the next `/reload`. Scripts (`OnUpdate`, `OnEvent`...) are timed. If one layer's scripts use more than 30 ms of a second, its `OnUpdate` scripts are switched off and a message says so.

**What the sandbox can't stop**: an endless loop in the code's first run freezes the game until it ends (Lua in WoW can't be interrupted). Also, `("x"):rep(...)` written with `:` uses the real `string.rep`, which isn't capped. Only run code you trust or wrote yourself.

### SVG files

- One SVG per picture. `width`/`height` are the box's size and `viewBox="0 0 w h"` uses box coordinates.
- A bar's `svg`, `bg`, `line` and overlays have the bar layer's size. A slice SVG has the slice box's size.
- Only basic SVG: `path` (M, L, C, Z), `linearGradient`, `radialGradient`, `fill`, `fill-opacity`, `stroke`, `stroke-width`, `stroke-linecap`, `stroke-linejoin`. No CSS, filters, `<text>` or images.
- Path nodes: each segment from node *A* to node *B* becomes `C A.outgoing B.incoming B`. A closed shape ends with `Z`.
- **Line ends** (the shape's `lineCap`, new in `.suiDoc` v6) apply to open lines: 0 = round → `stroke-linecap="round"`, 1 = flat → `butt`, 2 = square → `square`, 3 = **pointed**. SVG has no pointed cap, so a pointed line is drawn with `butt` plus a filled triangle at each end. The triangle is as wide as the line and its tip sits half a line width past the end point. Closed shapes have no ends.
- `<Name>.svg` (the overview) is `design.width` × `design.height`. It has one `<g id="parent-<id>" data-suite-parent="..." data-suite-type="..." data-suite-unit="..." data-suite-group="..." data-suite-count="..." data-suite-offscreen="1">` per parent and one `<g data-suite-layer="..." data-suite-role="..." data-suite-source="..." data-suite-text="..." opacity="...">` per layer (`data-suite-offscreen` and `opacity` only when they apply). Text and custom code layers aren't drawn in it. Parents outside the page are outside the picture too.

---

## Format 1 (older layout folders)

Exports from before sUIte 0.2.0 were separate addon folders next to `sUIte`. They still load and appear in `/suite designs` and `/suite layouts` next to the new designs. They are not turned on by themselves when they show up; tick them in `/suite designs`.

```
sUIte_<ProjectName>/
├── sUIte_<ProjectName>.toc   ← ## Dependencies: sUIte, then layout.lua
├── layout.lua
└── svg/
    └── <parent>_<layer>.svg
```

```lua
sUIte.RegisterLayout((...), {          -- (...) = this folder's name; always write it like this
    format = 1,
    name   = "<Project Name>",
    design = { width = 1920, height = 1080 },
    parents = { <parent>, <parent>, ... },
})
```

One folder may call `RegisterLayout` several times to ship several looks (`sUIte_Presets` does), but then every layout needs its own `id = "..."`.

Coordinates, parents (`id`, `name`, `type`, `unit`, `click`, `replaces`, `x, y, w, h`, `strata`, `alpha`, `layers`) and the SVG rules are the same as in format 2. Format 1 has three layer kinds:

**`kind = "shape"`**: `svg`, or `color` (`#RRGGBB[AA]`) for a plain box.

**`kind = "bar"`**: `bind` (see below), `direction` (`RIGHT`, `LEFT`, `UP`, `DOWN`), `svg` (the full bar, revealed from the start edge), `bg` (drawn behind), `color` / `bgColor` (fallbacks without SVG), `smooth = false` (no animation).

**`kind = "text"`**: `bind` or static `text`, `font`, `size`, `outline`, `color`, `justifyH`, `justifyV`.

**Bindings** have the form `"<unit>.<value>[.<format>]"`, where `unit` means the parent's unit. The addon turns them into format 2 ids (`unit.health.percent` on a player parent becomes `{uf.player.health.percent}`).

| Value | Bar | Text formats |
|---|---|---|
| `health` | yes | *(none)* = `cur / max`, `percent`, `current`, `max`, `full` = `cur / max (69%)` |
| `power` | yes | same as health |
| `xp` (player only) | yes | *(none)* = `cur / max`, `percent` (one decimal), `full` |
| `name` | — | name |
| `level` | — | level (`??` for skull-level units) |

Format 1 ignored `stretch = {...}` and `path = {...}` on layers. Format 2 doesn't use them either (it uses `slices`).
