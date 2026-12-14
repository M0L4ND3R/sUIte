# .suiDoc format 6: line ends and properties

Format 6 adds two things to format 5 (see `build/src/Document.cpp`; `presets/tools/suidoc.py` reads it). Everything else is unchanged and stays little-endian.

## 1. Every object: line ends

After the gradient stops of each object comes:

| Type | Field |
|---|---|
| `uint32` | `lineCap`: 0 Rounded, 1 Flat, 2 Squared, 3 Pointed |

## 2. Every tree item (parent or layer): properties

After the `componentType` string of each tree item comes:

| Type | Field |
|---|---|
| `uint32` | `propCount` |
| `propCount` times | `uint32 keyLength`, the key in UTF-16, `uint32 valueLength`, the value in UTF-16 |

Keys and values are text. An unknown key is kept as it is: it is saved again and copied with its layer. Numbers are written in plain decimal form with a `.` as the decimal point. Colours are `#RRGGBB`. Booleans are `1` or `0`.

## Keys

### Every layer

| Key | Values | Meaning |
|---|---|---|
| `role` | `text`, `portrait`, `elite`, `casticon`, `map`, `minimap`, `actionbar`, `aura`, `chat`, `chatinput`, `questlist`, `button`, `micromenu`, `bags`, `meter`, `custom`, or empty | What the layer is beyond its shape. Empty means a plain picture (Visual Layer) or a bar (Action Layer). The 0.4.0 roles are described under [sUIte 0.4.0](#suite-040--export-220-2026-12-13). |

### Text (`role=text`, a Visual Layer)

The layer's region is the text box. In the designer, its outline is only shown while editing.

| Key | Values | Meaning |
|---|---|---|
| `text.value` | a template | Text with `{id}` tokens, for example `{uf.player.health.current} / {uf.player.health.max}`. Ids come from `objects/data/text_sources.txt`. |
| `text.source` | id | The last item picked in **Shows**, which the dropdown shows. The template is what counts. |
| `text.size` | 6–200 | Font size in design pixels. Default 14. |
| `text.align` | `LEFT`, `CENTER`, `RIGHT` | Default `CENTER`. |
| `text.color` | `#RRGGBB` | Default `#FFFFFF`. |
| `text.outline` | `NONE`, `OUTLINE`, `THICKOUTLINE` | Default `OUTLINE`. |

What a token shows:
- **In edit mode** (its parent, or one of that parent's layers, is selected): `[Label]`, where the label is the last part of the menu path, for example `[Player Name]`.
- **In preview mode:** the sample from the catalogue.
- **In game:** the live value.

### Bar (an Action Layer)

| Key | Values | Meaning |
|---|---|---|
| `bar.source` | id from `objects/data/bar_sources.txt` | What the bar tracks, for example `uf.player.health`. |
| `bar.preview` | 0–1 | Fill in the designer's preview. Default: the catalogue sample. |
| `bar.heal` | `1`/`0` | Show incoming heal after the fill (default `1` for health). |
| `bar.heal.color` | `#RRGGBB` | Default `#2E7D32`. |
| `bar.absorb` | `1`/`0` | Show shields after the heal (default `1` for health). |
| `bar.absorb.color` | `#RRGGBB` | Default `#5AB4F0`. |
| `bar.bg` | `1`/`0` | Draw the empty bar behind (a darker copy of the shape). Default `1`. |

How the bar fills: along the layer's Pathing line, from the first point (green, 0 %) to the last point (red, 100 %). The filled part is every point of the region whose nearest point on the line lies before the current arc length. The cut is square to the line.

### Parametric shapes (any layer)

These keys let the designer rebuild the outline when a parameter changes. The bounding box stays the same.

| Key | Values |
|---|---|
| `shape.kind` | `rect`, `square`, `oval`, `circle`, `rounded`, `squircle`, `recle` (rectangle with fully round ends), `star`, `circlesquare.dr`, `circlesquare.dl`, `circlesquare.ul`, `circlesquare.ur` |
| `shape.points` | 3–100 (`star`) |
| `shape.inner` | 0.1–0.95: the inner radius as a share of the outer radius (`star`, default 0.5) |
| `shape.radius` | corner radius in px (`rounded`) |

`circlesquare.dr` is a circle with its down-right quarter replaced by a square corner. The extra corner point lies level with the circle's bottom point and straight below its right point.

### Portrait, elite icon, map

| Key | Meaning |
|---|---|
| `role=portrait`, `portrait.unit=<unit>` | A unit's 2D portrait, clipped to the region. |
| `role=elite`, `elite.unit=<unit>` | The elite, rare or boss dragon, shown only when the unit has one. |
| `role=map` / `role=minimap` | The map, clipped to the region. `map.shape` is `square`, `circle`, `rounded` or `custom`. |

### Custom Element (`role=custom`)

| Key | Meaning |
|---|---|
| `code` | Lua source. It runs in the addon's sandbox (see `AddOns/sUIte/EXPORT_FORMAT.md`, "Custom code"). The designer refuses code that uses blocked names. |

Blocked names: `loadstring`, `load`, `dofile`, `require`, `getfenv`, `setfenv`, `rawset`, `rawget`, `debug`, `io`, `os`, `_G`, `RunScript`, `SendAddonMessage`, `SendChatMessage`, `ChatThrottleLib`, `http`, `https`, `://`, `www.`, `.exe`, `.dll`, `..\`, `C:\`.

### Parent keys

| Key | Meaning |
|---|---|
| `element.insert` | `parent` or `layers`: how the Element menu adds this file. Only used in `presets/elements`. |
| `unit` | The unit the parent follows (`player`, `target`, ...). The default comes from the frame type. |
| `settings.links` | For a Settings Window: the ids of other parents it controls, separated by `;`. |
| `settings.sections` | For a Settings Window: the ids of the sections it holds (`objects/data/settings_sections.txt`), separated by `;`. |
| `actionbar.count` | Not used since Export 2.2.0 (each action bar layer is one bar; see `actionbar.bar`). Old files keep it; the exporter ignores it. |
| `actionbar.buttons` | Buttons per bar, 1–12. Default 12. Since 2.2.0 it is the default of the parent's action bar layers. |
| `group.count` | For Party, Raid, Boss and Arena frames: how many unit cells. |

## Element folders

Folders can nest up to three levels: `presets/elements/<Category>/<Sub-category>/<Entry>.suiDoc`. The parent's `element.insert` key decides whether the entry adds a new parent or adds its layers to the selected parent. Files without that key use the old rule: a group name containing "Frame", "Window" or "Widget" adds a new parent.

## Export, Share and Presets (toolbar)

- **Export** saves a snapshot of the document to `objects/cache/export_snapshot.suiDoc` and runs the export module's `suite.export` command with the snapshot path and the document path. The module asks for the WoW Forever folder, finds `Interface/AddOns/sUIte/Designs`, and lets you name the `.svg`. Without the module, only a plain SVG picture is saved.
- **Share** packs the project (not an export) into `share/<Name>/`, as `design.suiDoc`, `thumbnail.png` (the whole design in preview mode, 960x540) and `info.txt` (name, format, date, author, description, parents). This is the package format the presets store will read.
- **Presets** lists packages on this computer: `presets/store/<Name>/design.suiDoc` (downloaded ones) and `share/<Name>/design.suiDoc` (your own). The online store, with designs fetched from a shared repository, is not built yet. The menu says "coming soon".

## Command line

- `sUIteDesigner.exe <design.suiDoc>` opens that design.
- `sUIteDesigner.exe --thumbnail <design.suiDoc> <picture.png> [width height]` writes a preview picture of the design and exits. Exit code 0 means it worked. The `presets/tools` scripts use this to check Element files.
- `sUIteDesigner.exe --icons <picture.png>` draws every toolbar icon large and at button size, plus one help bubble, and exits. Use it to check icon files.

## Toolbar icons and help bubbles

- Toolbar buttons show icons instead of text. The icons are SVG files in `objects/ui/icons/<name>.svg` (viewBox `0 0 32 32`). The designer draws them with Direct2D, so they stay sharp at any size.
- `presets/tools/make_icons.py` writes the shipped icons. The designs follow the pixel sheet `Vector_Icon_Sheet.svg`.
- The designer reads only part of SVG:
  - elements: `path` (M L H V C S Q T Z), `circle`, `ellipse`, `rect` (rx), `line`, `polyline`, `polygon`;
  - attributes: fill, stroke, stroke-width, stroke-linecap, stroke-linejoin, stroke-dasharray, opacity, fill-rule.
  - It skips groups, transforms and arcs.
- The keys a toolbar `.sui` file can have:
  - `icon=` names the SVG file;
  - `tip=` is the text in the help bubble;
  - `name=` is the bubble title, if it should differ from `label`.

  A button whose icon file is missing shows its label instead.
- The bubble appears when the pointer rests on a button for about half a second. It appears straight away when you move from one button to the next.
- **Help** turns the bubbles on and off. The choice is kept in `objects/cache/ui_state.txt`, which is not in git.

## Format 7: document properties (2026-12-12)

Format 7 is format 6 plus one block at the very end of the file, after the last tree item:

| Type | Field |
|---|---|
| `uint32` | `docPropCount` |
| `docPropCount` times | `uint32 keyLength`, the key in UTF-16, `uint32 valueLength`, the value in UTF-16 (same as tree item properties) |

Readers accept 4–8 (format 8: see "Format 8: nested parents" below). A file without the block (format 6 or older) means 1920 x 1080, 16:9.

| Key | Values | Meaning |
|---|---|---|
| `screen.res` | `480`, `720`, `1080`, `1440`, `2160`, `4320`, `8640` | The resolution picked above the canvas (480p, 720p, 1080p, 2K, 4K, 8K, 16K). It is the screen height in pixels. |
| `screen.aspect` | `W:H`, for example `16:9`, `21:9`, `32:9`, `4:3`, `9:16` | The aspect ratio picked above the canvas. |
| `screen.width`, `screen.height` | pixels | The in-game screen bounds on the canvas (height = `screen.res`, width = height x aspect, rounded to even). **Readers use these two.** The exporter writes the page at this size and the addon scales the page to the real screen. |

Changing the resolution scales the whole design with it, so it looks the same. Changing the aspect ratio only changes the width of the bounds.

## Opacity (any parent or layer)

| Key | Values | Meaning |
|---|---|---|
| `opacity` | 0–100 | Default 100. On a parent, it scales every layer in it. |
| `opacity.break` | `1`/`0` | **Limit Break**, layers only. Off: the layer shows at `layer x parent / 100`, so it can never be more visible than its parent. On: the layer ignores the parent's opacity and uses its own. The checkbox is only shown while the parent is below 100. |

Effective alpha of a layer = `opacity.break == 1 ? layer : layer * parent / 100` (as 0–1: divide by 100).

## Cast bars, XP bars (Action Layers)

| Key | Values | Meaning |
|---|---|---|
| `bar.lag` | `1`/`0` | **Lag Bar** (like Quartz): the part at the end of a cast that your latency eats, drawn over the end of the bar. Default `1` when `bar.source` ends in `.cast`. |
| `bar.lag.color` | `#RRGGBB` | Default `#B03A2E`. |
| `bar.spark` | `1`/`0` | A bright line at the fill edge. Default `1` for cast bars, `0` otherwise. |
| `bar.rested` | `1`/`0` | XP bars: show rested XP after the fill. Default `1` when `bar.source` is `uf.player.xp`. |
| `bar.rested.color` | `#RRGGBB` | Default `#4C8DFF`. |

### New layer role

| Key | Meaning |
|---|---|
| `role=casticon`, `casticon.unit=<unit>` | The icon of the spell the unit is casting, clipped to the region. Hidden when it isn't casting. |

## Hidden until opened

A parent whose shapes all lie **outside** the screen bounds is not on screen at the start. Settings windows and other panels that should not always be visible are drawn there. In game, the addon hides such a parent at login and shows it centred on the screen when it is opened (a Settings Window opens with `/suite settings` and from its links; other parents open from a Settings Window that links them).

## Complete UIs (Presets)

Complete, ready-to-export UIs are packages in `presets/store/<Name>/` (`design.suiDoc`, `thumbnail.png`, `info.txt`). **Presets** opens them as a project. They are built by `presets/tools/make_full_uis.py`.

## Designer: Frames / Layers tree and the Canvas title row (2026-12-12)

- **Eye** (right end of every row): shows or hides a parent or layer. Hiding a parent hides all its layers. One undo step. Since Export 2.2.0, hidden items are exported too: Export first asks whether to switch them off in game (see [sUIte 0.4.0](#suite-040--export-220-2026-12-13)).
- **Fold** (the arrow before a parent's name): folds the parent's layers away. A folded parent shows how many layers it holds. Folding is not saved in the file.
- **Scrolling**: the mouse wheel over the tree scrolls it; a scroll bar appears when the rows don't fit. Selecting something on the canvas scrolls its row into view.
- **Move a layer**: drag a layer row onto a parent row (it becomes that parent's first layer) or between two layers (upper or lower half of a row). Its shapes go with it and their drawing order follows the tree. A name that is already used in the new parent gets a number. Esc cancels. One undo step.
- **Code / Preview** (Canvas title row): texts show their tokens (`[Player Name]`) or the sample values (`Aileena Falanaar`). Thumbnails always use Preview.
- **Resolution** and **Aspect** (Canvas title row): set `screen.res`, `screen.aspect`, `screen.width` and `screen.height` (format 7, see above). The list holds 480p, 720p, 1080p, 2K (1440p), 4K, 8K and 16K, and the ratios 4:3, 5:4, 3:2, 1:1, 16:10, 16:9, 17:9, 21:9 (64:27 and 43:18), 24:10, 32:10, 32:9, 48:9, 48:10 and portrait 9:16, 10:16, 3:4.
- **Options > Hide other layers while editing**: while a layer is selected, the other layers of its parent are not drawn. The choice is kept in `objects/cache/ui_state.txt` (`solo_layers`), as is Code / Preview (`text_code`).
- **Properties**:
  - Opacity (parents and layers).
  - Limit Break (layers, only while the parent is below 100 %).
  - Lag Bar and its colour (cast bars).
  - Spark (bars).
  - Rested XP and its colour (XP bars).
  - "Cast icon of" (`role=casticon`).

## sUIte 0.4.0 / Export 2.2.0 (2026-12-13)

The keys below are new. The exporter writes them into `layout.lua` (format 2, `AddOns/sUIte/EXPORT_FORMAT.md`); older addons ignore them.

### Parent keys

| Key | Values | Default | Meaning |
|---|---|---|---|
| `hide.others` | `1`/`0` | `1` | **Hide other elements like this** (In game). On: the Blizzard frames this parent replaces are hidden in game (`replaces`), and another sUIte design that provides the same thing gives way to it. Off: Blizzard's frames stay (`hideOthers = false`, no `replaces`). |
| `skin.frame` | Blizzard frame names separated by `;` | the frame type's | **Window skin**: the parent is drawn behind that Blizzard window whenever it opens (the first name that exists in game wins). Empty: the frame type's default (Character Window → `CharacterFrame`, ...). Picked in **Skins window** or typed in **Frames**. |
| `skin.strip` | `1`/`0` | `1` | Hide the Blizzard window's own background art (its buttons and content stay). |
| `group.when` | `raid`, `always` | `raid` | Raid Frames only: show only in a raid, or in a party and in a raid. |

The **Window skin** rows are shown for the window frame types (Game Menu, Character Window, Spellbook, Talents, Legacy Window, Quest Log, Social Window, Guild Window, Group Finder, PvP Window, Collections, Achievements, Calendar, Bag Window, Bank, Mail, Merchant, Auction House, Trade, Gossip, Quest Dialog, Loot Window, Professions, Macros, Game Settings, Dungeon Journal, Dressing Room, Inspect, Help, Stable, Trainer), Map and Custom Window. Windows are drawn outside the page, like the Settings Window. Legacy Window and Custom Window have no default frame: without `skin.frame` they are plain windows that are hidden until opened.

New frame types (`objects/data/frame_types.txt`): Bars/Micro Menu, Bars/Bag Bar, Widgets/Healing Meter and the windows above. New settings sections: `settings.bars.micro.menu`, `settings.bars.bag.bar`, `settings.widgets.healing.meter`, `settings.windows.skins`. New text id: `meter.title` (meter mode and segment, "Damage - Current").

### Layer keys

| Key | Values | Default | Meaning |
|---|---|---|---|
| `actionbar.bar` | `1`–`8`, `pet`, `stance` | the next free bar | `role=actionbar`: which Blizzard bar this row is. 1 main, 2 bottom left, 3 bottom right, 4 right, 5 right 2, 6–8 the extra bars. Without it the first action bar layer of the parent is bar 1, the second bar 2, ... (in a Pet Bar or Stance Bar parent: `pet` / `stance`). |
| `actionbar.buttons` | 1–12 | the parent's `actionbar.buttons`, else 12 | Buttons in this row. |
| `actionbar.rows` | 1–12 | 1 | Rows the buttons are laid out in. |
| `aura.filter` | `HELPFUL`, `HARMFUL` | automatic | `role=aura`: buffs or debuffs. Automatic: debuffs in a Debuff Bar parent or a layer whose name contains "debuff", buffs otherwise. |
| `aura.count` | 1–40 | fills the box | Most icons shown. Default: as many square icons (the box height) as fit in the box with a 2 px gap. |
| `aura.unit` | a unit | the parent's unit, else `player` | Whose auras. |
| `button.action` | `settings`, `menu`, `character`, `spellbook`, `talents`, `questlog`, `worldmap`, `social`, `guild`, `lfg`, `pvp`, `collections`, `achievements`, `calendar`, `bags`, `macros`, `keybinds`, `help`, `shop`, `close`, `open:<parent>` or `open` | a guess from the layer name ("Close", "Bag", ...), else `settings` | `role=button`: what clicking the layer does. `close` closes the parent it is in. `open:<parent>` opens a hidden-until-opened parent: the parent's tree id, its name, or picked in **Opens** (`button.action=open` + `button.open=<tree id>`). The exporter writes the exported parent id (`open:old_window`). |
| `button.open` | a parent's tree id | | The parent **Opens** picks when `button.action=open`. |
| `meter.mode` | `damage`, `healing`, `dps`, `hps`, `taken`, `threat` | from the frame type | `role=meter`: Healing Meter → `healing`, Threat Meter → `threat`, otherwise `damage`. |
| `meter.rows` | 1–40 | 8 | Rows of bars. |
| `text.size`, `text.color` | | 12, `#E6EDF3` | `role=questlist`: font size and objective colour of the quest list. |

Roles without extra keys: `chat` (the real Blizzard chat is moved into the box), `chatinput` (the chat edit box), `questlist` (every quest in the log, grouped by zone), `micromenu` (the real micro buttons), `bags` (the real bag buttons).

### Hidden elements and Export

Before the Export window opens, the exporter lists the parents and layers whose eye is closed (a layer inside a hidden parent is covered by the parent) and asks: "*A* and *B* are hidden here. Do you want to deactivate them in-game too?" (more than six names: the first five and "and N more"). **Yes**: they are exported with `disabled = true` (built but off; a disabled parent can be turned on in the settings window). **No**: they are exported as normal and shown in game. The eye state is the tree item's `visible` byte in the snapshot (`objects/cache/export_snapshot.suiDoc`). Silent test mode asks nothing and answers No (`--disable-hidden` answers Yes).

## sUIte 0.5.0 / Export 2.3.0 (2026-12-13)

New keys. The exporter writes them into `layout.lua` (format 2, `AddOns/sUIte/EXPORT_FORMAT.md`, "sUIte 0.5.0"); older addons ignore them.

### Parent keys

| Key | Values | Default | Meaning |
|---|---|---|---|
| `stack.level` | a whole number from 1, or empty | empty (automatic) | **Stack level (1 = on top)** (In game). `stack = n`: 1 is drawn on top of everything, 2 under it... Parents without one stay below every stacked parent. |
| `show.when` | `always`, `target`, `combat`, `group` | `always` | **Shown** (In game): always, only with an enemy target, only in combat, only in a party or raid. `showWhen` (not written for always). Plain parents only. |
| `stretch` | `none`, `fit`, `scroll` | `fit` for windows, else `none` | **Stretch** (Window size; shown for Settings Window, Bag Window, the window skins, Custom / Legacy Window and Map). `fit`: the window follows the Blizzard window's size and every shape layer gets a nine-slice picture (`nine`), corners keep their shape. `scroll`: fixed size, the content scrolls. |

The **Bag Window** frame type is now sUIte's own one-bag window, not a window skin: it has no default `skin.frame` and the Window skin rows are no longer shown for it.

### Layer keys

| Key | Values | Default | Meaning |
|---|---|---|---|
| `style.part` | `panel`, `inset`, `titlebar`, `close`, `button`, `button.hover`, `checkbox`, `checkbox.tick`, `slider.track`, `slider.fill`, `slider.knob`, `dropdown`, `dropdown.arrow`, `menu`, `menu.highlight`, `tab`, `tab.selected`, `scrollbar.track`, `scrollbar.thumb`, `editbox`, `slot`, `slot.border`, `tooltip`, `row`, `row.alt` | empty | **Style part** (Style kit; any layer): this layer's picture is that part of the design's style kit, the look of every control sUIte draws or reskins. The Settings Window's layers come first; the first layer of a part wins. Without any `style.part` in the design the exporter works the parts out from the Settings Window's controls. |
| `style.margin` | `L,T,R,B` in px, or one number | min(24, 30 % of the side) | **Corners**: the nine-slice corner sizes of this layer's picture (style parts and shapes of a `stretch=fit` parent). |
| `control.kind` | `toggle`, `slider`, `dropdown`, `tab`, `page`, `scroll`, `list`, `value` | empty | **Control** (any layer): the layer is part of a control that works in game. Layers with the same kind and `control.bind` form one control. |
| `control.bind` | a setting key (`objects/data/setting_keys.txt`), a page name (tab, page), or `frames` / `profiles` (list) | | **Setting** (a menu of every key, plus **Setting key** to type one), **Page name**, or **Lists**. |
| `control.part` | `box`, `on`, `off`, `track`, `fill`, `knob`, `text`, `selected`, `arrow`, `row` | `box` | **Part**: which piece of the control this layer is (box = the click area). |
| `control.options` | `value=Label\|value=Label` | the key's own choices | **Choices** of a dropdown. |
| `control.page` | a page name | empty | **Shown on page**: the layer only shows while that page (tab) is selected. Any layer. |
| `bar.segments` | 0–20 | 0 | **Segments** (bars): tick lines dividing the bar into n parts (`segments`). |
| `aura.style` | `bars`, `icons` | `bars` | **Look** (`role=aura`): one bar row per aura (cloning the parent's `aura.time` bar) or icons. |
| `quest.bars` | `1`/`0` | `1` | **Progress bars for objectives** (`role=questlist`): `bars = true/false`. |
| `text.name` | `setting`, `full`, `first`, `last` | `setting` | **Names shown as** (`role=text`): how `{uf.<unit>.name}` is cut; `setting` follows the `names.format` setting. `nameFormat` (not written for setting). |
| `meter.mode` | `damage`, `dps`, `taken`, `healing`, `hps`, `mitigation`, `utility`, `impaired` | from the frame type | Now **Meter starts with**: the default of the `meter.mode` setting (one meter for every mode; `threat` from older files is still exported). |
| `button.action` | adds `reset`, `ok`, `cancel`, `profile` / `profile:<name>` | | Settings window buttons. The name guess also knows "Reset" / "Default", "Cancel" and "OK". |
| `button.profile` | a profile name | | **Profile name** when `button.action=profile` (exported as `profile:<name>`). |
| `role` | adds `bagitems`, `bagsearch`, `bagmoney`, `bagcurrency`, `bagbar`, `bagtools` | | **Use as > Bag window**: the one-bag window's item area, search box, money, currencies, bag slots row and toolbar area. `bagsearch` / `bagmoney` / `bagcurrency` also take `text.size` / `text.color` (exported when set). |

New catalogue entries (`presets/tools/make_sources.py`): `objects/data/setting_keys.txt` (every setting key: `Section/Label|key|spec`, spec `bool;<default>`, `number;<default>;<min>;<max>;<step>`, `choice;<default>;<value>=<Label>,...` or `string;<default>`); text sources **Settings > ...** (`{setting:<key>}`, previewed as the default's label), **Controls > Slider Value** (`{value}`) and **List Row Label** (`{row.label}`), **Bags > Money** (`{bags.money}`); bar sources `quest.progress` (Quest Log) and `aura.time` (Buffs and Debuffs): template bars, cloned per row by the parent's quest list / aura row, not drawn themselves.

### Designer

- **Stretch** tool: works on Action Layers as before, and now also on window parents (Settings Window, Bag Window, the window skins, Custom / Legacy Window, Map; `IsWindowType` in `build/src/Props.cpp`) and their Visual Layers. With a window parent selected, a click inside the window stretches all of its shapes at once.
- Dropdown labels: a `/` nests an entry in a sub-menu ("Bag window/Search box"); a ` / ` with spaces on both sides stays part of the text ("Elite / rare icon").
- The Opacity rows moved below Look (order 46–48) to make room for the Style kit (30–32) and Control (33–39) rows.

## Format 8: nested parents (sUIte 0.6.0 / Export 2.4.0, 2026-12-14)

Format 8 has exactly the bytes of format 7. What changed is a rule: a **parent's `parentId` may be another parent** (any depth). Format 7 and older required it to be 0. The designer writes 8 for every saved file. It reads 4–8, and it also accepts nesting in a file that says 7 (presets written by hand). A parent whose `parentId` names a missing item, a layer, or forms a loop is put back at the top level when the file is read. Layers still always sit in a parent. The exporter reads 4–8.

- Tree order: the tree is shown depth first. Siblings (layers and nested parents of one parent, mixed) keep their order in the file. A parent's layers and the parents inside it need not stand next to it in the file.
- A **group parent** is a parent that holds at least one parent. It needs no layers of its own (it may have some, and they are exported as a normal parent). Presets give group parents the frame type `Group` (frame type catalogue: **Groups > Group**). The designer and exporter recognise a group by what it contains, not by its type, so any type works.
- Hiding (eye), opacity (multiplied down the whole chain), selecting (everything inside it) and removing a parent cover everything inside it. Copy / Paste of a group parent copies the whole subtree.
- Tree: drag a parent onto a parent to put it inside. The upper third of a parent row puts it **before** that parent, at the same level. The rest of the row puts it **first inside** that parent. Drop it on a layer row to place it beside that layer. Drop it below the last row to move it to the **top level**. A parent can't go inside itself or inside a parent within it. Folding a parent hides everything inside it. The shapes of a moved parent are drawn just before the shapes of the next layer in the tree.

### Parent keys (sUIte 0.6.0)

| Key | Values | Default | Meaning |
|---|---|---|---|
| `pack.kind` | `UI`, `UF Pack`, `Action Bar Pack`, `Widget Pack`, `Window Pack`, `Map Pack`, `Chat Pack`, `Bag Pack`, `Other` | empty | **Pack** (shown for group parents only): what the group is shared and offered as in game. The addon's design chooser offers every pack as one click. **Share gate:** sharing (Share button, and later uploading) is refused until every **top-level** group parent has one. The status line names the groups that lack it (`Document::ShareBlockers`, `ShareGate` in App.cpp). Export still works without one: a top-level group then counts as `UI` (with a warning) and a nested one as `Other`. |

### Layer keys (sUIte 0.6.0)

| Key | Values | Default | Meaning |
|---|---|---|---|
| `bar.color` | `auto`, `static` | `auto` for `uf.<unit>.power` and `uf.<unit>.health` bars | **Colour** (power and health bars only). Power bars on `auto` are coloured by power type. Health bars on `auto` go from green through yellow to red with the health %. `static` keeps the drawn colour. Exported as `colorMode`, together with colour variants of the fill picture (see EXPORT_FORMAT.md). |
| `bar.segments` | 0–20 | **10 for `uf.player.xp`**, else 0 | Unchanged, except that the player's XP bar now has 10 segments by default. Set it to 0 to turn them off. XP bars always export `segments`, so an explicit 0 is kept. |
| `collapse` | `none`, `nostance`, `nopet`, `empty` | `none` | **Collapse > Left out** (any layer). In game the layer is left out and its parent shrinks when there is no stance bar (no forms or stances learned), no pet, or nothing to show. Layers below it move up by its height plus the gap. Use it with Stretch on the parent. `collapse` (not written for none). |
| `role` | adds `cooldowns` | | **Use as > Cooldowns**: sUIte's cooldown tracker (the player's spells with a cooldown over 1.5 s, kit slots, time text). Setting `cooldowns.enabled`, default off. |
| `cooldowns.size`, `cooldowns.gap` | px | addon's | **Icon size** (0 = automatic) and **Gap between icons** of a `cooldowns` layer (`size`, `gap`). |

Catalogue entries: text sources `uf.player.xp.full` ("27.4K / 100K (27.4%)  Rested 15K (15%)") and `uf.player.xp.rested.percent`. Setting keys `unitframes.powercolor` and `unitframes.healthgradient` (bool, default true), `cooldowns.enabled` (bool, default false), `chat.timestamps` (bool, default false). `xp.segments` now defaults to 10. Frame type `Group`.

Option-row conditions (`when=`) added for these rows: `group=1` (the selected parent holds parents), `colorbar=1` (a power or health bar), `toplevel=1` (the item is at the top level).
