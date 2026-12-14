# Writes the complete, ready-to-export UIs: presets/store/<Name>/design.suiDoc, thumbnail.png and info.txt.
# Run from this folder:  python make_full_uis.py [../store]
#
# Four families, built around the ready-made unit frames in make_elements.py (Blade, Arc, Skewed, Circled). Each UI is
# one .suiDoc with many parents (format 6; each parent's layers follow it in the tree). Sizes follow a normal 1920 x 1080
# game screen: 42 px action buttons, a 338 x 334 chat bottom left, a 180 px mini map top right.
#
# Layout (sUIte 0.5.0 contract, section 8, still valid):
#   - Player Frame just right of the chat (left edge x 352, top y 764) with the player's cast bar, the XP bar and the
#     stance/form bar INSIDE it; Target Frame mirrored on the other side (right edge 1920 - 352 = 1568, same top) with the
#     target's cast bar inside it. Nothing beside either frame in its horizontal band (the chat excepted).
#   - Pet Bar directly above the Player Frame, Pet Frame above the Pet Bar; Target of Target directly above the Target
#     Frame, Threat (type Threat Meter, show.when target) directly under it.
#   - Action bars 1-3 stacked in the bottom centre between the two frames' columns, under their bands; side bars 4 and 5
#     on the right edge under the mini map; Micro Menu under the player, Bag Bar under the target.
#   - ONE Meter (type Damage Meter; mode chosen in game by clicking its title), buffs and debuffs as bars (Elkano's Buff
#     Bars style, rows top to bottom, a cloned aura.time template bar), a quest tracker with progress bars (a cloned
#     quest.progress template bar: curved for Arc/Circled, skewed for Blade/Skewed).
# Outside the page (hidden until opened), in a tidy grid right of it:
#   - the Settings Window: the MASTER of the look. It carries every style part (style.part: panel, titlebar, close,
#     inset, button, checkbox, slider, dropdown, menu, tab, scrollbar, editbox, slot, tooltip, row ...) and real pages
#     (a sidebar tab per section) with working controls (control.kind toggle/slider/dropdown/value/list/scroll) bound to
#     every setting key. Kit parts that never show in the window itself (menu, tooltip, slot, scrollbar, editbox, ...) sit
#     on a page without a tab ("Style Kit"), so they are only read by the exporter.
#   - the Bag Window (sUIte's one-bag: bagitems, bagsearch, bagmoney, bagcurrency, bagbar, bagtools), the World Map and
#     one skin parent for every Blizzard window type, all built from the Settings Window's chrome (same panel, title bar,
#     close and inset); skins have stretch = fit. Stack levels: Settings Window 1, Bag Window 2, other windows 3.
# sUIte 0.6.0 (contract 0.6, sections 5-7):
#   - ONE XP bar in the whole UI, only in the Player Frame: rested XP, bar.segments 10, the text {uf.player.xp.full}
#     (numbers, %, rested number and rested %). The stance strip sits between the frame and the XP plate with
#     collapse = nostance: without stances/forms it is removed, the XP plate moves up and the frame gets shorter.
#   - every layer of the Pet Bar has collapse = nopet (it costs no space without a pet); health and resource bars have
#     bar.color auto (green -> yellow -> red / power type colours); nothing is drawn over action, bag or micro buttons.
#   - the chat is sUIte's own: one chat layer filling the box (its tabs are drawn inside it) and one chatinput layer.
#   - packs: the whole UI is a group parent with pack.kind UI holding nested groups (UF, Action Bar, Widget, Map, Chat,
#     Window Pack) that cover every parent. Written as format 8 (nested parents); SUITE_NEST=0 writes the 0.5 flat file.
#   - check() also proves: one XP bar, the collapse, the micro menu free of anything else, no parent boxes overlapping,
#     the packs covering every parent.
# Every family has one shape language for its plates (Blade: chamfered cuts, Arc: bowed tops and round corners,
# Skewed: parallelograms, Circled: pills and rings) and one accent colour.
# The thumbnail is drawn by the designer itself:  sUIteDesigner.exe --thumbnail design.suiDoc thumbnail.png 960 540
import math, os, re, struct, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_elements as M
from make_elements import (rgb, hexc, mix, lighter, darker, Path, poly, rect, shape, stroke, param, text, bar, make_shape,
                           grad_v, grad_h, panel_grad, at, moved, scaled, bounds, target_of, retarget, tok, arc_band, radial,
                           PANEL_BOT, PANEL_TOP, PANEL_EDGE, INK, WHITE, SUB, LEVEL, DIM, GOLD, STEEL_A, STEEL_B, ACCENT, ACTION,
                           XP, XP_PROPS, XP_TXT, HEALTH, THREAT, XP_FULL_SAMPLE, xp_text, color_auto, with_collapse)

EXE = os.path.normpath(os.path.join(HERE, "..", "..", "sUIteDesigner.exe"))
PAGE_W, PAGE_H = 1920, 1080
DATE = "2026-12-14"
VERSION = "0.6.0"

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
def bottom_at(layers, x, yb):
    l, t, r, b = bounds(layers); return moved(layers, x - l, yb - b)
def right_bottom_at(layers, xr, yb):
    l, t, r, b = bounds(layers); return moved(layers, xr - r, yb - b)
def suffixed(layers, suffix): return [dict(L, name=L["name"] + " " + suffix) for L in layers]
def with_props(L, **P):
    L["props"].update(P); return L
def part(L, name):
    """Marks a layer as a part of the style kit (contract 0.5, section 1)."""
    L["props"]["style.part"] = name; return L
def ctl(kind, bind, part=None, page=None, options=None):
    """Designer props of a control layer (contract 0.5, section 2c)."""
    P = {"control.kind": kind, "control.bind": bind}
    if part: P["control.part"] = part
    if options: P["control.options"] = options
    if page: P["control.page"] = page
    return P
def on_page(layers, page):
    for L in layers: L["props"]["control.page"] = page
    return layers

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

    def pill(self, x0, y0, x1, y1):
        """Small controls (slider tracks, scrollbars): pills for Arc and Circled, the plate outline for the others."""
        if self.name in ("Arc", "Circled"): return make_shape("recle", x0, y0, x1, y1)
        return self.outline(x0, y0, x1, y1)

    def box(self, x0, y0, x1, y1):
        """A check box / slot."""
        if self.name == "Circled": return make_shape("rounded", x0, y0, x1, y1, radius=min(6, (y1 - y0) / 3))
        if self.name == "Arc": return make_shape("rounded", x0, y0, x1, y1, radius=min(5, (y1 - y0) / 4))
        return self.outline(x0, y0, x1, y1)

    def knob(self, cx, cy, r):
        if self.name in ("Arc", "Circled"): return make_shape("circle", cx - r, cy - r, cx + r, cy + r)
        if self.name == "Skewed": return poly((cx - r * 0.4, cy - r), (cx + r, cy - r), (cx + r * 0.4, cy + r), (cx - r, cy + r))
        return poly((cx - r * 0.6, cy - r), (cx + r * 0.6, cy - r), (cx + r, cy), (cx + r * 0.6, cy + r), (cx - r * 0.6, cy + r), (cx - r, cy))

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

    def tbar(self, name, x0, y0, x1, y1, source, color, props=None, curved=None):
        """A template bar in the family style (quest.progress, aura.time, meter.row ...): Blade a chamfered blade with a
        chevron tip, Skewed a parallelogram, Arc a gently bowed band, Circled a pill."""
        h = y1 - y0; ym = (y0 + y1) / 2; P = dict(props or {})
        if self.name == "Blade":
            c = h * 0.5
            return bar(name, poly((x0, y0), (x1 - c, y0), (x1, ym), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c)), (x0, ym), (x1, ym), source, color, props=P)
        if self.name == "Skewed":
            s = h * 0.6
            return bar(name, poly((x0 + s, y0), (x1, y0), (x1 - s, y1), (x0, y1)), (x0 + s / 2, ym), (x1 - s / 2, ym), source, color, props=P)
        if self.name == "Arc" and (curved is None or curved):
            W = x1 - x0; sag = max(2.0, min(6.0, W * 0.025)); R = (W * W / 4 + sag * sag) / (2 * sag) + h / 2
            half = math.degrees(math.asin((W / 2) / (R - h / 2)))
            n, s0, e0 = arc_band(x0 + W / 2, y0 + R, R - h, R, 270 - half, 270 + half)
            return bar(name, n, s0, e0, source, color, grad=M.radial_rev(color, x0 + W / 2, y0 + R, R - h, R), props=P)
        P["shape.kind"] = "recle"
        return bar(name, make_shape("recle", x0, y0, x1, y1), (x0, ym), (x1, ym), source, color, props=P)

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
    """{key: layers} for the unit frames of a family, already at game size (placed at 0, 0). The player and target
    frames carry their cast row (cast bar with lag bar and spark, spell icon, name, time)."""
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

def xp_shape(F, name, x0, x1, y, h):
    """The XP bar in the family shape (rested XP and the empty part drawn, bar.segments 10: sUIte 0.6 default)."""
    P = dict(XP_PROPS); ym = y + h / 2
    if F.name in ("Circled", "Arc"):
        P["shape.kind"] = "recle"
        return bar(name, make_shape("recle", x0, y, x1, y + h), (x0, ym), (x1, ym), "uf.player.xp", XP, props=P)
    if F.name == "Skewed":
        return bar(name, poly((x0 + 3, y), (x1, y), (x1 - 3, y + h), (x0, y + h)), (x0 + 1.5, ym), (x1 - 1.5, ym), "uf.player.xp", XP, props=P)
    return bar(name, poly((x0, y), (x1 - 5, y), (x1, ym), (x1 - 5, y + h), (x0, y + h)), (x0, ym), (x1, ym), "uf.player.xp", XP, props=P)

STANCE_GAP = 4      # between the frame, the stance strip and the XP plate (collapse moves the XP plate up by strip + gap)
XP_PLATE_H = 24     # the XP plate under the stance strip: a 14 px XP bar with the full XP text on it
def player_uf(F, frame):
    """The complete Player Frame (sUIte 0.6): the compact frame (with its cast row), under it the stance/form strip
    (small buttons along the frame, collapse = nostance: without stances or forms the strip is removed and the XP
    plate below moves up, so the frame gets shorter), then the ONE XP bar of the UI on its own plate, with rested XP,
    10 segments and the text {uf.player.xp.full} (numbers, %, rested number and rested %)."""
    l, t, r, b = bounds(frame)
    size = min(24.0, ((r - l) - 34) / 10.0)
    sx0, sy0 = l + 18, b + 2
    L = list(frame)
    L.append(with_collapse(M.actionbar_layer("Stance Bar", sx0, sy0, sx0 + 10 * size, sy0 + size, "stance", 10, 1, radius=3), "nostance"))
    y0 = sy0 + size + STANCE_GAP; y1 = y0 + XP_PLATE_H
    L.append(shape("XP Plate", F.outline(l + 6, y0, r - 4, y1), PANEL_BOT, PANEL_EDGE, 1.2, grad=panel_grad(y0, y1, 0.94)))
    L.append(stroke("XP Plate Edge", Path().pt(l + 40, y1).pt(r - 30, y1).nodes(closed=False), F.accent, 1.0, cap=1))
    L.append(xp_shape(F, "XP Bar", l + 16, r - 12, y0 + 5, 14))
    L.append(text("XP Text", l + 16, y0 + 4.5, r - 12, y0 + 19.5, xp_text(), 10, "CENTER", XP_TXT))
    return L

def collapsed(layers, when):
    """What the addon does with collapse = <when> when the condition holds (contract 0.6, section 5): the layers with
    that collapse are removed and every layer whose top is at or below their bottom moves up by their height + the gap
    to the next layer. Returns the remaining layers (moved copies)."""
    gone = [L for L in layers if L["props"].get("collapse") == when]
    if not gone: return list(layers)
    gl, gt, gr, gb = bounds(gone)
    rest = [L for L in layers if L["props"].get("collapse") != when]
    below = [L for L in rest if bounds([L])[1] >= gb - 0.5]
    gap = (min(bounds([L])[1] for L in below) - gb) if below else 0.0
    shift = (gb - gt) + gap
    return [moved([L], 0, -shift)[0] if L in below else L for L in rest]

# ------------------------------------------------------------------ page layout (contract 0.5, section 8)
CHAT_X, CHAT_Y, CHAT_W, CHAT_H = 6, 742, 338, 334
UF_TOP = 764
PLAYER_X = CHAT_X + CHAT_W + 8          # 352: just right of the chat
TARGET_XR = PAGE_W - PLAYER_X           # 1568: mirrored
UF_W = 300
BAR_W, BAR_H = 556, 50                  # 12 buttons of 42 px with 4 px gaps (and 4 px round them)
BAR_X = (PAGE_W - BAR_W) // 2           # 682: centred between the two frames' columns
ROW1_Y, ROW2_Y, ROW3_Y = 1028, 974, 920 # bars 1, 2, 3 from the bottom up
SIDE_X, SIDE_Y = 1812, 203              # side bars under the mini map, ending above the target's band
MAP_CX, MAP_CY, MAP_R, MAP_BEZ = 1818, 106, 82, 8
METER_BOX = (1576, 870, 1916, 1076)     # bottom right, under the target's band (mirror of the chat)

def bar_plate(F, name, x0, y0, x1, y1, m=2):
    return F.plate(name, x0 - m - 2, y0 - m, x1 + m + 2, y1 + m, o=0.9)

def action_bars(F):
    L = []
    rows = [(1, BAR_X, ROW1_Y), (2, BAR_X, ROW2_Y), (3, BAR_X, ROW3_Y)]
    for k, x, y in rows: L += bar_plate(F, "Bar %d Plate" % k, x, y, x + BAR_W, y + BAR_H)
    for k, x, y in rows: L.append(M.actionbar_layer("Action Bar %d" % k, x, y, x + BAR_W, y + BAR_H, k, 12, 1))
    return L

def side_bars(F, x=SIDE_X, y=SIDE_Y):
    """Bars 5 (MultiBarLeft) and 4 (MultiBarRight) standing on the right edge, 12 rows of one button."""
    L = F.plate("Plate", x - 4, y - 3, x + 2 * BAR_H + 6, y + BAR_W + 3, o=0.9)
    for k, xx in ((5, x), (4, x + BAR_H + 2)):
        L.append(M.actionbar_layer("Action Bar %d" % k, xx, y, xx + BAR_H, y + BAR_W, k, 12, 12))
    return L

def small_bar(F, name, bar_id, buttons, x, y, size=28):
    h = size + 4; gap = h * 0.08; w = round(buttons * (h - gap) + gap)     # square buttons, a gap of 8 % of the height
    return bar_plate(F, "Plate", x, y, x + w, y + h, m=2) + [M.actionbar_layer(name, x, y, x + w, y + h, bar_id, buttons, 1, radius=4)]

def micro_menu(F, x0, x1, y=ROW1_Y, h=BAR_H):
    """role=micromenu: the addon draws its own buttons (kit slot + the game's icons), no Achievements, Housing or
    Adventure Guide, the Shop only with micromenu.shop."""
    L = F.plate("Plate", x0, y - 2, x1, y + h + 2, o=0.9)
    # an accent-tinted outline so the button row is easy to find (the addon fills it with the micro buttons)
    L.append(shape("Micro Menu", rect(x0 + 8, y + 3, x1 - 8, y + h - 3), rgb("#10151B"), mix(F.accent, PANEL_EDGE, 0.45), 1.0, props={"role": "micromenu"},
                   grad=panel_grad(y + 3, y + h - 3, 0.5)))
    return L

def bag_bar(F, x0, x1, y=ROW1_Y, h=BAR_H):
    L = F.plate("Plate", x0, y - 2, x1, y + h + 2, o=0.9)
    L.append(shape("Bags", rect(x0 + 8, y + 2, x1 - 46, y + h - 2), rgb("#3B3127"), rgb("#8C7046"), 0.8, props={"role": "bags"},
                   grad=grad_v(rgb("#4A3A28"), rgb("#1E1812"), y + 2, y + h - 2, o0=0.55, o1=0.55)))
    L.append(text("Free Slots Text", x1 - 46, y + 4, x1 - 6, y + h - 4, "{bags.free}", 10, "CENTER", SUB))
    return L

def threat_widget(F, x0, y0, x1, h=30):
    """Threat (type Threat Meter): its own name, a threat bar against the target and the percent. Shown with a target
    (show.when target; the setting threat.show switches between Always Visible and Target Visible)."""
    L = F.plate("Plate", x0, y0, x1, y0 + h, o=0.9)
    L.append(text("Threat Name", x0 + 14, y0 + 4, x0 + 72, y0 + h - 4, "Threat", 12, "LEFT", LEVEL))
    L.append(F.tbar("Threat Bar", x0 + 76, y0 + 9, x1 - 62, y0 + h - 9, "threat.percent", THREAT, props={"bar.bg": "1"}))
    L.append(text("Threat Text", x1 - 60, y0 + 4, x1 - 14, y0 + h - 4, "{threat.percent}", 11, "RIGHT"))
    return L

# ------------------------------------------------------------------ widgets in the family style
def minimap(F, cx=MAP_CX, cy=MAP_CY, r=MAP_R):
    L = []
    bez = MAP_BEZ
    bez_grad = grad_v(rgb("#5B6E83"), rgb("#141A22"), cy - r - bez, cy + r + bez, mid=(0.5, rgb("#26313E"), 1.0))
    if F.name in ("Arc", "Circled"):
        L.append(param("Map Bezel", "circle", cx - r - bez, cy - r - bez, cx + r + bez, cy + r + bez, rgb("#26313E"), INK, 1.2, grad=bez_grad))
        if F.name == "Circled":
            L.append(stroke("Bezel Ring", Path().arc(cx, cy, r + bez - 1, r + bez - 1, 130, 410).nodes(closed=False), F.accent, 2.0, cap=0))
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
    by0 = cy + r - 12; by1 = by0 + 22          # clock and coordinates over the lower bezel (the side bars start below)
    L.append(F.tab("Clock Plate", cx + 10, by0, cx + 84, by1, rgb("#1E2A38")))
    L.append(text("Clock Text", cx + 10, by0, cx + 84, by1, "{clock.time}", 11, "CENTER"))
    L.append(F.tab("Coordinates Plate", cx - 84, by0, cx + 2, by1, rgb("#1E2A38")))
    L.append(text("Coordinates Text", cx - 84, by0, cx + 2, by1, "{map.coords}", 10, "CENTER", SUB))
    return L

def chat(F, x=CHAT_X, y=CHAT_Y, w=CHAT_W, h=CHAT_H):
    """sUIte's own chat (0.6): ONE chat layer filling the box (the addon draws its tabs row INSIDE it, with the kit's
    tab parts, one tab per Blizzard chat window) and ONE chatinput layer. No decorative tabs."""
    L = F.plate("Backdrop", x, y, x + w, y + h, o=0.8)
    L.append(shape("Chat", F.inner(x + 8, y + 12, x + w - 8, y + h - 34), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props={"role": "chat"},
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y + 12, y + h - 34, o0=0.25, o1=0.6)))
    L.append(shape("Input Line", F.outline(x + 8, y + h - 28, x + w - 8, y + h - 6), rgb("#18212B"), PANEL_EDGE, 1.0, props={"role": "chatinput"},
                   grad=grad_v(rgb("#202B37"), rgb("#141A22"), y + h - 28, y + h - 6)))
    return L

QUEST_BOX = (1574, 282, 1802, 756)
def quest_tracker(F, x0=QUEST_BOX[0], y0=QUEST_BOX[1], x1=QUEST_BOX[2], y1=QUEST_BOX[3]):
    """The quest list (questlist, quest.bars on) and its progress bar template (quest.progress): the objective name is
    written above each bar, "3/10" and the percent on it."""
    w = x1 - x0
    L = F.plate("Backdrop", x0, y0, x1, y1, o=0.55)
    L.append(F.tab("Header Plate", x0 + 4, y0 + 4, x1 - 4, y0 + 26, mix(GOLD, rgb("#18212B"), 0.6)))
    L.append(text("Header Text", x0 + 18, y0 + 4, x0 + 140, y0 + 26, "Quests", 13, "LEFT", LEVEL))
    L.append(text("Quest Count Text", x0 + 120, y0 + 4, x1 - 16, y0 + 26, "{quest.count}", 11, "RIGHT", SUB))
    L.append(stroke("Quest Marker", Path().pt(x0 + 6, y0 + 36).pt(x0 + 6, y0 + 120).nodes(closed=False), F.accent, 2.0, cap=1))
    Q = M.quest_list("Quest List", x0 + 10, y0 + 32, x1 - 4, y1 - 6, 11)
    Q["props"]["quest.bars"] = "1"
    L.append(Q)
    L.append(F.tbar("Quest Progress Bar", x0 + 24, y0 + 66, x1 - 14, y0 + 80, "quest.progress", F.accent, props={"bar.bg": "1"}, curved=True))
    return L

def aura_bars(F, name, x0, y0, x1, count, row_h, debuff=False):
    """Buffs / debuffs as bars (Elkano's Buff Bars style): one row per aura from top to bottom, the icon on the left
    (square, row height), then the cloned aura.time template bar with the name left and the time right on it. The
    layer itself is almost transparent (the kit row shows faintly behind each row)."""
    h = count * (row_h + 2) - 2
    c = rgb("#2A1416") if debuff else rgb("#10151B")
    A = shape(name, rect(x0, y0, x1, y0 + h), c, rgb("#7A2A2A") if debuff else rgb("#26313D"), 0.8,
              props={"role": "aura", "aura.filter": "HARMFUL" if debuff else "HELPFUL", "aura.count": str(count), "aura.style": "bars"},
              grad=grad_v(c, c, y0, y0 + h, o0=0.22, o1=0.05))
    col = rgb("#C8423A") if debuff else mix(F.accent, rgb("#3C7CF0"), 0.35)
    T = F.tbar(name + " Time Bar", x0 + row_h + 3, y0, x1, y0 + row_h, "aura.time", col, props={"bar.bg": "1"})
    return [A, T]

def meter_panel(F, name, x0, y0, x1, y1, rows=8):
    """The one Meter: plate, header with the title (click it in game to choose the mode: damage, DPS, taken, healing,
    HPS, mitigation, utility, movement impaired), the meter rows (cloned from the meter.row template bar)."""
    L = F.plate("Backdrop", x0, y0, x1, y1, o=0.85)
    L.append(F.tab("Header Plate", x0 + 4, y0 + 4, x1 - 4, y0 + 24, mix(THREAT, rgb("#18212B"), 0.6)))
    L.append(text("Title Text", x0 + 14, y0 + 4, x1 - 90, y0 + 24, "{meter.title}", 11, "LEFT"))
    L.append(text("My DPS Text", x1 - 90, y0 + 4, x1 - 14, y0 + 24, "{meter.dps}", 10, "RIGHT", SUB))
    my0, my1 = y0 + 28, y1 - 6
    L.append(M.meter_layer("Meter", x0 + 6, my0, x1 - 6, my1, "damage", rows))
    rh = (my1 - my0) / rows
    L.append(F.tbar("Meter Row Bar", x0 + 8, my0 + 2, x1 - 8, my0 + rh - 1, "meter.row", F.accent, curved=False))
    return L

# ------------------------------------------------------------------ windows: the Settings Window and its chrome
CLOSE_RED = rgb("#A83A3A")
TITLE_TINT = 0.7
def title_color(F): return mix(F.accent, rgb("#18212B"), TITLE_TINT)

def chrome(F, x, y, w, h, title, th=None, close=True, title_size=None, inset=None, parts=False):
    """The window chrome every window shares with the Settings Window: the plate ("Window", lit edge), the title bar
    and title, the close button ("Close", an X; role button close unless the Blizzard close button sits on top) and
    the content inset. parts=True marks them as the style kit's panel, titlebar, close and inset."""
    th = th or (20 if h < 320 else 24)
    L = F.plate("Window", x, y, x + w, y + h, o=0.97)
    L.append(F.tab("Title Bar", x + 6, y + 5, x + w - 6, y + 5 + th, title_color(F)))
    ts = title_size or (12 if th < 24 else 13)
    cs = min(26, th - 6); cx1 = x + w - 12; cy0 = y + 5 + (th - cs) / 2
    L.append(text("Title Text", x + 18, y + 5, cx1 - cs - 8, y + 5 + th, title, ts, "LEFT"))
    cn = F.outline(cx1 - cs, cy0, cx1, cy0 + cs) if F.name != "Circled" else make_shape("circle", cx1 - cs, cy0, cx1, cy0 + cs)
    L.append(shape("Close", cn, CLOSE_RED, darker(CLOSE_RED, 0.5), 1.0, grad=grad_v(lighter(CLOSE_RED, 0.25), darker(CLOSE_RED, 0.25), cy0, cy0 + cs),
                   props={"role": "button", "button.action": "close"} if close else None))
    L.append(text("Close Text", cx1 - cs, cy0, cx1, cy0 + cs, "X", max(10, min(13, round(cs * 0.5))), "CENTER"))
    ix0, iy0, ix1, iy1 = inset or (x + 8, y + th + 12, x + w - 8, y + h - 8)
    L.append(shape("Content Inset", F.inner(ix0, iy0, ix1, iy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(iy0, iy1, 0.8)))
    if parts:
        for L0 in L:
            p = {"Window": "panel", "Title Bar": "titlebar", "Close": "close", "Content Inset": "inset"}.get(L0["name"])
            if p: part(L0, p)
    return L

def opts(*pairs): return "|".join("%s=%s" % p for p in pairs)
OPTIONS = {
    "actionbars.activation": opts(("down", "Activate on down-press"), ("up", "Activate on release"), ("both", "Activate on both")),
    "names.format": opts(("full", "Full name"), ("first", "First name"), ("last", "Last name")),
    "threat.show": opts(("always", "Always Visible"), ("target", "Target Visible")),
    "meter.mode": opts(("damage", "Current Damage"), ("dps", "Current DPS"), ("taken", "Current Damage Taken"), ("healing", "Current Healing"),
                       ("hps", "Current HPS"), ("mitigation", "Current Mitigation"), ("utility", "Current Utility"), ("impaired", "Time Spent Movement Impaired")),
    "meter.segment": opts(("current", "Current fight"), ("overall", "Overall")),
    "buffs.style": opts(("bars", "Bars"), ("icons", "Icons")),
    "buffs.sort": opts(("time", "Time left"), ("name", "Name"), ("added", "Order added")),
    "raid.when": opts(("raid", "In raids only"), ("always", "In groups and raids")),
    "bags.separate": opts(("none", "Everything in one window"), ("reagent", "Separate reagent bag"), ("keys", "Separate keys"), ("both", "Separate reagents and keys")),
    "bags.sort": opts(("az", "A-Z"), ("za", "Z-A"), ("most", "Most items"), ("least", "Least items"), ("quality", "Quality"), ("ilvl", "Item level"),
                      ("type", "Type"), ("recent", "Newest first")),
    "bags.location": opts(("bags", "Bags"), ("bank", "Bank"), ("reagentbank", "Reagent bank"), ("keys", "Keys"), ("all", "All")),
}

# The pages of the Settings Window: (section, description, [(kind, key, label, extra)]). Every key of contract 0.5
# sections 2b and 6. extra: the knob position for the picture (sliders).
SETTINGS_PAGES = [
    ("General", "The size and opacity of every sUIte frame.", [
        ("slider", "general.scale", "Scale", 0.5), ("slider", "general.opacity", "Opacity", 1.0)]),
    ("Unit Frames", "What the unit frames show.", [
        ("toggle", "unitframes.incomingheal", "Incoming heals on health bars", None), ("toggle", "unitframes.shield", "Shields on health bars", None),
        ("toggle", "unitframes.emptybehind", "Empty bar behind every bar", None), ("toggle", "unitframes.classcolors", "Class colours", None),
        ("toggle", "unitframes.portraits", "Portraits", None), ("toggle", "unitframes.elite", "Elite, rare and boss icons", None),
        ("toggle", "unitframes.guild", "Guild names", None), ("toggle", "unitframes.powercolor", "Resource bars in power colours", None),
        ("toggle", "unitframes.healthgradient", "Health bars green to yellow to red", None), ("dropdown", "raid.when", "Raid frames", None)]),
    ("Names", "How names are written on every frame.", [("dropdown", "names.format", "Names", None), ("preview", None, "Preview", None)]),
    ("Cast Bars", "The player's, target's and every other cast bar.", [
        ("toggle", "castbar.lag", "Lag bar (latency)", None), ("toggle", "castbar.spark", "Spark", None), ("toggle", "castbar.icon", "Spell icon", None)]),
    ("XP Bar", "The XP bar inside the player frame.", [
        ("toggle", "xp.rested", "Rested XP", None), ("toggle", "xp.text", "XP text", None), ("slider", "xp.segments", "Segments (0 = off)", 0.5)]),
    ("Action Bars", "How the action buttons cast and what they show.", [
        ("dropdown", "actionbars.activation", "Cast", None), ("toggle", "actionbars.showgrid", "Always show empty slots", None),
        ("toggle", "actionbars.hotkeys", "Key bindings on buttons", None), ("toggle", "actionbars.macronames", "Macro names on buttons", None),
        ("toggle", "cooldowns.enabled", "sUIte cooldown tracker", None)]),
    ("Buffs & Debuffs", "Buff and debuff bars or icons.", [("dropdown", "buffs.style", "Style", None), ("dropdown", "buffs.sort", "Sort auras by", None)]),
    ("Threat", "The threat bar under the target frame.", [("dropdown", "threat.show", "Threat", None)]),
    ("Meter", "The meter: click its title in game to switch the mode too.", [
        ("dropdown", "meter.mode", "Mode", None), ("dropdown", "meter.segment", "Fight", None), ("slider", "meter.rows", "Rows", 0.3)]),
    ("Chat", "sUIte's own chat window.", [("toggle", "chat.fade", "Fade old messages", None), ("toggle", "chat.timestamps", "Timestamps", None),
                                         ("slider", "chat.fontsize", "Font size", 0.375)]),
    ("Quest Tracker", "The quest list.", [("toggle", "quest.bars", "Progress bars for objectives", None), ("toggle", "quest.zones", "Zone headings", None)]),
    ("Micro Menu", "Achievements, Housing and the Adventure Guide are never shown.", [("toggle", "micromenu.shop", "Shop button", None)]),
    ("Bags", "sUIte's one-bag window.", [
        ("toggle", "bags.onebag", "All bags in one window", None), ("dropdown", "bags.separate", "Separate", None),
        ("dropdown", "bags.location", "Show", None), ("dropdown", "bags.sort", "Sort items by", None),
        ("toggle", "bags.sections", "Sort into sections", None), ("value", "bags.sectionorder", "Section order", None),
        ("toggle", "bags.virtualstack", "One slot per item (stacks added up)", None), ("toggle", "bags.autofill", "Fill special bags first", None),
        ("toggle", "bags.slotcolors", "Colour rings on special bag slots", None), ("toggle", "bags.newglow", "Glow on new items", None),
        ("toggle", "bags.junkbutton", "Sell junk button at vendors", None), ("toggle", "bags.itemlevel", "Item level on equipment", None),
        ("toggle", "bags.quality", "Quality colour borders", None), ("slider", "bags.columns", "Columns", 0.33),
        ("slider", "bags.slotsize", "Slot size", 0.4), ("value", "bags.character", "Character", None)]),
    ("Frames", "Every frame of the designs in use: show it and set its size.", [("list", "frames", None, None)]),
    ("Profiles", "Saved setups: pick one to use it.", [("list", "profiles", None, None)]),
]
SECTIONS = [p[0] for p in SETTINGS_PAGES]
KIT_PAGE = "Style Kit"      # a page without a tab: the kit parts that only the exporter reads
STYLE_PARTS = ["panel", "inset", "titlebar", "close", "button", "button.hover", "checkbox", "checkbox.tick", "slider.track", "slider.fill",
               "slider.knob", "dropdown", "dropdown.arrow", "menu", "menu.highlight", "tab", "tab.selected", "scrollbar.track",
               "scrollbar.thumb", "editbox", "slot", "slot.border", "tooltip", "row", "row.alt"]
ROW_H = 32

def settings_window(F, x, y, w=800, h=660):
    """The Settings Window: the master of the look (every style part) with a sidebar tab per section and a page of
    working controls per section."""
    cx0, cx1, cy0, cy1 = x + 216, x + w - 14, y + 62, y + h - 66
    L = chrome(F, x, y, w, h, "sUIte Settings  -  %s UI" % F.name, th=40, title_size=18, inset=(cx0, cy0, cx1, cy1), parts=True)
    inset = L.pop()     # the inset goes in after the sidebar
    sx0, sx1, sy0, sy1 = x + 14, x + 204, y + 62, y + h - 66
    L.append(shape("Sidebar", F.inner(sx0, sy0, sx1, sy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(sy0, sy1)))
    step = (sy1 - sy0 - 12) / len(SECTIONS)
    for i, sec in enumerate(SECTIONS):
        yy = sy0 + 8 + i * step; y2 = yy + step - 4
        B = shape("Tab %s" % sec, F.outline(sx0 + 6, yy, sx1 - 6, y2), rgb("#1A232E"), rgb("#26313D"), 1.0,
                  grad=grad_v(rgb("#1F2A36"), rgb("#141B23"), yy, y2), props=ctl("tab", sec, "box"))
        S = shape("Tab %s Selected" % sec, F.outline(sx0 + 6, yy, sx1 - 6, y2), mix(F.accent, rgb("#18212B"), 0.55), F.accent, 1.2,
                  grad=grad_h(mix(F.accent, rgb("#18212B"), 0.5), rgb("#1E2C3B"), sx0, sx1, o0=0.9, o1=0.35), props=ctl("tab", sec, "selected"))
        T = text("Tab %s Text" % sec, sx0 + 18, yy, sx1 - 10, y2, sec, 13, "LEFT", WHITE)
        T["props"].update(ctl("tab", sec, "text"))
        if i == 0: part(B, "tab"); part(S, "tab.selected")
        L += [B, S, T]
    L.append(inset)
    L += style_kit(F, cx0 + 20, cy0 + 60)
    pages = {}
    first = {"toggle": True, "slider": True, "dropdown": True, "list": True}
    for sec, desc, items in SETTINGS_PAGES:
        pages[sec] = settings_page(F, sec, desc, items, cx0, cy0, cx1, cy1, first)
    for sec in reversed(SECTIONS):          # the first page last, so it is the one on top in the designer
        L += pages[sec]
    L += F.button("Reset Button", x + 216, y + h - 52, x + 336, y + h - 16, rgb("#4A5260"), "Reset", 13, props={"role": "button", "button.action": "reset"})
    L += F.button("OK Button", x + w - 252, y + h - 52, x + w - 136, y + h - 16, rgb("#2E7D4F"), "OK", 13, props={"role": "button", "button.action": "ok"})
    L += F.button("Cancel Button", x + w - 126, y + h - 52, x + w - 14, y + h - 16, rgb("#4A5260"), "Cancel", 13, props={"role": "button", "button.action": "cancel"})
    part([l for l in L if l["name"] == "Cancel Button"][0], "button")
    return L

def style_kit(F, x, y):
    """The kit parts that never show in the window itself, on the page without a tab (KIT_PAGE)."""
    L = []
    hv = rgb("#5A6474")
    L.append(part(shape("Kit Button Hover", F.outline(x, y, x + 120, y + 30), hv, darker(hv, 0.5), 1.0, grad=grad_v(lighter(hv, 0.35), darker(hv, 0.1), y, y + 30)), "button.hover"))
    my = y + 44
    L.append(part(shape("Kit Menu", F.outline(x, my, x + 200, my + 120), rgb("#10151B"), F.accent, 1.2, grad=panel_grad(my, my + 120, 0.97)), "menu"))
    L.append(part(shape("Kit Menu Highlight", F.outline(x + 6, my + 32, x + 194, my + 54), mix(F.accent, rgb("#18212B"), 0.55), mix(F.accent, rgb("#18212B"), 0.3), 1.0,
                        grad=grad_h(mix(F.accent, rgb("#18212B"), 0.45), mix(F.accent, rgb("#18212B"), 0.8), x, x + 200)), "menu.highlight"))
    L.append(part(shape("Kit Tooltip", F.outline(x + 220, my, x + 440, my + 90), PANEL_BOT, F.accent, 1.2, grad=panel_grad(my, my + 90, 0.95)), "tooltip"))
    ey = my + 140
    L.append(part(shape("Kit Edit Box", F.outline(x, ey, x + 220, ey + 26), rgb("#0B0F14"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#0B0F14"), rgb("#18212B"), ey, ey + 26)), "editbox"))
    L.append(part(shape("Kit Slot", F.box(x + 240, ey - 8, x + 282, ey + 34), STEEL_B, INK, 1.2, grad=grad_v(rgb("#2A3644"), rgb("#10151B"), ey - 8, ey + 34)), "slot"))
    sb = shape("Kit Slot Border", F.box(x + 240, ey - 8, x + 282, ey + 34), rgb("#000000"), F.accent, 1.5); sb["obj"]["filled"] = 0
    L.append(part(sb, "slot.border"))
    L.append(part(shape("Kit Scrollbar Track", F.pill(x + 460, y, x + 468, y + 220), rgb("#0B0F14"), PANEL_EDGE, 1.0), "scrollbar.track"))
    L.append(part(shape("Kit Scrollbar Thumb", F.pill(x + 459, y + 30, x + 469, y + 100), F.accent, darker(F.accent, 0.4), 1.0,
                        grad=grad_h(lighter(F.accent, 0.2), darker(F.accent, 0.2), x + 459, x + 469)), "scrollbar.thumb"))
    ry = ey + 52
    L.append(part(shape("Kit Row Alt", F.outline(x, ry, x + 440, ry + 28), rgb("#1C2632"), rgb("#26313D"), 0.8, grad=grad_v(rgb("#202B37"), rgb("#18212B"), ry, ry + 28, o0=0.6, o1=0.6)), "row.alt"))
    return on_page(L, KIT_PAGE)

def settings_page(F, sec, desc, items, cx0, cy0, cx1, cy1, first):
    """One page: its own background (control page), heading, description and a row per setting."""
    L = [shape("%s Page" % sec, F.inner(cx0, cy0, cx1, cy1), rgb("#0E131A"), rgb("#222C38"), 1.0, grad=panel_grad(cy0, cy1, 1.0), props=ctl("page", sec))]
    L.append(text("%s Heading" % sec, cx0 + 16, cy0 + 8, cx1 - 16, cy0 + 34, sec, 17, "LEFT", LEVEL))
    L.append(text("%s Description" % sec, cx0 + 16, cy0 + 34, cx1 - 16, cy0 + 50, desc, 11, "LEFT", SUB))
    L.append(stroke("%s Heading Line" % sec, Path().pt(cx0 + 16, cy0 + 56).pt(cx1 - 16, cy0 + 56).nodes(closed=False), F.accent, 1.5, cap=1))
    y = cy0 + 66
    lx0, lx1 = cx0 + 20, cx0 + 200          # label column
    vx0, vx1 = cx0 + 210, cx1 - 20          # control column
    def lab(key, label, yy):
        return text("%s Label" % label, lx0, yy + 4, lx1, yy + ROW_H - 4, label, 13, "LEFT", WHITE)
    for kind, key, label, extra in items:
        if kind == "toggle":
            b0 = y + (ROW_H - 20) / 2
            B = shape("%s Box" % label, F.box(lx0, b0, lx0 + 20, b0 + 20), rgb("#18212B"), PANEL_EDGE, 1.5, grad=grad_v(rgb("#202B37"), rgb("#10151B"), b0, b0 + 20), props=ctl("toggle", key, "box"))
            K = stroke("%s Tick" % label, Path().pt(lx0 + 4, b0 + 10).pt(lx0 + 9, b0 + 15).pt(lx0 + 17, b0 + 4).nodes(closed=False), F.accent, 2.5, cap=0, props=ctl("toggle", key, "on"))
            T = text("%s Label" % label, lx0 + 32, y + 4, cx1 - 20, y + ROW_H - 4, label, 13, "LEFT", WHITE); T["props"].update(ctl("toggle", key, "text"))
            if first["toggle"]: part(B, "checkbox"); part(K, "checkbox.tick"); first["toggle"] = False
            L += [B, K, T]
        elif kind == "slider":
            tx0, tx1 = vx0, cx1 - 86; ty0 = y + ROW_H / 2 - 5; ty1 = ty0 + 10
            kx = tx0 + (tx1 - tx0) * extra
            Tr = shape("%s Track" % label, F.pill(tx0, ty0, tx1, ty1), rgb("#18212B"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#0B0F14"), rgb("#202B37"), ty0, ty1), props=ctl("slider", key, "track"))
            Fi = shape("%s Fill" % label, F.pill(tx0, ty0, max(kx, tx0 + 12), ty1), F.accent, darker(F.accent, 0.4), 1.0,
                       grad=grad_v(lighter(F.accent, 0.2), darker(F.accent, 0.2), ty0, ty1), props=ctl("slider", key, "fill"))
            Kn = shape("%s Knob" % label, F.knob(kx, (ty0 + ty1) / 2, 9), rgb("#DDE6EE"), INK, 1.2, grad=grad_v(WHITE, rgb("#9AA8B6"), ty0 - 4, ty1 + 4), props=ctl("slider", key, "knob"))
            V = text("%s Value" % label, cx1 - 80, y + 4, cx1 - 16, y + ROW_H - 4, "{setting:%s}" % key, 13, "RIGHT", SUB); V["props"].update(ctl("slider", key, "text"))
            if first["slider"]: part(Tr, "slider.track"); part(Fi, "slider.fill"); part(Kn, "slider.knob"); first["slider"] = False
            L += [lab(key, label, y), Tr, Fi, Kn, V]
        elif kind == "dropdown":
            o = OPTIONS[key]; b0, b1 = y + 3, y + ROW_H - 3
            B = shape("%s Dropdown" % label, F.outline(vx0, b0, vx1, b1), rgb("#18212B"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#202B37"), rgb("#121820"), b0, b1),
                      props=ctl("dropdown", key, "box", options=o))
            T = text("%s Choice" % label, vx0 + 12, b0, vx1 - 30, b1, "{setting:%s}" % key, 13, "LEFT", WHITE); T["props"].update(ctl("dropdown", key, "text", options=o))
            am = (b0 + b1) / 2
            A = shape("%s Arrow" % label, poly((vx1 - 25, am - 3), (vx1 - 11, am - 3), (vx1 - 18, am + 4)), F.accent, darker(F.accent, 0.4), 1.0, props=ctl("dropdown", key, "arrow", options=o))
            if first["dropdown"]: part(B, "dropdown"); part(A, "dropdown.arrow"); first["dropdown"] = False
            L += [lab(key, label, y), B, T, A]
        elif kind == "value":
            b0, b1 = y + 3, y + ROW_H - 3
            B = shape("%s Field" % label, F.outline(vx0, b0, vx1, b1), rgb("#0B0F14"), PANEL_EDGE, 1.0, grad=grad_v(rgb("#0B0F14"), rgb("#18212B"), b0, b1))
            T = text("%s Value" % label, vx0 + 12, b0, vx1 - 12, b1, "{setting:%s}" % key, 13, "LEFT", SUB); T["props"].update(ctl("value", key))
            L += [lab(key, label, y), B, T]
        elif kind == "preview":
            L.append(text("Preview Label", lx0, y + 4, lx1, y + ROW_H - 4, label, 13, "LEFT", SUB))
            for k, u in enumerate(("player", "target")):
                N = text("Preview Name %s" % u, vx0 + 12 + k * 170, y + 4, vx0 + 170 + k * 170, y + ROW_H - 4, tok(u, "name"), 13, "LEFT", WHITE)
                N["props"]["text.name"] = "setting"; L.append(N)
        elif kind == "list":
            L += settings_list(F, key, cx0, y, cx1, cy1, first)
            y = cy1 - 4 - ROW_H          # the list fills the rest of the page
        y += ROW_H
    if y > cy1 - 4:        # the page overflows: a scroll area over the content below the heading
        S = shape("%s Scroll" % sec, rect(cx0 + 4, cy0 + 62, cx1 - 4, cy1 - 4), rgb("#0E131A"), rgb("#0E131A"), 0.5, props=ctl("scroll", sec),
                  grad=grad_v(rgb("#0E131A"), rgb("#0E131A"), cy0 + 62, cy1 - 4, o0=0.0, o1=0.0))
        L.insert(1, S)
    return on_page(L, sec)

def settings_list(F, what, cx0, y, cx1, cy1, first):
    """A list (control list) with ONE row template: the row background, {row.label} and, for frames, a Show toggle
    (row.show) and a size slider (row.scale). The addon clones the row per entry."""
    L = []
    lx0, lx1 = cx0 + 16, cx1 - 16
    if what == "frames":
        L.append(text("Frames Column Name", lx0 + 12, y, lx0 + 200, y + 20, "Frame", 11, "LEFT", SUB))
        L.append(text("Frames Column Show", lx0 + 236, y, lx0 + 290, y + 20, "Show", 11, "LEFT", SUB))
        L.append(text("Frames Column Size", lx0 + 300, y, lx1 - 10, y + 20, "Size", 11, "LEFT", SUB))
    y0 = y + 22
    L.append(shape("%s List" % what.title(), F.inner(lx0, y0, lx1, cy1 - 10), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props=ctl("list", what, "box"),
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), y0, cy1 - 10, o0=0.5, o1=0.3)))
    r0, r1 = y0 + 4, y0 + 34
    R = shape("%s Row" % what.title(), F.outline(lx0 + 4, r0, lx1 - 4, r1), rgb("#1C2632"), rgb("#2A3644"), 0.8, props=ctl("list", what, "row"),
              grad=grad_v(rgb("#24303D"), rgb("#18212B"), r0, r1, o0=0.8, o1=0.8))
    if first["list"]: part(R, "row"); first["list"] = False
    L.append(R)
    T = text("%s Row Name" % what.title(), lx0 + 14, r0 + 3, lx0 + 226, r1 - 3, "{row.label}", 13, "LEFT", WHITE)
    T["props"].update(ctl("list", what, "text")); L.append(T)
    if what == "frames":
        b0 = (r0 + r1) / 2 - 9; bx = lx0 + 240
        L.append(shape("Row Show Box", F.box(bx, b0, bx + 18, b0 + 18), rgb("#18212B"), PANEL_EDGE, 1.5, grad=grad_v(rgb("#202B37"), rgb("#10151B"), b0, b0 + 18), props=ctl("toggle", "row.show", "box")))
        L.append(stroke("Row Show Tick", Path().pt(bx + 4, b0 + 9).pt(bx + 8, b0 + 13).pt(bx + 15, b0 + 4).nodes(closed=False), F.accent, 2.2, cap=0, props=ctl("toggle", "row.show", "on")))
        tx0, tx1 = lx0 + 300, lx1 - 66; ty0 = (r0 + r1) / 2 - 4; ty1 = ty0 + 8; kx = tx0 + (tx1 - tx0) * 0.5
        L.append(shape("Row Size Track", F.pill(tx0, ty0, tx1, ty1), rgb("#0B0F14"), PANEL_EDGE, 1.0, props=ctl("slider", "row.scale", "track")))
        L.append(shape("Row Size Fill", F.pill(tx0, ty0, kx, ty1), F.accent, darker(F.accent, 0.4), 1.0, props=ctl("slider", "row.scale", "fill")))
        L.append(shape("Row Size Knob", F.knob(kx, (ty0 + ty1) / 2, 7), rgb("#DDE6EE"), INK, 1.0, grad=grad_v(WHITE, rgb("#9AA8B6"), ty0 - 4, ty1 + 4), props=ctl("slider", "row.scale", "knob")))
        V = text("Row Size Value", lx1 - 60, r0 + 3, lx1 - 12, r1 - 3, "{value}", 12, "RIGHT", SUB); V["props"].update(ctl("slider", "row.scale", "text")); L.append(V)
    return L

def world_map(F, x, y, w=1002, h=668):
    L = chrome(F, x, y, w, h, "{map.zone}", th=28, title_size=15)
    for T in L:
        if T["name"] == "Title Text": T["obj"]["nodes"] = rect(x + 18, y + 5, x + 400, y + 33); T["props"]["text.color"] = hexc(LEVEL)
    L.append(text("Subzone Text", x + 400, y + 5, x + w - 56, y + 33, "{map.subzone}", 12, "RIGHT", SUB))
    L.append(param("World Map", "rect", x + 14, y + 46, x + w - 14, y + h - 34, rgb("#3A5A40"), INK, 1.2, props={"role": "map", "map.shape": "square"}))
    L.append(text("Coordinates Text", x + 16, y + h - 30, x + w - 16, y + h - 10, "{map.coords}", 12, "RIGHT", SUB))
    return L

def bag_window(F, x, y, w=560, h=600):
    """sUIte's one-bag (NOT a skin): search box and the toolbar area (sort, character, location, settings), the item
    area (sections stacked top to bottom, scrolls), and the bag slots, currencies and money along the bottom."""
    th = 28
    L = chrome(F, x, y, w, h, "Bags", th=th, title_size=14)
    L.insert(len(L) - 1, text("Free Slots Text", x + w - 120, y + 5, x + w - 50, y + 5 + th, "{bags.free}", 11, "RIGHT", SUB))
    ry0, ry1 = y + th + 14, y + th + 42
    L.append(shape("Search", F.outline(x + 16, ry0, x + 250, ry1), rgb("#0B0F14"), PANEL_EDGE, 1.0, props={"role": "bagsearch"},
                   grad=grad_v(rgb("#0B0F14"), rgb("#18212B"), ry0, ry1)))
    L.append(shape("Tools", F.inner(x + 258, ry0, x + w - 16, ry1), rgb("#141B23"), rgb("#26313D"), 0.8, props={"role": "bagtools"},
                   grad=grad_v(rgb("#1A232E"), rgb("#10151B"), ry0, ry1, o0=0.6, o1=0.6)))
    iy0, iy1 = ry1 + 10, y + h - 58
    L.append(shape("Items", F.inner(x + 16, iy0, x + w - 16, iy1), rgb("#0A0D11"), rgb("#1E2834"), 1.0, props={"role": "bagitems"},
                   grad=grad_v(rgb("#0A0D11"), rgb("#0A0D11"), iy0, iy1, o0=0.5, o1=0.3)))
    by0, by1 = y + h - 50, y + h - 16
    L.append(shape("Bag Slots", F.inner(x + 16, by0, x + 216, by1), rgb("#3B3127"), rgb("#8C7046"), 0.8, props={"role": "bagbar"},
                   grad=grad_v(rgb("#4A3A28"), rgb("#1E1812"), by0, by1, o0=0.55, o1=0.55)))
    L.append(shape("Currencies", F.inner(x + 224, by0, x + w - 176, by1), rgb("#141B23"), rgb("#26313D"), 0.8, props={"role": "bagcurrency"},
                   grad=grad_v(rgb("#1A232E"), rgb("#10151B"), by0, by1, o0=0.6, o1=0.6)))
    L.append(shape("Money", F.inner(x + w - 168, by0, x + w - 16, by1), rgb("#141B23"), rgb("#6E5A2E"), 0.8, props={"role": "bagmoney"},
                   grad=grad_v(rgb("#1A232E"), rgb("#10151B"), by0, by1, o0=0.6, o1=0.6)))
    return L

def skin_window(F, title, x, y, w, h):
    """A skin for a Blizzard window, built from the Settings Window's chrome: plate, title bar and title, a "Close"
    picture under the (invisible) Blizzard close button, and the inset where the window's content sits."""
    return chrome(F, x, y, w, h, title, close=False)

# ------------------------------------------------------------------ one complete UI
FAMILIES = [
    Family("Blade", rgb("#5FB0F0"), rgb("#9FD4FF"), "Chamfered steel plates with ice-blue edges: stepped health and resource blades, a chevron cast row with lag bar and spark, the stance buttons (only with stances or forms) and the one XP blade (numbers, %, rested) inside the player frame, Grid2-style chamfered raid cells, buff bars, quest progress blades, one meter, and a Settings Window that styles every window."),
    Family("Arc", rgb("#4FD8C4"), rgb("#9AF0E2"), "Comet-shaped frames with a resource ring round the portrait, a curved health swoosh and a bent cast bar with lag and spark, the stance buttons and the one XP bar (numbers, %, rested) inside the player frame, round raid portraits, curved quest progress bars, a round mini map and bowed teal-edged windows styled by the Settings Window."),
    Family("Skewed", rgb("#E2B04A"), rgb("#F4D488"), "A modern take on the classic frame: everything leans on one slant, with slanted portraits, layered plates, gold fins and level tags, parallelogram bars, stance buttons and the one XP bar inside the player frame, slanted buff and quest bars, and slanted windows styled by the Settings Window."),
    Family("Circled", rgb("#A98BFF"), rgb("#D2C2FF"), "Health and resource bars wrap round a round portrait and run straight out into bars that carry the numbers; stance buttons and the one pill XP bar inside the player frame, rings round the raid portraits, pill-shaped buff and quest bars, a ringed round mini map and violet-edged windows styled by the Settings Window."),
]

# Settings sections of the fallback settings window (0.4 settings.sections)
SETTINGS_SECTIONS = ["settings.unit.frames.player.frame", "settings.unit.frames.target.frame", "settings.unit.frames.target.of.target",
                     "settings.unit.frames.focus.frame", "settings.unit.frames.pet.frame", "settings.unit.frames.party.frames",
                     "settings.unit.frames.raid.frames", "settings.unit.frames.portraits", "settings.unit.frames.elite.icons",
                     "settings.bars.action.bars", "settings.bars.pet.bar", "settings.bars.stance.bar", "settings.bars.micro.menu", "settings.bars.bag.bar",
                     "settings.bars.cast.bar", "settings.bars.xp.bar", "settings.bars.buff.bars", "settings.bars.debuff.bars",
                     "settings.maps.mini.map", "settings.maps.map", "settings.maps.zone.text", "settings.maps.coordinates", "settings.maps.clock",
                     "settings.widgets.chat", "settings.widgets.quest.tracker", "settings.widgets.damage.meter",
                     "settings.widgets.threat.meter", "settings.windows.skins",
                     "settings.general.scale", "settings.general.fonts", "settings.general.colours", "settings.general.profiles", "settings.general.keybindings"]

STACK = {"Settings Window": "1", "Bag Window": "2"}   # every other window: 3
SETTINGS_W, SETTINGS_H = 800, 660
BAG_W, BAG_H = 560, 600

def offscreen_grid(sizes, x0=2040, y0=0, max_w=4400, gap=60):
    """Shelf-packs the windows outside the page, right of it, in the given order. Returns [(x, y)]."""
    out = []; x = x0; y = y0; row_h = 0
    for w, h in sizes:
        if x > x0 and x + w > x0 + max_w:
            x = x0; y += row_h + gap; row_h = 0
        out.append((x, y)); x += w + gap; row_h = max(row_h, h)
    return out

def name_setting(layers):
    """Every name text follows the names.format setting (text.name = setting)."""
    for L in layers:
        v = L["props"].get("text.value", "")
        if L["props"].get("role") == "text" and re.search(r"\{uf\.[a-z0-9]+\.name\}", v): L["props"]["text.name"] = "setting"
    return layers

def layout(F):
    """The on-page parents of a family: [(name, type, props, layers)]."""
    fr = frames(F)
    def themed(layers): return color_auto(name_setting(recolor(layers, {ACCENT: F.accent}) if F.accent != ACCENT else layers))
    player = place(player_uf(F, fr["player"]), PLAYER_X, UF_TOP)
    target = right_at(fr["target"], TARGET_XR, UF_TOP)
    tl, tt, tr, tb = bounds(target)
    # the pet bar only costs space with a pet: every layer collapses without one (collapse = nopet)
    petbar = [with_collapse(L, "nopet") for L in small_bar(F, "Pet Bar", "pet", 10, PLAYER_X + 4, UF_TOP - 4 - 34)]
    pet = bottom_at(fr["pet"], PLAYER_X, bounds(petbar)[1] - 4)
    tot = right_bottom_at(fr["tot"], TARGET_XR, UF_TOP - 4)
    P = []
    P.append(("Player Frame", "Player Frame", {"unit": "player"}, themed(player)))
    P.append(("Target Frame", "Target Frame", {"unit": "target"}, themed(target)))
    P.append(("Target of Target", "Target of Target Frame", {"unit": "targettarget"}, themed(tot)))
    P.append(("Threat", "Threat Meter", {"show.when": "target"}, themed(threat_widget(F, tl, tb + 4, TARGET_XR))))
    P.append(("Pet Bar", "Pet Bar", {}, themed(petbar)))
    P.append(("Pet Frame", "Pet Frame", {"unit": "pet"}, themed(pet)))
    P.append(("Focus Frame", "Focus Frame", {"unit": "focus"}, themed(place(fr["focus"], 660, 560))))
    P.append(("Party Frames", "Party Frames", {"group.count": "4"}, themed(place(fr["party"], 14, 478))))
    P.append(("Raid Frames", "Raid Frames", {"group.count": "40", "group.when": "raid"}, themed(place(fr["raid"], 14, 236))))
    P.append(("Action Bars", "Action Bars", {}, themed(action_bars(F))))
    P.append(("Side Bars", "Action Bars", {}, themed(side_bars(F))))
    P.append(("Micro Menu", "Micro Menu", {}, themed(micro_menu(F, PLAYER_X, PLAYER_X + UF_W))))
    P.append(("Bag Bar", "Bag Bar", {}, themed(bag_bar(F, TARGET_XR - UF_W, TARGET_XR))))
    P.append(("Mini Map", "Mini Map", {}, themed(minimap(F))))
    P.append(("Buffs", "Buff Bar", {}, themed(aura_bars(F, "Buffs", 1478, 8, 1712, 12, 20))))
    P.append(("Debuffs", "Debuff Bar", {}, themed(aura_bars(F, "Debuffs", 1234, 8, 1468, 8, 22, debuff=True))))
    P.append(("Quest Tracker", "Quest Tracker", {}, themed(quest_tracker(F))))
    P.append(("Chat", "Chat Widget", {}, themed(chat(F))))
    P.append(("Meter", "Damage Meter", {}, themed(meter_panel(F, "Meter", *METER_BOX, rows=8))))
    return P, themed

def build_ui(F):
    P, themed = layout(F)
    # ---- outside the page
    off = [("Settings Window", "Settings Window", SETTINGS_W, SETTINGS_H), ("Bag Window", "Bag Window", BAG_W, BAG_H), ("World Map", "Map", 1002, 668)]
    off += [(t, t, w, h) for t, _, w, h in M.WINDOW_SKINS]
    off = off[:3] + sorted(off[3:], key=lambda o: (-o[3], -o[2]))      # rows of windows of about the same height
    pos = offscreen_grid([(w, h) for _, _, w, h in off])
    names = [p[0] for p in P] + [o[0] for o in off]
    tid = {n: i + 1 for i, n in enumerate(names)}       # tree ids: parents are 1..N in this order
    assert len(tid) == len(names), "parent names must be unique"
    for (n, t, w, h), (x, y) in zip(off, pos):
        stack = {"stack.level": STACK.get(t, "3")}
        if t == "Settings Window":
            links = ";".join(str(tid[m]) for m in names if m != n)
            P.append((n, t, dict(stack, **{"settings.links": links, "settings.sections": ";".join(SETTINGS_SECTIONS), "stretch": "none"}), themed(settings_window(F, x, y, w, h))))
        elif t == "Bag Window":
            P.append((n, t, dict(stack, stretch="scroll"), themed(bag_window(F, x, y, w, h))))
        elif t == "Map":
            P.append((n, t, stack, themed(world_map(F, x, y, w, h))))
        else:
            title = [s[1] for s in M.WINDOW_SKINS if s[0] == t][0]
            P.append((n, t, dict(stack, stretch="fit"), themed(skin_window(F, title, x, y, w, h))))
    assert [p[0] for p in P] == names
    return P

# ------------------------------------------------------------------ packs: group parents (contract 0.6, section 5)
# The whole UI is one top-level group parent with pack.kind "UI"; inside it a nested group per pack. Each group is a
# parent without layers; the parents it holds point to it in the tree (node parent = the group's id). The exporter
# writes groupId per parent and the top-level packs table; the in-game chooser offers each pack as one click.
GROUP_TYPE = "Group"
NEST = os.environ.get("SUITE_NEST", "1") != "0"    # SUITE_NEST=0: write the parents flat (no groups), as in 0.5
PACKS = [   # (group name, pack.kind, the parents of the pack; the windows are matched by type below)
    ("UF Pack", "UF Pack", ["Player Frame", "Target Frame", "Target of Target", "Focus Frame", "Pet Frame", "Party Frames", "Raid Frames", "Threat"]),
    ("Action Bar Pack", "Action Bar Pack", ["Action Bars", "Side Bars", "Pet Bar"]),
    ("Widget Pack", "Widget Pack", ["Buffs", "Debuffs", "Quest Tracker", "Meter", "Micro Menu", "Bag Bar"]),
    ("Map Pack", "Map Pack", ["Mini Map"]),
    ("Chat Pack", "Chat Pack", ["Chat"]),
    ("Window Pack", "Window Pack", []),     # Settings Window, Bag Window, World Map and every window skin
]

def pack_groups(F, parents):
    """[(group name, props, parent group name or None, [member parent names])]: the UI group first, then its packs."""
    G = [("%s UI" % F.name, {"pack.kind": "UI"}, None, [])]
    for gname, kind, members in PACKS:
        if kind == "Window Pack": members = [n for n, t, p, Ls in parents if t in OFFSCREEN_TYPES]
        G.append((gname, {"pack.kind": kind}, G[0][0], list(members)))
    return G

def build_nested_doc(parents, groups):
    """The .suiDoc with group parents: the parents keep the tree ids 1..N (settings.links names them), the groups get
    N+1.. (written first, the top-level group before its nested ones), then each parent with its layers."""
    names = [p[0] for p in parents]
    gid = {g[0]: len(parents) + 1 + k for k, g in enumerate(groups)}
    assert not set(gid) & set(names), "group names must differ from parent names"
    member_of = {}
    for gname, props, up, members in groups:
        for m in members:
            assert m in names and m not in member_of, "parent %s: in no or two packs" % m; member_of[m] = gid[gname]
    nid = [len(parents) + len(groups)]
    def new():
        nid[0] += 1; return nid[0]
    objs = []; tree = []
    for gname, props, up, members in groups:
        tree.append(struct.pack("<QQIBB", gid[gname], gid[up] if up else 0, 1, 1, 0) + M.s16(gname) + M.s16(GROUP_TYPE) + M.props_blob(props))
    for k, (parent_name, parent_type, parent_props, layers) in enumerate(parents):
        pid = k + 1
        tree.append(struct.pack("<QQIBB", pid, member_of.get(parent_name, 0), 1, 1, 0) + M.s16(parent_name) + M.s16(parent_type) + M.props_blob(parent_props))
        for L in layers:
            lid = new()
            tree.append(struct.pack("<QQIBB", lid, pid, L["kind"], 1, 0) + M.s16(L["name"]) +
                        M.s16("Action Layer" if L["kind"] == ACTION else "Visual Layer") + M.props_blob(L["props"]))
            objs.append(M.obj_blob(new(), pid, lid, L["obj"]))
            if L.get("line"):
                line = dict(type=M.POLYLINE, closed=0, filled=0, fill=M.PATHLINE, stroke=M.PATHLINE, width=2.0, grad=None, cap=0,
                            nodes=[(M.STRAIGHT, x, y, x, y, x, y) for x, y in L["line"]])
                objs.append(M.obj_blob(new(), pid, lid, line))
    # format 8 (designer build/src/Document.cpp, sUIte 0.6): the bytes of format 7 (document properties at the end,
    # none written here: the page is 1920 x 1080), a parent may sit inside a parent
    return (b"SUITEDOC" + struct.pack("<II", DOC_FORMAT, len(objs)) + b"".join(objs) + struct.pack("<I", len(tree)) + b"".join(tree)
            + struct.pack("<I", 0))
DOC_FORMAT = 8

# ------------------------------------------------------------------ checks
ON_PAGE_ALLOWED_OVERLAP = set()   # pairs of parent names that may overlap (none at the moment)
WINDOW_TYPES = [w[0] for w in M.WINDOW_SKINS]
OFFSCREEN_TYPES = set(WINDOW_TYPES) | {"Settings Window", "Map", "Bag Window"}
NEW_SECTIONS = ["settings.bars.micro.menu", "settings.bars.bag.bar", "settings.windows.skins"]
UF_TYPES = ("Player Frame", "Target Frame", "Target of Target Frame", "Focus Frame", "Pet Frame", "Party Frames", "Raid Frames")
# every setting key of contract 0.5 (sections 2b and 6) and the control that must be bound to it
KEY_KINDS = {}
for _sec, _d, _items in SETTINGS_PAGES:
    for _k, _key, _l, _e in _items:
        if _k in ("toggle", "slider", "dropdown", "value"): KEY_KINDS[_key] = _k
CONTRACT_KEYS = """general.scale general.opacity actionbars.activation actionbars.showgrid actionbars.hotkeys actionbars.macronames
micromenu.shop chat.fade chat.fontsize names.format unitframes.incomingheal unitframes.shield unitframes.emptybehind unitframes.classcolors
unitframes.portraits unitframes.elite unitframes.guild castbar.lag castbar.spark castbar.icon xp.rested xp.text xp.segments threat.show
meter.mode meter.segment meter.rows quest.bars quest.zones buffs.style buffs.sort raid.when bags.onebag bags.separate bags.sort
bags.sections bags.sectionorder bags.virtualstack bags.autofill bags.slotcolors bags.newglow bags.junkbutton bags.itemlevel bags.quality
bags.columns bags.slotsize bags.character bags.location unitframes.powercolor unitframes.healthgradient chat.timestamps
cooldowns.enabled""".split()
BOOL_KEYS = {k for k in CONTRACT_KEYS if k.split(".")[0] in ("unitframes", "castbar") or k in (
    "actionbars.showgrid", "actionbars.hotkeys", "actionbars.macronames", "micromenu.shop", "chat.fade", "xp.rested", "xp.text", "quest.bars",
    "quest.zones", "chat.timestamps", "cooldowns.enabled", "bags.onebag", "bags.sections", "bags.virtualstack", "bags.autofill", "bags.slotcolors", "bags.newglow", "bags.junkbutton",
    "bags.itemlevel", "bags.quality")}
NUMBER_KEYS = {"general.scale", "general.opacity", "chat.fontsize", "xp.segments", "meter.rows", "bags.columns", "bags.slotsize"}
STRING_KEYS = {"bags.sectionorder", "bags.character"}

def setting_sample(key):
    """A preview value for {setting:<key>} (the longest label of a choice) used by the text fit check."""
    if key in OPTIONS: return max((p.split("=", 1)[1] for p in OPTIONS[key].split("|")), key=len)
    if key in NUMBER_KEYS: return "100"
    if key == "bags.character": return "Aileena Falanaar"
    if key == "bags.sectionorder": return "New, Junk, Equipment, Food"
    return "Off"

def check(parents, doc_bytes, groups=None):
    """Loads the file again and checks it against the export contracts 0.4, 0.5 and 0.6. Returns (doc, report lines)."""
    import suidoc
    d = suidoc.parse(doc_bytes); assert d["end"] == len(doc_bytes)
    rep = []
    tree = d["tree"]
    grp = {t["id"]: t for t in tree if t["kind"] == 1 and t["type"] == GROUP_TYPE}
    par = {t["id"]: t for t in tree if t["kind"] == 1 and t["id"] not in grp}
    layers_of = {pid: [t for t in tree if t["parent"] == pid] for pid in par}
    assert len(par) == len(parents)
    byname = {t["name"]: t for t in par.values()}
    box_of = {n: bounds(Ls) for n, t, p, Ls in parents}
    def lprops(name): return [L["props"] for L in layers_of[byname[name]["id"]]]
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
        if typ in OFFSCREEN_TYPES:
            assert outside, name + " must lie fully outside the page"
        else:
            assert inside, "%s leaves the page: %s" % (name, (l, t, r, b)); boxes[name] = (l, t, r, b)
    # on-page parents must not overlap each other: no shape of one parent may cover a shape of another (the boxes of
    # the shapes are compared, texts and template bars left out)
    def solid(L): return L["props"].get("role") != "text" and L["props"].get("bar.source") not in ("aura.time", "quest.progress", "meter.row")
    shapes = {n: [bounds([L]) for L in Ls if solid(L)] for n, t, p, Ls in parents if n in boxes}
    for n, t, p, Ls in parents:   # group parents: the whole grid the addon builds (4 px between cells)
        if n in boxes and p.get("group.count"):
            l, t0, r, b = boxes[n]; cnt = int(p["group.count"]); cols = (cnt + 4) // 5 if t == "Raid Frames" else 1
            rows = min(cnt, 5) if t == "Raid Frames" else cnt
            boxes[n] = (l, t0, l + cols * (r - l + 4) - 4, t0 + rows * (b - t0 + 4) - 4); shapes[n].append(boxes[n])
            assert boxes[n][2] <= PAGE_W and boxes[n][3] <= PAGE_H, n + ": the cells leave the page"
    nm = list(boxes)
    def hit(a, c, m=1.5):
        return min(a[2], c[2]) - max(a[0], c[0]) > m and min(a[3], c[3]) - max(a[1], c[1]) > m
    for i in range(len(nm)):
        for j in range(i + 1, len(nm)):
            for a in shapes[nm[i]]:
                for c in shapes[nm[j]]:
                    if hit(a, c) and (nm[i], nm[j]) not in ON_PAGE_ALLOWED_OVERLAP:
                        raise AssertionError("on-page parents overlap: %s and %s at %s / %s" % (nm[i], nm[j], [round(v) for v in a], [round(v) for v in c]))
    rep.append("%d parents on the page, no shapes overlapping; %d outside it" % (len(boxes), len(parents) - len(boxes)))
    for n, t, p, Ls in parents:     # layer names become ids in the export: unique per parent
        seen = set()
        for L in Ls:
            assert L["name"] not in seen, "%s: two layers named %s" % (n, L["name"]); seen.add(L["name"])

    # ---- contract 0.5 section 8: the unit frame layout
    pl, pt, pr, pb = box_of["Player Frame"]; tl, tt, tr, tb = box_of["Target Frame"]
    chat_r = box_of["Chat"][2]
    assert chat_r < pl <= chat_r + 12 and abs(pl - 352) <= 4, "Player Frame must start just right of the chat (x %.0f)" % pl
    assert abs(tr - (PAGE_W - 352)) <= 4, "Target Frame must end at x 1568 (mirrored): %.0f" % tr
    assert 750 <= pt <= 772 and abs(tt - pt) <= 2, "Player/Target tops: %.0f / %.0f" % (pt, tt)
    assert pr - pl <= 302 and pb - pt <= 156 and tr - tl <= 302 and tb - tt <= 102, "frame sizes"
    # nothing directly left or right of either frame in its horizontal band (the chat and each frame's own column excepted)
    strips = [("left of the Player Frame", (chat_r, pt, pl, pb)), ("between the frames", (pr, min(pt, tt), tl, max(pb, tb))),
              ("right of the Target Frame", (tr, tt, PAGE_W, tb))]
    for label, s in strips:
        for n in nm:
            if n in ("Player Frame", "Target Frame", "Chat"): continue
            for a in shapes[n]:
                assert not hit(a, s), "%s lies %s (%s)" % (n, label, [round(v) for v in a])
    rep.append("bands clear: player %.0f-%.0f x %.0f-%.0f, target %.0f-%.0f x %.0f-%.0f" % (pl, pr, pt, pb, tl, tr, tt, tb))
    # inside the Player Frame: cast bar (lag, spark, icon), XP bar (rested, segments), stance bar; inside the Target Frame: its cast bar
    pp = lprops("Player Frame"); tp = lprops("Target Frame")
    def has_bar(props, src, *keys): return any(p.get("bar.source") == src and all(k in p for k in keys) for p in props)
    assert has_bar(pp, "uf.player.cast", "bar.lag", "bar.spark") and any(p.get("role") == "casticon" for p in pp), "player cast bar"
    assert has_bar(pp, "uf.player.xp", "bar.rested", "bar.segments"), "XP bar inside the Player Frame"
    assert any(p.get("role") == "actionbar" and p.get("actionbar.bar") == "stance" for p in pp), "stance bar inside the Player Frame"
    assert has_bar(tp, "uf.target.cast", "bar.lag", "bar.spark"), "target cast bar inside the Target Frame"
    types = [t["type"] for t in par.values()]
    for gone in ("XP Bar", "Stance Bar", "Cast Bar", "Healing Meter"):
        assert gone not in types, "no separate %s parent any more" % gone
    # pet bar right above the player, pet frame above it; target of target above the target, threat under it
    def above(upper, lower, gap=14):
        u, w_ = box_of[upper], box_of[lower]
        return 0 <= w_[1] - u[3] <= gap and min(u[2], w_[2]) - max(u[0], w_[0]) > 0.5 * min(u[2] - u[0], w_[2] - w_[0])
    assert above("Pet Bar", "Player Frame"), "Pet Bar directly above the Player Frame"
    assert above("Pet Frame", "Pet Bar"), "Pet Frame directly above the Pet Bar"
    assert above("Target of Target", "Target Frame"), "Target of Target directly above the Target Frame"
    assert above("Target Frame", "Threat"), "Threat directly under the Target Frame"
    th_ = byname["Threat"]
    assert th_["type"] == "Threat Meter" and th_["props"].get("show.when") == "target", "Threat: type Threat Meter, show.when target"
    assert any(p.get("text.value") == "Threat" for p in lprops("Threat")) and any(p.get("bar.source") == "threat.percent" for p in lprops("Threat")), "Threat: name and bar"
    pet_t = [p for p in lprops("Pet Bar") if p.get("role") == "actionbar"]
    assert pet_t and pet_t[0]["actionbar.bar"] == "pet", "Pet Bar layer"
    # action bars 1-3 between the frames' columns, under their bands; buttons 42 px
    ab = [(L, bounds([L])) for n, t, p, Ls in parents if n == "Action Bars" for L in Ls if L["props"].get("role") == "actionbar"]
    for L, b in ab:
        assert L["props"]["actionbar.bar"] in ("1", "2", "3")
        assert b[0] >= pr and b[2] <= tl and b[1] >= max(pb, tb), "%s must sit between the frames, under their bands" % L["name"]
        assert abs((b[3] - b[1]) - BAR_H) < 0.5 and abs((b[2] - b[0]) - BAR_W) < 0.5, "action bar size"
    rep.append("bars 1-3 at x %.0f-%.0f, y %.0f-%.0f (42 px buttons)" % (min(b[0] for _, b in ab), max(b[2] for _, b in ab), min(b[1] for _, b in ab), max(b[3] for _, b in ab)))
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
    # auras: filters, bar style and their aura.time template
    for pid, t in par.items():
        for L in layers_of[pid]:
            if L["props"].get("role") == "aura":
                want = "HARMFUL" if t["type"] == "Debuff Bar" else "HELPFUL"
                assert L["props"].get("aura.filter") == want, "%s/%s: aura.filter %s" % (t["name"], L["name"], want)
                assert L["props"].get("aura.style") == "bars", t["name"] + ": aura.style bars"
                assert any(p.get("bar.source") == "aura.time" for p in [x["props"] for x in layers_of[pid]]), t["name"] + ": aura.time template bar"
    # roles that must be there, and in the right parent type
    def roles(typ): return [L["props"].get("role") for pid, t in par.items() if t["type"] == typ for L in layers_of[pid]]
    for typ, role in (("Chat Widget", "chat"), ("Chat Widget", "chatinput"), ("Quest Tracker", "questlist"), ("Micro Menu", "micromenu"),
                      ("Bag Bar", "bags"), ("Mini Map", "minimap"), ("Mini Map", "button"), ("Bag Window", "bagitems"), ("Bag Window", "bagsearch"),
                      ("Bag Window", "bagmoney"), ("Bag Window", "bagcurrency"), ("Bag Window", "bagbar"), ("Bag Window", "bagtools"), ("Bag Window", "button")):
        assert role in roles(typ), "%s needs a %s layer" % (typ, role)
    bw = byname["Bag Window"]
    assert bw["type"] == "Bag Window" and "skin.frame" not in bw["props"], "Bag Window is the one-bag, not a skin"
    assert any(L["name"] == "Title Text" for L in layers_of[bw["id"]]) and any(L["props"].get("button.action") == "close" for L in layers_of[bw["id"]]), "Bag Window title and close"
    qt = [t for t in par.values() if t["type"] == "Quest Tracker"][0]
    assert not any("{quest.title}" in L["props"].get("text.value", "") for L in layers_of[qt["id"]]), "Quest Tracker: single quest texts"
    assert any("{quest.count}" in L["props"].get("text.value", "") for L in layers_of[qt["id"]]), "Quest Tracker: header with {quest.count}"
    assert any(L["props"].get("role") == "questlist" and L["props"].get("quest.bars") == "1" for L in layers_of[qt["id"]]), "questlist with quest.bars"
    assert any(L["props"].get("bar.source") == "quest.progress" for L in layers_of[qt["id"]]), "quest.progress template bar"
    mm = [t for t in par.values() if t["type"] == "Mini Map"][0]
    assert any(L["props"].get("role") == "button" and L["props"].get("button.action") == "settings" for L in layers_of[mm["id"]]), "settings gear"
    # buttons: open:<id> names an existing offscreen parent
    for pid, t in par.items():
        for L in layers_of[pid]:
            a = L["props"].get("button.action", "")
            if a.startswith("open:"): assert int(a[5:]) in par, a
    # ONE meter: a Damage Meter parent with one meter layer, a clickable {meter.title} and a meter.row template
    meters = [(t, L) for pid, t in par.items() for L in layers_of[pid] if L["props"].get("role") == "meter"]
    assert len(meters) == 1 and meters[0][0]["type"] == "Damage Meter", "exactly one meter layer, in a Damage Meter parent"
    mid = meters[0][0]["id"]
    assert any("{meter.title}" in L["props"].get("text.value", "") for L in layers_of[mid]) and any(L["props"].get("bar.source") == "meter.row" for L in layers_of[mid]), "meter title and row template"
    rep.append("one meter (default mode %s, %s rows)" % (meters[0][1]["props"]["meter.mode"], meters[0][1]["props"]["meter.rows"]))
    # every window type present, built from the Settings Window's chrome; stack levels; skins stretch to fit
    sw = [t for t in par.values() if t["type"] == "Settings Window"][0]
    sw_layers = layers_of[sw["id"]]
    chrome_names = ("Window", "Title Bar", "Close", "Content Inset")
    sw_objs = {o["node"]: o for o in d["objs"] if o["parent"] == sw["id"]}
    def look(pid, name):
        L = [x for x in layers_of[pid] if x["name"] == name]
        assert L, "%s: no %s layer" % (par[pid]["name"], name)
        o = [o for o in d["objs"] if o["node"] == L[0]["id"]][0]; return (o["fill"], o["stroke"])
    ref = {n: look(sw["id"], n) for n in chrome_names}
    for pid, t in par.items():
        if t["type"] in OFFSCREEN_TYPES:
            for n in chrome_names: assert look(pid, n) == ref[n], "%s: %s is not the Settings Window's" % (t["name"], n)
            want = STACK.get(t["type"], "3")
            assert t["props"].get("stack.level") == want, "%s: stack.level %s" % (t["name"], want)
            if t["type"] in WINDOW_TYPES:
                assert t["props"].get("stretch") == "fit" and "skin.frame" not in t["props"], t["name"] + ": skin with stretch fit"
                assert any(L["name"] == "Title Text" for L in layers_of[pid]), t["name"] + ": title"
        else:
            assert "stack.level" not in t["props"], t["name"] + ": frames and bars stack automatically"
    for wt in WINDOW_TYPES: assert wt in types, "missing window " + wt
    rep.append("%d window skins + World Map + Bag Window, all with the Settings Window's chrome; stack levels 1/2/3" % len(WINDOW_TYPES))
    # group frames: one cell each
    raid = [t for t in par.values() if t["type"] == "Raid Frames"]
    assert raid and raid[0]["props"].get("group.count") == "40" and raid[0]["props"].get("group.when") == "raid", "Raid Frames parent"
    assert all("uf.raid." in L["props"].get("bar.source", "uf.raid.") for L in layers_of[raid[0]["id"]]), "raid cell ids"
    pty = [t for t in par.values() if t["type"] == "Party Frames"][0]
    assert pty["props"].get("group.count") == "4"
    # frame text sizes; every name text follows names.format
    for nn, t, p, Ls in parents:
        if t in UF_TYPES:
            for L in Ls:
                if L["props"].get("role") == "text":
                    sz = float(L["props"]["text.size"]); assert 10 <= sz <= 13, "%s/%s text size %s" % (nn, L["name"], sz)
                    assert "{uf.player.heal}" not in L["props"]["text.value"], "heal clutter in " + nn
        for L in Ls:
            v = L["props"].get("text.value", "")
            if re.search(r"\{uf\.[a-z0-9]+\.name\}", v): assert L["props"].get("text.name") == "setting", "%s/%s: text.name setting" % (nn, L["name"])
    for n in ("Player Frame", "Target Frame"):
        b = box_of[n]; rep.append("%s %.0f x %.0f at (%.0f, %.0f)" % (n, b[2] - b[0], b[3] - b[1], b[0], b[1]))
    # every text fits its box: the width is estimated from the preview value (token samples from text_sources.txt)
    samples = {"row.label": "Target of Target", "value": "100%", "bags.money": "1234g 56s 78c",
               "uf.player.xp.full": XP_FULL_SAMPLE, "uf.player.xp.rested.percent": "15%"}   # (until text_sources.txt has them)
    tsf = os.path.join(HERE, "..", "..", "objects", "data", "text_sources.txt")
    for line in open(tsf, encoding="utf-8"):
        if "|" in line and not line.startswith("#"):
            parts = line.rstrip("\n").split("|")
            if len(parts) > 2 and parts[2]: samples[parts[1]] = parts[2]
    def sample(tok_):
        if tok_.startswith("setting:"): return setting_sample(tok_[8:])
        return samples.get(tok_, tok_)
    tight = []
    for nn, t, p, Ls in parents:
        for L in Ls:
            if L["props"].get("role") != "text": continue
            v = re.sub(r"\{([^}]*)\}", lambda m: sample(m.group(1)), L["props"]["text.value"])
            l, tt_, r, b = bounds([L]); est = len(v) * float(L["props"]["text.size"]) * 0.5
            if est > (r - l) + 6: tight.append("%s/%s (%r: ~%.0f px in %.0f)" % (nn, L["name"], v, est, r - l))
    assert not tight, "texts that don't fit their box: " + "; ".join(tight[:12])
    rep.append("every text fits its box (estimated)")
    # ---- the Settings Window: links, sections, style parts, pages, controls bound to every key
    links = set(int(v) for v in sw["props"]["settings.links"].split(";"))
    assert links == set(par) - {sw["id"]}, "settings.links must name every other parent"
    secs = sw["props"]["settings.sections"].split(";")
    for s in NEW_SECTIONS: assert s in secs, s
    sp = [L["props"] for L in sw_layers]
    parts_found = [p["style.part"] for p in sp if "style.part" in p]
    missing = [x for x in STYLE_PARTS if x not in parts_found]
    assert not missing, "Settings Window style parts missing: %s" % missing
    assert len(parts_found) == len(set(parts_found)), "a style part used twice"
    for x in ("panel", "titlebar", "close", "inset"):
        assert not any(p.get("style.part") == x for pid, t in par.items() if t["id"] != sw["id"] for p in [L["props"] for L in layers_of[pid]]), "kit parts only in the Settings Window"
    ctls = [p for p in sp if "control.kind" in p]
    tabs = [p["control.bind"] for p in ctls if p["control.kind"] == "tab" and p.get("control.part") == "box"]
    assert tabs == SECTIONS, "a tab per section, in order: %s" % tabs
    for s in SECTIONS:
        for prt in ("box", "selected", "text"):
            assert any(p["control.kind"] == "tab" and p["control.bind"] == s and p.get("control.part") == prt for p in ctls), "tab %s: %s" % (s, prt)
        assert sum(1 for p in sp if p.get("control.page") == s) >= 4, "page %s is empty" % s
        assert any(p.get("control.kind") == "page" and p.get("control.bind") == s for p in ctls), "page %s: background" % s
    pages_used = set(p["control.page"] for p in sp if "control.page" in p)
    assert pages_used == set(SECTIONS) | {KIT_PAGE}, pages_used - set(SECTIONS)
    by_key = {}
    for p in ctls:
        if p["control.kind"] in ("toggle", "slider", "dropdown", "value"): by_key.setdefault(p["control.bind"], []).append(p)
    for key in CONTRACT_KEYS:
        assert key in by_key, "no control bound to %s" % key
        kinds = set(p["control.kind"] for p in by_key[key])
        want = "toggle" if key in BOOL_KEYS else "slider" if key in NUMBER_KEYS else "value" if key in STRING_KEYS else "dropdown"
        assert kinds == {want}, "%s: %s control, not %s" % (key, want, kinds)
        prts = set(p.get("control.part", "box") for p in by_key[key])
        need = {"toggle": {"box", "on", "text"}, "slider": {"track", "fill", "knob", "text"}, "dropdown": {"box", "text", "arrow"}, "value": {"box"}}[want]
        assert need <= prts, "%s: parts %s" % (key, need - prts)
        pg = set(p.get("control.page") for p in by_key[key])
        assert len(pg) == 1 and pg <= set(SECTIONS), "%s lies on one page: %s" % (key, pg)
        if want == "dropdown":
            o = [p.get("control.options", "") for p in by_key[key] if p.get("control.part", "box") == "box"][0]
            assert o and all("=" in x for x in o.split("|")), key + ": options"
    extra = set(by_key) - set(CONTRACT_KEYS) - {"row.show", "row.scale"}
    assert not extra, "controls bound to unknown keys: %s" % extra
    for what, page in (("frames", "Frames"), ("profiles", "Profiles")):
        assert any(p["control.kind"] == "list" and p["control.bind"] == what and p.get("control.page") == page and p.get("control.part", "box") == "box" for p in ctls), "list %s" % what
        assert any(p["control.kind"] == "list" and p["control.bind"] == what and p.get("control.part") == "row" for p in ctls), "list %s row" % what
    acts = [p.get("button.action") for p in sp if p.get("role") == "button"]
    for a in ("close", "ok", "cancel", "reset"): assert a in acts, "Settings Window button " + a
    # pages that overflow the content area have a scroll layer
    ci = [L for L in sw_layers if L["name"] == "Content Inset"][0]
    cb = bounds([x for n_, t_, p_, Ls in parents if n_ == "Settings Window" for x in Ls if x["name"] == "Content Inset"])
    scrolled = []
    for s in SECTIONS:
        lay = [x for n_, t_, p_, Ls in parents if n_ == "Settings Window" for x in Ls if x["props"].get("control.page") == s]
        over = max(bounds([x])[3] for x in lay) > cb[3] + 1
        has = any(x["props"].get("control.kind") == "scroll" for x in lay)
        assert over == has, "page %s: %s" % (s, "overflows without a scroll layer" if over else "a scroll layer it doesn't need")
        if has: scrolled.append(s)
    rep.append("Settings Window: %d style parts, %d pages (scrolling: %s), %d keys bound, lists frames + profiles, close/ok/cancel/reset" %
               (len(parts_found), len(SECTIONS), ", ".join(scrolled) or "none", len(CONTRACT_KEYS)))
    links = set(int(v) for v in sw["props"]["settings.links"].split(";"))
    rep.append("Settings Window links %d parents" % len(links))
    rep += check_06(parents, d, grp, par, layers_of, box_of, boxes, groups)
    return d, rep

PACK_KINDS = ("UI", "UF Pack", "Action Bar Pack", "Widget Pack", "Window Pack", "Map Pack", "Chat Pack", "Bag Pack", "Other")
INTENDED_OVERLAP = set()    # (parent, parent) pairs that may overlap on purpose: none
def check_06(parents, d, grp, par, layers_of, box_of, boxes, groups):
    """The sUIte 0.6 rules (contract 0.6, sections 5 to 7)."""
    rep = []
    byname = {t["name"]: t for t in par.values()}
    lay = {n: Ls for n, t, p, Ls in parents}
    def lb(L): return bounds([L])
    def inter(a, c, m=0.0): return min(a[2], c[2]) - max(a[0], c[0]) > m and min(a[3], c[3]) - max(a[1], c[1]) > m
    # ---- exactly ONE XP bar, inside the Player Frame: rested, 10 segments, the full text that fits
    xp = [(n, L) for n, t, p, Ls in parents for L in Ls if L["props"].get("bar.source", "").startswith("uf.player.xp")]
    assert len(xp) == 1 and xp[0][0] == "Player Frame", "exactly one XP bar, in the Player Frame: %s" % [(n, L["name"]) for n, L in xp]
    XB = xp[0][1]["props"]
    assert XB.get("bar.rested") == "1" and XB.get("bar.segments") == "10", "XP bar: rested XP and 10 segments"
    xt = [(n, L) for n, t, p, Ls in parents for L in Ls if "{uf.player.xp" in L["props"].get("text.value", "")]
    assert [(n, L["props"]["text.value"]) for n, L in xt] == [("Player Frame", "{uf.player.xp.full}")], "one XP text {uf.player.xp.full} in the Player Frame: %s" % xt
    # ---- the stance strip collapses (nostance) and the Player Frame gets shorter; the layers below it move up
    PL = lay["Player Frame"]
    st = [L for L in PL if L["props"].get("actionbar.bar") == "stance"]
    assert len(st) == 1 and st[0]["props"].get("collapse") == "nostance", "stance strip with collapse = nostance"
    sb = lb(st[0]); full = bounds(PL); C = collapsed(PL, "nostance"); short = bounds(C)
    assert short[3] < full[3] - (sb[3] - sb[1]) + 0.5, "the Player Frame must get shorter without the stance strip"
    below = [L for L in PL if L["props"].get("collapse") != "nostance" and lb(L)[1] >= sb[3] - 0.5]
    assert below and all(L["name"].startswith("XP") for L in below), "under the stance strip: only the XP plate, bar and text"
    above = [L for L in PL if L not in below and L is not st[0]]
    assert all(lb(L)[3] <= sb[1] + 0.5 for L in above), "nothing of the frame reaches into the stance strip"
    moved_xp = [L for L in C if L["name"].startswith("XP")]
    assert min(lb(L)[1] for L in moved_xp) >= bounds(above)[3] - 0.5, "collapsed: the XP plate sits under the frame, not on it"
    rep.append("Player Frame %.0f px high, %.0f px without stances (strip %.0f px + gap)" % (full[3] - full[1], short[3] - short[1], sb[3] - sb[1]))
    # ---- pet bar only with a pet
    pb_ = lay["Pet Bar"]
    assert pb_ and all(L["props"].get("collapse") == "nopet" for L in pb_), "Pet Bar: every layer collapse = nopet"
    # ---- health and resource bars colour themselves (bar.color auto -> colorMode auto)
    hp = [(n, L) for n, t, p, Ls in parents for L in Ls if M.COLOR_AUTO.match(L["props"].get("bar.source", ""))]
    bad = [(n, L["name"]) for n, L in hp if L["props"].get("bar.color") != "auto"]
    assert hp and not bad, "health/resource bars without bar.color auto: %s" % bad
    rep.append("%d health and resource bars with bar.color auto" % len(hp))
    # ---- buttons: nothing drawn over action, bag and micro buttons; the kit slot border is an outline only
    for n, t, p, Ls in parents:
        for i, L in enumerate(Ls):
            if L["props"].get("role") in ("actionbar", "bags", "micromenu"):
                cover = [X["name"] for X in Ls[i + 1:] if inter(lb(X), lb(L), 0.5)]
                assert not cover, "%s/%s: covered by %s" % (n, L["name"], cover)
    sw = [Ls for n, t, p, Ls in parents if t == "Settings Window"][0]
    sbd = [L for L in sw if L["props"].get("style.part") == "slot.border"][0]
    assert sbd["obj"]["filled"] == 0 and sbd["obj"]["width"] <= 2.0, "kit slot.border: a thin outline, no fill"
    # ---- the micro menu: on the page, big enough, nothing of any other parent over or under it
    mm = [L for L in lay["Micro Menu"] if L["props"].get("role") == "micromenu"]
    assert len(mm) == 1, "one micromenu layer"
    mb = lb(mm[0])
    assert mb[2] - mb[0] >= 250 and mb[3] - mb[1] >= 36, "micro menu box too small: %s" % (mb,)
    for n, t, p, Ls in parents:
        if n == "Micro Menu" or n not in boxes: continue
        for L in Ls:
            assert not inter(lb(L), mb), "the micro menu is overlapped by %s/%s" % (n, L["name"])
    rep.append("micro menu %.0f x %.0f at (%.0f, %.0f), nothing over it" % (mb[2] - mb[0], mb[3] - mb[1], mb[0], mb[1]))
    # ---- no two on-page parents overlap (whole parent boxes, the collapsed pet bar and stance states included)
    nm = list(boxes)
    for i in range(len(nm)):
        for j in range(i + 1, len(nm)):
            a, c = nm[i], nm[j]
            if (a, c) in INTENDED_OVERLAP or (c, a) in INTENDED_OVERLAP: continue
            if a in ("Party Frames", "Raid Frames") or c in ("Party Frames", "Raid Frames"):
                pass    # their cell grids were compared shape by shape above
            elif inter(boxes[a], boxes[c], 1.0):
                raise AssertionError("parents overlap: %s %s and %s %s" % (a, [round(v) for v in boxes[a]], c, [round(v) for v in boxes[c]]))
    rep.append("no on-page parent boxes overlap (party/raid grids compared cell by cell)")
    # ---- chat: one chat layer filling the box (tabs inside), one chatinput, no decorative tabs
    CH = lay["Chat"]
    chl = [L for L in CH if L["props"].get("role") == "chat"]; inl = [L for L in CH if L["props"].get("role") == "chatinput"]
    assert len(chl) == 1 and len(inl) == 1, "Chat: one chat and one chatinput layer"
    assert not [L["name"] for L in CH if "tab" in L["name"].lower()], "Chat: no decorative tabs"
    cb_, pb2 = lb(chl[0]), bounds(CH)
    assert (cb_[2] - cb_[0]) * (cb_[3] - cb_[1]) >= 0.8 * (pb2[2] - pb2[0]) * (pb2[3] - pb2[1] - (lb(inl[0])[3] - lb(inl[0])[1])), "Chat: the chat layer fills the box"
    rep.append("chat: one chat layer %.0f x %.0f (tabs drawn inside) + one chatinput" % (cb_[2] - cb_[0], cb_[3] - cb_[1]))
    # ---- packs: one top-level UI group, nested packs that cover every parent once
    if groups is not None:
        tops = [g for g in grp.values() if g["parent"] == 0]
        assert len(tops) == 1 and tops[0]["props"].get("pack.kind") == "UI", "one top-level group with pack.kind UI"
        top = tops[0]["id"]
        nested = {gid: g for gid, g in grp.items() if g["parent"] == top}
        assert set(grp) == {top} | set(nested), "groups nest one level under the UI group"
        for g in nested.values(): assert g["props"].get("pack.kind") in PACK_KINDS[1:], "%s: pack.kind" % g["name"]
        for gid in grp: assert not [t for t in d["tree"] if t["parent"] == gid and t["kind"] != 1], "groups have no layers"
        for t in par.values(): assert t["parent"] in nested, "%s is in no pack" % t["name"]
        for gid, g in nested.items(): assert any(t["parent"] == gid for t in par.values()), "%s: an empty pack" % g["name"]
        rep.append("packs: %s (UI) > %s" % (tops[0]["name"], ", ".join("%s [%s] %d" % (g["name"], g["props"]["pack.kind"], sum(1 for t in par.values() if t["parent"] == gid))
                                                                        for gid, g in nested.items())))
    else:
        assert not grp, "groups written without NEST"
        rep.append("packs: none written (flat file; the exporter makes ONE UI pack)")
    return rep

def write_ui(F, store, thumbs=True):
    parents = build_ui(F)
    groups = pack_groups(F, parents) if NEST else None
    b = build_nested_doc(parents, groups) if NEST else M.build_multi_doc(parents)
    d, rep = check(parents, b, groups)
    folder = os.path.join(store, "%s UI" % F.name); os.makedirs(folder, exist_ok=True)
    doc = os.path.join(folder, "design.suiDoc"); open(doc, "wb").write(b)
    info = ["name=%s UI" % F.name, "format=%d" % (DOC_FORMAT if NEST else 6), "version=" + VERSION, "date=" + DATE, "author=sUIte", "description=" + F.desc,
            "parents=" + "; ".join("%s (%s)" % (n, t) for n, t, _, _ in parents)]
    if groups:
        info.append("packs=" + "; ".join("%s (%s)" % (g[0], g[1]["pack.kind"]) for g in groups))
    open(os.path.join(folder, "info.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(info) + "\n")
    thumb = os.path.join(folder, "thumbnail.png")
    if thumbs and os.path.isfile(EXE):
        r = subprocess.run([EXE, "--thumbnail", doc, thumb, "960", "540"], timeout=180)
        if r.returncode != 0 and NEST:
            # a designer older than format 8 can't open nested parents: draw the same page from a flat copy
            flat = os.path.join(folder, "_flat_for_thumbnail.suiDoc"); open(flat, "wb").write(M.build_multi_doc(parents))
            r = subprocess.run([EXE, "--thumbnail", flat, thumb, "960", "540"], timeout=180); os.remove(flat)
            if r.returncode == 0: print("thumbnail for", F.name, "drawn from a flat copy (this designer can't read format 8 yet)")
        if r.returncode != 0: print("thumbnail failed for", F.name, r.returncode)
    return folder, parents, rep

if __name__ == "__main__":
    store = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "store")
    thumbs = "--no-thumbs" not in sys.argv
    store = [a for a in sys.argv[1:] if not a.startswith("--")][0] if any(not a.startswith("--") for a in sys.argv[1:]) else os.path.join(HERE, "..", "store")
    for F in FAMILIES:
        folder, parents, rep = write_ui(F, store, thumbs)
        print("wrote", os.path.abspath(folder), len(parents), "parents,", sum(len(p[3]) for p in parents), "layers")
        for line in rep: print("   ", line)
