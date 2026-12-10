# Status: layer and point rules (tested 2026-12-10)

Tested in the real designer. "Program" means the rule needs a change inside sUIteDesigner.exe itself. Add-ons (modules and scripts in `objects/`) can't do it.

Update (later on 2026-12-10): the designer program itself has been changed, so every rule below is now done. Rebuild `sUIteDesigner.exe` with `build.bat` to get it.

| Rule | Status |
|---|---|
| Click = normal point, click-and-drag = curved point | **Works** (unchanged) |
| Right-click cycles normal / exclusive / non-exclusive curve | **Works** (unchanged) |
| Only Parent, Visual Layer and Action Layer exist | **Done.** "Active Layer" is now called "Action Layer". Button "Make Action Layer (a bar)". Export treats Action Layer (and the old Active Layer / Progress Bar) as a bar. |
| Draw Layers should not exist; drawing should create a Visual Layer | **Done.** Old files are converted when loaded: "Draw Layer N" becomes "Visual Layer N" (or "Action Layer N" if it was a bar). |
| Parents can't be drawn in | **Done.** Drawing with a parent selected makes a new Visual Layer inside it. |
| Drawing outside the selected layer makes a new Visual Layer; one region per layer | **Done.** Every new shape gets its own Visual Layer. Old layers with several shapes are split when loaded. |
| Delete a selected point and join its neighbours | **Done.** Ctrl+Z brings it back. A region keeps at least 3 points, a line at least 2. |
| Pathing and Stretch only on an Action Layer | **Done.** They are greyed out otherwise. |
| Element is a menu of ready-made parts (added 2026-12-10) | **Done.** Element is no longer a drawing tool; it opens a menu and works with any selection. Frames and Windows make a new Parent. Bars, Texts and Shapes go into the selected Parent (or a new one if there is none), each shape in its own layer. Bars are Action Layers. One Ctrl+Z removes a whole inserted part. The parts are files in `presets/elements/`. |
| Draw works like the After Effects Pen tool (added 2026-12-10) | **Done.** Click = corner, drag = smooth point with matching handles (Shift 45 degrees, Alt breaks the handle, Space moves the point). Click the first point = closed, filled Region; Enter/Esc/double-click = open Stroke (Esc with 1 point cancels). Click an end of the selected open shape to continue it. Click the outline = add a point without changing the shape. Alt+click = corner/smooth, Alt+drag a point = new handles, Alt+drag a handle = break it. Ctrl = move only, Ctrl+Alt+click = delete. Shift+click = several points; arrows nudge (Shift = 10); Delete removes them. A label next to the pointer and the status bar say what a click will do. Each gesture is one Ctrl+Z step; a whole drawn shape is one step, and Ctrl+Z while drawing takes back the last point. |
| Open shapes are never filled | **Done.** An open Stroke is drawn as a line only, and the export writes it with `fill="none"`. Right-pane buttons: Close path (Region), Open path (Stroke), Stroke width 1/2/3/5/8 px. Closed/open state and width are saved in the file. |
| Pathing makes the bar's path by itself (added 2026-12-10) | **Done.** On an Action Layer: click 1 on the outline = start (green, 0 %), click 2 = end (red, 100 %). The yellow path is then made automatically through the middle of the shape (straight, bent, curved and arc-shaped bars). No hand-drawn points any more. Clicking again starts over (the old path is replaced when the new end is set, Esc keeps it); one Ctrl+Z step. The path follows the shape after Draw, Stretch, move and resize, and is saved in the file as the layer's Pathing line (the exporter skips it). In the game the bar still fills in one of four directions; filling along the path needs addon work. |
| Rename layers and parents (added 2026-12-10) | **Done.** Double-click a row (or F2), Enter keeps, Esc cancels. Names are unique within their parent ("Health Bar 2"). Ctrl+Z undoes it. |
