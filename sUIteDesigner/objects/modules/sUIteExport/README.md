# sUIte Export module

Turns your design into a folder the WoW Forever **sUIte** addon can load. In the game you pick it with `/suite layouts`.

**Status:** compiled to **`sUIteExport.suiplugin.dll`** in this folder. Restart the designer to load it. The host executable does **not** change.

It was tested on 2026-12-09 against a stand-in host that served a sample design through the plugin ABI. The test covered the export window, both destinations, gradients, Bézier curves, hidden shapes, Swedish letters and reading names from a sample project file. Later the same day it ran inside the real sUIte Designer: a drawn lightning bar exported with exact coordinates, its fill colour and its export settings. Those settings are remembered for the next export. The in-game result is still to be checked.

## What happens when you click Export

1. **Read the design.** Every shape comes in through the plugin API: its points, Bézier handles, fill, gradient, stroke and layer number. Shapes are grouped by layer.
2. **Remember.** The answers from your last export are loaded from `sUIteExport.ini`, which is stored next to the module.
3. **Read the saved project (option B).** If you chose your saved `.suiDoc`, the module reads the frame and layer names and types stored in it, for example `Player Frame` and `Action Layer` (a bar). Older files may say `Active Layer` or `Progress Bar`; both are read as a bar too.
4. **Ask (option C).** The **Export to WoW Forever** window lists every layer. For each one you set:
   - **Frame:** which frame (parent) the layer belongs to.
   - **Frame follows:** the unit, such as `player` or `target`. A frame with a unit can be clicked in game, and it hides the Blizzard frame it replaces.
   - **Use layer as:**
     - **Picture**
     - **Bar** (fills and empties)
     - **Text**
     - **Don't export**
   - **Shows:** health, power, XP, %, name or level. This applies to bars and texts.
   - **Bar fills toward:** right, left, up or down.
   - **Text align:** left, center or right.
5. **Write the folder** to the project folder and/or WoW's `Interface\AddOns`:

```
sUIte_Layout_<Name>/
    sUIte_Layout_<Name>.toc
    layout.lua
    svg/<frame>_<n>.svg        one picture per layer
    svg/<frame>_<n>_bg.svg     the dark "empty" version of a bar
```

The format is the contract in `AddOns/sUIte/EXPORT_FORMAT.md` (format 1). Exporting the same name again replaces the old pictures in that folder. Other folders are never touched.

## Why the window asks questions

The plugin API gives modules the shapes but not the Frames/Layers tree: no names, no frame types, no bindings. The project rules don't allow changing the executable, so the module gets that information another way:
- **B:** from the saved project file.
- **C:** from you, in the export window.

Option B follows the `.suiDoc` layout (format 4 and 5, as `build/src/Document.cpp` writes it). That links every shape to its layer and frame by id, so names and types land on the right layer even when the design has several frames, and when the file and the design don't have the same number of layers. A shape that isn't in the saved file yet is left alone, and the window says to save first. The open line of a bar's **Pathing** is set to *Don't export*, because it is a guide, not a picture. If a file doesn't follow that layout, Option B falls back to the old way: it looks for the names and types stored as text and fills them in when the number of layers matches. Always check what it found in the window.

## Files

| File | Job |
|---|---|
| `Plugin.cpp` | Entry point, the `suite.export` command, shared lists (values, units) |
| `Collect.cpp` | Reads shapes, paths, fills and layer numbers from the plugin API |
| `ProjectScan.cpp` | Option B: names and types from a saved `.suiDoc` |
| `Dialog.cpp` | Option C: the export window (plain Win32 controls) |
| `Settings.cpp` | Remembers answers in `sUIteExport.ini` |
| `Writer.cpp` | Writes the SVGs, `layout.lua` and `.toc` |
| `Model.h` | Shared types |

The Export toolbar button (`objects/ui/toolbar/project/export.sui`) sends `suite.export`.

## Assumptions to check on the first real export

The SDK doesn't document these yet, so the module makes cautious guesses:
- **Path handles** (`SuitePathNodeV1`) are absolute document coordinates. A handle at exactly `(0,0)` is treated as "no handle".
- **Object flags:** bit 0 = filled, bit 1 = visible. If no object has the visible bit set, everything is exported.
- **Gradient start and end** (`SuiteFillStyleV1`) are absolute document coordinates.
- **Host functions** return nonzero on success, and accept a size query with capacity 0.
- **Document coordinates:** `(0,0)` is the top-left of the 1920×1080 reference area.

If a picture comes out wrong in game, start by opening its `.svg` file in a web browser and comparing it with the canvas.

## Layers (found 2026-12-10)

The designer reports layer 0 for every object, because the plugin API doesn't expose the Frames / Layers tree. The designer keeps one shape per layer (every new shape gets its own Visual Layer), so when all shapes report the same layer, each shape becomes its own layer in the export window. The remembered answers are keyed by object id, which is saved in the project file.

## Diagnostics

Create an empty file `sUIteExport.diag` next to the module. Every export then writes what the designer reports about each object (id, type, flags, layer, points, custom data) to `logs/runtime.log`. Delete the file to switch diagnostics off.

## Numbers on bars and name hints (2026-12-10)

- Every bar layer has a **Numbers on bar** setting: none, `3450 / 5000`, `69%`, both (`3450 / 5000  (69%)`) or the current number only. The export adds a text layer named "<layer> numbers" on top of the bar, centred on it. The addon draws it with the `full` format, added for health and power.
- **Read names** also sets the type from the layer's name: Health/HP/Hälsa → health bar, Mana/Power/Energy/Rage/Resource → power bar, XP/Experience → XP bar, Name → name text, Level → level text.
- **Texts by name (2026-12-10, for the Element menu):** a name with *Text*, *Number* or *Percent* (or `%`) is a text: `Name Text` → name, `Level Text` → level, `Health Number` → health `cur / max`, `Health Percent` → health `%`, `Resource Number` / `Resource Percent` → power, `XP Number` / `XP Percent` → XP. In `layout.lua` each becomes `kind = "text"` (a FontString) with `bind = "unit.<value>[.percent]"` (XP: `player.xp...`), the layer's box as position and size, and a font size of 0.6 × the box height. A name text is left-aligned; others are centred. A text layer needs no picture, so no SVG is written for it.

## What modules can't do (tested 2026-12-10)

- The designer doesn't tell modules which project file is open, and `document.open` ignores a path argument (it always shows the Open dialog).
- `document_add` adds a shape to the selected layer, but modules can't create or name layers. So instead the **sUIte Templates** module (`objects/modules/sUIteTemplates/`) works like this: on an empty design, a frame-type button copies `presets/frames/<type>.suiDoc` to `My designs/` and opens it, filling in the designer's Open window by itself.
- `on_paint` gets the whole window with zoom 1 and pan 0, so a module that draws on the canvas has to work out the canvas position itself (from `pointer.x/y` against `canvas.x/y`).
