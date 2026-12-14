// sUIte Export module: writes a design into the installed sUIte addon.
//
//   Interface\AddOns\sUIte\
//       sUIte.toc                    gets the line "Designs\Designs.xml" if it is missing
//       Designs\Designs.xml          one <Script file="<Name>\layout.lua"/> per design folder
//       Designs\<Name>.svg           the whole design on its page (1920x1080 unless the design says otherwise)
//       Designs\<Name>\layout.lua    sUIte.RegisterDesign("<Name>", { format = 2, ... })
//       Designs\<Name>\parts\*.svg   one picture per layer, bar slices, bar backgrounds
//
// The contract is AddOns/sUIte/EXPORT_FORMAT.md (format 2). Coordinates are
// design pixels: (0,0) is the top-left of the page (design.width x design.height,
// 1920x1080 by default) and y grows downwards, exactly like the designer canvas.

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
#include <ctime>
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
    size_t skip = text.size() >= 3 && static_cast<unsigned char>(text[0]) == 0xEF &&
                          static_cast<unsigned char>(text[1]) == 0xBB && static_cast<unsigned char>(text[2]) == 0xBF
                      ? 3
                      : 0;
    int n = MultiByteToWideChar(CP_UTF8, 0, text.data() + skip, static_cast<int>(text.size() - skip), nullptr, 0);
    if (n <= 0) return std::wstring();
    std::wstring out(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.data() + skip, static_cast<int>(text.size() - skip), &out[0], n);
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

bool FileExists(const std::wstring& path) {
    if (path.empty()) return false;
    DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool MakeFolder(const std::wstring& path) {
    int r = SHCreateDirectoryExW(nullptr, path.c_str(), nullptr);
    return r == ERROR_SUCCESS || r == ERROR_ALREADY_EXISTS || r == ERROR_FILE_EXISTS;
}

std::wstring LuaString(const std::wstring& s) {
    std::wstring o = L"\"";
    for (wchar_t c : s) {
        if (c == L'\\') o += L"\\\\";
        else if (c == L'"') o += L"\\\"";
        else if (c == L'\n') o += L"\\n";
        else if (c == L'\t') o += L"\\t";
        else if (c == L'\r') continue;
        else if (c < 0x20) {
            o += L"\\" + std::to_wstring(static_cast<int>(c));
        } else {
            o.push_back(c);
        }
    }
    return o + L"\"";
}

namespace {

std::wstring I(int v) { return std::to_wstring(v); }

std::wstring Lower(std::wstring s) {
    for (wchar_t& c : s) c = static_cast<wchar_t>(std::towlower(c));
    return s;
}

std::wstring Trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t\r\n");
    if (a == std::wstring::npos) return L"";
    size_t b = s.find_last_not_of(L" \t\r\n");
    return s.substr(a, b - a + 1);
}

void DeleteSvgs(const std::wstring& folder) {
    WIN32_FIND_DATAW fd;
    HANDLE find = FindFirstFileW((folder + L"\\*.svg").c_str(), &fd);
    if (find == INVALID_HANDLE_VALUE) return;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) DeleteFileW((folder + L"\\" + fd.cFileName).c_str());
    } while (FindNextFileW(find, &fd));
    FindClose(find);
}

std::wstring Num3(double v) {   // 0..1 values with up to 4 decimals
    if (!std::isfinite(v)) v = 0;
    long long s = std::llround(v * 10000.0);
    std::wstring out = std::to_wstring(s / 10000);
    long long f = s % 10000;
    if (f) {
        wchar_t buf[8];
        std::swprintf(buf, 8, L"%04lld", f);
        std::wstring fs = buf;
        while (!fs.empty() && fs.back() == L'0') fs.pop_back();
        out += L"." + fs;
    }
    return out;
}

std::wstring List(const std::vector<std::wstring>& v) {
    std::wstring s = L"{";
    for (size_t i = 0; i < v.size(); ++i) s += (i ? L", " : L" ") + LuaString(v[i]);
    return s + (v.empty() ? L"}" : L" }");
}

struct Files {
    std::vector<std::pair<std::wstring, std::wstring>> list;   // path relative to the design folder -> content
    std::vector<std::pair<std::wstring, std::string>> binary;  // 2.4.0: pictures that are not text (the slot mask TGA)
};

// 2.4.0: a copy of a bar layer whose shapes have every fill colour turned to `color` (keeping each one's lightness).
struct Recolored {
    std::vector<Shape> shapes;
    OutLayer layer;
    Recolored(const OutLayer& l, uint32_t color) : layer(l) {
        shapes.reserve(l.shapes.size());
        for (const Shape* s : l.shapes) shapes.push_back(RecolorShape(*s, color));
        for (size_t i = 0; i < shapes.size(); ++i) layer.shapes[i] = &shapes[i];
    }
};

// Decides the part files of every layer and renders them.
void MakeParts(Design& d, Files& files) {
    for (OutParent& p : d.parents) {
        for (OutLayer& l : p.layers) {
            std::wstring base = L"parts/" + p.id + L"_" + l.id;
            int w = l.x1 - l.x0, h = l.y1 - l.y0;
            (void)w; (void)h;
            if (l.role == Role::Text || l.shapes.empty()) continue;
            if (l.role == Role::Bar) {
                l.svg = base + L".svg";
                files.list.push_back({l.svg, LayerSvg(l, 1, L"")});
                if (l.bg) {
                    l.bgSvg = base + L"_bg.svg";
                    files.list.push_back({l.bgSvg, LayerSvg(l, 3, L"")});
                }
                if (l.hasStroke) {
                    l.lineSvg = base + L"_line.svg";
                    files.list.push_back({l.lineSvg, LayerSvg(l, 2, L"")});
                }
                if (l.slices.empty() && (l.heal || l.absorb || l.lag || l.rested)) {
                    // heals, shields, rested XP and the lag zone of a bar that fills in one direction:
                    // the whole bar shape in one colour
                    std::vector<Poly> polys;
                    std::vector<std::pair<const Shape*, const Poly*>> pieces;
                    for (const Shape* sh : l.shapes) {
                        bool closed = false;
                        Poly poly = Flatten(*sh, closed);
                        if (closed && poly.size() >= 3) polys.push_back(poly);
                    }
                    size_t k = 0;
                    for (const Shape* sh : l.shapes) {
                        bool closed = false;
                        Poly poly = Flatten(*sh, closed);
                        if (closed && poly.size() >= 3) pieces.push_back({sh, &polys[k++]});
                    }
                    if (!pieces.empty()) {
                        auto overlay = [&](bool on, const wchar_t* suffix, const std::wstring& color, std::wstring& file) {
                            if (!on) return;
                            file = base + suffix;
                            files.list.push_back({file, PolySvg(pieces, l.x0, l.y0, l.x1 - l.x0, l.y1 - l.y0, color)});
                        };
                        overlay(l.heal, L"_heal.svg", l.healColor, l.healSvg);
                        overlay(l.absorb, L"_absorb.svg", l.absorbColor, l.absorbSvg);
                        overlay(l.rested, L"_rested.svg", l.restedColor, l.restedSvg);
                        overlay(l.lag, L"_lag.svg", l.lagColor, l.lagSvg);
                    }
                }
                // 2.4.0: colour variants (power types / green, yellow, red) of the fill picture
                if (!l.variants.empty() && l.slices.empty()) {
                    for (const auto& v : l.variants) {
                        Recolored rc(l, v.second);
                        const std::wstring file = base + L"_v-" + v.first + L".svg";
                        files.list.push_back({file, LayerSvg(rc.layer, 1, L"")});
                        l.variantSvgs.push_back({v.first, file});
                    }
                }
                if (!l.variants.empty() && !l.slices.empty()) {
                    for (const auto& v : l.variants) {
                        Recolored rc(l, v.second);
                        l.variantPatterns.push_back({v.first, base + L"_s%02d_v-" + v.first + L".svg"});
                        for (size_t i = 0; i < l.slices.size(); ++i) {
                            const Slice& s = l.slices[i];
                            std::vector<std::pair<const Shape*, const Poly*>> pieces;
                            for (const auto& pc : s.pieces) pieces.push_back({rc.layer.shapes[pc.first], &pc.second});
                            wchar_t num[8];
                            std::swprintf(num, 8, L"%02d", static_cast<int>(i + 1));
                            files.list.push_back({base + L"_s" + num + L"_v-" + v.first + L".svg", PolySvg(pieces, s.x0, s.y0, s.x1 - s.x0, s.y1 - s.y0, L"")});
                        }
                    }
                }
                if (!l.slices.empty()) {
                    l.slicePattern = base + L"_s%02d.svg";
                    if (l.heal) l.healPattern = base + L"_h%02d.svg";
                    if (l.absorb) l.absorbPattern = base + L"_a%02d.svg";
                    if (l.rested) l.restedPattern = base + L"_r%02d.svg";
                    if (l.lag) l.lagPattern = base + L"_l%02d.svg";
                    for (size_t i = 0; i < l.slices.size(); ++i) {
                        const Slice& s = l.slices[i];
                        std::vector<std::pair<const Shape*, const Poly*>> pieces;
                        for (const auto& pc : s.pieces) pieces.push_back({l.shapes[pc.first], &pc.second});
                        wchar_t num[8];
                        std::swprintf(num, 8, L"%02d", static_cast<int>(i + 1));
                        int sw = s.x1 - s.x0, sh = s.y1 - s.y0;
                        files.list.push_back({base + L"_s" + num + L".svg", PolySvg(pieces, s.x0, s.y0, sw, sh, L"")});
                        if (l.heal) files.list.push_back({base + L"_h" + num + L".svg", PolySvg(pieces, s.x0, s.y0, sw, sh, l.healColor)});
                        if (l.absorb) files.list.push_back({base + L"_a" + num + L".svg", PolySvg(pieces, s.x0, s.y0, sw, sh, l.absorbColor)});
                        if (l.rested) files.list.push_back({base + L"_r" + num + L".svg", PolySvg(pieces, s.x0, s.y0, sw, sh, l.restedColor)});
                        if (l.lag) files.list.push_back({base + L"_l" + num + L".svg", PolySvg(pieces, s.x0, s.y0, sw, sh, l.lagColor)});
                    }
                }
                continue;
            }
            if (l.role == Role::Portrait || l.role == Role::Map || l.role == Role::CastIcon) {
                l.svg = base + L".svg";
                files.list.push_back({l.svg, LayerSvg(l, 1, L"")});
                if (l.hasStroke) {
                    l.lineSvg = base + L"_line.svg";
                    files.list.push_back({l.lineSvg, LayerSvg(l, 2, L"")});
                }
                continue;
            }
            l.svg = base + L".svg";
            files.list.push_back({l.svg, LayerSvg(l, 0, L"")});
            if (l.nine.on) {   // 2.3.0: shape layers of a parent with stretch = fit
                // "-": layer ids never hold one, so these names can't meet another layer's files
                l.nine.file = base + L"_9-%d.svg";
                for (int k = 1; k <= 9; ++k) files.list.push_back({base + L"_9-" + I(k) + L".svg", NinePieceSvg(l, l.nine, k)});
            }
        }
    }
    // 2.3.0: the style kit, parts/style_<part>.svg and, for stretchable parts, parts/style_<part>_1..9.svg
    for (StylePart& sp : d.style.parts) {
        const OutLayer& l = d.parents[sp.parent].layers[sp.layer];
        const std::wstring base = L"parts/style_" + sp.name;
        sp.svg = base + L".svg";
        files.list.push_back({sp.svg, LayerSvg(l, 0, L"")});
        if (sp.nine.on) {
            sp.nine.file = base + L"_%d.svg";
            for (int k = 1; k <= 9; ++k) files.list.push_back({base + L"_" + I(k) + L".svg", NinePieceSvg(l, sp.nine, k)});
        }
        if (!sp.mask.empty()) files.binary.push_back({sp.mask, MaskTga(l)});   // 2.4.0: the slot mask
    }
}

// 2.4.0: variants = { mana = "parts/..", ... }
std::wstring VariantsLua(const std::vector<std::pair<std::wstring, std::wstring>>& v) {
    std::wstring s = L"variants = {";
    for (size_t i = 0; i < v.size(); ++i) s += (i ? L", " : L" ") + v[i].first + L" = " + LuaString(v[i].second);
    return s + L" }";
}

std::wstring NineLua(const NineSlice& n) {
    return L"nine = { file = " + LuaString(n.file) + L", l = " + I(n.l) + L", t = " + I(n.t) + L", r = " + I(n.r) + L", b = " + I(n.b) + L" }";
}

// control = { kind = "toggle", bind = "general.scale", part = "box", options = { { value = .., label = .. } }, page = ".." }
std::wstring ControlLua(const ControlInfo& c) {
    std::vector<std::wstring> f;
    if (!c.kind.empty()) f.push_back(L"kind = " + LuaString(c.kind));
    if (!c.bind.empty()) f.push_back(L"bind = " + LuaString(c.bind));
    if (!c.kind.empty() && !c.part.empty()) f.push_back(L"part = " + LuaString(c.part));
    if (!c.options.empty()) {
        std::wstring o = L"options = {";
        for (size_t i = 0; i < c.options.size(); ++i) {
            o += (i ? L", " : L" ") + std::wstring(L"{ value = ") + LuaString(c.options[i].first) + L", label = " + LuaString(c.options[i].second) + L" }";
        }
        f.push_back(o + L" }");
    }
    if (!c.page.empty()) f.push_back(L"page = " + LuaString(c.page));
    std::wstring s = L"control = {";
    for (size_t i = 0; i < f.size(); ++i) s += (i ? L", " : L" ") + f[i];
    return s + L" }";
}

const wchar_t* BagKind(Role r) {
    switch (r) {
        case Role::BagItems: return L"bagitems";
        case Role::BagSearch: return L"bagsearch";
        case Role::BagMoney: return L"bagmoney";
        case Role::BagCurrency: return L"bagcurrency";
        case Role::BagBar: return L"bagbar";
        case Role::BagTools: return L"bagtools";
        default: return nullptr;
    }
}

std::wstring LayerLua(const OutParent& p, const OutLayer& l) {
    std::wstring s = L"                { id = " + LuaString(l.id) + L", name = " + LuaString(l.name) + L", ";
    auto box = [&]() {
        return L"x = " + I(l.x0 - p.x0) + L", y = " + I(l.y0 - p.y0) + L", w = " + I(l.x1 - l.x0) + L", h = " +
               I(l.y1 - l.y0);
    };
    auto file = [&](const wchar_t* key, const std::wstring& v) {
        return v.empty() ? std::wstring() : std::wstring(L", ") + key + L" = " + LuaString(v);
    };
    const std::wstring ind = L"\n                  ";
    switch (l.role) {
        case Role::Bar: {
            s += L"kind = \"bar\", source = " + LuaString(l.source) + L", direction = " + LuaString(l.direction) +
                 L", preview = " + Num3(l.preview) + L"," + ind + box() + file(L"svg", l.svg) + file(L"bg", l.bgSvg) +
                 file(L"line", l.lineSvg);
            if (l.heal) s += L"," + ind + L"heal = { color = " + LuaString(l.healColor) + file(L"svg", l.healSvg) + L" }";
            if (l.absorb) s += L"," + ind + L"absorb = { color = " + LuaString(l.absorbColor) + file(L"svg", l.absorbSvg) + L" }";
            if (l.rested) s += L"," + ind + L"rested = { color = " + LuaString(l.restedColor) + file(L"svg", l.restedSvg) + L" }";
            if (l.lag) s += L"," + ind + L"lag = { color = " + LuaString(l.lagColor) + file(L"svg", l.lagSvg) + L" }";
            if (l.spark) s += L", spark = true";
            if (l.segments > 0 || l.source == L"uf.player.xp") s += L", segments = " + I(l.segments);   // 2.4.0: XP bars always say it (0 = off; the addon's default is 10)
            if (!l.colorMode.empty()) s += L", colorMode = " + LuaString(l.colorMode);
            if (!l.variantSvgs.empty()) s += L"," + ind + VariantsLua(l.variantSvgs);
            if (!l.slices.empty()) {
                s += L"," + ind + L"slices = { file = " + LuaString(l.slicePattern);
                if (!l.healPattern.empty()) s += L", heal = " + LuaString(l.healPattern);
                if (!l.absorbPattern.empty()) s += L", absorb = " + LuaString(l.absorbPattern);
                if (!l.restedPattern.empty()) s += L", rested = " + LuaString(l.restedPattern);
                if (!l.lagPattern.empty()) s += L", lag = " + LuaString(l.lagPattern);
                if (!l.variantPatterns.empty()) s += L"," + ind + L"    " + VariantsLua(l.variantPatterns);
                s += L", length = " + I(static_cast<int>(std::lround(l.pathLength)));
                for (const Slice& sl : l.slices) {
                    s += L"," + ind + L"    { x = " + I(sl.x0 - p.x0) + L", y = " + I(sl.y0 - p.y0) + L", w = " +
                         I(sl.x1 - sl.x0) + L", h = " + I(sl.y1 - sl.y0) + L", dir = " + LuaString(sl.dir) +
                         L", f0 = " + Num3(sl.f0) + L", f1 = " + Num3(sl.f1) + L" }";
                }
                s += ind + L"}";
            }
            break;
        }
        case Role::Text:
            s += L"kind = \"text\", text = " + LuaString(l.text) + L"," + ind + L"preview = " + LuaString(l.preview_text) +
                 L", size = " + Num(l.size) + L", justifyH = " + LuaString(l.justify) + L", color = " +
                 LuaString(l.color) + L", outline = " + LuaString(l.outline) + L"," + ind + box();
            if (!l.nameFormat.empty()) s += L", nameFormat = " + LuaString(l.nameFormat);
            break;
        case Role::Portrait:
            s += L"kind = \"portrait\", unit = " + LuaString(l.unit) + L", shape = " + LuaString(l.mapShape) + L"," +
                 ind + box() + file(L"svg", l.svg) + file(L"line", l.lineSvg);
            break;
        case Role::Elite:
            s += L"kind = \"elite\", unit = " + LuaString(l.unit) + L"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::CastIcon:
            s += L"kind = \"casticon\", unit = " + LuaString(l.unit) + L", shape = " + LuaString(l.mapShape) + L"," +
                 ind + box() + file(L"svg", l.svg) + file(L"line", l.lineSvg);
            break;
        case Role::Map:
            s += L"kind = \"minimap\", shape = " + LuaString(l.mapShape) + L"," + ind + box() + file(L"svg", l.svg) +
                 file(L"line", l.lineSvg);
            break;
        case Role::ActionBar: {
            // one layer = one Blizzard bar; the parent's actionbar.count is not passed on any more
            const bool named = l.bar == L"pet" || l.bar == L"stance";
            s += L"kind = \"actionbar\", bar = " + (named ? LuaString(l.bar) : l.bar) + L", buttons = " + I(l.buttons) +
                 L", rows = " + I(l.rows) + L"," + ind + box() + file(L"svg", l.svg);
            break;
        }
        case Role::Aura:
            s += L"kind = \"aura\", filter = " + LuaString(l.filter) + L", count = " + I(l.count) + L", unit = " +
                 LuaString(l.unit) + L", style = " + LuaString(l.auraStyle.empty() ? L"bars" : l.auraStyle) + L"," + ind + box() +
                 file(L"svg", l.svg);
            break;
        case Role::Meter:
            s += L"kind = \"meter\", mode = " + LuaString(l.mode) + L", rows = " + I(l.meterRows) + L"," + ind + box() +
                 file(L"svg", l.svg);
            break;
        case Role::Chat:
            s += L"kind = \"chat\"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::ChatInput:
            s += L"kind = \"chatinput\"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::QuestList:
            s += L"kind = \"questlist\", size = " + Num(l.size) + L", color = " + LuaString(l.color) + L", bars = " +
                 (l.questBars ? L"true" : L"false") + L"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::Button:
            s += L"kind = \"button\", action = " + LuaString(l.action) + L"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::MicroMenu:
            s += L"kind = \"micromenu\"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::Bags:
            s += L"kind = \"bags\"," + ind + box() + file(L"svg", l.svg);
            break;
        case Role::BagItems:
        case Role::BagSearch:
        case Role::BagMoney:
        case Role::BagCurrency:
        case Role::BagBar:
        case Role::BagTools:
            s += L"kind = " + LuaString(BagKind(l.role)) + L",";
            if (l.hasTextStyle) s += L" size = " + Num(l.size) + L", color = " + LuaString(l.color) + L",";
            s += ind + box() + file(L"svg", l.svg);
            break;
        case Role::Cooldowns:   // 2.4.0
            s += L"kind = \"cooldowns\",";
            if (l.size > 0) s += L" size = " + Num(l.size) + L",";            // cooldowns.size: icon size in px
            if (l.meterRows >= 0) s += L" gap = " + I(l.meterRows) + L",";      // cooldowns.gap: px between icons
            s += ind + box() + file(L"svg", l.svg);
            break;
        case Role::Custom:
            s += L"kind = \"custom\"," + ind + box() + file(L"svg", l.svg) + L"," + ind + L"code = " + LuaString(l.code);
            break;
        default:
            s += L"kind = \"shape\"," + ind + box() + file(L"svg", l.svg);
            break;
    }
    if (l.nine.on && !l.nine.file.empty()) s += L"," + ind + NineLua(l.nine);
    if (l.control.Any()) s += L"," + ind + ControlLua(l.control);
    if (l.alpha < 1) s += L", alpha = " + Num3(std::max(0.0, l.alpha));
    if (!l.collapse.empty()) s += L", collapse = " + LuaString(l.collapse);   // 2.4.0
    if (l.disabled) s += L", disabled = true";
    return s + L" },\n";
}

std::wstring LayoutLua(const Design& d, const std::wstring& stamp, long long unixTime) {
    std::wstring s;
    s += L"-- Exported by sUIte Designer. Exporting again replaces this folder, so edit the design, not this file.\n";
    s += L"-- Format: AddOns/sUIte/EXPORT_FORMAT.md (format 2). Loaded by Designs\\Designs.xml.\n\n";
    s += L"if not (sUIte and sUIte.RegisterDesign) then\n";
    s += L"    print(\"|cffffb000sUIte: the design \" .. " + LuaString(d.name) +
         L" .. \" needs a newer sUIte addon. Export it again from sUIte Designer, which updates the addon.|r\")\n";
    s += L"    return\nend\n\n";
    s += L"sUIte.RegisterDesign(" + LuaString(d.safe) + L", {\n";
    s += L"    format = 2,\n";
    s += L"    name = " + LuaString(d.name) + L",\n";
    s += L"    exported = " + LuaString(stamp) + L", exportedAt = " + std::to_wstring(unixTime) + L",\n";
    s += L"    overview = " + LuaString(L"Interface\\AddOns\\sUIte\\Designs\\" + d.safe + L".svg") + L",\n";
    s += L"    design = { width = " + I(d.pageW) + L", height = " + I(d.pageH) + L" },\n";
    if (!d.style.parts.empty()) {   // 2.3.0: the style kit
        s += L"    style = {\n";
        if (!d.style.font.empty()) s += L"        font = " + LuaString(d.style.font) + L",\n";
        s += L"        accent = " + LuaString(d.style.accent) + L", text = " + LuaString(d.style.text) + L", muted = " +
             LuaString(d.style.muted) + L",\n";
        s += L"        parts = {\n";
        for (const StylePart& sp : d.style.parts) {
            s += L"            [" + LuaString(sp.name) + L"] = { svg = " + LuaString(sp.svg) + L", w = " + I(sp.w) + L", h = " + I(sp.h);
            if (sp.nine.on) s += L",\n                " + NineLua(sp.nine);
            if (sp.hasInner) s += L",\n                inner = { x = " + I(sp.inner[0]) + L", y = " + I(sp.inner[1]) + L", w = " + I(sp.inner[2]) + L", h = " + I(sp.inner[3]) + L" }";
            if (!sp.mask.empty()) s += L", mask = " + LuaString(sp.mask);
            s += L" },\n";
        }
        s += L"        },\n";
        s += L"    },\n";
    }
    // 2.4.0: packs (group parents; a design without groups is one "UI" pack). The addon's chooser offers each as one click.
    s += L"    packs = {\n";
    for (const OutPack& k : d.packs) {
        s += L"        { id = " + LuaString(k.id) + L", name = " + LuaString(k.name) + L", kind = " + LuaString(k.kind);
        if (!k.parent.empty()) s += L", parent = " + LuaString(k.parent);
        s += L",\n          parents = " + List(k.parents) + L" },\n";
    }
    s += L"    },\n";
    s += L"    parents = {\n";
    for (const OutParent& p : d.parents) {
        s += L"        {\n";
        s += L"            id = " + LuaString(p.id) + L", name = " + LuaString(p.name) + L", type = " + LuaString(p.type) + L",\n";
        if (!p.unit.empty() || !p.group.empty()) {
            s += L"           ";
            if (!p.unit.empty()) s += L" unit = " + LuaString(p.unit) + L",";
            if (!p.group.empty()) s += L" group = " + LuaString(p.group) + L", count = " + I(p.groupCount) + L",";
            if (!p.when.empty()) s += L" when = " + LuaString(p.when) + L",";
            s += L"\n";
        }
        if (!p.groupId.empty()) s += L"            groupId = " + LuaString(p.groupId) + L",   -- the group parent (pack) it sits in\n";
        s += L"            hideOthers = " + std::wstring(p.hideOthers ? L"true" : L"false") + L",\n";
        if (p.hideOthers && !p.replaces.empty()) s += L"            replaces = " + List(p.replaces) + L",\n";
        s += L"            slots = " + List(p.slots) + L",\n";
        if (p.disabled) s += L"            disabled = true,   -- hidden in the designer: built but off until turned on in the settings\n";
        if (!p.skinFrames.empty()) {
            s += L"            skin = { frames = " + List(p.skinFrames) + L", strip = " + (p.skinStrip ? L"true" : L"false") + L" },\n";
        }
        if (p.settingsWindow) {
            s += L"            settings = { links = " + List(p.links) + L", sections = " + List(p.sections) + L" },\n";
        }
        if (p.offscreen) s += L"            offscreen = true,   -- outside the page: hidden until opened, then centred\n";
        if (p.stack > 0) s += L"            stack = " + I(p.stack) + L",   -- 1 = on top\n";
        if (!p.showWhen.empty()) s += L"            showWhen = " + LuaString(p.showWhen) + L",\n";
        if (!p.stretch.empty()) s += L"            stretch = " + LuaString(p.stretch) + L",\n";
        s += L"            x = " + I(p.x0) + L", y = " + I(p.y0) + L", w = " + I(p.x1 - p.x0) + L", h = " + I(p.y1 - p.y0) + L",\n";
        s += L"            layers = {\n";
        for (const OutLayer& l : p.layers) s += LayerLua(p, l);
        s += L"            },\n";
        s += L"        },\n";
    }
    s += L"    },\n";
    s += L"})\n";
    return s;
}

// Every folder in Designs that holds a layout.lua, sorted by name.
std::vector<std::wstring> DesignFolders(const std::wstring& designs) {
    std::vector<std::wstring> out;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((designs + L"\\*").c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return out;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
        std::wstring n = fd.cFileName;
        if (n == L"." || n == L"..") continue;
        if (FileExists(designs + L"\\" + n + L"\\layout.lua")) out.push_back(n);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
    std::sort(out.begin(), out.end(), [](const std::wstring& a, const std::wstring& b) { return Lower(a) < Lower(b); });
    return out;
}

std::wstring DesignsXml(const std::vector<std::wstring>& folders) {
    std::wstring s = L"<Ui xmlns=\"http://www.blizzard.com/wow/ui/\">\n";
    s += L"    <!-- Written by sUIte Designer's Export: one line per design folder that has a layout.lua.\n";
    s += L"         Exporting a design rewrites this file. -->\n";
    for (const std::wstring& f : folders) {
        std::wstring safe;
        for (wchar_t c : f) {
            if (c == L'&' || c == L'<' || c == L'>' || c == L'"') continue;
            safe.push_back(c);
        }
        s += L"    <Script file=\"" + safe + L"\\layout.lua\"/>\n";
    }
    s += L"</Ui>\n";
    return s;
}

// Makes sure the installed sUIte.toc loads Designs\Designs.xml. Returns what it did.
std::wstring PatchToc(const std::wstring& addonPath, bool& oldAddon, bool& ok) {
    oldAddon = false;
    ok = true;
    std::wstring toc = addonPath + L"\\sUIte.toc";
    std::string bytes;
    if (!ReadWholeFile(toc, bytes, 1024 * 1024)) {
        ok = false;
        return L"Could not read " + toc + L"; add the line Designs\\Designs.xml to it by hand.";
    }
    std::wstring text = FromUtf8(bytes);
    bool hasXml = false, hasNew = false;
    size_t pos = 0;
    while (pos < text.size()) {
        size_t e = text.find(L'\n', pos);
        if (e == std::wstring::npos) e = text.size();
        std::wstring line = Lower(Trim(text.substr(pos, e - pos)));
        std::replace(line.begin(), line.end(), L'/', L'\\');
        if (line == L"designs\\designs.xml") hasXml = true;
        if (line == L"sandbox.lua") hasNew = true;
        pos = e + 1;
    }
    oldAddon = !hasNew;
    if (hasXml) return L"";
    std::wstring nl = text.find(L"\r\n") != std::wstring::npos ? L"\r\n" : L"\n";
    if (!text.empty() && text.back() != L'\n') text += nl;
    text += L"Designs\\Designs.xml" + nl;
    bool bom = bytes.size() >= 3 && static_cast<unsigned char>(bytes[0]) == 0xEF;
    std::string out = (bom ? std::string("\xEF\xBB\xBF") : std::string()) + ToUtf8(text);
    if (!WriteWholeFile(toc, out)) {
        ok = false;
        return L"Could not change " + toc + L"; add the line Designs\\Designs.xml to it by hand.";
    }
    return L"Added the line Designs\\Designs.xml to sUIte.toc.";
}

}  // namespace

bool WriteDesign(const Design& source, const std::wstring& addonPath, std::wstring& report) {
    Design d = source;   // part file names are filled in here
    std::wstring designs = addonPath + L"\\Designs";
    std::wstring folder = designs + L"\\" + d.safe;
    std::wstring parts = folder + L"\\parts";
    if (!MakeFolder(parts)) {
        report = L"Could not create the folder " + parts + L". Is it write-protected? (Programs under "
                 L"C:\\Program Files may need the designer to run as administrator.)";
        return false;
    }
    DeleteSvgs(parts);
    DeleteFileW((parts + L"\\style_slot_mask.tga").c_str());   // 2.4.0: written again below when the design has one
    Files files;
    MakeParts(d, files);

    SYSTEMTIME st;
    GetLocalTime(&st);
    wchar_t stamp[32];
    std::swprintf(stamp, 32, L"%04u-%02u-%02u %02u:%02u", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute);
    long long unixTime = static_cast<long long>(std::time(nullptr));

    size_t written = 0;
    for (const auto& f : files.list) {
        std::wstring path = folder + L"\\" + f.first;
        std::replace(path.begin(), path.end(), L'/', L'\\');
        if (!WriteWholeFile(path, ToUtf8(f.second))) {
            report = L"Could not write " + path + L".";
            return false;
        }
        ++written;
    }
    for (const auto& f : files.binary) {   // 2.4.0: the slot mask
        std::wstring path = folder + L"\\" + f.first;
        std::replace(path.begin(), path.end(), L'/', L'\\');
        if (!WriteWholeFile(path, f.second)) {
            report = L"Could not write " + path + L".";
            return false;
        }
        ++written;
    }
    if (!WriteWholeFile(folder + L"\\layout.lua", ToUtf8(LayoutLua(d, stamp, unixTime)))) {
        report = L"Could not write " + folder + L"\\layout.lua.";
        return false;
    }
    if (!WriteWholeFile(designs + L"\\" + d.safe + L".svg", ToUtf8(DesignSvg(d)))) {
        report = L"Could not write " + designs + L"\\" + d.safe + L".svg.";
        return false;
    }
    std::vector<std::wstring> all = DesignFolders(designs);
    if (!WriteWholeFile(designs + L"\\Designs.xml", ToUtf8(DesignsXml(all)))) {
        report = L"Could not write " + designs + L"\\Designs.xml.";
        return false;
    }
    bool oldAddon = false, tocOk = true;
    std::wstring tocNote = PatchToc(addonPath, oldAddon, tocOk);

    report = L"'" + d.name + L"' was exported to:\n  " + designs + L"\\" + d.safe + L".svg\n  " + folder +
             L"\\  (layout.lua and " + std::to_wstring(written) + L" part pictures)\n\n";
    report += L"Designs in this WoW folder: ";
    for (size_t i = 0; i < all.size(); ++i) report += (i ? L", " : L"") + all[i];
    report += L"\n\n";
    if (!tocNote.empty()) report += tocNote + L"\n\n";
    if (oldAddon) {
        report += L"The sUIte addon in this WoW folder is older than this export. Copy the AddOns\\sUIte folder from "
                  L"the sUIte project over it, or the design won't load.\n\n";
    }
    report += L"In WoW: if this design is new, restart the game fully (a /reload doesn't find new files). If it was "
              L"exported before, /reload is enough. Type /suite designs to choose which designs are used.";
    return tocOk;
}

}  // namespace sx
