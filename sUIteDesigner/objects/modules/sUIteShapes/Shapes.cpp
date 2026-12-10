// sUIte Shapes: give one bar exactly the same shape as another.
//
// Select a bar, press "Copy shape to..." (or a mirrored / upside down /
// turned around variant), then click the bar that should get the shape.
// The target keeps its own colours, layer and position (the top-left corner
// of its outline); only its outline is replaced by an exact copy of the
// source's, flipped if asked. The size is identical to the point.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "../sdk/PluginAPI.h"

#include <algorithm>
#include <cmath>
#include <cwchar>
#include <initializer_list>
#include <string>
#include <vector>

namespace {

const SuiteHostApiV1* g_host = nullptr;

enum class Mode { Same, Mirror, Flip, Turn };

struct Shape {
    SuiteDocumentObjectV1 object{};
    std::vector<SuiteDocumentPointV1> points;
    std::vector<SuitePathNodeV1> nodes;
    int32_t closed = 1;
    bool hasNodes = false;
    std::vector<uint8_t> custom;
};

bool g_picking = false;
Mode g_mode = Mode::Same;
uint64_t g_sourceId = 0;
Shape g_source;
std::wstring g_previousTool;
std::wstring g_message;
double g_messageTime = 0;

#define HOST_HAS(f) (g_host && SUITE_HOST_HAS_FIELD(g_host, f) && g_host->f)

void Log(const std::wstring& s) {
    if (HOST_HAS(log)) g_host->log(g_host->context, 1, (L"[sUIte Shapes] " + s).c_str());
}

void Redraw() {
    if (HOST_HAS(request_redraw)) g_host->request_redraw(g_host->context);
}

void Say(const std::wstring& text, double seconds) {
    g_message = text;
    g_messageTime = seconds;
    Log(text);
    Redraw();
}

std::wstring State(const wchar_t* key) {
    if (!HOST_HAS(state_get)) return L"";
    wchar_t buf[256] = {};
    return g_host->state_get(g_host->context, key, buf, 256) ? std::wstring(buf) : L"";
}

void SetTool(const std::wstring& tool) {
    if (tool.empty() || !HOST_HAS(invoke_host)) return;
    const wchar_t* args[] = {tool.c_str()};
    g_host->invoke_host(g_host->context, L"tool.set", args, 1);
}

uint64_t SelectedId() {
    if (!HOST_HAS(document_selection_get)) return 0;
    uint64_t ids[8] = {};
    uint32_t n = g_host->document_selection_get(g_host->context, ids, 8);
    return n >= 1 ? ids[0] : 0;
}

bool ReadShape(uint64_t id, Shape& out) {
    if (!HOST_HAS(document_count) || !HOST_HAS(document_get)) return false;
    const uint64_t count = g_host->document_count(g_host->context);
    for (uint64_t i = 0; i < count; ++i) {
        SuiteDocumentObjectV1 o{};
        o.struct_size = sizeof(o);
        uint32_t needPts = 0, needData = 0;
        if (!g_host->document_get(g_host->context, i, &o, nullptr, 0, &needPts, nullptr, 0, &needData)) continue;
        if (o.id != id) continue;
        out.object = o;
        out.points.assign(needPts, SuiteDocumentPointV1{});
        out.custom.assign(needData, 0);
        o.struct_size = sizeof(o);
        if (!g_host->document_get(g_host->context, i, &out.object, out.points.data(), needPts, &needPts,
                                  out.custom.empty() ? nullptr : out.custom.data(), needData, &needData)) {
            return false;
        }
        out.hasNodes = false;
        if (HOST_HAS(document_path_get)) {
            uint32_t needNodes = 0;
            int32_t closed = 1;
            g_host->document_path_get(g_host->context, id, nullptr, 0, &needNodes, &closed);
            if (needNodes == out.points.size() && needNodes > 0) {
                out.nodes.assign(needNodes, SuitePathNodeV1{});
                for (auto& n : out.nodes) n.struct_size = sizeof(n);
                if (g_host->document_path_get(g_host->context, id, out.nodes.data(), needNodes, &needNodes, &closed)) {
                    out.closed = closed;
                    out.hasNodes = true;
                }
            }
        }
        return true;
    }
    return false;
}

void Bounds(const Shape& s, double& x0, double& y0, double& x1, double& y1) {
    x0 = y0 = 1e300;
    x1 = y1 = -1e300;
    for (const auto& p : s.points) {
        x0 = std::min(x0, p.x); y0 = std::min(y0, p.y);
        x1 = std::max(x1, p.x); y1 = std::max(y1, p.y);
    }
}

const wchar_t* ModeWords(Mode m) {
    switch (m) {
        case Mode::Mirror: return L" (mirrored left-right)";
        case Mode::Flip: return L" (upside down)";
        case Mode::Turn: return L" (turned around)";
        default: return L"";
    }
}

// The module API's own edit calls (document_update/add) detach a shape from
// its layer in the Frames / Layers list. So the target's dots are moved with
// the designer's own point-dragging commands instead, exactly like dragging
// them with the mouse, which keeps the layer.
std::wstring Num(double v) {
    wchar_t b[64];
    std::swprintf(b, 64, L"%.6f", v);
    return b;
}

bool Host(const wchar_t* cmd, std::initializer_list<std::wstring> args) {
    std::vector<const wchar_t*> a;
    for (const auto& s : args) a.push_back(s.c_str());
    return g_host->invoke_host(g_host->context, cmd, a.data(), static_cast<uint32_t>(a.size())) != 0;
}

// Drags the dot at (fx, fy) to (tx, ty). Returns false if no dot was grabbed.
bool DragDot(double fx, double fy, double tx, double ty) {
    Host(L"path.pointer-down", {Num(fx), Num(fy)});
    if (State(L"path.drawing") == L"true") {   // missed the dot and started a new line
        Host(L"path.cancel", {});
        return false;
    }
    Host(L"path.pointer-move", {Num(tx), Num(ty), Num(tx), Num(ty)});
    Host(L"path.pointer-up", {});
    return true;
}

// Clicking on a line adds a dot there.
void AddDotOnLongestLine(const Shape& t) {
    const size_t n = t.points.size();
    size_t best = 0;
    double bestLen = -1;
    for (size_t i = 0; i < n; ++i) {
        const auto& a = t.points[i];
        const auto& b = t.points[(i + 1) % n];
        const double len = (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y);
        if (len > bestLen) { bestLen = len; best = i; }
    }
    const auto& a = t.points[best];
    const auto& b = t.points[(best + 1) % n];
    Host(L"path.pointer-down", {Num((a.x + b.x) / 2), Num((a.y + b.y) / 2)});
    Host(L"path.pointer-up", {});
    if (State(L"path.drawing") == L"true") Host(L"path.cancel", {});
}

void Apply(uint64_t targetId) {
    Shape target;
    if (!ReadShape(targetId, target) || target.points.empty()) {
        Say(L"Could not read the bar you clicked.", 4);
        return;
    }
    double sx0, sy0, sx1, sy1, tx0, ty0, tx1, ty1;
    Bounds(g_source, sx0, sy0, sx1, sy1);
    Bounds(target, tx0, ty0, tx1, ty1);
    const bool mx = g_mode == Mode::Mirror || g_mode == Mode::Turn;
    const bool my = g_mode == Mode::Flip || g_mode == Mode::Turn;
    auto mapX = [&](double x) { return tx0 + (mx ? (sx1 - x) : (x - sx0)); };
    auto mapY = [&](double y) { return ty0 + (my ? (sy1 - y) : (y - sy0)); };

    std::vector<SuiteDocumentPointV1> goal = g_source.points;
    for (auto& p : goal) { p.x = mapX(p.x); p.y = mapY(p.y); }

    SetTool(L"Draw");
    if (HOST_HAS(document_select)) g_host->document_select(g_host->context, targetId, 0);

    // Same number of dots: add dots to the target, or spread its extra dots
    // along the last line of the shape (they sit on the line, so the shape
    // looks exactly the same and they can still be dragged later).
    for (int guard = 0; target.points.size() < goal.size() && guard < 200; ++guard) {
        AddDotOnLongestLine(target);
        if (!ReadShape(targetId, target)) break;
    }
    if (target.points.size() < goal.size()) {
        Say(L"Could not add enough dots to the bar you clicked.", 5);
        return;
    }
    if (target.points.size() > goal.size()) {
        const size_t extra = target.points.size() - goal.size();
        const SuiteDocumentPointV1 a = goal.back(), b = goal.front();
        for (size_t k = 1; k <= extra; ++k) {
            const double f = static_cast<double>(k) / static_cast<double>(extra + 1);
            goal.push_back({a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f});
        }
    }

    // Two rounds, so a dot is never dropped on top of one that still has to move:
    // first every dot to its own parking spot next to the bar, then every dot
    // to its place. Each move is checked; if grid snap pulled a dot off its
    // exact place, snap is switched off for the rest and back on at the end.
    const size_t n = goal.size();
    bool snapSwitched = false;
    auto finish = [&]() { if (snapSwitched) Host(L"canvas.snap", {}); };
    for (int round = 0; round < 2; ++round) {
        for (size_t i = 0; i < n; ++i) {
            if (!ReadShape(targetId, target) || target.points.size() != n) {
                finish();
                Say(L"The bar changed while copying. Press Ctrl+Z to undo.", 6);
                return;
            }
            const double toX = round == 0 ? tx1 + 60.0 + 40.0 * static_cast<double>(i) : goal[i].x;
            const double toY = round == 0 ? ty0 - 60.0 : goal[i].y;
            for (int attempt = 0; attempt < 5; ++attempt) {
                const SuiteDocumentPointV1 from = target.points[i];
                if (!DragDot(from.x, from.y, toX, toY) || !ReadShape(targetId, target) || target.points.size() != n) {
                    finish();
                    Say(L"Could not grab a dot of the bar you clicked. Zoom in a little and try again.", 6);
                    return;
                }
                const auto& now = target.points[i];
                wchar_t b[200];
                std::swprintf(b, 200, L"round %d dot %u: (%.2f,%.2f) -> want (%.2f,%.2f) got (%.2f,%.2f)", round,
                              static_cast<unsigned>(i), from.x, from.y, toX, toY, now.x, now.y);
                Log(b);
                const bool moved = std::abs(now.x - from.x) > 0.001 || std::abs(now.y - from.y) > 0.001;
                if (!moved) continue;   // the drag did not take: try again
                if (round == 0 || (std::abs(now.x - toX) < 0.001 && std::abs(now.y - toY) < 0.001)) break;
                if (snapSwitched) break;
                Host(L"canvas.snap", {});   // pulled onto the grid: switch snap off and move again
                snapSwitched = true;
            }
        }
    }
    finish();

    // The curve handles (the small squares next to a dot) are copied too.
    if (HOST_HAS(document_path_set)) {
        std::vector<SuitePathNodeV1> nodes(n);
        for (size_t i = 0; i < n; ++i) {
            SuitePathNodeV1& d = nodes[i];
            if (g_source.hasNodes && i < g_source.nodes.size()) {
                d = g_source.nodes[i];
                d.incoming_x = mapX(d.incoming_x); d.incoming_y = mapY(d.incoming_y);
                d.outgoing_x = mapX(d.outgoing_x); d.outgoing_y = mapY(d.outgoing_y);
            } else {
                d = SuitePathNodeV1{};
                d.incoming_x = d.outgoing_x = goal[i].x;
                d.incoming_y = d.outgoing_y = goal[i].y;
            }
            d.struct_size = sizeof(d);
        }
        const int32_t ok = g_host->document_path_set(g_host->context, targetId, nodes.data(), static_cast<uint32_t>(n),
                                                     g_source.hasNodes ? g_source.closed : 1);
        Log(L"handles copied: " + std::to_wstring(ok));
    }

    // Check the result against the exact numbers.
    double worst = 0;
    if (ReadShape(targetId, target) && target.points.size() == n) {
        for (size_t i = 0; i < n; ++i) {
            worst = std::max(worst, std::max(std::abs(target.points[i].x - goal[i].x), std::abs(target.points[i].y - goal[i].y)));
        }
        if (g_source.hasNodes && target.hasNodes) {
            for (size_t i = 0; i < std::min(n, g_source.nodes.size()); ++i) {
                const auto& sN = g_source.nodes[i];
                const auto& tN = target.nodes[i];
                worst = std::max(worst, std::abs(tN.incoming_x - mapX(sN.incoming_x)) + std::abs(tN.incoming_y - mapY(sN.incoming_y)) +
                                            std::abs(tN.outgoing_x - mapX(sN.outgoing_x)) + std::abs(tN.outgoing_y - mapY(sN.outgoing_y)));
            }
        }
    } else {
        worst = 1e9;
    }
    wchar_t size[160];
    std::swprintf(size, 160, L"%.0f x %.0f", sx1 - sx0, sy1 - sy0);
    if (worst > 0.01) {
        wchar_t w[64];
        std::swprintf(w, 64, L"%.2f", worst);
        Say(std::wstring(L"Copied, but a dot is off by ") + w + L". Turn grid snap off and try again.", 8);
        Log(L"worst difference " + std::wstring(w));
    } else {
        Say(std::wstring(L"Done: exact same shape and size") + ModeWords(g_mode) + L", " + size + L".", 5);
    }
    Redraw();
}

void StopPicking() {
    g_picking = false;
    SetTool(g_previousTool);
}

// --- Module callbacks -----------------------------------------------------

int32_t SUITE_PLUGIN_CALL Initialize(const SuiteHostApiV1* host) {
    g_host = host;
    return 1;
}

void SUITE_PLUGIN_CALL Shutdown() { g_host = nullptr; }

int32_t SUITE_PLUGIN_CALL OnCommand(const wchar_t* command, const wchar_t* const* args, uint32_t argc) {
    if (!command || std::wcscmp(command, L"shape.copy-to") != 0) return 0;
    const std::wstring how = argc >= 1 && args && args[0] ? args[0] : L"same";
    g_mode = how == L"mirror" ? Mode::Mirror : how == L"flip" ? Mode::Flip : how == L"turn" ? Mode::Turn : Mode::Same;
    const uint64_t id = SelectedId();
    if (!id || !ReadShape(id, g_source) || g_source.points.size() < 2) {
        Say(L"First click the bar whose shape you want to copy, then press the button.", 5);
        return 1;
    }
    g_sourceId = id;
    g_previousTool = State(L"tool.active");
    SetTool(L"Navigate");   // so the next click selects a bar instead of drawing
    g_picking = true;
    Say(std::wstring(L"Now click the bar that should get this shape") + ModeWords(g_mode) + L".   Esc cancels.", 0);
    return 1;
}

int32_t SUITE_PLUGIN_CALL OnEvent(const wchar_t* name, const wchar_t*) {
    if (!g_picking || !name) return 0;
    if (std::wcscmp(name, L"key.down") == 0 && State(L"key.code") == L"27") {
        StopPicking();
        Say(L"Cancelled.", 2);
    }
    return 0;
}

void SUITE_PLUGIN_CALL OnIdle(double dt) {
    if (g_messageTime > 0) {
        g_messageTime -= dt;
        if (g_messageTime <= 0) { g_message.clear(); Redraw(); }
    }
    if (!g_picking) return;
    const uint64_t id = SelectedId();
    if (id && id != g_sourceId) {
        g_picking = false;
        Apply(id);
        SetTool(g_previousTool);
    }
}

void SUITE_PLUGIN_CALL OnPaint(const SuitePaintContextV1* c) {
    if (!c || !c->device_context || g_message.empty()) return;
    HDC dc = static_cast<HDC>(c->device_context);
    const int w = c->right - c->left;
    RECT box{c->left + w / 2 - 330, c->top + 76, c->left + w / 2 + 330, c->top + 104};
    HBRUSH bg = CreateSolidBrush(g_picking ? RGB(230, 170, 40) : RGB(40, 150, 90));
    FillRect(dc, &box, bg);
    DeleteObject(bg);
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, RGB(15, 18, 24));
    HFONT font = CreateFontW(-15, 0, 0, 0, FW_SEMIBOLD, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI");
    HGDIOBJ old = SelectObject(dc, font);
    DrawTextW(dc, g_message.c_str(), -1, &box, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    SelectObject(dc, old);
    DeleteObject(font);
}

SuitePluginDescriptorV1 g_descriptor{};

}  // namespace

extern "C" SUITE_PLUGIN_EXPORT const SuitePluginDescriptorV1* SUITE_PLUGIN_CALL
SuitePlugin_Entry(uint32_t requestedAbi, const SuiteHostApiV1*) {
    if (requestedAbi != SUITE_PLUGIN_ABI_VERSION) return nullptr;
    g_descriptor.struct_size = sizeof(g_descriptor);
    g_descriptor.abi_version = SUITE_PLUGIN_ABI_VERSION;
    g_descriptor.id = L"suite.shapes";
    g_descriptor.name = L"sUIte Shapes";
    g_descriptor.version = L"1.0.0";
    g_descriptor.initialize = &Initialize;
    g_descriptor.shutdown = &Shutdown;
    g_descriptor.on_event = &OnEvent;
    g_descriptor.on_command = &OnCommand;
    g_descriptor.on_idle = &OnIdle;
    g_descriptor.on_paint = &OnPaint;
    return &g_descriptor;
}
