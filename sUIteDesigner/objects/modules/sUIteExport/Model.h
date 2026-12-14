#pragma once
// sUIte Export module: shared data types.
//
// The module reads a snapshot of the open design (.suiDoc format 4 to 7), turns it
// into a "design" (parents, layers, roles, bindings) and writes it into the sUIte addon
// (installing or updating the addon first when it is missing or older, Install.cpp):
//     <WoW>\Interface\AddOns\sUIte\Designs\<Name>.svg          the whole design (the page, 1920x1080 by default)
//     <WoW>\Interface\AddOns\sUIte\Designs\<Name>\layout.lua   what the addon runs
//     <WoW>\Interface\AddOns\sUIte\Designs\<Name>\parts\*.svg  one picture per layer / bar slice
//     <WoW>\Interface\AddOns\sUIte\Designs\Designs.xml         loads every design's layout.lua
// The contract is AddOns/sUIte/EXPORT_FORMAT.md (format 2).

#include "../sdk/PluginAPI.h"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace sx {

// ---------------------------------------------------------------- geometry basics

struct Box {
    double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    bool empty = true;
    void Add(double x, double y);
    void Add(const Box& other);
    double W() const { return empty ? 0 : x1 - x0; }
    double H() const { return empty ? 0 : y1 - y0; }
};

struct Pt {
    double x = 0, y = 0;
};
using Poly = std::vector<Pt>;

// One anchor of a path with its two Bezier handles in absolute document
// coordinates. A handle equal to its anchor means "no curve on that side".
struct Node {
    double x = 0, y = 0;
    double inX = 0, inY = 0;
    double outX = 0, outY = 0;
};

struct GradStop {
    double offset = 0;
    uint32_t color = 0;   // COLORREF: 0x00BBGGRR
    double opacity = 1;
};

struct Fill {
    uint32_t style = 0;   // 0 solid, 1 linear, 2 radial
    double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
    std::vector<GradStop> stops;
};

// One drawn object of the document.
struct Shape {
    uint64_t id = 0;
    uint32_t type = 0;          // 1 freehand, 2 polyline, 3 rectangle, 4 ellipse, 5 line, 6 bezier
    bool filled = false;
    bool closed = false;
    bool visible = true;
    uint32_t strokeColor = 0;
    uint32_t fillColor = 0;
    double strokeWidth = 0;
    uint32_t lineCap = 0;       // 0 round, 1 flat, 2 square, 3 pointed (format 6)
    std::vector<Node> nodes;
    bool hasFill = false;       // a gradient (style 1 or 2 with 2+ stops)
    Fill fill;
    Box box;                    // anchors and handles (curves never leave this box)
    uint64_t parentId = 0, layerId = 0;
    size_t order = 0;           // index in the document's object list (= drawing order)
};

// One parent (kind 1) or layer (kind 3 Visual, 4 Action; 2 = old layer) of the Frames / Layers tree.
struct TreeItem {
    uint64_t id = 0, parent = 0;
    uint32_t kind = 0;
    bool visible = true, locked = false;
    std::wstring name, type;
    std::vector<std::pair<std::wstring, std::wstring>> props;   // format 6
    std::wstring Prop(const std::wstring& key, const std::wstring& fallback = L"") const;
    bool HasProp(const std::wstring& key) const;
};

struct Doc {
    uint32_t version = 0;
    std::vector<Shape> objects;
    std::vector<TreeItem> tree;
    std::vector<std::pair<std::wstring, std::wstring>> docProps;   // format 7: screen.res, screen.aspect, ...
    int pageW = 1920, pageH = 1080;                                 // format 7: screen.width / screen.height
};

// ---------------------------------------------------------------- the design to write

enum class Role {
    Picture, Bar, Text, Portrait, Elite, Map, ActionBar, Aura, Meter, Custom, CastIcon,
    Chat, ChatInput, QuestList, Button, MicroMenu, Bags,  // 2.2.0 (sUIte 0.4.0)
    BagItems, BagSearch, BagMoney, BagCurrency, BagBar, BagTools,  // 2.3.0 (sUIte 0.5.0): the one-bag window
    Cooldowns                                                      // 2.4.0 (sUIte 0.6.0): the player's spells on cooldown
};

// 2.3.0: a designed control (control.kind / bind / part / options / page), written as control = { ... }
struct ControlInfo {
    std::wstring kind, bind, part, page;                          // empty kind: only `page` (shown on that page)
    std::vector<std::pair<std::wstring, std::wstring>> options;   // dropdown: value -> label
    bool Any() const { return !kind.empty() || !page.empty(); }
};

// 2.3.0: a nine-slice cut of a picture: 9 SVGs (1 = top left ... 9 = bottom right) and the corner sizes
struct NineSlice {
    bool on = false;
    int l = 0, t = 0, r = 0, b = 0;
    std::wstring file;   // "parts/<...>_%d.svg"
};

struct Slice {
    std::vector<std::pair<size_t, Poly>> pieces;   // region shape index -> polygon piece
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;            // absolute design pixels
    std::wstring dir;                              // RIGHT, LEFT, UP, DOWN: the way it fills
    double f0 = 0, f1 = 1;                         // its stretch of the line, 0..1
};

struct OutLayer {
    const TreeItem* item = nullptr;
    std::wstring id, name;
    Role role = Role::Picture;
    std::vector<const Shape*> shapes;   // what is drawn (bars: the region shapes)
    const Shape* pathLine = nullptr;    // bars: the Pathing line
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0; // absolute design pixels (box incl. stroke)
    size_t order = 0;
    double alpha = 1;                   // effective opacity 0..1 (layer x parent, or the layer's own with Limit Break)

    // Bars
    std::wstring source;                // bar_sources.txt id
    bool heal = false, absorb = false, bg = true;
    std::wstring healColor = L"#2E7D32", absorbColor = L"#5AB4F0";
    bool lag = false, spark = false, rested = false;   // cast bars: latency zone and spark; XP bars: rested XP
    std::wstring lagColor = L"#B03A2E", restedColor = L"#4C8DFF";
    double preview = 0.7;
    std::wstring direction = L"RIGHT";  // fallback fill without a path
    std::vector<Slice> slices;
    double pathLength = 0;
    bool hasStroke = false;

    // Texts
    std::wstring text, preview_text, justify = L"CENTER", color = L"#FFFFFF", outline = L"OUTLINE";
    double size = 14;

    // Portrait / elite / map / aura / cast icon
    std::wstring unit, mapShape;

    // Custom code
    std::wstring code;

    // Hidden in the designer (eye closed) and the person chose to switch it off in game too
    bool disabled = false;

    // Action bar (one layer = one Blizzard bar): "1".."8", "pet" or "stance"
    std::wstring bar;
    int buttons = 12, rows = 1;

    // Auras: HELPFUL or HARMFUL, how many icons at most (unit is above)
    std::wstring filter;
    int count = 0;

    // Button: settings, menu, character, ..., close, open:<parent id>
    std::wstring action;

    // Meter: damage, dps, taken, healing, hps, mitigation, utility, impaired (threat from older files); rows of bars
    std::wstring mode;
    int meterRows = 8;

    // 2.3.0 (sUIte 0.5.0)
    ControlInfo control;                // control.* (any layer)
    std::wstring stylePart;             // style.part: this layer is that part of the style kit
    int margin[4] = {-1, -1, -1, -1};   // style.margin "L,T,R,B" (-1 = the default)
    NineSlice nine;                     // shape layers of a parent with stretch = fit
    int segments = 0;                   // bars: bar.segments (tick lines), 0 = none
    std::wstring auraStyle;             // auras: bars or icons
    bool questBars = true;              // quest list: quest.bars
    std::wstring nameFormat;            // texts: full, first or last (empty = the names.format setting)
    bool hasTextStyle = false;          // bag money / currency / search: text.size or text.color set (size, color above)

    // 2.4.0 (sUIte 0.6.0)
    std::wstring colorMode;             // power / health bars: "auto" or "static" (bar.color); empty for other bars
    std::vector<std::pair<std::wstring, uint32_t>> variants;   // colorMode auto: variant name -> COLORREF (mana, rage, ... / green, yellow, red)
    std::vector<std::pair<std::wstring, std::wstring>> variantSvgs;      // name -> parts/<..>_v-<name>.svg (bars without slices)
    std::vector<std::pair<std::wstring, std::wstring>> variantPatterns;  // name -> parts/<..>_s%02d_v-<name>.svg (sliced bars)
    std::wstring collapse;              // nostance, nopet or empty (empty string = never); the layer prop `collapse`

    // Files (relative to the design folder)
    std::wstring healSvg, absorbSvg, lagSvg, restedSvg;   // overlays of a bar without slices
    std::wstring svg, bgSvg, lineSvg, slicePattern, healPattern, absorbPattern, lagPattern, restedPattern;
};

struct OutParent {
    const TreeItem* item = nullptr;
    std::wstring id, name, type, unit;
    std::wstring group;                 // party, raid, boss, arena or empty
    int groupCount = 0;
    bool settingsWindow = false;
    std::vector<std::wstring> links, sections;
    int actionbarButtons = 12;          // the parent's "Buttons per bar": default for its action bar layers
    std::vector<std::wstring> slots;
    bool disabled = false;              // eye closed in the designer + "Yes" in the export question
    bool hideOthers = true;             // hide.others: hide the Blizzard frames in `replaces`, win slot conflicts
    std::vector<std::wstring> replaces; // Blizzard frames hidden in game (only when hideOthers)
    std::vector<std::wstring> skinFrames;   // window skin: Blizzard frame names, the first that exists wins
    bool skinStrip = true;
    std::wstring when;                  // Raid Frames: "raid" or "always"
    std::vector<OutLayer> layers;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    bool any = false;
    bool offscreen = false;             // every shape lies outside the page: hidden until opened, then centred
    // 2.3.0 (sUIte 0.5.0)
    int stack = 0;                      // stack.level: 1 = on top of everything, 2 under it, ...; 0 = automatic
    std::wstring showWhen;              // show.when: target, combat or group (empty = always)
    std::wstring stretch;               // fit or scroll (empty = none); windows default to fit
    // 2.4.0 (sUIte 0.6.0): nested parents
    std::wstring groupId;               // export id of the group parent it sits in (empty = top level)
    uint64_t treeId = 0;
};

// 2.4.0 (sUIte 0.6.0): a group parent (a parent holding parents) is a pack the addon offers as one choice.
struct OutPack {
    std::wstring id, name, kind;        // kind: UI, UF Pack, Action Bar Pack, Widget Pack, Window Pack, Map Pack, Chat Pack, Bag Pack, Other
    std::wstring parent;                // export id of the pack it sits in (empty = top level)
    std::vector<std::wstring> parents;  // exported parents inside it, any depth
};

// 2.3.0: the design's style kit (EXPORT_FORMAT.md, "Style kit"): the look of every control the addon draws or reskins.
struct StylePart {
    std::wstring name;                  // "checkbox", "slider.knob", ...
    size_t parent = 0, layer = 0;       // the layer it is drawn from: d.parents[parent].layers[layer]
    int w = 0, h = 0;
    NineSlice nine;                     // stretchable parts only
    std::wstring svg;
    bool derived = false;               // worked out from the Settings Window controls (no style.part in the design)
    // 2.4.0: the slot part: the largest upright rectangle inside its shape (part pixels) and a 64x64 mask picture
    bool hasInner = false;
    int inner[4] = {0, 0, 0, 0};        // x, y, w, h
    std::wstring mask;                  // "parts/style_slot_mask.tga" (empty = none)
};
struct StyleKit {
    std::wstring font;                  // not set by the designer yet (empty = not written)
    std::wstring accent = L"#4C8DFF", text = L"#E6EDF3", muted = L"#8B949E";
    std::vector<StylePart> parts;
};

struct Design {
    std::wstring name;        // as typed
    std::wstring safe;        // folder / file name
    int pageW = 1920, pageH = 1080;   // the page (format 7 screen bounds)
    std::vector<OutParent> parents;
    StyleKit style;                     // 2.3.0: written as style = { ... } when it has parts
    std::vector<OutPack> packs;         // 2.4.0: written as packs = { ... } (always at least one)
    std::vector<std::wstring> warnings;
    std::vector<std::wstring> errors;   // the export is refused when there is one
    std::vector<std::wstring> summary;  // one line per layer for the confirmation window
};

// ---------------------------------------------------------------- the addon itself (Install.cpp)

// What Export does with the sUIte addon in the chosen WoW folder before it writes the design.
struct AddonPlan {
    enum Action { Fail, Install, Update, UpToDate, Newer, Keep };
    Action action = Fail;
    std::wstring addonPath;          // ...\Interface\AddOns\sUIte (where it is or will be)
    std::wstring addonsFolder;       // ...\Interface\AddOns
    std::wstring bundledPath;        // <designer root>\..\AddOns\sUIte (empty if not found)
    std::wstring bundledVersion, installedVersion;
    std::wstring note;               // why it failed, or extra information
};

// ---------------------------------------------------------------- the export job

struct ExportJob {
    std::wstring snapshotPath;   // args[0]: fresh snapshot written by the host
    std::wstring documentPath;   // args[1]: the design's own saved file (may be empty)
    std::wstring wowFolder;      // the WoW Forever folder the person chose
    std::wstring addonPath;      // ...\Interface\AddOns\sUIte, found inside wowFolder
    std::wstring designName;
    bool silent = false;
    bool disableHidden = false;  // the answer to the hidden-elements question (silent mode: No, or --disable-hidden)
    AddonPlan plan;
    Doc doc;
    std::wstring docSource;      // where the document came from (for messages)
};

// ---------------------------------------------------------------- catalogue (objects/data/*.txt)

struct CatalogueEntry {
    std::wstring label, sample;
};
struct Catalogue {
    std::map<std::wstring, CatalogueEntry> texts, bars, sections, settingKeys;   // settingKeys: setting_keys.txt (2.3.0)
    bool loaded = false;
};
const Catalogue& Sources();

// ---------------------------------------------------------------- Plugin.cpp
const SuiteHostApiV1* Host();
void Log(uint32_t level, const std::wstring& message);
bool DiagnosticsOn();
std::wstring ModuleFolder();     // folder holding this DLL, no trailing slash
std::wstring AppRoot();          // sUIte Designer folder, no trailing slash
void* HostWindow();

// ---------------------------------------------------------------- SuiDoc.cpp
bool ReadSuiDoc(const std::wstring& path, Doc& doc, std::wstring& error);

// ---------------------------------------------------------------- Collect.cpp (old hosts: no snapshot)
bool CollectFromHost(Doc& doc, std::wstring& error);

// ---------------------------------------------------------------- Geometry.cpp
Poly Flatten(const Shape& s, bool& closed);              // Bezier curves become short lines
double PolyArea(const Poly& p);
Poly ClipHalfPlane(const Poly& p, double nx, double ny, double c, bool closed);   // keeps nx*x + ny*y <= c
// Cuts the region shapes of a bar into slices along its Pathing line.
bool SliceAlongPath(const std::vector<const Shape*>& regions, const Shape& path, std::vector<Slice>& out,
                    double& length, std::wstring& note);

// ---------------------------------------------------------------- Build.cpp
// disableHidden: parents and layers whose eye is closed get disabled = true; otherwise they are exported as normal.
Design BuildDesign(const Doc& doc, const std::wstring& name, bool disableHidden = false);
// Names of the parents and layers whose eye is closed (a layer inside a hidden parent is not listed).
std::vector<std::wstring> HiddenElements(const Doc& doc);
// "<A> is hidden here. Do you want to deactivate it in-game too?" (empty when nothing is hidden)
std::wstring HiddenQuestion(const std::vector<std::wstring>& names);
// Default skin frames of a window type ("Character Window" -> CharacterFrame), empty for other types.
std::vector<std::wstring> DefaultSkinFrames(const std::wstring& type);
std::wstring SafeName(const std::wstring& name);
// Returns an empty string when the code is allowed, otherwise the reason (naming the line).
std::wstring CheckCustomCode(const std::wstring& code);

// ---------------------------------------------------------------- Svg.cpp
std::wstring Num(double v);
std::wstring Color(uint32_t colorref);
std::wstring ShapeElements(const Shape& s, double ox, double oy, std::wstring& defs, int& gradientCounter,
                           int mode);   // mode 0 normal, 1 fill only, 2 stroke only
std::wstring SvgDocument(int w, int h, const std::wstring& defs, const std::wstring& body);
std::wstring PolySvg(const std::vector<std::pair<const Shape*, const Poly*>>& pieces, double ox, double oy, int w,
                     int h, const std::wstring& solidColor);   // solidColor empty = the shape's own fill
std::wstring LayerSvg(const OutLayer& l, int mode, const std::wstring& tint);   // mode as above; tint for bg
// 2.3.0: piece 1..9 of a nine-slice cut of the layer's picture (the same drawing, cut with a viewBox sub-rectangle).
std::wstring NinePieceSvg(const OutLayer& l, const NineSlice& n, int piece);
// Default nine-slice corners: min(24, 30 % of the side); `margin` (style.margin, -1 = default) wins. false when too small.
bool NineMargins(int w, int h, const int margin[4], NineSlice& out);
std::wstring DesignSvg(const Design& d);
// 2.4.0: the same picture with every fill colour (solid and gradient stops) turned to `color`, each keeping its own lightness.
Shape RecolorShape(const Shape& s, uint32_t color);
// 2.4.0: the inside of a layer's closed filled shapes, sampled on a w x h grid over its box (true = inside). `inset` px of
// the edge are left out (half the widest stroke), so an icon placed there never covers the outline.
std::vector<bool> InsideMask(const OutLayer& l, int w, int h, double inset);
// Largest upright rectangle of true cells: x, y, w, h. false when there is none.
bool LargestRect(const std::vector<bool>& cells, int w, int h, int out[4]);
// 64x64 32-bit TGA (top-left origin): white where the shape is, transparent elsewhere (4x4 samples per pixel).
std::string MaskTga(const OutLayer& l);

// ---------------------------------------------------------------- WowFind.cpp
// Finds <folder>\...\Interface\AddOns\sUIte (case-insensitive, breadth first, limited depth).
// addonsFolder (optional) gets the Interface\AddOns folder found on the way, even when sUIte is not in it.
bool FindSuiteAddon(const std::wstring& folder, std::wstring& addonPath, std::wstring& note,
                    std::wstring* addonsFolder = nullptr);

// ---------------------------------------------------------------- Install.cpp
std::wstring BundledAddonFolder();                       // <designer root>\..\AddOns\sUIte, or empty
std::wstring TocVersion(const std::wstring& addonPath);  // "## Version:" of its sUIte.toc, or empty
AddonPlan PlanAddon(const std::wstring& wowFolder);      // looks only; changes nothing
std::wstring PlanStatus(const AddonPlan& plan);          // one line for the Export window
// Installs or updates the addon as planned. message: "Installed sUIte 0.3.0", "Updated sUIte 0.2.0 -> 0.3.0", ...
bool ApplyAddonPlan(const AddonPlan& plan, std::wstring& message);

// ---------------------------------------------------------------- Writer.cpp
bool WriteDesign(const Design& d, const std::wstring& addonPath, std::wstring& report);
std::string ToUtf8(const std::wstring& text);
std::wstring FromUtf8(const std::string& text);
bool ReadWholeFile(const std::wstring& path, std::string& bytes, uint64_t limit);
bool WriteWholeFile(const std::wstring& path, const std::string& bytes);
bool FolderExists(const std::wstring& path);
bool FileExists(const std::wstring& path);
bool MakeFolder(const std::wstring& path);
std::wstring LuaString(const std::wstring& s);

// ---------------------------------------------------------------- Settings.cpp
struct Remembered {
    std::wstring wowFolder;
    std::wstring lastName;
    std::map<std::wstring, std::wstring> namesByDocument;   // saved .suiDoc path -> design name
};
Remembered LoadSettings();
void SaveSettings(const Remembered& r);

// ---------------------------------------------------------------- Dialog.cpp
// The confirmation window: WoW folder, design name, what will be exported. Returns false on Cancel.
bool RunExportDialog(void* owner, ExportJob& job, const Design& preview);

}  // namespace sx
