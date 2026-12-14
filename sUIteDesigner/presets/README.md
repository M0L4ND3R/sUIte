# Presets

Two kinds of ready-made designs live here:
- **`elements/`**: the parts in the **Element** menu (see *The Element menu* below).
- **`frames/`**: templates that fill an empty frame when you press a frame type (see *Templates* below).
- **`store/`**: complete, ready-to-export UIs (*Blade UI*, *Arc UI*, *Skewed UI*, *Circled UI*), opened from **Presets**. Each is `design.suiDoc` + `thumbnail.png` + `info.txt`, written by `tools/make_full_uis.py` (see *The complete UIs* below).

## The Element menu

Press **Element** in the toolbar. Each folder in `presets/elements/` is a group in the menu (folders can nest: `<Category>/<Sub-category>/<Entry>.suiDoc`), and each `.suiDoc` file is an entry. The menu is read again every time it opens, so new files show up straight away.

| Category | Entries | Where it goes |
|---|---|---|
| Frames | Unit Frames: Player and Target (four styles each: *Blade*, *Arc*, *Skewed* and *Circled*, each with portrait, health with heal and shield, resource, a cast bar with lag bar and spark, spell icon, name, guild, level and every number; the player also has an XP bar), the complete-UI versions (Player with cast bar, stance buttons (`collapse` nostance) and the one XP bar inside; Target with its cast bar inside), Target of Target, Focus, Focus Target, Pet. Group Frames: Party, Raid (plain, and a compact 72 x 36 cell per family: *Blade* and *Skewed* Grid2-style cells, *Arc* a round portrait with a resource arc left and a health arc right, *Circled* rings that nearly close round the portrait), Boss, Arena. A group parent is **one cell**: the addon builds it once per unit (party/boss/arena in a column, raid in columns of 5, 4 px apart) | A new Parent |
| Bars | Per unit (Player, Target, Focus, Pet): Health, Resource (both `bar.color` auto), Cast, Threat, XP (rested XP drawn inside, `bar.segments` 10), Reputation in several shapes (Straight, Skewed, Chevron, Tapered, Blade, Arc, Ring, Half Ring). Row Templates: Quest Progress (`quest.progress`), Aura Time (`aura.time`) and Meter Row (`meter.row`) bars per family (not drawn themselves: the quest list, aura or meter in the same parent clones them per row) | The selected Parent |
| Texts | Normal Text Field; unit texts (name, guild, level, health # / % / with heal and shield, resource, XP # / % / rested # / rested %, and all of them in one `{uf.player.xp.full}`, cast, ...); quest and map texts; system texts (clock, FPS, ...) | The selected Parent |
| Icons and Portraits | Portraits (circle, circle-square DR/DL/UL/UR, squircle, square), Elite, Rare and Boss icons | The selected Parent |
| Widgets | Maps (mini map circle/square/squircle/rounded, detached mini map, world map), Quest Tracker (a `questlist` layer), Chat (sUIte's own chat: ONE `chat` layer filling the box, its tabs drawn inside, and ONE `chatinput`; no decorative tabs), Bars (action bars: bar 1, bars 1-3, side bars 4 and 5, pet bar (`collapse` nopet), stance bar (`collapse` nostance); micro menu, bag bar, cast bar, reputation bar (no separate XP Bar parent since 0.6: the one XP bar lives in the Player Frame), buffs and debuffs as bars per family (`aura.style` bars with an `aura.time` template) or as icons), Quest Tracker per family (with progress bars), Meters (ONE Meter per family, the mode chosen in game; Threat per family for under the target, `show.when` target; a threat gauge), Clock | A new Parent |
| Windows | Settings Window per family (every style part, a page of working controls per section), Bag Window per family (the one-bag), Custom Window, and Window Skins: one for every Blizzard window type (Game Menu, Character Window, Spellbook, ... Trainer; `stretch` fit). Settings Window, Bag Window and skins are drawn outside the page (hidden until opened) | A new Parent |
| Shapes | Square, Rectangle, Rounded Rectangle, Squircle, Recle, Oval, Circle, Star, Circle-square DR/DL/UL/UR, plus a few free shapes and lines | The selected Parent |
| Custom | Custom Element (a new parent) and Custom Code Layer | as named |

How the files are built (so they behave like things you made yourself):
- Every bar is an **Action Layer** with its Region and a **Pathing line** (start and end on the outline); the designer bends the line through the middle of the shape when the file is loaded. Bars carry `bar.source`.
- Texts, portraits, elite icons, maps, action bars, auras, meters, chat, quest lists, buttons, micro menu, bags and custom code are Visual Layers with a `role` and their keys (see `docs/props_v6.md` and the export contract 0.4).
- An action bar layer is ONE Blizzard bar: `actionbar.bar` (1-8, `pet`, `stance`), `actionbar.buttons`, `actionbar.rows`. Parents don't carry `actionbar.count`.
- Every `uf.*.health` and `uf.*.power` bar carries `bar.color` auto (in game: health green to yellow to red, resource bars in the power type's colour).
- Parametric shapes carry `shape.kind` (and `shape.points` for stars), so the Shape dropdown and the Star points slider keep working.
- The Parent's `element.insert` key (`parent` or `layers`) decides how the entry is added. Digits and a space at the start of a folder or file name only set the order.
- Add your own: design it, press **Save As** and save it into a group folder (*Open the Elements folder* at the bottom of the menu).

## The complete UIs (store)

Each UI is sized for a normal 1920 x 1080 game screen and keeps its family's look (Blade: chamfered cuts, ice blue; Arc: bowed tops, round portraits, teal; Skewed: one slant, gold fins; Circled: pills and rings, violet). Layout of sUIte 0.5.0, with the 0.6.0 changes:

| Where | Parents (type) | Placement |
|---|---|---|
| Unit frames | Player Frame (with the player's cast bar with lag bar, spark and spell icon, the stance/form strip (`actionbar.bar` stance, 10 small buttons, `collapse` nostance: without stances or forms it is removed and the XP plate under it moves up, so the frame gets shorter) and the ONE XP bar of the UI (rested XP, `bar.segments` 10, the text `{uf.player.xp.full}`: numbers, %, rested number and rested %) INSIDE it; health and resource bars `bar.color` auto), Target Frame (with the target's cast bar inside), Pet Bar (`pet`; every layer `collapse` nopet, so it only takes space with a pet), Pet Frame, Target of Target, Threat (type Threat Meter, `show.when` target, its own name "Threat", a threat bar and percent), Focus Frame | Player Frame starts just right of the chat (x 352, y 764, at most 300 x 156); Target Frame mirrored (right edge 1568, same top). Pet Bar right above the Player Frame, Pet Frame above the Pet Bar; Target of Target right above the Target Frame, Threat right under it. Nothing beside either frame in its band. Frame texts 10-13 px, every name text has `text.name` setting (the `names.format` setting) |
| Left | Raid Frames (`group.count` 40, `group.when` raid: one compact cell), Party Frames (one cell, 4 members), Chat Widget (one `chat` layer filling the box, tabs drawn inside by the addon, + one `chatinput`; no fake tabs) | chat 338 x 334 at (6, 742) |
| Bottom | Action Bars (bars 1, 2, 3 stacked in the centre, 556 x 50 = 12 buttons of 42 px, rows at y 920, 974, 1028), Micro Menu (`micromenu`, under the Player Frame, an accent outline; nothing else may touch its box), Bag Bar (`bags`, under the Target Frame) | the bars sit between the two frames' columns, under their bands |
| Right | Mini Map (164 px, with the settings gear left of the zone plate), Buffs and Debuffs as bars (`aura.style` bars, Elkano's Buff Bars style: rows top to bottom, icon beside, an `aura.time` template bar in the family shape), Quest Tracker (`questlist` with `quest.bars` 1 and a `quest.progress` template bar: curved for Arc/Circled, skewed for Blade/Skewed), Side Bars (bars 5 and 4, vertical, under the mini map), Meter (type Damage Meter: ONE meter; click its title in game to choose Current Damage / DPS / Damage Taken / Healing / HPS / Mitigation / Utility / Time Spent Movement Impaired; rows cloned from a `meter.row` template) | meter 340 x 206 bottom right, under the target's band |
| Packs | One top-level group parent per UI ("Blade UI", ...; `pack.kind` UI) holding nested groups: UF Pack (player, target, ToT, focus, pet, party, raid, threat), Action Bar Pack (bars 1-3, side bars 4-5, pet bar; the stance strip is in the Player Frame), Widget Pack (buffs, debuffs, quest tracker, meter, micro menu, bag bar), Map Pack (mini map), Chat Pack (chat), Window Pack (Settings Window, Bag Window, World Map, every skin). The file is format 8 (nested parents); `SUITE_NEST=0 python make_full_uis.py` writes the old flat file instead | the groups have no layers |
| Outside the page | Settings Window (stack 1), Bag Window (stack 2), World Map and one skin parent per Blizzard window type (stack 3, `stretch` fit) | see below |

**The Settings Window is the master of the look.** It carries every style part (`style.part`: panel, inset, titlebar, close, button, button.hover, checkbox, checkbox.tick, slider.track/fill/knob, dropdown, dropdown.arrow, menu, menu.highlight, tab, tab.selected, scrollbar.track/thumb, editbox, slot, slot.border, tooltip, row, row.alt) and has a sidebar tab (`control.kind` tab) per section: General, Unit Frames (0.6: also `unitframes.powercolor` and `unitframes.healthgradient`), Names, Cast Bars, XP Bar (`xp.segments` default 10), Action Bars, Buffs & Debuffs, Threat, Meter, Chat, Quest Tracker, Micro Menu, Bags, Frames, Profiles. Each page (`control.page`, with its own `page` background) holds working controls bound to every setting key (toggles: box + tick + label; sliders: track + fill + knob + `{setting:<key>}`; dropdowns: box + `{setting:<key>}` + arrow, with `control.options`; `value` texts for the two string keys). The Bags page is longer than the window and has a `scroll` layer; the Frames page has a `list` bound to `frames` (row template: `{row.label}`, a Show toggle `row.show`, a size slider `row.scale`), the Profiles page a `list` bound to `profiles`. Buttons: Close (`close`), OK (`ok`), Cancel (`cancel`), Reset (`reset`). Kit parts that never show in the window (menu, tooltip, slot, scrollbar, editbox, ...) lie on a page without a tab ("Style Kit"), so only the exporter reads them. In the designer the pages lie on top of each other; General (the first tab) is drawn on top.

Every other window is built from the same chrome (the Settings Window's plate, title bar, close button and inset): the window skins (Game Menu 200 x 300, Character 338 x 424, Auction House 800 x 538, Game Settings 1000 x 700, ...; `skin.frame` empty so the exporter uses the type's default frames), the World Map and the **Bag Window** (sUIte's one-bag, not a skin: `bagsearch`, `bagtools`, `bagitems`, `bagbar`, `bagcurrency`, `bagmoney`, title and close).

`make_full_uis.py` checks every UI after writing it: each Action Layer has its Region and Pathing line; every on-page parent lies on the page and no shape of one covers a shape of another (group parents count with their whole grid; template bars left out); windows lie fully outside; the layout rules above (Player Frame beside the chat, Target Frame mirrored, nothing left or right of either in its band, cast/XP/stance inside the Player Frame, the target cast bar inside the Target Frame, no separate XP/Stance/Cast Bar or Healing Meter parents, Pet Bar and Pet Frame above the player, Target of Target above and Threat under the target, bars 1-3 between the columns under the bands, 42 px buttons); action bar numbers (1-5, pet, stance); buffs `HELPFUL` / debuffs `HARMFUL` in bar style with an `aura.time` template; the quest list with `quest.bars` and a `quest.progress` template; exactly one meter with `{meter.title}` and a `meter.row` template; every window type, all with the Settings Window's chrome colours, stack levels and `stretch` fit on skins; the Bag Window roles; Raid Frames with 40 cells; frame text sizes, `text.name` on every name text, every text fits its box; unique layer names; the Settings Window links every other parent, has all 25 style parts once each, a tab with box/selected/text and a page per section, a control of the right kind (with all its parts) for each of the 48 setting keys, scroll layers exactly on the pages that overflow, the frames and profiles lists and the close/ok/cancel/reset buttons. Since 0.6 also: exactly one XP bar (rested, 10 segments) and one XP text (`{uf.player.xp.full}`, fit-checked), both in the Player Frame; the stance strip has `collapse` nostance and the frame really gets shorter without it (the collapse is simulated: only the XP plate, bar and text lie under the strip and move up, and still sit under the frame); every Pet Bar layer has `collapse` nopet; every health/resource bar has `bar.color` auto; no layer is drawn over an action bar, bag or micro menu layer, and the kit `slot.border` is an unfilled outline; the micro menu box (at least 250 x 36) is touched by no layer of any other parent; no two on-page parent boxes overlap (party/raid grids cell by cell); the chat has one `chat` layer filling the box, one `chatinput` and no tab layers; one top-level group with `pack.kind` UI, nested packs with valid kinds, no empty pack, every parent in exactly one pack. The new keys `unitframes.powercolor`, `unitframes.healthgradient`, `chat.timestamps` and `cooldowns.enabled` have controls (52 keys).

The files are generated by `tools/make_elements.py` (format 6). Run `python make_elements.py` from the `tools` folder to make them again: it deletes the files it wrote last time (listed in `elements/generated_by_make_elements.txt`) and writes the catalogue again; files you added yourself stay. `tools/suidoc.py` reads `.suiDoc` files (formats 4 to 8). File names may not contain `: * ? " < > | \\` (Windows); `make_elements.py` checks that.

# Templates: frames that start with their bars already drawn

Select a frame in **Frames / Layers** on a new, empty design, then press a frame type under **Properties**. The bars appear straight away, with clear names:

| Button | You get |
|---|---|
| Player frame | Health, Mana, XP |
| Target frame | Health, Mana |
| Focus frame | Health, Mana |
| Pet frame | Health, Mana |
| Settings window | Window, Title bar |
| Chat widget | Chat box, Input line |
| **Custom frame** | **Nothing: an empty frame to draw yourself** |

The design is saved as a new file in the **My designs** folder (for example `My designs\Player frame 1.suiDoc`), so **Save** never changes the template.

Reshape a bar: click its layer (e.g. Health), then press **Draw**. Round dots appear on the corners.
- **Drag a round dot** and only that corner moves; the two lines connected to it follow.
- **Click on a line** to add a new dot there, then drag it.
- **Right-click a dot** to switch between a sharp corner and a curve.
- **Ctrl+Z** undoes a mistake. Zoom in with the mouse wheel first; small bars are easier to grab.

The 8 square handles you see in Navigate/Select are a resize box: they stretch the whole bar, not one corner.

**Make two bars identical:** click Health, press **Copy shape to...** (or *Copy mirrored*, *Copy upside down*, *Copy turned around*), then click Mana. Mana gets exactly the same shape and size and keeps its own colour.

**Export** → *Project file* = your file in My designs → **Read names**. Health, Mana and XP are set up by themselves. Pick **Numbers on bar** (number, %, or both).

The template only appears when the design is still empty, so it never replaces work you've already done. To start over, press **New** and then a frame type.

## Changing or adding templates

The templates are the files in `presets/frames/`. Each file is named after its button: `player`, `target`, `focus`, `pet`, `settings` and `chat`, each ending in `.suiDoc`. To change one, open it with **Load**, edit it, and save it back under the same name. If you add `custom.suiDoc`, Custom frame gets a template too.

Layer names can't be changed inside the designer yet. These files were generated with the right names.

---

**Svenska:** Markera ramen i **Frames / Layers** på en ny, tom design och tryck på en ramtyp under **Properties**. Mätarna dyker upp direkt med tydliga namn:
- Player: Health, Mana och XP.
- Target, Focus och Pet: Health och Mana.

**Custom frame** ger en tom ram, så du kan fortfarande rita helt själv. Designen sparas som en ny fil i mappen **My designs**, så mallen ändras aldrig. Dra i prickarna för att ändra formen.
