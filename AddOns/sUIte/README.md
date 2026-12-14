# sUIte (addon) — v0.6.0, not yet tested in game

The in-game half of sUIte Designer. It loads the designs you export from the designer and builds their frames: pictures, bars that fill along any line, live texts, portraits, the minimap, action bars, buffs and debuffs, the real chat, a quest list, buttons, the micro menu and bags, one meter with 8 modes, a threat display, a one-bag inventory, skins for Blizzard windows, party and raid frames, a settings window whose designed controls work, and small pieces of custom code. From 0.5.0 everything the addon draws or reskins (windows, Edit Mode, menus, tooltips, chat, action / micro / bag buttons) uses the design's own style kit instead of Blizzard art.

## Install

1. In sUIte Designer, click **Export**, pick your WoW Forever folder and a design name. The designer finds `Interface\AddOns` by itself. If sUIte isn't installed there, it copies this addon in; if an older sUIte is installed (a lower `## Version:` in `sUIte.toc`), it updates it. Your exported designs in `sUIte\Designs\` are never touched by an update. Then it writes the design into `sUIte\Designs\<Name>\`.
2. Start the game. After a **new** design or a new/updated addon, restart the game fully (a `/reload` doesn't find new files). After exporting a design again, `/reload` is enough.

You can still copy **`sUIte`** into `World of Warcraft/<your WoW Forever folder>/Interface/AddOns/` by hand.

Older layout folders (`sUIte_Presets`, `sUIte_Layout_<Name>`) still work. Keep them next to `sUIte` and they show up in the same lists.

## Using several designs

`/suite designs` opens a window with a checkbox per design. Tick as many as you like: for example one design for your unit frames and another for the minimap and action bars. The most recently exported design is used to begin with, and a newly exported design is turned on when the game first sees it.

If two designs in use both provide the same thing (the player frame, the target's health bar, the party frames, the minimap, the same action bar, the chat, the micro menu, the bags, a skin for the same window, the settings window), the one marked "Hide other elements like this" in the designer wins. If both or neither are marked, a window shows the two next to each other, drawn small from their real pictures. Click **Use this one** under the one you want; the other one is hidden. The choice is remembered. Until you choose, the design you turned on first wins. `/suite conflicts` opens the window again.

## Commands

| Command | What it does |
|---|---|
| `/suite` | Help |
| `/suite designs` | The chooser: use one whole UI, or pick per widget / per pack which design provides it (shown at first login and when a new design appears) |
| `/suite conflicts` | Compare designs that provide the same frame or bar, and pick one |
| `/suite settings` | Open or close the settings window: show/hide and resize frames |
| `/suite layouts` | A window to use only one design or layout. Click one to switch right away |
| `/suite list` / `/suite list <number or name>` | The same in chat |
| `/suite unlock` / `/suite lock` | Drag frames around / stop |
| `/suite reset` | Put everything back where it was designed |
| `/suite blizzard` | Hide or show the Blizzard frames your designs replace |
| `/suite bags` / `/suite bags on\|off` | Open the one-bag / fall back to Blizzard's bags |
| `/suite taint [clear\|stack]` | Show actions the game blocked for sUIte (for bug reports) |
| `/suite debug` | Extra chat messages (also says which text ids aren't supported) |

None of this can be changed in combat, because unit frames and action buttons are protected frames. Changes made in combat happen when combat ends.

## What a design can contain

- **Pictures**: every shape becomes an SVG drawn with `CreateVectorGraphics`.
- **Bars** for health, power, cast, threat, XP, rested XP, reputation, breath and fatigue. A bar with a **Pathing line** fills along that line, around corners and curves. Health bars also show incoming heals and shields.
- **Cast bars** like Quartz: hidden while the unit isn't casting (a frame that is only a cast bar hides as a whole), a **Lag Bar** (your latency, drawn over the end of a cast or the start of a channel) and a **spark** at the fill edge. A **cast icon** layer shows the spell's icon while casting. **XP bars** show rested XP after the fill.
- **Opacity** per frame and layer, as set in the designer.
- **Any page size**: the designer's screen bounds (2K, 21:9, ...) are scaled to fit your screen.
- **Hidden until opened**: frames drawn outside the page (settings windows, panels) are hidden at login and open centred on the screen: `/suite settings`, or the **Open** box of a settings window that links them.
- **Texts** with live values, for example `{uf.target.name} {uf.target.health.percent}`. See `EXPORT_FORMAT.md` for every id. Unknown ids just show nothing.
- **Portrait** (round if the client supports masks, otherwise square), **elite marker** (only on elite, rare and boss units), **minimap** (the game's minimap moved into your box, round or square).
- **Action bars**: one layer is one Blizzard bar (1–8, pet or stance) with real buttons: icons, cooldowns, counts, key text, range and mana tint, tooltips, drag and drop. Your normal keys for that bar work. Bar 1 changes page with stances, forms, stealth and vehicles.
- **Buffs and debuffs**: icons with time left, stacks, swipe, tooltip and debuff-type borders. Right-click one of your buffs to cancel it.
- **Chat**: the real Blizzard chat with all its tabs is moved into your chat box, and the edit box into your input box.
- **Quest list**: every quest in your log, grouped by zone and coloured by level, with objectives. Scroll with the wheel, click a zone to fold it, click a quest to open it, Shift-click to track it.
- **Buttons**: pictures that open game windows (character, spellbook, talents, map, bags, game menu...), the settings window, or your own hidden-until-opened panels.
- **Micro menu and bags**: the real Blizzard buttons moved into your design.
- **Meters**: damage, healing, dps, hps, damage taken and threat, from the client's damage meter if it has one, otherwise from sUIte's own combat log counter. Right-click switches current fight / overall, Shift + right-click resets.
- **Window skins**: a design drawn behind a Blizzard window (character, spellbook, talents, quest log, bags, ...), optionally hiding the window's own art.
- **Group frames**: party, raid, boss and arena frames are built once per member. Raid frames can also be used in a party ("always"); party frames hide by themselves in a raid. The switch happens in combat too.
- **Hidden Blizzard frames**: the Blizzard frames a design replaces (action bars, micro menu, bags, quest tracker, buffs...) stay hidden even when Blizzard tries to show or move them again, and come back when the design is turned off.
- **Turned-off elements**: elements hidden in the designer can be exported turned off. They show up in the settings window with Show unticked.
- **Settings window**: a Settings Window frame in your design becomes a real window (`/suite settings`) with show/hide and size per frame and per section.
- **Custom code**: small Lua scripts that run in a sandbox. What they can and can't do is described under "Custom code" in `EXPORT_FORMAT.md`.

## Files

- `Style.lua`: the style kit (`S.Style`): nine-slice art, stripping Blizzard art, skinning buttons, checkboxes, sliders, tabs, dropdowns, edit boxes and scrollbars.
- `Config.lua`: the settings registry (`S.Config`) and profiles.
- `Controls.lua`: designed controls that work (toggles, sliders, dropdowns, tabs, pages, scroll areas, lists).
- `Bags.lua`, `BagsData.lua`, `BagsFlags.lua`: the one-bag (sections, sorting, virtual stacks, auto-fill, other characters).
- `Chat.lua`: sUIte's own chat (Blizzard's chat frames stay invisible and feed it), tabs, links, copy, combat log filters, input without Alt.
- `Cooldowns.lua`: hides Blizzard's Cooldown Manager; sUIte's own cooldown bar (off by default).
- `Core.lua`: `sUIte.RegisterDesign` / `sUIte.RegisterLayout`, which designs are active, conflicts, start-up, page roots and scaling, frames that are hidden until opened, saved settings and slash commands.
- `Bindings.lua`: live values for texts and bars, cast bars (lag, spark, hiding while idle) and rested XP. It is safe with WoW Forever's *secret values*.
- `Render.lua`: builds parents and layers (pictures, bars and slices, texts, portrait, elite, cast icon, minimap, group cells and their party/raid switching), hides and watches the Blizzard frames a design replaces, previews, unlock/move.
- `ActionBars.lua`: action bar layers (bars 1–8, pet, stance), paging and key bindings.
- `Widgets.lua`: auras, the quest list, chat and chat input, buttons, micro menu and bags.
- `Meter.lua`: meters, the combat log counter and the `meter.*` text ids.
- `Skins.lua`: window skins behind Blizzard windows, and the generic reskin of every Blizzard window, Edit Mode, menus and tooltips.
- `Sandbox.lua`: runs custom code.
- `Settings.lua`: the settings window.
- `Designs.lua`: the `/suite designs` and conflict windows.
- `Picker.lua`: the `/suite layouts` window.
- `Designs/Designs.xml`: loads the exported designs (rewritten by the designer on every export).
- `EXPORT_FORMAT.md`: the file format the designer exports.

Account wide in `sUIteBagsDB`: every character's bags, bank and money (for the one-bag). Saved per character in `sUIteDB`: settings (`config`, with profiles), which designs are active, the conflict choices, moved positions, and hidden / turned-on frames and sizes from the settings window.

## How shaped bars work

A bar is a normal `StatusBar` with an invisible fill texture. A clipping frame is anchored to that texture, and the SVG bar shape sits inside the clipping frame. As the game fills the StatusBar, the clip window grows and reveals more of the shape. A bar along a Pathing line is cut into many small slices, each one such a StatusBar covering its own part of the bar. While health is secret (in combat or PvP), the addon doesn't do any math on it: each slice gets its own curve and the game works out how full that slice is.

## First things to test in game (0.6.0)

1. First login with several designs: the chooser (whole UI / per widget). Nothing from another design may overlap.
2. No "sUIte has been blocked" popup (if one shows: `/suite taint stack` and send the text).
3. Chat: sUIte's own tabs and text, links, whisper → `/cast` / `/target` in the same box, combat log filters, arrows without Alt.
4. Edit Mode and the world map: one sUIte background per window/control, no Blizzard pieces left.
5. Health bar green→yellow→red, resource bar colour by power type; XP text with rested %, 10 segments.
6. Pet bar only with a pet; no stance strip on a class without forms (the player frame gets shorter).

### From 0.5.0

1. Keys and clicks cast (Settings → Action Bars → Activate on down-press / release / both). Clicking a unit frame targets it; right-click opens the menu.
2. The settings window: every tab, checkbox, slider, dropdown, scroll area and the Frames list work; OK / Cancel / Reset.
3. No Blizzard art: Edit Mode (also with Advanced Options open), character / spellbook / talents / social / settings windows, right-click menus, tooltips, chat tabs and edit box, action / micro / bag buttons.
4. The meter: click the title for the 8 modes; Threat shows only with an attackable target.
5. Buff bars, quest bars, XP segments, name format.
6. The one-bag: B opens it; sections, sort, virtual stacks, special bags filled first, bank, other characters, sell junk.

### From 0.4.0

1. Does `SetSVG` load the exported SVGs (gradients, strokes, opacity, pointed line ends)?
2. Does a bar with a curved or zig-zag Pathing line fill smoothly, without gaps between slices, at 0 %, 50 % and 100 %?
3. Does it keep working in combat (secret values), and do heals and shields show out of combat?
4. Do texts like `{uf.player.health.percent}` update in and out of combat?
5. Are the portrait round, the minimap moved and round, and the action buttons clickable with your keys?
6. Tick two designs that both have a player frame: does the conflict window show both, and does the choice stick after `/reload`?
7. `/suite settings`: do show/hide and size work and stay after `/reload`?
8. Cast a spell: does the cast bar appear, fill, show the red lag zone at its end and the spark, and hide when the cast ends? A channel: is the lag zone at the start? Does the cast icon show? Does it work for the target (`UnitCastingInfo` for other units may be missing on this client)?
9. A design with a 21:9 or 2K page: is it scaled to the screen and centred?
10. A settings window drawn outside the page: hidden at login, centred when opened with `/suite settings`; does **Open** on a linked panel open it centred?
11. Layers with opacity: do they look as in the designer (an SVG with its own transparency on top of a layer alpha)?
12. Action bars: are the buttons big and square, one bar per layer? Do keys, drag and drop, cooldowns and range tint work? Does bar 1 page in cat/bear form, stealth and vehicles? Do the pet and stance bars show the right buttons?
13. Are the Blizzard action bars, micro menu, bags, objective tracker and buff frame gone, also after `/reload`, after changing Edit Mode layouts and after a fight? Do they come back when the design is turned off?
14. Buffs and debuffs: right row, time left, stacks, tooltip, debuff border colours; right-click cancels a buff.
15. Chat: is the chat with all tabs inside the box, the edit box inside the input box, and do new messages, scrolling, links and new chat windows still work?
16. Quest list: all quests, scroll, fold, click, Shift-click.
17. Buttons: does each one open its window without "action blocked" messages, in and out of combat?
18. Meters: numbers during a fight, for party members and pets; threat on a target; does the client have `C_DamageMeter`?
19. Window skins: open the character window: is the design behind it and its art gone? Load-on-demand windows (talents, professions)?
20. Party and raid: join a party and a raid (also in combat): do the right frames show?

## Not verified yet (client functions that may be missing)

Every one of these is guarded, so a missing function only switches the feature off: `UnitCastingInfo` / `UnitChannelInfo` (otherwise `CastingInfo` / `ChannelInfo`, player only), `GetNetStats` (no Lag Bar without it), `SetBlendMode` (spark), `C_CurveUtil` and `UnitHealthPercent`/`UnitPowerPercent` with a curve, `UnitGetIncomingHeals`, `UnitGetTotalAbsorbs`, `UnitHealthMissing`, `CreateMaskTexture`/`AddMaskTexture` (round portrait), `Minimap:SetMaskTexture`, `SetOverrideBindingClick`, `ActionButtonTemplate`, `C_UnitAuras`, `C_Map.GetPlayerMapPosition`, `C_QuestLog`, `C_Container`, `C_Reputation`, `C_DamageMeter` (its field names are a best guess; without it sUIte counts the combat log itself), `C_ActionBar.GetActionCooldown`, `GetOverrideBarIndex` / `GetVehicleBarIndex` / `GetTempShapeshiftBarIndex`, `UnitDetailedThreatSituation`, `GetQuestDifficultyColor`, `QuestMapFrame_OpenToQuestDetails`, `C_UnitAuras.GetAuraApplicationDisplayCount`, `HideBase` on Edit Mode frames, the `cancelaura` secure action, the `[bonusbar]` / `[bar]` / `[group]` state driver conditions.

## Tests

The addon is tested outside the game with a fake WoW written in Luau (run with Lune; not part of the addon): every layer kind, action bars 1–8 / pet / stance with paging and keys, auras (buffs, debuffs, secret values), a quest list with 30 quests and wheel scrolling, chat placement, every button action, micro menu and bags, meters with a simulated fight, window skins, turned-off parents and layers, party / raid switching, Blizzard frames hidden and restored, conflicts between designs, logging in during combat, old exports; on a modern and on a classic-style client.
