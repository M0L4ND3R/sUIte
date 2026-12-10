# sUIte Shapes: give one bar exactly the same shape as another

1. Click the bar whose shape you like (for example **Health**) in the list or on the canvas.
2. Press one of these buttons under Properties:
   - **Copy shape to...**: the same shape.
   - **Copy mirrored (left-right)**: thick end swaps sides.
   - **Copy upside down**: top and bottom swap.
   - **Copy turned around**: both, like a Health/Mana pair that fits together.
3. A yellow bar asks you to click the bar that should get the shape (for example **Mana**). Click it in the list or on the canvas. **Esc** cancels.

The target keeps its colour, its layer and its top-left corner. Only its outline changes. The module checks the result against the exact numbers, and the green bar says "exact same shape and size". Drag the bar into place afterwards if needed.

How it works (for developers):
- The module API's `document_update` and `document_add` detach a shape from its layer in the Frames / Layers list. They were tested with layer values -1, 1, 2 and 4, and every one ended up with parent 0 and node 0.
- So the target's dots are moved with the designer's own `path.pointer-down` / `pointer-move` / `pointer-up` commands, exactly like dragging them by hand. They move in two rounds: first to parking spots next to the bar, then to their places.
- Missing dots are added by clicking the longest line. If the target has extra dots, they are placed on the last line, where they don't change the shape.
- A drag that doesn't take is retried.
- If grid snap pulls a dot off its exact place, snap is switched off with `canvas.snap` for the rest of the copy and switched back on at the end.
- Curve handles are then copied with `document_path_set`, which keeps the layer.
- Ctrl+Z steps back one dot move at a time.
