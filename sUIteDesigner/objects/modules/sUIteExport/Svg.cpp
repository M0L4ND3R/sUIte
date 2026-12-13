// sUIte Export module: SVG writing.
//
// Only basic SVG is written (path, linearGradient, radialGradient, fill,
// fill-opacity, stroke, stroke-width, stroke-linecap, stroke-linejoin), because
// WoW Forever's SVG support is limited. Coordinates are design pixels; a part
// SVG is shifted so its own box starts at (0,0).
//
// Line ends (format 6 lineCap): 0 round, 1 flat (butt), 2 squared (square),
// 3 pointed: written as butt plus a small filled triangle at each open end,
// whose tip lies half the stroke width beyond the end, like the designer draws it.

#include "Model.h"

#include <algorithm>
#include <cmath>
#include <cwchar>

namespace sx {

std::wstring Num(double v) {
    if (!std::isfinite(v)) v = 0;
    long long scaled = std::llround(v * 100.0);
    bool negative = scaled < 0;
    unsigned long long a = negative ? 0ULL - static_cast<unsigned long long>(scaled) : static_cast<unsigned long long>(scaled);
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

namespace {

double Clamp01(double v) {
    if (!std::isfinite(v)) return 1;
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

uint32_t Darker(uint32_t c, double f) {
    uint32_t r = static_cast<uint32_t>((c & 0xFF) * f), g = static_cast<uint32_t>(((c >> 8) & 0xFF) * f),
             b = static_cast<uint32_t>(((c >> 16) & 0xFF) * f);
    return r | (g << 8) | (b << 16);
}

bool Straight(double hx, double hy, double ax, double ay) { return hx == ax && hy == ay; }

std::wstring PathData(const Shape& s, double ox, double oy) {
    const std::vector<Node>& n = s.nodes;
    std::wstring d = L"M" + Num(n[0].x - ox) + L" " + Num(n[0].y - oy);
    auto segment = [&](const Node& a, const Node& b) {
        if (Straight(a.outX, a.outY, a.x, a.y) && Straight(b.inX, b.inY, b.x, b.y)) {
            d += L" L" + Num(b.x - ox) + L" " + Num(b.y - oy);
        } else {
            d += L" C" + Num(a.outX - ox) + L" " + Num(a.outY - oy) + L" " + Num(b.inX - ox) + L" " + Num(b.inY - oy) +
                 L" " + Num(b.x - ox) + L" " + Num(b.y - oy);
        }
    };
    for (size_t i = 1; i < n.size(); ++i) segment(n[i - 1], n[i]);
    if (s.closed) {
        const Node& a = n.back();
        const Node& b = n.front();
        if (!(Straight(a.outX, a.outY, a.x, a.y) && Straight(b.inX, b.inY, b.x, b.y))) segment(a, b);
        d += L" Z";
    }
    return d;
}

// The gradient (or solid colour) of a shape's fill, as an SVG paint value.
std::wstring FillPaint(const Shape& s, double ox, double oy, std::wstring& defs, int& counter) {
    if (!(s.hasFill && s.fill.stops.size() >= 2)) return Color(s.fillColor);
    std::wstring id = L"g" + std::to_wstring(++counter);
    if (s.fill.style == 2) {
        double r = std::hypot(s.fill.x2 - s.fill.x1, s.fill.y2 - s.fill.y1);
        defs += L"<radialGradient id=\"" + id + L"\" gradientUnits=\"userSpaceOnUse\" cx=\"" + Num(s.fill.x1 - ox) +
                L"\" cy=\"" + Num(s.fill.y1 - oy) + L"\" r=\"" + Num(r > 0 ? r : 1) + L"\">";
    } else {
        defs += L"<linearGradient id=\"" + id + L"\" gradientUnits=\"userSpaceOnUse\" x1=\"" + Num(s.fill.x1 - ox) +
                L"\" y1=\"" + Num(s.fill.y1 - oy) + L"\" x2=\"" + Num(s.fill.x2 - ox) + L"\" y2=\"" +
                Num(s.fill.y2 - oy) + L"\">";
    }
    for (const GradStop& g : s.fill.stops) {
        defs += L"<stop offset=\"" + Num(Clamp01(g.offset)) + L"\" stop-color=\"" + Color(g.color) +
                L"\" stop-opacity=\"" + Num(Clamp01(g.opacity)) + L"\"/>";
    }
    defs += s.fill.style == 2 ? L"</radialGradient>" : L"</linearGradient>";
    return L"url(#" + id + L")";
}

uint32_t BaseColor(const Shape& s) {
    if (s.hasFill && !s.fill.stops.empty()) return s.fill.stops.front().color;
    return s.fillColor;
}

// The direction a path leaves its first node (start = true) or enters its last node.
bool EndDirection(const Shape& s, bool start, double& dx, double& dy) {
    const std::vector<Node>& n = s.nodes;
    if (n.size() < 2) return false;
    double ax, ay, bx, by;
    if (start) {
        ax = n[0].x; ay = n[0].y;
        bx = n[0].outX; by = n[0].outY;
        if (bx == ax && by == ay) { bx = n[1].inX; by = n[1].inY; }
        if (bx == ax && by == ay) { bx = n[1].x; by = n[1].y; }
    } else {
        const Node& last = n.back();
        const Node& prev = n[n.size() - 2];
        ax = last.x; ay = last.y;
        bx = last.inX; by = last.inY;
        if (bx == ax && by == ay) { bx = prev.outX; by = prev.outY; }
        if (bx == ax && by == ay) { bx = prev.x; by = prev.y; }
    }
    double l = std::hypot(ax - bx, ay - by);
    if (l < 1e-9) return false;
    dx = (ax - bx) / l;   // pointing outwards, away from the line
    dy = (ay - by) / l;
    return true;
}

std::wstring PointedCaps(const Shape& s, double ox, double oy) {
    std::wstring out;
    double w = s.strokeWidth / 2;
    for (int e = 0; e < 2; ++e) {
        double dx = 0, dy = 0;
        if (!EndDirection(s, e == 0, dx, dy)) continue;
        const Node& p = e == 0 ? s.nodes.front() : s.nodes.back();
        double nx = -dy, ny = dx;
        out += L"  <path d=\"M" + Num(p.x + nx * w - ox) + L" " + Num(p.y + ny * w - oy) + L" L" +
               Num(p.x + dx * w - ox) + L" " + Num(p.y + dy * w - oy) + L" L" + Num(p.x - nx * w - ox) + L" " +
               Num(p.y - ny * w - oy) + L" Z\" fill=\"" + Color(s.strokeColor) + L"\" stroke=\"none\"/>\n";
    }
    return out;
}

}  // namespace

// mode 0: as drawn, 1: fill only, 2: stroke only, 3: darker copy of the fill (a bar's empty background)
std::wstring ShapeElements(const Shape& s, double ox, double oy, std::wstring& defs, int& counter, int mode) {
    if (s.nodes.size() < 2) return L"";
    bool region = s.closed && s.filled;   // only a closed path is filled; an open one is a stroke
    std::wstring fill = L"none", extra;
    if (region && mode != 2) {
        if (mode == 3) {
            fill = Color(Darker(BaseColor(s), 0.3));
            extra = L" fill-opacity=\"0.85\"";
        } else {
            fill = FillPaint(s, ox, oy, defs, counter);
        }
    }
    bool stroke = s.strokeWidth > 0 && (mode == 0 || mode == 2);
    if (!stroke && fill == L"none") return L"";
    std::wstring st = L" stroke=\"none\"";
    std::wstring caps;
    if (stroke) {
        const wchar_t* cap = L"round";
        if (!s.closed) {
            if (s.lineCap == 1) cap = L"butt";
            else if (s.lineCap == 2) cap = L"square";
            else if (s.lineCap == 3) { cap = L"butt"; caps = PointedCaps(s, ox, oy); }
        }
        st = L" stroke=\"" + Color(s.strokeColor) + L"\" stroke-width=\"" + Num(s.strokeWidth) +
             L"\" stroke-linejoin=\"round\" stroke-linecap=\"" + cap + L"\"";
    }
    return L"  <path d=\"" + PathData(s, ox, oy) + L"\" fill=\"" + fill + L"\"" + extra + st + L"/>\n" + caps;
}

std::wstring SvgDocument(int w, int h, const std::wstring& defs, const std::wstring& body) {
    w = std::max(1, w);
    h = std::max(1, h);
    std::wstring svg = L"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + std::to_wstring(w) + L"\" height=\"" +
                       std::to_wstring(h) + L"\" viewBox=\"0 0 " + std::to_wstring(w) + L" " + std::to_wstring(h) + L"\">\n";
    if (!defs.empty()) svg += L"  <defs>" + defs + L"</defs>\n";
    return svg + body + L"</svg>\n";
}

std::wstring PolySvg(const std::vector<std::pair<const Shape*, const Poly*>>& pieces, double ox, double oy, int w,
                     int h, const std::wstring& solidColor) {
    std::wstring defs, body;
    int counter = 0;
    for (const auto& pc : pieces) {
        const Poly& p = *pc.second;
        if (p.size() < 3) continue;
        std::wstring d = L"M" + Num(p[0].x - ox) + L" " + Num(p[0].y - oy);
        for (size_t i = 1; i < p.size(); ++i) d += L" L" + Num(p[i].x - ox) + L" " + Num(p[i].y - oy);
        d += L" Z";
        std::wstring fill = solidColor.empty() ? FillPaint(*pc.first, ox, oy, defs, counter) : solidColor;
        body += L"  <path d=\"" + d + L"\" fill=\"" + fill + L"\" stroke=\"none\"/>\n";
    }
    return SvgDocument(w, h, defs, body);
}

std::wstring LayerSvg(const OutLayer& l, int mode, const std::wstring&) {
    std::wstring defs, body;
    int counter = 0;
    for (const Shape* s : l.shapes) body += ShapeElements(*s, l.x0, l.y0, defs, counter, mode);
    return SvgDocument(l.x1 - l.x0, l.y1 - l.y0, defs, body);
}

// ---------------------------------------------------------------- nine-slice (2.3.0)

bool NineMargins(int w, int h, const int margin[4], NineSlice& out) {
    out.on = false;
    if (w < 3 || h < 3) return false;   // nothing left to stretch
    auto def = [](int side) { return std::max(1, std::min(24, static_cast<int>(side * 0.3))); };
    int l = margin[0] >= 0 ? margin[0] : def(w), t = margin[1] >= 0 ? margin[1] : def(h);
    int r = margin[2] >= 0 ? margin[2] : def(w), b = margin[3] >= 0 ? margin[3] : def(h);
    // every piece at least 1 px: corners >= 1, and at least 1 px left in the middle
    l = std::max(1, l); r = std::max(1, r); t = std::max(1, t); b = std::max(1, b);
    while (l + r > w - 1) { if (l >= r && l > 1) --l; else if (r > 1) --r; else break; }
    while (t + b > h - 1) { if (t >= b && t > 1) --t; else if (b > 1) --b; else break; }
    out.l = l; out.t = t; out.r = r; out.b = b;
    out.on = true;
    return true;
}

// Row-major: 1 TL, 2 T, 3 TR, 4 L, 5 C, 6 R, 7 BL, 8 B, 9 BR. The whole picture is drawn and the viewBox shows only
// the piece; preserveAspectRatio="none" lets the game stretch edges one way and the centre both ways.
std::wstring NinePieceSvg(const OutLayer& l, const NineSlice& n, int piece) {
    const int w = l.x1 - l.x0, h = l.y1 - l.y0;
    const int col = (piece - 1) % 3, row = (piece - 1) / 3;
    const int xs[3] = {0, n.l, w - n.r}, ws[3] = {n.l, w - n.l - n.r, n.r};
    const int ys[3] = {0, n.t, h - n.b}, hs[3] = {n.t, h - n.t - n.b, n.b};
    const int vx = xs[col], vy = ys[row], vw = std::max(1, ws[col]), vh = std::max(1, hs[row]);
    std::wstring defs, body;
    int counter = 0;
    for (const Shape* s : l.shapes) body += ShapeElements(*s, l.x0, l.y0, defs, counter, 0);
    std::wstring svg = L"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + std::to_wstring(vw) + L"\" height=\"" +
                       std::to_wstring(vh) + L"\" viewBox=\"" + std::to_wstring(vx) + L" " + std::to_wstring(vy) + L" " +
                       std::to_wstring(vw) + L" " + std::to_wstring(vh) + L"\" preserveAspectRatio=\"none\">\n";
    if (!defs.empty()) svg += L"  <defs>" + defs + L"</defs>\n";
    return svg + body + L"</svg>\n";
}

namespace {

std::wstring XmlAttr(const std::wstring& s) {
    std::wstring o;
    for (wchar_t c : s) {
        if (c == L'&') o += L"&amp;";
        else if (c == L'<') o += L"&lt;";
        else if (c == L'>') o += L"&gt;";
        else if (c == L'"') o += L"&quot;";
        else if (c == L'\n') o += L"&#10;";
        else if (c == L'\r') continue;
        else o.push_back(c);
    }
    return o;
}

const wchar_t* RoleName(Role r) {
    switch (r) {
        case Role::Bar: return L"bar";
        case Role::Text: return L"text";
        case Role::Portrait: return L"portrait";
        case Role::Elite: return L"elite";
        case Role::Map: return L"map";
        case Role::ActionBar: return L"actionbar";
        case Role::Aura: return L"aura";
        case Role::Meter: return L"meter";
        case Role::Custom: return L"custom";
        case Role::CastIcon: return L"casticon";
        case Role::Chat: return L"chat";
        case Role::ChatInput: return L"chatinput";
        case Role::QuestList: return L"questlist";
        case Role::Button: return L"button";
        case Role::MicroMenu: return L"micromenu";
        case Role::Bags: return L"bags";
        case Role::BagItems: return L"bagitems";
        case Role::BagSearch: return L"bagsearch";
        case Role::BagMoney: return L"bagmoney";
        case Role::BagCurrency: return L"bagcurrency";
        case Role::BagBar: return L"bagbar";
        case Role::BagTools: return L"bagtools";
        default: return L"picture";
    }
}

}  // namespace

// The whole design on one picture the size of its page (1920x1080 unless the
// design says otherwise), grouped per parent and layer. Parents outside the page
// (hidden until opened) are outside the picture too.
// The data-suite-* attributes describe what each group is; the addon doesn't
// need them (it runs layout.lua), but other tools can read them.
std::wstring DesignSvg(const Design& d) {
    std::wstring defs, body;
    int counter = 0;
    for (const OutParent& p : d.parents) {
        body += L" <g id=\"parent-" + XmlAttr(p.id) + L"\" data-suite-parent=\"" + XmlAttr(p.name) +
                L"\" data-suite-type=\"" + XmlAttr(p.type) + L"\"";
        if (!p.unit.empty()) body += L" data-suite-unit=\"" + XmlAttr(p.unit) + L"\"";
        if (!p.group.empty()) body += L" data-suite-group=\"" + XmlAttr(p.group) + L"\" data-suite-count=\"" + std::to_wstring(p.groupCount) + L"\"";
        if (p.offscreen) body += L" data-suite-offscreen=\"1\"";
        body += L">\n";
        for (const OutLayer& l : p.layers) {
            body += L"  <g id=\"" + XmlAttr(p.id + L"-" + l.id) + L"\" data-suite-layer=\"" + XmlAttr(l.name) +
                    L"\" data-suite-role=\"" + RoleName(l.role) + L"\"";
            if (!l.source.empty()) body += L" data-suite-source=\"" + XmlAttr(l.source) + L"\"";
            if (!l.text.empty()) body += L" data-suite-text=\"" + XmlAttr(l.text) + L"\"";
            if (!l.unit.empty()) body += L" data-suite-unit=\"" + XmlAttr(l.unit) + L"\"";
            if (l.alpha < 1) body += L" opacity=\"" + Num(std::max(0.0, l.alpha)) + L"\"";
            body += L">\n";
            if (l.role != Role::Text && l.role != Role::Custom) {
                for (const Shape* s : l.shapes) body += L" " + ShapeElements(*s, 0, 0, defs, counter, 0);
            }
            body += L"  </g>\n";
        }
        body += L" </g>\n";
    }
    const std::wstring w = std::to_wstring(d.pageW), h = std::to_wstring(d.pageH);
    std::wstring svg = L"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + w + L"\" height=\"" + h + L"\" viewBox=\"0 0 " + w +
                       L" " + h + L"\" data-suite-design=\"" + XmlAttr(d.name) + L"\" data-suite-format=\"2\">\n";
    if (!defs.empty()) svg += L" <defs>" + defs + L"</defs>\n";
    return svg + body + L"</svg>\n";
}

}  // namespace sx
