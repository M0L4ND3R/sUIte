# sUIte Export module

Exports your design into the WoW Forever **sUIte** addon. In the game, you choose designs with `/suite designs`.

**Status:** version 2.0.0, compiled to **`sUIteExport.suiplugin.dll`** in this folder. Restart the designer to load a new build. It was tested on 2026-12-11 with a stand-in host (silent mode, a v6 snapshot and a fake WoW folder). It has not yet been run inside the real designer or checked in game.

## What happens when you click Export

1. **The designer saves a snapshot.** The host writes the whole open design to `objects/cache/export_snapshot.suiDoc` and calls `suite.export` with two arguments: the snapshot path, and the design's saved file path (empty if it was never saved).
2. **Read the snapshot.** The module reads every shape and the whole Frames/Layers tree from it: frame types, layer kinds, names and the properties you set in the designer (`bar.source`, `text.value`, `role`, `code`, `group.count`...). It reads `.suiDoc` versions 4, 5 and 6. No more guessing and no more questions per layer. If there is no snapshot (an older designer), it falls back to the shapes the plugin API reports, one picture layer each.
3. **The Export window** asks only two things:
   - **WoW Forever folder**: the game folder (Browse...). The module searches it for `Interface\AddOns\sUIte` by itself, in any sub-folder (for example `World of Warcraft\_forever_\`), ignoring upper/lower case. It skips big folders like `Data`, `Cache`, `Logs` and `WTF`, and stops after 7 levels. The status line says whether it found the addon.
   - **Design name**: the saved file's name to start with. The last name used for this file is remembered.
   The list below shows what will be exported (every frame and layer and what it becomes), problems to check, and the reasons it can't export, if any. **Export** is greyed out while there is a reason it can't (for example custom code that uses a blocked name).
4. **Write the design** into the addon:

```
Interface\AddOns\sUIte\
    sUIte.toc                         gets the line Designs\Designs.xml if it is missing
    Designs\Designs.xml               rebuilt: one <Script> line per design folder with a layout.lua
    Designs\<Name>.svg                the whole design on a 1920x1080 page, with ids and data-suite-* attributes
    Designs\<Name>\layout.lua         frames, layers, bars, texts, code (format 2)
    Designs\<Name>\parts\*.svg        one picture per layer, bar background/outline, bar slices, heal/shield overlays
```

Exporting the same name again replaces that design's part pictures. Other designs are never touched. The format is described in `AddOns/sUIte/EXPORT_FORMAT.md` (format 2). The report at the end says whether to restart the game (new design) or `/reload` (exported before). It also says if the installed sUIte addon is too old for format 2 (its `.toc` doesn't list `Sandbox.lua`).

## What the module works out

- **Parents** are the top-level frames of the tree. Hidden frames and layers are not exported. The parent's type gives its unit (Player Frame → `player`, Target of Target → `targettarget`, Party Frame → a group of `party1`–`4`...) and the Blizzard frames it replaces.
- **Layers** are Visual Layers and Action Layers in their drawing order. A layer's role (`role` property, or the old name/type hints for older files) makes it a picture, bar, text, portrait, elite marker, minimap, action bar, aura, meter or custom code.
- **Bars**: the closed shapes are the bar, and the open line in the Action Layer is the **Pathing line**. The bar is cut into 24–64 slices along that line (each slice is the bar clipped by lines at right angles to the path, and at corners by the angle's bisector), so the game can fill it along any curve. Without a Pathing line, it fills in one direction.
- **Texts**: `text.value` templates with `{id}` tokens. Ids that aren't in `objects/data/text_sources.txt` give a warning (they show nothing in game).
- **Line ends** (`lineCap`, `.suiDoc` v6): round, flat, square, or pointed (drawn as a flat end plus a triangle, because SVG has no pointed end).
- **Custom code** is checked for blocked names (`loadstring`, `_G`, `SendChatMessage`, web links...). Code that uses one is refused, and the message names the line.

## Silent test mode

`suite.export <snapshot> <document> --silent --wow=<folder> --name=<name>` exports without any window and writes everything, including the report, to the host log (`logs/runtime.log`). Used for automated tests.

## Files

| File | Job |
|---|---|
| `Plugin.cpp` | Entry point and the `suite.export` command: arguments, silent mode, the flow |
| `SuiDoc.cpp` | Reads `.suiDoc` v4–v6 (shapes and the Frames/Layers tree with properties) |
| `Collect.cpp` | Fallback: shapes from the plugin API when there is no snapshot |
| `Build.cpp` | Turns the document into a design: parents, roles, units, bars, texts, slots, checks |
| `Geometry.cpp` | Curves to lines, clipping, cutting bars into slices along the Pathing line |
| `Svg.cpp` | All SVG writing (gradients, line ends, overview page) |
| `WowFind.cpp` | Finds `Interface\AddOns\sUIte` inside the chosen WoW folder |
| `Writer.cpp` | Writes `layout.lua`, the parts, `Designs.xml`, and patches `sUIte.toc` |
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
