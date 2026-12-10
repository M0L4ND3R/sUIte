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

## Project layout

- `sUIteDesigner.exe` — the native application host.
- `objects/` — live runtime definitions, scripts, handler files, module SDK, and optional modules.
- `build/` — bootstrap C++ source and the initial runtime template, kept for transparent source inspection.
- `build.bat` — the one-time bootstrap entry point. After its successful final run, it records a completion marker under `logs/` and refuses another project build.
- `docs/` — project goal source material.
- `logs/` — bootstrap and runtime diagnostics.

The final bootstrap writes the executable to the project root and runtime seed files to `objects/`; it does not write build outputs into `build/`. After a successful run, the script writes `logs/bootstrap-finalized.txt` and refuses another project build. The permanent executable has no runtime dependency on `build/` or `build.bat`.

## Platform

- Windows x64. Windows 10 is the development target; other Windows versions have not been verified.
- The host uses Windows system libraries and a statically linked C/C++ runtime. It does not require Python, Node.js, a JavaScript/web runtime, or third-party runtime packages.
- Native plugin authors provide their own compatible Windows x64 C/C++ toolchain when they choose to produce a DLL. This does not require rebuilding the host.
