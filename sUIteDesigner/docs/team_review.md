# Team review: bugs, fixes and improvements (2026-12-09)

Three reviewers worked from source files only:
1. Runtime files and plugin SDK
2. Product and roadmap
3. The new in-game addon, checked against `api.json`

Nobody opened `build/`, and nothing was built or launched.

---

## 🚧 The big blocker: Export

Two facts:
- **WoW Forever can draw SVG natively.** `api.json` has `Frame:CreateVectorGraphics()` and `:SetSVG(file)`.
- **Addon Lua can't read files.** So an export must be a small **addon folder**: `.svg` files for the look, plus a `layout.lua` that says where things go and what they track. The contract is written down in `../AddOns/sUIte/EXPORT_FORMAT.md`.

**The designer can't produce that folder yet.** A plugin DLL could write the SVG shapes, because `PluginAPI.h` exposes points, Bézier nodes and fills. But the public ABI has **no** access to:
- the Parent/Layer tree, their names, or which objects belong to which layer
- the parent component type ("Player Frame") or the layer type (Vis Layer / Progress Bar)
- Pathing start/end, Stretch modes, or Element bindings
- the document path and whether it has unsaved changes

**Project rule:** new functionality must never depend on modifying or recompiling the executable (`goals_and_current_features.md`, `README.md`, `AGENT.md`). A host rebuild is **not** an option. Export has to arrive as a runtime extension: a native module (`objects/modules/*.suiplugin.dll`) and/or `.suf`/`.suh` scripts. Ways to get the missing data within that rule:

| Option | Notes |
|---|---|
| A. Exporter module that tracks the tree itself | The module watches the events and commands it can see, and keeps its own record of parents, layers, types and bindings in `custom_data` or its own sidecar file. Which events and state keys the host exposes has to be found from `objects/` files and runtime logs only. |
| B. Exporter module that reads saved project files | Reverse-engineer the save format from a project the user saves (outside `build/`). It's undocumented, so it may break if the format changes. |
| C. Ask in the designer | At export time, the module asks for whatever it can't see (for example which layer is the health bar). This is the most robust, and costs a few clicks per export. |

The module's C++ source can be written in `objects/modules/`. Compiling it into a DLL is up to the plugin author's own toolchain (see `objects/modules/README.md`). The agent may not compile it.

**Chosen (2026-12-09): B + C.** The module source is in `objects/modules/sUIteExport/` (see its README). The Export button sends `suite.export`. It is compiled (Zig, with the user's explicit permission, plugin only) to `objects/modules/sUIteExport/sUIteExport.suiplugin.dll`, and tested end to end against a stand-in host that served a sample design. On 2026-12-09 it also ran in the real designer: a drawn lightning health bar exported correctly to the project and WoW folders. The in-game test is still to do.

~~This is your decision.~~ The Export button itself needs no rebuild: `action=suite.export` in `objects/ui/toolbar/project/export.sui` sends the command to plugins.

---

## 🐞 Bugs in runtime files

| # | Where | Problem | Fix | Status |
|---|---|---|---|---|
| 1 | `objects/features/README.md` | Code fences were broken (one never closed, one stray), so half the page rendered wrong | Close and remove fences | ✅ **Fixed** |
| 2 | `objects/handlers/draw_and_path.suh` (key.down) | **Esc and Enter are always swallowed** while Draw or Pathing is active, even with nothing being drawn, so Esc can never deselect or close things | Wrap them in `if $path.drawing == true` (Draw) / `if $pathing.drawing == true` (Pathing) and `consume` only inside | ✅ **Fixed** 2026-12-09, tried in the app |
| 3 | same file, Pathing | Pathing only handles left-down and double-click. There is no move, up or right-click handling, so its points can't be dragged | Add `pathing.pointer-move` / `pointer-up` handlers *if the host has those commands* | Proposed (unverifiable without `build/`) |
| 4 | same file, line with `$path.point.selected >= 0` | A numeric comparison on a key that may be unset could abort the rest of the key handler | Set `path.point.selected -1` at start-up | ✅ **Fixed** 2026-12-09 (`event app.start` in the same file) |
| 5 | `objects/ui/panels/options/theme_light.sui` | `theme.set light` exists, but there is no `objects/ui/theme/light.sui`, only `dark.sui`. Light may do nothing | Add `light.sui` with the same `setting.theme.*` keys | On hold: `dark.sui` doesn't name its theme, so a second settings file with the same keys might override Dark. Check how the host picks the file first |

## ⚠️ Inconsistencies

- `export.sui`, `presets.sui`, `share.sui`, `help.sui` and `options.sui` have **no `action`**. The dialog menu items under `dialogs/` have no `id` or `action`.
- `goals_and_current_features.md` says the Save and Save As buttons aren't wired, but `save.sui` and `save_as.sui` have `document.save` / `document.save-as` actions. Either the doc or the files are out of date.
- `group=` means two different things. Sometimes it's a group key (`parent`, `visual`, `primary`); sometimes it's tooltip text (`"0 - 100 px"`, `"Default preset"`). A separate `tooltip=` key would help.
- Snap tolerance: `panels.sui` uses **2 px**, but `docs/partial_goal.txt` says **2.5 px**.
- The Overlap rules contradict each other ("Visual can't overlap Active" and "Active can overlap Visual"). Suggested reading: *Active layers always draw above Visual layers.*
- The Stretch spec's "Static" describes designer-side linked moving, which conflicts with "Select is designer-only".

## 🔌 Plugin SDK notes (`objects/modules/sdk/PluginAPI.h`)

- Object `type` 1–6, the `layer` field, log levels and `capability_flags` have **no documented meanings or constants**.
- The return value of `initialize` is undocumented.
- The header says future fields are added "after this array", but optional fields already sit after `reserved[24]`, so the reserved slots can never be used safely.
- Example plugin: `OnCommand` reports "not handled" when `log` is missing, which ties two unrelated things together.
- The README promises plugin events but never lists event names or payloads.

---

## 💡 Improvements, ranked (most value for least effort first)

1. **"Unsaved changes?" prompt on New and Ctrl+N.** Right now New wipes everything instantly; see the warning in the kids' guide. This can be done without a rebuild: a `.suh` handler consumes Ctrl+N, and `new.sui` points at a plugin command that shows the six-button dialog.
2. **Autosave/recovery plugin** using `on_idle`.
3. **Confirm before Remove + Items / Remove Parent.**
4. **Bars built for secret values.** Already done in the addon: StatusBar plus a clip frame, so the addon never does math on health.
5. **Rewrite the Stretch spec** so it says what actually resizes in game. For v1, use edge-anchored pieces per parent.
6. **An Element catalog as data files**: each entry lists its game API, event and secret-safe display. Start with about 15 elements.
7. **Write down the coordinate contract** (1920×1080 → screen, y flip, ultrawide). It's done in `EXPORT_FORMAT.md`.
8. **Document `.suiDoc`** so saves aren't locked into an undocumented binary format.
9. **Smoother on-screen drawing.** Lines are drawn without anti-aliasing (`Screenshots/JaggiesAF.png`). A plugin could draw an anti-aliased overlay in `on_paint`.
10. **Drop the 3×3 tile manager.** A vector canvas doesn't need it.
11. **Postpone Presets/Share.** It needs a server and moderation, and loading other people's files safely.

### Parts of the spec WoW won't allow

- **Login, realm and character-select screens.** Addons can't touch them.
- **Action bars** are protected: they can't be moved, shown or hidden in combat.
- **The map and minimap** can be reshaped, not rebuilt from nothing.
- **Combat-log damage meters** are limited by secret values. Use `C_DamageMeter` instead (it exists in `api.json`).

Suggested wording: *"Restyle and re-lay-out anything the game lets addons touch."*

---

## 🗺️ Roadmap

| Phase | Goal |
|---|---|
| **0: Test** | Test the example addon in game: does `SetSVG` handle the SVGs, do bars fill both ways, are new files picked up on `/reload`? Click through the designer by hand. Pick the exporter approach (A, B or C above). Write the New-guard and autosave plugin. |
| **1: MVP** | *"A player and target frame drawn in the designer works in game, in combat."* An exporter plugin writes the addon folder. The `sUIte` addon already reads it. |
| **2** | Element catalog, cast bars, party frames, Pathing turned into bar direction, simple stretch. |
| **3** | Per-line stretch, bars that follow curves, Help bubbles, Presets/Share. |

---

## Addon review: fixes applied

The new addon (`../AddOns/sUIte`) was checked against `api.json`. All the calls it makes exist with matching arguments. Fixed after review:
- **Frame-level ordering.** A bar's fill could draw on top of later layers, such as HP text.
- **Fragile argument passing** (`unpack` with a `nil` hole) for `UnitPowerPercent`.
- **Percent-scale detection** could guess wrong at 0 health.
- **Detection now runs inside `pcall`**, so it can't break login.
- **`UnitName`'s second return value** (realm) is no longer passed to `SetText`.
- **An empty bar** hides its fill when the value is known to be 0.
- **Health/power refreshed twice** per change: the duplicate power event was removed.
- **SVG borders** were half cut off at the edge.

**Still unverified until tested in game:**
- the `Enum.StatusBarInterpolation` names
- whether `SetFormattedText` accepts secret numbers (if not, there's a fallback)
- how the clip behaves at exactly 0 with secret values
- whether `RegisterUnitWatch` works on non-clickable unit frames
