# sUIte export format — version 2

This is the contract between **sUIte Designer's Export** and the **sUIte** addon. The designer writes it and the addon reads it. Format 2 is new in sUIte 0.2.0. The addon still loads format 1 layout folders; see [Format 1](#format-1-older-layout-folders) at the end.

**sUIte 0.3.0** (Export module 2.1.0) added fields to format 2 without changing its number: any page size (`design`), `offscreen` parents ([hidden until opened](#hidden-until-opened)), `alpha` on layers, the cast bar and XP bar extras (`lag`, `spark`, `rested`) and the `casticon` layer. sUIte 0.2.0 ignores them. The exporter installs or updates the addon in the chosen WoW folder before it writes a design, so the two stay in step (see `sUIteDesigner/objects/modules/sUIteExport/README.md`, "The addon itself").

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
| `group`, `count` | string, number | Group frames: `group` is `party`, `raid`, `boss` or `arena`. The parent is built `count` times, one cell per unit (party/boss/arena in a column, raid in columns of 5). In each cell every id is changed to that cell's unit: `uf.party1.health` becomes `uf.party3.health` in the third cell. |
| `replaces` | list | Global names of Blizzard frames to hide while this parent is in use, for example `{ "PlayerFrame" }`. |
| `slots` | list | What this parent provides, so two designs that provide the same thing can be spotted. See [Slots](#slots-and-conflicts). |
| `settings` | table | Only for a Settings Window: `{ links = { "<parent id>", ... }, sections = { "<section id>", ... } }`. See [Settings window](#settings-window). |
| `click` | bool | `false` turns off clicking for a unit parent. A parent that is only a cast bar is never clickable (see [Cast bars](#cast-bars)). |
| `offscreen` | bool | `true` when every shape of the parent lies outside the page. The parent is [hidden until opened](#hidden-until-opened). `x, y` stay where it was drawn. |
| `x, y, w, h` | numbers | Bounding box. |
| `strata`, `alpha` | | Optional, as in format 1. The exporter doesn't write a parent `alpha`: a parent's opacity is already in its layers' `alpha`. |
| `layers` | list | Its layers, **bottom first**. |

### Layer

All layers have `id`, `name`, `kind`, `x, y, w, h`. Most have `svg`: a path inside the design folder, for example `"parts/player_background.svg"`. Any layer may have `alpha` (0–1, written only below 1): its effective opacity, the layer's `opacity` × its parent's `opacity` / 100, or only the layer's own when it has Limit Break (`opacity.break`). `alpha = 0` is valid: the layer is built and works, but can't be seen.

| `kind` | Made from | Extra fields |
|---|---|---|
| `shape` | a Visual Layer with no role | `svg` |
| `bar` | a layer with role *bar* | see [Bars](#bars) |
| `text` | a layer with role *text* | see [Texts](#texts) |
| `portrait` | role *portrait* | `unit`, `shape` (`circle` or `square`), `svg` (behind), `line` (outline on top) |
| `elite` | role *elite* | `unit`, `svg`: shown only when the unit is elite, rare elite, rare or a world boss |
| `casticon` | role *casticon* | `unit`, `shape` (`circle` or `square`), `svg` (behind), `line` (outline on top): the icon of the spell the unit is casting, clipped to the box. The whole layer is hidden while the unit isn't casting. |
| `minimap` | role *map* / *minimap* | `shape` (`circle` or `square`), `svg`, `line` |
| `actionbar` | role *actionbar* | `count` (rows, 1–8), `buttons` (per row, 1–12), `svg` (behind the buttons) |
| `aura` | role *aura* | `unit`: a row of the unit's buff icons (simple) |
| `meter` | role *meter* | `svg`: a placeholder picture for now |
| `custom` | role *custom* | `code`, optional `svg`. See [Custom code](#custom-code) |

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
| `source` | What it tracks, an id from the designer's `objects/data/bar_sources.txt`: `uf.<unit>.health`, `.power`, `.cast`, `.threat`, `uf.player.xp`, `uf.player.xp.rested`, `uf.player.reputation`, `threat.percent`, `mirror.breath`, `mirror.fatigue`, `meter.row`. |
| `direction` | Used when there are no slices: `RIGHT`, `LEFT`, `UP` or `DOWN`, the way the bar grows. Worked out from the Pathing line's start and end. |
| `preview` | 0–1, how full the bar is drawn in previews (conflict window). |
| `heal`, `absorb` | Present when the bar shows incoming heals / shields (on by default for health bars; designer properties `bar.heal`, `bar.absorb`, `bar.heal.color`, `bar.absorb.color`). A bar without slices also gets `svg` here: the bar shape in that colour. |
| `rested` | XP bars (`uf.player.xp`, designer properties `bar.rested`, `bar.rested.color`): rested XP, drawn behind the fill from the start to *XP + rested XP*. Same form as `heal` (`color`, and `svg` without slices; `slices.rested` with slices). |
| `lag` | Cast bars (source ending in `.cast`, `bar.lag`, `bar.lag.color`): the **Lag Bar**. The part of the cast that your latency eats, drawn over the fill: at the end of the bar for a cast, at the start for a channel (a channel empties towards the start). Its length is the world latency from `GetNetStats()` (home latency if there is none) divided by the cast time. Same form as `heal`; `slices.lag` with slices. |
| `spark` | `true`: a bright line across the bar at the fill edge (`bar.spark`; on by default for cast bars). Hidden while the value is secret. |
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

Other ids: `map.zone`, `map.subzone`, `map.coords`, `minimap.zone`, `clock.time`, `clock.date`, `system.fps`, `system.latency`, `bags.free`, `quest.title`, `quest.objective`, `quest.count`, `chat.tab`, `chat.channel`, `chat.last`, `threat.percent`, `threat.tank`. `meter.dps` and `meter.top` stay empty until sUIte has a damage meter.

Secret values (health in combat, for example) can't be used in calculations, but they can still be shown. The addon builds one format string per text and passes the values to `FontString:SetFormattedText`, which accepts secret values. Values that need math (`health.deficit` without `UnitHealthMissing`, `heal.percent`, `absorb.percent`, `xp.percent`) stay empty while they are secret.

### Slots and conflicts

Several designs can be in use at once (`/suite designs`). A *slot* is something only one parent should provide:

| Slot | Given by |
|---|---|
| `frame.<unit>` | a parent with that `unit` (not group frames) |
| `group.<group>` | a group parent (`group.party`, `group.raid`...) |
| `uf.<unit>.<stat>` (any bar source) | a bar tracking it |
| `actionbar`, `minimap`, `settings` | a parent with an action bar, a minimap or a Settings Window |

When two designs in use share a slot, the addon opens a window that shows both parents next to each other (drawn from their real pictures, scaled down), with a **Use this one** button under each. The choice is saved per slot, and the other parent is hidden. Until the player chooses, the design that was turned on first wins. `/suite conflicts` opens the window again. For format 1 layouts, the slots are worked out from `unit` and the bar bindings.

### Settings window

A parent of type *Settings Window* carries `settings = { links = {...}, sections = {...} }` (designer properties `settings.links` and `settings.sections`, separated by `;`).

- `links`: ids of other parents in the same design. Each gets a row with **Show** and size `-` / `+`. A linked parent that is [hidden until opened](#hidden-until-opened) gets **Open** instead of **Show**.
- `sections`: ids from the designer's `settings_sections.txt`, for example `settings.unit.frames.player.frame` or `settings.maps.mini.map`. A section row shows/hides and resizes every frame in that section. Sections sUIte can't control yet say "coming soon". The sections that work now are the unit frame sections (player, target, target of target, focus, focus target, pet, party, raid, boss, arena), `settings.bars.action.bars`, `settings.maps.mini.map`, `settings.bars.cast.bar`, `settings.bars.xp.bar`, `settings.bars.reputation.bar` and `settings.widgets.custom.elements`, as long as a parent in use belongs to them.

`/suite settings` opens and closes it. The design's pictures form the window. The rows go inside a layer whose name contains "content" (if there is none, inside the window with a margin). A real close button goes over a layer whose name contains "close" (if there is none, a standard one goes top right). The title goes in a layer whose name contains "title". If no Settings Window is in use, `/suite settings` opens a plain window that lists every frame on screen. Changes are saved per character and can't be made in combat.

### Hidden until opened

A parent with `offscreen = true` (every shape outside the page; designers draw settings windows and panels there) is hidden at login. When it is opened it is shown **centred on the page**, and it is closed again at the next login or `/reload`:

- a Settings Window opens with `/suite settings`;
- any other such parent opens from the **Open** box of a Settings Window that links it, or from the plain `/suite settings` window when no Settings Window is in use. A layer whose name contains "close" gets a button that closes it. It can be dragged with the mouse.

The exporter warns about an `offscreen` parent that no Settings Window in the design links.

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
