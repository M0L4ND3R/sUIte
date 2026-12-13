# Presets

Two kinds of ready-made designs live here:
- **`elements/`**: the parts in the **Element** menu (see *The Element menu* below).
- **`frames/`**: templates that fill an empty frame when you press a frame type (see *Templates* below).
- **`store/`**: complete, ready-to-export UIs (*Blade UI*, *Arc UI*, *Skewed UI*, *Circled UI*), opened from **Presets**. Each is `design.suiDoc` + `thumbnail.png` + `info.txt`, written by `tools/make_full_uis.py` (see *The complete UIs* below).

## The Element menu

Press **Element** in the toolbar. Each folder in `presets/elements/` is a group in the menu (folders can nest: `<Category>/<Sub-category>/<Entry>.suiDoc`), and each `.suiDoc` file is an entry. The menu is read again every time it opens, so new files show up straight away.

| Category | Entries | Where it goes |
|---|---|---|
| Frames | Unit Frames: Player and Target (four styles each: *Blade*, *Arc*, *Skewed* and *Circled*, each with portrait, health with heal and shield, resource, a cast bar with lag bar and spark, spell icon, name, guild, level and every number; the player also has an XP bar), Target of Target, Focus, Focus Target, Pet. Group Frames: Party, Raid (plain, and a compact 72 x 36 cell per family: *Blade* and *Skewed* Grid2-style cells, *Arc* a round portrait with a resource arc left and a health arc right, *Circled* rings that nearly close round the portrait), Boss, Arena. A group parent is **one cell**: the addon builds it once per unit (party/boss/arena in a column, raid in columns of 5, 4 px apart) | A new Parent |
| Bars | Per unit (Player, Target, Focus, Pet): Health, Resource, Cast, Threat, XP, Rested XP, Reputation in several shapes (Straight, Skewed, Chevron, Tapered, Blade, Arc, Ring, Half Ring) | The selected Parent |
| Texts | Normal Text Field; unit texts (name, guild, level, health # / % / with heal and shield, resource, XP, cast, ...); quest and map texts; system texts (clock, FPS, ...) | The selected Parent |
| Icons and Portraits | Portraits (circle, circle-square DR/DL/UL/UR, squircle, square), Elite, Rare and Boss icons | The selected Parent |
| Widgets | Maps (mini map circle/square/squircle/rounded, detached mini map, world map), Quest Tracker (a `questlist` layer), Chat (`chat` and `chatinput` layers), Bars (action bars: bar 1, bars 1-3, side bars 4 and 5, pet bar, stance bar; micro menu, bag bar, cast bar, XP bar, reputation bar, buffs `HELPFUL`, debuffs `HARMFUL`), Meters (damage, healing, DPS, HPS, damage taken, threat, and a threat gauge), Clock | A new Parent |
| Windows | Settings Window, Custom Window, and Window Skins: one for every Blizzard window type (Game Menu, Character Window, Spellbook, ... Trainer), drawn outside the page | A new Parent |
| Shapes | Square, Rectangle, Rounded Rectangle, Squircle, Recle, Oval, Circle, Star, Circle-square DR/DL/UL/UR, plus a few free shapes and lines | The selected Parent |
| Custom | Custom Element (a new parent) and Custom Code Layer | as named |

How the files are built (so they behave like things you made yourself):
- Every bar is an **Action Layer** with its Region and a **Pathing line** (start and end on the outline); the designer bends the line through the middle of the shape when the file is loaded. Bars carry `bar.source`.
- Texts, portraits, elite icons, maps, action bars, auras, meters, chat, quest lists, buttons, micro menu, bags and custom code are Visual Layers with a `role` and their keys (see `docs/props_v6.md` and the export contract 0.4).
- An action bar layer is ONE Blizzard bar: `actionbar.bar` (1-8, `pet`, `stance`), `actionbar.buttons`, `actionbar.rows`. Parents don't carry `actionbar.count`.
- Parametric shapes carry `shape.kind` (and `shape.points` for stars), so the Shape dropdown and the Star points slider keep working.
- The Parent's `element.insert` key (`parent` or `layers`) decides how the entry is added. Digits and a space at the start of a folder or file name only set the order.
- Add your own: design it, press **Save As** and save it into a group folder (*Open the Elements folder* at the bottom of the menu).

## The complete UIs (store)

Each UI is sized for a normal 1920 x 1080 game screen (measured from a plain Blizzard UI) and keeps its family's look (Blade: chamfered cuts, ice blue; Arc: bowed tops, round portraits, teal; Skewed: one slant, gold fins; Circled: pills and rings, violet).

| Where | Parents (type) | Sizes |
|---|---|---|
| Centre | Player Frame (with its cast bar), Target Frame, Target of Target, Focus Frame, Pet Frame, Threat Meter (`meter.mode` threat) | player/target at most 300 x 100 (Arc/Skewed 300 x 81, Circled 235 x 90) at y 694, left and right of the middle; frame texts 10-13 px; health text `{current} / {max}` |
| Left | Raid Frames (`group.count` 40, `group.when` raid: one compact cell, 8 x 5 on screen from 14, 236), Party Frames (one cell, 4 on screen from 14, 478), Chat Widget (`chat` + `chatinput`, the tab strip stays as decoration) | chat 338 x 334 at the bottom left |
| Bottom | Action Bars (bar 1 bottom left, bars 2 and 3 on the row above), Pet Bar (`pet`), Stance Bar (`stance`), XP Bar (1168 x 10 between the rows), Micro Menu (`micromenu`), Bag Bar (`bags`) | bar boxes 556 x 50 = 12 buttons of 42 px, 4 px apart; rows at y 956 and 1028 |
| Right | Mini Map (190 px, with the settings gear `button.action` settings left of the zone plate), Buffs (`HELPFUL`, 12 x 24 px) and Debuffs (`HARMFUL`, 8 x 28 px) beside it, Quest Tracker (`questlist` under a header with `{quest.count}`, 228 wide from y 240), Side Bars (bars 5 and 4, vertical), Damage Meter and Healing Meter (bottom right; their footer buttons open the DPS, HPS and Damage Taken windows with `open:<tree id>`) | |
| Outside the page | Settings Window (`settings.links` = every other parent, `settings.sections` incl. micro menu, bag bar, healing meter, window skins), World Map, DPS Meter, HPS Meter, Damage Taken Meter (hidden until opened, `close` buttons), and one skin parent per Blizzard window type (Game Menu, Character Window, Spellbook, Talents, Legacy Window, Quest Log, Social Window, Guild Window, Group Finder, PvP Window, Collections, Achievements, Calendar, Bag Window, Bank, Mail, Merchant, Auction House, Trade, Gossip, Quest Dialog, Loot Window, Professions, Macros, Game Settings, Dungeon Journal, Dressing Room, Inspect, Help, Stable, Trainer) | each skin is drawn at the Blizzard window's usual size (e.g. Character 338 x 424, Game Menu 200 x 300, Auction House 800 x 538, Game Settings 1000 x 700): plate, title bar and title, lit edge, a `Close` decoration and the content inset. `skin.frame` is left empty, so the exporter uses the type's default frames. |

`make_full_uis.py` checks every UI after writing it: each Action Layer has its Region and Pathing line, every on-page parent lies on the page and no shape of one covers a shape of another (group parents count with their whole grid), everything else lies fully outside the page; action bar layers carry their bar numbers (1-5, pet, stance) and no parent has `actionbar.count`; buffs are `HELPFUL` and debuffs `HARMFUL`; chat, chatinput, questlist, micromenu, bags and the settings gear are there; every meter mode and every window type is there; Raid Frames has 40 cells and `group.when`; player/target are at most ~300 x 100 with frame texts of 10-13 px; the Settings Window links every other parent and lists the new sections.

The files are generated by `tools/make_elements.py` (format 6). Run `python make_elements.py` from the `tools` folder to make them again: it deletes the files it wrote last time (listed in `elements/generated_by_make_elements.txt`) and writes the catalogue again; files you added yourself stay. `tools/suidoc.py` reads `.suiDoc` files (formats 4 to 6).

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
