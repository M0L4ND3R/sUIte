# Runtime feature files

Feature files are loaded recursively from `objects/features/` (`.suf`) and `objects/handlers/` (`.suh`) when the application starts. While running, the application checks runtime definitions about once per second and reloads changes to these files. These files are interpreted by the executable; changing them does not compile or replace it.

## Event format

Each event block has a unique event name. Multiple files may contribute blocks to the same event; files are loaded in sorted path order.

```text
event app.start
set app.ready true
end
```

Blank lines and lines beginning with `#` are ignored. Double-quoted and single-quoted arguments can contain spaces and can represent an empty string. Within a quoted value, `\"` or `\'` escapes its matching quote, `\\` represents a backslash, and other backslashes are preserved. A value consisting of `$name` or `${name}` resolves to that state value.

## Control flow

```text
if $tool.active == Draw
    call path.finish false
else
    set tool.active Navigate
endif

set counter 0
while $counter < 4
    add counter 1
endwhile
```

Comparison operators are `==`, `!=`, `>`, `<`, `>=`, `<=`, `contains`, `starts-with`, and `ends-with`. Relational operators require numeric values; equality and string operators compare text. Each event dispatch shares a one-million-instruction budget, including nested `emit` calls, to stop an accidental endless loop. Nested event dispatch is capped at 32 levels.

## State and values

- `set key value` and `copy key value` assign a literal or resolved value.
- `unset key` removes a value; `toggle key` switches `true`/`1` and false values.
- `append key text` appends text to an existing value.
- `add`, `subtract`, `multiply`, `divide`, `modulo`, `power`, `minimum`, and `maximum` update a numeric state key.
- `absolute`, `square-root`, `sine`, `cosine`, `tangent`, `floor`, `ceiling`, and `round` write a numeric result to a destination key.
- `length destination text`, `find destination text search`, `substring destination text start count`, and `replace destination text search replacement` provide string operations.

Script-created values are limited to 1 MiB each and 100,000 state keys. List storage is limited to one million entries across the runtime.

## Lists

Lists store text values and use zero-based indexes.

```text
list.clear names
list.push names "First item"
list.insert names 0 "Pinned item"
list.size count names
list.get first names 0
list.set names 0 "Updated item"
list.contains found names "Updated item"
list.join csv names ", "
list.split words "one two three" " "
list.erase names 0
list.delete names
```

`list.get`, `list.set`, and `list.erase` fail the event with a descriptive error when an index is invalid. `list.clear` keeps the list; `list.delete` removes it.

## Host integration

- `call command arg...` passes resolved arguments to the host. Built-in commands are handled by the application; unhandled commands are offered to native extensions.
- `emit event-name` dispatches another feature event.
- `consume` marks the event as handled and ends all remaining feature blocks for that event dispatch, allowing input handlers to suppress default handling.
- `stop` ends only the current event block without marking it handled.
- `call audio.play relative-or-absolute-wav-path` starts asynchronous Windows WAV playback; `call audio.stop` stops the current PlaySound stream.

The host publishes event state such as `tool.active`, `pointer.in_canvas`, `pointer.x`, `pointer.y`, `canvas.x`, `canvas.y`, and key state before the relevant input events. Existing names can be found in the current files under `objects/handlers/`.

## Current Draw safeguards

Straight-line guidance lives in `objects/handlers/draw_and_path.suh`:
- A new point that is almost level, almost upright or almost 45° from the previous point is lined up exactly. Holding Shift (tracked through `key.down`/`key.up` with code 16) skips this so you can draw any angle.
- Small mouse wobbles during a click are ignored, so a click gives a sharp corner and only a real drag makes a curve.
- Every point is put exactly on the nearest grid "+" using the grid size from Options (`draw.grid_snap`), and 45° slants use whole grid steps. This keeps diagonals exact after snapping.
- Clicking the first point still closes the shape.
- The host inserts a point when a click lands on an existing segment of the path. Very thin shapes can therefore swallow clicks at low zoom: zoom in to draw them.

Tested in the running designer on 2026-12-09: wobbly clicks came out level or exactly 45°, a closed lightning region filled correctly, drags made curves, and Shift drew freely.

The settings are in that file's `event app.start` block. Grid snapping itself is done by the host within `setting.canvas.snap_tolerance_screen_px`, which is 3 px (`objects/ui/layout/panels.sui`).


When Draw is active, the Delete key always goes to the `path.point-delete` host command and is consumed, so it can never fall through and delete a whole shape. `path.point-delete` removes the selected point and joins its neighbours as one undo step; it refuses to go below 3 points for a region or 2 for a line and says to use `Remove + Items` instead. The layer removal control is labeled `Remove + Items` to make its destructive effect clear; the current host still removes the layer's contents with it.

## Pen commands (Draw, 2026-12-10)

Draw is a Pen tool like the one in After Effects. The routing is in `objects/handlers/draw_and_path.suh`; the host commands are:
- `path.pointer-down x y [rawx rawy]`, `path.pointer-move x y [rawx rawy]`, `path.pointer-up`: one press/drag/release gesture. `x y` is the snapped and straightened point, `rawx rawy` the real pointer position used for hit testing. Ctrl, Alt, Shift and Space are read from the keyboard.
- `path.hover [x y]`: updates the hover label and status hint (no arguments clears it).
- `path.escape`: finishes the drawn path as an open Stroke, or cancels it if it has only one point.
- `path.point-delete`: deletes all selected points (also while drawing), with the same minimum-point rules.
- `path.nudge dx dy`: moves the selected points (Shift multiplies by 10).
- `path.set-closed true|false`: makes the selected shape a filled Region or an open Stroke (never on an Action Layer's Pathing line).
- `appearance.stroke-width N`: sets the line width of the selected shape.

## Pathing commands (2026-12-10)

Pathing makes an Action Layer's path automatically; nothing is drawn by hand. The routing is in `objects/handlers/draw_and_path.suh`; the host commands are:
- `pathing.pointer-down x y`: a click in document coordinates. It lands on the region's outline (a corner or a segment middle within 8 screen pixels, Shift = no snapping; otherwise the nearest outline point). The first click sets the start (green, 0 %); the second sets the end (red, 100 %) and creates the path through the middle of the region as one undo step. A later click starts over. Refused with a status message when the selected layer is not an Action Layer or has no closed region.
- `pathing.hover [x y]`: shows the ring where a click would land (no arguments hides it).
- `pathing.cancel`: forgets a start that has no end yet (the old path stays). Returns false when there was nothing to cancel.
- The host publishes `pathing.pending` (`true` between the two clicks).
- The path is stored as the layer's open Polyline (first point = start, last = end), the same "Pathing line" the exporter already skips. The host recomputes it whenever the region changes (Draw, Stretch, move, scale, rotate), keeping start and end at the same place on the outline. The geometry is in `build/src/Centerline.cpp` (distance-field ridge, with side matching by dynamic time warping as a fallback).
- The host publishes `path.first.x/y` and `path.last.x/y` so the straight-line guidance can line up with the end point being continued.

Right-pane items in `objects/ui/panels/options/` may share a line: items with the same `row=` value are laid out side by side (used by the stroke width buttons).

The Draw color controls are scoped to the selected Visual or Action Layer (`scope=visual,action`). The runtime definition format does not expose a path-type condition for showing Region-only and Stroke-only properties, so it cannot yet switch those controls based on whether a Region or Stroke is selected.

## Vector fill ramps

`appearance.fill-gradient` assigns a linear or radial fill to the current drawing style and any selected objects. Supply two or more offset/color pairs; offsets range from `0` to `1`, and colors use `#RRGGBB` or `0xRRGGBB`.

```text
call appearance.fill-gradient linear 0 0 1920 0 0 #152642 0.35 #35A6AA 0.7 #F5BE55 1 #F4F7FA
call appearance.fill-gradient radial 960 540 1920 1080 0 #FFFFFF 1 #152642
```

`shape.wave` creates a sampled wave as a polyline or smoothed Bézier path. Arguments are baseline start/end coordinates, amplitude, wavelength, sample spacing, phase in radians, skew per document unit, seeded random displacement, seed, and `curved` or `straight`. Sample spacing is capped to 10,000 points for a single generated object.

```text
call shape.wave 100 300 900 300 40 180 8 0 0 0 1 curved
call shape.wave 100 400 900 400 25 120 6 0.5 0.02 3 42 straight
```

`shape.spline` turns three or more coordinate pairs into a smooth Catmull–Rom-style Bézier path. Add `closed` after the last pair to make a closed loop.

```text
call shape.spline 100 300 180 120 300 260 420 150 520 320
call shape.spline 100 300 180 120 300 260 420 150 520 320 closed
```

For native functionality beyond this interpreted language, see `objects/modules/README.md` and the C-compatible ABI header at `objects/modules/sdk/PluginAPI.h`.
