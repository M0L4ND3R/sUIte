# sUIte Designer

**Single-to-Universal Interface trace editor**

sUIte Designer is a native Windows application with a permanent executable and a separately editable runtime tree. The executable provides the native host; files under `objects/` define the current interface and can add behavior after the host has been built.

## Runtime-first architecture

The host reads runtime files beside `sUIteDesigner.exe`. It does not load source files or runtime templates from `build/` after launch.

- `objects/ui/**/*.sui` — editable UI items, layout settings, toolbar controls, panels, and themes supported by the current UI renderer.
- `objects/features/**/*.suf` — application feature/event scripts.
- `objects/handlers/**/*.suh` — editable event and input handlers.
- `objects/modules/**/*.suiplugin.dll` — optional native extensions discovered recursively at startup.

Files in these locations can be added, changed, or removed without rebuilding the host. Changes to `.sui`, `.suf`, and `.suh` files are detected and reloaded about once per second while the application runs. Native modules are loaded at startup, so restart the application to load module additions or replacements. These runtime files are interpreted or loaded by the executable; native modules use the extension ABI described in [`objects/modules/README.md`](objects/modules/README.md), with the public header at [`objects/modules/sdk/PluginAPI.h`](objects/modules/sdk/PluginAPI.h).

## Extension capabilities

The built-in feature language provides event dispatch, state, conditionals, bounded loops, arithmetic, string operations, lists, and host-command calls. Its syntax and limits are documented in [`objects/features/README.md`](objects/features/README.md).

Native extensions can add commands, react to application events, render using the provided native drawing context, handle eligible window messages, and read or modify application state, files, document objects, paths, selection, and undo/redo history. A module can implement its own workflows and internal subsystems without adding those implementations to the host executable. The API is designed so that additions such as custom geometry, 3D rendering, ray tracing, forms, file formats, or unrelated native workflows can be supplied as modules; those examples do not define a limit on module behavior.

The host cannot create behavior that has not been supplied as a runtime definition, script, or module. A new native behavior must arrive as a compatible Windows x64 DLL. Building that DLL is separate from building the host; adding or replacing it does not rebuild or replace `sUIteDesigner.exe`. Modules execute in-process with the application's permissions, so use modules from sources you trust.

## Draw masks

Draw creates vector masks from anchor points and connecting straight or Bézier segments. It supports open Strokes and closed Regions, point and curve editing, point-type cycling, and grid snapping. It is path and mask editing, not freehand painting. The editable input routing lives in `objects/handlers/draw_and_path.suh`; reusable path geometry and the native document model are provided by the host.

Draw behaves like the After Effects Pen tool, without automatic features:

| Action | Input |
|---|---|
| Corner point / smooth point | Click / click-drag (while dragging: Shift = 45° steps, Alt = break the handle, Space = move the point) |
| Close as a filled Region | Click the first point |
| Finish as an open Stroke | Enter, Esc or double-click (Esc with one point cancels) |
| Take back the last point while drawing | Ctrl+Z |
| Continue an open path | Click one of its end points while its layer is selected |
| Add a point without changing the shape | Click the outline |
| Corner/smooth toggle | Alt+click a point |
| New handles / break a handle | Alt+drag a point / Alt+drag a handle |
| Move only (no new points) | Hold Ctrl |
| Delete a point | Ctrl+Alt+click it, or select it and press Delete |
| Select several points / nudge | Shift+click, then arrow keys (Shift = 10) |
| Cycle point type | Right-click a point |

The right pane has Close path (Region), Open path (Stroke) and stroke widths 1/2/3/5/8 px. Open paths are never filled and export with `fill="none"`.

Rename a parent or layer by double-clicking its row or pressing F2 (Enter keeps, Esc cancels, Ctrl+Z undoes). Names are unique within their parent.

## Project layout

- `sUIteDesigner.exe` — the native application host.
- `objects/` — live runtime definitions, scripts, handler files, module SDK, and optional modules.
- `build/` — the host's C++ source and the runtime template that `build.bat` uses.
- `build.bat` — builds `sUIteDesigner.exe` from `build/src`. Close the designer first; run it as often as needed (see `build/README.md`).
- `docs/` — project goal source material.
- `logs/` — build and runtime diagnostics (`build.log`, `runtime.log`).

`build.bat` writes the executable to the project root and adds missing runtime seed files to `objects/`; it does not write build outputs into `build/`. It compiles with Visual C++ if installed, otherwise with Zig, and moves the previous `sUIteDesigner.exe` to the Recycle Bin only after a successful compile. The executable has no runtime dependency on `build/` or `build.bat`.

## Platform

- Windows x64. Windows 10 is the development target; other Windows versions have not been verified.
- The host uses Windows system libraries and a statically linked C/C++ runtime. It does not require Python, Node.js, a JavaScript/web runtime, or third-party runtime packages.
- Native plugin authors provide their own compatible Windows x64 C/C++ toolchain when they choose to produce a DLL. This does not require rebuilding the host.
