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
