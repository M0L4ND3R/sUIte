# sUIte Export module

Exports your design into the WoW Forever **sUIte** addon. In the game, you choose designs with `/suite designs`.

**Status:** version 2.4.0 (for sUIte 0.6.0), compiled to **`sUIteExport.suiplugin.dll`** in this folder. Restart the designer to load a new build. 2.4.0 was tested on 2026-12-14 with the stand-in host (silent mode). The tests used a format 8 test design with three levels of nested group parents and every new property: pack kinds (including a missing one and one in the wrong case), auto and static power and health bars with and without slices, an XP bar with no `bar.segments` and one set to 0, every `collapse` value, a `cooldowns` layer, and a circular `slot` style part. They also covered the four complete UIs from `presets/store` (format 8, nested) and older files: v4, v6, the 0.4.0 and 0.5.0 test designs and the 0.5.0 design without style parts. Every `layout.lua` passed a Luau syntax check. The variant SVGs and the slot mask TGA were checked by hand. It has not yet been run inside the real designer or checked in game.

## New in 2.4.0

Everything is added to format 2 (see `AddOns/sUIte/EXPORT_FORMAT.md`, "sUIte 0.6.0" and "Packs and nested groups", and `docs/props_v6.md`, "Format 8: nested parents").

- **Nested parents** (designer format 8; `SuiDoc.cpp` reads 4–8). Parents are walked depth first. Every parent, groups included, gets an export id. A group parent (one that holds parents) without layers of its own isn't written as a parent. Each parent gets `groupId` = the id of the group parent it sits in. Hidden eyes and opacity work down the whole chain.
- **Packs**: top-level `packs = { { id, name, kind, parent, parents } }`, one per group parent (`pack.kind`: UI, UF Pack, Action Bar Pack, Widget Pack, Window Pack, Map Pack, Chat Pack, Bag Pack, Other; matched case-insensitively). A top-level group without a kind becomes `UI` with a warning, and a nested one becomes `Other`. A design without groups gets one `ui` pack. Loose top-level parents next to groups go into an `ungrouped` pack ("Other frames").
- **Power and health colours** (`bar.color`, default auto): `colorMode = "auto"|"static"` on `uf.<unit>.power` / `uf.<unit>.health` bars. Auto bars get colour variants of their fill (`RecolorShape` in `Svg.cpp`: every fill and gradient stop takes the hue and saturation of the variant colour and keeps its own lightness). These are `variants = { mana = "parts/<p>_<l>_v-mana.svg", ... }`, or `slices.variants = { mana = "parts/<p>_<l>_s%02d_v-mana.svg" }` on sliced bars. Power variants use WoW's PowerBarColor (mana, rage, focus, energy, runic, lunar, maelstrom, insanity, fury, pain). Health variants are green #3FBF3F, yellow #E6C619 and red #D93A2B. `bar.color=auto` on other bars only gives a warning.
- **XP segments**: `uf.player.xp` bars default to 10 segments and always write `segments` (0 = off).
- **`collapse`** on any layer: `nostance`, `nopet`, `empty`.
- **`cooldowns`** layer kind (role `cooldowns`), with optional `size` / `gap` (`cooldowns.size`, `cooldowns.gap`).
- **Slot part**: the kit's `slot` gets `inner = { x, y, w, h }` (`LargestRect` over `InsideMask`: the largest upright rectangle inside the closed filled shapes, less half the widest stroke). It also gets `mask = "parts/style_slot_mask.tga"` (`MaskTga`: 64 x 64, 32-bit, top-left origin, white inside, alpha from 4 x 4 samples). `Writer.cpp` now also writes binary files.
- sUIte 0.6.0 ignores `nine` (the game's vector renderer doesn't crop by `viewBox`). The exporter still writes it.
- The designer refuses **Share** until every top-level group parent has a Pack. `info.txt` gets `format=suiDoc 8` and a `packs=` line.

## 2.3.0

Everything is added to format 2 (see `AddOns/sUIte/EXPORT_FORMAT.md`, "sUIte 0.5.0", and `docs/props_v6.md`, "sUIte 0.5.0 / Export 2.3.0").

- **Style kit**: a top-level `style = { accent, text, muted, parts = { [part] = { svg, w, h, nine } } }`. Parts come from layers with `style.part` (the Settings Window's first, the first layer of each part wins); without any, they are worked out from the Settings Window's controls (first toggle box / on, slider track / fill / knob, dropdown box / arrow, tab box / selected, the window-sized picture, "Title Bar", "Content Panel" / "Content Inset", the close button, the first other button). Files: `parts/style_<part>.svg`, and for stretchable parts nine pieces `parts/style_<part>_1.svg` ... `_9.svg`.
- **Nine-slice** (`NinePieceSvg`, `NineMargins` in `Svg.cpp`): each piece is the whole drawing with a `viewBox` sub-rectangle and `preserveAspectRatio="none"`; corners `min(24, 30 % of the side)` or `style.margin`; every piece at least 1 px; nothing for pictures under 3 x 3 px.
- **Designed controls**: `control = { kind, bind, part, options, page }` on any layer (`control.*`), checked against `objects/data/setting_keys.txt`.
- **Parents**: `stack` (`stack.level`), `showWhen` (`show.when`), `stretch` (`stretch`, windows default to `fit`; then every shape layer gets `nine` with files `parts/<parent>_<layer>_9-1.svg` ... `_9-9.svg`).
- **Layers**: `segments` on bars, `style` on auras (`bars` / `icons`), `bars` on quest lists, `nameFormat` on texts, meter modes `damage dps taken healing hps mitigation utility impaired` (`threat` still read), button actions `reset`, `ok`, `cancel`, `profile:<name>` (`button.action=profile` + `button.profile`), and the bag window kinds `bagitems`, `bagsearch`, `bagmoney`, `bagcurrency`, `bagbar`, `bagtools` (`size` / `color` when set).
- **Template bars** (`quest.progress`, `aura.time`, `meter.row`) take no slot; a warning when the parent has nothing to clone them. A `bagitems` layer gives the slot `onebag`.
- **Bag Window** is no longer a window skin (no default `skin.frame`); it is not warned about as an unopened hidden-until-opened parent (the bag keys open it).
- `{setting:<key>}` texts are never warned about. A parent named "Style" gets the id `style_2`, so its files can't meet the style kit's.

## New in 2.2.0

Everything is added to format 2 (the format number stays 2; see `AddOns/sUIte/EXPORT_FORMAT.md` and `docs/props_v6.md`, "sUIte 0.4.0").

- **Hidden elements**: frames and layers whose eye is closed are no longer left out. Before the Export window, the module asks "*A* and *B* are hidden here. Do you want to deactivate them in-game too?". Yes: they are written with `disabled = true` (built but off). No: they are exported as normal. Silent mode asks nothing and answers No; `--disable-hidden` answers Yes.
- **Hide other elements like this** (`hide.others`, default on): `hideOthers = true/false` on every parent, and `replaces = {...}` only when it is on. The list of Blizzard frames per frame type follows the contract (Player Frame: PlayerFrame, plus the cast bar frames when the parent has a player cast bar; Action Bars: every Blizzard bar; Micro Menu, Bag Bar, XP Bar, Mini Map decorations, Quest Tracker, Buff Bar, Debuff Bar...). Action bar, micro menu, bag and chat layers in any parent add the frames they take over.
- **Window skins**: `skin = { frames = {...}, strip = true/false }` for parents with `skin.frame`, or of a window type with a default (Character Window → CharacterFrame, Spellbook → PlayerSpellsFrame / SpellBookFrame, Map → WorldMapFrame, ...; the table is `kSkinDefaults` in `Build.cpp`). Such parents follow no unit, replace nothing, keep `offscreen = true` when drawn outside the page, and get the slot `skin.<first frame>`.
- **Raid Frames**: `when = "raid"` or `"always"` (`group.when`).
- **Action bars**: one layer = one Blizzard bar: `bar = 1..8 | "pet" | "stance"`, `buttons`, `rows`. Without `actionbar.bar` the layers get bars 1, 2, 3... in drawing order (`pet` / `stance` in a Pet Bar / Stance Bar parent). The parent's `actionbar.count` is not passed on any more; its `actionbar.buttons` is the layers' default.
- **Auras**: `filter` (HARMFUL by default in a Debuff Bar parent or a layer named *debuff*), `count` (default: as many icons as fit in the box), `unit`.
- **New layer kinds**: `chat`, `chatinput`, `questlist` (`size`, `color`), `button` (`action`; `open:<parent>` is written with the exported parent id), `micromenu`, `bags`; `meter` now has `mode` and `rows`.
- **Slots** added: `chat`, `micromenu`, `bags`, `actionbar.pet`, `actionbar.stance`, `skin.<frame>`.
- A Pet Bar parent no longer counts as the pet's unit frame (it used to replace PetFrame), and a Game Settings window is not a sUIte Settings Window.

## New in 2.1.0

- **Format 7** (`.suiDoc` versions 4–7 are read). The document properties at the end of the file give the page size (`screen.width` x `screen.height`, 1920 x 1080 without them). The overview SVG and `layout.lua` use that page; `layout.lua` says `design = { width, height }` and the addon scales the page to the real screen.
- **Opacity**: `opacity` on parents and layers and `opacity.break` (Limit Break) on layers. Each layer gets its effective opacity as `alpha` in `layout.lua` (and `opacity` on its group in the overview SVG). 0 is allowed: the layer is built but invisible.
- **Cast bars and XP bars**: `bar.lag` / `bar.lag.color` (the Lag Bar, latency drawn over the end of a cast), `bar.spark`, `bar.rested` / `bar.rested.color` (rested XP after the fill). Each overlay gets its own pictures, sliced along the Pathing line like heals and shields.
- **Cast icon**: `role=casticon` with `casticon.unit` becomes `kind = "casticon"`.
- **Hidden until opened**: a parent whose shapes all lie outside the page is written with `offscreen = true`. The export list says so, and warns when no Settings Window in the design links such a parent.
- **Installs and updates the addon** (`Install.cpp`): if `Interface\AddOns\sUIte` is missing, the addon that ships with the designer is copied into the `Interface\AddOns` folder found in the chosen WoW folder; if the installed `sUIte.toc` has a lower `## Version:`, it is updated. See below.
- Silent mode no longer changes the remembered WoW folder and design names in `sUIteExport.ini`.

## What happens when you click Export

1. **The designer saves a snapshot.** The host writes the whole open design to `objects/cache/export_snapshot.suiDoc` and calls `suite.export` with two arguments: the snapshot path, and the design's saved file path (empty if it was never saved).
2. **Read the snapshot.** The module reads every shape and the whole Frames/Layers tree from it: frame types, layer kinds, names and the properties you set in the designer (`bar.source`, `text.value`, `role`, `code`, `group.count`, `opacity`...), and the page size (format 7). It reads `.suiDoc` versions 4 to 7. No more guessing and no more questions per layer. If there is no snapshot (an older designer), it falls back to the shapes the plugin API reports, one picture layer each.
   If any frame or layer has its eye closed, a Yes/No question comes first: switch them off in game too (`disabled = true`), or export them as normal.
3. **The Export window** asks only two things:
   - **WoW Forever folder**: the game folder (Browse...). The module searches it for `Interface\AddOns\sUIte` by itself, in any sub-folder (for example `World of Warcraft\_forever_\`), ignoring upper/lower case. It skips big folders like `Data`, `Cache`, `Logs` and `WTF`, and stops after 7 levels. The status line says what it found and what Export will do with the addon: "sUIte is not installed in ... Export will install sUIte 0.3.0 there", "Found sUIte 0.2.0 ... Export will update it to 0.3.0", or "sUIte 0.3.0 is up to date".
   - **Design name**: the saved file's name to start with. The last name used for this file is remembered.
   The list below shows what will be exported (every frame and layer and what it becomes), problems to check, and the reasons it can't export, if any. **Export** is greyed out while there is a reason it can't (for example custom code that uses a blocked name).
4. **Install or update the addon** (see [The addon itself](#the-addon-itself)).
5. **Write the design** into the addon:

```
Interface\AddOns\sUIte\
    sUIte.toc                         gets the line Designs\Designs.xml if it is missing
    Designs\Designs.xml               rebuilt: one <Script> line per design folder with a layout.lua
    Designs\<Name>.svg                the whole design on its page (1920x1080 unless the design says otherwise), with ids and data-suite-* attributes
    Designs\<Name>\layout.lua         frames, layers, bars, texts, code (format 2)
    Designs\<Name>\parts\*.svg        one picture per layer, bar background/outline, bar slices, heal/shield overlays
```

Exporting the same name again replaces that design's part pictures. Other designs are never touched. The format is described in `AddOns/sUIte/EXPORT_FORMAT.md` (format 2). The report at the end starts with what happened to the addon ("Installed sUIte 0.3.0", "Updated sUIte 0.2.0 → 0.3.0", "sUIte 0.3.0 is up to date") and says whether to restart the game (new design or new addon files) or `/reload` (exported before). It also says if the installed sUIte addon is too old for format 2 (its `.toc` doesn't list `Sandbox.lua`), which can only happen when it could not be updated.

## The addon itself

The designer ships the addon next to its own folder: `<designer root>\..\AddOns\sUIte`, where the designer root is the folder holding `sUIteDesigner.exe` (the module asks the host with `get_app_root`; if that fails it goes three folders up from this module). Before writing a design:

| In the chosen WoW folder | What Export does |
|---|---|
| no `Interface\AddOns\sUIte`, but an `Interface\AddOns` (same search rules) | copies the bundled addon there: "Installed sUIte 0.3.0" |
| `sUIte.toc` has a lower `## Version:` (or none) | copies the bundled files over it: "Updated sUIte 0.2.0 → 0.3.0" |
| the same version | nothing: "sUIte 0.3.0 is up to date" |
| a newer version | nothing; the report says it was left as it is |
| no `Interface\AddOns` at all | the export stops and says so |

Nothing is deleted. Inside the installed `Designs\` folder nothing is overwritten: only a missing `Designs.xml` is added (the exporter rebuilds it anyway), and no design folders are copied from the bundle, so the person's exported designs always survive an update. `sUIte.toc` is copied last, so an update that stops half-way still shows the old version and is retried by the next export. If the bundled addon can't be found, an installed addon is used as it is, and a missing one can't be installed (the message says to copy it by hand).

## What the module works out

- **Parents** are the top-level frames of the tree. Hidden frames and layers are exported switched off (`disabled = true`) or as normal, as answered in the question before the Export window. The parent's type gives its unit (Player Frame → `player`, Target of Target → `targettarget`, Party Frame → a group of `party1`–`4`...) and the Blizzard frames it replaces.
- **Layers** are Visual Layers and Action Layers in their drawing order. A layer's role (`role` property, or the old name/type hints for older files) makes it a picture, bar, text, portrait, elite marker, minimap, action bar, aura, meter or custom code.
- **Bars**: the closed shapes are the bar, and the open line in the Action Layer is the **Pathing line**. The bar is cut into 24–64 slices along that line (each slice is the bar clipped by lines at right angles to the path, and at corners by the angle's bisector), so the game can fill it along any curve. Without a Pathing line, it fills in one direction.
- **Texts**: `text.value` templates with `{id}` tokens. Ids that aren't in `objects/data/text_sources.txt` give a warning (they show nothing in game).
- **Line ends** (`lineCap`, `.suiDoc` v6): round, flat, square, or pointed (drawn as a flat end plus a triangle, because SVG has no pointed end).
- **Opacity**: effective layer opacity = the layer's `opacity` x its parent's `opacity` / 100, or only the layer's own with Limit Break (`opacity.break = 1`). Written as `alpha` (0–1) on the layer; the parent itself gets no alpha, so nothing is applied twice.
- **Cast bars** (`bar.source` ending in `.cast`): Lag Bar and spark on by default. **XP bars** (`uf.player.xp`): rested XP on by default. A Lag Bar on another bar, or rested XP on another bar, is left out with a warning.
- **Page**: `screen.width` x `screen.height` from format 7 (1920 x 1080 otherwise). A parent with no shape overlapping the page is "hidden until opened" (`offscreen = true`).
- **Custom code** is checked for blocked names (`loadstring`, `_G`, `SendChatMessage`, web links...). Code that uses one is refused, and the message names the line.

## Silent test mode

`suite.export <snapshot> <document> --silent --wow=<folder> --name=<name> [--disable-hidden]` exports without any window or question (hidden frames and layers are exported as normal, or with `disabled = true` with `--disable-hidden`) and writes everything, including the report, to the host log (`logs/runtime.log`). It installs or updates the addon in `<folder>` like a normal export, and doesn't change the remembered settings in `sUIteExport.ini`. Used for automated tests: run them against fake WoW folders, never the real game. The 2026-12-12 test used a small stand-in host (a console program that loads the DLL, passes `get_app_root` and `log`, and calls `on_command("suite.export", ...)`) with a copy of the DLL outside the module folder.

## Files

| File | Job |
|---|---|
| `Plugin.cpp` | Entry point and the `suite.export` command: arguments, silent mode, the flow |
| `SuiDoc.cpp` | Reads `.suiDoc` v4–v7 (shapes, the Frames/Layers tree with properties, the document properties / page size) |
| `Collect.cpp` | Fallback: shapes from the plugin API when there is no snapshot |
| `Build.cpp` | Turns the document into a design: parents, roles, units, bars, texts, controls, slots, the style kit, checks |
| `Geometry.cpp` | Curves to lines, clipping, cutting bars into slices along the Pathing line |
| `Svg.cpp` | All SVG writing (gradients, line ends, overview page, nine-slice pieces) |
| `WowFind.cpp` | Finds `Interface\AddOns\sUIte` (and the `Interface\AddOns` folder) inside the chosen WoW folder |
| `Install.cpp` | Installs the bundled addon, or updates an older one, before the design is written |
| `Writer.cpp` | Writes `layout.lua`, the parts (including Lag Bar and rested XP overlays), `Designs.xml`, and patches `sUIte.toc` |
| `Dialog.cpp` | The Export window (plain Win32 controls) |
| `Settings.cpp` | Remembers the WoW folder and design names in `sUIteExport.ini` (next to the module) |
| `Model.h` | Shared types |

Removed in 2.0: `ProjectScan.cpp` and the per-layer questions (the old options B and C). The snapshot holds everything they used to guess.

The Export toolbar button (`objects/ui/toolbar/project/export.sui`) sends `suite.export`.

## Diagnostics

Create an empty file `sUIteExport.diag` next to the module. Every export then writes what it read from the snapshot (every tree item with its properties, every shape) to `logs/runtime.log`. Delete the file to switch diagnostics off.

## Building

The module builds with any C++17 compiler for 64-bit Windows. Without Visual Studio, Zig works:

```
zig c++ -target x86_64-windows-gnu -std=c++17 -O2 -shared -municode -DUNICODE -D_UNICODE -DWIN32_LEAN_AND_MEAN -DNOMINMAX ^
    -I. *.cpp -luser32 -lgdi32 -lcomdlg32 -lshell32 -lole32 -luuid -lcomctl32 -o sUIteExport.suiplugin.dll
```

## What modules can't do (tested 2026-12-10)

- `document_add` adds a shape to the selected layer, but modules can't create or name layers. The **sUIte Templates** module (`objects/modules/sUIteTemplates/`) copies `presets/frames/<type>.suiDoc` instead.
- `on_paint` gets the whole window with zoom 1 and pan 0, so a module that draws on the canvas has to work out the canvas position itself.
