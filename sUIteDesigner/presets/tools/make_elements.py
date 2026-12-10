# Writes the Element menu catalogue: presets/elements/<Group>/<Entry>.suiDoc.
# Run from this folder:  python make_elements.py ../elements
#
# Each file is a small design with one parent. The designer's Element button reads these folders
# every time its menu opens:
#   - Groups whose name contains "Frame" or "Window" add a whole new parent, named after the entry.
#   - Every other group adds its layers to the selected parent. If that parent is still a
#     "Custom" frame, it takes the file's frame type (so "Player HP Bar" makes it a Player Frame).
# Digits and a space at the start of a folder or file name only set the menu order.
#
# Names matter: the exporter reads layer names to decide what a layer is.
#   "... Bar" with Health/HP, Resource/Mana/Power, XP  -> a bar (Action Layer)
#   "Name Text", "Level Text", "Health Number", "Health Percent", ... -> a text (FontString)
#   anything else -> a picture
import math, os, shutil, struct, sys

def rgb(r, g, b): return r | g << 8 | b << 16
def darker(c, f=0.55): return rgb(int((c & 255) * f), int((c >> 8 & 255) * f), int((c >> 16 & 255) * f))
def s16(t): return struct.pack("<I", len(t)) + t.encode("utf-16-le")

HEALTH = rgb(40, 200, 60); POWER = rgb(40, 110, 230); XP = rgb(150, 70, 210)
PANEL = rgb(18, 22, 28); EDGE = rgb(60, 70, 85); TEXTBOX = rgb(235, 215, 150)
WINDOW = rgb(24, 28, 36); TITLE = rgb(52, 62, 80); CONTENT = rgb(32, 38, 48); TAB = rgb(44, 52, 66); TAB_ON = rgb(64, 78, 98)
CLOSE = rgb(150, 50, 50); OK = rgb(40, 110, 70); CANCEL = rgb(70, 74, 84); CHAT = rgb(16, 20, 26); INPUT = rgb(45, 52, 64)
SHAPE = rgb(70, 90, 110)
VISUAL, ACTION = 3, 4   # tree kinds: 1 Parent, 3 Visual Layer, 4 Action Layer

STRAIGHT, PREV, NEXT, EXCL = 0, 1, 2, 3   # path point types
def straight(pts): return [(STRAIGHT, x, y, x, y, x, y) for x, y in pts]

# ---- one layer = one shape
def box(name, x0, y0, x1, y1, fill, kind=VISUAL):
    return dict(name=name, kind=kind, type=6, closed=1, filled=1, fill=fill, stroke=darker(fill), width=2.0,
                nodes=straight([(x0, y0), (x1, y0), (x1, y1), (x0, y1)]))
def bar(name, x0, y0, x1, y1, fill): return box(name, x0, y0, x1, y1, fill, ACTION)
def text(name, x0, y0, x1, y1):
    # A text is an outlined box: the exporter turns it into a FontString of the same size, so it needs no picture.
    d = box(name, x0, y0, x1, y1, PANEL); d.update(filled=0, stroke=TEXTBOX, width=1.0); return d
def panel(name, x0, y0, x1, y1, fill=PANEL):
    d = box(name, x0, y0, x1, y1, fill); d["stroke"] = EDGE; return d
def rounded(name, x0, y0, x1, y1, r, fill):
    k = r * 0.5523   # Bezier handle length for a quarter circle
    def corner(ax, ay, aox, aoy, bx, by, bix, biy):   # straight edge ends at a, curve to b
        return [(NEXT, ax, ay, ax, ay, aox, aoy), (PREV, bx, by, bix, biy, bx, by)]
    n = corner(x1 - r, y0, x1 - r + k, y0, x1, y0 + r, x1, y0 + r - k) + \
        corner(x1, y1 - r, x1, y1 - r + k, x1 - r, y1, x1 - r + k, y1) + \
        corner(x0 + r, y1, x0 + r - k, y1, x0, y1 - r, x0, y1 - r + k) + \
        corner(x0, y0 + r, x0, y0 + r - k, x0 + r, y0, x0 + r - k, y0)
    return dict(name=name, kind=VISUAL, type=6, closed=1, filled=1, fill=fill, stroke=darker(fill), width=2.0, nodes=n)
def circle(name, cx, cy, r, fill):
    k = r * 0.5523
    pts = [(cx, cy - r, -k, 0), (cx + r, cy, 0, -k), (cx, cy + r, k, 0), (cx - r, cy, 0, k)]
    n = [(EXCL, x, y, x + dx, y + dy, x - dx, y - dy) for x, y, dx, dy in pts]
    return dict(name=name, kind=VISUAL, type=6, closed=1, filled=1, fill=fill, stroke=darker(fill), width=2.0, nodes=n)
def line(name, x0, y0, x1, y1, color):
    return dict(name=name, kind=VISUAL, type=2, closed=0, filled=0, fill=color, stroke=color, width=3.0,
                nodes=straight([(x0, y0), (x1, y1)]))

def doc(parent_name, parent_type, layers):
    """Builds a .suiDoc (format 4, see build/src/Document.cpp) with one parent holding the layers."""
    objs = b""; tree = struct.pack("<QQIH", 1, 0, 1, 1) + s16(parent_name) + s16(parent_type)
    for i, L in enumerate(layers):
        node = 2 + 2 * i; oid = node + 1; nodes = L["nodes"]
        o = struct.pack("<QIII", oid, L["type"], L["stroke"], L["fill"]) + bytes([L["filled"], 1, 0]) + struct.pack("<d", L["width"])
        o += struct.pack("<iQQI", 0, 1, node, len(nodes)) + b"".join(struct.pack("<dd", n[1], n[2]) for n in nodes)
        o += struct.pack("<I", 0) + bytes([L["closed"]]) + struct.pack("<I", len(nodes))
        o += b"".join(struct.pack("<Idddd", n[0], n[3], n[4], n[5], n[6]) for n in nodes)
        objs += o
        typ = "Action Layer" if L["kind"] == ACTION else "Visual Layer"
        tree += struct.pack("<QQIH", node, 1, L["kind"], 1) + s16(L["name"]) + s16(typ)
    return b"SUITEDOC" + struct.pack("<II", 4, len(layers)) + objs + struct.pack("<I", 1 + len(layers)) + tree

# ---- unit frames: background, name, level, bars and the numbers on them
def unit_frame(x, y, w, level=True, resource_number=True):
    L = [panel("Background", x, y, x + w, y + 84), text("Name Text", x + 10, y + 6, x + w - (52 if level else 10), y + 24)]
    if level: L.append(text("Level Text", x + w - 46, y + 6, x + w - 10, y + 24))
    L += [bar("Health Bar", x + 10, y + 28, x + w - 10, y + 56, HEALTH), text("Health Number", x + 10, y + 32, x + w - 10, y + 52),
          bar("Resource Bar", x + 10, y + 60, x + w - 10, y + 76, POWER)]
    if resource_number: L.append(text("Resource Number", x + 10, y + 61, x + w - 10, y + 75))
    return L
def small_frame(x, y, w):
    return [panel("Background", x, y, x + w, y + 56), text("Name Text", x + 8, y + 5, x + w - 8, y + 19),
            bar("Health Bar", x + 8, y + 22, x + w - 8, y + 40, HEALTH), bar("Resource Bar", x + 8, y + 43, x + w - 8, y + 51, POWER)]

def settings_window(x, y):
    w, h = 600, 600
    return [panel("Window", x, y, x + w, y + h, WINDOW), box("Title Bar", x, y, x + w, y + 38, TITLE),
            box("Close Button", x + w - 34, y + 6, x + w - 8, y + 32, CLOSE),
            box("Tab 1", x + 12, y + 50, x + 132, y + 78, TAB_ON), box("Tab 2", x + 138, y + 50, x + 258, y + 78, TAB),
            box("Tab 3", x + 264, y + 50, x + 384, y + 78, TAB), panel("Content Panel", x + 12, y + 78, x + w - 12, y + h - 64, CONTENT),
            box("OK Button", x + w - 228, y + h - 50, x + w - 128, y + h - 14, OK),
            box("Cancel Button", x + w - 116, y + h - 50, x + w - 16, y + h - 14, CANCEL)]
def chat_window(x, y):
    return [box("Chat Tab", x, y, x + 100, y + 26, TAB), panel("Chat Background", x, y + 26, x + 500, y + 288, CHAT),
            box("Input Line", x, y + 294, x + 500, y + 322, INPUT)]

# group folder -> [(file name, parent name, parent type, layers)]
CATALOGUE = {
    "1 Frames": [
        ("1 Player Unit Frame", "Player Unit Frame", "Player Frame", unit_frame(40, 40, 300)),
        ("2 Target Unit Frame", "Target Unit Frame", "Target Frame", unit_frame(420, 40, 300)),
        ("3 Focus Unit Frame", "Focus Unit Frame", "Focus Frame", unit_frame(420, 160, 240, resource_number=False)),
        ("4 Pet Unit Frame", "Pet Unit Frame", "Pet Frame", small_frame(40, 160, 200)),
    ],
    "2 Bars": [
        ("1 Player HP Bar", "Player", "Player Frame", [bar("Health Bar", 0, 0, 280, 28, HEALTH)]),
        ("2 Player Resource Bar (mana, energy, rage)", "Player", "Player Frame", [bar("Resource Bar", 0, 0, 280, 16, POWER)]),
        ("3 XP Bar", "Player", "Player Frame", [bar("XP Bar", 0, 0, 280, 10, XP)]),
        ("4 Target HP Bar", "Target", "Target Frame", [bar("Health Bar", 0, 0, 280, 28, HEALTH)]),
        ("5 Target Resource Bar", "Target", "Target Frame", [bar("Resource Bar", 0, 0, 280, 16, POWER)]),
        ("6 Focus HP Bar", "Focus", "Focus Frame", [bar("Health Bar", 0, 0, 220, 22, HEALTH)]),
        ("7 Focus Resource Bar", "Focus", "Focus Frame", [bar("Resource Bar", 0, 0, 220, 12, POWER)]),
        ("8 Pet HP Bar", "Pet", "Pet Frame", [bar("Health Bar", 0, 0, 180, 18, HEALTH)]),
        ("9 Pet Resource Bar", "Pet", "Pet Frame", [bar("Resource Bar", 0, 0, 180, 8, POWER)]),
    ],
    "3 Texts": [
        ("1 Name Text", "Texts", "Custom", [text("Name Text", 0, 0, 200, 18)]),
        ("2 Level Text", "Texts", "Custom", [text("Level Text", 0, 0, 36, 18)]),
        ("3 Health Number (3450 of 5000)", "Texts", "Custom", [text("Health Number", 0, 0, 200, 20)]),
        ("4 Health Percent", "Texts", "Custom", [text("Health Percent", 0, 0, 60, 20)]),
        ("5 Resource Number", "Texts", "Custom", [text("Resource Number", 0, 0, 200, 16)]),
        ("6 Resource Percent", "Texts", "Custom", [text("Resource Percent", 0, 0, 60, 16)]),
        ("7 XP Number", "Texts", "Custom", [text("XP Number", 0, 0, 200, 14)]),
        ("8 XP Percent", "Texts", "Custom", [text("XP Percent", 0, 0, 60, 14)]),
    ],
    "4 Windows": [
        ("1 Settings Window", "Settings Window", "Settings Window", settings_window(660, 240)),
        ("2 Chat Window", "Chat Window", "Chat Widget", chat_window(20, 672)),
    ],
    "5 Shapes": [
        ("1 Rectangle", "Shapes", "Custom", [box("Rectangle", 0, 0, 200, 100, SHAPE)]),
        ("2 Rounded Rectangle", "Shapes", "Custom", [rounded("Rounded Rectangle", 0, 0, 200, 60, 12, SHAPE)]),
        ("3 Circle", "Shapes", "Custom", [circle("Circle", 50, 50, 50, SHAPE)]),
        ("4 Line", "Shapes", "Custom", [line("Line", 0, 0, 200, 0, rgb(200, 205, 210))]),
    ],
}

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "elements")
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import suidoc
    os.makedirs(out, exist_ok=True)
    for group, entries in CATALOGUE.items():
        folder = os.path.join(out, group); os.makedirs(folder, exist_ok=True)
        for fname, pname, ptype, layers in entries:
            b = doc(pname, ptype, layers); d = suidoc.parse(b); assert d["end"] == len(b)
            open(os.path.join(folder, fname + ".suiDoc"), "wb").write(b)
            print(group, "/", fname, "->", ptype, ":", ", ".join(t["name"] for t in d["tree"][1:]))
