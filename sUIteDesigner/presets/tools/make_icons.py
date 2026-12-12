"""Writes the toolbar icons as real vector SVGs into objects/ui/icons/<name>.svg.

The designs follow the pixel sheet Vector_Icon_Sheet.svg (32 x 32 grid, white and grey on a dark button),
redrawn with straight lines, curves and round joins so they stay sharp at any size.

The designer reads these files itself (build/src/Icons.cpp). It understands this SVG subset only:
<path d> (M L H V C S Q T Z, upper and lower case), <circle>, <rect> (rx), <line>, <polyline>, <polygon>,
with fill, stroke, stroke-width, stroke-linecap, stroke-linejoin, stroke-dasharray, opacity, fill-rule.
No <g>, no transforms, no arcs. Edit the files by hand or change this script and run it again.
"""
import math
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "objects", "ui", "icons")

W = "#FFFFFF"      # main colour
G = "#A4A4A4"      # second colour (grey parts in the sheet)
D = "#4A4F55"      # dark part (the empty part of a bar)
GREEN = "#4CD964"  # Pathing start
RED = "#FF5A4E"    # Pathing end


def f(v):
    return ("%.2f" % v).rstrip("0").rstrip(".")


def pts(points):
    return " ".join(f"{f(x)},{f(y)}" for x, y in points)


def poly(points, fill=W, stroke=None, width=1.2, extra=""):
    s = f'<polygon points="{pts(points)}" fill="{fill}"'
    if stroke:
        s += f' stroke="{stroke}" stroke-width="{f(width)}" stroke-linejoin="round"'
    return s + extra + "/>"


def path(d, fill=W, stroke=None, width=1.5, cap="round", join="round", extra=""):
    s = f'<path d="{d}" fill="{fill}"'
    if stroke:
        s += f' stroke="{stroke}" stroke-width="{f(width)}" stroke-linecap="{cap}" stroke-linejoin="{join}"'
    return s + extra + "/>"


def line(x1, y1, x2, y2, color=W, width=1.6, cap="round", extra=""):
    return (f'<line x1="{f(x1)}" y1="{f(y1)}" x2="{f(x2)}" y2="{f(y2)}" stroke="{color}" '
            f'stroke-width="{f(width)}" stroke-linecap="{cap}"{extra}/>')


def circle(cx, cy, r, fill=W, stroke=None, width=1.5):
    s = f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(r)}" fill="{fill}"'
    if stroke:
        s += f' stroke="{stroke}" stroke-width="{f(width)}"'
    return s + "/>"


def rect(x, y, w, h, rx=0, fill=W, stroke=None, width=1.5, extra=""):
    s = f'<rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" rx="{f(rx)}" fill="{fill}"'
    if stroke:
        s += f' stroke="{stroke}" stroke-width="{f(width)}" stroke-linejoin="round"'
    return s + extra + "/>"


def cursor(x=15.5, y=14.5, s=1.0, fill=W):
    """The pointer from the sheet: a dart whose tip points up-left, at (x, y)."""
    p = [(0, 0), (14.5, 6.2), (8.4, 8.6), (6.0, 14.8)]
    return poly([(x + a * s, y + b * s) for a, b in p], fill=fill, stroke=fill, width=1.4)


def arrow(x1, y1, x2, y2, color=W, width=2.2, head=5.2, spread=0.62, bend=0.0):
    """A shaft with round ends and a filled head at (x2, y2). bend curves the shaft sideways."""
    ang = math.atan2(y2 - y1, x2 - x1)
    bx, by = x2 - math.cos(ang) * head * 0.8, y2 - math.sin(ang) * head * 0.8
    if bend:
        mx, my = (x1 + bx) / 2 - math.sin(ang) * bend, (y1 + by) / 2 + math.cos(ang) * bend
        shaft = path(f"M{f(x1)},{f(y1)} Q{f(mx)},{f(my)} {f(bx)},{f(by)}", fill="none", stroke=color, width=width)
    else:
        shaft = line(x1, y1, bx, by, color, width)
    left = (x2 - math.cos(ang - spread) * head, y2 - math.sin(ang - spread) * head)
    right = (x2 - math.cos(ang + spread) * head, y2 - math.sin(ang + spread) * head)
    return shaft + poly([(x2, y2), left, right], fill=color, stroke=color, width=1.2)


def document(x, y, w, h, fold=4.0, fill=W, cut=None, outline=1.0):
    """A sheet of paper with a folded top-right corner. cut is the colour of the fold line."""
    d = (f"M{f(x)},{f(y + 1)} Q{f(x)},{f(y)} {f(x + 1)},{f(y)} H{f(x + w - fold)} L{f(x + w)},{f(y + fold)} "
         f"V{f(y + h - 1)} Q{f(x + w)},{f(y + h)} {f(x + w - 1)},{f(y + h)} H{f(x + 1)} Q{f(x)},{f(y + h)} {f(x)},{f(y + h - 1)} Z")
    s = path(d, fill=fill, stroke=fill if fill != "none" else W, width=outline)
    if cut:
        s += path(f"M{f(x + w - fold)},{f(y)} V{f(y + fold)} H{f(x + w)}", fill="none", stroke=cut, width=1.2)
    return s


def bar(x, y, w, h, skew, fill=W, stroke=None, step=0.0):
    """A skewed bar (parallelogram). step lifts the right half to give the stepped blade from the sheet."""
    if not step:
        return poly([(x + skew, y), (x + w + skew, y), (x + w, y + h), (x, y + h)], fill=fill, stroke=stroke, width=1.3)
    m = x + w * 0.5
    d = (f"M{f(x)},{f(y + h)} L{f(x + skew)},{f(y)} H{f(m - 1)} C{f(m + 1)},{f(y)} {f(m + 1)},{f(y - step)} {f(m + 3)},{f(y - step)} "
         f"H{f(x + w + skew)} L{f(x + w)},{f(y + h - step)} H{f(m + 3 - skew)} "
         f"C{f(m + 1 - skew)},{f(y + h - step)} {f(m + 1 - skew)},{f(y + h)} {f(m - 1 - skew)},{f(y + h)} Z")
    return path(d, fill=fill, stroke=stroke or fill, width=1.3)


def wow_layout(direction):
    """The usual WoW screen: unit frames top-left, minimap top-right, chat bottom-left, action bar bottom-middle."""
    s = line(2.5, 6.5, 8.5, 6.5, W, 2.0) + line(11.5, 6.5, 17.5, 6.5, W, 2.0)
    s += circle(26, 7.5, 4.3)
    s += rect(1.5, 21.5, 9.5, 6.5, 1.2)
    s += line(12.5, 28.8, 25.5, 28.8, W, 1.6)
    if direction == "down":
        s += arrow(22.5, 11.5, 13.0, 21.5, W, 2.2, 5.6)   # south-west: downloading a design
    else:
        s += arrow(12.5, 22.0, 22.0, 12.0, W, 2.2, 5.6)   # north-east: uploading your design
    return s


def gear():
    teeth, r_out, r_in, hole, cx, cy = 9, 14.2, 10.6, 4.8, 16, 16
    p = []
    for i in range(teeth):
        a0 = (i / teeth) * 2 * math.pi - math.pi / 2
        step = 2 * math.pi / teeth
        for frac, r in ((0.00, r_in), (0.14, r_out), (0.40, r_out), (0.54, r_in)):
            a = a0 + step * frac
            p.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    d = "M" + " L".join(f"{f(x)},{f(y)}" for x, y in p) + " Z"
    k = 0.5523 * hole  # a circle from four curves, drawn the other way round so it cuts the hole
    d += (f" M{f(cx)},{f(cy - hole)} C{f(cx - k)},{f(cy - hole)} {f(cx - hole)},{f(cy - k)} {f(cx - hole)},{f(cy)}"
          f" C{f(cx - hole)},{f(cy + k)} {f(cx - k)},{f(cy + hole)} {f(cx)},{f(cy + hole)}"
          f" C{f(cx + k)},{f(cy + hole)} {f(cx + hole)},{f(cy + k)} {f(cx + hole)},{f(cy)}"
          f" C{f(cx + hole)},{f(cy - k)} {f(cx + k)},{f(cy - hole)} {f(cx)},{f(cy - hole)} Z")
    return path(d, fill=W, stroke=W, width=1.0, extra=' fill-rule="evenodd"')


def navigate():
    c, half, reach, head_len, head_w = 16, 1.5, 14.6, 5.6, 4.4
    arm = []
    for k in range(4):
        a = k * math.pi / 2
        ux, uy = math.cos(a), math.sin(a)          # along the arm
        vx, vy = -uy, ux                            # across it
        base = reach - head_len
        for along, across in ((half, -half), (base, -half), (base, -head_w), (reach, 0), (base, head_w), (base, half)):
            arm.append((c + ux * along + vx * across, c + uy * along + vy * across))
    return poly(arm, fill=W, stroke=W, width=1.1)


def element_bars(scale=1.0, ox=0.0, oy=0.0):
    def T(x, y):
        return ox + x * scale, oy + y * scale
    s = ""
    # top: text lines on the left, a bar on the right
    s += line(*T(3, 4.5), *T(10, 4.5), W, 1.5 * scale) + line(*T(3, 7.5), *T(10, 7.5), W, 1.5 * scale)
    s += poly([T(13, 3), T(30.5, 3), T(26.5, 10), T(9, 10)], fill=W, stroke=W, width=1.1)
    # middle: a bar on the left, text lines on the right
    s += poly([T(6.5, 13), T(24, 13), T(20, 20), T(2.5, 20)], fill=W, stroke=W, width=1.1)
    s += line(*T(23, 15.5), *T(30, 15.5), W, 1.5 * scale) + line(*T(21.5, 18.5), *T(28.5, 18.5), W, 1.5 * scale)
    # bottom: a bar that is filled part of the way
    s += poly([T(6.5, 23), T(30.5, 23), T(26.5, 29.5), T(2.5, 29.5)], fill=D, stroke=D, width=1.1)
    s += poly([T(6.5, 23), T(18.5, 23), T(14.5, 29.5), T(2.5, 29.5)], fill=W, stroke=W, width=1.1)
    return s


ICONS = {
    "navigate": navigate(),
    "select": rect(2.5, 3.5, 12, 8.5, 1.2, fill="none", stroke=W, width=1.6, extra=' stroke-dasharray="3 2"') + cursor(),
    "draw": bar(3, 4.5, 20, 5.5, 3.5, fill=G, stroke=W, step=2.0) + cursor(),
    "pathing": path("M2.5,8.5 H12 C14.5,8.5 15,5 17.5,5 H29.5", fill="none", stroke=W, width=1.8)
    + circle(2.6, 8.5, 2.1, fill=GREEN) + circle(29.4, 5, 2.1, fill=RED) + cursor(),
    "stretch": bar(3, 3.5, 20, 5, 3.5, fill=G, stroke=W, step=1.8)
    + line(6.5, 14.5, 25.5, 14.5, G, 2.0)
    + poly([(1.5, 14.5), (6.5, 11), (6.5, 18)], fill=G, stroke=G, width=1.1)
    + poly([(30.5, 14.5), (25.5, 11), (25.5, 18)], fill=G, stroke=G, width=1.1)
    + cursor(15.5, 16.5),
    "element": element_bars(),
    "copy": document(3.5, 3, 15, 19, 4, fill="none", outline=1.6)
    + document(12, 9.5, 16, 20, 4.5, fill=W, cut=G),
    "paste": rect(5, 5, 22, 24.5, 2.5, fill="none", stroke=W, width=1.8)
    + rect(11, 2.5, 10, 5, 1.6, fill=W)
    + document(10, 11, 12.5, 15, 3.5, fill=W, cut=G),
    "new": path("M18,7 H5 Q3,7 3,9 V26 Q3,28 5,28 H25 Q27,28 27,26 V14", fill="none", stroke=W, width=1.8)
    + line(25, 2.5, 25, 10.5, W, 2.2) + line(21, 6.5, 29, 6.5, W, 2.2),
    "save": document(4, 10, 15, 19.5, 4.5, fill=W, cut=G) + arrow(29, 3, 21.5, 11.5, W, 2.2, 5.4, bend=-2.5),
    "save_as": path("M2.5,13.5 Q2.5,12 4,12 H10 L12,14 H24 Q25.5,14 25.5,15.5 V27 Q25.5,28.5 24,28.5 H4 Q2.5,28.5 2.5,27 Z",
                    fill=W, stroke=W, width=1.0)
    + path("M2.5,18 H25.5", fill="none", stroke=G, width=1.2)
    + arrow(29.5, 2.5, 20.5, 13.5, W, 2.2, 5.4, bend=-2.5),
    "load": document(4, 10, 15, 19.5, 4.5, fill=W, cut=G) + arrow(20.5, 11.5, 29.5, 2.5, W, 2.2, 5.4, bend=2.5),
    "export": element_bars(0.72, 0, 8.5) + arrow(14, 14, 29.5, 2.5, W, 2.4, 6.0, bend=3.0),
    "presets": wow_layout("down"),
    "share": wow_layout("up"),
    "help": path("M10.5,10.5 C10.5,6.6 13,4 16.3,4 C19.8,4 22.3,6.4 22.3,9.6 C22.3,12.3 20.6,13.6 18.8,14.9 "
                 "C17.2,16.1 16.3,17.2 16.3,19.6 V20.5", fill="none", stroke=W, width=3.6)
    + circle(16.3, 26.3, 2.3),
    "options": gear(),
    # Frames / Layers tree: show / hide a parent or layer (drawn small, next to the name)
    "eye": path("M2.5,16 C6.5,8.5 11,6 16,6 C21,6 25.5,8.5 29.5,16 C25.5,23.5 21,26 16,26 C11,26 6.5,23.5 2.5,16 Z", fill="none", stroke=W, width=2.4)
    + circle(16, 16, 5.2),
    "eye_off": path("M2.5,16 C6.5,8.5 11,6 16,6 C21,6 25.5,8.5 29.5,16 C25.5,23.5 21,26 16,26 C11,26 6.5,23.5 2.5,16 Z", fill="none", stroke=G, width=2.0)
    + line(5, 27, 27, 5, G, 2.4),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, body in ICONS.items():
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">\n'
               + body.replace("/><", "/>\n<") + "\n</svg>\n")
        with open(os.path.join(OUT, name + ".svg"), "w", encoding="utf-8", newline="\n") as fh:
            fh.write(svg)
    print("wrote", len(ICONS), "icons to", OUT)


if __name__ == "__main__":
    main()
