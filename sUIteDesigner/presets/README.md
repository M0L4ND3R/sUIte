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
