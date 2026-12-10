#pragma once
// sUIte Export module: shared data types.
// The module turns the open design into a WoW Forever addon folder that the
// sUIte addon loads (see AddOns/sUIte/EXPORT_FORMAT.md, format 1).

#include "../sdk/PluginAPI.h"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace sx {

// One anchor of a path, with its two Bezier handles in absolute document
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

struct Box {
    double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    bool empty = true;
    void Add(double x, double y);
    void Add(const Box& other);
    double W() const { return empty ? 0 : x1 - x0; }
    double H() const { return empty ? 0 : y1 - y0; }
};

struct Shape {
    uint64_t id = 0;
    bool filled = false;
    bool closed = false;
    uint32_t strokeColor = 0;
    uint32_t fillColor = 0;
    double strokeWidth = 0;
    std::vector<Node> nodes;
    bool hasFill = false;  // true when `fill` came from the host's fill API
    Fill fill;
    Box box;               // anchors and handles (curves never leave this box)
};

enum class Kind { Picture = 0, Bar = 1, Text = 2, Skip = 3 };

// What the person chose for one designer layer in the export window.
struct LayerChoice {
    std::wstring name;
    std::wstring parent;
    Kind kind = Kind::Picture;
    std::wstring value;               // key from Values(): L"health", L"xp.percent", ...
    std::wstring direction = L"RIGHT";
    std::wstring justify = L"CENTER";
    bool darkBackground = true;
    std::wstring barText;             // numbers on a bar: L"" none, L"value", L"percent", L"full", L"current"
    bool remembered = false;          // loaded from settings, so hints must not overwrite it
};

struct LayerData {
    int32_t layerId = 0;
    std::vector<Shape> shapes;
    Box box;
    LayerChoice choice;
};

struct ExportJob {
    std::wstring layoutName;
    std::wstring projectFile;         // saved .suiDoc, read for names and types
    std::wstring destProject;
    std::wstring destWow;
    bool toProject = true;
    bool toWow = true;
    std::vector<LayerData> layers;
    std::map<std::wstring, std::wstring> parentUnits;   // parent name -> unit ("" = none)
    std::vector<std::wstring> knownParents;             // parent names offered in the window
    std::wstring hintStatus;                            // what reading the project file found
};

// The values a bar or text can show.
struct ValueInfo {
    const wchar_t* key;    // stored in LayerChoice::value
    const wchar_t* label;  // shown in the export window
    const wchar_t* stat;   // binding stat: health, power, xp, name, level
    const wchar_t* format; // text format, or nullptr
    bool barOk;
    bool playerOnly;
};
const std::vector<ValueInfo>& Values();
const ValueInfo* FindValue(const std::wstring& key);

// Units a parent can follow.
const std::vector<const wchar_t*>& Units();

// ---- Plugin.cpp
const SuiteHostApiV1* Host();
void Log(uint32_t level, const std::wstring& message);
bool DiagnosticsOn();
std::wstring ModuleFolder();     // folder holding this DLL, no trailing slash
std::wstring AppRoot();          // sUIte Designer folder, no trailing slash
void* HostWindow();

// ---- Collect.cpp: reads the document through the plugin API
bool CollectLayers(std::vector<LayerData>& layers, std::wstring& error);

// ---- ProjectScan.cpp: option B, names and types from a saved .suiDoc
struct NamedType {
    std::wstring name;
    std::wstring type;
};
struct ProjectHints {
    bool readOk = false;
    std::vector<NamedType> parents;   // in file order
    std::vector<NamedType> layers;    // in file order
    std::vector<int> layerParent;     // index into parents for each layer, or -1
    // Exact links read from the file's structure (empty when it could only be read as text):
    // object id -> index into `layers`, and whether the object is a bar's Pathing line.
    struct ObjectLink { int layer = -1; bool pathLine = false; };
    std::map<uint64_t, ObjectLink> objects;
};
ProjectHints ScanProjectFile(const std::wstring& path);
// Fills names, parents, kinds and units from the hints. With `force` false,
// layers whose choice was remembered from the last export are left alone.
// Returns how many layers received hints.
int ApplyHints(const ProjectHints& hints, ExportJob& job, bool force);
std::wstring UnitForParentType(const std::wstring& type);

// ---- Settings.cpp: remembers the last export's answers
void LoadSettings(ExportJob& job);
void SaveSettings(const ExportJob& job);

// ---- Dialog.cpp: option C, the export window
bool RunExportDialog(void* owner, ExportJob& job);

// ---- Writer.cpp: writes the addon folder(s)
bool WriteExport(const ExportJob& job, std::wstring& report);
std::wstring FolderNameFor(const std::wstring& layoutName);

// ---- Text helpers (Writer.cpp)
std::string ToUtf8(const std::wstring& text);
std::wstring FromUtf8(const std::string& text);
bool ReadWholeFile(const std::wstring& path, std::string& bytes, uint64_t limit);
bool WriteWholeFile(const std::wstring& path, const std::string& bytes);
bool FolderExists(const std::wstring& path);

}  // namespace sx
