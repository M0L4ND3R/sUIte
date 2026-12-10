// sUIte Export module: reads the open design through the plugin document API
// and groups its shapes by designer layer.

#include "Model.h"

#include <algorithm>
#include <cmath>
#include <map>

namespace sx {

namespace {

bool Finite(double v) { return std::isfinite(v) != 0; }

// A handle at exactly (0,0), or a broken value, means "no handle": use the anchor.
void ResolveHandle(double hx, double hy, double ax, double ay, double& outX, double& outY) {
    bool missing = !Finite(hx) || !Finite(hy) || (hx == 0.0 && hy == 0.0 && (ax != 0.0 || ay != 0.0));
    outX = missing ? ax : hx;
    outY = missing ? ay : hy;
}

bool ReadPath(const SuiteHostApiV1* h, uint64_t id, const std::vector<SuiteDocumentPointV1>& points, Shape& shape) {
    shape.nodes.resize(points.size());
    for (size_t i = 0; i < points.size(); ++i) {
        Node& n = shape.nodes[i];
        n.x = n.inX = n.outX = points[i].x;
        n.y = n.inY = n.outY = points[i].y;
    }
    if (!SUITE_HOST_HAS_FIELD(h, document_path_get) || !h->document_path_get) return false;

    uint32_t required = 0;
    int32_t closed = 0;
    h->document_path_get(h->context, id, nullptr, 0, &required, &closed);
    if (required == 0) return false;

    std::vector<SuitePathNodeV1> nodes(required);
    for (SuitePathNodeV1& n : nodes) {
        n = SuitePathNodeV1{};
        n.struct_size = sizeof(SuitePathNodeV1);
    }
    uint32_t again = 0;
    closed = 0;
    int32_t ok = h->document_path_get(h->context, id, nodes.data(), required, &again, &closed);
    if (!ok && again > required) return false;
    shape.closed = closed != 0;

    size_t count = std::min(nodes.size(), shape.nodes.size());
    for (size_t i = 0; i < count; ++i) {
        const SuitePathNodeV1& src = nodes[i];
        Node& n = shape.nodes[i];
        // point_type: 0 straight, 1 incoming only, 2 outgoing only, 3 and 4 both handles.
        if (src.point_type == 1 || src.point_type == 3 || src.point_type == 4) {
            ResolveHandle(src.incoming_x, src.incoming_y, n.x, n.y, n.inX, n.inY);
        }
        if (src.point_type == 2 || src.point_type == 3 || src.point_type == 4) {
            ResolveHandle(src.outgoing_x, src.outgoing_y, n.x, n.y, n.outX, n.outY);
        }
    }
    return true;
}

void ReadFill(const SuiteHostApiV1* h, uint64_t id, Shape& shape) {
    if (!SUITE_HOST_HAS_FIELD(h, document_fill_get) || !h->document_fill_get) return;
    SuiteFillStyleV1 style{};
    style.struct_size = sizeof(style);
    uint32_t required = 0;
    int32_t ok = h->document_fill_get(h->context, id, &style, nullptr, 0, &required);
    std::vector<SuiteGradientStopV1> stops;
    if (required > 0) {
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
    if (!ok) return;
    if (style.style != 1 && style.style != 2) return;   // solid: fill_color is used
    if (stops.size() < 2) return;
    shape.hasFill = true;
    shape.fill.style = style.style;
    shape.fill.x1 = style.start_x;
    shape.fill.y1 = style.start_y;
    shape.fill.x2 = style.end_x;
    shape.fill.y2 = style.end_y;
    for (const SuiteGradientStopV1& s : stops) {
        GradStop g;
        g.offset = s.offset;
        g.color = s.color;
        g.opacity = s.opacity;
        shape.fill.stops.push_back(g);
    }
}

}  // namespace

bool CollectLayers(std::vector<LayerData>& layers, std::wstring& error) {
    layers.clear();
    const SuiteHostApiV1* h = Host();
    if (!h || !SUITE_HOST_HAS_FIELD(h, document_get) || !h->document_count || !h->document_get) {
        error = L"This version of sUIte Designer does not let modules read the design, so it can't be exported.";
        return false;
    }

    struct Found {
        int32_t layer;
        bool visible;
        Shape shape;
    };
    std::vector<Found> found;
    bool anyVisible = false;

    uint64_t count = h->document_count(h->context);
    for (uint64_t i = 0; i < count; ++i) {
        SuiteDocumentObjectV1 obj{};
        obj.struct_size = sizeof(obj);
        uint32_t pointsRequired = 0, dataRequired = 0;
        // First call: ask how many points the object has.
        h->document_get(h->context, i, &obj, nullptr, 0, &pointsRequired, nullptr, 0, &dataRequired);
        uint32_t want = std::max(pointsRequired, obj.point_count);
        if (want == 0) continue;

        std::vector<SuiteDocumentPointV1> points(want);
        obj = SuiteDocumentObjectV1{};
        obj.struct_size = sizeof(obj);
        uint32_t again = 0;
        int32_t ok = h->document_get(h->context, i, &obj, points.data(), want, &again, nullptr, 0, &dataRequired);
        uint32_t have = obj.point_count ? std::min(obj.point_count, want) : std::min(again, want);
        if (!ok && have == 0) continue;
        points.resize(have);
        if (points.size() < 2) continue;

        if (DiagnosticsOn()) {
            std::vector<uint8_t> data(dataRequired ? dataRequired : obj.custom_data_size);
            uint32_t dataGot = 0, ptsGot = 0;
            if (!data.empty()) {
                SuiteDocumentObjectV1 tmp{};
                tmp.struct_size = sizeof(tmp);
                h->document_get(h->context, i, &tmp, nullptr, 0, &ptsGot, data.data(),
                                static_cast<uint32_t>(data.size()), &dataGot);
            }
            std::wstring line = L"[diag] object " + std::to_wstring(i) + L": id=" + std::to_wstring(obj.id) +
                                L" type=" + std::to_wstring(obj.type) + L" flags=" + std::to_wstring(obj.flags) +
                                L" layer=" + std::to_wstring(obj.layer) + L" points=" + std::to_wstring(have) +
                                L" data=" + std::to_wstring(data.size()) + L":";
            static const wchar_t* hex = L"0123456789ABCDEF";
            for (size_t k = 0; k < data.size() && k < 96; ++k) {
                line += L' ';
                line += hex[data[k] >> 4];
                line += hex[data[k] & 15];
            }
            Log(1, line);
        }

        Found f;
        f.layer = obj.layer;
        f.visible = (obj.flags & 2u) != 0;
        anyVisible = anyVisible || f.visible;

        Shape& shape = f.shape;
        shape.id = obj.id;
        shape.filled = (obj.flags & 1u) != 0;
        shape.strokeColor = obj.stroke_color;
        shape.fillColor = obj.fill_color;
        shape.strokeWidth = Finite(obj.stroke_width) && obj.stroke_width > 0 ? obj.stroke_width : 0;
        if (!ReadPath(h, obj.id, points, shape)) {
            // No path data: a filled object is treated as a closed region.
            shape.closed = shape.filled;
        }
        ReadFill(h, obj.id, shape);
        for (const Node& n : shape.nodes) {
            shape.box.Add(n.x, n.y);
            shape.box.Add(n.inX, n.inY);
            shape.box.Add(n.outX, n.outY);
        }
        found.push_back(f);
    }

    // The designer reports layer 0 for every object (seen 2026-12-09): the plugin
    // API doesn't expose the Frames / Layers tree. Draw gives every new shape its
    // own layer, so when all shapes report the same layer, each shape
    // becomes its own layer. Object ids are saved in the project, so they stay
    // the same between sessions and keep the remembered answers matched up.
    bool sameLayer = found.size() > 1;
    for (const Found& f : found) {
        if (f.layer != found.front().layer) sameLayer = false;
    }
    if (sameLayer) {
        for (Found& f : found) f.layer = static_cast<int32_t>(f.shape.id);
    }

    // Hidden shapes are left out. If no shape has the "visible" flag at all, the
    // host doesn't use that flag, so everything is exported.
    std::map<int32_t, size_t> byLayer;   // layer id -> index in `layers`
    for (const Found& f : found) {
        if (anyVisible && !f.visible) continue;
        auto it = byLayer.find(f.layer);
        if (it == byLayer.end()) {
            LayerData data;
            data.layerId = f.layer;
            layers.push_back(data);
            it = byLayer.emplace(f.layer, layers.size() - 1).first;
        }
        LayerData& layer = layers[it->second];
        layer.box.Add(f.shape.box);
        layer.shapes.push_back(f.shape);
    }

    // Defaults; Settings.cpp and the hints from the project file replace them.
    for (size_t i = 0; i < layers.size(); ++i) {
        layers[i].choice.name = L"Layer " + std::to_wstring(i + 1);
        layers[i].choice.parent = L"Frame 1";
    }
    return true;
}

}  // namespace sx
