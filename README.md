# sUIte

Draw your own World of Warcraft (WoW Forever) interface, then play with it in game.

| Folder | What it is |
|---|---|
| `sUIteDesigner/` | **sUIte Designer**, the Windows drawing program. Start `sUIteDesigner.exe`. New features are added as files in `objects/` and modules in `objects/modules/`; the program itself is never rebuilt. |
| `AddOns/sUIte/` | The WoW addon that shows the layouts in game. |
| `AddOns/sUIte_Presets/` | Ready-made layouts: Lightning, Classic, Minimal. |
| `AddOns/sUIte_Layout_*/` | Layouts exported from the designer. |

## Getting started

1. Start `sUIteDesigner/sUIteDesigner.exe` and draw. The guides are in `sUIteDesigner/docs/` (`guide_en.md`, `guide_sv.md`, and `sUIte_Designer_forklaring_sv.md`, the Swedish walkthrough).
2. Press **Export**. The design becomes a folder `sUIte_Layout_<Name>` in WoW's `Interface\AddOns`.
3. Copy `AddOns/sUIte` (and `AddOns/sUIte_Presets` if you want the presets) into `World of Warcraft\_forever_\Interface\AddOns`.
4. Start the game fully (not just `/reload`) and type `/suite layouts`.

The design rules are in `sUIteDesigner/docs/sUIteDesignerDoc.md`.
