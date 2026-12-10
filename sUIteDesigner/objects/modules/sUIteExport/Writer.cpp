// sUIte Export module: writes the addon folder.
//
//   sUIte_Layout_<Name>/
//       sUIte_Layout_<Name>.toc
//       layout.lua          sUIte.RegisterLayout((...), { format = 1, ... })
//       svg/*.svg           one picture per exported layer
//
// The contract is AddOns/sUIte/EXPORT_FORMAT.md (format 1). Coordinates are
// design pixels: (0,0) is the top-left of the 1920x1080 reference area and y
// grows downwards, exactly like the designer canvas.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shlobj.h>

#include "Model.h"

#include <algorithm>
#include <cmath>
#include <cwchar>
#include <cwctype>

namespace sx {

// ---------------------------------------------------------------- text and files

std::string ToUtf8(const std::wstring& text) {
    if (text.empty()) return std::string();
    int n = WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return std::string();
    std::string out(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), &out[0], n, nullptr, nullptr);
    return out;
}

std::wstring FromUtf8(const std::string& text) {
    if (text.empty()) return std::wstring();
    int n = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
    if (n <= 0) return std::wstring();
    std::wstring out(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), &out[0], n);
    return out;
}

bool ReadWholeFile(const std::wstring& path, std::string& bytes, uint64_t limit) {
    bytes.clear();
    HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
                           FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size{};
    bool ok = GetFileSizeEx(f, &size) != 0 && size.QuadPart >= 0 && static_cast<uint64_t>(size.QuadPart) <= limit;
    if (ok) {
        bytes.resize(static_cast<size_t>(size.QuadPart));
        size_t done = 0;
        while (ok && done < bytes.size()) {
            DWORD chunk = static_cast<DWORD>(std::min<size_t>(bytes.size() - done, 1u << 20));
            DWORD got = 0;
            ok = ReadFile(f, &bytes[done], chunk, &got, nullptr) != 0 && got > 0;
            done += got;
        }
    }
    CloseHandle(f);
    if (!ok) bytes.clear();
    return ok;
}

bool WriteWholeFile(const std::wstring& path, const std::string& bytes) {
    HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    bool ok = true;
    size_t done = 0;
    while (ok && done < bytes.size()) {
        DWORD chunk = static_cast<DWORD>(std::min<size_t>(bytes.size() - done, 1u << 20));
        DWORD wrote = 0;
        ok = WriteFile(f, bytes.data() + done, chunk, &wrote, nullptr) != 0 && wrote == chunk;
        done += wrote;
    }
    CloseHandle(f);
    return ok;
}

bool FolderExists(const std::wstring& path) {
    if (path.empty()) return false;
    DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY) != 0;
}

std::wstring FolderNameFor(const std::wstring& layoutName) {
    std::wstring safe;
    for (wchar_t c : layoutName) {
        if ((c >= L'a' && c <= L'z') || (c >= L'A' && c <= L'Z') || (c >= L'0' && c <= L'9') || c == L'_' || c == L'-') {
            safe.push_back(c);
        } else if (c == L' ' && !safe.empty() && safe.back() != L'_') {
            safe.push_back(L'_');
        }
    }
    while (!safe.empty() && safe.back() == L'_') safe.pop_back();
    if (safe.empty()) safe = L"MyUI";
    if (safe.size() > 48) safe.resize(48);
    return L"sUIte_Layout_" + safe;
}

namespace {

// ---------------------------------------------------------------- formatting

// Two decimals, always with a '.', whatever the system's number format is
// (a Swedish locale would otherwise write "12,5" and break the SVG and Lua).
std::wstring Num(double v) {
    if (!std::isfinite(v)) v = 0;
    long long scaled = std::llround(v * 100.0);
    bool negative = scaled < 0;
    unsigned long long a = negative ? 0ULL - static_cast<unsigned long long>(scaled)
                                    : static_cast<unsigned long long>(scaled);
    std::wstring s = std::to_wstring(a / 100);
    unsigned frac = static_cast<unsigned>(a % 100);
    if (frac != 0) {
        s.push_back(L'.');
        s.push_back(static_cast<wchar_t>(L'0' + frac / 10));
        if (frac % 10 != 0) s.push_back(static_cast<wchar_t>(L'0' + frac % 10));
    }
    return negative && a != 0 ? L"-" + s : s;
}

std::wstring Color(uint32_t colorref) {
    wchar_t buf[8];
    std::swprintf(buf, 8, L"#%02X%02X%02X", colorref & 0xFFu, (colorref >> 8) & 0xFFu, (colorref >> 16) & 0xFFu);
    return buf;
}

double Clamp01(double v) {
    if (!std::isfinite(v)) return 1;
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

std::wstring LuaString(const std::wstring& s) {
    std::wstring o = L"\"";
    for (wchar_t c : s) {
        if (c == L'\\') o += L"\\\\";
        else if (c == L'"') o += L"\\\"";
        else if (c == L'\n') o += L"\\n";
        else if (c == L'\r') continue;
        else o.push_back(c);
    }
    return o + L"\"";
}

std::wstring IdFrom(const std::wstring& name) {
    std::wstring id;
    for (wchar_t c : name) {
        if ((c >= L'a' && c <= L'z') || (c >= L'0' && c <= L'9')) id.push_back(c);
        else if (c >= L'A' && c <= L'Z') id.push_back(static_cast<wchar_t>(c - L'A' + L'a'));
        else if (!id.empty() && id.back() != L'_') id.push_back(L'_');
    }
    while (!id.empty() && id.back() == L'_') id.pop_back();
    return id.empty() ? L"frame" : id;
}

// ---------------------------------------------------------------- SVG

bool Straight(double hx, double hy, double ax, double ay) { return hx == ax && hy == ay; }

std::wstring PathData(const Shape& s, double ox, double oy) {
    const std::vector<Node>& n = s.nodes;
    std::wstring d = L"M" + Num(n[0].x - ox) + L" " + Num(n[0].y - oy);
    auto segment = [&](const Node& a, const Node& b) {
        if (Straight(a.outX, a.outY, a.x, a.y) && Straight(b.inX, b.inY, b.x, b.y)) {
            d += L" L" + Num(b.x - ox) + L" " + Num(b.y - oy);
        } else {
            d += L" C" + Num(a.outX - ox) + L" " + Num(a.outY - oy) + L" " + Num(b.inX - ox) + L" " +
                 Num(b.inY - oy) + L" " + Num(b.x - ox) + L" " + Num(b.y - oy);
        }
    };
    for (size_t i = 1; i < n.size(); ++i) segment(n[i - 1], n[i]);
    if (s.closed) {
        // A straight closing line is drawn by Z itself; only a curved one needs a segment.
        const Node& a = n.back();
        const Node& b = n.front();
        if (!(Straight(a.outX, a.outY, a.x, a.y) && Straight(b.inX, b.inY, b.x, b.y))) segment(a, b);
        d += L" Z";
    }
    return d;
}

// background = true draws the dark "empty bar" version of the same shapes.
std::wstring LayerSvg(const LayerData& layer, double ox, double oy, int w, int h, bool background) {
    std::wstring defs, body;
    int gradient = 0;
    for (const Shape& s : layer.shapes) {
        if (s.nodes.size() < 2) continue;
        std::wstring fill = L"none";
        std::wstring extra;
        // Only a closed path (a Region) is filled. An open path is a Stroke: a line with fill="none",
        // even when its fill flag is on (the designer never fills it either).
        if (s.filled && s.closed) {
            if (background) {
                fill = L"#0B0F14";
                extra = L" fill-opacity=\"0.85\"";
            } else if (s.hasFill && s.fill.stops.size() >= 2) {
                std::wstring id = L"g" + std::to_wstring(++gradient);
                if (s.fill.style == 2) {
                    double r = std::hypot(s.fill.x2 - s.fill.x1, s.fill.y2 - s.fill.y1);
                    defs += L"<radialGradient id=\"" + id + L"\" gradientUnits=\"userSpaceOnUse\" cx=\"" +
                            Num(s.fill.x1 - ox) + L"\" cy=\"" + Num(s.fill.y1 - oy) + L"\" r=\"" +
                            Num(r > 0 ? r : 1) + L"\">";
                } else {
                    defs += L"<linearGradient id=\"" + id + L"\" gradientUnits=\"userSpaceOnUse\" x1=\"" +
                            Num(s.fill.x1 - ox) + L"\" y1=\"" + Num(s.fill.y1 - oy) + L"\" x2=\"" +
                            Num(s.fill.x2 - ox) + L"\" y2=\"" + Num(s.fill.y2 - oy) + L"\">";
                }
                for (const GradStop& g : s.fill.stops) {
                    defs += L"<stop offset=\"" + Num(Clamp01(g.offset)) + L"\" stop-color=\"" + Color(g.color) +
                            L"\" stop-opacity=\"" + Num(Clamp01(g.opacity)) + L"\"/>";
                }
                defs += s.fill.style == 2 ? L"</radialGradient>" : L"</linearGradient>";
                fill = L"url(#" + id + L")";
            } else {
                fill = Color(s.fillColor);
            }
        }
        std::wstring stroke = L" stroke=\"none\"";
        if (s.strokeWidth > 0) {
            stroke = L" stroke=\"" + Color(s.strokeColor) + L"\" stroke-width=\"" + Num(s.strokeWidth) +
                     L"\" stroke-linejoin=\"round\" stroke-linecap=\"round\"";
            if (background) stroke += L" stroke-opacity=\"0.6\"";
        }
        body += L"  <path d=\"" + PathData(s, ox, oy) + L"\" fill=\"" + fill + L"\"" + extra + stroke + L"/>\n";
    }
    std::wstring svg = L"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + std::to_wstring(w) + L"\" height=\"" +
                       std::to_wstring(h) + L"\" viewBox=\"0 0 " + std::to_wstring(w) + L" " + std::to_wstring(h) +
                       L"\">\n";
    if (!defs.empty()) svg += L"  <defs>" + defs + L"</defs>\n";
    return svg + body + L"</svg>\n";
}

// ---------------------------------------------------------------- layout

struct OutLayer {
    const LayerData* data = nullptr;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;   // design pixels
    std::wstring id, svg, bg, bind;
    Kind kind = Kind::Picture;
};

struct OutParent {
    std::wstring name, id, unit;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    std::vector<OutLayer> layers;
};

struct Built {
    std::vector<OutParent> parents;
    std::vector<std::pair<std::wstring, std::wstring>> files;   // relative path -> SVG text
    std::vector<std::wstring> warnings;
};

const wchar_t* ReplacedFrame(const std::wstring& unit) {
    if (unit == L"player") return L"PlayerFrame";
    if (unit == L"target") return L"TargetFrame";
    if (unit == L"focus") return L"FocusFrame";
    if (unit == L"pet") return L"PetFrame";
    return nullptr;
}

Built Build(const ExportJob& job) {
    Built b;
    for (const LayerData& data : job.layers) {
        const LayerChoice& c = data.choice;
        if (c.kind == Kind::Skip || data.box.empty || data.shapes.empty()) continue;

        std::wstring parentName = c.parent.empty() ? L"Frame 1" : c.parent;
        auto pit = std::find_if(b.parents.begin(), b.parents.end(),
                                [&](const OutParent& p) { return p.name == parentName; });
        if (pit == b.parents.end()) {
            OutParent p;
            p.name = parentName;
            auto u = job.parentUnits.find(parentName);
            p.unit = u == job.parentUnits.end() ? L"" : u->second;
            std::wstring base = IdFrom(parentName), id = base;
            for (int n = 2; std::any_of(b.parents.begin(), b.parents.end(),
                                        [&](const OutParent& o) { return o.id == id; }); ++n) {
                id = base + L"_" + std::to_wstring(n);
            }
            p.id = id;
            b.parents.push_back(p);
            pit = b.parents.end() - 1;
        }
        OutParent& parent = *pit;

        OutLayer o;
        o.data = &data;
        o.kind = c.kind;
        std::wstring label = L"'" + c.name + L"'";

        const ValueInfo* v = FindValue(c.value);
        if (v && v->key[0] == 0) v = nullptr;
        if (o.kind == Kind::Bar && !v) {
            b.warnings.push_back(label + L" is a bar but shows nothing, so it was exported as a picture.");
            o.kind = Kind::Picture;
        }
        if (o.kind == Kind::Bar && v && !v->barOk) {
            b.warnings.push_back(label + L" can't be a bar for " + v->label + L", so it was exported as a picture.");
            o.kind = Kind::Picture;
            v = nullptr;
        }
        if (o.kind == Kind::Text && !v) {
            b.warnings.push_back(label + L" is a text but shows nothing, so it was left out.");
            continue;
        }
        if (v && (o.kind == Kind::Bar || o.kind == Kind::Text)) {
            std::wstring who = L"unit";
            if (v->playerOnly) {
                who = L"player";
            } else if (parent.unit.empty()) {
                who = L"player";
                b.warnings.push_back(label + L" shows " + v->label + L" but its frame '" + parent.name +
                                     L"' follows no unit, so it shows the player's.");
            }
            o.bind = who + L"." + v->stat;
            if (o.kind == Kind::Text && v->format) o.bind += std::wstring(L".") + v->format;
        }

        double pad = 1;
        for (const Shape& s : data.shapes) pad = std::max(pad, s.strokeWidth / 2 + 1);
        o.x0 = static_cast<int>(std::floor(data.box.x0 - pad));
        o.y0 = static_cast<int>(std::floor(data.box.y0 - pad));
        o.x1 = std::max(o.x0 + 1, static_cast<int>(std::ceil(data.box.x1 + pad)));
        o.y1 = std::max(o.y0 + 1, static_cast<int>(std::ceil(data.box.y1 + pad)));

        if (parent.layers.empty()) {
            parent.x0 = o.x0; parent.y0 = o.y0; parent.x1 = o.x1; parent.y1 = o.y1;
        } else {
            parent.x0 = std::min(parent.x0, o.x0); parent.y0 = std::min(parent.y0, o.y0);
            parent.x1 = std::max(parent.x1, o.x1); parent.y1 = std::max(parent.y1, o.y1);
        }
        int index = static_cast<int>(parent.layers.size()) + 1;
        o.id = L"layer" + std::to_wstring(index);

        int w = o.x1 - o.x0, h = o.y1 - o.y0;
        if (o.kind != Kind::Text) {
            o.svg = L"svg/" + parent.id + L"_" + std::to_wstring(index) + L".svg";
            b.files.push_back({o.svg, LayerSvg(data, o.x0, o.y0, w, h, false)});
            if (o.kind == Kind::Bar && c.darkBackground) {
                o.bg = L"svg/" + parent.id + L"_" + std::to_wstring(index) + L"_bg.svg";
                b.files.push_back({o.bg, LayerSvg(data, o.x0, o.y0, w, h, true)});
            }
        }
        parent.layers.push_back(o);
    }
    // A frame whose every layer was left out must not be written: it would be
    // an invisible frame that still hides the Blizzard frame it replaces.
    b.parents.erase(std::remove_if(b.parents.begin(), b.parents.end(),
                                   [](const OutParent& p) { return p.layers.empty(); }),
                    b.parents.end());
    return b;
}

std::wstring LayoutLua(const ExportJob& job, const Built& b) {
    std::wstring s;
    s += L"-- Exported by sUIte Designer. Re-exporting replaces this folder, so edit the design, not this file.\n";
    s += L"-- Format: AddOns/sUIte/EXPORT_FORMAT.md (format 1).\n\n";
    s += L"sUIte.RegisterLayout((...), {\n";
    s += L"    format = 1,\n";
    s += L"    name = " + LuaString(job.layoutName) + L",\n";
    s += L"    design = { width = 1920, height = 1080 },\n";
    s += L"    parents = {\n";
    for (const OutParent& p : b.parents) {
        s += L"        {\n";
        s += L"            id = " + LuaString(p.id) + L", name = " + LuaString(p.name) + L",\n";
        if (!p.unit.empty()) {
            s += L"            unit = " + LuaString(p.unit) + L",";
            if (const wchar_t* frame = ReplacedFrame(p.unit)) s += L" replaces = { " + LuaString(frame) + L" },";
            s += L"\n";
        }
        s += L"            x = " + std::to_wstring(p.x0) + L", y = " + std::to_wstring(p.y0) + L", w = " +
             std::to_wstring(p.x1 - p.x0) + L", h = " + std::to_wstring(p.y1 - p.y0) + L",\n";
        s += L"            layers = {\n";
        for (const OutLayer& l : p.layers) {
            const LayerChoice& c = l.data->choice;
            int x = l.x0 - p.x0, y = l.y0 - p.y0, w = l.x1 - l.x0, h = l.y1 - l.y0;
            s += L"                { id = " + LuaString(l.id) + L", name = " + LuaString(c.name) + L", ";
            if (l.kind == Kind::Bar) {
                s += L"kind = \"bar\", bind = " + LuaString(l.bind) + L", direction = " + LuaString(c.direction) +
                     L",\n                  svg = " + LuaString(l.svg);
                if (!l.bg.empty()) s += L", bg = " + LuaString(l.bg);
                s += L",\n";
            } else if (l.kind == Kind::Text) {
                int size = std::max(8, std::min(64, static_cast<int>(std::lround(h * 0.6))));
                s += L"kind = \"text\", bind = " + LuaString(l.bind) + L", size = " + std::to_wstring(size) +
                     L", justifyH = " + LuaString(c.justify) + L",\n";
            } else {
                s += L"kind = \"shape\", svg = " + LuaString(l.svg) + L",\n";
            }
            s += L"                  x = " + std::to_wstring(x) + L", y = " + std::to_wstring(y) + L", w = " +
                 std::to_wstring(w) + L", h = " + std::to_wstring(h) + L" },\n";
            // Numbers on the bar: a text layer drawn on top, centred on the bar.
            if (l.kind == Kind::Bar && !c.barText.empty()) {
                std::wstring fmt;
                if (c.barText == L"percent") fmt = L".percent";
                else if (c.barText == L"full") fmt = L".full";
                else if (c.barText == L"current") fmt = L".current";
                int size = std::max(10, std::min(22, static_cast<int>(std::lround(h * 0.35))));
                s += L"                { id = " + LuaString(l.id + L"_text") + L", name = " + LuaString(c.name + L" numbers") +
                     L", kind = \"text\", bind = " + LuaString(l.bind + fmt) + L", size = " + std::to_wstring(size) +
                     L", justifyH = \"CENTER\",\n";
                s += L"                  x = " + std::to_wstring(x) + L", y = " + std::to_wstring(y) + L", w = " +
                     std::to_wstring(w) + L", h = " + std::to_wstring(h) + L" },\n";
            }
        }
        s += L"            },\n";
        s += L"        },\n";
    }
    s += L"    },\n";
    s += L"})\n";
    return s;
}

std::wstring Toc(const ExportJob& job) {
    std::wstring title = job.layoutName;
    std::replace(title.begin(), title.end(), L'\n', L' ');
    std::replace(title.begin(), title.end(), L'\r', L' ');
    return L"## Interface: 16001\n"
           L"## Title: sUIte Layout - " + title + L"\n"
           L"## Notes: Made with sUIte Designer. Choose it in game with /suite layouts.\n"
           L"## Dependencies: sUIte\n\n"
           L"layout.lua\n";
}

bool MakeFolder(const std::wstring& path) {
    int r = SHCreateDirectoryExW(nullptr, path.c_str(), nullptr);
    return r == ERROR_SUCCESS || r == ERROR_ALREADY_EXISTS || r == ERROR_FILE_EXISTS;
}

// Old pictures from a previous export of this layout are removed first.
void ClearOldSvgs(const std::wstring& svgFolder) {
    WIN32_FIND_DATAW fd;
    HANDLE find = FindFirstFileW((svgFolder + L"\\*.svg").c_str(), &fd);
    if (find == INVALID_HANDLE_VALUE) return;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) DeleteFileW((svgFolder + L"\\" + fd.cFileName).c_str());
    } while (FindNextFileW(find, &fd));
    FindClose(find);
}

bool WriteTo(const std::wstring& dest, const std::wstring& folderName, const ExportJob& job, const Built& b,
             std::wstring& problem) {
    if (!FolderExists(dest)) {
        problem = L"the folder does not exist";
        return false;
    }
    std::wstring root = dest + L"\\" + folderName;
    std::wstring svg = root + L"\\svg";
    if (!MakeFolder(svg)) {
        problem = L"could not create the folder (is it write-protected?)";
        return false;
    }
    ClearOldSvgs(svg);
    for (const auto& f : b.files) {
        std::wstring path = root + L"\\" + f.first;
        std::replace(path.begin(), path.end(), L'/', L'\\');
        if (!WriteWholeFile(path, ToUtf8(f.second))) {
            problem = L"could not write " + f.first;
            return false;
        }
    }
    if (!WriteWholeFile(root + L"\\layout.lua", ToUtf8(LayoutLua(job, b))) ||
        !WriteWholeFile(root + L"\\" + folderName + L".toc", ToUtf8(Toc(job)))) {
        problem = L"could not write layout.lua or the .toc file";
        return false;
    }
    return true;
}

}  // namespace

bool WriteExport(const ExportJob& job, std::wstring& report) {
    Built b = Build(job);
    if (b.parents.empty()) {
        report = L"Nothing was exported: every layer is set to \"Don't export\" or is empty.";
        return false;
    }
    std::wstring folder = FolderNameFor(job.layoutName);

    std::wstring done, failed;
    if (job.toProject) {
        std::wstring problem;
        if (WriteTo(job.destProject, folder, job, b, problem)) done += L"  • " + job.destProject + L"\n";
        else failed += L"  • " + job.destProject + L": " + problem + L"\n";
    }
    if (job.toWow) {
        std::wstring problem;
        if (WriteTo(job.destWow, folder, job, b, problem)) done += L"  • " + job.destWow + L"\n";
        else failed += L"  • " + job.destWow + L": " + problem + L"\n";
    }

    report.clear();
    if (!done.empty()) {
        report += L"'" + job.layoutName + L"' was exported as the folder " + folder + L" to:\n" + done + L"\n";
        report += L"In WoW: if this layout is new, restart the game fully (a /reload doesn't find new folders). "
                  L"Then type /suite layouts and choose '" + job.layoutName + L"'.\n";
    }
    if (!failed.empty()) report += L"\nCould not export to:\n" + failed;
    if (!b.warnings.empty()) {
        report += L"\nPlease check:\n";
        for (const std::wstring& w : b.warnings) report += L"  - " + w + L"\n";
    }
    return failed.empty() && !done.empty();
}

}  // namespace sx
