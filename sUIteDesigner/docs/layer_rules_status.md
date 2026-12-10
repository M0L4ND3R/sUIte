# Status: layer and point rules (tested 2026-12-10)

Tested in the real designer. "Program" means the rule needs a change inside sUIteDesigner.exe itself. Add-ons (modules and scripts in `objects/`) can't do it.

| Rule | Status |
|---|---|
| Click = normal point, click-and-drag = curved point | **Works already** (point type 0 vs 3) |
| Right-click cycles normal / exclusive / non-exclusive curve | **Works already** |
| "Active Layer" instead of "Progress Bar" | **Done.** Button "Make Active Layer (a bar)". Export treats Active Layer as a bar (old files with "Progress Bar" still work). |
| Visual/Active choice on drawn layers | **Done.** "Keep as Visual Layer" and "Make Active Layer (a bar)" also show on drawn layers, and the points stay editable. |
| Draw Layers should not exist; drawing should create a Visual Layer | **Program.** The designer only draws into its own "Draw Layer" type. It can't draw in a Visual or Active Layer (tested: nothing happens). A drawn layer can be relabelled Visual/Active with the buttons above, but its name stays "Draw Layer N", because add-ons can't rename layers. |
| Parents can't be drawn in | **Program.** Today, drawing with a parent selected is the only way the designer creates a drawable layer. |
| Drawing outside the selected layer makes a new Visual Layer; one region per layer | **Program.** Today the new region goes into the same layer (tested). Add-ons can't create or select layers. |
| Delete a selected point and join its neighbours | **Program.** The add-on interface refuses a shorter point list (`document_path_set` returns 0), and `document_update` detaches the shape from its layer. |
