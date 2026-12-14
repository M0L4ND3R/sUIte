# Writes the Element menu catalogue: presets/elements/<Category>/<Sub-category>/<Entry>.suiDoc (format 6).
# Run from this folder:  python make_elements.py [../elements]
#
# Every file is a small design with one Parent, built the way a user would build it in the designer:
#   - one shape per layer; a closed path is a Region (filled), an open path is a Stroke;
#   - a bar is an Action Layer: its Region plus a Pathing line (an open Polyline from START, 0 %, to END, 100 %,
#     both on the outline). The designer bends the line through the middle of the Region when it loads the file;
#   - texts, portraits, elite icons, maps, action bars, auras and custom code are Visual Layers with a `role`;
#   - parametric shapes carry `shape.kind` (and `shape.points`, `shape.inner`, `shape.radius`), and their outline is
#     made by make_shape(), a line-for-line copy of MakeShape() in build/src/Props.cpp, so the Shape dropdown and the
#     Star points slider rebuild exactly the same outline.
# The Parent's `element.insert` says how the Element menu adds the file: `parent` (a new parent) or `layers`
# (its layers go into the selected parent). Keys and values: docs/props_v6.md. Ids: objects/data/*.txt.
# Digits and a space at the start of a folder or file name only set the menu order.
import math, os, re, shutil, struct, sys

# ------------------------------------------------------------------ colours (COLORREF = r | g<<8 | b<<16)
def rgb(h):
    h = h.lstrip("#"); r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16); return r | g << 8 | b << 16
def hexc(c): return "#%02X%02X%02X" % (c & 255, c >> 8 & 255, c >> 16 & 255)
def mix(a, b, t):
    ca = [a & 255, a >> 8 & 255, a >> 16 & 255]; cb = [b & 255, b >> 8 & 255, b >> 16 & 255]
    r, g, bl = [int(round(x + (y - x) * t)) for x, y in zip(ca, cb)]; return r | g << 8 | bl << 16
def lighter(c, t=0.35): return mix(c, rgb("#FFFFFF"), t)
def darker(c, t=0.45): return mix(c, rgb("#000000"), t)

INK = rgb("#090C10")            # outlines of bars
PANEL_TOP = rgb("#1E2631"); PANEL_BOT = rgb("#0B0F14"); PANEL_EDGE = rgb("#34414F")
ACCENT = rgb("#5FB0F0")         # the family's lit edge
STEEL_A = rgb("#8DA4BC"); STEEL_B = rgb("#2A3644")
GOLD = rgb("#E9C46A"); GOLD_D = rgb("#8A6420")
HEALTH = rgb("#3CCB55"); MANA = rgb("#3C7CF0"); RAGE = rgb("#D9423A"); ENERGY = rgb("#F2C230")
XP = rgb("#9B5DE5"); RESTED = rgb("#4C8DFF"); REP = rgb("#2DB892"); CAST = rgb("#F2A33A"); THREAT = rgb("#E5533D")
WHITE = rgb("#FFFFFF"); SUB = rgb("#A9BDD2"); LEVEL = rgb("#F6D57E"); DIM = rgb("#7F93A8")
TEXTBOX = rgb("#EBD796")        # the guide outline of a text box (only drawn while editing)
PATHLINE = rgb("#FFE240")

VISUAL, ACTION = 3, 4           # tree kinds: 1 Parent, 3 Visual Layer, 4 Action Layer
POLYLINE, BEZIER = 2, 6         # object types
STRAIGHT, PREV, NEXT, EXCL, NONEXCL = 0, 1, 2, 3, 4   # path point types (PREV = incoming handle only, NEXT = outgoing only)

# ------------------------------------------------------------------ MakeShape (copy of build/src/Props.cpp)
KK = 0.5522847498
def make_shape(kind, l, t, r, bt, star_points=5, star_inner=0.5, radius=8.0):
    """Returns nodes [(type, x, y, inx, iny, outx, outy)] exactly like MakeShape() in Props.cpp."""
    s = []
    def corner(p): s.append((STRAIGHT, p[0], p[1], p[0], p[1], p[0], p[1]))
    def smooth(p, i, o, typ=EXCL): s.append((typ, p[0], p[1], i[0], i[1], o[0], o[1]))
    def rounded_rect(l, t, r, bt, rad):
        rad = max(0.0, min(rad, min(r - l, bt - t) / 2))
        if rad < 0.01: corner((l, t)); corner((r, t)); corner((r, bt)); corner((l, bt)); return
        k = rad * KK
        def end(p, o): smooth(p, p, o, NEXT)
        def start(p, i): smooth(p, i, p, PREV)
        end((r - rad, t), (r - rad + k, t));   start((r, t + rad), (r, t + rad - k))
        end((r, bt - rad), (r, bt - rad + k)); start((r - rad, bt), (r - rad + k, bt))
        end((l + rad, bt), (l + rad - k, bt)); start((l, bt - rad), (l, bt - rad + k))
        end((l, t + rad), (l, t + rad - k));   start((l + rad, t), (l + rad - k, t))
    if r < l: l, r = r, l
    if bt < t: t, bt = bt, t
    w, h = max(1.0, r - l), max(1.0, bt - t); cx, cy = (l + r) / 2, (t + bt) / 2
    if kind in ("square", "circle") or kind.startswith("circlesquare"):
        side = min(w, h); l = cx - side / 2; r = cx + side / 2; t = cy - side / 2; bt = cy + side / 2
    if kind in ("rect", "square"): rounded_rect(l, t, r, bt, 0); return s
    if kind == "rounded": rounded_rect(l, t, r, bt, radius); return s
    if kind == "recle": rounded_rect(l, t, r, bt, min(r - l, bt - t) / 2); return s
    if kind in ("oval", "circle", "squircle"):
        rx, ry, x, y = (r - l) / 2, (bt - t) / 2, (l + r) / 2, (t + bt) / 2
        k = KK if kind != "squircle" else 0.92
        smooth((x, t), (x - rx * k, t), (x + rx * k, t))
        smooth((r, y), (r, y - ry * k), (r, y + ry * k))
        smooth((x, bt), (x + rx * k, bt), (x - rx * k, bt))
        smooth((l, y), (l, y + ry * k), (l, y - ry * k))
        return s
    if kind == "star":
        n = min(max(int(star_points), 3), 100); inner = min(max(star_inner, 0.1), 0.95)
        rx, ry, x, y = (r - l) / 2, (bt - t) / 2, (l + r) / 2, (t + bt) / 2
        for i in range(n * 2):
            a = -math.pi / 2 + i * math.pi / n; f = 1.0 if i % 2 == 0 else inner
            corner((x + math.cos(a) * rx * f, y + math.sin(a) * ry * f))
        return s
    if kind.startswith("circlesquare."):
        c = kind[13:]
        rad = (r - l) / 2; x = (l + r) / 2; y = (t + bt) / 2; k = rad * KK
        top, right, bottom, left = (x, t), (r, y), (x, bt), (l, y)
        def add(p, i, o, keep_in, keep_out):
            typ = EXCL if keep_in and keep_out else PREV if keep_in else NEXT if keep_out else STRAIGHT
            smooth(p, i if keep_in else p, o if keep_out else p, typ)
        ur, dr, dl, ul = c == "ur", c == "dr", c == "dl", c == "ul"
        add(top, (x - k, t), (x + k, t), not ul, not ur)
        if ur: corner((r, t))
        add(right, (r, y - k), (r, y + k), not ur, not dr)
        if dr: corner((r, bt))
        add(bottom, (x + k, bt), (x - k, bt), not dr, not dl)
        if dl: corner((l, bt))
        add(left, (l, y + k), (l, y - k), not dl, not ul)
        if ul: corner((l, t))
        return s
    rounded_rect(l, t, r, bt, 0); return s

# ------------------------------------------------------------------ free paths (what the Pen tool makes)
class Path:
    """A path of points with optional incoming/outgoing Bezier handles. arc() adds circle/ellipse arcs as cubic Beziers."""
    def __init__(self): self.n = []
    def _add(self, x, y, i=None, o=None):
        if self.n and abs(self.n[-1]["x"] - x) < 1e-6 and abs(self.n[-1]["y"] - y) < 1e-6:
            if i is not None: self.n[-1]["i"] = i
            if o is not None: self.n[-1]["o"] = o
            return self
        self.n.append(dict(x=x, y=y, i=i, o=o)); return self
    def pt(self, x, y): return self._add(x, y)
    def pts(self, *ps):
        for p in ps: self._add(p[0], p[1])
        return self
    def curve(self, c1, c2, p):
        self.n[-1]["o"] = c1; return self._add(p[0], p[1], i=c2)
    def arc(self, cx, cy, rx, ry, a0, a1):
        """Arc of the ellipse (cx, cy, rx, ry) from angle a0 to a1 in degrees (0 = right, 90 = down: growing angles turn clockwise on screen)."""
        n = max(1, int(math.ceil(abs(a1 - a0) / 90.0 - 1e-9))); step = (a1 - a0) / n
        k = 4.0 / 3.0 * math.tan(math.radians(step) / 4)
        for j in range(n):
            t0 = math.radians(a0 + j * step); t1 = math.radians(a0 + (j + 1) * step)
            p0 = (cx + rx * math.cos(t0), cy + ry * math.sin(t0)); p1 = (cx + rx * math.cos(t1), cy + ry * math.sin(t1))
            d0 = (-rx * math.sin(t0), ry * math.cos(t0)); d1 = (-rx * math.sin(t1), ry * math.cos(t1))
            self._add(*p0)
            self.n[-1]["o"] = (p0[0] + k * d0[0], p0[1] + k * d0[1])
            self._add(p1[0], p1[1], i=(p1[0] - k * d1[0], p1[1] - k * d1[1]))
        return self
    def nodes(self, closed=True):
        n = [dict(d) for d in self.n]
        if closed and len(n) > 1 and abs(n[0]["x"] - n[-1]["x"]) < 1e-6 and abs(n[0]["y"] - n[-1]["y"]) < 1e-6:
            if n[-1]["i"] is not None: n[0]["i"] = n[-1]["i"]
            n.pop()
        out = []
        for d in n:
            x, y, i, o = d["x"], d["y"], d["i"], d["o"]
            if i is not None and o is not None:
                ax, ay, bx, by = x - i[0], y - i[1], o[0] - x, o[1] - y
                la, lb = math.hypot(ax, ay), math.hypot(bx, by)
                smooth = la > 1e-9 and lb > 1e-9 and abs(ax * by - ay * bx) / (la * lb) < 1e-3 and ax * bx + ay * by > 0
                typ = EXCL if smooth else NONEXCL
            elif i is not None: typ = PREV
            elif o is not None: typ = NEXT
            else: typ = STRAIGHT
            i = i or (x, y); o = o or (x, y)
            out.append((typ, x, y, i[0], i[1], o[0], o[1]))
        return out

def poly(*ps): return Path().pts(*ps).nodes()
def arc_point(cx, cy, r, a): return (cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a)))

def arc_band(cx, cy, r_in, r_out, a0, a1, cap0="flat", cap1="flat", tip=None):
    """A bent bar: the ring between r_in and r_out from angle a0 to a1 (a1 > a0 turns clockwise).
    Caps: flat (cut along the radius), point (tapers to a tip), round. Returns (nodes, start, end) for the Pathing line."""
    rm = (r_in + r_out) / 2; hw = (r_out - r_in) / 2
    tip = hw * 1.6 if tip is None else tip
    p = Path(); p.arc(cx, cy, r_out, r_out, a0, a1)
    sgn = 1 if a1 > a0 else -1
    def cap(a, kind, outward):
        # the end cap (outward = +1) goes from the outer to the inner edge, the start cap (-1) from the inner to the outer edge
        if kind == "point":
            p.pt(*arc_point(cx, cy, rm, a + sgn * outward * math.degrees(tip / rm)))
        elif kind == "round":
            c = arc_point(cx, cy, rm, a); s0 = a if outward > 0 else a + 180
            p.arc(c[0], c[1], hw, hw, s0, s0 + 180 * sgn)
    cap(a1, cap1, 1)
    p.arc(cx, cy, r_in, r_in, a1, a0)
    cap(a0, cap0, -1)
    nodes = p.nodes()
    def endpoint(a, kind, outward):
        if kind == "point": return arc_point(cx, cy, rm, a + sgn * outward * math.degrees(tip / rm))
        if kind == "round": return arc_point(cx, cy, rm + 0, a + sgn * outward * math.degrees(hw / rm))
        return arc_point(cx, cy, rm, a)
    return nodes, endpoint(a0, cap0, -1), endpoint(a1, cap1, 1)

# ------------------------------------------------------------------ transforms
def map_nodes(nodes, f):
    out = []
    for t, x, y, ix, iy, ox, oy in nodes:
        a, b, c = f(x, y), f(ix, iy), f(ox, oy); out.append((t, a[0], a[1], b[0], b[1], c[0], c[1]))
    return out
MIRROR_KIND = {"circlesquare.dr": "circlesquare.dl", "circlesquare.dl": "circlesquare.dr", "circlesquare.ur": "circlesquare.ul", "circlesquare.ul": "circlesquare.ur"}
def transform_layers(layers, f, mirror=False, size=1.0):
    """Moves/scales/mirrors layers. Parametric shapes are made again with make_shape() in their new box (a mirrored
    circle-square DR becomes a DL), so they stay exactly what the designer would make."""
    out = []
    for L in layers:
        L = dict(L); L["props"] = dict(L["props"]); o = dict(L["obj"])
        o["nodes"] = map_nodes(o["nodes"], f)
        if o.get("grad"):
            st, a, b, stops = o["grad"]; o["grad"] = (st, f(*a), f(*b), stops)
        L["obj"] = o
        if L.get("line"): L["line"] = [f(*p) for p in L["line"]]
        P = L["props"]
        if mirror and P.get("role") == "text":
            al = P.get("text.align", "CENTER")
            P["text.align"] = {"LEFT": "RIGHT", "RIGHT": "LEFT"}.get(al, al)
        if "shape.kind" in P:
            kind = P["shape.kind"]
            if mirror: kind = MIRROR_KIND.get(kind, kind); P["shape.kind"] = kind
            if "shape.radius" in P: P["shape.radius"] = num(float(P["shape.radius"]) * size)
            xs = [n[1] for n in o["nodes"]]; ys = [n[2] for n in o["nodes"]]
            o["nodes"] = make_shape(kind, min(xs), min(ys), max(xs), max(ys), int(P.get("shape.points", 5)), float(P.get("shape.inner", 0.5)), float(P.get("shape.radius", 8)))
        out.append(L)
    return out
def moved(layers, dx, dy): return transform_layers(layers, lambda x, y: (x + dx, y + dy))
def scaled(layers, s, ox=0.0, oy=0.0):
    out = transform_layers(layers, lambda x, y: (ox + (x - ox) * s, oy + (y - oy) * s), size=s)
    for L in out:
        if "text.size" in L["props"]: L["props"]["text.size"] = num(max(9.0, round(float(L["props"]["text.size"]) * s)))
        if L["props"].get("role") != "text": L["obj"]["width"] = round(L["obj"]["width"] * max(0.75, s), 2)
    return out
def mirrored(layers, axis_x): return transform_layers(layers, lambda x, y: (2 * axis_x - x, y), mirror=True)
def bounds(layers):
    xs = [n[1] for L in layers for n in L["obj"]["nodes"]]; ys = [n[2] for L in layers for n in L["obj"]["nodes"]]
    return min(xs), min(ys), max(xs), max(ys)
def retarget(layers, old, new):
    """Swaps the unit in every id: uf.player.health -> uf.target.health, portrait.unit player -> target."""
    out = []
    for L in layers:
        L = dict(L); P = {}
        for k, v in L["props"].items():
            if k in ("text.value", "text.source", "bar.source"): v = v.replace("uf.%s." % old, "uf.%s." % new)
            if k in ("portrait.unit", "elite.unit", "casticon.unit") and v == old: v = new
            P[k] = v
        L["props"] = P; out.append(L)
    return out

def num(v):
    s = ("%.3f" % v).rstrip("0").rstrip("."); return s if s not in ("-0", "") else "0"

# ------------------------------------------------------------------ layers
def grad_v(top, bottom, y0, y1, x=0.0, o0=1.0, o1=1.0, mid=None):
    stops = [(0.0, top, o0)] + ([mid] if mid else []) + [(1.0, bottom, o1)]
    return (1, (x, y0), (x, y1), stops)
def grad_h(left, right, x0, x1, y=0.0, o0=1.0, o1=1.0): return (1, (x0, y), (x1, y), [(0.0, left, o0), (1.0, right, o1)])

def shape(name, nodes, fill, stroke=None, width=1.5, kind=VISUAL, props=None, grad=None, closed=True, filled=None, cap=0):
    return dict(name=name, kind=kind, props=dict(props or {}), line=None,
                obj=dict(type=BEZIER, closed=1 if closed else 0, filled=(1 if closed else 0) if filled is None else filled,
                         fill=fill, stroke=darker(fill) if stroke is None else stroke, width=width, nodes=nodes, grad=grad, cap=cap))
def stroke(name, nodes, color, width=2.0, cap=0, props=None):
    """An open path (a Stroke): drawn as a line only."""
    return shape(name, nodes, color, color, width, props=props, closed=False, filled=0, cap=cap)
def param(name, kind, l, t, r, b, fill, stroke_c=None, width=1.5, props=None, grad=None, points=5, inner=0.5, radius=8.0, lkind=VISUAL):
    P = {"shape.kind": kind}
    if kind == "star": P["shape.points"] = str(points); P["shape.inner"] = num(inner)
    if kind == "rounded": P["shape.radius"] = num(radius)
    P.update(props or {})
    return shape(name, make_shape(kind, l, t, r, b, points, inner, radius), fill, stroke_c, width, kind=lkind, props=P, grad=grad)

def bar(name, nodes, start, end, source, color, stroke_c=INK, width=1.5, grad="auto", props=None, preview=None):
    """An Action Layer: the bar's Region plus its Pathing line (START = 0 %, END = 100 %, both on the outline)."""
    P = {"bar.source": source}
    if preview is not None: P["bar.preview"] = num(preview)
    P.update(props or {})
    if grad == "auto":
        ys = [n[2] for n in nodes]; y0, y1 = min(ys), max(ys)
        grad = grad_v(lighter(color, 0.30), darker(color, 0.30), y0, y1, mid=(0.45, color, 1.0)) if y1 - y0 < 60 else None
    L = shape(name, nodes, color, stroke_c, width, kind=ACTION, props=P, grad=grad)
    L["line"] = [start, end]
    return L

def text(name, x0, y0, x1, y1, value, size=14, align="CENTER", color=WHITE, source=None, outline="OUTLINE"):
    """A text: role=text; the Region is the text box (unfilled, a thin guide line shown only while editing)."""
    if source is None:
        toks = [v.split("}")[0] for v in value.split("{")[1:]]
        source = toks[-1] if toks else "text"
    P = {"role": "text", "text.value": value, "text.source": source, "text.size": num(size), "text.align": align, "text.color": hexc(color)}
    if outline != "OUTLINE": P["text.outline"] = outline
    L = shape(name, poly((x0, y0), (x1, y0), (x1, y1), (x0, y1)), rgb("#12161C"), TEXTBOX, 1.0, props=P)
    L["obj"]["filled"] = 0
    return L

def rect(x0, y0, x1, y1): return poly((x0, y0), (x1, y0), (x1, y1), (x0, y1))
def panel_grad(y0, y1, o=0.94): return grad_v(PANEL_TOP, PANEL_BOT, y0, y1, o0=o, o1=o)

# ------------------------------------------------------------------ file writer (format 6, see build/src/Document.cpp Save/Load)
def s16(t): return struct.pack("<I", len(t)) + t.encode("utf-16-le")
def build_doc(parent_name, parent_type, parent_props, layers):
    return build_multi_doc([(parent_name, parent_type, parent_props, layers)])
def build_multi_doc(parents):
    """Several parents in one file: [(name, type, props, layers)]. The parents get the tree ids 1..N in this order
    (so a Settings Window can name them in settings.links before the file is written); each parent's layers follow it."""
    nid = [len(parents)]
    def new():
        nid[0] += 1; return nid[0]
    objs = []; tree = []
    for k, (parent_name, parent_type, parent_props, layers) in enumerate(parents):
        pid = k + 1
        tree.append(struct.pack("<QQIBB", pid, 0, 1, 1, 0) + s16(parent_name) + s16(parent_type) + props_blob(parent_props))
        for L in layers:
            lid = new()
            tree.append(struct.pack("<QQIBB", lid, pid, L["kind"], 1, 0) + s16(L["name"]) +
                        s16("Action Layer" if L["kind"] == ACTION else "Visual Layer") + props_blob(L["props"]))
            objs.append(obj_blob(new(), pid, lid, L["obj"]))
            if L.get("line"):
                line = dict(type=POLYLINE, closed=0, filled=0, fill=PATHLINE, stroke=PATHLINE, width=2.0, grad=None, cap=0,
                            nodes=[(STRAIGHT, x, y, x, y, x, y) for x, y in L["line"]])
                objs.append(obj_blob(new(), pid, lid, line))
    return b"SUITEDOC" + struct.pack("<II", 6, len(objs)) + b"".join(objs) + struct.pack("<I", len(tree)) + b"".join(tree)
def props_blob(P): return struct.pack("<I", len(P)) + b"".join(s16(k) + s16(str(v)) for k, v in P.items())
def obj_blob(oid, pid, lid, o):
    nodes = o["nodes"]
    b = struct.pack("<QIII", oid, o["type"], o["stroke"], o["fill"]) + bytes([o["filled"], 1, 0]) + struct.pack("<d", o["width"])
    b += struct.pack("<iQQI", 0, pid, lid, len(nodes)) + b"".join(struct.pack("<dd", n[1], n[2]) for n in nodes)
    b += struct.pack("<I", 0) + bytes([o["closed"]]) + struct.pack("<I", len(nodes))
    b += b"".join(struct.pack("<Idddd", n[0], n[3], n[4], n[5], n[6]) for n in nodes)
    g = o.get("grad")
    if g:
        style, a, c, stops = g
        b += struct.pack("<Idddd", style, a[0], a[1], c[0], c[1]) + struct.pack("<I", len(stops))
        b += b"".join(struct.pack("<dId", off, col, op) for off, col, op in stops)
    else:
        b += struct.pack("<Idddd", 0, 0, 0, 0, 0) + struct.pack("<I", 0)
    return b + struct.pack("<I", o.get("cap", 0))

# ================================================================== the unit frame family
# All frames share: a dark backdrop with a lit top edge, a steel portrait ring, skewed/curved bars with an ink outline,
# white names, blue-grey guild lines and a gold level. Target frames are the player frames mirrored.
def tok(unit, what): return "{uf.%s.%s}" % (unit, what)
def health_texts(unit):
    """The frames' health texts: "current / max" and the percent (incoming heal and shields are drawn on the bar)."""
    return tok(unit, "health.current") + " / " + tok(unit, "health.max"), tok(unit, "health.percent")
def health_heal_text(unit):
    return tok(unit, "health.current") + " " + tok(unit, "heal") + " " + tok(unit, "absorb") + " / " + tok(unit, "health.max")

def portrait(name, kind, l, t, r, b, unit, ring=True, ring_w=5.0):
    """A portrait (role=portrait) with a steel ring behind it (a slightly larger copy of the same shape)."""
    L = []
    if ring:
        L.append(param(name + " Ring", kind, l - ring_w, t - ring_w, r + ring_w, b + ring_w, STEEL_B, INK, 1.5,
                       grad=grad_v(STEEL_A, STEEL_B, t - ring_w, b + ring_w, mid=(0.5, mix(STEEL_A, STEEL_B, 0.6), 1.0))))
    L.append(param(name, kind, l, t, r, b, rgb("#2A2438"), INK, 1.5, props={"role": "portrait", "portrait.unit": unit}))
    return L

def elite_crest(name, cx, cy, s, unit, color=GOLD, edge=GOLD_D, kind="elite"):
    """The elite/rare/boss emblem (role=elite): a winged crest. s = half width."""
    p = Path()
    # left wing (three feathers), top spike, right wing, pointed bottom
    p.pt(cx, cy - s * 0.95)
    p.pt(cx + s * 0.22, cy - s * 0.45)
    p.curve((cx + s * 0.55, cy - s * 0.75), (cx + s * 0.85, cy - s * 0.85), (cx + s * 1.0, cy - s * 0.95))
    p.curve((cx + s * 0.95, cy - s * 0.55), (cx + s * 0.85, cy - s * 0.25), (cx + s * 0.62, cy - s * 0.12))
    p.pt(cx + s * 0.80, cy + s * 0.05)
    p.curve((cx + s * 0.70, cy + s * 0.25), (cx + s * 0.55, cy + s * 0.35), (cx + s * 0.38, cy + s * 0.38))
    p.pt(cx + s * 0.42, cy + s * 0.55)
    p.pt(cx, cy + s * 0.95)
    p.pt(cx - s * 0.42, cy + s * 0.55)
    p.pt(cx - s * 0.38, cy + s * 0.38)
    p.curve((cx - s * 0.55, cy + s * 0.35), (cx - s * 0.70, cy + s * 0.25), (cx - s * 0.80, cy + s * 0.05))
    p.pt(cx - s * 0.62, cy - s * 0.12)
    p.curve((cx - s * 0.85, cy - s * 0.25), (cx - s * 0.95, cy - s * 0.55), (cx - s * 1.0, cy - s * 0.95))
    p.curve((cx - s * 0.85, cy - s * 0.85), (cx - s * 0.55, cy - s * 0.75), (cx - s * 0.22, cy - s * 0.45))
    p.pt(cx, cy - s * 0.95)
    return shape(name, p.nodes(), color, edge, 1.5, props={"role": "elite", "elite.unit": unit},
                 grad=grad_v(lighter(color, 0.45), darker(color, 0.25), cy - s, cy + s))

def badge_hex(name, cx, cy, w, h, fill=rgb("#141A22"), edge=GOLD):
    """A flat hexagon badge (for the level)."""
    a = h / 2
    return shape(name, poly((cx - w / 2 + a * 0.6, cy - a), (cx + w / 2 - a * 0.6, cy - a), (cx + w / 2, cy), (cx + w / 2 - a * 0.6, cy + a),
                            (cx - w / 2 + a * 0.6, cy + a), (cx - w / 2, cy)), fill, edge, 1.5,
                 grad=grad_v(rgb("#2A3442"), rgb("#0E1218"), cy - a, cy + a))

HP_PROPS = {"bar.heal": "1", "bar.absorb": "1", "bar.bg": "1"}
CAST_PROPS = {"bar.lag": "1", "bar.spark": "1", "bar.bg": "1"}
XP_PROPS = {"bar.rested": "1", "bar.bg": "1", "bar.segments": "10"}   # sUIte 0.6: XP segments on (10) by default
POWER_PROPS = {"bar.bg": "1"}
RES_TXT = rgb("#CFE0FF"); XP_TXT = rgb("#E9DBFF")
def cast_icon(name, nodes, unit, props=None):
    """The icon of the spell being cast (role=casticon), clipped to the region; hidden when the unit isn't casting."""
    P = {"role": "casticon", "casticon.unit": unit}; P.update(props or {})
    return shape(name, nodes, rgb("#3A3020"), INK, 1.5, props=P, grad=None)
def power_texts(unit): return tok(unit, "power.current") + " / " + tok(unit, "power.max"), tok(unit, "power.percent")
def xp_text():
    """sUIte 0.6: the XP numbers, %, rested number and rested % in one text ("27.4K / 100K (27.4%)  Rested 15K (15%)")."""
    return tok("player", "xp.full")
XP_FULL_SAMPLE = "27.4K / 100K (27.4%)  Rested 15K (15%)"   # the preview of {uf.player.xp.full} (text fit checks)
COLOR_AUTO = re.compile(r"^uf\.[a-z0-9]+\.(health|power)$")
def color_auto(layers):
    """sUIte 0.6: health bars fade green -> yellow -> red and resource bars take the power type's colour in game
    (bar.color auto, exported as colorMode = "auto"). Set on every uf.*.health and uf.*.power bar."""
    for L in layers:
        if COLOR_AUTO.match(L["props"].get("bar.source", "")): L["props"]["bar.color"] = "auto"
    return layers

def blade_frame(unit="player", elite=False, full=False, xp=False):
    """Player Frame - Blade: a circle-square portrait, a health blade that steps up halfway and ends in a chevron,
    a parallel resource blade, a hexagon level badge on the tip, all on a backdrop that hugs the portrait and sweeps
    back under the bars in one long curve. full=True adds the cast row (a chevron plate with the spell icon, a
    Quartz-style cast bar with lag and spark, spell name and time) and the resource %; xp=True adds the XP blade."""
    if full: return blade_full(unit, elite, xp)
    L = []
    # backdrop: flat top with a lit edge, a chamfered right shoulder, a long curved underside, round around the portrait
    bd = Path().pt(58, 0).pt(458, 0).pt(498, 40).pt(498, 80)
    bd.curve((498, 104), (420, 117), (310, 121)).curve((200, 125), (120, 124), (58, 116)).arc(58, 58, 58, 58, 90, 270)
    L.append(shape("Backdrop", bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(0, 125)))
    L.append(stroke("Backdrop Edge", Path().pt(126, 0).pt(458, 0).pt(498, 40).nodes(closed=False), ACCENT, 2.0, cap=1))
    L += portrait("Portrait", "circlesquare.dr", 12, 12, 104, 104, unit)
    # health: lower part, a step up, upper part, chevron tip. Resource: the same blade, thinner, just below.
    hp = poly((136, 62), (208, 62), (238, 44), (422, 44), (438, 58), (422, 72), (238, 72), (208, 90), (122, 90))
    L.append(bar("Health Bar", hp, (129, 76), (438, 58), "uf.%s.health" % unit, HEALTH))
    rp = poly((119.5, 95), (208, 95), (238, 77), (396, 77), (406, 83.5), (396, 90), (238, 90), (208, 108), (113, 108))
    L.append(bar("Resource Bar", rp, (116.25, 101.5), (406, 83.5), "uf.%s.power" % unit, MANA))
    L.append(badge_hex("Level Badge", 464, 58, 44, 28))
    num_t, pct_t = health_texts(unit)
    L.append(text("Name Text", 122, 6, 380, 26, tok(unit, "name"), 16, "LEFT"))
    L.append(text("Guild Text", 122, 25, 320, 39, tok(unit, "guild"), 11, "LEFT", SUB))
    L.append(text("Level Text", 444, 46, 484, 70, tok(unit, "level"), 14, "CENTER", LEVEL))
    L.append(text("Health Text", 244, 46, 414, 70, num_t, 13, "RIGHT"))
    L.append(text("Health Percent", 134, 64, 206, 88, pct_t, 14, "CENTER"))
    L.append(text("Resource Text", 240, 92, 396, 108, tok(unit, "power.full"), 11, "RIGHT", rgb("#CFE0FF")))
    if elite: L.append(elite_crest("Elite Icon", 24, 16, 15, unit))
    return L

def radial(color, cx, cy, r_in, r_out):
    """A radial gradient for bent bars: light along the inner edge, dark along the outer edge."""
    a = r_in / r_out
    return (2, (cx, cy), (cx + r_out, cy + r_out), [(0.0, lighter(color, 0.3), 1.0), (a, lighter(color, 0.3), 1.0), (min(1.0, a + (1 - a) * 0.5), color, 1.0), (1.0, darker(color, 0.3), 1.0)])
def radial_rev(color, cx, cy, r_in, r_out):
    a = r_in / r_out
    return (2, (cx, cy), (cx + r_out, cy + r_out), [(0.0, darker(color, 0.3), 1.0), (a, darker(color, 0.3), 1.0), (min(1.0, a + (1 - a) * 0.5), color, 1.0), (1.0, lighter(color, 0.3), 1.0)])

def arc_frame(unit="player", elite=False):
    """Player Frame - Arc: a round portrait wrapped in a resource ring (an RPM-style gauge that fills from the bottom,
    round the back, to the top), a health swoosh that arches out of the ring and tapers to a point, a round level
    badge in the ring's gap, on a comet-shaped backdrop."""
    L = []
    cx, cy = 70, 70
    bd = Path().arc(cx, cy, 76, 76, 80, 270)   # round the back of the portrait, clockwise
    bd.curve((210, -6), (440, 16), (566, 64))
    b0 = arc_point(cx, cy, 76, 80)
    bd.curve((470, 114), (b0[0] + 0.985 * 90, b0[1] - 0.174 * 90), b0)
    L.append(shape("Backdrop", bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(-6, 146)))
    L.append(stroke("Backdrop Edge", Path().arc(cx, cy, 76, 76, 190, 270).curve((210, -6), (440, 16), (566, 64)).nodes(closed=False), ACCENT, 2.0, cap=1))
    # resource ring round the portrait
    n, s, e = arc_band(cx, cy, 55, 66, 100, 330, "round", "round")
    L.append(bar("Resource Ring", n, s, e, "uf.%s.power" % unit, MANA, grad=radial(MANA, cx, cy, 55, 66)))
    L += portrait("Portrait", "circle", cx - 44, cy - 44, cx + 44, cy + 44, unit, ring_w=5)
    # health swoosh: a slice of a big circle, flat start, pointed end
    C = (330, 960); r0, r1 = 886, 916
    def ang(x): return 270 + math.degrees(math.asin((x - C[0]) / ((r0 + r1) / 2)))
    n, s, e = arc_band(C[0], C[1], r0, r1, ang(146), ang(500), "flat", "point", tip=26)
    L.append(bar("Health Bar", n, s, e, "uf.%s.health" % unit, HEALTH, grad=radial_rev(HEALTH, C[0], C[1], r0, r1)))
    # level badge in the ring's gap
    bx, by = arc_point(cx, cy, 61, 50)
    L.append(param("Level Badge", "circle", bx - 15, by - 15, bx + 15, by + 15, rgb("#141A22"), GOLD, 1.5,
                   grad=grad_v(rgb("#2A3442"), rgb("#0E1218"), by - 15, by + 15)))
    num_t, pct_t = health_texts(unit)
    L.append(text("Name Text", 150, 4, 420, 24, tok(unit, "name"), 16, "LEFT"))
    L.append(text("Guild Text", 150, 23, 360, 37, tok(unit, "guild"), 11, "LEFT", SUB))
    L.append(text("Level Text", bx - 15, by - 11, bx + 15, by + 11, tok(unit, "level"), 13, "CENTER", LEVEL))
    L.append(text("Health Text", 250, 46, 488, 68, num_t, 13, "RIGHT"))
    L.append(text("Health Percent", 150, 54, 230, 76, pct_t, 14, "CENTER"))
    L.append(text("Resource Text", 150, 90, 360, 106, tok(unit, "power.full"), 11, "LEFT", rgb("#CFE0FF")))
    if elite: L.append(elite_crest("Elite Icon", cx - 52, cy - 52, 15, unit))
    return L

def find(layers, name): return next(L for L in layers if L["name"] == name)

def blade_full(unit="player", elite=False, xp=False):
    L = blade_frame(unit, elite)
    find(L, "Health Bar")["props"].update(HP_PROPS)
    find(L, "Resource Bar")["props"].update(POWER_PROPS)
    rt, rp = power_texts(unit)
    T = find(L, "Resource Text"); T["props"]["text.value"] = rt; T["props"]["text.source"] = "uf.%s.power.current" % unit
    T["obj"]["nodes"] = rect(244, 92, 400, 110)
    L.append(text("Resource Percent", 124, 95, 204, 108, rp, 10, "CENTER", RES_TXT))
    # cast row: a chevron-ended plate tucked under the backdrop, the spell icon in a steel frame, the cast blade
    y0 = 132
    cp = Path().pt(58, y0).pt(452, y0).pt(472, y0 + 18).pt(452, y0 + 36).pt(58, y0 + 36).pt(38, y0 + 18)
    L.append(shape("Cast Plate", cp.nodes(), PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(y0, y0 + 36)))
    L.append(stroke("Cast Plate Edge", Path().pt(38, y0 + 18).pt(58, y0).pt(300, y0).nodes(closed=False), ACCENT, 1.5, cap=1))
    L.append(param("Cast Icon Frame", "square", 60, y0 + 2, 92, y0 + 34, STEEL_B, INK, 1.2, grad=grad_v(STEEL_A, STEEL_B, y0 + 2, y0 + 34)))
    L.append(cast_icon("Cast Icon", rect(63, y0 + 5, 89, y0 + 31), unit))
    cb = poly((98, y0 + 6), (440, y0 + 6), (452, y0 + 18), (440, y0 + 30), (98, y0 + 30))
    L.append(bar("Cast Bar", cb, (98, y0 + 18), (452, y0 + 18), "uf.%s.cast" % unit, CAST, props=CAST_PROPS))
    L.append(text("Cast Name Text", 106, y0 + 7, 360, y0 + 29, tok(unit, "cast"), 12, "LEFT"))
    L.append(text("Cast Time Text", 360, y0 + 7, 434, y0 + 29, tok(unit, "cast.time"), 12, "RIGHT"))
    if xp:
        y1 = y0 + 42
        L.append(shape("XP Plate", poly((44, y1), (478, y1), (466, y1 + 20), (32, y1 + 20)), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y1, y1 + 20)))
        xb = poly((50, y1 + 3), (470, y1 + 3), (461, y1 + 17), (41, y1 + 17))
        L.append(bar("XP Bar", xb, (45.5, y1 + 10), (465.5, y1 + 10), "uf.player.xp", XP, props=XP_PROPS))
        L.append(text("XP Text", 50, y1 + 2, 462, y1 + 18, xp_text(), 10, "CENTER", XP_TXT))
    return L

def arc_full(unit="player", elite=False, xp=False):
    """Arc with everything: the comet backdrop grows a second sweep underneath that carries a bent cast bar
    (concentric with the health swoosh), the spell icon in a round socket, resource numbers and, for the player,
    a thin XP ring wrapped round the outside of the resource ring."""
    L = arc_frame(unit, elite)
    cx, cy = 70, 70
    # a bigger backdrop: the same comet, with a fuller belly for the cast sweep
    bd = Path().arc(cx, cy, 78, 78, 80, 270)
    bd.curve((210, -8), (440, 14), (572, 62))
    b0 = arc_point(cx, cy, 78, 80)
    bd.curve((520, 150), (230, 176), b0)
    B = find(L, "Backdrop"); B["obj"]["nodes"] = bd.nodes(); B["obj"]["grad"] = panel_grad(-8, 160)
    find(L, "Health Bar")["props"].update(HP_PROPS)
    find(L, "Resource Ring")["props"].update(POWER_PROPS)
    # cast sweep: concentric with the health swoosh, flat start, pointed end
    C = (330, 960); r0, r1 = 852, 872
    def ang(x): return 270 + math.degrees(math.asin((x - C[0]) / ((r0 + r1) / 2)))
    n, s, e = arc_band(C[0], C[1], r0, r1, ang(178), ang(486), "flat", "point", tip=20)
    i = [k for k, X in enumerate(L) if X["name"] == "Health Bar"][0] + 1
    sock = arc_point(C[0], C[1], (r0 + r1) / 2, ang(158))
    extra = [param("Cast Icon Socket", "circle", sock[0] - 17, sock[1] - 17, sock[0] + 17, sock[1] + 17, STEEL_B, INK, 1.2,
                   grad=grad_v(STEEL_A, STEEL_B, sock[1] - 17, sock[1] + 17)),
             param("Cast Icon", "circle", sock[0] - 13, sock[1] - 13, sock[0] + 13, sock[1] + 13, rgb("#3A3020"), INK, 1.2,
                   props={"role": "casticon", "casticon.unit": unit}),
             bar("Cast Bar", n, s, e, "uf.%s.cast" % unit, CAST, grad=radial_rev(CAST, C[0], C[1], r0, r1), props=CAST_PROPS)]
    L[i:i] = extra
    rt, rp = power_texts(unit)
    T = find(L, "Resource Text"); T["props"]["text.value"] = rt; T["props"]["text.source"] = "uf.%s.power.current" % unit
    T["obj"]["nodes"] = rect(196, 122, 272, 138); T["props"]["text.size"] = "11"
    L.append(text("Resource Percent", 274, 122, 330, 138, rp, 11, "LEFT", RES_TXT))
    L.append(text("Cast Name Text", 200, 93, 380, 113, tok(unit, "cast"), 12, "LEFT"))
    L.append(text("Cast Time Text", 372, 91, 440, 111, tok(unit, "cast.time"), 12, "RIGHT"))
    if xp:
        n, s, e = arc_band(cx, cy, 69, 75, 100, 330, "round", "round")
        j = [k for k, X in enumerate(L) if X["name"] == "Resource Ring"][0]
        L.insert(j, bar("XP Ring", n, s, e, "uf.player.xp", XP, grad=radial(XP, cx, cy, 69, 75), props=XP_PROPS))
        L.append(text("XP Text", 196, 138, 470, 152, xp_text(), 10, "LEFT", XP_TXT))
    return L

# ---------------------------------------------------------------- Skewed: slanted plates, layered like a classic frame
SK = 0.32
def skewed_frame(unit="player", elite=False, mode="full", xp=False):
    """Player Frame - Skewed: a modern take on the classic frame. Everything leans forward on one slant: a slanted
    portrait window, a name tab with a gold level tag, a heavy health blade, a resource blade, a cast row with its
    spell icon and an XP strip, stacked on layered plates (a dark back plate, a lighter mid plate under the bars,
    a gold fin and lit edges). mode: full (player/target), medium (focus: no guild, no XP), small (ToT, pet, party)."""
    small = mode == "small"; cast = mode != "small"
    Y0 = 164 if xp else 136 if cast else 70
    def S(x, y): return (x + (Y0 - y) * SK, y)
    def sp(*pts): return poly(*[S(*p) for p in pts])
    def sr(x0, y0, x1, y1): return sp((x0, y0), (x1, y0), (x1, y1), (x0, y1))
    def st(name, x0, y0, x1, y1, value, size, align="LEFT", color=WHITE, outline="OUTLINE"):
        d = (Y0 - (y0 + y1) / 2) * SK; return text(name, x0 + d, y0, x1 + d, y1, value, size, align, color, outline=outline)
    def sline(*pts): return Path().pts(*[S(*p) for p in pts]).nodes(closed=False)
    def sbar(name, x0, y0, x1, y1, source, color, props):
        ym = (y0 + y1) / 2
        return bar(name, sr(x0, y0, x1, y1), S(x0, ym), S(x1, ym), source, color, props=props)
    GOLDC = rgb("#E2B04A")
    L = []
    bot = Y0 + 6
    right = 300 if small else 500
    L.append(shape("Back Plate", sp((-14, -8), (right - 30, -8), (right, 22), (right, bot), (6, bot), (-14, bot - 20)), PANEL_BOT, PANEL_EDGE, 1.5,
                   grad=panel_grad(-8, bot)))
    L.append(stroke("Back Plate Edge", sline((60, -8), (right - 30, -8), (right, 22)), GOLDC, 2.0, cap=1))
    L.append(shape("Gold Fin", sr(-30, 6, -20, 96 if not small else 70), GOLDC, GOLD_D, 1.2, grad=grad_v(lighter(GOLDC, 0.3), GOLD_D, 6, 96)))
    ph = 70 if small else 100
    L.append(shape("Portrait Frame", sr(-4, -2, 100 if not small else 74, ph + 2), STEEL_B, INK, 1.5, grad=grad_v(STEEL_A, STEEL_B, -2, ph + 2)))
    pw = 96 if not small else 70
    L.append(shape("Portrait", sr(2, 4, pw, ph - 4), rgb("#2A2438"), INK, 1.2, props={"role": "portrait", "portrait.unit": unit}))
    bx = (pw + 12)
    if small:
        L.append(shape("Name Tab", sr(bx, 0, right - 20, 20), rgb("#1B2531"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#2C3A4A"), rgb("#141B24"), 0, 20)))
        L.append(st("Name Text", bx + 8, 1, right - 70, 19, tok(unit, "name"), 12))
        L.append(sbar("Health Bar", bx, 24, right - 6, 50, "uf.%s.health" % unit, HEALTH, HP_PROPS))
        L.append(st("Health Percent", bx + 8, 26, right - 16, 48, tok(unit, "health.percent"), 13, "RIGHT"))
        L.append(sbar("Resource Bar", bx, 54, right - 24, 66, "uf.%s.power" % unit, MANA, POWER_PROPS))
        L.append(shape("Level Tag", sr(right - 64, 0, right - 24, 20), GOLDC, GOLD_D, 1.2, grad=grad_v(lighter(GOLDC, 0.25), darker(GOLDC, 0.3), 0, 20)))
        L.append(st("Level Text", right - 64, 1, right - 24, 19, tok(unit, "level"), 11, "CENTER", rgb("#1A1206"), "NONE"))
        if elite: L.append(elite_crest("Elite Icon", S(4, 4)[0], 2, 12, unit))
        return L
    # mid plate under the bars (layered), lit along its lower edge
    L.append(shape("Mid Plate", sr(bx - 4, 34, 492, 102), rgb("#1A222D"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#232D3A"), rgb("#111720"), 34, 102)))
    L.append(stroke("Mid Plate Light", sline((bx + 40, 102), (480, 102)), ACCENT, 1.5, cap=1))
    # name tab with the level tag at its end
    L.append(shape("Name Tab", sr(bx, 0, 420, 30), rgb("#1B2531"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#2E3D4F"), rgb("#141B24"), 0, 30)))
    L.append(shape("Level Tag", sr(426, 0, 476, 30), GOLDC, GOLD_D, 1.2, grad=grad_v(lighter(GOLDC, 0.3), darker(GOLDC, 0.35), 0, 30)))
    L.append(st("Name Text", bx + 10, 0, 320, 20, tok(unit, "name"), 15))
    if mode == "full": L.append(st("Guild Text", bx + 10, 17, 320, 30, tok(unit, "guild"), 10, "LEFT", SUB))
    L.append(st("Level Text", 426, 3, 476, 27, tok(unit, "level"), 15, "CENTER", rgb("#1A1206"), "NONE"))
    L.append(sbar("Health Bar", bx + 2, 40, 486, 72, "uf.%s.health" % unit, HEALTH, HP_PROPS))
    L.append(sbar("Resource Bar", bx + 2, 76, 462, 96, "uf.%s.power" % unit, MANA, POWER_PROPS))
    ht, hp = health_texts(unit); rt, rp = power_texts(unit)
    L.append(st("Health Percent", bx + 10, 42, bx + 80, 70, hp, 15, "LEFT"))
    L.append(st("Health Text", bx + 80, 42, 474, 70, ht, 13, "RIGHT"))
    L.append(st("Resource Percent", bx + 10, 77, bx + 70, 95, rp, 11, "LEFT", RES_TXT))
    L.append(st("Resource Text", bx + 70, 77, 452, 95, rt, 11, "RIGHT", RES_TXT))
    # cast row under the portrait: icon, cast blade, name, time
    L.append(shape("Cast Icon Frame", sr(-4, 106, 30, 136), STEEL_B, INK, 1.2, grad=grad_v(STEEL_A, STEEL_B, 106, 136)))
    L.append(cast_icon("Cast Icon", sr(0, 109, 26, 133), unit))
    L.append(sbar("Cast Bar", 36, 109, 470, 133, "uf.%s.cast" % unit, CAST, CAST_PROPS))
    L.append(st("Cast Name Text", 46, 110, 360, 132, tok(unit, "cast"), 12))
    L.append(st("Cast Time Text", 360, 110, 458, 132, tok(unit, "cast.time"), 12, "RIGHT"))
    if xp:
        L.append(sbar("XP Bar", -4, 142, 470, 158, "uf.player.xp", XP, XP_PROPS))
        L.append(st("XP Text", 6, 142, 460, 158, xp_text(), 10, "CENTER", XP_TXT))
    if elite: L.append(elite_crest("Elite Icon", S(2, 0)[0], 2, 15, unit))
    return L

# ---------------------------------------------------------------- Circled: bars wrapped round the portrait
def wrap_band(cx, cy, r_in, r_out, a0, x_end, slant=0.5, step=10.0):
    """A bar that starts with a round cap at angle a0, wraps clockwise round the circle (cx, cy) to its top and then
    runs straight out to the right as far as x_end, ending in a slanted cut. One closed region.
    Returns (nodes, pathing line): the line runs along the middle from the start cap (0 %) to the cut (100 %)."""
    rm = (r_in + r_out) / 2; hw = (r_out - r_in) / 2
    p = Path().arc(cx, cy, r_out, r_out, a0, 270)
    p.pt(x_end, cy - r_out).pt(x_end - (r_out - r_in) * slant, cy - r_in).pt(cx, cy - r_in)
    p.arc(cx, cy, r_in, r_in, 270, a0)
    c = arc_point(cx, cy, rm, a0); p.arc(c[0], c[1], hw, hw, a0 + 180, a0 + 360)
    line = [arc_point(cx, cy, rm, a0 - math.degrees(hw / rm))]
    a = a0
    while a < 270 - 1e-6:
        line.append(arc_point(cx, cy, rm, a)); a += step
    line.append((cx, cy - rm)); line.append((x_end - hw * slant, cy - rm))
    return p.nodes(), line

def wrap_grad(color, cx, cy, r_in, r_out):
    """Light along the inner edge of the ring, the plain colour outside it (so the straight run stays even)."""
    a = r_in / r_out
    return (2, (cx, cy), (cx + r_out, cy + r_out), [(0.0, lighter(color, 0.3), 1.0), (a, lighter(color, 0.3), 1.0), (1.0, color, 1.0)])

def circled_frame(unit="player", elite=False, mode="full", xp=False):
    """Player Frame - Circled: a round portrait with the health bar wrapped round the outside and the resource bar
    round the inside. Both sweep from below the portrait, round its back and over the top, then run straight out
    to the right, where their numbers are written. The name, the cast row (round spell icon and a pill-shaped cast
    bar) and the XP pill sit in the open space under the runs; a keyhole-shaped plate holds it all.
    mode: full (player/target), medium (focus: no guild, no XP), small (ToT, pet, party)."""
    small = mode == "small"; cast = mode != "small"
    cx, cy = 100, 100
    RP, R1, R2, R3, R4 = 42, 48, 62, 66, 88        # portrait radius, resource ring r1-r2, health ring r3-r4
    xe = 430 if small else 488
    L = []
    bottom = 104 if small else 150 + (16 if xp else 0)
    bd = Path().arc(cx, cy, 95, 95, 90, 270).pt(xe + 14, cy - 95).pt(xe + 14 - 18, bottom - 4)
    bd.curve((xe - 4, bottom), (xe - 10, bottom), (xe - 14, bottom)).pt(cx + 70, bottom)
    j = arc_point(cx, cy, 95, 70 if not small else 40)
    bd.curve((cx + 60, bottom), (j[0] + 14, j[1] - 8), j).arc(cx, cy, 95, 95, 70 if not small else 40, 90)
    L.append(shape("Backdrop", bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(5, 195)))
    L.append(stroke("Backdrop Edge", Path().arc(cx, cy, 95, 95, 160, 270).pt(xe + 14, cy - 95).nodes(closed=False), ACCENT, 2.0, cap=1))
    # the rings sit in a dark channel so the empty part reads as a groove
    L.append(param("Ring Channel", "circle", cx - R4 - 3, cy - R4 - 3, cx + R4 + 3, cy + R4 + 3, rgb("#0A0E13"), rgb("#1C2530"), 1.0))
    n, line = wrap_band(cx, cy, R3, R4, 112, xe)
    hb = bar("Health Bar", n, line[0], line[-1], "uf.%s.health" % unit, HEALTH, grad=wrap_grad(HEALTH, cx, cy, R3, R4), props=HP_PROPS)
    hb["line"] = line; L.append(hb)
    n, line = wrap_band(cx, cy, R1, R2, 118, xe - 34)
    rb = bar("Resource Bar", n, line[0], line[-1], "uf.%s.power" % unit, MANA, grad=wrap_grad(MANA, cx, cy, R1, R2), props=POWER_PROPS)
    rb["line"] = line; L.append(rb)
    L.append(stroke("Inner Accent", Path().arc(cx, cy, 55, 55, 300, 445).nodes(closed=False), ACCENT, 2.5, cap=0))
    L += portrait("Portrait", "circle", cx - RP, cy - RP, cx + RP, cy + RP, unit, ring_w=3)
    ht, hp = health_texts(unit); rt, rp = power_texts(unit)
    ty0, ty1 = cy - R4, cy - R3; ry0, ry1 = cy - R2, cy - R1
    if small:
        L.append(text("Health Percent", cx + 40, ty0 - 1, xe - 16, ty1 + 1, tok(unit, "health.percent"), 18, "RIGHT"))
        L.append(text("Name Text", cx + 56, cy - 46, xe - 10, cy - 18, tok(unit, "name"), 22, "LEFT"))
        L.append(text("Level Text", cx + 56, cy - 18, xe - 10, cy + 4, tok(unit, "level") + " " + tok(unit, "class"), 17, "LEFT", LEVEL))
        if elite: L.append(elite_crest("Elite Icon", cx - 66, cy - 66, 13, unit))
        return L
    # the numbers start past the top of the rings, on the straight runs, so they never sit on the bends
    L.append(text("Health Percent", cx + 30, ty0 + 1, cx + 104, ty1 - 1, hp, 14, "LEFT"))
    L.append(text("Health Text", cx + 104, ty0 + 1, xe - 14, ty1 - 1, ht, 13, "RIGHT"))
    L.append(text("Resource Percent", cx + 30, ry0, cx + 94, ry1, rp, 10, "LEFT", RES_TXT))
    L.append(text("Resource Text", cx + 94, ry0, xe - 44, ry1, rt, 10, "RIGHT", RES_TXT))
    nx = cx + 58
    L.append(text("Name Text", nx, cy - 44, xe - 60, cy - 22, tok(unit, "name"), 16, "LEFT"))
    if mode == "full": L.append(text("Guild Text", nx, cy - 23, xe - 60, cy - 9, tok(unit, "guild"), 11, "LEFT", SUB))
    L.append(param("Level Badge", "circle", xe - 52, cy - 46, xe - 18, cy - 12, rgb("#141A22"), GOLD, 1.5, grad=grad_v(rgb("#2A3442"), rgb("#0E1218"), cy - 46, cy - 12)))
    L.append(text("Level Text", xe - 52, cy - 41, xe - 18, cy - 17, tok(unit, "level"), 13, "CENTER", LEVEL))
    # cast row: a round spell icon in a steel socket, then a pill-shaped cast bar
    ccy = cy + 13
    L.append(param("Cast Icon Socket", "circle", nx - 4, ccy - 17, nx + 30, ccy + 17, STEEL_B, INK, 1.2, grad=grad_v(STEEL_A, STEEL_B, ccy - 17, ccy + 17)))
    L.append(param("Cast Icon", "circle", nx, ccy - 13, nx + 26, ccy + 13, rgb("#3A3020"), INK, 1.2, props={"role": "casticon", "casticon.unit": unit}))
    cb = make_shape("recle", nx + 36, ccy - 12, xe - 18, ccy + 12)
    L.append(bar("Cast Bar", cb, (nx + 36, ccy), (xe - 18, ccy), "uf.%s.cast" % unit, CAST, props=CAST_PROPS))
    L[-1]["props"]["shape.kind"] = "recle"
    L.append(text("Cast Name Text", nx + 48, ccy - 11, xe - 90, ccy + 11, tok(unit, "cast"), 12, "LEFT"))
    L.append(text("Cast Time Text", xe - 90, ccy - 11, xe - 30, ccy + 11, tok(unit, "cast.time"), 12, "RIGHT"))
    if xp:
        xy = cy + 34
        xb = make_shape("recle", nx - 4, xy, xe - 18, xy + 16)
        L.append(bar("XP Bar", xb, (nx - 4, xy + 8), (xe - 18, xy + 8), "uf.player.xp", XP, props=XP_PROPS))
        L[-1]["props"]["shape.kind"] = "recle"
        L.append(text("XP Text", nx + 6, xy, xe - 28, xy + 16, xp_text(), 10, "CENTER", XP_TXT))
    if elite: L.append(elite_crest("Elite Icon", cx - 70, cy - 70, 16, unit))
    return L

def drop(layers, *names): return [L for L in layers if L["name"] not in names]
def restyle(layers, name, **props):
    for L in layers:
        if L["name"] == name: L["props"].update({k.replace("_", "."): v for k, v in props.items()})
    return layers

def shard_frame(unit, elite=False, level=True):
    """A small frame (Target of Target, Focus Target): portrait, a chevron health blade with the name inside it,
    a thin resource blade, on a chevron-ended plate."""
    L = []
    bd = Path().pt(28, 0).pt(214, 0).pt(240, 28).pt(214, 56).pt(28, 56).arc(28, 28, 28, 28, 90, 270)
    L.append(shape("Backdrop", bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(0, 56)))
    L.append(stroke("Backdrop Edge", Path().pt(60, 0).pt(214, 0).pt(240, 28).nodes(closed=False), ACCENT, 1.5, cap=1))
    L += portrait("Portrait", "circle", 7, 7, 49, 49, unit, ring_w=3.5)
    L.append(bar("Health Bar", poly((66, 10), (206, 10), (220, 24), (206, 38), (58, 38)), (62, 24), (220, 24), "uf.%s.health" % unit, HEALTH))
    L.append(bar("Resource Bar", poly((57, 42), (198, 42), (204, 46), (198, 50), (55, 50)), (56, 46), (204, 46), "uf.%s.power" % unit, MANA))
    L.append(text("Name Text", 68, 11, 160, 37, tok(unit, "name"), 12, "LEFT"))
    L.append(text("Health Percent", 158, 11, 204, 37, tok(unit, "health.percent"), 11, "RIGHT"))
    if level:
        L.append(param("Level Badge", "circle", 34, 34, 54, 54, rgb("#141A22"), GOLD, 1.2, grad=grad_v(rgb("#2A3442"), rgb("#0E1218"), 34, 54)))
        L.append(text("Level Text", 34, 37, 54, 51, tok(unit, "level"), 9, "CENTER", LEVEL))
    if elite: L.append(elite_crest("Elite Icon", 9, 7, 9, unit))
    return L

def pet_frame(unit="pet"):
    """Pet Frame - a small Arc: round portrait in a resource ring, a short tapered health swoosh, name above it."""
    L = scaled(arc_frame(unit), 0.62)
    L = drop(L, "Guild Text", "Resource Text", "Health Text")
    restyle(L, "Name Text", text_size="12")
    for T in L:
        if T["name"] == "Name Text": T["obj"]["nodes"] = rect(93, 9, 300, 27)
        if T["name"] == "Health Percent": T["obj"]["nodes"] = rect(93, 33, 150, 49); T["props"]["text.size"] = "11"
        if T["name"] == "Level Text": T["props"]["text.size"] = "9"
    return L

# ---- group frames
def party_cell(unit, x, y):
    L = []
    plate = poly((x + 30, y), (x + 236, y), (x + 226, y + 50), (x + 30, y + 50))
    bd = Path().pt(x + 25, y).pt(x + 236, y).pt(x + 226, y + 50).pt(x + 25, y + 50).arc(x + 25, y + 25, 25, 25, 90, 270)
    L.append(shape("Plate " + unit, bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y, y + 50)))
    L += [dict(P, name=P["name"] + " " + unit) for P in portrait("Portrait", "circlesquare.dr", x + 6, y + 6, x + 44, y + 44, unit, ring_w=3)]
    L.append(bar("Health " + unit, poly((x + 58, y + 7), (x + 226, y + 7), (x + 221, y + 31), (x + 53, y + 31)), (x + 55.5, y + 19), (x + 223.5, y + 19), "uf.%s.health" % unit, HEALTH))
    L.append(bar("Resource " + unit, poly((x + 52, y + 35), (x + 220, y + 35), (x + 218.6, y + 42), (x + 50.6, y + 42)), (x + 51.3, y + 38.5), (x + 219.3, y + 38.5), "uf.%s.power" % unit, MANA))
    L.append(text("Name " + unit, x + 60, y + 8, x + 170, y + 30, tok(unit, "name"), 12, "LEFT"))
    L.append(text("Health % " + unit, x + 168, y + 8, x + 218, y + 30, tok(unit, "health.percent"), 11, "RIGHT"))
    return L
def party_frames():
    L = []
    for i, u in enumerate(["player", "party1", "party2", "party3", "party4"]): L += party_cell(u, 0, i * 58)
    return L

CLASS = [rgb("#FF7D0A"), rgb("#C79C6E"), rgb("#69CCF0"), rgb("#F0F0F0"), rgb("#FFF569"), rgb("#ABD473"), rgb("#9482C9"), rgb("#F58CBA"), rgb("#0070DE")]
def raid_frames(cols=5, rows=5, title=True):
    L = []
    W, H, G = 86, 42, 5
    tw, th = cols * (W + G) - G, rows * (H + G) - G
    if title: L.append(shape("Raid Plate", make_shape("rounded", -8, -26, tw + 8, th + 8, radius=8), PANEL_BOT, PANEL_EDGE, 1.2,
                   props={"shape.kind": "rounded", "shape.radius": "8"}, grad=panel_grad(-26, th + 8)))
    if title: L.append(text("Raid Title", 0, -24, tw, -6, "Raid", 12, "LEFT", SUB))
    for r in range(rows):
        for c in range(cols):
            x, y = c * (W + G), r * (H + G); k = r * cols + c + 1
            col = HEALTH
            hp = poly((x + 5, y), (x + W, y), (x + W - 5, y + H), (x, y + H))
            L.append(bar("Health %d" % k, hp, (x + 2.5, y + H / 2), (x + W - 2.5, y + H / 2), "uf.raid.health", col,
                         grad=grad_v(lighter(col, 0.15), darker(col, 0.45), y, y + H), preview=0.35 + 0.65 * (((k * 37) % 17) / 16.0)))
            L.append(text("Name %d" % k, x + 6, y + 4, x + W - 6, y + 22, "{uf.raid.name}", 11, "CENTER"))
    return L

def boss_cell(i, x, y):
    u = "boss%d" % i; L = []
    bd = Path().pt(x + 20, y).pt(x + 300, y).pt(x + 310, y + 10).pt(x + 310, y + 48).pt(x + 300, y + 58).pt(x + 20, y + 58).pt(x, y + 29)
    L.append(shape("Plate " + u, bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y, y + 58)))
    L.append(stroke("Edge " + u, Path().pt(x + 20, y + 58).pt(x, y + 29).pt(x + 20, y).nodes(closed=False), THREAT, 2.0, cap=1))
    L.append(bar("Health " + u, poly((x + 32, y + 8), (x + 254, y + 8), (x + 254, y + 34), (x + 32, y + 34), (x + 20, y + 21)), (x + 20, y + 21), (x + 254, y + 21), "uf.%s.health" % u, rgb("#C8323A")))
    L.append(bar("Resource " + u, poly((x + 33, y + 38), (x + 254, y + 38), (x + 254, y + 44), (x + 33, y + 44), (x + 30, y + 41)), (x + 30, y + 41), (x + 254, y + 41), "uf.%s.power" % u, MANA))
    L.append(bar("Cast " + u, poly((x + 37, y + 48), (x + 254, y + 48), (x + 254, y + 52), (x + 37, y + 52), (x + 35, y + 50)), (x + 35, y + 50), (x + 254, y + 50), "uf.%s.cast" % u, CAST))
    L.append(text("Name " + u, x + 38, y + 9, x + 190, y + 33, tok(u, "name"), 13, "LEFT"))
    L.append(text("Health % " + u, x + 186, y + 9, x + 248, y + 33, tok(u, "health.percent"), 12, "RIGHT"))
    L.append(elite_crest("Boss Icon " + u, x + 283, y + 28, 17, u, color=rgb("#E85A4F"), edge=rgb("#5A1410")))
    return L
def boss_frames(n=4):
    L = []
    for i in range(1, n + 1): L += boss_cell(i, 0, (i - 1) * 70)
    return L

def arena_cell(i, x, y):
    u = "arena%d" % i; L = []
    bd = Path().pt(x + 12, y).pt(x + 232, y).arc(x + 232, y + 30, 30, 30, 270, 450).pt(x + 12, y + 60).pt(x, y + 48).pt(x, y + 12)
    L.append(shape("Plate " + u, bd.nodes(), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y, y + 60)))
    L += [dict(P, name=P["name"] + " " + u) for P in portrait("Portrait", "circlesquare.dl", x + 211, y + 9, x + 253, y + 51, u, ring_w=3)]
    L.append(bar("Health " + u, poly((x + 14, y + 8), (x + 196, y + 8), (x + 202, y + 30), (x + 8, y + 30)), (x + 11, y + 19), (x + 199, y + 19), "uf.%s.health" % u, HEALTH))
    L.append(bar("Resource " + u, poly((x + 8, y + 34), (x + 203, y + 34), (x + 205, y + 41), (x + 6, y + 41)), (x + 7, y + 37.5), (x + 204, y + 37.5), "uf.%s.power" % u, RAGE))
    L.append(bar("Cast " + u, poly((x + 6, y + 45), (x + 205, y + 45), (x + 206.4, y + 51), (x + 4.6, y + 51)), (x + 5.3, y + 48), (x + 205.7, y + 48), "uf.%s.cast" % u, CAST))
    L.append(text("Name " + u, x + 18, y + 9, x + 130, y + 29, tok(u, "name"), 12, "LEFT"))
    L.append(text("Health % " + u, x + 130, y + 9, x + 194, y + 29, tok(u, "health.percent"), 11, "RIGHT"))
    return L
def arena_frames(n=3):
    L = []
    for i in range(1, n + 1): L += arena_cell(i, 0, (i - 1) * 70)
    return L

# ---- compact raid cells, one per family. A group parent holds ONE cell: the addon builds the parent once per unit
# (raid: count cells in columns of 5, 4 px apart) and swaps uf.raid.* for uf.raid1.* ... in each copy.
RAID_W, RAID_H = 72, 36
def raid_cell_blade(unit="raid", w=RAID_W, h=RAID_H):
    """Blade raid cell: a Grid2-style cell with Blade cuts (top-right and bottom-left chamfers), a health blade with
    the name and percent on it, a thin resource strip and the lit edge. No portrait."""
    c = 7; L = []
    L.append(shape("Plate", poly((0, 0), (w - c, 0), (w, c), (w, h), (c, h), (0, h - c)), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(0, h)))
    L.append(bar("Health Bar", poly((3, 3), (w - c - 1, 3), (w - 3, c + 1), (w - 3, h - 10), (3, h - 10)), (3, (h - 7) / 2), (w - 3, (h - 7) / 2),
                 "uf.%s.health" % unit, HEALTH, props=dict(HP_PROPS)))
    L.append(bar("Resource Bar", poly((3, h - 7), (w - 3, h - 7), (w - 3, h - 3), (7, h - 3)), (5, h - 5), (w - 3, h - 5), "uf.%s.power" % unit, MANA, props=dict(POWER_PROPS)))
    L.append(stroke("Edge", Path().pt(16, 0).pt(w - c, 0).pt(w, c).nodes(closed=False), ACCENT, 1.5, cap=1))
    L.append(text("Name Text", 4, 3, w - 6, 15, tok(unit, "name"), 10, "CENTER"))
    L.append(text("Health Percent", 4, 14, w - 6, 26, tok(unit, "health.percent"), 10, "CENTER", rgb("#DDF5E2")))
    return L

def raid_cell_skewed(unit="raid", w=RAID_W, h=RAID_H):
    """Skewed raid cell: the Blade cell on the Skewed slant: a parallelogram plate with a gold fin, parallelogram
    health and resource bars, name and percent. No portrait."""
    s = 9.0
    def S(x, y): return (x + s * (h - y) / h, y)
    def sr(x0, y0, x1, y1): return poly(S(x0, y0), S(x1, y0), S(x1, y1), S(x0, y1))
    def st(name, x0, y0, x1, y1, value, size, align="CENTER", color=WHITE):
        d = s * (h - (y0 + y1) / 2) / h; return text(name, x0 + d, y0, x1 + d, y1, value, size, align, color)
    GOLDC = rgb("#E2B04A"); L = []
    L.append(shape("Plate", sr(0, 0, w - s, h), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(0, h)))
    L.append(shape("Gold Fin", sr(2, 2, 5, h - 2), GOLDC, GOLD_D, 1.0, grad=grad_v(lighter(GOLDC, 0.3), GOLD_D, 2, h - 2)))
    ym = (3 + h - 10) / 2
    L.append(bar("Health Bar", sr(8, 3, w - s - 3, h - 10), S(8, ym), S(w - s - 3, ym), "uf.%s.health" % unit, HEALTH, props=dict(HP_PROPS)))
    L.append(bar("Resource Bar", sr(8, h - 7, w - s - 3, h - 3), S(8, h - 5), S(w - s - 3, h - 5), "uf.%s.power" % unit, MANA, props=dict(POWER_PROPS)))
    L.append(stroke("Edge", Path().pt(*S(14, 0)).pt(*S(w - s, 0)).nodes(closed=False), ACCENT, 1.5, cap=1))
    L.append(st("Name Text", 8, 3, w - s - 4, 15, tok(unit, "name"), 10))
    L.append(st("Health Percent", 8, 14, w - s - 4, 26, tok(unit, "health.percent"), 10, "CENTER", rgb("#DDF5E2")))
    return L

def raid_cell_arc(unit="raid", d=40):
    """Arc raid cell: only a round portrait, the resource arc on its left and the health arc on its right
    (both fill from the bottom up). No name, no level."""
    r = d / 2; cx = cy = r; L = []
    L.append(param("Ring Channel", "circle", 0, 0, d, d, rgb("#0A0E13"), PANEL_EDGE, 1.0, grad=panel_grad(0, d, 0.95)))
    n, s0, e0 = arc_band(cx, cy, r - 5.5, r - 1.5, 105, 255, "round", "round")
    L.append(bar("Resource Arc", n, s0, e0, "uf.%s.power" % unit, MANA, grad=radial(MANA, cx, cy, r - 5.5, r - 1.5), props=dict(POWER_PROPS)))
    n, s0, e0 = arc_band(cx, cy, r - 6, r - 1.5, 75, -75, "round", "round")
    L.append(bar("Health Arc", n, s0, e0, "uf.%s.health" % unit, HEALTH, grad=radial(HEALTH, cx, cy, r - 6, r - 1.5), props=dict(HP_PROPS)))
    L.append(stroke("Edge", Path().arc(cx, cy, r + 1.5, r + 1.5, 248, 292).nodes(closed=False), ACCENT, 1.5, cap=0))
    L += portrait("Portrait", "circle", cx - (r - 8), cy - (r - 8), cx + (r - 8), cy + (r - 8), unit, ring_w=1.5)
    return L

def raid_cell_circled(unit="raid", w=RAID_W, h=RAID_H):
    """Circled raid cell: a round portrait with the resource ring and the health ring wrapped (almost) all the way
    round it, nearly meeting themselves at the bottom; name and percent beside it on a pill plate."""
    r = h / 2; cx = cy = r; L = []
    L.append(param("Plate", "recle", 0, 0, w, h, PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(0, h)))
    L.append(stroke("Edge", Path().pt(r, 0).pt(w - r, 0).nodes(closed=False), ACCENT, 1.5, cap=1))
    L.append(param("Ring Channel", "circle", 0.5, 0.5, h - 0.5, h - 0.5, rgb("#0A0E13"), rgb("#1C2530"), 1.0))
    def ring(name, r0, r1, a0, a1, source, color, props):
        # the ends nearly meet, so the Pathing line follows the ring (start cap -> round -> end cap), not a short chord
        n, s0, e0 = arc_band(cx, cy, r0, r1, a0, a1, "round", "round")
        B = bar(name, n, s0, e0, source, color, grad=wrap_grad(color, cx, cy, r0, r1), props=props)
        rm = (r0 + r1) / 2
        B["line"] = [s0] + [arc_point(cx, cy, rm, a0 + (a1 - a0) * k / 24) for k in range(25)] + [e0]
        return B
    L.append(ring("Health Ring", r - 4.5, r - 1, 102, 438, "uf.%s.health" % unit, HEALTH, dict(HP_PROPS)))
    L.append(ring("Resource Ring", r - 8, r - 5.5, 106, 434, "uf.%s.power" % unit, MANA, dict(POWER_PROPS)))
    L += portrait("Portrait", "circle", cx - (r - 9.5), cy - (r - 9.5), cx + (r - 9.5), cy + (r - 9.5), unit, ring_w=1.0)
    L.append(text("Name Text", h + 1, 4, w - 6, 17, tok(unit, "name"), 10, "LEFT"))
    L.append(text("Health Percent", h + 1, 18, w - 6, 31, tok(unit, "health.percent"), 10, "LEFT", rgb("#DDF5E2")))
    return L

RAID_CELLS = {"Blade": raid_cell_blade, "Arc": raid_cell_arc, "Skewed": raid_cell_skewed, "Circled": raid_cell_circled}

def gear_nodes(cx, cy, r, teeth=8):
    """A gear (cog) outline: teeth trapezoids round a root circle."""
    p = 360.0 / teeth; pts = []
    for i in range(teeth):
        a = i * p - 90
        for rad, da in ((r * 0.72, -0.30), (r, -0.15), (r, 0.15), (r * 0.72, 0.30)):
            pts.append(arc_point(cx, cy, rad, a + da * p))
    return poly(*pts)

def settings_gear(cx, cy, r, edge=ACCENT, name="Settings Button"):
    """The settings button: a gear (role=button, button.action=settings) with a dark hub on top."""
    return [shape(name, gear_nodes(cx, cy, r), STEEL_A, edge, 1.2, props={"role": "button", "button.action": "settings"},
                  grad=grad_v(lighter(STEEL_A, 0.25), STEEL_B, cy - r, cy + r)),
            param(name + " Hub", "circle", cx - r * 0.36, cy - r * 0.36, cx + r * 0.36, cy + r * 0.36, rgb("#141A22"), INK, 1.0)]

# ================================================================== bars on their own (Bars menu)
def bar_shape(kind, W, H):
    """(nodes, start, end, gradient or "auto") for a bar of the given kind in the box (0, 0)-(W, H)."""
    if kind == "Straight": return rect(0, 0, W, H), (0, H / 2), (W, H / 2), "auto"
    if kind == "Skewed":
        s = H * 0.6; return poly((s, 0), (W, 0), (W - s, H), (0, H)), (s / 2, H / 2), (W - s / 2, H / 2), "auto"
    if kind == "Chevron":
        a = H / 2; return poly((0, 0), (W - a, 0), (W, a), (W - a, H), (0, H), (a, a)), (a, a), (W, a), "auto"
    if kind == "Tapered":
        return poly((0, H * 0.55), (W - H * 0.6, 0), (W, H / 2), (W - H * 0.6, H), (0, H)), (0, H * 0.775), (W, H / 2), "auto"
    if kind == "Blade":
        st = H * 0.7; d = st * 1.6; m = W * 0.3
        return (poly((H * 0.5, st), (m, st), (m + d, 0), (W - H / 2, 0), (W, H / 2), (W - H / 2, H), (m + d, H), (m, H + st), (0, H + st)),
                (H * 0.25, H / 2 + st), (W, H / 2), "auto")
    if kind == "Arc":
        sag = W * 0.10; R = (W * W / 4 + sag * sag) / (2 * sag) + H / 2; r0, r1 = R - H, R
        half = math.degrees(math.asin((W / 2) / (R - H / 2)))
        n, s, e = arc_band(W / 2, R, r0, r1, 270 - half, 270 + half)
        return n, s, e, ("radial", (W / 2, R, r0, r1))
    if kind == "Ring":
        R = W / 2; n, s, e = arc_band(R, R, R - H, R, 135, 405); return n, s, e, ("radial", (R, R, R - H, R))
    if kind == "Half Ring":
        R = W / 2; n, s, e = arc_band(R, R, R - H, R, 180, 360, "flat", "flat"); return n, s, e, ("radial", (R, R, R - H, R))
    raise ValueError(kind)
def make_bar(name, kind, W, H, source, color, props=None, preview=None):
    n, s, e, g = bar_shape(kind, W, H)
    if isinstance(g, tuple) and g[0] == "radial":
        cx, cy, r0, r1 = g[1]; g = radial(color, cx, cy, r0, r1) if kind in ("Ring", "Half Ring") else radial_rev(color, cx, cy, r0, r1)
    P = {"shape.style": kind.lower()}   # (only a note for people reading the file; the designer ignores unknown keys)
    P.update(props or {})
    return bar(name, n, s, e, source, color, grad=g, props=P, preview=preview)

# ================================================================== widgets
SHAPE_FILL = rgb("#46596E")
def plate(name, nodes, y0, y1, o=0.94, edge=PANEL_EDGE, w=1.5, props=None):
    return shape(name, nodes, PANEL_BOT, edge, w, grad=panel_grad(y0, y1, o), props=props)
def button(name, l, t, r, b, color, label, size=12, kind="recle"):
    return [param(name, kind, l, t, r, b, color, darker(color, 0.5), 1.2, grad=grad_v(lighter(color, 0.25), darker(color, 0.25), t, b)),
            text(name + " Text", l, t, r, b, label, size, "CENTER")]

def minimap(kind="circle", cx=1790, cy=142, r=110):
    L = []
    mshape = {"circle": "circle", "square": "square", "squircle": "rounded", "rounded": "rounded"}[kind]
    bez = 12
    bez_grad = grad_v(rgb("#5B6E83"), rgb("#141A22"), cy - r - bez, cy + r + bez, mid=(0.5, rgb("#26313E"), 1.0))
    pk = {"circle": "circle", "square": "square", "squircle": "squircle", "rounded": "rounded"}[kind]
    L.append(param("Map Bezel", pk, cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez, rgb("#26313E"), INK, 1.5, grad=bez_grad, radius=34))
    if kind == "circle":
        L.append(stroke("Bezel Light", Path().arc(cx, cy, r + 6, r + 6, 200, 340).nodes(closed=False), ACCENT, 2.5, cap=0))
    else:
        L.append(stroke("Bezel Light", Path().pt(cx - r + 20, cy - r - 6).pt(cx + r - 20, cy - r - 6).nodes(closed=False), ACCENT, 2.5, cap=0))
    L.append(param("Mini Map", pk, cx - r, cy - r, cx + r, cy + r, rgb("#3A5A40"), INK, 1.5, radius=24,
                   props={"role": "minimap", "map.shape": mshape}))
    zt = cy - r - bez - 4
    L.append(plate("Zone Plate", make_shape("recle", cx - 82, zt - 12, cx + 82, zt + 14), zt - 12, zt + 14, edge=PANEL_EDGE))
    L[-1]["props"].update({"shape.kind": "recle"})
    L.append(text("Zone Text", cx - 76, zt - 11, cx + 76, zt + 13, "{minimap.zone}", 13, "CENTER", LEVEL))
    by = cy + r + bez - 2
    L.append(plate("Clock Plate", make_shape("recle", cx + 18, by - 13, cx + 92, by + 13), by - 13, by + 13))
    L[-1]["props"].update({"shape.kind": "recle"})
    L.append(text("Clock Text", cx + 18, by - 12, cx + 92, by + 12, "{clock.time}", 12, "CENTER"))
    L.append(plate("Coordinates Plate", make_shape("recle", cx - 92, by - 13, cx - 10, by + 13), by - 13, by + 13))
    L[-1]["props"].update({"shape.kind": "recle"})
    L.append(text("Coordinates Text", cx - 92, by - 12, cx - 10, by + 12, "{map.coords}", 11, "CENTER", SUB))
    return L

def detached_minimap(x=1560, y=420, s=200):
    L = [plate("Backdrop", make_shape("rounded", x - 8, y - 34, x + s + 8, y + s + 8, radius=12), y - 34, y + s + 8)]
    L[-1]["props"].update({"shape.kind": "rounded", "shape.radius": "12"})
    L.append(stroke("Edge Light", Path().pt(x + 4, y - 34).pt(x + s - 4, y - 34).nodes(closed=False), ACCENT, 2.0))
    L.append(text("Zone Text", x, y - 30, x + s, y - 8, "{map.zone}", 13, "LEFT", LEVEL))
    L.append(text("Coordinates Text", x, y - 30, x + s, y - 8, "{map.coords}", 11, "RIGHT", SUB))
    L.append(param("Mini Map", "rounded", x, y, x + s, y + s, rgb("#3A5A40"), INK, 1.5, radius=10, props={"role": "minimap", "map.shape": "rounded"}))
    return L

def world_map(x=510, y=170, w=900, h=640):
    L = [plate("Window", make_shape("rounded", x, y, x + w, y + h, radius=12), y, y + h, o=0.97)]
    L[-1]["props"].update({"shape.kind": "rounded", "shape.radius": "12"})
    L.append(shape("Title Bar", poly((x + 12, y + 8), (x + w - 12, y + 8), (x + w - 12, y + 44), (x + 30, y + 44), (x + 12, y + 30)), rgb("#1B2531"), PANEL_EDGE, 1.2,
                   grad=grad_v(rgb("#2C3A4A"), rgb("#18212B"), y + 8, y + 44)))
    L.append(stroke("Title Light", Path().pt(x + 12, y + 44).pt(x + w - 12, y + 44).nodes(closed=False), ACCENT, 2.0))
    L.append(text("Zone Text", x + 36, y + 10, x + 400, y + 42, "{map.zone}", 18, "LEFT", LEVEL))
    L.append(text("Subzone Text", x + 300, y + 10, x + w - 64, y + 42, "{map.subzone}", 14, "RIGHT", SUB))
    L += button("Close Button", x + w - 46, y + 13, x + w - 20, y + 39, rgb("#A83A3A"), "X", 12, kind="circle")
    L.append(param("World Map", "rect", x + 12, y + 52, x + w - 12, y + h - 40, rgb("#3A5A40"), INK, 1.5, props={"role": "map", "map.shape": "square"}))
    L.append(text("Coordinates Text", x + 16, y + h - 36, x + w - 16, y + h - 8, "{map.coords}", 13, "RIGHT", SUB))
    return L

def quest_tracker(x=1600, y=300, w=260, h=420):
    L = [plate("Backdrop", poly((x, y), (x + w, y), (x + w, y + h), (x + 16, y + h), (x, y + h - 16)), y, y + h, o=0.80)]
    L.append(shape("Header Plate", poly((x, y), (x + w, y), (x + w, y + 30), (x + 22, y + 30)), rgb("#1B2531"), PANEL_EDGE, 1.2,
                   grad=grad_h(darker(GOLD, 0.55), rgb("#18212B"), x, x + w)))
    L.append(stroke("Gold Edge", Path().pt(x + 2, y + 36).pt(x + 2, y + h - 20).nodes(closed=False), GOLD, 3.0, cap=1))
    L.append(text("Header Text", x + 26, y + 3, x + 200, y + 27, "Quests", 14, "LEFT", LEVEL))
    L.append(text("Quest Count Text", x + 180, y + 3, x + w - 10, y + 27, "{quest.count}", 12, "RIGHT", SUB))
    L.append(quest_list("Quest List", x + 10, y + 36, x + w - 4, y + h - 6))
    return L

def quest_list(name, x0, y0, x1, y1, size=12):
    """role=questlist: the scrollable list of every quest in the log (grouped by zone, objectives under each title)."""
    return shape(name, rect(x0, y0, x1, y1), rgb("#0A0D11"), rgb("#1E2834"), 1.0,
                 props={"role": "questlist", "text.size": str(size), "text.color": "#E6EDF3"},
                 grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y0, y1, o0=0.15, o1=0.45))

def chat(x=16, y=742, w=470, h=250):
    """sUIte's own chat (0.6): ONE chat layer filling the box (the addon draws the tabs row inside it, with the kit's
    tab parts) and ONE chatinput layer; no decorative tabs."""
    L = []
    L.append(plate("Backdrop", poly((x, y), (x + w - 24, y), (x + w, y + 24), (x + w, y + h), (x, y + h)), y, y + h, o=0.78))
    L.append(stroke("Edge Light", Path().pt(x + 40, y).pt(x + w - 24, y).pt(x + w, y + 24).nodes(closed=False), ACCENT, 1.5, cap=1))
    L.append(shape("Chat", poly((x + 6, y + 6), (x + w - 27, y + 6), (x + w - 6, y + 27), (x + w - 6, y + h - 42), (x + 6, y + h - 42)), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props={"role": "chat"},
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y + 6, y + h - 42, o0=0.35, o1=0.7)))
    L.append(param("Input Line", "recle", x + 8, y + h - 36, x + w - 8, y + h - 8, rgb("#18212B"), PANEL_EDGE, 1.2, props={"role": "chatinput"},
                   grad=grad_v(rgb("#202B37"), rgb("#141A22"), y + h - 36, y + h - 8)))
    return L

def aura_row(name, x, y, count, size=34, debuff=False):
    """role=aura: one row of icons, box height = icon size. aura.filter HELPFUL (buffs) or HARMFUL (debuffs)."""
    w = count * (size + 3) - 3
    L = [shape(name, rect(x, y, x + w, y + size), rgb("#10151B"), rgb("#7A2A2A") if debuff else PANEL_EDGE, 1.2,
               props={"role": "aura", "aura.filter": "HARMFUL" if debuff else "HELPFUL", "aura.count": str(count)}, grad=panel_grad(y, y + size, 0.75))]
    return L

METER_COLOR = {"damage": THREAT, "healing": HEALTH, "dps": rgb("#E8853F"), "hps": rgb("#3CC8A0"), "taken": rgb("#B03A68"), "threat": rgb("#D9423A")}
def meter_layer(name, x0, y0, x1, y1, mode="damage", rows=8):
    """role=meter: the addon draws the rows (class-coloured bars, name left, value right) in this box."""
    return shape(name, rect(x0, y0, x1, y1), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props={"role": "meter", "meter.mode": mode, "meter.rows": str(rows)},
                 grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y0, y1, o0=0.35, o1=0.6))

def damage_meter(x=1560, y=790, w=340, mode="damage", rows=8):
    h = 40 + rows * 22 + 8
    L = [plate("Backdrop", poly((x, y), (x + w, y), (x + w, y + h), (x + 18, y + h), (x, y + h - 18)), y, y + h, o=0.85)]
    L.append(shape("Header Plate", poly((x, y), (x + w, y), (x + w, y + 30), (x + 18, y + 30)), rgb("#1B2531"), PANEL_EDGE, 1.2,
                   grad=grad_h(darker(METER_COLOR.get(mode, THREAT), 0.5), rgb("#18212B"), x, x + w)))
    L.append(text("Title Text", x + 22, y + 3, x + 220, y + 27, "{meter.title}", 14, "LEFT"))
    if mode in ("damage", "dps"): L.append(text("My DPS Text", x + 200, y + 3, x + w - 10, y + 27, "{meter.dps}", 12, "RIGHT", SUB))
    L.append(meter_layer("Meter", x + 8, y + 36, x + w - 8, y + h - 8, mode, rows))
    return L

def threat_gauge(cx=1260, cy=640):
    L = [param("Backdrop", "circle", cx - 62, cy - 62, cx + 62, cy + 62, PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(cy - 62, cy + 62, 0.9))]
    n, s, e = arc_band(cx, cy, 44, 56, 135, 405)
    L.append(bar("Threat Gauge", n, s, e, "threat.percent", THREAT, grad=radial(THREAT, cx, cy, 44, 56)))
    L.append(text("Threat Text", cx - 40, cy - 18, cx + 40, cy + 8, "{threat.percent}", 20, "CENTER"))
    L.append(text("Tank Text", cx - 44, cy + 8, cx + 44, cy + 26, "{threat.tank}", 11, "CENTER", SUB))
    L.append(text("Label Text", cx - 40, cy + 36, cx + 40, cy + 54, "THREAT", 10, "CENTER", DIM))
    return L

def actionbar_layer(name, x0, y0, x1, y1, bar_id, buttons=12, rows=1, radius=6):
    """role=actionbar: ONE Blizzard bar (actionbar.bar 1-8, pet or stance); the buttons are laid out in the box
    (rows x ceil(buttons/rows), square, size from the box). The slots take the shape's fill colour in the preview."""
    return param(name, "rounded", x0, y0, x1, y1, rgb("#7A93AE"), PANEL_EDGE, 1.2, radius=radius,
                 props={"role": "actionbar", "actionbar.bar": str(bar_id), "actionbar.buttons": str(buttons), "actionbar.rows": str(rows)},
                 grad=panel_grad(y0, y1, 0.9))

def action_bars(count=1, x=684, y=1030, w=552, h=46, buttons=12, name="Action Bar", bars=None):
    """count bars stacked upwards from y; bars = the Blizzard bar of each (default 1, 2, 3, ...)."""
    L = []
    bars = bars or list(range(1, count + 1))
    for i in range(count):
        yy = y - i * (h + 6)
        L.append(actionbar_layer("%s %s" % (name, bars[i]) if name == "Action Bar" else name, x, yy, x + w, yy + h, bars[i], buttons))
    return L

def with_collapse(L, when):
    """Layer prop collapse (sUIte 0.6): none | nostance | nopet | empty."""
    L["props"]["collapse"] = when; return L

def micro_menu(x=930, y=1032, w=300, h=44):
    """role=micromenu: the real micro buttons are moved into the box in one row."""
    L = [plate("Plate", make_shape("rounded", x - 4, y - 3, x + w + 4, y + h + 3, radius=8), y - 3, y + h + 3)]
    L[-1]["props"].update({"shape.kind": "rounded", "shape.radius": "8"})
    L.append(shape("Micro Menu", rect(x + 2, y + 2, x + w - 2, y + h - 2), rgb("#10151B"), PANEL_EDGE, 1.0, props={"role": "micromenu"},
                   grad=panel_grad(y, y + h, 0.6)))
    return L

def rep_bar(x=560, y=1040, w=800, h=8):
    L = [plate("Plate", poly((x - 8, y - 3), (x + w + 8, y - 3), (x + w + 4, y + h + 3), (x - 4, y + h + 3)), y - 3, y + h + 3)]
    L.append(bar("Reputation Bar", poly((x + 2, y), (x + w + 2, y), (x + w - 2, y + h), (x - 2, y + h)), (x, y + h / 2), (x + w, y + h / 2), "uf.player.reputation", REP))
    return L

def cast_bar(x=760, y=880, w=400, h=24, unit="player"):
    L = [plate("Plate", poly((x - 12, y - 6), (x + w + 4, y - 6), (x + w + 22, y + h / 2), (x + w + 4, y + h + 6), (x - 12, y + h + 6), (x - 2, y + h / 2)), y - 6, y + h + 6)]
    L.append(bar("Cast Bar", poly((x + 10, y), (x + w - 6, y), (x + w + 6, y + h / 2), (x + w - 6, y + h), (x + 10, y + h), (x + 4, y + h / 2)),
                 (x + 4, y + h / 2), (x + w + 6, y + h / 2), "uf.%s.cast" % unit, CAST))
    L.append(text("Spell Name Text", x + 16, y + 1, x + w - 70, y + h - 1, tok(unit, "cast"), 13, "LEFT"))
    L.append(text("Cast Time Text", x + w - 80, y + 1, x + w - 10, y + h - 1, tok(unit, "cast.time"), 12, "RIGHT"))
    return L

def clock(x=1716, y=290):
    L = [param("Clock Plate", "recle", x, y, x + 132, y + 36, PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(y, y + 36))]
    L.append(stroke("Clock Light", Path().pt(x + 18, y).pt(x + 114, y).nodes(closed=False), ACCENT, 2.0))
    L.append(text("Time Text", x + 10, y + 3, x + 76, y + 33, "{clock.time}", 17, "CENTER"))
    L.append(text("Date Text", x + 70, y + 3, x + 124, y + 33, "{clock.date}", 11, "CENTER", SUB))
    return L

def bags(x=1250, y=1030):
    """Bag Bar: role=bags (the real bag buttons in one row, backpack last) and the free slots."""
    L = [plate("Bag Plate", poly((x + 14, y), (x + 296, y), (x + 296, y + 48), (x, y + 48), (x, y + 14)), y, y + 48)]
    L.append(shape("Bags", rect(x + 6, y + 3, x + 252, y + 45), rgb("#3B3127"), rgb("#8C7046"), 1.0, props={"role": "bags"},
                   grad=grad_v(rgb("#4A3A28"), rgb("#1E1812"), y + 3, y + 45, o0=0.6, o1=0.6)))
    L.append(text("Free Slots Text", x + 252, y + 6, x + 294, y + 42, "{bags.free}", 10, "CENTER", SUB))
    return L

CUSTOM_CODE = ("-- Custom Element. 'frame' is this element's frame (the size of its shape).\n"
               "-- Runs locked down: no files, no web addresses, no chat sending.\n"
               "local text = frame:CreateFontString(nil, \"OVERLAY\", \"GameFontNormalLarge\")\n"
               "text:SetPoint(\"CENTER\")\n"
               "text:SetText(\"Hello from sUIte\")\n"
               "local elapsedTotal = 0\n"
               "frame:SetScript(\"OnUpdate\", function(self, elapsed)\n"
               "  elapsedTotal = elapsedTotal + elapsed\n"
               "  text:SetAlpha(0.65 + 0.35 * math.abs(math.sin(elapsedTotal * 2)))\n"
               "end)\n")
def custom_element(x=860, y=480, w=200, h=90):
    return [param("Custom Element", "rounded", x, y, x + w, y + h, rgb("#1A2330"), ACCENT, 1.5, radius=10,
                  props={"role": "custom", "code": CUSTOM_CODE}, grad=panel_grad(y, y + h, 0.9))]

# ================================================================== windows
def window(x, y, w, h, title, settings=False):
    L = [plate("Window", make_shape("rounded", x, y, x + w, y + h, radius=12), y, y + h, o=0.97)]
    L[-1]["props"].update({"shape.kind": "rounded", "shape.radius": "12"})
    L.append(shape("Title Bar", poly((x + 10, y + 8), (x + w - 10, y + 8), (x + w - 10, y + 46), (x + 34, y + 46), (x + 10, y + 26)), rgb("#1B2531"), PANEL_EDGE, 1.2,
                   grad=grad_h(rgb("#2D4560"), rgb("#18212B"), x, x + w)))
    L.append(stroke("Title Light", Path().pt(x + 34, y + 46).pt(x + w - 10, y + 46).nodes(closed=False), ACCENT, 2.0))
    L.append(text("Title Text", x + 40, y + 10, x + w - 60, y + 44, title, 18, "LEFT"))
    L += button("Close Button", x + w - 44, y + 14, x + w - 18, y + 40, rgb("#A83A3A"), "X", 12, kind="circle")
    if settings:
        L.append(shape("Sidebar", rect(x + 12, y + 58, x + 180, y + h - 64), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(y + 58, y + h - 64)))
        items = ["Unit Frames", "Bars", "Maps", "Widgets", "General"]
        for i, it in enumerate(items):
            yy = y + 70 + i * 38
            if i == 0:
                L.append(shape("Sidebar Selected", poly((x + 18, yy), (x + 168, yy), (x + 178, yy + 15), (x + 168, yy + 30), (x + 18, yy + 30)), rgb("#2A4058"), ACCENT, 1.2,
                               grad=grad_h(rgb("#35577A"), rgb("#1E2C3B"), x + 18, x + 178)))
            L.append(text("Sidebar %s" % it, x + 28, yy + 2, x + 168, yy + 28, it, 13, "LEFT", WHITE if i == 0 else SUB))
        L.append(shape("Content Panel", rect(x + 190, y + 58, x + w - 12, y + h - 64), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(y + 58, y + h - 64, 0.8)))
        L.append(text("Content Heading", x + 204, y + 66, x + w - 24, y + 92, "Unit Frames", 16, "LEFT", LEVEL))
        L += button("OK Button", x + w - 236, y + h - 50, x + w - 130, y + h - 16, rgb("#2E7D4F"), "OK", 13)
        L += button("Cancel Button", x + w - 120, y + h - 50, x + w - 14, y + h - 16, rgb("#4A5260"), "Cancel", 13)
    else:
        L.append(shape("Content Panel", rect(x + 12, y + 58, x + w - 12, y + h - 12), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(y + 58, y + h - 12, 0.8)))
    return L

# Blizzard windows a skin parent can cover (contract 0.4, section 3): type, title, usual Blizzard size (w, h).
# The addon stretches the skin over the Blizzard window, so the aspect is what matters. skin.frame stays empty:
# the exporter fills the default frame names for the type.
WINDOW_SKINS = [
    ("Game Menu", "Game Menu", 200, 300), ("Character Window", "Character", 338, 424), ("Spellbook", "Spellbook", 338, 424),
    ("Talents", "Talents", 384, 512), ("Legacy Window", "Legacy", 400, 300), ("Quest Log", "Quest Log", 384, 512),
    ("Social Window", "Social", 338, 424), ("Guild Window", "Guild & Communities", 814, 426), ("Group Finder", "Group Finder", 563, 428),
    ("PvP Window", "Player vs. Player", 563, 428), ("Collections", "Collections", 703, 606), ("Achievements", "Achievements", 768, 500),
    ("Calendar", "Calendar", 680, 520), ("Bank", "Bank", 386, 434), ("Mail", "Mail", 338, 424),
    ("Merchant", "Merchant", 338, 424), ("Auction House", "Auction House", 800, 538), ("Trade", "Trade", 338, 424),
    ("Gossip", "Gossip", 338, 424), ("Quest Dialog", "Quest", 338, 424), ("Loot Window", "Loot", 200, 250),
    ("Professions", "Professions", 384, 512), ("Macros", "Macros", 338, 424), ("Game Settings", "Options", 1000, 700),
    ("Dungeon Journal", "Dungeon Journal", 800, 496), ("Dressing Room", "Dressing Room", 338, 424), ("Inspect", "Inspect", 338, 424),
    ("Help", "Help", 640, 512), ("Stable", "Stable", 338, 424), ("Trainer", "Trainer", 338, 424),
]

def window_skin(x, y, w, h, title):
    """A window skin (drawn outside the page): the plate, a title bar with the title, a lit edge, a "Close"
    decoration (the Blizzard close button stays on top of it) and the inset where the Blizzard content sits."""
    th = 22 if h < 320 else 26
    L = [plate("Background", make_shape("rounded", x, y, x + w, y + h, radius=10), y, y + h, o=0.97)]
    L[-1]["props"].update({"shape.kind": "rounded", "shape.radius": "10"})
    L.append(shape("Title Bar", poly((x + 6, y + 5), (x + w - 6, y + 5), (x + w - 6, y + 5 + th), (x + 24, y + 5 + th), (x + 6, y + 5 + th - 12)),
                   rgb("#1B2531"), PANEL_EDGE, 1.2, grad=grad_h(rgb("#2D4560"), rgb("#18212B"), x, x + w)))
    L.append(stroke("Title Light", Path().pt(x + 24, y + 5 + th).pt(x + w - 6, y + 5 + th).nodes(closed=False), ACCENT, 1.5))
    L.append(text("Title Text", x + 28, y + 6, x + w - 34, y + 4 + th, title, 13, "LEFT"))
    L.append(param("Close", "circle", x + w - 27, y + 8, x + w - 9, y + 26, rgb("#A83A3A"), darker(rgb("#A83A3A"), 0.5), 1.2,
                   grad=grad_v(lighter(rgb("#A83A3A"), 0.25), darker(rgb("#A83A3A"), 0.25), y + 8, y + 26)))
    L.append(shape("Content Inset", rect(x + 8, y + th + 12, x + w - 8, y + h - 8), rgb("#0E131A"), rgb("#222C38"), 1.0,
                   grad=panel_grad(y + th + 12, y + h - 8, 0.7)))
    return L

# ================================================================== icons
def portrait_icon(kind, unit="player", s=96):
    return portrait("Portrait", kind, 0, 0, s, s, unit, ring_w=5)
def rare_crest(cx, cy, s, unit): return elite_crest("Rare Icon", cx, cy, s, unit, color=rgb("#D5DCE6"), edge=rgb("#5E6B7A"))
def boss_icon(cx, cy, s, unit):
    """A spiked crown in red and gold."""
    p = Path().pt(cx - s, cy + s * 0.7).pt(cx - s, cy - s * 0.45).pt(cx - s * 0.55, cy - s * 0.05).pt(cx - s * 0.35, cy - s * 0.95)
    p.pt(cx, cy - s * 0.25).pt(cx + s * 0.35, cy - s * 0.95).pt(cx + s * 0.55, cy - s * 0.05).pt(cx + s, cy - s * 0.45).pt(cx + s, cy + s * 0.7)
    p.curve((cx + s * 0.5, cy + s * 0.95), (cx - s * 0.5, cy + s * 0.95), (cx - s, cy + s * 0.7))
    return shape("Boss Icon", p.nodes(), rgb("#D2402F"), rgb("#4A0E08"), 1.5, props={"role": "elite", "elite.unit": unit},
                 grad=grad_v(rgb("#F4C15C"), rgb("#B0281E"), cy - s, cy + s, mid=(0.45, rgb("#E26A3A"), 1.0)))

# ================================================================== the catalogue
UNIT_TYPE = {"player": "Player Frame", "target": "Target Frame", "targettarget": "Target of Target Frame", "focus": "Focus Frame",
             "focustarget": "Focus Target Frame", "pet": "Pet Frame"}
UNIT_LABEL = {"player": "Player", "target": "Target", "focus": "Focus", "pet": "Pet"}
def at(layers, x, y):
    """Puts the layers' top-left corner at (x, y)."""
    l, t, r, b = bounds(layers); return moved(layers, x - l, y - t)
def target_of(layers, unit="target"):
    l, t, r, b = bounds(layers); return retarget(mirrored(layers, (l + r) / 2), "player", unit)

# the four ready-made player/target families: make(unit, elite, xp) -> layers (target frames are these mirrored)
PLAYER_TARGET = [
    ("Blade", lambda u, e, x: blade_frame(u, e, full=True, xp=x)),
    ("Arc", lambda u, e, x: arc_full(u, e, xp=x)),
    ("Skewed", lambda u, e, x: skewed_frame(u, e, "full", xp=x)),
    ("Circled", lambda u, e, x: circled_frame(u, e, "full", xp=x)),
]

def catalogue():
    import make_full_uis as U    # the complete UIs' family pieces (imported here: make_full_uis imports this file)
    C = []   # (path, parent name, frame type, parent props, layers)
    def add(path, name, ftype, layers, insert="parent", **props):
        P = {"element.insert": insert}; P.update({k.replace("_", "."): v for k, v in props.items()}); C.append((path, name, ftype, P, color_auto(layers)))

    # ---- 1 Frames
    F = "1 Frames/1 Unit Frames/"
    for k, (style, make) in enumerate(PLAYER_TARGET):
        pl = make("player", False, True); tg = make("player", True, False)
        add(F + "%02d Player Frame - %s" % (2 * k + 1, style), "Player Frame", "Player Frame", at(pl, 930 - (bounds(pl)[2] - bounds(pl)[0]), 680))
        add(F + "%02d Target Frame - %s" % (2 * k + 2, style), "Target Frame", "Target Frame", at(target_of(tg), 990, 680))
    add(F + "09 Target of Target", "Target of Target", "Target of Target Frame", at(target_of(shard_frame("player", elite=False), "targettarget"), 1280, 880))
    add(F + "10 Focus Frame", "Focus Frame", "Focus Frame", at(scaled(blade_frame("focus", elite=True), 0.78), 300, 440))
    add(F + "11 Focus Target", "Focus Target", "Focus Target Frame", at(shard_frame("focustarget", elite=True), 330, 560))
    add(F + "12 Pet Frame", "Pet Frame", "Pet Frame", at(pet_frame("pet"), 430, 900))
    # the frames of the complete UIs (sUIte 0.5): the player with its cast bar, stance buttons and slim XP bar inside,
    # the target with its cast bar inside; names follow the names.format setting
    for k, Fm in enumerate(U.FAMILIES):
        fr = U.frames(Fm)
        def fam(layers): return U.name_setting(U.recolor(layers, {ACCENT: Fm.accent}) if Fm.accent != ACCENT else layers)
        add(F + "%02d Player Frame - %s (cast, stance and XP inside)" % (13 + 2 * k, Fm.name), "Player Frame", "Player Frame",
            fam(at(U.player_uf(Fm, fr["player"]), U.PLAYER_X, U.UF_TOP)), unit="player")
        add(F + "%02d Target Frame - %s (cast inside)" % (14 + 2 * k, Fm.name), "Target Frame", "Target Frame",
            fam(U.right_at(fr["target"], U.TARGET_XR, U.UF_TOP)), unit="target")
    G = "1 Frames/2 Group Frames/"
    # A group parent is ONE cell: the addon builds it once per unit (party/boss/arena in a column, raid in columns of 5).
    add(G + "1 Party Frames (one cell, 4 members)", "Party Frames", "Party Frames", at(party_cell("party1", 0, 0), 20, 300), group_count="4")
    add(G + "2 Raid Frames (one cell, 40 members)", "Raid Frames", "Raid Frames", at(raid_frames(1, 1, title=False), 20, 520), group_count="40", group_when="raid")
    for k, style in enumerate(["Blade", "Arc", "Skewed", "Circled"]):
        add(G + "%d Raid Frames - %s (compact cell)" % (k + 3, style), "Raid Frames", "Raid Frames", at(RAID_CELLS[style](), 20, 520),
            group_count="40", group_when="raid")
    add(G + "7 Boss Frames (one cell, 4 bosses)", "Boss Frames", "Boss Frames", at(boss_cell(1, 0, 0), 1560, 250), group_count="4")
    add(G + "8 Arena Frames (one cell, 3 enemies)", "Arena Frames", "Arena Frames", at(arena_cell(1, 0, 0), 1600, 560), group_count="3")

    # ---- 2 Bars (layers into the selected parent)
    sizes = {"Health": (260, 26), "Resource": (260, 16), "Cast": (260, 18), "Threat": (160, 10), "XP": (400, 10), "Rested XP": (400, 10), "Reputation": (400, 8)}
    ring = {"Health": (110, 12), "Resource": (110, 10), "Threat": (90, 9)}
    plan = {
        "player": [("Health", HEALTH, "health", ["Straight", "Skewed", "Chevron", "Tapered", "Blade", "Arc", "Ring", "Half Ring"]),
                   ("Resource", MANA, "power", ["Straight", "Skewed", "Chevron", "Arc", "Ring"]),
                   ("Cast", CAST, "cast", ["Straight", "Skewed", "Chevron"]),
                   ("Threat", THREAT, "threat", ["Straight", "Ring"]),
                   ("XP", XP, "xp", ["Straight", "Skewed", "Arc"]),     # rested XP is drawn inside the XP bar (bar.rested)
                   ("Reputation", REP, "reputation", ["Straight", "Skewed"])],
        "target": [("Health", HEALTH, "health", ["Straight", "Skewed", "Chevron", "Tapered", "Blade", "Arc", "Ring", "Half Ring"]),
                   ("Resource", MANA, "power", ["Straight", "Skewed", "Chevron", "Arc", "Ring"]),
                   ("Cast", CAST, "cast", ["Straight", "Skewed", "Chevron"]),
                   ("Threat", THREAT, "threat", ["Straight", "Ring"])],
        "focus": [("Health", HEALTH, "health", ["Straight", "Skewed", "Chevron", "Tapered", "Arc", "Ring"]),
                  ("Resource", MANA, "power", ["Straight", "Skewed", "Chevron", "Arc"]),
                  ("Cast", CAST, "cast", ["Straight", "Skewed", "Chevron"]),
                  ("Threat", THREAT, "threat", ["Straight", "Ring"])],
        "pet": [("Health", HEALTH, "health", ["Straight", "Skewed", "Chevron", "Arc"]),
                ("Resource", MANA, "power", ["Straight", "Skewed", "Chevron"])],
    }
    for ui, unit in enumerate(["player", "target", "focus", "pet"]):
        k = 0
        for what, color, src, kinds in plan[unit]:
            for kind in kinds:
                k += 1
                if kind in ("Ring", "Half Ring"): W, H = ring.get(what, (110, 10)); W = W if kind == "Ring" else W * 1.3
                else: W, H = sizes[what]
                label = what + (" (mana, rage, energy)" if what == "Resource" and kind == "Straight" else "")
                L = [make_bar(what + " Bar", kind, W, H, "uf.%s.%s" % (unit, src), color, props=XP_PROPS if what == "XP" else None)]
                if unit == "target" and kind not in ("Ring", "Half Ring", "Straight"):   # the target's bars point the other way
                    L = mirrored(L, W / 2)
                add("2 Bars/%d %s/%02d %s - %s" % (ui + 1, UNIT_LABEL[unit], k, label, kind), UNIT_LABEL[unit], UNIT_TYPE[unit], at(L, 100, 100), insert="layers")

    # template bars: not drawn themselves; the quest list / aura / meter of the same parent clones them per row
    for k, Fm in enumerate(U.FAMILIES):
        for j, (what, src, col) in enumerate((("Quest Progress", "quest.progress", Fm.accent), ("Aura Time", "aura.time", mix(Fm.accent, MANA, 0.35)),
                                              ("Meter Row", "meter.row", Fm.accent))):
            add("2 Bars/5 Row Templates/%d%d %s Bar - %s" % (j + 1, k + 1, what, Fm.name), "Templates", "Custom",
                [Fm.tbar(what + " Bar", 100, 100, 300, 114 if j == 0 else 120, src, col, props={"bar.bg": "1"}, curved=(src != "meter.row"))], insert="layers")

    # ---- 3 Texts (layers)
    def t(path, name, value, w, h, size, align="LEFT", color=WHITE):
        add("3 Texts/" + path, "Texts", "Custom", [text(name, 100, 100, 100 + w, 100 + h, value, size, align, color)], insert="layers")
    t("0 Normal Text Field", "Text", "Text", 160, 22, 14, "LEFT")
    u = "player"
    T = "1 Unit/"
    t(T + "01 Name Text", "Name Text", tok(u, "name"), 220, 22, 16)
    t(T + "02 Guild Text", "Guild Text", tok(u, "guild"), 200, 16, 11, color=SUB)
    t(T + "03 Level Text", "Level Text", tok(u, "level"), 40, 22, 14, "CENTER", LEVEL)
    t(T + "04 Class and Race Text", "Class Text", tok(u, "race") + " " + tok(u, "class"), 180, 18, 12, color=SUB)
    t(T + "05 Health # Text", "Health Text", tok(u, "health"), 160, 20, 13, "RIGHT")
    t(T + "06 Health % Text", "Health Percent", tok(u, "health.percent"), 60, 20, 13, "CENTER")
    t(T + "07 Health # and % Text", "Health Text", tok(u, "health.full"), 200, 20, 13, "RIGHT")
    t(T + "08 Health with Heal and Shield Text", "Health Text", health_heal_text(u), 220, 20, 13, "RIGHT")
    t(T + "09 Health % with Heal and Shield Text", "Health Percent", tok(u, "health.percent") + " ( " + tok(u, "heal.percent") + " " + tok(u, "absorb.percent") + " )", 160, 20, 13, "CENTER")
    t(T + "10 Health Missing Text", "Health Missing", tok(u, "health.deficit"), 80, 20, 13, "RIGHT", rgb("#FF6B6B"))
    t(T + "11 Resource # Text", "Resource Text", tok(u, "power"), 140, 18, 12, "RIGHT", rgb("#CFE0FF"))
    t(T + "12 Resource % Text", "Resource Percent", tok(u, "power.percent"), 60, 18, 12, "CENTER", rgb("#CFE0FF"))
    t(T + "13 Resource # and % Text", "Resource Text", tok(u, "power.full"), 180, 18, 12, "RIGHT", rgb("#CFE0FF"))
    t(T + "14 XP # Text", "XP Text", tok(u, "xp"), 160, 16, 11, "CENTER", rgb("#E2CCFF"))
    t(T + "15 XP % Text", "XP Percent", tok(u, "xp.percent"), 60, 16, 11, "CENTER", rgb("#E2CCFF"))
    t(T + "16 Rested XP Text", "Rested XP Text", tok(u, "xp.rested"), 80, 16, 11, "CENTER", rgb("#BFD5FF"))
    t(T + "16a Rested XP % Text", "Rested XP Percent", tok(u, "xp.rested.percent"), 60, 16, 11, "CENTER", rgb("#BFD5FF"))
    t(T + "16b XP # % and Rested # % Text", "XP Text", xp_text(), 230, 16, 11, "CENTER", rgb("#E2CCFF"))
    t(T + "17 Cast Name Text", "Cast Name Text", tok(u, "cast"), 180, 18, 13)
    t(T + "18 Cast Time Text", "Cast Time Text", tok(u, "cast.time"), 50, 18, 12, "RIGHT")
    t(T + "19 Threat % Text", "Threat Text", tok(u, "threat"), 60, 18, 12, "CENTER", rgb("#FFB4A8"))
    t(T + "20 Combo Points Text", "Combo Points Text", tok(u, "combo"), 30, 24, 18, "CENTER", ENERGY)
    t(T + "21 Gold Text", "Gold Text", tok(u, "money"), 120, 18, 12, "RIGHT", LEVEL)
    Q = "2 Quest and Map/"
    t(Q + "1 Quest Name Text", "Quest Name Text", "{quest.title}", 220, 20, 14, "LEFT", LEVEL)
    t(Q + "2 Quest Objective Text", "Quest Objective Text", "- {quest.objective}", 240, 18, 12, "LEFT", rgb("#E6EDF3"))
    t(Q + "3 Quest Count Text", "Quest Count Text", "{quest.count}", 60, 18, 12, "RIGHT", SUB)
    t(Q + "4 Zone Text", "Zone Text", "{map.zone}", 160, 20, 14, "CENTER", LEVEL)
    t(Q + "5 Subzone Text", "Subzone Text", "{map.subzone}", 160, 18, 12, "CENTER", SUB)
    t(Q + "6 Coordinates Text", "Coordinates Text", "{map.coords}", 90, 18, 12, "CENTER", SUB)
    S = "3 System/"
    t(S + "1 Clock Text", "Clock Text", "{clock.time}", 60, 22, 16, "CENTER")
    t(S + "2 Date Text", "Date Text", "{clock.date}", 60, 18, 12, "CENTER", SUB)
    t(S + "3 FPS Text", "FPS Text", "{system.fps}", 60, 18, 12, "CENTER", SUB)
    t(S + "4 Latency Text", "Latency Text", "{system.latency}", 60, 18, 12, "CENTER", SUB)
    t(S + "5 Bag Slots Text", "Bag Slots Text", "{bags.free}", 60, 18, 12, "CENTER", SUB)
    t(S + "6 Chat Last Message Text", "Chat Text", "{chat.channel} {chat.last}", 300, 18, 12, "LEFT", rgb("#FFD7A0"))
    t(S + "7 Damage Meter DPS Text", "DPS Text", "{meter.dps}", 80, 18, 12, "RIGHT")

    # ---- 4 Icons & Portraits (layers)
    I = "4 Icons and Portraits/"
    for k, (label, kind) in enumerate([("Circle", "circle"), ("Circle-square DR", "circlesquare.dr"), ("Circle-square DL", "circlesquare.dl"),
                                       ("Circle-square UL", "circlesquare.ul"), ("Circle-square UR", "circlesquare.ur"), ("Squircle", "squircle"), ("Square", "square")]):
        add(I + "%d Portrait (%s)" % (k + 1, label), "Player", "Custom", at(portrait_icon(kind), 100, 100), insert="layers")
    add(I + "8 Elite Icon", "Target", "Custom", [elite_crest("Elite Icon", 120, 120, 20, "target")], insert="layers")
    add(I + "9 Rare Icon", "Target", "Custom", [rare_crest(120, 120, 20, "target")], insert="layers")
    add(I + "10 Boss Icon", "Target", "Custom", [boss_icon(120, 120, 18, "target")], insert="layers")

    # ---- 5 Widgets (new parents)
    W = "5 Widgets/"
    M = W + "1 Maps/"
    add(M + "1 Mini Map - Circle", "Mini Map", "Mini Map", minimap("circle"))
    add(M + "2 Mini Map - Square", "Mini Map", "Mini Map", minimap("square"))
    add(M + "3 Mini Map - Squircle", "Mini Map", "Mini Map", minimap("squircle"))
    add(M + "4 Mini Map - Rounded", "Mini Map", "Mini Map", minimap("rounded"))
    add(M + "5 Detached Mini Map", "Detached Mini Map", "Detached Mini Map", detached_minimap())
    add(M + "6 World Map", "Map", "Map", world_map())
    for k, Fm in enumerate(U.FAMILIES):   # quest list with progress bars (quest.bars) and the family's quest.progress template
        add(W + "2 Quest Tracker/%d Quest Tracker - %s" % (k + 1, Fm.name), "Quest Tracker", "Quest Tracker",
            U.recolor(U.quest_tracker(Fm, 1600, 280, 1840, 720), {ACCENT: Fm.accent}))
    add(W + "3 Chat", "Chat", "Chat Widget", chat())
    B = W + "4 Bars/"
    # one actionbar layer per Blizzard bar (actionbar.bar), no parent-level actionbar.count
    add(B + "01 Action Bars (bar 1)", "Action Bars", "Action Bars", action_bars(1))
    add(B + "02 Action Bars (bars 1, 2, 3)", "Action Bars", "Action Bars", action_bars(3))
    add(B + "03 Side Action Bars (bars 4 and 5)", "Side Action Bars", "Action Bars",
        [actionbar_layer("Action Bar 5", 1818, 300, 1864, 852, 5, 12, 12), actionbar_layer("Action Bar 4", 1868, 300, 1914, 852, 4, 12, 12)])
    # sUIte 0.6: the pet bar only with a pet, the stance bar only with stances/forms (collapse: the layer is removed
    # and the layers below it move up)
    add(B + "04 Pet Bar (only with a pet)", "Pet Bar", "Pet Bar", [with_collapse(actionbar_layer("Pet Bar", 684, 940, 995, 972, "pet", 10), "nopet")])
    add(B + "05 Stance Bar (only with stances or forms)", "Stance Bar", "Stance Bar", [with_collapse(actionbar_layer("Stance Bar", 1010, 940, 1259, 972, "stance", 8), "nostance")])
    add(B + "06 Micro Menu", "Micro Menu", "Micro Menu", micro_menu())
    add(B + "07 Bag Bar", "Bag Bar", "Bag Bar", bags())
    add(B + "08 Cast Bar", "Cast Bar", "Cast Bar", cast_bar())
    # (no separate XP Bar parent since sUIte 0.6: the one XP bar lives inside the Player Frame; see 1 Frames and 2 Bars/1 Player)
    add(B + "10 Reputation Bar", "Reputation Bar", "Reputation Bar", rep_bar())
    for k, Fm in enumerate(U.FAMILIES):   # Elkano's Buff Bars style: rows top to bottom, icon beside, aura.time template
        add(B + "%d Buffs - Bars, %s (12 rows)" % (11 + k, Fm.name), "Buffs", "Buff Bar", U.aura_bars(Fm, "Buffs", 1478, 8, 1712, 12, 20))
        add(B + "%d Debuffs - Bars, %s (8 rows)" % (15 + k, Fm.name), "Debuffs", "Debuff Bar", U.aura_bars(Fm, "Debuffs", 1234, 8, 1468, 8, 22, debuff=True))
    icons = aura_row("Buffs", 1380, 10, 12, 24); icons[0]["props"]["aura.style"] = "icons"
    add(B + "19 Buffs - Icons (row of 12)", "Buffs", "Buff Bar", icons)
    icons = aura_row("Debuffs", 1456, 56, 8, 28, debuff=True); icons[0]["props"]["aura.style"] = "icons"
    add(B + "20 Debuffs - Icons (row of 8)", "Debuffs", "Debuff Bar", icons)
    MT = W + "5 Meters/"
    # ONE meter for everything: click its title in game for damage, DPS, taken, healing, HPS, mitigation, utility,
    # movement impaired (meter.mode is only the default); rows are cloned from its meter.row template
    for k, Fm in enumerate(U.FAMILIES):
        add(MT + "%d Meter - %s" % (k + 1, Fm.name), "Meter", "Damage Meter", U.recolor(U.meter_panel(Fm, "Meter", *U.METER_BOX), {ACCENT: Fm.accent}))
    for k, Fm in enumerate(U.FAMILIES):   # threat under the target frame, shown with a target (threat.show)
        add(MT + "%d Threat - %s (under the target)" % (5 + k, Fm.name), "Threat", "Threat Meter",
            U.recolor(U.threat_widget(Fm, U.TARGET_XR - 300, 868, U.TARGET_XR), {ACCENT: Fm.accent}), show_when="target")
    add(MT + "9 Threat Gauge", "Threat Gauge", "Threat Meter", threat_gauge(), show_when="target")
    add(W + "6 Clock", "Clock", "Clock", clock())

    # ---- 6 Windows
    # the Settings Window is the master of the look: every style part, a page per section with working controls bound
    # to every setting; drawn outside the page (hidden until opened), like the one-bag Bag Window
    for k, Fm in enumerate(U.FAMILIES):
        add("6 Windows/1 Settings Window/%d Settings Window - %s" % (k + 1, Fm.name), "Settings Window", "Settings Window",
            U.recolor(U.settings_window(Fm, 2000, 100, U.SETTINGS_W, U.SETTINGS_H), {ACCENT: Fm.accent}),
            settings_sections=";".join(U.SETTINGS_SECTIONS), settings_links="", stack_level="1", stretch="none")
        add("6 Windows/2 Bag Window/%d Bag Window - %s (one-bag)" % (k + 1, Fm.name), "Bag Window", "Bag Window",
            U.recolor(U.bag_window(Fm, 2000, 100, U.BAG_W, U.BAG_H), {ACCENT: Fm.accent}), stack_level="2", stretch="scroll")
    add("6 Windows/3 Custom Window", "Custom Window", "Custom Window", window(710, 300, 500, 380, "Window"))
    # window skins: drawn outside the page (hidden until the Blizzard window opens; the addon stretches them over it)
    for k, (wtype, title, ww, wh) in enumerate(WINDOW_SKINS):
        add("6 Windows/4 Window Skins/%02d %s" % (k + 1, wtype), wtype, wtype, window_skin(2000, 100, ww, wh, title), stack_level="3", stretch="fit")

    # ---- 7 Shapes (layers)
    SH = "7 Shapes/"
    shp = [("Square", "square", 100, 100), ("Rectangle", "rect", 200, 100), ("Rounded Rectangle", "rounded", 200, 80), ("Squircle", "squircle", 120, 120),
           ("Recle", "recle", 200, 60), ("Oval", "oval", 180, 110), ("Circle", "circle", 110, 110), ("Star", "star", 120, 120),
           ("Circle-square DR", "circlesquare.dr", 110, 110), ("Circle-square DL", "circlesquare.dl", 110, 110),
           ("Circle-square UL", "circlesquare.ul", 110, 110), ("Circle-square UR", "circlesquare.ur", 110, 110)]
    for k, (label, kind, w, h) in enumerate(shp):
        lab = label + (" (5 points)" if kind == "star" else "")
        add(SH + "%02d %s" % (k + 1, lab), "Shapes", "Custom", [param(label, kind, 100, 100, 100 + w, 100 + h, SHAPE_FILL, lighter(SHAPE_FILL, 0.3), 1.5, radius=12,
                                                                    grad=grad_v(lighter(SHAPE_FILL, 0.15), darker(SHAPE_FILL, 0.3), 100, 100 + h))], insert="layers")
    extra = [("Parallelogram", poly((130, 100), (330, 100), (300, 160), (100, 160))),
             ("Chevron", poly((100, 100), (280, 100), (310, 130), (280, 160), (100, 160), (130, 130))),
             ("Hexagon", poly((125, 100), (215, 100), (240, 143), (215, 186), (125, 186), (100, 143))),
             ("Arc Band", arc_band(200, 300, 150, 180, 235, 305)[0]),
             ("Ring (C shape)", arc_band(160, 160, 44, 60, 135, 405)[0])]
    for k, (label, nodes) in enumerate(extra):
        add(SH + "%02d %s" % (len(shp) + 1 + k, label), "Shapes", "Custom", [shape(label, nodes, SHAPE_FILL, lighter(SHAPE_FILL, 0.3), 1.5)], insert="layers")
    add(SH + "%02d Line" % (len(shp) + len(extra) + 1), "Shapes", "Custom", [stroke("Line", Path().pt(100, 100).pt(300, 100).nodes(closed=False), rgb("#C8CDD2"), 3.0)], insert="layers")
    add(SH + "%02d Curved Line" % (len(shp) + len(extra) + 2), "Shapes", "Custom",
        [stroke("Curved Line", Path().pt(100, 140).curve((160, 80), (240, 80), (300, 140)).nodes(closed=False), rgb("#C8CDD2"), 3.0)], insert="layers")

    # ---- 8 Custom
    add("8 Custom/1 Custom Element", "Custom Element", "Custom Element", custom_element())
    add("8 Custom/2 Custom Code Layer", "Custom", "Custom", custom_element(100, 100, 160, 60), insert="layers")
    return C

MANIFEST = "generated_by_make_elements.txt"   # the files this script wrote last time (the menu ignores non-.suiDoc files)
def clean(out):
    """Deletes what this script wrote last time (listed in the manifest) and folders left empty. Files you added stay."""
    m = os.path.join(out, MANIFEST)
    if not os.path.isfile(m): return
    for rel in open(m, encoding="utf-8").read().splitlines():
        f = os.path.join(out, *rel.split("/"))
        if rel.endswith(".suiDoc") and os.path.isfile(f): os.remove(f)
    for root, dirs, files in os.walk(out, topdown=False):
        if root != out and not os.listdir(root): os.rmdir(root)

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "elements")
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import suidoc
    clean(out)
    count = 0; written = []
    for path, name, ftype, props, layers in catalogue():
        assert path.count("/") <= 3
        assert not any(c in path for c in ':*?"<>|\\'), path + ": a character Windows can't use in a file name"
        b = build_doc(name, ftype, props, layers); d = suidoc.parse(b); assert d["end"] == len(b)
        for L in layers:
            if L["kind"] == ACTION: assert L.get("line") and len(L["line"]) >= 2, path + ": bar without a Pathing line"
        f = os.path.join(out, *path.split("/")) + ".suiDoc"; os.makedirs(os.path.dirname(f), exist_ok=True)
        open(f, "wb").write(b); count += 1; written.append(path + ".suiDoc")
    open(os.path.join(out, MANIFEST), "w", encoding="utf-8").write("\n".join(written) + "\n")
    print("wrote", count, "elements to", os.path.abspath(out))
