// sUIte Export module: geometry for bars that fill along their Pathing line.
//
// A bar's region (its closed shape) is cut into slices across the Pathing line,
// at equal steps of arc length. Each slice holds the part of the region whose
// nearest point on the line lies inside the slice's stretch of the line (the cut
// is square to the line, as the designer's preview draws it):
//   - inside a straight piece of the line, a cut is the line square to it;
//   - at a corner of the line, the cut is the corner's bisector, so the pieces
//     on either side of a corner meet without gaps or overlaps;
//   - before the first point and after the last point the slices reach out, so
//     the round or slanted ends of the region are covered too.
// Each slice is the region clipped by four half-planes (two cuts and two sides
// a little wider than the bar), so the clipping is plain Sutherland-Hodgman.
// The addon shows slices 1..k-1 fully and reveals slice k part-way.

#include "Model.h"

#include <algorithm>
#include <cmath>

namespace sx {

namespace {

double Dist(Pt a, Pt b) { return std::hypot(a.x - b.x, a.y - b.y); }

Pt Cubic(Pt p0, Pt p1, Pt p2, Pt p3, double t) {
    double u = 1 - t;
    double a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
    return {a * p0.x + b * p1.x + c * p2.x + d * p3.x, a * p0.y + b * p1.y + c * p2.y + d * p3.y};
}

void AddSegment(Poly& out, const Node& a, const Node& b) {
    bool straight = a.outX == a.x && a.outY == a.y && b.inX == b.x && b.inY == b.y;
    Pt p0{a.x, a.y}, p1{a.outX, a.outY}, p2{b.inX, b.inY}, p3{b.x, b.y};
    if (straight) {
        out.push_back(p3);
        return;
    }
    double len = Dist(p0, p1) + Dist(p1, p2) + Dist(p2, p3);
    int steps = std::max(4, std::min(64, static_cast<int>(std::ceil(len / 3.0))));
    for (int i = 1; i <= steps; ++i) out.push_back(Cubic(p0, p1, p2, p3, double(i) / steps));
}

double PointSegDist(Pt p, Pt a, Pt b) {
    double dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy;
    double t = l2 > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2 : 0;
    t = std::max(0.0, std::min(1.0, t));
    return Dist(p, {a.x + dx * t, a.y + dy * t});
}

void Simplify(const Poly& in, size_t i0, size_t i1, double tol, std::vector<bool>& keep) {
    if (i1 <= i0 + 1) return;
    double best = -1;
    size_t at = i0;
    for (size_t i = i0 + 1; i < i1; ++i) {
        double d = PointSegDist(in[i], in[i0], in[i1]);
        if (d > best) { best = d; at = i; }
    }
    if (best > tol) {
        keep[at] = true;
        Simplify(in, i0, at, tol, keep);
        Simplify(in, at, i1, tol, keep);
    }
}

struct Half {
    double nx, ny, c;   // keep nx*x + ny*y <= c
};

}  // namespace

Poly Flatten(const Shape& s, bool& closed) {
    Poly out;
    closed = s.closed;
    if (s.nodes.empty()) return out;
    out.push_back({s.nodes[0].x, s.nodes[0].y});
    for (size_t i = 1; i < s.nodes.size(); ++i) AddSegment(out, s.nodes[i - 1], s.nodes[i]);
    if (closed && s.nodes.size() > 2) {
        AddSegment(out, s.nodes.back(), s.nodes.front());
        if (out.size() > 1 && Dist(out.front(), out.back()) < 1e-9) out.pop_back();
    }
    return out;
}

double PolyArea(const Poly& p) {
    double a = 0;
    for (size_t i = 0, n = p.size(); i < n; ++i) {
        const Pt& u = p[i];
        const Pt& v = p[(i + 1) % n];
        a += u.x * v.y - v.x * u.y;
    }
    return a / 2;
}

Poly ClipHalfPlane(const Poly& p, double nx, double ny, double c, bool closed) {
    Poly out;
    size_t n = p.size();
    if (n == 0) return out;
    auto inside = [&](const Pt& q) { return nx * q.x + ny * q.y <= c; };
    auto cross = [&](const Pt& a, const Pt& b) {
        double da = nx * a.x + ny * a.y - c, db = nx * b.x + ny * b.y - c;
        double t = da / (da - db);
        return Pt{a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t};
    };
    size_t edges = closed ? n : n - 1;
    if (!closed && inside(p[0])) out.push_back(p[0]);
    for (size_t i = 0; i < edges; ++i) {
        const Pt& a = p[i];
        const Pt& b = p[(i + 1) % n];
        bool ia = inside(a), ib = inside(b);
        if (ia && ib) {
            out.push_back(b);
        } else if (ia && !ib) {
            out.push_back(cross(a, b));
        } else if (!ia && ib) {
            out.push_back(cross(a, b));
            out.push_back(b);
        }
    }
    return out;
}

bool SliceAlongPath(const std::vector<const Shape*>& regions, const Shape& pathShape, std::vector<Slice>& out,
                    double& length, std::wstring& note) {
    out.clear();
    length = 0;
    bool closedPath = false;
    Poly raw = Flatten(pathShape, closedPath);
    // Drop repeated points, then smooth away tiny wiggles (they only add slivers).
    Poly path;
    for (const Pt& p : raw) {
        if (path.empty() || Dist(path.back(), p) > 0.01) path.push_back(p);
    }
    if (path.size() < 2) {
        note = L"its Pathing line has fewer than 2 points";
        return false;
    }
    {
        std::vector<bool> keep(path.size(), false);
        keep.front() = keep.back() = true;
        Simplify(path, 0, path.size() - 1, 0.6, keep);
        Poly s;
        for (size_t i = 0; i < path.size(); ++i) {
            if (keep[i]) s.push_back(path[i]);
        }
        path.swap(s);
    }
    const size_t segs = path.size() - 1;
    std::vector<double> at(path.size(), 0.0);   // arc length at each point
    std::vector<Pt> dir(segs);
    for (size_t j = 0; j < segs; ++j) {
        double l = Dist(path[j], path[j + 1]);
        at[j + 1] = at[j] + l;
        dir[j] = {(path[j + 1].x - path[j].x) / l, (path[j + 1].y - path[j].y) / l};
    }
    length = at.back();
    if (length < 4) {
        note = L"its Pathing line is shorter than 4 pixels";
        return false;
    }

    std::vector<Poly> polys;
    double regionArea = 0;
    double width = 0;   // how far the region reaches from the line
    for (const Shape* s : regions) {
        bool closed = false;
        Poly p = Flatten(*s, closed);
        if (!closed || p.size() < 3) {
            polys.push_back(Poly());
            continue;
        }
        regionArea += std::fabs(PolyArea(p));
        for (const Pt& q : p) {
            double best = 1e18;
            for (size_t j = 0; j < segs; ++j) best = std::min(best, PointSegDist(q, path[j], path[j + 1]));
            width = std::max(width, best);
        }
        polys.push_back(std::move(p));
    }
    if (regionArea <= 0.5) {
        note = L"it has no closed region to fill";
        return false;
    }
    const double W = std::min(4000.0, width + 2.0);
    int n = static_cast<int>(std::lround(length / 10.0));
    n = length < 48 ? std::max(2, static_cast<int>(std::lround(length / 2.0))) : std::max(24, std::min(64, n));
    const double overlap = 0.75;   // each slice reaches a little into the next, so no seam shows
    const double eps = 1e-7;

    auto bisector = [&](size_t j) {   // corner at path[j], between segment j-1 and j
        Pt m{dir[j - 1].x + dir[j].x, dir[j - 1].y + dir[j].y};
        double l = std::hypot(m.x, m.y);
        if (l < 1e-6) return dir[j];
        return Pt{m.x / l, m.y / l};
    };

    double covered = 0;
    for (int i = 0; i < n; ++i) {
        double a = length * i / n, b = length * (i + 1) / n;
        Slice slice;
        Box box;
        for (size_t j = 0; j < segs; ++j) {
            if (at[j + 1] <= a + eps || at[j] >= b - eps) continue;
            double a2 = std::max(a, at[j]), b2 = std::min(b, at[j + 1]);
            const Pt d = dir[j];
            const Pt nn{-d.y, d.x};
            const Pt& p = path[j];
            double np = nn.x * p.x + nn.y * p.y;
            std::vector<Half> hs;
            hs.push_back({nn.x, nn.y, np + W});
            hs.push_back({-nn.x, -nn.y, -np + W});
            // start cut
            if (a2 <= at[j] + eps) {
                if (j == 0) {
                    hs.push_back({-d.x, -d.y, -(d.x * p.x + d.y * p.y) + W + 2});
                } else {
                    Pt m = bisector(j);
                    hs.push_back({-m.x, -m.y, -(m.x * p.x + m.y * p.y)});
                }
            } else {
                Pt q{p.x + d.x * (a2 - at[j]), p.y + d.y * (a2 - at[j])};
                hs.push_back({-d.x, -d.y, -(d.x * q.x + d.y * q.y)});
            }
            // end cut
            double grow = (b2 >= b - eps && i < n - 1) ? overlap : 0.0;
            if (b2 >= at[j + 1] - eps) {
                const Pt& e = path[j + 1];
                if (j + 1 == segs) {
                    hs.push_back({d.x, d.y, d.x * e.x + d.y * e.y + W + 2});
                } else {
                    Pt m = bisector(j + 1);
                    hs.push_back({m.x, m.y, m.x * e.x + m.y * e.y + grow});
                }
            } else {
                Pt q{p.x + d.x * (b2 - at[j]), p.y + d.y * (b2 - at[j])};
                hs.push_back({d.x, d.y, d.x * q.x + d.y * q.y + grow});
            }
            for (size_t r = 0; r < polys.size(); ++r) {
                if (polys[r].size() < 3) continue;
                Poly piece = polys[r];
                for (const Half& h : hs) {
                    piece = ClipHalfPlane(piece, h.nx, h.ny, h.c, true);
                    if (piece.size() < 3) break;
                }
                if (piece.size() < 3) continue;
                double area = std::fabs(PolyArea(piece));
                if (area < 0.01) continue;
                covered += area;
                for (const Pt& q : piece) box.Add(q.x, q.y);
                slice.pieces.push_back({r, std::move(piece)});
            }
        }
        if (slice.pieces.empty()) continue;
        slice.x0 = static_cast<int>(std::floor(box.x0)) - 1;
        slice.y0 = static_cast<int>(std::floor(box.y0)) - 1;
        slice.x1 = static_cast<int>(std::ceil(box.x1)) + 1;
        slice.y1 = static_cast<int>(std::ceil(box.y1)) + 1;
        // The way this slice fills: the line's direction at the middle of the slice.
        double mid = (a + b) / 2;
        size_t j = 0;
        while (j + 1 < segs && at[j + 1] < mid) ++j;
        const Pt d = dir[j];
        if (std::fabs(d.x) >= std::fabs(d.y)) slice.dir = d.x >= 0 ? L"RIGHT" : L"LEFT";
        else slice.dir = d.y >= 0 ? L"DOWN" : L"UP";   // design y grows downwards
        slice.f0 = double(i) / n;   // where on the line this slice sits (0..1)
        slice.f1 = double(i + 1) / n;
        out.push_back(std::move(slice));
    }
    if (out.empty()) {
        note = L"no part of its region lies along its Pathing line";
        return false;
    }
    if (covered < regionArea * 0.95) {
        note = L"its slices cover only " + std::to_wstring(static_cast<int>(covered / regionArea * 100)) +
               L"% of its region (is the Pathing line far outside the shape?)";
    }
    return true;
}

}  // namespace sx
