# Writes the complete, ready-to-export UIs: presets/store/<Name>/design.suiDoc, thumbnail.png and info.txt.
# Run from this folder:  python make_full_uis.py [../store]
#
# Four families, built around the ready-made unit frames in make_elements.py (Blade, Arc, Skewed, Circled). Each UI is
# one .suiDoc with many parents (format 6; each parent's layers follow it in the tree). Sizes follow a normal 1920 x 1080
# game screen (the player's own Blizzard UI): 42 px action buttons, a 1170 x 10 XP bar between the bar rows, a
# 340 x 310 chat bottom left, a 190 px mini map top right with 24 px buff icons beside it, a 230 px quest list.
#
# On the page (export contract 0.4, sUIteDesigner docs and AddOns/sUIte/EXPORT_FORMAT.md):
#   unit frames (player with its cast bar, target, target of target, focus, pet), Party Frames and Raid Frames (ONE cell
#   each: the addon builds the parent once per unit), Action Bars (one actionbar layer per Blizzard bar: bars 1-3 at the
#   bottom), Side Bars (bars 4 and 5, vertical, right), Pet Bar, Stance Bar, XP Bar, Micro Menu, Bag Bar, Mini Map
#   (with the settings gear), Buffs (HELPFUL) and Debuffs (HARMFUL), Quest Tracker (questlist), Chat (chat + chatinput),
#   Damage Meter, Healing Meter and Threat Meter.
# Outside the page (hidden until opened), in a tidy grid right of it: the Settings Window (settings.links names every
#   other parent by its tree id), the World Map, the DPS / HPS / Damage Taken meter windows (opened from the meters'
#   header buttons) and one skin parent for every Blizzard window type (the addon stretches it behind the window).
# Every family has one shape language for its plates (Blade: chamfered cuts, Arc: bowed tops and round corners,
# Skewed: parallelograms, Circled: pills and rings) and one accent colour.
# The thumbnail is drawn by the designer itself:  sUIteDesigner.exe --thumbnail design.suiDoc thumbnail.png 960 540
import math, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_elements as M
from make_elements import (rgb, hexc, mix, lighter, darker, Path, poly, rect, shape, stroke, param, text, bar, make_shape,
                           grad_v, grad_h, panel_grad, at, moved, scaled, bounds, target_of, retarget, tok, arc_band, radial,
                           PANEL_BOT, PANEL_TOP, PANEL_EDGE, INK, WHITE, SUB, LEVEL, DIM, GOLD, STEEL_A, STEEL_B, ACCENT, ACTION,
                           XP, XP_PROPS, XP_TXT, HEALTH, THREAT)

EXE = os.path.normpath(os.path.join(HERE, "..", "..", "sUIteDesigner.exe"))
PAGE_W, PAGE_H = 1920, 1080
DATE = "2026-12-13"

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

def compact(layers, maxw, maxh, lo=10, hi=13, boost=1.25):
    """Scales a ready-made frame down to fit maxw x maxh. Texts get a readable size (lo..hi px: the scaled size a bit
    enlarged) and their boxes grow to the font when they got too low."""
    l, t, r, b = bounds(layers); s = min(1.0, maxw / (r - l), maxh / (b - t))
    sizes = [float(L["props"]["text.size"]) if L["props"].get("role") == "text" else None for L in layers]
    out = scaled(layers, s, l, t)
    for L, sz in zip(out, sizes):
        if sz is None: continue
        n = int(max(lo, min(hi, round(sz * s * boost))))
        L["props"]["text.size"] = str(n)
        xs = [p[1] for p in L["obj"]["nodes"]]; ys = [p[2] for p in L["obj"]["nodes"]]
        if max(ys) - min(ys) < n + 3:
            c = (max(ys) + min(ys)) / 2; L["obj"]["nodes"] = rect(min(xs), c - (n + 3) / 2, max(xs), c + (n + 3) / 2)
    return out

def place(layers, x, y): return at(layers, x, y)
def right_at(layers, xr, y):
    l, t, r, b = bounds(layers); return moved(layers, xr - r, y - t)
def suffixed(layers, suffix): return [dict(L, name=L["name"] + " " + suffix) for L in layers]

# ------------------------------------------------------------------ the family shape language
class Family:
    def __init__(self, name, accent, accent2, desc):
        self.name, self.accent, self.accent2, self.desc = name, accent, accent2, desc

    def outline(self, x0, y0, x1, y1):
        """The family's plate outline in the box."""
        w, h = x1 - x0, y1 - y0
        if self.name == "Blade":
            c = min(14, h * 0.3); return poly((x0, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1), (x0 + c, y1), (x0, y1 - c))
        if self.name == "Arc":
            r = min(12, h * 0.3); bow = min(8, h * 0.2)
            p = Path().pt(x0, y0 + bow).curve((x0 + w * 0.3, y0 - bow * 0.35), (x0 + w * 0.7, y0 - bow * 0.35), (x1, y0 + bow))
            p.pt(x1, y1 - r).arc(x1 - r, y1 - r, r, r, 0, 90).pt(x0 + r, y1).arc(x0 + r, y1 - r, r, r, 90, 180)
            return p.nodes()
        if self.name == "Skewed":
            s = h * self.slope(h); return poly((x0 + s, y0), (x1, y0), (x1 - s, y1), (x0, y1))
        r = min(h / 2, 18)
        return make_shape("rounded", x0, y0, x1, y1, radius=r)

    def slope(self, h): return 0.3 if h <= 60 else 0.06

    def inner(self, x0, y0, x1, y1):
        """A panel inside a big plate: a rectangle, or for Skewed a parallelogram parallel to the plate's sides."""
        if self.name == "Skewed":
            s = (y1 - y0) * self.slope(y1 - y0 + 20); return poly((x0 + s, y0), (x1, y0), (x1 - s, y1), (x0, y1))
        return rect(x0, y0, x1, y1)

    def edge(self, x0, y0, x1, y1):
        """The lit accent line along the top of a plate made by outline()."""
        w, h = x1 - x0, y1 - y0
        if self.name == "Blade":
            c = min(14, h * 0.3); return Path().pt(x0 + w * 0.25, y0).pt(x1 - c, y0).pt(x1, y0 + c).nodes(closed=False)
        if self.name == "Arc":
            bow = min(8, h * 0.2)
            def bz(t):
                P = [(x0, y0 + bow), (x0 + w * 0.3, y0 - bow * 0.35), (x0 + w * 0.7, y0 - bow * 0.35), (x1, y0 + bow)]
                u = 1 - t; return (u ** 3 * P[0][0] + 3 * u * u * t * P[1][0] + 3 * u * t * t * P[2][0] + t ** 3 * P[3][0],
                                   u ** 3 * P[0][1] + 3 * u * u * t * P[1][1] + 3 * u * t * t * P[2][1] + t ** 3 * P[3][1])
            return Path().pts(*[bz(0.12 + 0.76 * i / 16) for i in range(17)]).nodes(closed=False)
        if self.name == "Skewed":
            s = h * self.slope(h); return Path().pt(x0 + s + 6, y0).pt(x1, y0).nodes(closed=False)
        r = min(h / 2, 18); return Path().pt(x0 + r, y0).pt(x1 - r, y0).nodes(closed=False)

    def plate(self, name, x0, y0, x1, y1, o=0.94, lit=True, w=1.2):
        L = [shape(name, self.outline(x0, y0, x1, y1), PANEL_BOT, PANEL_EDGE, w, grad=panel_grad(y0, y1, o))]
        if lit: L.append(stroke(name + " Edge", self.edge(x0, y0, x1, y1), self.accent, 1.5, cap=1))
        return L

    def tab(self, name, x0, y0, x1, y1, color=None, props=None):
        c = color or rgb("#2A3B4E")
        return shape(name, self.outline(x0, y0, x1, y1), c, PANEL_EDGE, 1.0, grad=grad_v(lighter(c, 0.12), darker(c, 0.35), y0, y1), props=props)

    def button(self, name, x0, y0, x1, y1, color, label, size=12, props=None):
        return [shape(name, self.outline(x0, y0, x1, y1), color, darker(color, 0.5), 1.0, grad=grad_v(lighter(color, 0.25), darker(color, 0.25), y0, y1), props=props),
                text(name + " Text", x0, y0, x1, y1, label, size, "CENTER")]

# ------------------------------------------------------------------ unit frames per family (compact, real game sizes)
def arc_compact(L, focus=False):
    """Arc frames at game size: the resource numbers in one text (no separate percent); the focus frame keeps only
    name, health and cast texts."""
    L = M.drop(L, "Resource Percent")
    for T in L:
        if T["name"] == "Resource Text": T["obj"]["nodes"] = rect(196, 122, 340, 138)
    return M.drop(L, "Guild Text", "Resource Text") if focus else L

def blade_tot(unit):
    """The Blade target of target: the shard frame with the name over the whole health blade (no percent)."""
    L = M.drop(M.shard_frame("player", elite=False), "Health Percent")
    for T in L:
        if T["name"] == "Name Text": T["obj"]["nodes"] = rect(66, 11, 204, 37)
    return target_of(L, unit)

def frames(F):
    """{key: layers} for the unit frames of a family, already at game size (placed at 0, 0)."""
    n = F.name
    small_h = 44
    if n == "Blade":
        player = M.blade_frame("player", False, full=True, xp=False)
        target = target_of(M.blade_frame("player", True, full=True, xp=False))
        tot = blade_tot("targettarget")
        focus = M.blade_frame("focus", True, full=True, xp=False)
        pet = M.shard_frame("pet", level=False)
        party = M.shard_frame("party1")
    elif n == "Arc":
        player = arc_compact(M.arc_full("player", False, xp=False))
        target = target_of(arc_compact(M.arc_full("player", True, xp=False)))
        tot = target_of(M.pet_frame("player"), "targettarget")
        focus = arc_compact(M.arc_full("focus", True, xp=False), focus=True)
        pet = M.pet_frame("pet")
        party = M.pet_frame("party1")
    elif n == "Skewed":
        player = M.skewed_frame("player", False, "full", xp=False)
        target = target_of(M.skewed_frame("player", True, "full", xp=False))
        tot = target_of(M.skewed_frame("player", False, "small"), "targettarget")
        focus = M.skewed_frame("focus", True, "medium")
        pet = M.skewed_frame("pet", False, "small")
        party = M.skewed_frame("party1", False, "small")
        small_h = 48
    else:
        # the small Circled frames lose the level line at game size (name and percent only)
        player = M.circled_frame("player", False, "full", xp=False)
        target = target_of(M.circled_frame("player", True, "full", xp=False))
        tot = target_of(M.drop(M.circled_frame("player", False, "small"), "Level Text"), "targettarget")
        focus = M.circled_frame("focus", True, "medium")
        pet = M.drop(M.circled_frame("pet", False, "small"), "Level Text")
        party = M.drop(M.circled_frame("party1", False, "small"), "Level Text")
        small_h = 54
    big_h = 90 if n == "Circled" else 100
    return dict(player=compact(player, 300, big_h), target=compact(target, 300, big_h), tot=compact(tot, 190, small_h),
                focus=compact(focus, 240, 74), pet=compact(pet, 180, small_h), party=compact(party, 200, max(50, small_h)),
                raid=M.RAID_CELLS[n]())

# ------------------------------------------------------------------ bars
BAR_W, BAR_H = 556, 50          # 12 buttons of 42 px with 4 px gaps (and 4 px round them)
ROW1_Y, ROW2_Y = 1028, 956      # bottom row (bar 1, micro menu, bags) and the row above (bars 2 and 3)
BAR_L, BAR_R = 372, 1540        # the bottom block, the XP bar runs across it between the rows

def bar_plate(F, name, x0, y0, x1, y1, m=2):
    return F.plate(name, x0 - m - 2, y0 - m, x1 + m + 2, y1 + m, o=0.9)

def action_bars(F):
    L = []
    rows = [(1, BAR_L, ROW1_Y), (2, BAR_L, ROW2_Y), (3, BAR_R - BAR_W, ROW2_Y)]
    for k, x, y in rows: L += bar_plate(F, "Bar %d Plate" % k, x, y, x + BAR_W, y + BAR_H)
    for k, x, y in rows: L.append(M.actionbar_layer("Action Bar %d" % k, x, y, x + BAR_W, y + BAR_H, k, 12, 1))
    return L

def side_bars(F, x=1812, y=298):
    """Bars 5 (MultiBarLeft) and 4 (MultiBarRight) standing on the right edge, 12 rows of one button."""
    L = F.plate("Plate", x - 4, y - 3, x + 2 * BAR_H + 6, y + BAR_W + 3, o=0.9)
    for k, xx in ((5, x), (4, x + BAR_H + 2)):
        L.append(M.actionbar_layer("Action Bar %d" % k, xx, y, xx + BAR_H, y + BAR_W, k, 12, 12))
    return L

def small_bar(F, name, bar_id, buttons, x, y, size=28):
    h = size + 4; gap = h * 0.08; w = round(buttons * (h - gap) + gap)     # square buttons, a gap of 8 % of the height
    return bar_plate(F, "Plate", x, y, x + w, y + h, m=2) + [M.actionbar_layer(name, x, y, x + w, y + h, bar_id, buttons, 1, radius=4)]

def xp_bar(F, x0=BAR_L, x1=BAR_R, y=1013, h=10):
    L = [shape("Plate", F.outline(x0 - 6, y - 3, x1 + 6, y + h + 3) if F.name != "Skewed" else poly((x0, y - 3), (x1 + 6, y - 3), (x1, y + h + 3), (x0 - 6, y + h + 3)),
               PANEL_BOT, PANEL_EDGE, 1.0, grad=panel_grad(y - 3, y + h + 3))]
    if F.name == "Circled":
        xb = make_shape("recle", x0, y, x1, y + h); L.append(bar("XP Bar", xb, (x0, y + h / 2), (x1, y + h / 2), "uf.player.xp", XP, props=dict(XP_PROPS, **{"shape.kind": "recle"})))
    elif F.name == "Skewed":
        L.append(bar("XP Bar", poly((x0 + 3, y), (x1, y), (x1 - 3, y + h), (x0, y + h)), (x0 + 1.5, y + h / 2), (x1 - 1.5, y + h / 2), "uf.player.xp", XP, props=dict(XP_PROPS)))
    elif F.name == "Blade":
        L.append(bar("XP Bar", poly((x0, y), (x1 - 5, y), (x1, y + h / 2), (x1 - 5, y + h), (x0, y + h)), (x0, y + h / 2), (x1, y + h / 2), "uf.player.xp", XP, props=dict(XP_PROPS)))
    else:
        L.append(bar("XP Bar", rect(x0, y, x1, y + h), (x0, y + h / 2), (x1, y + h / 2), "uf.player.xp", XP, props=dict(XP_PROPS)))
    L.append(text("XP Text", x0 + 200, y - 3, x1 - 200, y + h + 3, "XP {uf.player.xp}  ({uf.player.xp.percent})   Rested {uf.player.xp.rested}", 10, "CENTER", XP_TXT))
    return L

def micro_menu(F, x0=938, x1=1240, y=ROW1_Y, h=BAR_H):
    L = F.plate("Plate", x0, y - 2, x1, y + h + 2, o=0.9)
    L.append(shape("Micro Menu", rect(x0 + 8, y + 3, x1 - 8, y + h - 3), rgb("#10151B"), PANEL_EDGE, 0.8, props={"role": "micromenu"},
                   grad=panel_grad(y + 3, y + h - 3, 0.5)))
    return L

def bag_bar(F, x0=1248, x1=BAR_R + 4, y=ROW1_Y, h=BAR_H):
    L = F.plate("Plate", x0, y - 2, x1, y + h + 2, o=0.9)
    L.append(shape("Bags", rect(x0 + 8, y + 2, x1 - 46, y + h - 2), rgb("#3B3127"), rgb("#8C7046"), 0.8, props={"role": "bags"},
                   grad=grad_v(rgb("#4A3A28"), rgb("#1E1812"), y + 2, y + h - 2, o0=0.55, o1=0.55)))
    L.append(text("Free Slots Text", x1 - 46, y + 4, x1 - 6, y + h - 4, "{bags.free}", 10, "CENTER", SUB))
    return L

# ------------------------------------------------------------------ widgets in the family style
MAP_CX, MAP_CY, MAP_R, MAP_BEZ = 1818, 114, 86, 8

def minimap(F, cx=MAP_CX, cy=MAP_CY, r=MAP_R):
    L = []
    bez = MAP_BEZ
    bez_grad = grad_v(rgb("#5B6E83"), rgb("#141A22"), cy - r - bez, cy + r + bez, mid=(0.5, rgb("#26313E"), 1.0))
    if F.name in ("Arc", "Circled"):
        L.append(param("Map Bezel", "circle", cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez, rgb("#26313E"), INK, 1.2, grad=bez_grad))
        if F.name == "Circled":
            L.append(stroke("Bezel Ring", Path().arc(cx, cy, r + bez + 3, r + bez + 3, 130, 410).nodes(closed=False), F.accent, 2.0, cap=0))
            L.append(stroke("Bezel Ring Inner", Path().arc(cx, cy, r + 4, r + 4, 300, 600).nodes(closed=False), F.accent2, 1.5, cap=0))
        else:
            L.append(stroke("Bezel Light", Path().arc(cx, cy, r + 4, r + 4, 195, 345).nodes(closed=False), F.accent, 2.5, cap=0))
            L.append(stroke("Bezel Light Low", Path().arc(cx, cy, r + 4, r + 4, 20, 70).nodes(closed=False), F.accent2, 1.5, cap=0))
        L.append(param("Mini Map", "circle", cx - r, cy - r, cx + r, cy + r, rgb("#3A5A40"), INK, 1.2, props={"role": "minimap", "map.shape": "circle"}))
    else:
        L.append(shape("Map Bezel", F.outline(cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez), rgb("#26313E"), INK, 1.2, grad=bez_grad))
        L.append(stroke("Bezel Light", F.edge(cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez), F.accent, 2.0, cap=1))
        if F.name == "Skewed":   # the game draws maps square: a square inset that fits the slanted bezel
            q = r - 7; L.append(param("Mini Map", "square", cx - q, cy - q, cx + q, cy + q, rgb("#3A5A40"), INK, 1.2, props={"role": "minimap", "map.shape": "square"}))
        else:
            L.append(param("Mini Map", "square", cx - r, cy - r, cx + r, cy + r, rgb("#3A5A40"), INK, 1.2, props={"role": "minimap", "map.shape": "square"}))
    zy0, zy1 = 4, 26
    L.append(F.tab("Zone Plate", cx - 74, zy0, cx + 74, zy1, rgb("#1E2A38")))
    L.append(text("Zone Text", cx - 66, zy0, cx + 66, zy1, "{minimap.zone}", 12, "CENTER", LEVEL))
    # the settings button: a gear left of the zone plate (contract 0.4, section 7)
    gx, gy, gr = cx - 74 - 15, (zy0 + zy1) / 2, 11
    L += M.settings_gear(gx, gy, gr, edge=F.accent)
    by0 = cy + r + bez - 8; by1 = by0 + 22
    L.append(F.tab("Clock Plate", cx + 10, by0, cx + 84, by1, rgb("#1E2A38")))
    L.append(text("Clock Text", cx + 10, by0, cx + 84, by1, "{clock.time}", 11, "CENTER"))
    L.append(F.tab("Coordinates Plate", cx - 84, by0, cx + 2, by1, rgb("#1E2A38")))
    L.append(text("Coordinates Text", cx - 84, by0, cx + 2, by1, "{map.coords}", 10, "CENTER", SUB))
    return L

def chat(F, x=6, y=742, w=338, h=334):
    L = F.plate("Backdrop", x, y + 24, x + w, y + h, o=0.8)
    # the tab strip: the real Blizzard chat tabs are anchored over this layer (its name contains "tab")
    L.append(F.tab("Tab Strip", x + 4, y + 2, x + 200, y + 24, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(shape("Chat", F.inner(x + 8, y + 32, x + w - 8, y + h - 34), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props={"role": "chat"},
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y + 32, y + h - 34, o0=0.25, o1=0.6)))
    L.append(shape("Input Line", F.outline(x + 8, y + h - 28, x + w - 8, y + h - 6), rgb("#18212B"), PANEL_EDGE, 1.0, props={"role": "chatinput"},
                   grad=grad_v(rgb("#202B37"), rgb("#141A22"), y + h - 28, y + h - 6)))
    return L

def quest_tracker(F, x=1574, y=240, w=228, h=616):
    L = F.plate("Backdrop", x, y, x + w, y + h, o=0.55)
    L.append(F.tab("Header Plate", x + 4, y + 4, x + w - 4, y + 26, mix(GOLD, rgb("#18212B"), 0.6)))
    L.append(text("Header Text", x + 18, y + 4, x + 140, y + 26, "Quests", 13, "LEFT", LEVEL))
    L.append(text("Quest Count Text", x + 120, y + 4, x + w - 16, y + 26, "{quest.count}", 11, "RIGHT", SUB))
    L.append(stroke("Quest Marker", Path().pt(x + 6, y + 36).pt(x + 6, y + 120).nodes(closed=False), F.accent, 2.0, cap=1))
    L.append(M.quest_list("Quest List", x + 10, y + 32, x + w - 4, y + h - 6, 11))
    return L

def auras(F, x1, y, count, size, debuff=False, pad=6):
    """A row of aura icons right-aligned at x1 (box height = icon size), on a plate with room for the timers."""
    w = count * (size + 3) - 3; x0 = x1 - w
    L = F.plate("Plate", x0 - pad, y - 5, x1 + pad, y + size + 13, o=0.6, lit=True)
    if debuff: L[-1]["obj"]["stroke"] = L[-1]["obj"]["fill"] = rgb("#D0503C")
    L += M.aura_row("Debuffs" if debuff else "Buffs", x0, y, count, size, debuff)
    return L

def meter_panel(F, name, x0, y0, x1, y1, mode, rows, buttons=(), close=False, title="{meter.title}"):
    """A meter window: plate, header with the title (and buttons that open the other meter windows), the meter rows."""
    L = F.plate("Backdrop", x0, y0, x1, y1, o=0.85)
    hc = M.METER_COLOR.get(mode, THREAT)
    L.append(F.tab("Header Plate", x0 + 4, y0 + 4, x1 - 4, y0 + 24, mix(hc, rgb("#18212B"), 0.6)))
    bx = x1 - 8
    if close:
        L += F.button("Close Button", x1 - 28, y0 + 6, x1 - 10, y0 + 22, rgb("#A83A3A"), "X", 10, props={"role": "button", "button.action": "close"})
        bx = x1 - 32
    L.append(text("Title Text", x0 + 14, y0 + 4, bx - 4, y0 + 24, title, 11, "LEFT"))
    foot = 22 if buttons else 0
    bx = x0 + 8
    for label, action in buttons:     # footer: buttons that open the other meter windows
        bw = 10 + 7 * len(label)
        L += F.button("%s Button" % label, bx, y1 - 22, bx + bw, y1 - 6, rgb("#34465A"), label, 10, props={"role": "button", "button.action": action})
        bx += bw + 6
    L.append(M.meter_layer("Meter", x0 + 6, y0 + 28, x1 - 6, y1 - 6 - foot, mode, rows))
    return L

# ------------------------------------------------------------------ windows outside the page
SETTINGS_SECTIONS = ["settings.unit.frames.player.frame", "settings.unit.frames.target.frame", "settings.unit.frames.target.of.target",
                     "settings.unit.frames.focus.frame", "settings.unit.frames.pet.frame", "settings.unit.frames.party.frames",
                     "settings.unit.frames.raid.frames", "settings.unit.frames.portraits", "settings.unit.frames.elite.icons",
                     "settings.bars.action.bars", "settings.bars.pet.bar", "settings.bars.stance.bar", "settings.bars.micro.menu", "settings.bars.bag.bar",
                     "settings.bars.cast.bar", "settings.bars.xp.bar", "settings.bars.buff.bars", "settings.bars.debuff.bars",
                     "settings.maps.mini.map", "settings.maps.map", "settings.maps.zone.text", "settings.maps.coordinates", "settings.maps.clock",
                     "settings.widgets.chat", "settings.widgets.quest.tracker", "settings.widgets.damage.meter", "settings.widgets.healing.meter",
                     "settings.widgets.threat.meter", "settings.windows.skins",
                     "settings.general.scale", "settings.general.fonts", "settings.general.colours", "settings.general.profiles", "settings.general.keybindings"]

def settings_window(F, x, y, w=800, h=660):
    """The Settings Window, outside the page: title bar, a sidebar with every section, and the Unit Frames page
    (the bar options: incoming heal, shield, empty bar behind, Quartz-style lag bar and spark, rested XP)."""
    L = F.plate("Window", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 12, y + 10, x + w - 12, y + 50, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(text("Title Text", x + 40, y + 12, x + w - 80, y + 48, "sUIte Settings  -  %s UI" % F.name, 18, "LEFT"))
    L += F.button("Close Button", x + w - 56, y + 16, x + w - 24, y + 44, rgb("#A83A3A"), "X", 12, props={"role": "button", "button.action": "close"})
    sx0, sx1, sy0, sy1 = x + 14, x + 204, y + 62, y + h - 66
    L.append(shape("Sidebar", F.inner(sx0, sy0, sx1, sy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(sy0, sy1)))
    items = [("Unit Frames", True), ("Raid Frames", False), ("Cast Bar", False), ("XP Bar", False), ("Action Bars", False),
             ("Micro Menu, Bags", False), ("Buffs, Debuffs", False), ("Mini Map", False), ("Chat", False), ("Quest Tracker", False),
             ("Meters", False), ("Window Skins", False), ("General", False), ("Profiles", False)]
    for i, (it, sel) in enumerate(items):
        yy = sy0 + 8 + i * 37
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
        out.append(text("Label " + name, xx + 30, yy - 2, xx + 250, yy + 22, name, 13, "LEFT", WHITE if on else SUB))
        return out
    groups = [("Health bars", ["Incoming heal", "Shield", "Empty bar behind", "Class colours"]),
              ("Cast bars", ["Lag Bar", "Spark", "Empty bar behind", "Spell icon"]),
              ("XP bar", ["Rested XP", "XP text"]),
              ("Frames", ["Portraits", "Elite icons", "Guild names", "Party in raids"])]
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

def world_map(F, x, y, w=1002, h=668):
    L = F.plate("Window", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 8, y + 6, x + w - 8, y + 34, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(text("Zone Text", x + 30, y + 6, x + 400, y + 34, "{map.zone}", 15, "LEFT", LEVEL))
    L.append(text("Subzone Text", x + 300, y + 6, x + w - 50, y + 34, "{map.subzone}", 12, "RIGHT", SUB))
    L.append(F.tab("Close", x + w - 34, y + 10, x + w - 12, y + 30, rgb("#A83A3A")))
    if True:   # the game draws maps square
        L.append(param("World Map", "rect", x + 10, y + 42, x + w - 10, y + h - 30, rgb("#3A5A40"), INK, 1.2, props={"role": "map", "map.shape": "square"}))
    L.append(text("Coordinates Text", x + 16, y + h - 28, x + w - 16, y + h - 6, "{map.coords}", 12, "RIGHT", SUB))
    return L

def skin_window(F, title, x, y, w, h):
    """A skin for a Blizzard window: plate background with the lit edge, title bar with the title, a "Close"
    decoration under the Blizzard close button, and the inset where the window's content sits."""
    th = 20 if h < 320 else 24
    L = F.plate("Background", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 6, y + 5, x + w - 6, y + 5 + th, mix(F.accent, rgb("#18212B"), 0.7)))
    L.append(text("Title Text", x + 18, y + 5, x + w - 34, y + 5 + th, title, 12 if th < 24 else 13, "LEFT"))
    cs = th - 6
    L.append(shape("Close", F.outline(x + w - 10 - cs, y + 8, x + w - 10, y + 8 + cs) if F.name != "Circled" else make_shape("circle", x + w - 10 - cs, y + 8, x + w - 10, y + 8 + cs),
                   rgb("#A83A3A"), darker(rgb("#A83A3A"), 0.5), 1.0, grad=grad_v(lighter(rgb("#A83A3A"), 0.25), darker(rgb("#A83A3A"), 0.25), y + 8, y + 8 + cs)))
    L.append(shape("Content Inset", F.inner(x + 8, y + th + 12, x + w - 8, y + h - 8), rgb("#0E131A"), rgb("#222C38"), 1.0,
                   grad=panel_grad(y + th + 12, y + h - 8, 0.7)))
    return L

# ------------------------------------------------------------------ one complete UI
FAMILIES = [
    Family("Blade", rgb("#5FB0F0"), rgb("#9FD4FF"), "Chamfered steel plates with ice-blue edges: stepped health and resource blades, a chevron cast row with lag bar and spark, Grid2-style chamfered raid cells, and matching bars, mini map, chat, quest list, meters and window skins."),
    Family("Arc", rgb("#4FD8C4"), rgb("#9AF0E2"), "Comet-shaped frames with a resource ring round the portrait, a curved health swoosh and a bent cast bar with lag and spark, round raid portraits with a resource arc and a health arc, round mini map and bowed teal-edged panels and window skins."),
    Family("Skewed", rgb("#E2B04A"), rgb("#F4D488"), "A modern take on the classic frame: everything leans on one slant, with slanted portraits, layered plates, gold fins and level tags, parallelogram bars and raid cells, and slanted panels and window skins."),
    Family("Circled", rgb("#A98BFF"), rgb("#D2C2FF"), "Health and resource bars wrap round a round portrait and run straight out into bars that carry the numbers; raid cells with rings that nearly close round the portrait, pill-shaped panels, a ringed round mini map and violet-edged window skins."),
]

# what the meter header buttons open (name of the offscreen meter window parent)
METER_WINDOWS = [("DPS Meter", "Damage Meter", "dps"), ("HPS Meter", "Healing Meter", "hps"), ("Damage Taken Meter", "Damage Meter", "taken")]

def offscreen_grid(sizes, x0=2040, y0=0, max_w=4400, gap=60):
    """Shelf-packs the windows outside the page, right of it, in the given order. Returns [(x, y)]."""
    out = []; x = x0; y = y0; row_h = 0
    for w, h in sizes:
        if x > x0 and x + w > x0 + max_w:
            x = x0; y += row_h + gap; row_h = 0
        out.append((x, y)); x += w + gap; row_h = max(row_h, h)
    return out

def build_ui(F):
    fr = frames(F)
    def themed(layers): return recolor(layers, {ACCENT: F.accent}) if F.accent != ACCENT else layers
    P = []   # (name, type, props, layers)
    # ---- unit frames
    player = right_at(fr["player"], 925, 694)
    target = place(fr["target"], 995, 694)
    pl, pt, pr, pb = bounds(player); tl, tt, tr, tb = bounds(target)
    P.append(("Player Frame", "Player Frame", {"unit": "player"}, themed(player)))
    P.append(("Target Frame", "Target Frame", {"unit": "target"}, themed(target)))
    P.append(("Target of Target", "Target of Target Frame", {"unit": "targettarget"}, themed(place(fr["tot"], tr + 12, 704))))
    P.append(("Focus Frame", "Focus Frame", {"unit": "focus"}, themed(place(fr["focus"], 660, 560))))
    P.append(("Pet Frame", "Pet Frame", {"unit": "pet"}, themed(place(fr["pet"], pl, pb + 10))))
    P.append(("Party Frames", "Party Frames", {"group.count": "4"}, themed(place(fr["party"], 14, 478))))
    P.append(("Raid Frames", "Raid Frames", {"group.count": "40", "group.when": "raid"}, themed(place(fr["raid"], 14, 236))))
    # ---- bars
    P.append(("Action Bars", "Action Bars", {}, themed(action_bars(F))))
    P.append(("Side Bars", "Action Bars", {}, themed(side_bars(F))))
    P.append(("Pet Bar", "Pet Bar", {}, themed(small_bar(F, "Pet Bar", "pet", 10, BAR_L, 916))))
    P.append(("Stance Bar", "Stance Bar", {}, themed(small_bar(F, "Stance Bar", "stance", 8, BAR_L + 316, 916))))
    P.append(("XP Bar", "XP Bar", {}, themed(xp_bar(F))))
    P.append(("Micro Menu", "Micro Menu", {}, themed(micro_menu(F))))
    P.append(("Bag Bar", "Bag Bar", {}, themed(bag_bar(F))))
    # ---- widgets
    P.append(("Mini Map", "Mini Map", {}, themed(minimap(F))))
    P.append(("Buffs", "Buff Bar", {}, themed(auras(F, 1701, 10, 12, 24))))
    P.append(("Debuffs", "Debuff Bar", {}, themed(auras(F, 1701, 58, 8, 28, debuff=True))))
    P.append(("Quest Tracker", "Quest Tracker", {}, themed(quest_tracker(F))))
    P.append(("Chat", "Chat Widget", {}, themed(chat(F))))
    # meters: bottom right above the bags' row end; the header buttons open the other meter windows (filled in below)
    P.append(("Damage Meter", "Damage Meter", {}, None))
    P.append(("Healing Meter", "Healing Meter", {}, None))
    P.append(("Threat Meter", "Threat Meter", {}, themed(meter_panel(F, "Threat Meter", 1330, 596, 1500, 690, "threat", 4))))
    # ---- outside the page
    off = [("Settings Window", "Settings Window", 800, 660), ("World Map", "Map", 1002, 668)]
    off += [(n, t, 240, 196) for n, t, _ in METER_WINDOWS]
    off += [(t, t, w, h) for t, _, w, h in M.WINDOW_SKINS]
    off = off[:2] + sorted(off[2:], key=lambda o: (-o[3], -o[2]))      # rows of windows of about the same height
    pos = offscreen_grid([(w, h) for _, _, w, h in off])
    names = [p[0] for p in P] + [o[0] for o in off]
    tid = {n: i + 1 for i, n in enumerate(names)}       # tree ids: parents are 1..N in this order
    assert len(tid) == len(names), "parent names must be unique"
    for (n, t, w, h), (x, y) in zip(off, pos):
        if t == "Settings Window":
            links = ";".join(str(tid[m]) for m in names if m != n)
            P.append((n, t, {"settings.links": links, "settings.sections": ";".join(SETTINGS_SECTIONS)}, themed(settings_window(F, x, y, w, h))))
        elif t == "Map":
            P.append((n, t, {}, themed(world_map(F, x, y, w, h))))
        elif n in [m[0] for m in METER_WINDOWS]:
            mode = [m[2] for m in METER_WINDOWS if m[0] == n][0]
            P.append((n, t, {}, themed(meter_panel(F, n, x, y, x + w, y + h, mode, 8, close=True))))
        else:
            title = [s[1] for s in M.WINDOW_SKINS if s[0] == t][0]
            P.append((n, t, {}, themed(skin_window(F, title, x, y, w, h))))
    # the two meters on the page, with their buttons
    for i, (n, t, props, L) in enumerate(P):
        if n == "Damage Meter":
            P[i] = (n, t, props, themed(meter_panel(F, n, 1552, 866, 1732, 1076, "damage", 7,
                                                     buttons=(("DPS", "open:%d" % tid["DPS Meter"]), ("Taken", "open:%d" % tid["Damage Taken Meter"])))))
        elif n == "Healing Meter":
            P[i] = (n, t, props, themed(meter_panel(F, n, 1736, 866, 1916, 1076, "healing", 7, buttons=(("HPS", "open:%d" % tid["HPS Meter"]),))))
    assert [p[0] for p in P] == names
    return P

# ------------------------------------------------------------------ checks
ON_PAGE_ALLOWED_OVERLAP = set()   # pairs of parent names that may overlap (none at the moment)
WINDOW_TYPES = [w[0] for w in M.WINDOW_SKINS]
METER_MODES = ["damage", "healing", "dps", "hps", "taken", "threat"]
NEW_SECTIONS = ["settings.bars.micro.menu", "settings.bars.bag.bar", "settings.widgets.healing.meter", "settings.windows.skins"]

def check(parents, doc_bytes):
    """Loads the file again and checks it against the export contract 0.4. Returns (doc, report lines)."""
    import suidoc
    d = suidoc.parse(doc_bytes); assert d["end"] == len(doc_bytes)
    rep = []
    tree = d["tree"]; par = {t["id"]: t for t in tree if t["kind"] == 1}
    layers_of = {pid: [t for t in tree if t["parent"] == pid] for pid in par}
    assert len(par) == len(parents)
    # every Action Layer has its Region and Pathing line
    for t in tree:
        if t["kind"] == 4:
            objs = [o for o in d["objs"] if o["node"] == t["id"]]
            assert any(o["type"] == 2 and not o["closed"] and len(o["nodes"]) >= 2 for o in objs), "Action Layer without a Pathing line: " + t["name"]
            assert any(o["closed"] for o in objs), "Action Layer without a Region: " + t["name"]
    # on the page / outside it
    boxes = {}
    for k, (name, typ, props, layers) in enumerate(parents):
        l, t, r, b = bounds(layers)
        inside = l >= 0 and t >= 0 and r <= PAGE_W and b <= PAGE_H
        outside = l > PAGE_W or r < 0 or t > PAGE_H or b < 0
        if typ in WINDOW_TYPES or typ in ("Settings Window", "Map") or name in [m[0] for m in METER_WINDOWS]:
            assert outside, name + " must lie fully outside the page"
        else:
            assert inside, "%s leaves the page: %s" % (name, (l, t, r, b)); boxes[name] = (l, t, r, b)
    # on-page parents must not overlap each other: no shape of one parent may cover a shape of another (the boxes of
    # the shapes are compared, texts left out; a parent's box may span another one, like the XP bar between the rows)
    shapes = {n: [bounds([L]) for L in Ls if L["props"].get("role") != "text"] for n, t, p, Ls in parents if n in boxes}
    for n, t, p, Ls in parents:   # group parents: the whole grid the addon builds (4 px between cells)
        if n in boxes and p.get("group.count"):
            l, t0, r, b = boxes[n]; cnt = int(p["group.count"]); cols = (cnt + 4) // 5 if t == "Raid Frames" else 1
            rows = min(cnt, 5) if t == "Raid Frames" else cnt
            boxes[n] = (l, t0, l + cols * (r - l + 4) - 4, t0 + rows * (b - t0 + 4) - 4); shapes[n].append(boxes[n])
            assert boxes[n][2] <= PAGE_W and boxes[n][3] <= PAGE_H, n + ": the cells leave the page"
    nm = list(boxes)
    for i in range(len(nm)):
        for j in range(i + 1, len(nm)):
            for a in shapes[nm[i]]:
                for c in shapes[nm[j]]:
                    ox = min(a[2], c[2]) - max(a[0], c[0]); oy = min(a[3], c[3]) - max(a[1], c[1])
                    if ox > 1.5 and oy > 1.5 and (nm[i], nm[j]) not in ON_PAGE_ALLOWED_OVERLAP:
                        raise AssertionError("on-page parents overlap: %s and %s (%.0f x %.0f px at %.0f, %.0f)" % (nm[i], nm[j], ox, oy, max(a[0], c[0]), max(a[1], c[1])))
    rep.append("%d parents on the page, no shapes overlapping; %d outside it" % (len(boxes), len(parents) - len(boxes)))
    # action bars: one layer per Blizzard bar, no parent-level count
    bars = []
    for pid, t in par.items():
        assert "actionbar.count" not in t["props"], t["name"] + ": no parent-level actionbar.count"
        for L in layers_of[pid]:
            if L["props"].get("role") == "actionbar":
                P = L["props"]; assert P.get("actionbar.bar") and P.get("actionbar.buttons") and P.get("actionbar.rows"), L["name"] + ": actionbar.bar/buttons/rows"
                bars.append(P["actionbar.bar"])
    assert sorted(bars) == sorted(["1", "2", "3", "4", "5", "pet", "stance"]), bars
    rep.append("action bars: " + ", ".join(bars))
    # auras have filters: Buffs HELPFUL, Debuffs HARMFUL
    for pid, t in par.items():
        for L in layers_of[pid]:
            if L["props"].get("role") == "aura":
                want = "HARMFUL" if t["type"] == "Debuff Bar" else "HELPFUL"
                assert L["props"].get("aura.filter") == want, "%s/%s: aura.filter %s" % (t["name"], L["name"], want)
    # roles that must be there, and in the right parent type
    def roles(typ): return [L["props"].get("role") for pid, t in par.items() if t["type"] == typ for L in layers_of[pid]]
    for typ, role in (("Chat Widget", "chat"), ("Chat Widget", "chatinput"), ("Quest Tracker", "questlist"), ("Micro Menu", "micromenu"),
                      ("Bag Bar", "bags"), ("Mini Map", "minimap"), ("Mini Map", "button")):
        assert role in roles(typ), "%s needs a %s layer" % (typ, role)
    qt = [t for t in par.values() if t["type"] == "Quest Tracker"][0]
    assert not any("{quest.title}" in L["props"].get("text.value", "") for L in layers_of[qt["id"]]), "Quest Tracker: single quest texts"
    assert any("{quest.count}" in L["props"].get("text.value", "") for L in layers_of[qt["id"]]), "Quest Tracker: header with {quest.count}"
    mm = [t for t in par.values() if t["type"] == "Mini Map"][0]
    assert any(L["props"].get("role") == "button" and L["props"].get("button.action") == "settings" for L in layers_of[mm["id"]]), "settings gear"
    # buttons: open:<id> names an existing offscreen parent
    for pid, t in par.items():
        for L in layers_of[pid]:
            a = L["props"].get("button.action", "")
            if a.startswith("open:"): assert int(a[5:]) in par and par[int(a[5:])]["name"].endswith("Meter"), a
    # meters: every mode
    modes = [L["props"].get("meter.mode") for pid in par for L in layers_of[pid] if L["props"].get("role") == "meter"]
    assert sorted(set(modes)) == sorted(METER_MODES), modes
    rep.append("meter modes: " + ", ".join(modes))
    # every window type present (and its Close decoration and title)
    types = [t["type"] for t in par.values()]
    for wt in WINDOW_TYPES:
        assert wt in types, "missing window " + wt
        w = [t for t in par.values() if t["type"] == wt][0]
        names = [L["name"] for L in layers_of[w["id"]]]
        assert "Close" in names and "Title Text" in names and "skin.frame" not in w["props"], wt
    rep.append("%d window skins (every type in contract section 3)" % len(WINDOW_TYPES))
    # group frames: one cell each
    raid = [t for t in par.values() if t["type"] == "Raid Frames"]
    assert raid and raid[0]["props"].get("group.count") == "40" and raid[0]["props"].get("group.when") == "raid", "Raid Frames parent"
    assert all("uf.raid." in L["props"].get("bar.source", "uf.raid.") for L in layers_of[raid[0]["id"]]), "raid cell ids"
    pty = [t for t in par.values() if t["type"] == "Party Frames"][0]
    assert pty["props"].get("group.count") == "4"
    rb = bounds([L for n, t, p, Ls in parents if n == "Raid Frames" for L in Ls])
    rep.append("raid cell %.0f x %.0f (40 cells, columns of 5: %.0f x %.0f on screen)" % (rb[2] - rb[0], rb[3] - rb[1], 8 * (rb[2] - rb[0] + 4) - 4, 5 * (rb[3] - rb[1] + 4) - 4))
    # unit frame sizes and text sizes
    for n in ("Player Frame", "Target Frame"):
        b = bounds([L for nn, t, p, Ls in parents if nn == n for L in Ls]); w, h = b[2] - b[0], b[3] - b[1]
        assert w <= 302 and h <= 102, "%s is %.0f x %.0f" % (n, w, h)
        rep.append("%s %.0f x %.0f at (%.0f, %.0f)" % (n, w, h, b[0], b[1]))
    for nn, t, p, Ls in parents:
        if t in ("Player Frame", "Target Frame", "Target of Target Frame", "Focus Frame", "Pet Frame", "Party Frames", "Raid Frames"):
            for L in Ls:
                if L["props"].get("role") == "text":
                    sz = float(L["props"]["text.size"]); assert 10 <= sz <= 13, "%s/%s text size %s" % (nn, L["name"], sz)
                    assert "{uf.player.heal}" not in L["props"]["text.value"], "heal clutter in " + nn
    # every text fits its box: the width is estimated from the preview value (token samples from text_sources.txt)
    samples = {}
    tsf = os.path.join(HERE, "..", "..", "objects", "data", "text_sources.txt")
    for line in open(tsf, encoding="utf-8"):
        if "|" in line and not line.startswith("#"):
            parts = line.rstrip("\n").split("|"); samples[parts[1]] = parts[2] if len(parts) > 2 else ""
    import re
    tight = []
    for nn, t, p, Ls in parents:
        for L in Ls:
            if L["props"].get("role") != "text": continue
            v = re.sub(r"\{([^}]*)\}", lambda m: samples.get(m.group(1), m.group(1)), L["props"]["text.value"])
            l, tt, r, b = bounds([L]); est = len(v) * float(L["props"]["text.size"]) * 0.5
            if est > (r - l) + 6: tight.append("%s/%s (%r: ~%.0f px in %.0f)" % (nn, L["name"], v, est, r - l))
    assert not tight, "texts that don't fit their box: " + "; ".join(tight[:12])
    rep.append("every text fits its box (estimated)")
    # the Settings Window links every other parent and lists the sections
    sw = [t for t in par.values() if t["type"] == "Settings Window"][0]
    links = set(int(v) for v in sw["props"]["settings.links"].split(";"))
    assert links == set(par) - {sw["id"]}, "settings.links must name every other parent"
    secs = sw["props"]["settings.sections"].split(";")
    for s in NEW_SECTIONS: assert s in secs, s
    rep.append("Settings Window links %d parents, %d sections" % (len(links), len(secs)))
    return d, rep

def write_ui(F, store, thumbs=True):
    parents = build_ui(F)
    b = M.build_multi_doc(parents)
    d, rep = check(parents, b)
    folder = os.path.join(store, "%s UI" % F.name); os.makedirs(folder, exist_ok=True)
    doc = os.path.join(folder, "design.suiDoc"); open(doc, "wb").write(b)
    info = ["name=%s UI" % F.name, "format=6", "date=" + DATE, "author=sUIte", "description=" + F.desc,
            "parents=" + "; ".join("%s (%s)" % (n, t) for n, t, _, _ in parents)]
    open(os.path.join(folder, "info.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(info) + "\n")
    thumb = os.path.join(folder, "thumbnail.png")
    if thumbs and os.path.isfile(EXE):
        r = subprocess.run([EXE, "--thumbnail", doc, thumb, "960", "540"], timeout=180)
        if r.returncode != 0: print("thumbnail failed for", F.name, r.returncode)
    return folder, parents, rep

if __name__ == "__main__":
    store = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "store")
    for F in FAMILIES:
        folder, parents, rep = write_ui(F, store)
        print("wrote", os.path.abspath(folder), len(parents), "parents,", sum(len(p[3]) for p in parents), "layers")
        for line in rep: print("   ", line)
