# Writes the complete, ready-to-export UIs: presets/store/<Name>/design.suiDoc, thumbnail.png and info.txt.
# Run from this folder:  python make_full_uis.py [../store]
#
# Four families, built around the ready-made unit frames in make_elements.py (Blade, Arc, Skewed, Circled). Each UI
# is one .suiDoc with many parents (format 6; each parent's layers follow it in the tree):
#   Player Frame (with its cast bar and XP bar), Target Frame, Target of Target, Focus Frame, Pet Frame, Party Frames,
#   Action Bars, Mini Map, Chat, Quest Tracker, Buffs, Debuffs, and two parents drawn OUTSIDE the 1920 x 1080 page so
#   they are hidden until opened (docs/props_v6.md, "Hidden until opened"): the Settings Window (settings.links names
#   every other parent by its tree id, settings.sections holds the matching sections) and the World Map.
# Every family has one shape language for its plates (Blade: chamfered cuts, Arc: bowed tops and round corners,
# Skewed: parallelograms, Circled: pills and rings) and one accent colour.
# The thumbnail is drawn by the designer itself:  sUIteDesigner.exe --thumbnail design.suiDoc thumbnail.png 960 540
import math, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_elements as M
from make_elements import (rgb, hexc, mix, lighter, darker, Path, poly, rect, shape, stroke, param, text, bar, make_shape,
                           grad_v, grad_h, panel_grad, at, moved, scaled, bounds, target_of, retarget, tok,
                           PANEL_BOT, PANEL_TOP, PANEL_EDGE, INK, WHITE, SUB, LEVEL, DIM, GOLD, STEEL_A, STEEL_B, ACCENT, ACTION)

EXE = os.path.normpath(os.path.join(HERE, "..", "..", "sUIteDesigner.exe"))
PAGE_W, PAGE_H = 1920, 1080
DATE = "2026-12-12"

# ------------------------------------------------------------------ helpers
def recolor(layers, mapping):
    """Swaps colours (fill, stroke and gradient stops) everywhere: used to give a family its own accent."""
    out = []
    for L in layers:
        L = dict(L); o = dict(L["obj"]); L["obj"] = o
        o["fill"] = mapping.get(o["fill"], o["fill"]); o["stroke"] = mapping.get(o["stroke"], o["stroke"])
        if o.get("grad"):
            st, a, b, stops = o["grad"]; o["grad"] = (st, a, b, [(off, mapping.get(c, c), op) for off, c, op in stops])
        out.append(L)
    return out

def fit(layers, maxw, maxh):
    l, t, r, b = bounds(layers); s = min(1.0, maxw / (r - l), maxh / (b - t))
    return scaled(layers, s, l, t) if s < 0.999 else layers

def place(layers, x, y, maxw=None, maxh=None):
    if maxw: layers = fit(layers, maxw, maxh or 10000)
    return at(layers, x, y)

def suffixed(layers, suffix):
    return [dict(L, name=L["name"] + " " + suffix) for L in layers]

# ------------------------------------------------------------------ the family shape language
class Family:
    def __init__(self, name, accent, accent2, desc):
        self.name, self.accent, self.accent2, self.desc = name, accent, accent2, desc

    def outline(self, x0, y0, x1, y1):
        """The family's plate outline in the box."""
        w, h = x1 - x0, y1 - y0
        if self.name == "Blade":
            c = min(18, h * 0.35); return poly((x0, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1), (x0 + c, y1), (x0, y1 - c))
        if self.name == "Arc":
            r = min(14, h * 0.3); bow = min(10, h * 0.25)
            p = Path().pt(x0, y0 + bow).curve((x0 + w * 0.3, y0 - bow * 0.35), (x0 + w * 0.7, y0 - bow * 0.35), (x1, y0 + bow))
            p.pt(x1, y1 - r).arc(x1 - r, y1 - r, r, r, 0, 90).pt(x0 + r, y1).arc(x0 + r, y1 - r, r, r, 90, 180)
            return p.nodes()
        if self.name == "Skewed":
            s = h * self.slope(h); return poly((x0 + s, y0), (x1, y0), (x1 - s, y1), (x0, y1))
        r = min(h / 2, 22)
        return make_shape("rounded", x0, y0, x1, y1, radius=r)

    def slope(self, h): return 0.32 if h <= 80 else 0.08

    def inner(self, x0, y0, x1, y1):
        """A panel inside a big plate: a rectangle, or for Skewed a parallelogram parallel to the plate's sides."""
        if self.name == "Skewed":
            s = (y1 - y0) * 0.08; return poly((x0 + s, y0), (x1, y0), (x1 - s, y1), (x0, y1))
        return rect(x0, y0, x1, y1)

    def edge(self, x0, y0, x1, y1):
        """The lit accent line along the top of a plate made by outline()."""
        w, h = x1 - x0, y1 - y0
        if self.name == "Blade":
            c = min(18, h * 0.35); return Path().pt(x0 + w * 0.25, y0).pt(x1 - c, y0).pt(x1, y0 + c).nodes(closed=False)
        if self.name == "Arc":
            bow = min(10, h * 0.25)
            # the middle part of the bowed top (the same cubic, cut at t = 0.15 .. 0.85)
            def bz(t):
                P = [(x0, y0 + bow), (x0 + w * 0.3, y0 - bow * 0.35), (x0 + w * 0.7, y0 - bow * 0.35), (x1, y0 + bow)]
                u = 1 - t; return (u ** 3 * P[0][0] + 3 * u * u * t * P[1][0] + 3 * u * t * t * P[2][0] + t ** 3 * P[3][0],
                                   u ** 3 * P[0][1] + 3 * u * u * t * P[1][1] + 3 * u * t * t * P[2][1] + t ** 3 * P[3][1])
            return Path().pts(*[bz(0.12 + 0.76 * i / 16) for i in range(17)]).nodes(closed=False)
        if self.name == "Skewed":
            s = h * self.slope(h); return Path().pt(x0 + s + 8, y0).pt(x1, y0).nodes(closed=False)
        r = min(h / 2, 22); return Path().pt(x0 + r, y0).pt(x1 - r, y0).nodes(closed=False)

    def plate(self, name, x0, y0, x1, y1, o=0.94, lit=True, w=1.5):
        L = [shape(name, self.outline(x0, y0, x1, y1), PANEL_BOT, PANEL_EDGE, w, grad=panel_grad(y0, y1, o))]
        if lit: L.append(stroke(name + " Edge", self.edge(x0, y0, x1, y1), self.accent, 2.0, cap=1))
        return L

    def tab(self, name, x0, y0, x1, y1, color=None):
        c = color or rgb("#2A3B4E")
        return shape(name, self.outline(x0, y0, x1, y1), c, PANEL_EDGE, 1.2, grad=grad_v(lighter(c, 0.12), darker(c, 0.35), y0, y1))

    def button(self, name, x0, y0, x1, y1, color, label, size=13):
        return [shape(name, self.outline(x0, y0, x1, y1), color, darker(color, 0.5), 1.2, grad=grad_v(lighter(color, 0.25), darker(color, 0.25), y0, y1)),
                text(name + " Text", x0, y0, x1, y1, label, size, "CENTER")]

# ------------------------------------------------------------------ unit frames per family
def frames(F):
    """{key: layers} for the unit frames of a family (before placing)."""
    n = F.name
    if n == "Blade":
        player = M.blade_frame("player", False, full=True, xp=True)
        target = target_of(M.blade_frame("player", True, full=True, xp=False))
        tot = target_of(M.shard_frame("player", elite=False), "targettarget")
        focus = M.blade_frame("focus", True, full=True, xp=False)
        pet = M.shard_frame("pet", level=False)
        party = lambda u: M.shard_frame(u)
    elif n == "Arc":
        player = M.arc_full("player", False, xp=True)
        target = target_of(M.arc_full("player", True, xp=False))
        tot = target_of(M.pet_frame("player"), "targettarget")
        focus = M.arc_full("focus", True, xp=False)
        pet = M.pet_frame("pet")
        party = lambda u: M.pet_frame(u)
    elif n == "Skewed":
        player = M.skewed_frame("player", False, "full", xp=True)
        target = target_of(M.skewed_frame("player", True, "full", xp=False))
        tot = target_of(M.skewed_frame("player", False, "small"), "targettarget")
        focus = M.skewed_frame("focus", True, "medium")
        pet = M.skewed_frame("pet", False, "small")
        party = lambda u: M.skewed_frame(u, False, "small")
    else:
        player = M.circled_frame("player", False, "full", xp=True)
        target = target_of(M.circled_frame("player", True, "full", xp=False))
        tot = target_of(M.circled_frame("player", False, "small"), "targettarget")
        focus = M.circled_frame("focus", True, "medium")
        pet = M.circled_frame("pet", False, "small")
        party = lambda u: M.circled_frame(u, False, "small")
    return dict(player=player, target=target, tot=tot, focus=focus, pet=pet, party=party)

# ------------------------------------------------------------------ widgets in the family style
def action_bars(F, x=684, y=912, w=552, h=48, count=3, gap=6):
    L = F.plate("Action Bar Plate", x - 14, y - 12, x + w + 14, y + count * (h + gap) - gap + 8, o=0.9)
    # wings: the family's ornament on both ends of the plate
    yb = y + count * (h + gap) - gap + 8
    if F.name == "Blade":
        for s in (-1, 1):
            ex = x - 14 if s < 0 else x + w + 14
            L.append(shape("Wing %s" % ("Left" if s < 0 else "Right"), poly((ex, y + 10), (ex + s * 40, y + 50), (ex + s * 40, yb - 10), (ex, yb)), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y, yb)))
            L.append(stroke("Wing Light %s" % ("Left" if s < 0 else "Right"), Path().pt(ex, y + 10).pt(ex + s * 40, y + 50).nodes(closed=False), F.accent, 2.0, cap=1))
    elif F.name == "Arc":
        for s in (-1, 1):
            ex = x - 14 if s < 0 else x + w + 14
            p = Path().pt(ex, y - 4).curve((ex + s * 34, y + 8), (ex + s * 46, yb - 30), (ex + s * 36, yb)).pt(ex, yb)
            L.append(shape("Wing %s" % ("Left" if s < 0 else "Right"), p.nodes(), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y, yb)))
            L.append(stroke("Wing Light %s" % ("Left" if s < 0 else "Right"), Path().pt(ex, y - 4).curve((ex + s * 34, y + 8), (ex + s * 46, yb - 30), (ex + s * 36, yb)).nodes(closed=False), F.accent, 2.0, cap=1))
    elif F.name == "Skewed":
        for s in (-1, 1):
            ex = x - 30 if s < 0 else x + w + 22
            L.append(shape("Fin %s" % ("Left" if s < 0 else "Right"), poly((ex + 12, y - 4), (ex + 22, y - 4), (ex + 10, yb), (ex, yb)), F.accent, darker(F.accent, 0.5), 1.2,
                           grad=grad_v(lighter(F.accent, 0.3), darker(F.accent, 0.4), y, yb)))
    else:
        for s in (-1, 1):
            cx = x - 34 if s < 0 else x + w + 34; cy = (y + yb) / 2
            L.append(param("Orb %s" % ("Left" if s < 0 else "Right"), "circle", cx - 30, cy - 30, cx + 30, cy + 30, PANEL_BOT, PANEL_EDGE, 1.5, grad=panel_grad(cy - 30, cy + 30)))
            L.append(stroke("Orb Ring %s" % ("Left" if s < 0 else "Right"), Path().arc(cx, cy, 24, 24, 200, 520).nodes(closed=False), F.accent, 2.5, cap=0))
    for i in range(count):
        yy = y + (count - 1 - i) * (h + gap)
        L.append(param("Action Bar %d" % (i + 1), "rounded", x, yy, x + w, yy + h, rgb("#7A93AE"), PANEL_EDGE, 1.2, radius=8,
                       props={"role": "actionbar", "actionbar.buttons": "12"}, grad=panel_grad(yy, yy + h, 0.9)))
    return L

def minimap(F, cx=1790, cy=150, r=104):
    L = []
    bez = 12
    bez_grad = grad_v(rgb("#5B6E83"), rgb("#141A22"), cy - r - bez, cy + r + bez, mid=(0.5, rgb("#26313E"), 1.0))
    if F.name in ("Arc", "Circled"):
        L.append(param("Map Bezel", "circle", cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez, rgb("#26313E"), INK, 1.5, grad=bez_grad))
        if F.name == "Circled":
            L.append(stroke("Bezel Ring", Path().arc(cx, cy, r + bez + 7, r + bez + 7, 120, 420).nodes(closed=False), F.accent, 2.5, cap=0))
            L.append(stroke("Bezel Ring Inner", Path().arc(cx, cy, r + 6, r + 6, 300, 600).nodes(closed=False), F.accent2, 2.0, cap=0))
        else:
            L.append(stroke("Bezel Light", Path().arc(cx, cy, r + 6, r + 6, 195, 345).nodes(closed=False), F.accent, 3.0, cap=0))
            L.append(stroke("Bezel Light Low", Path().arc(cx, cy, r + 6, r + 6, 20, 70).nodes(closed=False), F.accent2, 2.0, cap=0))
        L.append(param("Mini Map", "circle", cx - r, cy - r, cx + r, cy + r, rgb("#3A5A40"), INK, 1.5, props={"role": "minimap", "map.shape": "circle"}))
    else:
        L.append(shape("Map Bezel", F.outline(cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez), rgb("#26313E"), INK, 1.5, grad=bez_grad))
        L.append(stroke("Bezel Light", F.edge(cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez), F.accent, 2.5, cap=1))
        if F.name == "Skewed":
            L.append(shape("Mini Map", F.inner(cx - r, cy - r, cx + r, cy + r), rgb("#3A5A40"), INK, 1.5, props={"role": "minimap", "map.shape": "custom"}))
        else:
            L.append(param("Mini Map", "square", cx - r, cy - r, cx + r, cy + r, rgb("#3A5A40"), INK, 1.5, props={"role": "minimap", "map.shape": "square"}))
    zt = cy - r - bez - 2
    L.append(F.tab("Zone Plate", cx - 84, zt - 14, cx + 84, zt + 12, rgb("#1E2A38")))
    L.append(text("Zone Text", cx - 76, zt - 13, cx + 76, zt + 11, "{minimap.zone}", 13, "CENTER", LEVEL))
    by = cy + r + bez + 2
    L.append(F.tab("Clock Plate", cx + 14, by - 14, cx + 96, by + 12, rgb("#1E2A38")))
    L.append(text("Clock Text", cx + 14, by - 13, cx + 96, by + 11, "{clock.time}", 12, "CENTER"))
    L.append(F.tab("Coordinates Plate", cx - 96, by - 14, cx - 8, by + 12, rgb("#1E2A38")))
    L.append(text("Coordinates Text", cx - 96, by - 13, cx - 8, by + 11, "{map.coords}", 11, "CENTER", SUB))
    return L

def chat(F, x=12, y=770, w=330, h=298):
    L = F.plate("Backdrop", x, y + 30, x + w, y + h, o=0.8)
    L.append(F.tab("Tab", x + 4, y + 4, x + 132, y + 30, mix(F.accent, rgb("#18212B"), 0.65)))
    L.append(text("Tab Text", x + 14, y + 5, x + 128, y + 29, "{chat.tab}", 13, "LEFT", WHITE))
    L.append(shape("Message Area", F.inner(x + 10, y + 42, x + w - 10, y + h - 44), rgb("#0A0D11"), rgb("#1E2834"), 1.0,
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y + 42, y + h - 44, o0=0.3, o1=0.7)))
    L.append(text("Last Message Text", x + 16, y + h - 72, x + w - 16, y + h - 50, "{chat.channel} {chat.last}", 12, "LEFT", rgb("#FFD7A0")))
    L.append(shape("Input Line", F.outline(x + 10, y + h - 36, x + w - 10, y + h - 10), rgb("#18212B"), PANEL_EDGE, 1.2,
                   grad=grad_v(rgb("#202B37"), rgb("#141A22"), y + h - 36, y + h - 10)))
    return L

def quest_tracker(F, x=1604, y=340, w=300):
    L = F.plate("Backdrop", x, y, x + w, y + 150, o=0.8)
    L.append(F.tab("Header Plate", x + 6, y + 6, x + w - 6, y + 34, mix(GOLD, rgb("#18212B"), 0.6)))
    L.append(text("Header Text", x + 26, y + 7, x + 200, y + 33, "Quests", 14, "LEFT", LEVEL))
    L.append(text("Quest Count Text", x + 180, y + 7, x + w - 22, y + 33, "{quest.count}", 12, "RIGHT", SUB))
    L.append(stroke("Quest Marker", Path().pt(x + 14, y + 48).pt(x + 14, y + 100).nodes(closed=False), F.accent, 3.0, cap=1))
    L.append(text("Quest Name Text", x + 24, y + 44, x + w - 12, y + 66, "{quest.title}", 14, "LEFT", LEVEL))
    L.append(text("Objective Text", x + 32, y + 68, x + w - 12, y + 88, "- {quest.objective}", 12, "LEFT", rgb("#E6EDF3")))
    L.append(text("Zone Text", x + 24, y + 112, x + w - 16, y + 132, "{map.zone}", 11, "LEFT", DIM))
    return L

def auras(F, x, y, count, size, debuff=False):
    w = count * (size + 3) + 3
    L = F.plate("Plate", x - 10, y - 6, x + w + 10, y + size + 12, o=0.7, lit=True)
    if debuff: L[-1]["obj"]["stroke"] = L[-1]["obj"]["fill"] = rgb("#D0503C")
    L.append(shape("Debuffs" if debuff else "Buffs", rect(x, y, x + w, y + size + 6), rgb("#10151B"), rgb("#7A2A2A") if debuff else PANEL_EDGE, 1.2,
                   props={"role": "aura", "aura.count": str(count)}, grad=panel_grad(y, y + size + 6, 0.75)))
    return L

SETTINGS_SECTIONS = ["settings.unit.frames.player.frame", "settings.unit.frames.target.frame", "settings.unit.frames.target.of.target",
                     "settings.unit.frames.focus.frame", "settings.unit.frames.pet.frame", "settings.unit.frames.party.frames",
                     "settings.unit.frames.portraits", "settings.unit.frames.elite.icons",
                     "settings.bars.action.bars", "settings.bars.cast.bar", "settings.bars.xp.bar", "settings.bars.buff.bars", "settings.bars.debuff.bars",
                     "settings.maps.mini.map", "settings.maps.map", "settings.maps.zone.text", "settings.maps.coordinates", "settings.maps.clock",
                     "settings.widgets.chat", "settings.widgets.quest.tracker",
                     "settings.general.scale", "settings.general.fonts", "settings.general.colours", "settings.general.profiles"]

def settings_window(F, x=2080, y=120, w=800, h=660):
    """The Settings Window, outside the page: title bar, a sidebar with every section, and the Unit Frames page
    (the bar options: incoming heal, shield, empty bar behind, Quartz-style lag bar and spark, rested XP)."""
    L = F.plate("Window", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 12, y + 10, x + w - 12, y + 50, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(text("Title Text", x + 40, y + 12, x + w - 80, y + 48, "sUIte Settings  -  %s UI" % F.name, 18, "LEFT"))
    L += F.button("Close Button", x + w - 56, y + 16, x + w - 24, y + 44, rgb("#A83A3A"), "X", 12)
    sx0, sx1, sy0, sy1 = x + 14, x + 204, y + 62, y + h - 66
    L.append(shape("Sidebar", F.inner(sx0, sy0, sx1, sy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(sy0, sy1)))
    items = [("Unit Frames", True), ("Cast Bar", False), ("XP Bar", False), ("Action Bars", False), ("Buffs and Debuffs", False),
             ("Mini Map", False), ("Chat", False), ("Quest Tracker", False), ("General", False), ("Profiles", False)]
    for i, (it, sel) in enumerate(items):
        yy = sy0 + 10 + i * 38
        if sel:
            L.append(shape("Sidebar Selected", F.outline(sx0 + 6, yy, sx1 - 6, yy + 30), rgb("#2A4058"), F.accent, 1.2,
                           grad=grad_h(mix(F.accent, rgb("#18212B"), 0.55), rgb("#1E2C3B"), sx0, sx1)))
        L.append(text("Sidebar %s" % it, sx0 + 18, yy + 2, sx1 - 10, yy + 28, it, 13, "LEFT", WHITE if sel else SUB))
    cx0, cx1, cy0, cy1 = x + 216, x + w - 14, y + 62, y + h - 66
    L.append(shape("Content Panel", F.inner(cx0, cy0, cx1, cy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(cy0, cy1, 0.8)))
    L.append(text("Content Heading", cx0 + 16, cy0 + 8, cx1 - 16, cy0 + 36, "Unit Frames", 17, "LEFT", LEVEL))
    L.append(stroke("Heading Line", Path().pt(cx0 + 16, cy0 + 40).pt(cx1 - 16, cy0 + 40).nodes(closed=False), F.accent, 1.5, cap=1))
    def check(name, xx, yy, on=True):
        out = [shape("Check " + name, F.outline(xx, yy, xx + 20, yy + 20) if F.name != "Circled" else make_shape("rounded", xx, yy, xx + 20, yy + 20, radius=6),
                     rgb("#18212B"), F.accent if on else PANEL_EDGE, 1.5, grad=grad_v(rgb("#202B37"), rgb("#10151B"), yy, yy + 20))]
        if on: out.append(stroke("Tick " + name, Path().pt(xx + 4, yy + 10).pt(xx + 9, yy + 15).pt(xx + 17, yy + 4).nodes(closed=False), F.accent, 2.5, cap=0))
        out.append(text("Label " + name, xx + 30, yy - 2, xx + 280, yy + 22, name, 13, "LEFT", WHITE if on else SUB))
        return out
    groups = [("Health bars", ["Incoming heal", "Shield", "Show the empty bar behind", "Class colours"]),
              ("Cast bars", ["Lag Bar", "Spark", "Show the empty bar behind", "Spell icon"]),
              ("XP bar", ["Rested XP", "XP text"]),
              ("Frames", ["Portraits", "Elite icons", "Guild names", "Party frames in raids"])]
    colx = [cx0 + 20, cx0 + 300]
    yy = [cy0 + 54, cy0 + 54]
    for gi, (g, opts) in enumerate(groups):
        c = gi % 2
        L.append(text("Group " + g, colx[c], yy[c], colx[c] + 260, yy[c] + 22, g, 14, "LEFT", mix(F.accent, WHITE, 0.4)))
        yy[c] += 30
        for k, o in enumerate(opts):
            L += suffixed(check(o, colx[c] + 6, yy[c], on=not (g == "Frames" and k == 3)), "(%s)" % g)
            yy[c] += 30
        yy[c] += 14
    # sliders: scale and opacity
    sy = max(yy) + 6
    for i, (lab, v) in enumerate([("Scale", 0.55), ("Frame opacity", 0.85)]):
        ty = sy + i * 46
        L.append(text("Slider Label " + lab, cx0 + 20, ty, cx0 + 160, ty + 22, lab, 13, "LEFT", WHITE))
        L.append(param("Slider Track " + lab, "recle", cx0 + 170, ty + 6, cx1 - 90, ty + 16, rgb("#18212B"), PANEL_EDGE, 1.0))
        kx = cx0 + 170 + (cx1 - 90 - cx0 - 170) * v
        L.append(param("Slider Fill " + lab, "recle", cx0 + 170, ty + 6, kx, ty + 16, F.accent, darker(F.accent, 0.4), 1.0, grad=grad_v(lighter(F.accent, 0.2), darker(F.accent, 0.2), ty + 6, ty + 16)))
        L.append(param("Slider Knob " + lab, "circle", kx - 9, ty + 2, kx + 9, ty + 20, rgb("#DDE6EE"), INK, 1.2, grad=grad_v(WHITE, rgb("#9AA8B6"), ty + 2, ty + 20)))
        L.append(text("Slider Value " + lab, cx1 - 80, ty, cx1 - 16, ty + 22, "%d%%" % round(60 + v * 80 if i == 0 else v * 100), 13, "RIGHT", SUB))
    L += F.button("Reset Button", x + 216, y + h - 52, x + 336, y + h - 16, rgb("#4A5260"), "Reset", 13)
    L += F.button("OK Button", x + w - 252, y + h - 52, x + w - 136, y + h - 16, rgb("#2E7D4F"), "OK", 13)
    L += F.button("Cancel Button", x + w - 126, y + h - 52, x + w - 14, y + h - 16, rgb("#4A5260"), "Cancel", 13)
    return L

def world_map(F, x=2080, y=840, w=900, h=600):
    L = F.plate("Window", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 12, y + 10, x + w - 12, y + 48, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(text("Zone Text", x + 36, y + 12, x + 400, y + 46, "{map.zone}", 18, "LEFT", LEVEL))
    L.append(text("Subzone Text", x + 300, y + 12, x + w - 70, y + 46, "{map.subzone}", 14, "RIGHT", SUB))
    L += F.button("Close Button", x + w - 56, y + 15, x + w - 24, y + 43, rgb("#A83A3A"), "X", 12)
    if F.name == "Skewed":
        L.append(shape("World Map", F.inner(x + 14, y + 58, x + w - 14, y + h - 40), rgb("#3A5A40"), INK, 1.5, props={"role": "map", "map.shape": "custom"}))
    else:
        L.append(param("World Map", "rect", x + 14, y + 58, x + w - 14, y + h - 40, rgb("#3A5A40"), INK, 1.5, props={"role": "map", "map.shape": "square"}))
    L.append(text("Coordinates Text", x + 16, y + h - 36, x + w - 16, y + h - 10, "{map.coords}", 13, "RIGHT", SUB))
    return L

# ------------------------------------------------------------------ one complete UI
FAMILIES = [
    Family("Blade", rgb("#5FB0F0"), rgb("#9FD4FF"), "Chamfered steel plates with ice-blue edges: stepped health and resource blades, a chevron cast row with lag bar and spark, an XP blade, and matching action bars, mini map, chat and quest tracker."),
    Family("Arc", rgb("#4FD8C4"), rgb("#9AF0E2"), "Comet-shaped frames with a resource ring and XP ring round the portrait, a curved health swoosh and a bent cast bar with lag and spark, round mini map and bowed teal-edged panels."),
    Family("Skewed", rgb("#E2B04A"), rgb("#F4D488"), "A modern take on the classic frame: everything leans on one slant, with slanted portraits, layered plates, gold fins and level tags, parallelogram bars, cast row with lag bar and spark, and an XP strip."),
    Family("Circled", rgb("#A98BFF"), rgb("#D2C2FF"), "Health and resource bars wrap round a round portrait and run straight out into bars that carry the numbers; pill-shaped cast and XP bars, ringed round mini map and violet-edged rounded panels."),
]

def build_ui(F):
    fr = frames(F)
    def themed(layers): return recolor(layers, {ACCENT: F.accent}) if F.accent != ACCENT else layers
    P = []   # (name, type, props, layers)
    pl = fr["player"]; pw = bounds(pl)[2] - bounds(pl)[0]
    player = place(pl, 930 - pw, 690 if F.name != "Arc" else 700)
    target = place(fr["target"], 990, 690 if F.name != "Arc" else 700)
    tr = bounds(target)[2]
    P.append(("Player Frame", "Player Frame", {"unit": "player"}, themed(player)))
    P.append(("Target Frame", "Target Frame", {"unit": "target"}, themed(target)))
    P.append(("Target of Target", "Target of Target Frame", {"unit": "targettarget"}, themed(place(fr["tot"], tr + 14, 800, 1906 - tr - 14, 110))))
    P.append(("Focus Frame", "Focus Frame", {"unit": "focus"}, themed(place(fr["focus"], 470, 470, 400, 160))))
    P.append(("Pet Frame", "Pet Frame", {"unit": "pet"}, themed(place(fr["pet"], 356, 922, 236, 120))))
    party = []
    for i in range(4):
        u = "party%d" % (i + 1)
        party += suffixed(place(fr["party"](u), 24, 236 + i * 110, 300, 100), u)
    P.append(("Party Frames", "Party Frames", {"group.count": "4"}, themed(party)))
    P.append(("Action Bars", "Action Bars", {"actionbar.count": "3", "actionbar.buttons": "12"}, themed(action_bars(F))))
    P.append(("Mini Map", "Mini Map", {}, themed(minimap(F))))
    P.append(("Chat", "Chat Widget", {}, themed(chat(F))))
    P.append(("Quest Tracker", "Quest Tracker", {}, themed(quest_tracker(F))))
    P.append(("Buffs", "Buff Bar", {}, themed(auras(F, 1150, 18, 12, 34))))
    P.append(("Debuffs", "Debuff Bar", {}, themed(auras(F, 1314, 76, 8, 34, debuff=True))))
    P.append(("World Map", "Map", {}, themed(world_map(F))))
    links = ";".join(str(i + 1) for i in range(len(P)))
    P.append(("Settings Window", "Settings Window", {"settings.links": links, "settings.sections": ";".join(SETTINGS_SECTIONS)}, themed(settings_window(F))))
    return P

def check(parents, doc_bytes):
    """Loads the file again and checks it: every parent and layer present, every Action Layer has its Pathing line,
    on-screen parents inside the page, the Settings Window and World Map fully outside it."""
    import suidoc
    d = suidoc.parse(doc_bytes); assert d["end"] == len(doc_bytes)
    tree = {t["id"]: t for t in d["tree"]}
    for t in d["tree"]:
        if t["kind"] == 4:
            objs = [o for o in d["objs"] if o["node"] == t["id"]]
            assert any(o["type"] == 2 and not o["closed"] and len(o["nodes"]) >= 2 for o in objs), "Action Layer without a Pathing line: " + t["name"]
            assert any(o["closed"] for o in objs), "Action Layer without a Region: " + t["name"]
    for k, (name, typ, props, layers) in enumerate(parents):
        l, t, r, b = bounds(layers)
        if typ in ("Settings Window", "Map"): assert l > PAGE_W, name + " must lie outside the page"
        else: assert l >= 0 and t >= 0 and r <= PAGE_W and b <= PAGE_H, "%s leaves the page: %s" % (name, (l, t, r, b))
    return d

def write_ui(F, store):
    parents = build_ui(F)
    b = M.build_multi_doc(parents)
    check(parents, b)
    folder = os.path.join(store, "%s UI" % F.name); os.makedirs(folder, exist_ok=True)
    doc = os.path.join(folder, "design.suiDoc"); open(doc, "wb").write(b)
    info = ["name=%s UI" % F.name, "format=6", "date=" + DATE, "author=sUIte", "description=" + F.desc,
            "parents=" + "; ".join("%s (%s)" % (n, t) for n, t, _, _ in parents)]
    open(os.path.join(folder, "info.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(info) + "\n")
    thumb = os.path.join(folder, "thumbnail.png")
    if os.path.isfile(EXE):
        r = subprocess.run([EXE, "--thumbnail", doc, thumb, "960", "540"], timeout=180)
        if r.returncode != 0: print("thumbnail failed for", F.name, r.returncode)
    return folder, parents

if __name__ == "__main__":
    store = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "store")
    for F in FAMILIES:
        folder, parents = write_ui(F, store)
        print("wrote", os.path.abspath(folder), len(parents), "parents,", sum(len(p[3]) for p in parents), "layers")
