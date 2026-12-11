// sUIte Export module: fallback for designers that don't pass a snapshot to
// suite.export (older hosts). The shapes are read through the plugin document
// API. That API has no Frames / Layers tree, so every shape becomes its own
// picture layer in one parent called "Frame 1". With a current sUIte Designer
// this is never used: the host writes a full snapshot instead.

#include "Model.h"

#include <algorithm>
#include <cmath>

namespace sx {

namespace {

bool Finite(double v) { return std::isfinite(v) != 0; }

void ResolveHandle(double hx, double hy, double ax, double ay, double& outX, double& outY) {
    bool missing = !Finite(hx) || !Finite(hy) || (hx == 0.0 && hy == 0.0 && (ax != 0.0 || ay != 0.0));
    outX = missing ? ax : hx;
    outY = missing ? ay : hy;
}

void ReadPath(const SuiteHostApiV1* h, uint64_t id, const std::vector<SuiteDocumentPointV1>& points, Shape& shape) {
    shape.nodes.resize(points.size());
    for (size_t i = 0; i < points.size(); ++i) {
        Node& n = shape.nodes[i];
        n.x = n.inX = n.outX = points[i].x;
        n.y = n.inY = n.outY = points[i].y;
    }
    shape.closed = shape.filled;
    if (!SUITE_HOST_HAS_FIELD(h, document_path_get) || !h->document_path_get) return;
    uint32_t required = 0;
    int32_t closed = 0;
    h->document_path_get(h->context, id, nullptr, 0, &required, &closed);
    if (required == 0) return;
    std::vector<SuitePathNodeV1> nodes(required);
    for (SuitePathNodeV1& n : nodes) {
        n = SuitePathNodeV1{};
        n.struct_size = sizeof(SuitePathNodeV1);
    }
    uint32_t again = 0;
    closed = 0;
    int32_t ok = h->document_path_get(h->context, id, nodes.data(), required, &again, &closed);
    if (!ok && again > required) return;
    shape.closed = closed != 0;
    size_t count = std::min(nodes.size(), shape.nodes.size());
    for (size_t i = 0; i < count; ++i) {
        const SuitePathNodeV1& src = nodes[i];
        Node& n = shape.nodes[i];
        if (src.point_type == 1 || src.point_type == 3 || src.point_type == 4) {
            ResolveHandle(src.incoming_x, src.incoming_y, n.x, n.y, n.inX, n.inY);
        }
        if (src.point_type == 2 || src.point_type == 3 || src.point_type == 4) {
            ResolveHandle(src.outgoing_x, src.outgoing_y, n.x, n.y, n.outX, n.outY);
        }
    }
}

void ReadFill(const SuiteHostApiV1* h, uint64_t id, Shape& shape) {
    if (!SUITE_HOST_HAS_FIELD(h, document_fill_get) || !h->document_fill_get) return;
    SuiteFillStyleV1 style{};
    style.struct_size = sizeof(style);
    uint32_t required = 0;
    int32_t ok = h->document_fill_get(h->context, id, &style, nullptr, 0, &required);
    std::vector<SuiteGradientStopV1> stops;
    if (required > 0 && required < 4096) {
        stops.resize(required);
        for (SuiteGradientStopV1& s : stops) {
            s = SuiteGradientStopV1{};
            s.struct_size = sizeof(SuiteGradientStopV1);
        }
        style = SuiteFillStyleV1{};
        style.struct_size = sizeof(style);
        uint32_t again = 0;
        ok = h->document_fill_get(h->context, id, &style, stops.data(), required, &again);
        if (again < stops.size()) stops.resize(again);
    }
    if (!ok || (style.style != 1 && style.style != 2) || stops.size() < 2) return;
    shape.hasFill = true;
    shape.fill.style = style.style;
    shape.fill.x1 = style.start_x;
    shape.fill.y1 = style.start_y;
    shape.fill.x2 = style.end_x;
    shape.fill.y2 = style.end_y;
    for (const SuiteGradientStopV1& s : stops) shape.fill.stops.push_back({s.offset, s.color, s.opacity});
}

}  // namespace

bool CollectFromHost(Doc& doc, std::wstring& error) {
    doc = Doc();
    const SuiteHostApiV1* h = Host();
    if (!h || !SUITE_HOST_HAS_FIELD(h, document_get) || !h->document_count || !h->document_get) {
        error = L"This version of sUIte Designer does not let modules read the design, so it can't be exported.";
        return false;
    }
    TreeItem parent;
    parent.id = 1;
    parent.kind = 1;
    parent.name = L"Frame 1";
    parent.type = L"Custom";
    doc.tree.push_back(parent);

    bool anyVisible = false;
    uint64_t count = h->document_count(h->context);
    for (uint64_t i = 0; i < count; ++i) {
        SuiteDocumentObjectV1 obj{};
        obj.struct_size = sizeof(obj);
        uint32_t pointsRequired = 0, dataRequired = 0;
        h->document_get(h->context, i, &obj, nullptr, 0, &pointsRequired, nullptr, 0, &dataRequired);
        uint32_t want = std::max(pointsRequired, obj.point_count);
        if (want < 2) continue;
        std::vector<SuiteDocumentPointV1> points(want);
        obj = SuiteDocumentObjectV1{};
        obj.struct_size = sizeof(obj);
        uint32_t again = 0;
        int32_t ok = h->document_get(h->context, i, &obj, points.data(), want, &again, nullptr, 0, &dataRequired);
        uint32_t have = obj.point_count ? std::min(obj.point_count, want) : std::min(again, want);
        if (!ok && have == 0) continue;
        points.resize(have);
        if (points.size() < 2) continue;

        Shape s;
        s.id = obj.id;
        s.type = obj.type;
        s.filled = (obj.flags & 1u) != 0;
        s.visible = (obj.flags & 2u) != 0;
        anyVisible = anyVisible || s.visible;
        s.strokeColor = obj.stroke_color;
        s.fillColor = obj.fill_color;
        s.strokeWidth = Finite(obj.stroke_width) && obj.stroke_width > 0 ? obj.stroke_width : 0;
        ReadPath(h, obj.id, points, s);
        ReadFill(h, obj.id, s);
        for (const Node& n : s.nodes) {
            s.box.Add(n.x, n.y);
            s.box.Add(n.inX, n.inY);
            s.box.Add(n.outX, n.outY);
        }
        TreeItem layer;
        layer.id = 1000000 + doc.objects.size();
        layer.parent = 1;
        layer.kind = 3;
        layer.name = L"Layer " + std::to_wstring(doc.objects.size() + 1);
        layer.type = L"Visual Layer";
        s.parentId = 1;
        s.layerId = layer.id;
        s.order = doc.objects.size();
        doc.tree.push_back(layer);
        doc.objects.push_back(s);
    }
    // If no shape has the "visible" flag, the host doesn't use it: export everything.
    if (!anyVisible) {
        for (Shape& s : doc.objects) s.visible = true;
    }
    doc.version = 0;
    return true;
}

}  // namespace sx
