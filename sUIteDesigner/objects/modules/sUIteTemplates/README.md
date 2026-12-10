# sUIte Templates

When a frame-type button (`parent_type_<key>`) is pressed on an empty design, this module:
1. Copies `presets/frames/<key>.suiDoc` to `My designs/<Name> N.suiDoc`.
2. Opens that copy. The designer has no "open this file" command, so the module calls `document.open` and fills in the Open window itself from a short helper thread.

If there's no template file, as with Custom frame, nothing happens and the frame stays empty. A design that already has shapes is never replaced.

Notes:
- The designer keeps calling `on_idle` while its Open window is showing. The job is therefore taken off the queue first and guarded with `g_busy`; without that, it opened 13 copies and crashed.
- To compile, run this from this folder:
  `zig c++ -target x86_64-windows-gnu -std=c++17 -O2 -shared -DUNICODE -D_UNICODE -o sUIteTemplates.suiplugin.dll Templates.cpp -luser32`
- Restart the designer after replacing the DLL.
