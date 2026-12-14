// sUIte Export module: reads a .suiDoc file (format 4, 5, 6 or 7).
//
// Layout (little endian, see build/src/Document.cpp and docs/props_v6.md):
//   "SUITEDOC" uint32 version uint32 objectCount
//   per object: uint64 id, uint32 type, uint32 stroke, uint32 fill, uint8 filled, uint8 visible,
//     uint8 locked, double strokeWidth, int32 layer, uint64 parentId, uint64 layerId,
//     uint32 n, n x (double x, double y), uint32 dataSize, data, uint8 closed, uint32 n,
//     n x (uint32 pointType, double inX, inY, outX, outY),
//     [v5+] uint32 fillStyle, double startX, startY, endX, endY, uint32 stops, stops x (double, uint32, double)
//     [v6+] uint32 lineCap
//   uint32 treeCount
//   per item: uint64 id, uint64 parent, uint32 kind, uint8 visible, uint8 locked,
//     uint32 len + UTF-16 name, uint32 len + UTF-16 componentType,
//     [v6+] uint32 propCount, propCount x (uint32 len + UTF-16 key, uint32 len + UTF-16 value)
//   [v7+] uint32 docPropCount, docPropCount x (uint32 len + UTF-16 key, uint32 len + UTF-16 value)
//     document properties: screen.res, screen.aspect, screen.width, screen.height (the page size;
//     a file without them means 1920 x 1080)

#include "Model.h"

#include <cmath>
#include <cstring>

namespace sx {

std::wstring TreeItem::Prop(const std::wstring& key, const std::wstring& fallback) const {
    for (const auto& p : props) {
        if (p.first == key) return p.second;
    }
    return fallback;
}

bool TreeItem::HasProp(const std::wstring& key) const {
    for (const auto& p : props) {
        if (p.first == key) return true;
    }
    return false;
}

namespace {

class Reader {
public:
    explicit Reader(const std::string& bytes) : b_(bytes) {}
    template <class T> bool Get(T& value) {
        if (sizeof(T) > b_.size() - o_) return false;
        std::memcpy(&value, b_.data() + o_, sizeof(T));
        o_ += sizeof(T);
        return true;
    }
    bool Skip(uint64_t n) {
        if (n > b_.size() - o_) return false;
        o_ += static_cast<size_t>(n);
        return true;
    }
    bool Text(std::wstring& out, uint32_t limit = 1u << 20) {   // uint32 length + UTF-16
        uint32_t chars = 0;
        if (!Get(chars) || chars > limit || uint64_t(chars) * 2 > b_.size() - o_) return false;
        out.resize(chars);
        for (uint32_t i = 0; i < chars; ++i) {
            out[i] = static_cast<wchar_t>(static_cast<unsigned char>(b_[o_ + 2 * i]) |
                                          (static_cast<unsigned char>(b_[o_ + 2 * i + 1]) << 8));
        }
        o_ += size_t(chars) * 2;
        return true;
    }
    bool AtEnd() const { return o_ == b_.size(); }
    size_t Offset() const { return o_; }

private:
    const std::string& b_;
    size_t o_ = 0;
};

bool Finite(double v) { return std::isfinite(v) != 0 && std::fabs(v) < 1e9; }

// A page size in pixels ("2560", "1080.0"); fallback when it is missing or not a sensible size.
int PageSize(const std::wstring& s, int fallback) {
    double v = 0;
    bool any = false;
    for (wchar_t c : s) {
        if (c == L' ') continue;
        if (c < L'0' || c > L'9') break;
        v = v * 10 + (c - L'0');
        any = true;
    }
    if (!any || v < 16 || v > 65536) return fallback;
    return static_cast<int>(v);
}

// Rectangles and ellipses store two corner points; they become ordinary closed paths.
void CornersToPath(Shape& s, const std::vector<Pt>& pts) {
    if (pts.size() < 2) return;
    double l = std::min(pts[0].x, pts[1].x), r = std::max(pts[0].x, pts[1].x);
    double t = std::min(pts[0].y, pts[1].y), b = std::max(pts[0].y, pts[1].y);
    s.nodes.clear();
    s.closed = true;
    if (s.type == 3) {
        const double xy[4][2] = {{l, t}, {r, t}, {r, b}, {l, b}};
        for (auto& p : xy) {
            Node n;
            n.x = n.inX = n.outX = p[0];
            n.y = n.inY = n.outY = p[1];
            s.nodes.push_back(n);
        }
        return;
    }
    double cx = (l + r) / 2, cy = (t + b) / 2, rx = (r - l) / 2, ry = (b - t) / 2;
    const double k = 0.5522847498;
    // top, right, bottom, left; handles follow the clockwise direction
    const double a[4][6] = {
        {cx, t, cx - rx * k, t, cx + rx * k, t},
        {r, cy, r, cy - ry * k, r, cy + ry * k},
        {cx, b, cx + rx * k, b, cx - rx * k, b},
        {l, cy, l, cy + ry * k, l, cy - ry * k},
    };
    for (auto& p : a) {
        Node n;
        n.x = p[0]; n.y = p[1];
        n.inX = p[2]; n.inY = p[3];
        n.outX = p[4]; n.outY = p[5];
        s.nodes.push_back(n);
    }
}

}  // namespace

bool ReadSuiDoc(const std::wstring& path, Doc& doc, std::wstring& error) {
    doc = Doc();
    std::string bytes;
    if (path.empty() || !ReadWholeFile(path, bytes, 256ull * 1024 * 1024)) {
        error = L"Could not open the design file " + path + L".";
        return false;
    }
    if (bytes.size() < 16 || bytes.compare(0, 8, "SUITEDOC") != 0) {
        error = L"The file is not a sUIte Designer document: " + path;
        return false;
    }
    Reader r(bytes);
    uint32_t version = 0, count = 0;
    r.Skip(8);
    if (!r.Get(version) || !r.Get(count)) {
        error = L"The design file is too short.";
        return false;
    }
    if (version < 4 || version > 8) {   // 8 (sUIte 0.6.0): parents may sit inside parents; same bytes as 7
        error = L"The design file uses format " + std::to_wstring(version) +
                L". This exporter reads formats 4 to 8. Update the sUIte Export module, or save the design again "
                L"with this sUIte Designer.";
        return false;
    }
    if (count > 1000000) {
        error = L"The design file looks damaged (too many objects).";
        return false;
    }
    doc.version = version;
    auto broken = [&](const wchar_t* what) {
        error = std::wstring(L"The design file looks damaged (") + what + L" near byte " + std::to_wstring(r.Offset()) +
                L"). Save it again and retry.";
        return false;
    };
    for (uint32_t i = 0; i < count; ++i) {
        Shape s;
        uint8_t filled = 0, visible = 0, locked = 0, closed = 0;
        int32_t layer = 0;
        uint32_t points = 0, dataSize = 0, nodes = 0;
        if (!r.Get(s.id) || !r.Get(s.type) || !r.Get(s.strokeColor) || !r.Get(s.fillColor) || !r.Get(filled) ||
            !r.Get(visible) || !r.Get(locked) || !r.Get(s.strokeWidth) || !r.Get(layer) || !r.Get(s.parentId) ||
            !r.Get(s.layerId) || !r.Get(points) || points > 1000000) {
            return broken(L"object header");
        }
        std::vector<Pt> pts(points);
        for (Pt& p : pts) {
            if (!r.Get(p.x) || !r.Get(p.y)) return broken(L"points");
            if (!Finite(p.x) || !Finite(p.y)) p.x = p.y = 0;
        }
        if (!r.Get(dataSize) || !r.Skip(dataSize) || !r.Get(closed) || !r.Get(nodes) || nodes != points) {
            return broken(L"path data");
        }
        s.nodes.resize(points);
        for (uint32_t k = 0; k < nodes; ++k) {
            uint32_t type = 0;
            double ix = 0, iy = 0, ox = 0, oy = 0;
            if (!r.Get(type) || !r.Get(ix) || !r.Get(iy) || !r.Get(ox) || !r.Get(oy)) return broken(L"path nodes");
            Node& n = s.nodes[k];
            n.x = n.inX = n.outX = pts[k].x;
            n.y = n.inY = n.outY = pts[k].y;
            // point type: 0 straight, 1 incoming only, 2 outgoing only, 3 and 4 both handles
            if ((type == 1 || type == 3 || type == 4) && Finite(ix) && Finite(iy)) { n.inX = ix; n.inY = iy; }
            if ((type == 2 || type == 3 || type == 4) && Finite(ox) && Finite(oy)) { n.outX = ox; n.outY = oy; }
        }
        if (version >= 5) {
            uint32_t style = 0, stops = 0;
            Fill f;
            if (!r.Get(style) || !r.Get(f.x1) || !r.Get(f.y1) || !r.Get(f.x2) || !r.Get(f.y2) || !r.Get(stops) ||
                stops > 4096) {
                return broken(L"fill");
            }
            for (uint32_t k = 0; k < stops; ++k) {
                GradStop g;
                if (!r.Get(g.offset) || !r.Get(g.color) || !r.Get(g.opacity)) return broken(L"gradient");
                f.stops.push_back(g);
            }
            f.style = style;
            if ((style == 1 || style == 2) && f.stops.size() >= 2) {
                s.hasFill = true;
                s.fill = f;
            }
        }
        if (version >= 6 && !r.Get(s.lineCap)) return broken(L"line end");
        s.filled = filled != 0;
        s.visible = visible != 0;
        s.closed = closed != 0;
        if (!Finite(s.strokeWidth) || s.strokeWidth < 0) s.strokeWidth = 0;
        if (s.type == 3 || s.type == 4) CornersToPath(s, pts);
        for (const Node& n : s.nodes) {
            s.box.Add(n.x, n.y);
            s.box.Add(n.inX, n.inY);
            s.box.Add(n.outX, n.outY);
        }
        s.order = doc.objects.size();
        doc.objects.push_back(std::move(s));
    }
    uint32_t items = 0;
    if (!r.Get(items) || items > 1000000) return broken(L"tree");
    for (uint32_t i = 0; i < items; ++i) {
        TreeItem it;
        uint8_t visible = 0, locked = 0;
        if (!r.Get(it.id) || !r.Get(it.parent) || !r.Get(it.kind) || !r.Get(visible) || !r.Get(locked) ||
            !r.Text(it.name, 4096) || !r.Text(it.type, 4096)) {
            return broken(L"tree item");
        }
        if (version >= 6) {
            uint32_t propCount = 0;
            if (!r.Get(propCount) || propCount > 10000) return broken(L"properties");
            for (uint32_t k = 0; k < propCount; ++k) {
                std::wstring key, value;
                if (!r.Text(key) || !r.Text(value)) return broken(L"property");
                it.props.push_back({key, value});
            }
        }
        it.visible = visible != 0;
        it.locked = locked != 0;
        doc.tree.push_back(std::move(it));
    }
    if (version >= 7 && !r.AtEnd()) {
        uint32_t docCount = 0;
        if (!r.Get(docCount) || docCount > 10000) return broken(L"document properties");
        for (uint32_t k = 0; k < docCount; ++k) {
            std::wstring key, value;
            if (!r.Text(key) || !r.Text(value)) return broken(L"document property");
            doc.docProps.push_back({key, value});
        }
    }
    for (const auto& kv : doc.docProps) {
        if (kv.first == L"screen.width") doc.pageW = PageSize(kv.second, doc.pageW);
        else if (kv.first == L"screen.height") doc.pageH = PageSize(kv.second, doc.pageH);
    }
    if (!r.AtEnd()) {
        Log(1, L"The design file has " + std::to_wstring(bytes.size() - r.Offset()) +
                   L" extra bytes at its end; they were ignored.");
    }
    return true;
}

}  // namespace sx
