-- sUIte: the style kit (S.Style). A complete UI's Settings Window defines the look of every
-- control: the exporter writes `style = { font, accent, text, muted, parts = { [part] = {...} } }`
-- at the top of the design table (see EXPORT_FORMAT.md). This file turns those parts into art:
--
--   S.Style.Get(designKey) -> kit or nil          S.Style.Active() -> kit of the design in use
--   S.Style.Apply(frame, part, kit, opts) -> art frame covering `frame`: ONE stretched SVG of the
--       part (a flat dark look without a kit). Idempotent: one art per frame and part.
--       (sUIte 0.6.0: the 9-piece slicing is off: the game drew the whole picture in every piece,
--       so corners and edges showed several stacked panels. sUIteDB.styleNine = true turns it on.)
--   S.Style.Outset(frame, pieces) -> l, t, r, b: how far the pieces (border art) reach outside
--       `frame`, so one panel can cover the room the Blizzard corners and edges took.
--   S.Style.SlotIconRect(kit, w, h) -> l, t, r, b icon insets of a w x h slot (the exported
--       `inner` rectangle of the kit's slot part, or a default); S.Style.PlaceSlotIcon(icon, button,
--       kit) puts an icon there (cropped, masked with the slot's `mask` when exported).
--   S.Style.StripBlizzard(frame, opts)  -> Blizzard art regions at alpha 0 (kept at 0 when Blizzard
--       sets them again), icons/portraits kept.
--   S.Style.SkinButton / SkinCheckButton / SkinSlider / SkinTab / SkinDropdown / SkinEditBox /
--       SkinScrollBar (+ SkinClose, SkinSlot, SkinArrow) for Blizzard widgets.
--
-- Nothing here changes what a Blizzard frame DOES: only alpha, textures, fonts and our own child
-- frames (cosmetic, allowed on secure frames). State about Blizzard objects is kept in weak
-- tables here, never written into Blizzard's frames.

local S = sUIte
local Y = {}
S.Style = Y

local WHITE = "Interface\\Buttons\\WHITE8X8"
local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"

-- Parts that may carry a nine-slice (the exporter writes `nine` only for these).
Y.STRETCH = { panel = true, inset = true, titlebar = true, button = true, ["button.hover"] = true, dropdown = true,
    menu = true, tab = true, ["tab.selected"] = true, editbox = true, row = true, ["row.alt"] = true, tooltip = true,
    ["slider.track"] = true, ["slider.fill"] = true, ["scrollbar.track"] = true }

-- Frame level of a part's art relative to the frame it covers (backgrounds lie under the frame's
-- own regions; overlays at its level). opts.level / opts.levelOffset override.
local LEVEL = { button = -2, ["button.hover"] = -1, ["slider.fill"] = 0, ["slider.knob"] = 1, ["checkbox.tick"] = 0,
    ["slot.border"] = 0, ["dropdown.arrow"] = 0, ["scrollbar.thumb"] = 0 }

---------------------------------------------------------------------------
-- Weak bookkeeping (Blizzard objects are never written to)
---------------------------------------------------------------------------
local weak = { __mode = "k" }
local arts = setmetatable({}, weak)       -- target -> { [part] = art frame }
local own = setmetatable({}, weak)        -- frames and regions made by this file
local artInfo = setmetatable({}, weak)    -- art -> { part, kit, scope, regions = {...} }
local stripped = setmetatable({}, weak)   -- region -> { alpha, scope }
local alphaHooked = setmetatable({}, weak)
local stripOpts = setmetatable({}, weak)  -- frame -> opts of its StripBlizzard
local showHooked = setmetatable({}, weak)
local skinned = setmetatable({}, weak)    -- widget -> { kind, kit, scope }
local hooked = setmetatable({}, weak)     -- widget -> true once its state hooks are in
local released = {}                       -- scope -> true while released (design off)

function Y.IsOwn(o) return own[o] == true end
function Y.Skinned(o) return skinned[o] end

local function ScopeOn(scope) return not released[scope or "own"] end
Y.ScopeOn = ScopeOn

---------------------------------------------------------------------------
-- Colours, paths, fonts
---------------------------------------------------------------------------
local function ParseColor(c, dr, dg, db, da)
    if type(c) == "table" then
        return c[1] or c.r or dr, c[2] or c.g or dg, c[3] or c.b or db, c[4] or c.a or da
    end
    if type(c) == "string" then
        local hex = c:gsub("^#", ""):gsub("^0x", "")
        if #hex == 6 or #hex == 8 then
            local r = tonumber(hex:sub(1, 2), 16)
            local g = tonumber(hex:sub(3, 4), 16)
            local b = tonumber(hex:sub(5, 6), 16)
            local a = #hex == 8 and tonumber(hex:sub(7, 8), 16) or 255
            if r and g and b and a then return r / 255, g / 255, b / 255, a / 255 end
        end
    end
    return dr, dg, db, da
end
Y.ParseColor = ParseColor

local function AssetPath(layout, file)
    if type(file) ~= "string" or file == "" then return nil end
    if file:find("^[Ii]nterface[\\/]") or file:find("^[Ff]onts[\\/]") then return (file:gsub("/", "\\")) end
    local folder = type(layout) == "table" and layout.folder or "sUIte"
    return "Interface\\AddOns\\" .. folder .. "\\" .. file:gsub("/", "\\")
end

-- The kit's colours (r, g, b, a). which = "accent" | "text" | "muted".
local DEFAULT_COLORS = { accent = { 0.21, 0.65, 0.67, 1 }, text = { 0.92, 0.94, 0.96, 1 }, muted = { 0.58, 0.63, 0.69, 1 } }
function Y.Color(kit, which)
    local d = DEFAULT_COLORS[which] or DEFAULT_COLORS.text
    return ParseColor(type(kit) == "table" and kit[which] or nil, d[1], d[2], d[3], d[4])
end

function Y.FontPath(kit)
    return type(kit) == "table" and kit.fontPath or nil
end

-- Kit font on a FontString, keeping its size and flags. which = colour ("text"/"muted"/"accent") or nil.
function Y.StyleText(fs, kit, which, size)
    if type(fs) ~= "table" or not fs.SetFont then return end
    pcall(function()
        local file, cur, flags = fs:GetFont()
        local path = Y.FontPath(kit)
        size = size or cur or 12
        if path then
            if not fs:SetFont(path, size, flags or "") and file then fs:SetFont(file, size, flags or "") end
        elseif size ~= cur and file then
            fs:SetFont(file, size, flags or "")
        end
        if which then fs:SetTextColor(Y.Color(kit, which)) end
    end)
end

---------------------------------------------------------------------------
-- Kits
---------------------------------------------------------------------------
local kits = setmetatable({}, weak)   -- layout -> kit

local function KitOf(layout)
    if type(layout) ~= "table" or type(layout.style) ~= "table" then return nil end
    local st = layout.style
    local k = kits[layout]
    if k and k.src == st then return k end
    k = { src = st, key = layout.key, layout = layout, folder = layout.folder, font = st.font,
        accent = st.accent, text = st.text, muted = st.muted, parts = {} }
    k.fontPath = AssetPath(layout, st.font)
    for name, p in pairs(type(st.parts) == "table" and st.parts or {}) do
        if type(name) == "string" and type(p) == "table" then
            local part = { svg = AssetPath(layout, p.svg), w = tonumber(p.w), h = tonumber(p.h) }
            -- slot (export 2.4.0): the icon rectangle and the shape's mask
            if type(p.inner) == "table" then
                local i = p.inner
                local x, y = tonumber(i.x or i[1]), tonumber(i.y or i[2])
                local iw, ih = tonumber(i.w or i[3]), tonumber(i.h or i[4])
                if x and y and iw and ih then part.inner = { x = x, y = y, w = iw, h = ih } end
            end
            if type(p.mask) == "string" and p.mask ~= "" then part.mask = AssetPath(layout, p.mask) end
            local n = p.nine
            if type(n) == "table" and type(n.file) == "string" then
                part.nine = { file = AssetPath(layout, n.file), l = tonumber(n.l) or 0, t = tonumber(n.t) or 0,
                    r = tonumber(n.r) or 0, b = tonumber(n.b) or 0 }
            end
            if part.svg or part.nine then k.parts[name] = part end
        end
    end
    kits[layout] = k
    return k
end
Y.KitOf = KitOf

-- The kit of a design: its key ("sUIte\Designs\Name"), design name, name, or the layout table.
function Y.Get(designKey)
    if type(designKey) == "table" then return KitOf(designKey) end
    if type(designKey) ~= "string" then return nil end
    for _, l in ipairs(S.layouts or {}) do
        if l.key == designKey or l.designName == designKey or l.name == designKey or l.folder == designKey then
            return KitOf(l)
        end
    end
    return nil
end

local function IsActive(l)
    if not S.IsActive or type(sUIteDB) ~= "table" then return false end
    local ok, on = pcall(S.IsActive, l)
    return ok and on == true
end

-- The kit of the design in use (the newest export when several have one), or nil.
function Y.Active()
    local best, bt, bo
    for _, l in ipairs(S.layouts or {}) do
        if type(l.style) == "table" and IsActive(l) then
            local t = tonumber(l.exportedAt) or 0
            local o = type(sUIteDB) == "table" and type(sUIteDB.activeOrder) == "table" and tonumber(sUIteDB.activeOrder[l.key]) or 0
            if not best or t > bt or (t == bt and o > bo) then best, bt, bo = l, t, o end
        end
    end
    return best and KitOf(best) or nil
end

-- kit, or the active kit (nil = the flat look).
function Y.Kit(kit)
    if type(kit) == "table" then return kit end
    return Y.Active()
end

-- Is a complete UI in use (so Blizzard windows are reskinned)? A design with a style kit, a
-- Settings Window or window skins. sUIteDB.reskin = false turns the generic reskin off.
function Y.InUse()
    if type(sUIteDB) == "table" and sUIteDB.reskin == false then return false end
    for _, l in ipairs(S.layouts or {}) do
        if IsActive(l) then
            if type(l.style) == "table" then return true end
            for _, p in ipairs(type(l.parents) == "table" and l.parents or {}) do
                if p.settings or p.skin then return true end
            end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local vgWarned = false
local function Vector(host, file, layer)
    if type(file) ~= "string" or not host.CreateVectorGraphics then return nil end
    local ok, vg = pcall(host.CreateVectorGraphics, host, nil, layer or "BACKGROUND")
    if not ok or not vg then return nil end
    local ok2, loaded = pcall(vg.SetSVG, vg, file)
    if not ok2 or loaded == false then
        vg:Hide()
        if not vgWarned and S.Debug then
            vgWarned = true
            S.Debug("Style: could not load " .. tostring(file) .. " (restart the game after a new export).")
        end
        return nil
    end
    own[vg] = true
    return vg
end

-- Design pixels -> units of `frame` (the design page is drawn scaled to the screen).
function Y.Unit(frame)
    local root = S.root
    local ok, fe = pcall(function() return frame:GetEffectiveScale() end)
    if not ok or type(fe) ~= "number" or fe <= 0 then return 1 end
    local re
    if root and root.GetEffectiveScale then
        re = root:GetEffectiveScale()
    elseif UIParent and UIParent.GetEffectiveScale then
        local w, h = UIParent:GetWidth(), UIParent:GetHeight()
        if w and h and w > 0 and h > 0 then
            re = UIParent:GetEffectiveScale() * math.min(w / (S.DESIGN_W or 1920), h / (S.DESIGN_H or 1080))
        end
    end
    if type(re) ~= "number" or re <= 0 then return 1 end
    return re / fe
end

-- Is the 9-piece slicing on? Off by default since 0.6.0: the game drew the whole picture in each
-- piece (the exported pieces crop with the SVG viewBox), which stacked several panels in the
-- corners and edges. sUIteDB.styleNine = true turns it back on (to test a fixed client).
function Y.NineOn()
    return type(sUIteDB) == "table" and sUIteDB.styleNine == true
end

-- Nine regions on host from a nine table { file = "...%d.svg", l, t, r, b } (design px).
-- Returns the region list (with a relayout function) or nil (also while Y.NineOn() is false:
-- callers then draw the one whole SVG).
function Y.NineSlice(host, nine, layer, unitFrame)
    if not Y.NineOn() then return nil end
    if type(nine) ~= "table" or type(nine.file) ~= "string" or not host.CreateVectorGraphics then return nil end
    local regions = {}
    for i = 1, 9 do
        local ok, file = pcall(string.format, nine.file, i)
        local vg = ok and Vector(host, file, layer) or nil
        if not vg then
            for _, r in ipairs(regions) do r:Hide() end
            return nil
        end
        regions[i] = vg
    end
    local function layout()
        local u = Y.Unit(unitFrame or host)
        local w, h = host:GetWidth() or 0, host:GetHeight() or 0
        local L, T, R, B = (nine.l or 0) * u, (nine.t or 0) * u, (nine.r or 0) * u, (nine.b or 0) * u
        -- margins never larger than the art (small frames shrink the corners evenly)
        if w > 0 and L + R > w then local f = w / (L + R); L, R = L * f, R * f end
        if h > 0 and T + B > h then local f = h / (T + B); T, B = T * f, B * f end
        local r = regions
        for _, x in ipairs(r) do x:ClearAllPoints() end
        r[1]:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0); r[1]:SetSize(math.max(0.01, L), math.max(0.01, T))
        r[3]:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, 0); r[3]:SetSize(math.max(0.01, R), math.max(0.01, T))
        r[7]:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, 0); r[7]:SetSize(math.max(0.01, L), math.max(0.01, B))
        r[9]:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0); r[9]:SetSize(math.max(0.01, R), math.max(0.01, B))
        r[2]:SetPoint("TOPLEFT", host, "TOPLEFT", L, 0); r[2]:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", -R, -T)
        r[8]:SetPoint("TOPLEFT", host, "BOTTOMLEFT", L, B); r[8]:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R, 0)
        r[4]:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -T); r[4]:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", L, B)
        r[6]:SetPoint("TOPLEFT", host, "TOPRIGHT", -R, -T); r[6]:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, B)
        r[5]:SetPoint("TOPLEFT", host, "TOPLEFT", L, -T); r[5]:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R, B)
    end
    layout()
    regions.layout = layout
    return regions
end

-- The flat look (no kit, or a part the kit doesn't have): solid colour textures.
local FLAT = {
    panel = { bg = { 0.06, 0.07, 0.09, 0.96 }, edge = { 0.24, 0.27, 0.32, 1 } },
    inset = { bg = { 0.03, 0.035, 0.045, 0.65 }, edge = { 0.16, 0.18, 0.22, 1 } },
    titlebar = { bg = { 0.11, 0.13, 0.16, 1 }, line = true },
    button = { bg = { 0.14, 0.16, 0.19, 1 }, edge = { 0.30, 0.34, 0.40, 1 } },
    ["button.hover"] = { bg = { 1, 1, 1, 0.08 }, edgeAccent = true },
    checkbox = { bg = { 0.05, 0.06, 0.07, 1 }, edge = { 0.35, 0.39, 0.45, 1 } },
    ["checkbox.tick"] = { accent = 1, pad = 0.25 },
    ["slider.track"] = { bg = { 0.05, 0.06, 0.07, 1 }, edge = { 0.25, 0.28, 0.33, 1 } },
    ["slider.fill"] = { accent = 0.85 },
    ["slider.knob"] = { bg = { 0.86, 0.89, 0.93, 1 }, edge = { 0, 0, 0, 1 } },
    dropdown = { bg = { 0.10, 0.11, 0.14, 1 }, edge = { 0.30, 0.34, 0.40, 1 } },
    ["dropdown.arrow"] = { glyph = "down" },
    menu = { bg = { 0.06, 0.07, 0.09, 0.97 }, edge = { 0.28, 0.31, 0.36, 1 } },
    ["menu.highlight"] = { accent = 0.30 },
    tab = { bg = { 0.09, 0.10, 0.12, 0.92 }, edge = { 0.20, 0.22, 0.26, 1 } },
    ["tab.selected"] = { bg = { 0.15, 0.17, 0.21, 1 }, edge = { 0.30, 0.34, 0.40, 1 }, line = true },
    ["scrollbar.track"] = { bg = { 0, 0, 0, 0.35 } },
    ["scrollbar.thumb"] = { bg = { 0.45, 0.49, 0.55, 0.9 } },
    editbox = { bg = { 0.03, 0.035, 0.045, 0.92 }, edge = { 0.25, 0.28, 0.33, 1 } },
    slot = { bg = { 0.04, 0.045, 0.055, 0.92 }, edge = { 0.22, 0.25, 0.30, 1 } },
    ["slot.border"] = { edge = { 0.35, 0.39, 0.45, 1 } },
    tooltip = { bg = { 0.05, 0.06, 0.08, 0.94 }, edge = { 0.26, 0.29, 0.34, 1 } },
    row = { bg = { 1, 1, 1, 0.05 } },
    ["row.alt"] = { bg = { 1, 1, 1, 0.09 } },
    close = { bg = { 0.42, 0.10, 0.10, 0.92 }, edge = { 0.62, 0.22, 0.22, 1 }, glyph = "close" },
}
Y.FLAT = FLAT

local function Tex(host, layer, sub, r, g, b, a)
    local t = host:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(r, g, b, a)
    own[t] = true
    return t
end

-- A small glyph drawn with two rotated bars: "down", "up", "left", "right", "close".
function Y.Glyph(host, kind, r, g, b, a, sizeFrac)
    local list = {}
    local holder = CreateFrame("Frame", nil, host)
    own[holder] = true
    holder:SetPoint("CENTER", host, "CENTER", 0, 0)
    holder:SetFrameLevel(host:GetFrameLevel() + 1)
    local function size()
        local w, h = host:GetWidth() or 0, host:GetHeight() or 0
        local s = math.max(4, math.min(w, h) * (sizeFrac or 0.5))
        holder:SetSize(s, s)
        return s
    end
    local s = size()
    local rot = {
        down = { { -0.18, 0.1, -45 }, { 0.18, 0.1, 45 } }, up = { { -0.18, -0.1, 45 }, { 0.18, -0.1, -45 } },
        right = { { -0.1, 0.18, -45 }, { -0.1, -0.18, 45 } }, left = { { 0.1, 0.18, 45 }, { 0.1, -0.18, -45 } },
        close = { { 0, 0, 45 }, { 0, 0, -45 } },
    }
    local spec = rot[kind] or rot.down
    local okRot = true
    for i, sp in ipairs(spec) do
        local t = Tex(holder, "OVERLAY", 7, r, g, b, a or 1)
        local len = kind == "close" and 1.0 or 0.62
        t:SetSize(s * len, math.max(1, s * 0.16))
        t:SetPoint("CENTER", holder, "CENTER", sp[1] * s, sp[2] * s)
        if not (t.SetRotation and pcall(t.SetRotation, t, math.rad(sp[3]))) then okRot = false end
        list[i] = t
    end
    if not okRot then
        for _, t in ipairs(list) do t:Hide() end
        local fs = holder:CreateFontString(nil, "OVERLAY")
        own[fs] = true
        fs:SetFont(DEFAULT_FONT, math.max(8, s), "OUTLINE")
        fs:SetPoint("CENTER")
        fs:SetText(({ down = "v", up = "^", left = "<", right = ">", close = "x" })[kind] or "v")
        fs:SetTextColor(r, g, b, a or 1)
        list[#list + 1] = fs
    end
    if host.HookScript and host.GetObjectType then
        pcall(host.HookScript, host, "OnSizeChanged", function()
            local s2 = size()
            for i, sp in ipairs(spec) do
                local t = list[i]
                if t and t.SetSize and t:GetObjectType() == "Texture" then
                    t:SetSize(s2 * (kind == "close" and 1.0 or 0.62), math.max(1, s2 * 0.16))
                    t:ClearAllPoints()
                    t:SetPoint("CENTER", holder, "CENTER", sp[1] * s2, sp[2] * s2)
                end
            end
        end)
    end
    return holder
end

local function DrawFlat(art, part, kit)
    local spec = FLAT[part] or FLAT.panel
    local regions = {}
    local ar, ag, ab = Y.Color(kit, "accent")
    if spec.bg then
        local t = Tex(art, "BACKGROUND", -8, spec.bg[1], spec.bg[2], spec.bg[3], spec.bg[4])
        t:SetAllPoints(art)
        regions[#regions + 1] = t
    end
    if spec.accent then
        local t = Tex(art, "BACKGROUND", -6, ar, ag, ab, spec.accent)
        local pad = spec.pad
        if pad then
            -- an inner square (the tick): a fixed share of the smaller side
            local function place()
                local w, h = art:GetWidth() or 0, art:GetHeight() or 0
                local p = math.max(1, math.floor(math.min(w, h) * pad + 0.5))
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", art, "TOPLEFT", p, -p)
                t:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -p, p)
            end
            place()
            regions.layout = place
        else
            t:SetAllPoints(art)
        end
        regions[#regions + 1] = t
    end
    local edge = spec.edge
    if spec.edgeAccent then edge = { ar, ag, ab, 0.9 } end
    if edge then
        local function line(p1, p2, horiz)
            local t = Tex(art, "BORDER", 0, edge[1], edge[2], edge[3], edge[4])
            t:SetPoint(p1, art, p1, 0, 0)
            t:SetPoint(p2, art, p2, 0, 0)
            if horiz then t:SetHeight(1) else t:SetWidth(1) end
            regions[#regions + 1] = t
        end
        line("TOPLEFT", "TOPRIGHT", true)
        line("BOTTOMLEFT", "BOTTOMRIGHT", true)
        line("TOPLEFT", "BOTTOMLEFT", false)
        line("TOPRIGHT", "BOTTOMRIGHT", false)
    end
    if spec.line then
        -- an accent line under a title bar / a selected tab
        local t = Tex(art, "BORDER", 1, ar, ag, ab, 0.9)
        t:SetPoint("BOTTOMLEFT", art, "BOTTOMLEFT", 0, 0)
        t:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", 0, 0)
        t:SetHeight(2)
        regions[#regions + 1] = t
    end
    if spec.glyph then
        local tr, tg, tb = Y.Color(kit, spec.glyph == "close" and "text" or "accent")
        local g = Y.Glyph(art, spec.glyph, tr, tg, tb, 1, spec.glyph == "close" and 0.45 or 0.5)
        regions[#regions + 1] = g
    end
    return regions
end

-- Fills `art` with the kit's picture for `part` (nine-slice / one SVG) or the flat look.
local function Draw(art, part, kit)
    local info = artInfo[art]
    if info.kit == kit and info.regions and info.drawn == part then return end
    for _, r in ipairs(info.regions or {}) do pcall(r.Hide, r) end
    info.regions, info.layout = nil, nil
    local p = type(kit) == "table" and type(kit.parts) == "table" and kit.parts[part] or nil
    local layer = info.layer or "BACKGROUND"
    if p then
        if p.nine and Y.STRETCH[part] and Y.NineOn() then
            local regions = Y.NineSlice(art, p.nine, layer)
            if regions then info.regions, info.layout = regions, regions.layout end
        end
        if not info.regions and p.svg then
            local vg = Vector(art, p.svg, layer)
            if vg then
                vg:SetAllPoints(art)
                info.regions = { vg }
            end
        end
    end
    if not info.regions then
        info.regions = DrawFlat(art, part, kit)
        info.layout = info.regions.layout
    end
    info.kit, info.drawn = kit, part
end

local function SetLevel(art, frame, part, opts)
    local lvl
    if opts and opts.level then
        lvl = opts.level
    else
        local ok, base = pcall(frame.GetFrameLevel, frame)
        if not ok or type(base) ~= "number" then
            local host = art:GetParent()
            base = host and host:GetFrameLevel() or 0
        end
        lvl = base + ((opts and opts.levelOffset) or LEVEL[part] or -1)
    end
    if lvl < 0 then lvl = 0 end
    pcall(art.SetFrameLevel, art, lvl)
end

local function IsRegion(o)
    if type(o) ~= "table" or not o.GetObjectType then return false end
    local ok, t = pcall(o.GetObjectType, o)
    return ok and (t == "Texture" or t == "FontString" or t == "Line" or t == "MaskTexture")
end

-- Places art over `frame`. opts.inset: number or { l, t, r, b } (positive shrinks, negative grows);
-- opts.size = { w, h } (centred; or opts.point = { point, rel, relPoint, x, y });
-- opts.anchor = function(art, frame) for custom anchors.
local function Anchor(art, frame, opts)
    art:ClearAllPoints()
    if opts.anchor then
        opts.anchor(art, frame)
        return
    end
    if opts.size then
        art:SetSize(math.max(1, opts.size[1] or 1), math.max(1, opts.size[2] or opts.size[1] or 1))
        local p = opts.point
        if p then
            art:SetPoint(p[1] or "CENTER", p[2] or frame, p[3] or p[1] or "CENTER", p[4] or 0, p[5] or 0)
        else
            art:SetPoint("CENTER", frame, "CENTER", 0, 0)
        end
        return
    end
    local i = opts.inset
    local l, t, r, b = 0, 0, 0, 0
    if type(i) == "number" then l, t, r, b = i, i, i, i
    elseif type(i) == "table" then l, t, r, b = i.l or i[1] or 0, i.t or i[2] or 0, i.r or i[3] or 0, i.b or i[4] or 0 end
    art:SetPoint("TOPLEFT", frame, "TOPLEFT", l, -t)
    art:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -r, b)
end

-- The art of `part` on `frame`, if made.
function Y.Art(frame, part)
    local store = arts[frame]
    return store and store[part] or nil
end

-- Every art made for `frame`: { [part] = art } (a copy; empty when none).
function Y.Arts(frame)
    local out = {}
    for part, a in pairs(arts[frame] or {}) do out[part] = a end
    return out
end

-- Screen rect of a frame or region (left, right, top, bottom in screen pixels), or nil.
local function ScreenRect(o, fallbackScale)
    if type(o) ~= "table" or not o.GetLeft then return nil end
    local ok, l, r, t, b = pcall(function() return o:GetLeft(), o:GetRight(), o:GetTop(), o:GetBottom() end)
    if not ok or type(l) ~= "number" or type(r) ~= "number" or type(t) ~= "number" or type(b) ~= "number" then return nil end
    if r - l <= 0 or t - b <= 0 then return nil end
    local s
    if o.GetEffectiveScale then
        local ok2, v = pcall(o.GetEffectiveScale, o)
        if ok2 and type(v) == "number" and v > 0 then s = v end
    end
    s = s or fallbackScale or 1
    return l * s, r * s, t * s, b * s
end

-- How far `pieces` (border art: NineSlice, corner/edge textures ...) reach outside `frame`:
-- l, t, r, b >= 0 in the frame's units, each at most `cap` (default 48). Hidden pieces and
-- pieces without a rect yet are left out. One panel anchored with these outsets covers the
-- whole room the window's Blizzard frame took.
function Y.Outset(frame, pieces, cap)
    cap = cap or 48
    local es = 1
    if frame and frame.GetEffectiveScale then
        local ok, v = pcall(frame.GetEffectiveScale, frame)
        if ok and type(v) == "number" and v > 0 then es = v end
    end
    local fl, fr, ft, fb = ScreenRect(frame, es)
    if not fl then return 0, 0, 0, 0 end
    local l, t, r, b = 0, 0, 0, 0
    for _, p in ipairs(type(pieces) == "table" and pieces or {}) do
        local shown = true
        if type(p) == "table" and p.IsShown then
            local ok, v = pcall(p.IsShown, p)
            shown = not ok or v ~= false
        end
        if shown and p ~= frame and not own[p] then
            local pl, pr, pt, pb = ScreenRect(p, es)
            if pl then
                l = math.max(l, (fl - pl) / es); r = math.max(r, (pr - fr) / es)
                t = math.max(t, (pt - ft) / es); b = math.max(b, (fb - pb) / es)
            end
        end
    end
    return math.min(l, cap), math.min(t, cap), math.min(r, cap), math.min(b, cap)
end

-- Makes / updates sUIte's art for `part` covering `frame`. kit = nil: the flat look.
-- opts: inset, size, point, anchor, level, levelOffset, layer, parent (host frame), hidden,
--       alpha, scope (released with S.Style.Release(scope); default "own" = never).
function Y.Apply(frame, part, kit, opts)
    if type(frame) ~= "table" or type(part) ~= "string" then return nil end
    opts = opts or {}
    local host = opts.parent
    if not host then
        if IsRegion(frame) then host = frame:GetParent() else host = frame end
    end
    if type(host) ~= "table" or not host.CreateTexture then return nil end
    local store = arts[frame]
    if not store then store = {}; arts[frame] = store end
    local art = store[part]
    if not art then
        art = CreateFrame("Frame", nil, host)
        own[art] = true
        artInfo[art] = { part = part }
        store[part] = art
    end
    local info = artInfo[art]
    info.scope = opts.scope or info.scope or "own"
    info.layer = opts.layer or info.layer
    if art:GetParent() ~= host then pcall(art.SetParent, art, host) end
    pcall(Anchor, art, frame, opts)
    SetLevel(art, frame, part, opts)
    Draw(art, part, kit)
    if not info.sized then
        info.sized = true
        art:HookScript("OnSizeChanged", function(self)
            local inf = artInfo[self]
            if inf and inf.layout then inf.layout() end
        end)
    end
    if info.layout then info.layout() end
    if opts.alpha then art:SetAlpha(opts.alpha) end
    if opts.hidden or not ScopeOn(info.scope) then art:Hide() else art:Show() end
    return art
end

-- Hides every art of a scope and gives the Blizzard regions stripped in that scope their alpha
-- back (the design was turned off). The next Apply / StripBlizzard in the scope turns it on again.
function Y.Release(scope)
    released[scope] = true
    for art, info in pairs(artInfo) do
        if info.scope == scope then pcall(art.Hide, art) end
    end
    for region, s in pairs(stripped) do
        if s.scope == scope then
            stripped[region] = nil
            pcall(region.SetAlpha, region, s.alpha or 1)
        end
    end
end

function Y.Resume(scope)
    released[scope] = nil
end

---------------------------------------------------------------------------
-- Stripping Blizzard art
---------------------------------------------------------------------------
local ICON_WORDS = { "icon", "portrait", "model", "minimap", "emblem", "tabard", "flash" }

local function DebugName(r)
    local n
    if r.GetDebugName then
        local ok, x = pcall(r.GetDebugName, r)
        if ok and type(x) == "string" then n = x end
    end
    if not n and r.GetName then
        local ok, x = pcall(r.GetName, r)
        if ok and type(x) == "string" then n = x end
    end
    return n or ""
end
Y.DebugName = DebugName

-- An icon, portrait or model texture (kept by StripBlizzard).
function Y.IsIcon(r)
    if type(r) ~= "table" then return false end
    local low = DebugName(r):lower()
    -- only the last part of a "Parent.Key" name counts ("CharacterFrame.Inset.Bg" is not an icon)
    local last = low:match("([^%.]+)$") or low
    for _, w in ipairs(ICON_WORDS) do
        if last:find(w, 1, true) then return true end
    end
    for _, get in ipairs({ "GetTextureFilePath", "GetTexture" }) do
        if r[get] then
            local ok, t = pcall(r[get], r)
            if ok and type(t) == "string" then
                local tl = t:lower()
                if tl:find("interface[\\/]icons") or tl:find("portrait") or tl:find("minimap") then return true end
            end
        end
    end
    if r.GetAtlas then
        local ok, a = pcall(r.GetAtlas, r)
        if ok and type(a) == "string" and a:lower():find("icon", 1, true) then return true end
    end
    return false
end

local function HookAlpha(o)
    if alphaHooked[o] or not hooksecurefunc or not o.SetAlpha then return end
    alphaHooked[o] = true
    pcall(hooksecurefunc, o, "SetAlpha", function(self, a)
        if stripped[self] and a ~= 0 then self:SetAlpha(0) end
    end)
end

-- One region or frame to alpha 0 (remembering its alpha; kept at 0 when Blizzard sets it again).
function Y.StripRegion(o, scope)
    if type(o) ~= "table" or not o.SetAlpha or own[o] then return end
    scope = scope or "own"
    if not ScopeOn(scope) then return end
    if not stripped[o] then
        local ok, a = pcall(function() return o:GetAlpha() end)
        stripped[o] = { alpha = ok and a or 1, scope = scope }
    end
    HookAlpha(o)
    pcall(o.SetAlpha, o, 0)
end

function Y.IsStripped(o) return stripped[o] ~= nil end

-- Gives one stripped region its own alpha back.
function Y.Unstrip(o)
    local s = stripped[o]
    if not s then return end
    stripped[o] = nil
    pcall(o.SetAlpha, o, s.alpha or 1)
end

-- Child keys that are always art (whole objects to alpha 0).
local ART_KEYS = { "NineSlice", "Bg", "Background", "BG", "TitleBg", "TopTileStreaks", "PortraitContainer",
    "PortraitFrame", "PortraitButton", "Border", "BorderFrame", "Shadow", "Shadows", "DialogBG", "Backdrop",
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner", "TopEdge", "BottomEdge",
    "LeftEdge", "RightEdge", "Center", "Header", "Divider", "BackgroundTexture", "Edge", "Trim", "Glow" }
local INSET_KEYS = { "Inset", "LeftInset", "RightInset", "BottomInset", "InsetFrame", "Container" }
local NAME_SUFFIX = { "Bg", "TitleBg", "Portrait", "PortraitFrame", "TopTileStreaks", "InsetBg", "BgTop", "BgBottom",
    "Background", "Border", "TopLeftCorner", "TopRightCorner", "BotLeftCorner", "BotRightCorner", "TopBorder",
    "BottomBorder", "LeftBorder", "RightBorder", "Left", "Right", "Middle", "Mid" }
-- Button / slider / tab textures (keys and name suffixes)
local WIDGET_KEYS = { "Left", "Middle", "Right", "Mid", "LeftActive", "MiddleActive", "RightActive", "ActiveLeft",
    "ActiveMiddle", "ActiveRight", "LeftHighlight", "MiddleHighlight", "RightHighlight", "HighlightLeft",
    "HighlightMiddle", "HighlightRight", "LeftDisabled", "MiddleDisabled", "RightDisabled", "LeftSelected",
    "MiddleSelected", "RightSelected", "SelectedLeft", "SelectedMiddle", "SelectedRight", "TopLeft", "TopRight",
    "BottomLeft", "BottomRight", "Top", "Bottom", "FocusLeft", "FocusMid", "FocusMiddle", "FocusRight", "focusLeft",
    "focusMid", "focusRight", "Begin", "End", "Main", "glow", "Arrow", "Highlight", "HighlightTexture",
    "NormalTexture", "PushedTexture", "DisabledTexture", "Thumb" }
local WIDGET_GETTERS = { "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture",
    "GetCheckedTexture", "GetDisabledCheckedTexture", "GetThumbTexture" }
Y.WIDGET_KEYS = WIDGET_KEYS

local function Kept(o, keep)
    if not keep then return false end
    for _, k in ipairs(keep) do if k == o then return true end end
    return false
end

local function StripObj(o, opts, scope)
    if type(o) ~= "table" or not o.SetAlpha or own[o] or Kept(o, opts.keep) then return end
    if IsRegion(o) then
        if o:GetObjectType() == "FontString" or Y.IsIcon(o) then return end
    end
    Y.StripRegion(o, scope)
end

local function DoStrip(frame, opts)
    local scope = opts.scope or "own"
    -- the frame's own textures
    if frame.GetRegions and opts.regions ~= false then
        for _, r in ipairs({ frame:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "Texture" then StripObj(r, opts, scope) end
        end
    end
    for _, k in ipairs(ART_KEYS) do
        local o = frame[k]
        if type(o) == "table" and o ~= frame and not (o.GetObjectType and o:GetObjectType() == "FontString") then
            -- (a "Border"/"Header" that is a real control frame with buttons is not art)
            if IsRegion(o) or not (o.GetObjectType and (o:GetObjectType() == "Button" or o:GetObjectType() == "CheckButton")) then
                StripObj(o, opts, scope)
            end
        end
    end
    for _, k in ipairs(INSET_KEYS) do
        local inset = frame[k]
        if type(inset) == "table" and inset.GetRegions and not own[inset] then
            for _, ak in ipairs({ "Bg", "NineSlice", "Background", "BG" }) do StripObj(inset[ak], opts, scope) end
            for _, r in ipairs({ inset:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" then StripObj(r, opts, scope) end
            end
        end
    end
    local name = frame.GetName and frame:GetName()
    if name then
        for _, s in ipairs(NAME_SUFFIX) do
            local o = _G[name .. s]
            if type(o) == "table" and o ~= frame then
                if IsRegion(o) or not (o.GetObjectType and (o:GetObjectType() == "Button" or o:GetObjectType() == "CheckButton")) then
                    StripObj(o, opts, scope)
                end
            end
        end
    end
    if opts.widget then
        for _, k in ipairs(WIDGET_KEYS) do
            local o = frame[k]
            if type(o) == "table" and IsRegion(o) then StripObj(o, opts, scope) end
            if name then
                local g = _G[name .. k]
                if type(g) == "table" and IsRegion(g) then StripObj(g, opts, scope) end
            end
        end
        for _, get in ipairs(WIDGET_GETTERS) do
            if frame[get] then
                local ok, t = pcall(frame[get], frame)
                if ok and type(t) == "table" then StripObj(t, opts, scope) end
            end
        end
    end
end

-- Blizzard art of `frame` to alpha 0 (again on every OnShow). opts: keep = { region, ... },
-- widget = true (also button/slider/tab textures), regions = false (not the frame's own textures),
-- scope (see Release).
function Y.StripBlizzard(frame, opts)
    if type(frame) ~= "table" or not frame.GetObjectType or own[frame] then return end
    opts = opts or {}
    if not ScopeOn(opts.scope or "own") then return end
    stripOpts[frame] = opts
    pcall(DoStrip, frame, opts)
    if not showHooked[frame] and frame.HookScript and not IsRegion(frame) then
        showHooked[frame] = true
        pcall(frame.HookScript, frame, "OnShow", function(self)
            local o = stripOpts[self]
            if o and ScopeOn(o.scope or "own") then pcall(DoStrip, self, o) end
        end)
    end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local function Text(widget)
    if widget.GetFontString then
        local ok, fs = pcall(widget.GetFontString, widget)
        if ok and fs then return fs end
    end
    if type(widget.Text) == "table" and widget.Text.SetTextColor then return widget.Text end
    if type(widget.text) == "table" and widget.text.SetTextColor then return widget.text end
    local name = widget.GetName and widget:GetName()
    if name and type(_G[name .. "Text"]) == "table" and _G[name .. "Text"].SetTextColor then return _G[name .. "Text"] end
    return nil
end
Y.TextOf = Text

local function Size(f)
    local ok, w, h = pcall(function() return f:GetWidth(), f:GetHeight() end)
    if not ok then return 0, 0 end
    return w or 0, h or 0
end

-- Hover / press / disabled feedback on a skinned control (installed once).
local function Feedback(w, bgPart, hoverPart)
    if hooked[w] then return end
    hooked[w] = true
    local function art(part) return part and Y.Art(w, part) or nil end
    local function on(self) local s = skinned[self]; return s and ScopeOn(s.scope) end
    pcall(w.HookScript, w, "OnEnter", function(self)
        local h = art(hoverPart)
        if h and on(self) and (not self.IsEnabled or self:IsEnabled()) then h:Show() end
    end)
    pcall(w.HookScript, w, "OnLeave", function()
        local h = art(hoverPart)
        if h then h:Hide() end
    end)
    pcall(w.HookScript, w, "OnMouseDown", function(self)
        local b = art(bgPart)
        if b and on(self) then b:SetAlpha(0.72) end
    end)
    pcall(w.HookScript, w, "OnMouseUp", function()
        local b = art(bgPart)
        if b then b:SetAlpha(1) end
    end)
    local function enabled(self)
        local b = art(bgPart)
        local ok, en = pcall(self.IsEnabled, self)
        if b then b:SetAlpha((not ok or en) and 1 or 0.45) end
        local s = skinned[self]
        local fs = Text(self)
        if fs and s then pcall(fs.SetTextColor, fs, Y.Color(s.kit, (not ok or en) and "text" or "muted")) end
    end
    pcall(w.HookScript, w, "OnEnable", enabled)
    pcall(w.HookScript, w, "OnDisable", enabled)
end

local function Mark(w, kind, kit, opts)
    skinned[w] = { kind = kind, kit = kit, scope = opts and opts.scope or "own" }
end

-- A push button: kit `button` (+ `button.hover` on mouse-over), kit text colour and font.
function Y.SkinButton(b, kit, opts)
    if type(b) ~= "table" or not b.GetObjectType then return end
    opts = opts or {}
    Mark(b, "button", kit, opts)
    Y.StripBlizzard(b, { widget = true, scope = opts.scope, keep = opts.keep })
    Y.Apply(b, "button", kit, { scope = opts.scope, inset = opts.inset })
    Y.Apply(b, "button.hover", kit, { scope = opts.scope, inset = opts.inset, hidden = true })
    local fs = Text(b)
    if fs then
        local en = true
        if b.IsEnabled then local ok, e = pcall(b.IsEnabled, b); en = not ok or e end
        Y.StyleText(fs, kit, en and "text" or "muted")
    end
    Feedback(b, "button", "button.hover")
end

-- The close button of a window: kit `close` (flat: a dark red square with a cross).
function Y.SkinClose(b, kit, opts)
    if type(b) ~= "table" or not b.GetObjectType then return end
    opts = opts or {}
    Mark(b, "close", kit, opts)
    Y.StripBlizzard(b, { widget = true, scope = opts.scope })
    local w, h = Size(b)
    local s = math.max(10, math.min(w > 0 and w or 20, h > 0 and h or 20) * 0.72)
    Y.Apply(b, "close", kit, { scope = opts.scope, size = { s, s } })
    Y.Apply(b, "button.hover", kit, { scope = opts.scope, size = { s, s }, hidden = true, levelOffset = 0 })
    Feedback(b, "close", "button.hover")
end

-- Small arrow buttons (scroll bar steppers, slider steppers).
function Y.SkinArrow(b, kit, dir, opts)
    if type(b) ~= "table" or not b.GetObjectType then return end
    opts = opts or {}
    Mark(b, "arrow", kit, opts)
    Y.StripBlizzard(b, { widget = true, scope = opts.scope })
    Y.Apply(b, "button", kit, { scope = opts.scope, inset = 1 })
    Y.Apply(b, "button.hover", kit, { scope = opts.scope, inset = 1, hidden = true })
    local a = Y.Art(b, "button")
    if a and not artInfo[a].glyph then
        local r, g, bb = Y.Color(kit, "text")
        artInfo[a].glyph = Y.Glyph(a, dir or "down", r, g, bb, 1, 0.5)
    end
    Feedback(b, "button", "button.hover")
end

---------------------------------------------------------------------------
-- Slot icons (action / bag / micro buttons)
---------------------------------------------------------------------------
-- Default icon inset (share of each side) when the kit's slot part has no exported `inner`.
Y.SLOT_INSET = 0.1
Y.SLOT_INSET_FLAT = 0.07

-- The inner rectangle of the kit's slot part as fractions of the part box (l, t, r, b), and
-- whether it came from the export.
local function SlotInner(kit)
    local p = type(kit) == "table" and type(kit.parts) == "table" and kit.parts.slot or nil
    local inner = p and p.inner
    local pw, ph = p and tonumber(p.w), p and tonumber(p.h)
    if type(inner) == "table" and pw and ph and pw > 0 and ph > 0 then
        local x, y, w, h = tonumber(inner.x), tonumber(inner.y), tonumber(inner.w), tonumber(inner.h)
        if x and y and w and h and x >= -0.5 and y >= -0.5 and w > 0 and h > 0
            and x + w <= pw + 0.5 and y + h <= ph + 0.5 then
            local l, t = math.max(0, x / pw), math.max(0, y / ph)
            local r, b = math.max(0, (pw - x - w) / pw), math.max(0, (ph - y - h) / ph)
            -- (an icon area under a fifth of the slot is not a real one)
            if 1 - l - r >= 0.2 and 1 - t - b >= 0.2 then return l, t, r, b, true end
        end
    end
    local d = p and Y.SLOT_INSET or Y.SLOT_INSET_FLAT
    return d, d, d, d, false
end

-- Icon insets inside a w x h slot button: l, t, r, b (positive = inward, in the units of w and
-- h; w, h default to 1, giving shares of the size), plus true when they come from the kit's
-- exported `inner` rectangle (else the default inset).
function Y.SlotIconRect(kit, w, h)
    w, h = tonumber(w) or 1, tonumber(h) or 1
    local l, t, r, b, exported = SlotInner(kit)
    return l * w, t * h, r * w, b * h, exported
end

-- The mask picture of the kit's slot part (export 2.4.0), or nil.
function Y.SlotMask(kit)
    local p = type(kit) == "table" and type(kit.parts) == "table" and kit.parts.slot or nil
    return p and type(p.mask) == "string" and p.mask or nil
end

local slotIcons = setmetatable({}, weak)   -- icon -> { button, kit, mask, opts }

local function PlaceIcon(icon, st)
    local button = st.button
    local w, h = Size(button)
    if w <= 0 or h <= 0 then return end
    local l, t, r, b = Y.SlotIconRect(st.kit, w, h)
    pcall(function()
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", button, "TOPLEFT", l, -t)
        icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -r, b)
    end)
end

-- Puts a slot button's icon inside the kit slot's inner rectangle (scaled, cropped with
-- SetTexCoord 0.08-0.92 unless opts.texCoord == false) and masks it with the slot's exported
-- mask when there is one (the mask covers the whole button, like the slot shape). Follows the
-- button's size. Returns the MaskTexture or nil. Cosmetic only (textures of the button).
function Y.PlaceSlotIcon(icon, button, kit, opts)
    if type(icon) ~= "table" or not icon.SetPoint or type(button) ~= "table" then return nil end
    opts = opts or {}
    local st = slotIcons[icon]
    if not st then st = {}; slotIcons[icon] = st end
    st.button, st.kit, st.opts = button, kit, opts
    PlaceIcon(icon, st)
    if opts.texCoord ~= false and icon.SetTexCoord then pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92) end
    local path = Y.SlotMask(kit)
    if path and not st.mask and button.CreateMaskTexture and icon.AddMaskTexture then
        local ok, m = pcall(button.CreateMaskTexture, button)
        if ok and m then
            own[m] = true
            st.mask = m
        end
    end
    if st.mask then
        local m = st.mask
        if path then
            local ok = pcall(m.SetTexture, m, path, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            if ok then
                pcall(m.ClearAllPoints, m)
                pcall(m.SetAllPoints, m, button)
                if not st.masked then st.masked = pcall(icon.AddMaskTexture, icon, m) end
            end
        elseif st.masked then
            pcall(icon.RemoveMaskTexture, icon, m)
            st.masked = false
        end
    end
    if not st.sizeHooked and button.HookScript then
        st.sizeHooked = true
        pcall(button.HookScript, button, "OnSizeChanged", function()
            local s = slotIcons[icon]
            if s and s.button == button then PlaceIcon(icon, s) end
        end)
    end
    return st.masked and st.mask or nil
end

-- An item / spell / bag button: kit `slot` behind the icon and `slot.border` (when the kit has
-- one) as an outline under the icon too, so it never covers it. The icon, count and cooldown stay.
function Y.SkinSlot(b, kit, opts)
    if type(b) ~= "table" or not b.GetObjectType then return end
    opts = opts or {}
    Mark(b, "slot", kit, opts)
    local keep = {}
    for _, k in ipairs({ "icon", "Icon", "IconTexture", "IconBorder", "IconOverlay", "searchOverlay", "Count" }) do
        if type(b[k]) == "table" then keep[#keep + 1] = b[k] end
    end
    local name = b.GetName and b:GetName()
    if name then
        for _, s in ipairs({ "IconTexture", "Icon", "IconQuestTexture", "Count" }) do
            if type(_G[name .. s]) == "table" then keep[#keep + 1] = _G[name .. s] end
        end
    end
    Y.StripBlizzard(b, { widget = true, scope = opts.scope, keep = keep, regions = false })
    Y.Apply(b, "slot", kit, { scope = opts.scope, levelOffset = -2 })
    if type(kit) == "table" and kit.parts and kit.parts["slot.border"] then
        Y.Apply(b, "slot.border", kit, { scope = opts.scope, levelOffset = -1 })
    end
    if not hooked[b] then
        hooked[b] = true
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        own[hl] = true
        hl:SetAllPoints(b)
        hl:SetColorTexture(1, 1, 1, 0.12)
    end
end

-- Is a check button ticked?
local function Checked(cb)
    if cb.GetChecked then
        local ok, c = pcall(cb.GetChecked, cb)
        if ok then return c == true or c == 1 end
    end
    return false
end

-- A checkbox: kit `checkbox` (the empty box) and `checkbox.tick` shown while it is checked.
function Y.SkinCheckButton(cb, kit, opts)
    if type(cb) ~= "table" or not cb.GetObjectType then return end
    opts = opts or {}
    Mark(cb, "check", kit, opts)
    Y.StripBlizzard(cb, { widget = true, scope = opts.scope })
    local w, h = Size(cb)
    local side = math.min(w > 0 and w or 24, h > 0 and h or 24)
    local box = math.max(8, math.floor(side * 0.74 + 0.5))
    Y.Apply(cb, "checkbox", kit, { scope = opts.scope, size = { box, box } })
    local tw, th = box, box
    local p = type(kit) == "table" and kit.parts or nil
    if p and p["checkbox.tick"] and p.checkbox and p.checkbox.w and p["checkbox.tick"].w then
        tw = box * math.min(1.6, p["checkbox.tick"].w / math.max(1, p.checkbox.w))
        th = box * math.min(1.6, (p["checkbox.tick"].h or p["checkbox.tick"].w) / math.max(1, p.checkbox.h or p.checkbox.w))
    end
    Y.Apply(cb, "checkbox.tick", kit, { scope = opts.scope, size = { tw, th }, hidden = not Checked(cb) })
    local fs = Text(cb)
    if fs then Y.StyleText(fs, kit, "text") end
    if not hooked[cb] then
        hooked[cb] = true
        local function update(self)
            local t = Y.Art(self, "checkbox.tick")
            local s = skinned[self]
            if t then t:SetShown(Checked(self) and s ~= nil and ScopeOn(s.scope)) end
        end
        if hooksecurefunc then pcall(hooksecurefunc, cb, "SetChecked", update) end
        pcall(cb.HookScript, cb, "OnClick", update)
        pcall(cb.HookScript, cb, "OnShow", update)
        pcall(cb.HookScript, cb, "OnEnable", function(self)
            local b = Y.Art(self, "checkbox"); if b then b:SetAlpha(1) end
        end)
        pcall(cb.HookScript, cb, "OnDisable", function(self)
            local b = Y.Art(self, "checkbox"); if b then b:SetAlpha(0.45) end
        end)
    end
end

-- The real Slider inside a widget (MinimalSliderWithSteppers keeps it in .Slider).
local function InnerSlider(w)
    if w.GetObjectType and w:GetObjectType() == "Slider" then return w end
    if type(w.Slider) == "table" and w.Slider.GetObjectType and w.Slider:GetObjectType() == "Slider" then return w.Slider end
    return nil
end

-- A slider: kit `slider.track` (a groove through the middle), `slider.fill` up to the knob and
-- `slider.knob`, which follows the invisible Blizzard slider (its thumb, or its value).
function Y.SkinSlider(widget, kit, opts)
    if type(widget) ~= "table" or not widget.GetObjectType then return end
    opts = opts or {}
    local s = InnerSlider(widget)
    if not s then return end
    Mark(widget, "slider", kit, opts)
    if s ~= widget then Mark(s, "slider", kit, opts) end
    Y.StripBlizzard(s, { widget = true, scope = opts.scope })
    if s ~= widget then
        Y.StripBlizzard(widget, { scope = opts.scope })
        if type(widget.Back) == "table" then Y.SkinArrow(widget.Back, kit, "left", opts) end
        if type(widget.Forward) == "table" then Y.SkinArrow(widget.Forward, kit, "right", opts) end
        for _, k in ipairs({ "LeftText", "RightText", "TopText", "MinText", "MaxText" }) do
            if type(widget[k]) == "table" then Y.StyleText(widget[k], kit, "muted") end
        end
    end
    local name = s.GetName and s:GetName()
    for _, k in ipairs({ "Text", "Low", "High" }) do
        local fs = s[k] or (name and _G[name .. k])
        if type(fs) == "table" and fs.SetTextColor then Y.StyleText(fs, kit, k == "Text" and "text" or "muted") end
    end
    local vertical = false
    if s.GetOrientation then
        local ok, o = pcall(s.GetOrientation, s)
        vertical = ok and o == "VERTICAL"
    end
    local p = type(kit) == "table" and kit.parts or {}
    local u = Y.Unit(s)
    local _, sh = Size(s)
    local sw = select(1, Size(s))
    local thick = (p["slider.track"] and (vertical and p["slider.track"].w or p["slider.track"].h) or 6) * u
    local cross = vertical and sw or sh
    if cross and cross > 0 then thick = math.min(thick, cross) end
    thick = math.max(2, thick)
    local track = Y.Apply(s, "slider.track", kit, { scope = opts.scope, anchor = function(art, f)
        if vertical then
            art:SetPoint("TOP", f, "TOP", 0, 0); art:SetPoint("BOTTOM", f, "BOTTOM", 0, 0); art:SetWidth(thick)
        else
            art:SetPoint("LEFT", f, "LEFT", 0, 0); art:SetPoint("RIGHT", f, "RIGHT", 0, 0); art:SetHeight(thick)
        end
    end })
    local thumb
    if s.GetThumbTexture then
        local ok, t = pcall(s.GetThumbTexture, s)
        if ok and type(t) == "table" then thumb = t end
    end
    local kw = (p["slider.knob"] and p["slider.knob"].w or 12) * u
    local kh = (p["slider.knob"] and (p["slider.knob"].h or p["slider.knob"].w) or 16) * u
    -- the knob stays inside the slider's rect (no art sticking out of the control)
    if cross and cross > 0 and kh > cross then kw, kh = kw * cross / kh, cross end
    local along = vertical and sh or sw
    if along and along > 0 and kw > along * 0.25 then kh, kw = kh * along * 0.25 / kw, along * 0.25 end
    -- the knob and fill follow the thumb texture (moved by the game) or, without one, the value
    local function frac()
        local ok, v = pcall(s.GetValue, s)
        local ok2, lo, hi = pcall(s.GetMinMaxValues, s)
        if not ok or not ok2 or type(v) ~= "number" or type(lo) ~= "number" or type(hi) ~= "number" or hi <= lo then return 0 end
        local f = (v - lo) / (hi - lo)
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        return f
    end
    local fill = Y.Apply(s, "slider.fill", kit, { scope = opts.scope, anchor = function(art, f)
        if vertical then
            art:SetPoint("BOTTOM", track, "BOTTOM", 0, 0); art:SetWidth(thick)
            if thumb then art:SetPoint("TOP", thumb, "CENTER", 0, 0) else art:SetHeight(1) end
        else
            art:SetPoint("LEFT", track, "LEFT", 0, 0); art:SetHeight(thick)
            if thumb then art:SetPoint("RIGHT", thumb, "CENTER", 0, 0) else art:SetWidth(1) end
        end
    end })
    local knob = Y.Apply(s, "slider.knob", kit, { scope = opts.scope, size = { vertical and kh or kw, vertical and kw or kh },
        point = thumb and { "CENTER", thumb, "CENTER", 0, 0 } or { "CENTER", s, vertical and "BOTTOM" or "LEFT", 0, 0 } })
    if not hooked[s] then
        hooked[s] = true
        local function update(self)
            local sk = skinned[self]
            if not sk or not ScopeOn(sk.scope) then return end
            local f = frac()
            local fa, ka = Y.Art(self, "slider.fill"), Y.Art(self, "slider.knob")
            if fa then fa:SetShown(f > 0.001) end
            if not thumb and ka and fa then
                local w, h = Size(self)
                ka:ClearAllPoints()
                -- (the knob's centre runs from half a knob in to half a knob before the end)
                local half = math.min(kw / 2, (vertical and h or w) / 2)
                if vertical then
                    ka:SetPoint("CENTER", self, "BOTTOM", 0, half + f * math.max(0, h - 2 * half))
                    fa:SetHeight(math.max(1, f * h))
                else
                    ka:SetPoint("CENTER", self, "LEFT", half + f * math.max(0, w - 2 * half), 0)
                    fa:SetWidth(math.max(1, f * w))
                end
            end
        end
        pcall(s.HookScript, s, "OnValueChanged", update)
        pcall(s.HookScript, s, "OnSizeChanged", update)
        pcall(s.HookScript, s, "OnShow", update)
        if hooksecurefunc then pcall(hooksecurefunc, s, "SetMinMaxValues", update) end
        pcall(s.HookScript, s, "OnEnable", function(self)
            for _, part in ipairs({ "slider.track", "slider.fill", "slider.knob" }) do
                local a = Y.Art(self, part); if a then a:SetAlpha(1) end
            end
        end)
        pcall(s.HookScript, s, "OnDisable", function(self)
            for _, part in ipairs({ "slider.track", "slider.fill", "slider.knob" }) do
                local a = Y.Art(self, part); if a then a:SetAlpha(0.45) end
            end
        end)
        update(s)
    end
    return track, fill, knob
end

-- Is a tab the selected one? (modern TabSystem / PanelTabButton / chat tabs / old PanelTemplates)
function Y.TabSelected(tab)
    if type(tab) ~= "table" then return false end
    if tab.IsSelected then
        local ok, v = pcall(tab.IsSelected, tab)
        if ok and type(v) == "boolean" then return v end
    end
    if type(tab.isSelected) == "boolean" then return tab.isSelected end
    local name = tab.GetName and tab:GetName()
    for _, k in ipairs({ "LeftActive", "ActiveLeft", "LeftSelected", "SelectedLeft", "LeftDisabled" }) do
        local t = tab[k] or (name and _G[name .. k])
        if type(t) == "table" and t.IsShown then
            local ok, v = pcall(t.IsShown, t)
            if ok then return v == true end
        end
    end
    if tab.IsEnabled then
        local ok, v = pcall(tab.IsEnabled, tab)
        if ok then return not v end
    end
    return false
end

local tabsHooked = false
local function UpdateTab(tab)
    local s = skinned[tab]
    if not s or s.kind ~= "tab" then return end
    local on = ScopeOn(s.scope)
    local sel = Y.TabSelected(tab)
    local a, b = Y.Art(tab, "tab"), Y.Art(tab, "tab.selected")
    if a then a:SetShown(on and not sel) end
    if b then b:SetShown(on and sel) end
    local fs = Text(tab)
    if fs and on then pcall(fs.SetTextColor, fs, Y.Color(s.kit, sel and "text" or "muted")) end
end
Y.UpdateTab = UpdateTab

-- A tab: kit `tab`, or `tab.selected` while it is the selected one.
function Y.SkinTab(tab, kit, opts)
    if type(tab) ~= "table" or not tab.GetObjectType then return end
    opts = opts or {}
    Mark(tab, "tab", kit, opts)
    Y.StripBlizzard(tab, { widget = true, scope = opts.scope, keep = opts.keep })
    Y.Apply(tab, "tab", kit, { scope = opts.scope, inset = opts.inset or { 2, 2, 2, 0 } })
    Y.Apply(tab, "tab.selected", kit, { scope = opts.scope, inset = opts.inset or { 2, 0, 2, 0 }, hidden = true })
    local fs = Text(tab)
    if fs then Y.StyleText(fs, kit, nil) end
    if not hooked[tab] then
        hooked[tab] = true
        for _, sc in ipairs({ "OnShow", "OnClick", "OnEnable", "OnDisable" }) do
            pcall(tab.HookScript, tab, sc, function(self) UpdateTab(self) end)
        end
        if hooksecurefunc and tab.SetTabSelected then pcall(hooksecurefunc, tab, "SetTabSelected", UpdateTab) end
    end
    if not tabsHooked and hooksecurefunc then
        tabsHooked = true
        for _, fn in ipairs({ "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab" }) do
            if type(_G[fn]) == "function" then pcall(hooksecurefunc, fn, function(t) if skinned[t] then UpdateTab(t) end end) end
        end
        if type(_G.PanelTemplates_UpdateTabs) == "function" then
            pcall(hooksecurefunc, "PanelTemplates_UpdateTabs", function(frame)
                local n = type(frame) == "table" and tonumber(frame.numTabs) or 0
                local name = frame and frame.GetName and frame:GetName()
                for i = 1, n do
                    local t = (type(frame.Tabs) == "table" and frame.Tabs[i]) or (name and _G[name .. "Tab" .. i])
                    if t and skinned[t] then UpdateTab(t) end
                end
            end)
        end
    end
    UpdateTab(tab)
end

-- Modern dropdown button (WowStyle1DropdownTemplate / DropdownButton)?
function Y.IsModernDropdown(w)
    -- (mixin methods are copied into the frame table: rawget skips the widget API)
    if type(w) ~= "table" then return false end
    return (type(rawget(w, "SetupMenu")) == "function" or type(rawget(w, "OpenMenu")) == "function"
        or type(rawget(w, "IsMenuOpen")) == "function")
        and (rawget(w, "Arrow") ~= nil or rawget(w, "Text") ~= nil or rawget(w, "Background") ~= nil)
end

-- Old UIDropDownMenu frame?
function Y.IsOldDropdown(w)
    local name = type(w) == "table" and w.GetName and w:GetName()
    if not name then return type(w) == "table" and type(w.Button) == "table" and type(w.Text) == "table" and type(w.Middle) == "table" end
    return type(_G[name .. "Button"]) == "table" and type(_G[name .. "Text"]) == "table"
        and (type(_G[name .. "Middle"]) == "table" or type(w.Middle) == "table")
end

-- A dropdown (closed): kit `dropdown` + `dropdown.arrow` (flat: a chevron) and the kit font.
function Y.SkinDropdown(dd, kit, opts)
    if type(dd) ~= "table" or not dd.GetObjectType then return end
    opts = opts or {}
    Mark(dd, "dropdown", kit, opts)
    local name = dd.GetName and dd:GetName()
    local box, arrowHost
    if Y.IsModernDropdown(dd) then
        Y.StripBlizzard(dd, { widget = true, scope = opts.scope })
        box = { 0, 0, 0, 0 }
        arrowHost = dd
    else
        -- UIDropDownMenu: the visible box lies inside the frame (its art has 16 px of padding)
        Y.StripBlizzard(dd, { widget = true, scope = opts.scope })
        local btn = dd.Button or (name and _G[name .. "Button"])
        if type(btn) == "table" then
            Y.StripBlizzard(btn, { widget = true, scope = opts.scope })
            Mark(btn, "dropdown.button", kit, opts)
            arrowHost = btn
        end
        box = { 16, 3, 16, 5 }
    end
    Y.Apply(dd, "dropdown", kit, { scope = opts.scope, inset = box })
    Y.Apply(dd, "button.hover", kit, { scope = opts.scope, inset = box, hidden = true })
    local _, h = Size(dd)
    local hh = math.max(10, (h > 0 and h or 24) - box[2] - box[4])
    local as = math.floor(hh * 0.6 + 0.5)
    Y.Apply(dd, "dropdown.arrow", kit, { scope = opts.scope, size = { as, as },
        point = { "RIGHT", dd, "RIGHT", -(box[3] + hh * 0.2), (box[4] - box[2]) / 2 } })
    local fs = dd.Text or (name and _G[name .. "Text"])
    if type(fs) == "table" and fs.SetTextColor then Y.StyleText(fs, kit, "text") end
    Feedback(dd, "dropdown", "button.hover")
    if arrowHost and arrowHost ~= dd and not hooked[arrowHost] then
        hooked[arrowHost] = true
        pcall(arrowHost.HookScript, arrowHost, "OnEnter", function()
            local h2 = Y.Art(dd, "button.hover"); local s = skinned[dd]
            if h2 and s and ScopeOn(s.scope) then h2:Show() end
        end)
        pcall(arrowHost.HookScript, arrowHost, "OnLeave", function()
            local h2 = Y.Art(dd, "button.hover"); if h2 then h2:Hide() end
        end)
    end
end

-- A text input: kit `editbox`. InputBoxTemplate's art reaches 5 px left of the box.
function Y.SkinEditBox(eb, kit, opts)
    if type(eb) ~= "table" or not eb.GetObjectType then return end
    opts = opts or {}
    Mark(eb, "editbox", kit, opts)
    local name = eb.GetName and eb:GetName()
    local hasLeft = type(eb.Left) == "table" or (name and type(_G[name .. "Left"]) == "table")
    Y.StripBlizzard(eb, { widget = true, scope = opts.scope, keep = opts.keep })
    Y.Apply(eb, "editbox", kit, { scope = opts.scope, inset = opts.inset or (hasLeft and { -5, 0, 0, 0 } or 0) })
    if eb.SetTextColor then pcall(eb.SetTextColor, eb, Y.Color(kit, "text")) end
    local path = Y.FontPath(kit)
    if path and eb.GetFont then
        pcall(function()
            local _, size, flags = eb:GetFont()
            eb:SetFont(path, size or 12, flags or "")
        end)
    end
end

-- A scroll bar: modern (MinimalScrollBar / WowTrimScrollBar: Track, Thumb, Back, Forward) or old
-- (UIPanelScrollBarTemplate: a Slider with ScrollUpButton / ScrollDownButton and a thumb texture).
function Y.SkinScrollBar(sb, kit, opts)
    if type(sb) ~= "table" or not sb.GetObjectType then return end
    opts = opts or {}
    Mark(sb, "scrollbar", kit, opts)
    local name = sb.GetName and sb:GetName()
    local track = type(sb.Track) == "table" and sb.Track or nil
    if track then
        Y.StripBlizzard(sb, { widget = true, scope = opts.scope })
        Y.StripBlizzard(track, { widget = true, scope = opts.scope })
        if type(sb.Background) == "table" then Y.StripRegion(sb.Background, opts.scope or "own") end
        local thumb = (type(track.Thumb) == "table" and track.Thumb) or (type(sb.Thumb) == "table" and sb.Thumb) or nil
        Y.Apply(track, "scrollbar.track", kit, { scope = opts.scope })
        if thumb then
            Y.StripBlizzard(thumb, { widget = true, scope = opts.scope })
            Y.Apply(thumb, "scrollbar.thumb", kit, { scope = opts.scope, inset = { 1, 0, 1, 0 }, levelOffset = 0 })
        end
        local back = sb.Back or sb.ScrollUpButton
        local fwd = sb.Forward or sb.ScrollDownButton
        if type(back) == "table" then Y.SkinArrow(back, kit, "up", opts) end
        if type(fwd) == "table" then Y.SkinArrow(fwd, kit, "down", opts) end
        return
    end
    -- old scroll bar (a Slider)
    Y.StripBlizzard(sb, { widget = true, scope = opts.scope })
    local up = sb.ScrollUpButton or (name and _G[name .. "ScrollUpButton"])
    local down = sb.ScrollDownButton or (name and _G[name .. "ScrollDownButton"])
    Y.Apply(sb, "scrollbar.track", kit, { scope = opts.scope, inset = { 2, 0, 2, 0 } })
    if sb.GetThumbTexture then
        local ok, t = pcall(sb.GetThumbTexture, sb)
        if ok and type(t) == "table" then
            Y.StripRegion(t, opts.scope or "own")
            Y.Apply(t, "scrollbar.thumb", kit, { scope = opts.scope, parent = sb, inset = { 3, 2, 3, 2 }, levelOffset = 1 })
        end
    end
    if type(up) == "table" then Y.SkinArrow(up, kit, "up", opts) end
    if type(down) == "table" then Y.SkinArrow(down, kit, "down", opts) end
    -- the scroll frame's own groove art (UIPanelScrollFrameTemplate)
    local sf = sb.GetParent and sb:GetParent()
    if type(sf) == "table" then
        local sfn = sf.GetName and sf:GetName()
        for _, k in ipairs({ "ScrollBarTop", "ScrollBarBottom", "ScrollBarMiddle", "Top", "Bottom", "Middle" }) do
            local o = sf[k] or (sfn and _G[sfn .. k])
            if type(o) == "table" and IsRegion(o) then Y.StripRegion(o, opts.scope or "own") end
        end
    end
end

-- Re-applies a widget's skin with another kit (design switched).
function Y.Reskin(w, kit, opts)
    local s = skinned[w]
    if not s then return end
    local fn = ({ button = Y.SkinButton, close = Y.SkinClose, slot = Y.SkinSlot, check = Y.SkinCheckButton,
        slider = Y.SkinSlider, tab = Y.SkinTab, dropdown = Y.SkinDropdown, editbox = Y.SkinEditBox,
        scrollbar = Y.SkinScrollBar })[s.kind]
    if fn then fn(w, kit, opts or { scope = s.scope }) end
end
