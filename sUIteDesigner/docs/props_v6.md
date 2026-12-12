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
| `role` | `text`, `portrait`, `elite`, `map`, `minimap`, `actionbar`, `aura`, `meter`, `custom`, or empty | What the layer is beyond its shape. Empty means a plain picture (Visual Layer) or a bar (Action Layer). |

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
| `actionbar.count` | For Action Bars: 1–8 bars. |
| `actionbar.buttons` | Buttons per bar, 1–12. Default 12. |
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
