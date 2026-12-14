-- sUIte: turns a layout or design table into frames.
--
-- Coordinates are design pixels on the design's page (design.width x design.height,
-- 1920x1080 by default) with (0,0) in the top-left corner and y growing downwards,
-- exactly like the designer's canvas. Parent x/y are relative to the page (its
-- root frame, S.RootFor); layer x/y are relative to their parent. Bar slices
-- (format 2) are relative to the parent too. A parent with offscreen = true lies
-- outside the page: it is hidden until opened and then shown centred.

local S = sUIte
local R = {}
S.Render = R

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8X8"

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
-- "#RRGGBB", "#RRGGBBAA" or {r, g, b, a} (0-1) -> r, g, b, a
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
R.ParseColor = ParseColor

-- "svg/hp.svg" inside folder "sUIte_MyUI" -> "Interface\AddOns\sUIte_MyUI\svg\hp.svg"
local function AssetPath(layout, file)
    if file:find("^[Ii]nterface[\\/]") or file:find("^[Ff]onts[\\/]") then
        return (file:gsub("/", "\\"))
    end
    return "Interface\\AddOns\\" .. layout.folder .. "\\" .. file:gsub("/", "\\")
end
R.AssetPath = AssetPath

local function MakeVector(host, layout, file, drawLayer)
    if type(file) ~= "string" or file == "" then return nil end
    if not host.CreateVectorGraphics then
        S.Warn("novg", "This game client can't draw SVG files. Shapes will be shown as plain boxes.")
        return nil
    end
    local vg = host:CreateVectorGraphics(nil, drawLayer or "ARTWORK")
    local ok, loaded = pcall(vg.SetSVG, vg, AssetPath(layout, file))
    if not ok or loaded == false then
        vg:Hide()
        S.Warn("svg:" .. layout.folder .. file, "Could not load " .. file .. " from " .. layout.folder
            .. ". If you just exported it, restart the game (a /reload is not enough for new files).")
        return nil
    end
    return vg
end
R.MakeVector = MakeVector

local function MakeBox(host, color, drawLayer)
    local t = host:CreateTexture(nil, drawLayer or "ARTWORK")
    t:SetColorTexture(ParseColor(color, 0.14, 0.17, 0.21, 0.8))
    return t
end

local function Label(host, text, size)
    local fs = host:CreateFontString(nil, "OVERLAY")
    fs:SetFont(DEFAULT_FONT, size or 12, "OUTLINE")
    fs:SetText(text or "")
    return fs
end

---------------------------------------------------------------------------
-- Settings (S.Config, Config.lua) and the style kit (S.Style, Style.lua), used defensively:
-- without them every setting is its default and kit parts fall back to plain colours.
-- (Widgets, meter, names, bars and unit frame toggles use these.)
---------------------------------------------------------------------------
local pendingDefs, pendingListeners = {}, {}

function R.DefineSetting(key, spec)
    if S.Config and S.Config.Define then
        local ok, err = pcall(S.Config.Define, key, spec)
        if not ok then S.Debug("Setting " .. tostring(key) .. ": " .. tostring(err)) end
    else
        pendingDefs[#pendingDefs + 1] = { key, spec }
    end
end

function R.Setting(key, default)
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok and v ~= nil then return v end
    end
    return default
end

-- Has the player changed this setting (Settings Window, meter menu...)? Until then a layer's own
-- exported value (meter mode, aura style...) wins over the setting's default.
function R.SettingChosen(key)
    if S.Config and S.Config.IsSet then
        local ok, set = pcall(S.Config.IsSet, key)
        if ok then return set == true end
    end
    return type(sUIteDB) == "table" and type(sUIteDB.chosen) == "table" and sUIteDB.chosen[key] == true
end

local function MarkChosen(key)
    if type(sUIteDB) ~= "table" or type(key) ~= "string" or key == "*" then return end
    sUIteDB.chosen = sUIteDB.chosen or {}
    sUIteDB.chosen[key] = true
end
R.MarkChosen = MarkChosen

-- fn(value, key) runs when the setting changes.
function R.OnSetting(key, fn)
    local function wrapped(value, k)
        MarkChosen(k or key)
        fn(value, k or key)
    end
    if S.Config and S.Config.OnChange then
        pcall(S.Config.OnChange, key, wrapped)
    else
        pendingListeners[#pendingListeners + 1] = { key, wrapped }
    end
end

-- Config.lua may load after the file that defines a key: define the rest once everything is loaded.
local cfgWait = CreateFrame("Frame")
cfgWait:RegisterEvent("ADDON_LOADED")
cfgWait:SetScript("OnEvent", function(self)
    if not (S.Config and S.Config.Define) then return end
    self:UnregisterEvent("ADDON_LOADED")
    local defs, listeners = pendingDefs, pendingListeners
    pendingDefs, pendingListeners = {}, {}
    for _, d in ipairs(defs) do R.DefineSetting(d[1], d[2]) end
    for _, d in ipairs(listeners) do
        if S.Config.OnChange then pcall(S.Config.OnChange, d[1], d[2]) end
    end
end)

-- The style kit of a design (or of the design in use), or nil.
function R.Kit(layout)
    local St = S.Style
    if type(St) ~= "table" then return nil end
    if St.Get and type(layout) == "table" then
        for _, k in ipairs({ layout.key or false, layout.designName or false, layout.name or false }) do
            if k then
                local ok, kit = pcall(St.Get, k)
                if ok and type(kit) == "table" then return kit end
            end
        end
    end
    if St.Active then
        local ok, kit = pcall(St.Active)
        if ok and type(kit) == "table" then return kit end
    end
    return nil
end

-- The kit's art for `part` covering `frame` (S.Style.Apply), or nil.
function R.KitPart(frame, part, kit)
    local St = S.Style
    if type(St) ~= "table" or not St.Apply then return nil end
    local ok, art = pcall(St.Apply, frame, part, kit)
    if ok and art then return art end
    return nil
end

function R.KitAccent(kit)
    return ParseColor(type(kit) == "table" and kit.accent or nil, 0.21, 0.65, 0.67, 1)
end

function R.KitTextColor(kit)
    return ParseColor(type(kit) == "table" and kit.text or nil, 0.92, 0.94, 0.96, 1)
end

-- Sets the kit font on a FontString (falls back to `fallback`, then the default font).
function R.KitFont(fs, layout, kit, size, outline, fallback)
    local f = type(kit) == "table" and (kit.fontPath or kit.font) or nil
    if type(f) == "string" and f ~= "" then
        local path = f
        if type(layout) == "table" and layout.folder then path = AssetPath(layout, f) end
        if fs:SetFont(path, size, outline or "OUTLINE") then return end
    end
    if not fs:SetFont(fallback or DEFAULT_FONT, size, outline or "OUTLINE") then
        fs:SetFont(DEFAULT_FONT, size, outline or "OUTLINE")
    end
end

---------------------------------------------------------------------------
-- Layer kinds
---------------------------------------------------------------------------
-- "shape": a picture (SVG), or a coloured box if there is no SVG.
local function BuildShape(lf, layout, l)
    -- a shape of a parent with stretch = fit carries `nine`: corners keep their shape (S.Style)
    if type(l.nine) == "table" and type(l.nine.file) == "string" and S.Style and S.Style.NineSlice then
        local nine = { file = AssetPath(layout, l.nine.file), l = tonumber(l.nine.l) or 0, t = tonumber(l.nine.t) or 0,
            r = tonumber(l.nine.r) or 0, b = tonumber(l.nine.b) or 0 }
        local ok, regions = pcall(S.Style.NineSlice, lf, nine, "ARTWORK")
        if ok and regions then
            lf:HookScript("OnSizeChanged", function() pcall(regions.layout) end)
            return
        end
    end
    local art = MakeVector(lf, layout, l.svg, "ARTWORK") or MakeBox(lf, l.color, "ARTWORK")
    art:SetAllPoints(lf)
end

-- direction = which way the bar grows as it fills up
local ORIENT = {
    RIGHT = { "HORIZONTAL", false },
    LEFT  = { "HORIZONTAL", true },
    UP    = { "VERTICAL", false },
    DOWN  = { "VERTICAL", true },
}

-- One StatusBar whose (invisible) fill texture moves a clipping frame that
-- reveals an SVG. The game moves the texture, so this works with secret values.
local function ClipBar(host, layout, file, x, y, w, h, dir, level, minValue)
    local bar = CreateFrame("StatusBar", nil, host)
    bar:SetFrameLevel(level)
    bar:SetPoint("TOPLEFT", host, "TOPLEFT", x, -y)
    bar:SetSize(math.max(1, w), math.max(1, h))
    bar:SetStatusBarTexture(WHITE)
    local o = ORIENT[tostring(dir or "RIGHT"):upper()] or ORIENT.RIGHT
    bar:SetOrientation(o[1])
    bar:SetReverseFill(o[2])
    bar.sUIteRev = o[2]   -- the Lag Bar flips this for casts (Bindings.SetLag)
    -- The minimum sits just below 0, so an empty slice keeps a hair-thin fill texture
    -- (a StatusBar may hide the texture at its minimum and leave the clip frame stale).
    bar:SetMinMaxValues(minValue or 0, 1)
    bar:SetValue(0)
    local tex = bar:GetStatusBarTexture()
    local clip = CreateFrame("Frame", nil, bar)
    clip:SetFrameLevel(level + 1)
    clip:SetClipsChildren(true)
    clip:SetAllPoints(tex)
    local art = MakeVector(clip, layout, file, "ARTWORK")
    if art then
        art:SetPoint("TOPLEFT", bar, "TOPLEFT")
        art:SetSize(math.max(1, w), math.max(1, h))
        tex:SetAlpha(0)
    else
        clip:Hide()
        clip = nil
    end
    return bar, clip, art
end

-- The spark of a bar: a bright line at the fill edge (placed by Bindings.PlaceSpark).
local function MakeSpark(lf, level)
    local holder = CreateFrame("Frame", nil, lf)
    holder:SetAllPoints(lf)
    holder:SetFrameLevel(level)
    local glow = holder:CreateTexture(nil, "OVERLAY")
    glow:SetColorTexture(1, 0.86, 0.55, 0.45)
    local core = holder:CreateTexture(nil, "OVERLAY")
    core:SetColorTexture(1, 1, 1, 0.95)
    if glow.SetBlendMode then
        pcall(glow.SetBlendMode, glow, "ADD")
        pcall(core.SetBlendMode, core, "ADD")
    end
    holder:Hide()
    return { holder = holder, glow = glow, core = core }
end

-- Frame levels inside a bar layer (each layer may use 12):
--   +1 shields, +2 rested XP, +3 incoming heals, +5 the fill, +7 the Lag Bar (and the
--   secret-value fallback), +9 the outline, +10 the spark.

-- "bar" (format 1, or format 2 without slices): one StatusBar filling in one direction.
local function BuildSingleBar(lf, layout, l, w, h)
    local bg = l.bg and MakeVector(lf, layout, l.bg, "BACKGROUND")
    if not bg and (l.bg or l.bgColor) then
        bg = MakeBox(lf, l.bgColor or "#0000007F", "BACKGROUND")
    end
    if bg then bg:SetAllPoints(lf) end
    local base = lf:GetFrameLevel()
    -- shields lowest, then incoming heals, then the fill, then the outline
    local function Overlay(o, level)
        if type(o) ~= "table" or type(o.svg) ~= "string" then return nil end
        local ob, oc, oart = ClipBar(lf, layout, o.svg, 0, 0, w, h, l.direction, level, 0)
        if not oart then ob:Hide() return nil end
        return { bar = ob, clip = oc }
    end
    local absorb = Overlay(l.absorb, base + 1)
    local rested = Overlay(l.rested, base + 2)
    local heal = Overlay(l.heal, base + 3)
    local bar, clip, art = ClipBar(lf, layout, l.svg, 0, 0, w, h, l.direction, base + 5, 0)
    if not art then
        bar:GetStatusBarTexture():SetVertexColor(ParseColor(l.color, 0.2, 0.75, 0.35, 1))
    end
    local lag = Overlay(l.lag, base + 7)
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(base + 9)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    return { kind = "bar", bar = bar, clip = clip, name = l.name or l.id, smooth = l.smooth ~= false, frame = lf,
        healS = heal, absorbS = absorb, restedS = rested, lagS = lag, bgArt = bg, fillArt = art, fillW = w, fillH = h,
        spark = l.spark and MakeSpark(lf, base + 10) or nil,
        sparkBox = { x = 0, y = 0, w = w, h = h, dir = l.direction or "RIGHT" } }
end

-- "bar" with slices (format 2): fills along the bar's Pathing line.
-- Absorb slices lie lowest, then incoming heal, then the fill; the outline on top.
local function BuildSlicedBar(lf, layout, l, w, h)
    if not lf.CreateVectorGraphics then return nil end
    local bg = l.bg and MakeVector(lf, layout, l.bg, "BACKGROUND")
    if bg then bg:SetAllPoints(lf) end
    local base = lf:GetFrameLevel()
    local lx, ly = l.x or 0, l.y or 0
    local sl = l.slices
    local function Set(pattern, level)
        if type(pattern) ~= "string" then return nil end
        local set = {}
        for i, s in ipairs(sl) do
            local ok, file = pcall(string.format, pattern, i)
            if ok then
                local sx, sy = (s.x or 0) - lx, (s.y or 0) - ly
                local bar, clip, art = ClipBar(lf, layout, file, sx, sy, s.w or 1, s.h or 1, s.dir, level, -0.001)
                set[#set + 1] = { bar = bar, f0 = tonumber(s.f0) or 0, f1 = tonumber(s.f1) or 1,
                    x = sx, y = sy, w = s.w or 1, h = s.h or 1, dir = s.dir, clip = clip, art = art, index = i }
            end
        end
        return set
    end
    local widget = { kind = "bar", name = l.name or l.id, frame = lf, bgArt = bg }
    widget.absorb = l.absorb and Set(sl.absorb, base + 1) or nil
    widget.rested = l.rested and Set(sl.rested, base + 2) or nil
    widget.heal = l.heal and Set(sl.heal, base + 3) or nil
    widget.fill = Set(sl.file, base + 5) or {}
    widget.lag = l.lag and Set(sl.lag, base + 7) or nil
    widget.spark = l.spark and MakeSpark(lf, base + 10) or nil
    -- used when values are secret and the client has no curves
    local fb, fbClip, fbArt = ClipBar(lf, layout, l.svg, 0, 0, w, h, l.direction, base + 7, 0)
    fb:Hide()
    widget.fallback = { bar = fb, smooth = false, colorClip = fbClip, colorArt = fbArt, w = w, h = h }
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(base + 9)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    return widget
end

---------------------------------------------------------------------------
-- Template bars (sources quest.progress, aura.time, meter.row) are not drawn themselves: the
-- questlist / aura / meter layer of the same parent clones them once per row (R.CloneBar),
-- pictures and slices scaled to the row size. Without a template those layers draw a kit
-- `row` with an accent fill (R.KitBar). Both are set with R.SetClone(clone, 0..1).
---------------------------------------------------------------------------
R.TEMPLATE_SOURCES = { ["quest.progress"] = true, ["aura.time"] = true, ["meter.row"] = true }

function R.FindTemplate(p, source)
    if type(p) ~= "table" or type(p.layers) ~= "table" then return nil end
    for _, l in ipairs(p.layers) do
        if tostring(l.kind or ""):lower() == "bar" and l.source == source and not l.disabled then return l end
    end
    return nil
end

function R.CloneBar(host, layout, tl, w, h, level)
    w, h = math.max(1, w or 1), math.max(1, h or 1)
    local f = CreateFrame("Frame", nil, host)
    f:SetSize(w, h)
    f:SetFrameLevel(level or (host:GetFrameLevel() + 1))
    local tw, th = tonumber(tl.w) or w, tonumber(tl.h) or h
    if tw <= 0 then tw = w end
    if th <= 0 then th = h end
    local sx, sy = w / tw, h / th
    local copy = {}
    for k, v in pairs(tl) do copy[k] = v end
    copy.heal, copy.absorb, copy.rested, copy.lag, copy.spark = nil, nil, nil, nil, nil
    copy.x, copy.y, copy.w, copy.h, copy.slices = 0, 0, w, h, nil
    local widget
    if type(tl.slices) == "table" and #tl.slices > 0 then
        local sl = {}
        for k, v in pairs(tl.slices) do
            if type(k) ~= "number" then sl[k] = v end
        end
        for i, s in ipairs(tl.slices) do
            sl[i] = { x = ((s.x or 0) - (tl.x or 0)) * sx, y = ((s.y or 0) - (tl.y or 0)) * sy,
                w = (s.w or 1) * sx, h = (s.h or 1) * sy, f0 = s.f0, f1 = s.f1, dir = s.dir }
        end
        copy.slices = sl
        widget = BuildSlicedBar(f, layout, copy, w, h)
    end
    if not widget then
        copy.slices = nil
        widget = BuildSingleBar(f, layout, copy, w, h)
    end
    return { frame = f, widget = widget, w = w, h = h, colorFill = widget.bar ~= nil and widget.clip == nil }
end

-- A row without a template: the kit's `row` part (alpha bgAlpha) with an accent-coloured fill.
function R.KitBar(host, layout, kit, w, h, level, bgAlpha)
    w, h = math.max(1, w or 1), math.max(1, h or 1)
    local f = CreateFrame("Frame", nil, host)
    f:SetSize(w, h)
    f:SetFrameLevel(level or (host:GetFrameLevel() + 1))
    local bg = (bgAlpha or 1) > 0 and R.KitPart(f, "row", kit) or nil
    if bg then
        if bg.SetAlpha then bg:SetAlpha(bgAlpha or 1) end
        if bg.SetFrameLevel then pcall(bg.SetFrameLevel, bg, f:GetFrameLevel()) end
    elseif (bgAlpha or 1) > 0 then
        bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(f)
        bg:SetColorTexture(0.06, 0.07, 0.09, 0.6 * (bgAlpha or 1))
    end
    local sb = CreateFrame("StatusBar", nil, f)
    local inset = h >= 6 and 1 or 0
    sb:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
    sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -inset, inset)
    sb:SetSize(math.max(1, w - 2 * inset), math.max(1, h - 2 * inset))
    sb:SetFrameLevel(f:GetFrameLevel() + 2)
    sb:SetStatusBarTexture(WHITE)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    local r, g, b = R.KitAccent(kit)
    sb:GetStatusBarTexture():SetVertexColor(r, g, b, 0.8)
    return { frame = f, widget = { bar = sb }, w = w, h = h, colorFill = true, bg = bg, kit = true }
end

function R.SetClone(clone, frac)
    if not clone then return end
    frac = tonumber(frac) or 0
    if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
    local wd = clone.widget
    if wd.fill then
        S.Bindings.SetSlices(wd.fill, frac)
    elseif wd.bar then
        if clone.kit then
            wd.bar:SetValue(frac)
        else
            S.Bindings.SetSingle({ bar = wd.bar, clip = wd.clip }, frac, 1)
        end
    end
end

-- Colours the fill of a clone that has no picture (kit rows, colour-only templates).
function R.TintClone(clone, r, g, b, a)
    if clone and clone.colorFill and clone.widget.bar then
        clone.widget.bar:GetStatusBarTexture():SetVertexColor(r, g, b, a or 1)
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- Bar colours (0.6.0): `colorMode` on bars, "auto" (the default for uf.<unit>.power and
-- uf.<unit>.health) or "static". Power bars take the colour of the unit's power type (the
-- PowerBarColor names: mana, rage, energy, focus, runic, lunar, ...); health bars run
-- green -> yellow -> red as health drops (two colours cross-faded at a time).
-- The exporter writes each colour as a recoloured copy of the fill picture: `variants` =
-- { mana = "parts/hp_mana.svg", ..., green =, yellow =, red = }; sliced bars also
-- `slices.variants[name]` = a pattern with %d like `slices.file`. A colour-only fill (no picture)
-- is tinted instead. colorMode "static", or the settings unitframes.powercolor /
-- unitframes.healthgradient off: the designed picture.
-- Secret values: health uses alpha curves (C_CurveUtil) when the client has them, otherwise the
-- last colour stays; a secret power type keeps the last colour too.
---------------------------------------------------------------------------
local POWER_TOKENS = { [0] = "MANA", [1] = "RAGE", [2] = "FOCUS", [3] = "ENERGY", [4] = "COMBO_POINTS", [5] = "RUNES",
    [6] = "RUNIC_POWER", [7] = "SOUL_SHARDS", [8] = "LUNAR_POWER", [9] = "HOLY_POWER", [11] = "MAELSTROM", [12] = "CHI",
    [13] = "INSANITY", [16] = "ARCANE_CHARGES", [17] = "FURY", [18] = "PAIN" }
-- (for clients without PowerBarColor)
local POWER_RGB = { MANA = { 0, 0, 1 }, RAGE = { 1, 0, 0 }, FOCUS = { 1, 0.5, 0.25 }, ENERGY = { 1, 1, 0 },
    RUNIC_POWER = { 0, 0.82, 1 }, LUNAR_POWER = { 0.3, 0.52, 0.9 }, MAELSTROM = { 0, 0.5, 1 },
    INSANITY = { 0.4, 0, 0.8 }, FURY = { 0.788, 0.259, 0.992 }, PAIN = { 1, 0.612, 0 } }
local HEALTH_RGB = { green = { 0.1, 0.8, 0.1 }, yellow = { 0.9, 0.8, 0.1 }, red = { 0.85, 0.1, 0.1 } }
-- draw layers inside the fill's clip frame: red lowest, yellow over it, green on top
local HEALTH_LAYERS = { { "red", "BORDER" }, { "yellow", "ARTWORK" }, { "green", "OVERLAY" } }

local function Clamp01(v)
    if v < 0 then return 0 elseif v > 1 then return 1 end
    return v
end

-- "RUNIC_POWER" -> the variant names tried: runic, runic_power, runicpower
local function PowerKeys(token)
    local t = token:lower()
    return { (t:gsub("_power$", "")), t, (t:gsub("_", "")) }
end
R.PowerKeys = PowerKeys

-- The power type of a unit as a PowerBarColor key ("MANA", "RAGE", ...), nil if unknown or secret.
function R.PowerToken(unit)
    if not UnitPowerType or type(unit) ~= "string" then return nil end
    local ok, ptype, token = pcall(UnitPowerType, unit)
    if not ok then return nil end
    local IsSecret = S.Bindings.IsSecret
    if IsSecret(ptype) or IsSecret(token) then return nil end
    if type(token) == "string" and token ~= "" then return token end
    return POWER_TOKENS[tonumber(ptype) or -1]
end

function R.PowerRGB(token)
    local c = type(PowerBarColor) == "table" and PowerBarColor[token] or nil
    if type(c) == "table" and tonumber(c.r) then return c.r, c.g, c.b end
    c = POWER_RGB[token]
    if c then return c[1], c[2], c[3] end
    return nil
end

-- Alpha curves of the health colours (input 0..1 = health left): yellow fades in over red
-- below half health, green over yellow above it.
local healthCurves
local function HealthCurves()
    if healthCurves == nil then
        healthCurves = false
        if C_CurveUtil and C_CurveUtil.CreateCurve then
            local okG, g = pcall(C_CurveUtil.CreateCurve)
            local okY, y = pcall(C_CurveUtil.CreateCurve)
            if okG and okY and g and y and pcall(function()
                g:AddPoint(0, 0); g:AddPoint(0.5, 0); g:AddPoint(1, 1)
                y:AddPoint(0, 0); y:AddPoint(0.5, 1); y:AddPoint(1, 1)
            end) then
                local cc
                if C_CurveUtil.CreateColorCurve and CreateColor then
                    local okC, c = pcall(C_CurveUtil.CreateColorCurve)
                    if okC and c and not pcall(function()
                        local r, ye, gr = HEALTH_RGB.red, HEALTH_RGB.yellow, HEALTH_RGB.green
                        c:AddPoint(0, CreateColor(r[1], r[2], r[3], 1))
                        c:AddPoint(0.5, CreateColor(ye[1], ye[2], ye[3], 1))
                        c:AddPoint(1, CreateColor(gr[1], gr[2], gr[3], 1))
                    end) then c = nil end
                    cc = c
                end
                healthCurves = { green = g, yellow = y, color = cc }
            end
        end
    end
    return healthCurves or nil
end

-- The fill pictures of a bar widget: { clip, art, bar, w, h, file(name) = the variant's picture }.
local function FillPieces(widget, l)
    local pieces = {}
    local variants = type(l.variants) == "table" and l.variants or {}
    local function single(name)
        local f = variants[name]
        return type(f) == "string" and f ~= "" and f or nil
    end
    if widget.fill and #widget.fill > 0 then
        local pv = type(l.slices) == "table" and type(l.slices.variants) == "table" and l.slices.variants or {}
        for _, s in ipairs(widget.fill) do
            if s.clip and s.art then
                pieces[#pieces + 1] = { clip = s.clip, art = s.art, bar = s.bar, w = s.w, h = s.h, file = function(name)
                    if type(pv[name]) ~= "string" then return nil end
                    local ok, f = pcall(string.format, pv[name], s.index or 1)
                    return ok and f or nil
                end }
            end
        end
        local fb = widget.fallback
        if fb and fb.colorClip and fb.colorArt then
            pieces[#pieces + 1] = { clip = fb.colorClip, art = fb.colorArt, bar = fb.bar, w = fb.w, h = fb.h, file = single }
        end
    elseif widget.clip and widget.fillArt then
        pieces[1] = { clip = widget.clip, art = widget.fillArt, bar = widget.bar, w = widget.fillW, h = widget.fillH,
            file = single }
    end
    return pieces
end

-- The picture of colour `name` in a fill piece (made the first time), or nil if there is none.
local function VariantArt(piece, layout, name, drawLayer)
    piece.arts = piece.arts or {}
    local a = piece.arts[name]
    if a == nil then
        local file = piece.file(name)
        a = file and MakeVector(piece.clip, layout, file, drawLayer or "ARTWORK") or false
        if a then
            a:SetPoint("TOPLEFT", piece.bar, "TOPLEFT")
            a:SetSize(math.max(1, piece.w or 1), math.max(1, piece.h or 1))
            a:Hide()
        end
        piece.arts[name] = a
    end
    return a or nil
end

-- Returns colorize(w, cur, max, pctFn) for a bar layer (called by Bindings after each value
-- update), or nil when the bar keeps its designed colour.
function R.BarColor(widget, layout, l, source)
    if type(source) ~= "string" or type(widget) ~= "table" then return nil end
    local what = source:match("^uf%.[%w]+%.(%a+)$")
    if what ~= "power" and what ~= "health" then return nil end
    if tostring(l.colorMode or "auto"):lower() == "static" then return nil end
    local pieces = FillPieces(widget, l)
    local tint
    if #pieces == 0 and widget.bar and not widget.clip and not widget.fill then
        tint = widget.bar:GetStatusBarTexture()   -- a colour-only fill
    end
    if what == "health" then
        -- the gradient needs all three colours of every piece
        for _, p in ipairs(pieces) do
            if not (p.file("green") and p.file("yellow") and p.file("red")) then
                pieces = {}
                break
            end
        end
    end
    if #pieces == 0 and not tint then return nil end
    local br, bg, bb, ba = ParseColor(l.color, 0.2, 0.75, 0.35, 1)
    local cs = { shown = nil, pieces = pieces, tint = tint }
    widget.colorState = cs

    local function ShowBase()
        if cs.shown == "base" then return end
        cs.shown, cs.g, cs.y = "base", nil, nil
        for _, p in ipairs(pieces) do
            p.art:Show()
            for _, a in pairs(p.arts or {}) do if a then a:Hide() end end
        end
        if tint then tint:SetVertexColor(br, bg, bb, ba) end
    end

    if what == "power" then
        return function(w)
            if R.Setting("unitframes.powercolor", true) == false then ShowBase() return end
            local token = R.PowerToken(w.unit)
            if not token or cs.shown == token then return end   -- unknown or secret: keep the last colour
            cs.shown = token
            for _, p in ipairs(pieces) do
                local art
                for _, k in ipairs(PowerKeys(token)) do
                    art = VariantArt(p, layout, k)
                    if art then break end
                end
                p.art:SetShown(art == nil)
                for _, a in pairs(p.arts or {}) do if a then a:SetShown(a == art) end end
            end
            if tint then
                local r, g, b = R.PowerRGB(token)
                if r then tint:SetVertexColor(r, g, b, 1) else tint:SetVertexColor(br, bg, bb, ba) end
            end
        end
    end

    -- health
    local function Gradient()
        if cs.shown == "gradient" then return end
        cs.shown, cs.g, cs.y = "gradient", nil, nil
        for _, p in ipairs(pieces) do
            for _, hl in ipairs(HEALTH_LAYERS) do
                local a = VariantArt(p, layout, hl[1], hl[2])
                if a then a:Show() end
            end
            p.art:Hide()
        end
    end
    local function SetAlphas(ga, ya)
        for _, p in ipairs(pieces) do
            local arts = p.arts or {}
            if arts.green then arts.green:SetAlpha(ga) end
            if arts.yellow then arts.yellow:SetAlpha(ya) end
            if arts.red then arts.red:SetAlpha(1) end
        end
    end
    return function(w, cur, max, pctFn)
        if R.Setting("unitframes.healthgradient", true) == false then ShowBase() return end
        local IsSecret = S.Bindings.IsSecret
        if not IsSecret(cur) and not IsSecret(max) then
            local c, m = tonumber(cur) or 0, tonumber(max) or 0
            local f = Clamp01(m > 0 and c / m or 0)
            local ga, ya = Clamp01((f - 0.5) * 2), Clamp01(f * 2)
            Gradient()
            if cs.g ~= ga or cs.y ~= ya then
                cs.g, cs.y = ga, ya
                SetAlphas(ga, ya)
                if tint then
                    local lo, hi, t = HEALTH_RGB.red, HEALTH_RGB.yellow, f * 2
                    if f > 0.5 then lo, hi, t = HEALTH_RGB.yellow, HEALTH_RGB.green, (f - 0.5) * 2 end
                    tint:SetVertexColor(lo[1] + (hi[1] - lo[1]) * t, lo[2] + (hi[2] - lo[2]) * t,
                        lo[3] + (hi[3] - lo[3]) * t, 1)
                end
            end
            return
        end
        -- secret values: the game evaluates the curves; without them the last colour stays
        local curves = type(pctFn) == "function" and HealthCurves() or nil
        if not curves then return end
        local okG, ga = pcall(pctFn, curves.green)
        local okY, ya = pcall(pctFn, curves.yellow)
        if okG and okY and ga ~= nil and ya ~= nil then
            Gradient()
            cs.g, cs.y = nil, nil
            pcall(SetAlphas, ga, ya)
        end
        if tint and curves.color then
            local okC, col = pcall(pctFn, curves.color)
            if okC and col ~= nil then
                pcall(function() tint:SetVertexColor(col:GetRGBA()) end)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Bar segments: 1 px tick lines (kit accent) cutting a bar into n equal parts, drawn over the
-- fill along the bar (sliced bars: at k/n along the path). `segments` on the layer.
-- uf.player.xp bars: the layer's segments (none written: 10) unless the player has chosen a value
-- for the setting xp.segments (0 = off).
---------------------------------------------------------------------------
R.ticks = {}

-- Where the fill edge of a bar layer is at `frac`: x, y (layer coordinates), the bar's thickness
-- there, and whether the bar runs vertically.
local function EdgeAt(widget, frac)
    local box, t
    if widget.fill and #widget.fill > 0 then
        for _, s in ipairs(widget.fill) do
            if frac >= (s.f0 or 0) and frac <= (s.f1 or 1) then box = s break end
        end
        if not box then return nil end
        t = (frac - (box.f0 or 0)) / math.max(0.0001, (box.f1 or 1) - (box.f0 or 0))
    else
        box, t = widget.sparkBox, frac
        if not box then return nil end
    end
    local x, y, bw, bh, dir = box.x or 0, box.y or 0, box.w or 1, box.h or 1, tostring(box.dir or "RIGHT"):upper()
    if dir == "UP" or dir == "DOWN" then
        return x + bw / 2, (dir == "DOWN") and (y + t * bh) or (y + (1 - t) * bh), bw, true
    end
    return (dir == "LEFT") and (x + (1 - t) * bw) or (x + t * bw), y + bh / 2, bh, false
end
R.EdgeAt = EdgeAt

function R.DrawTicks(t)
    local n = tonumber(t.l.segments) or 0
    if t.xp then
        if R.SettingChosen("xp.segments") then
            n = tonumber(R.Setting("xp.segments", 10)) or 0
        elseif t.l.segments == nil then
            n = 10
        end
    end
    n = math.floor(n)
    if n > 20 then n = 20 end
    local r, g, b = R.KitAccent(R.Kit(t.layout))
    for i = 1, math.max(n - 1, #t.tex) do
        local line = t.tex[i]
        local cx, cy, across, vertical
        if i <= n - 1 then cx, cy, across, vertical = EdgeAt(t.widget, i / n) end
        if cx then
            if not line then
                line = t.holder:CreateTexture(nil, "OVERLAY")
                t.tex[i] = line
            end
            line:SetColorTexture(r, g, b, 0.9)
            line:ClearAllPoints()
            line:SetPoint("CENTER", t.lf, "TOPLEFT", cx, -cy)
            if vertical then line:SetSize(across, 1) else line:SetSize(1, across) end
            line:Show()
        elseif line then
            line:Hide()
        end
    end
    t.n = n
end

local function AddTicks(lf, layout, l, widget, source)
    local xp = source == "uf.player.xp"
    if not xp and (tonumber(l.segments) or 0) <= 0 then return end
    local holder = CreateFrame("Frame", nil, lf)
    holder:SetAllPoints(lf)
    holder:SetFrameLevel(lf:GetFrameLevel() + 8)
    local t = { lf = lf, l = l, layout = layout, widget = widget, holder = holder, tex = {}, xp = xp }
    R.ticks[#R.ticks + 1] = t
    R.DrawTicks(t)
end

---------------------------------------------------------------------------
-- Unit frame / cast bar / XP toggles (settings unitframes.*, castbar.icon, xp.text), applied live.
-- Layers are faded out (alpha 0) rather than hidden, so nothing fights the code that shows them.
---------------------------------------------------------------------------
R.toggled = {}     -- { lf, key, alpha }
R.ufBars = {}      -- bar widgets of unit sources (their `bg` is the "empty part shown behind")

local function AddToggle(lf, key, l)
    R.toggled[#R.toggled + 1] = { lf = lf, key = key, alpha = tonumber(l.alpha) or 1 }
    if R.Setting(key, true) == false then lf:SetAlpha(0) end
end

function R.ApplyToggles()
    for _, t in ipairs(R.toggled) do
        t.lf:SetAlpha(R.Setting(t.key, true) == false and 0 or t.alpha)
    end
    local behind = R.Setting("unitframes.emptybehind", true) ~= false
    for _, wd in ipairs(R.ufBars) do
        if wd.bgArt and wd.bgArt.SetAlpha then wd.bgArt:SetAlpha(behind and 1 or 0) end
    end
end

-- "text": static (l.text without tokens), a template with {id} tokens (format 2),
-- or a format 1 binding (l.bind).
local function BuildText(lf, layout, l)
    local fs = lf:CreateFontString(nil, "OVERLAY")
    local font = l.font and AssetPath(layout, l.font) or DEFAULT_FONT
    local outline = l.outline == "NONE" and "" or (l.outline or "OUTLINE")
    if not fs:SetFont(font, l.size or 14, outline) then
        fs:SetFont(DEFAULT_FONT, l.size or 14, outline)
    end
    fs:SetAllPoints(lf)
    fs:SetJustifyH(tostring(l.justifyH or "CENTER"):upper())
    fs:SetJustifyV(tostring(l.justifyV or "MIDDLE"):upper())
    fs:SetTextColor(ParseColor(l.color, 1, 1, 1, 1))
    fs:SetText(l.text or "")
    return { kind = "text", fs = fs, name = l.name or l.id, frame = lf }
end

-- "portrait": the unit's 2D portrait. A circle region uses a round mask if the
-- client has masks; otherwise the portrait is a square inside the region's box.
local function BuildPortrait(lf, layout, l, unit, preview)
    local back = MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local tex = lf:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(lf)
    if l.shape == "circle" and lf.CreateMaskTexture and tex.AddMaskTexture then
        local ok = pcall(function()
            local mask = lf:CreateMaskTexture()
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(tex)
            tex:AddMaskTexture(mask)
        end)
        if not ok then S.Debug("Portrait masks are not available; showing a square portrait.") end
    end
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(lf:GetFrameLevel() + 2)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    local function draw(w)
        if UnitExists(w.unit) and SetPortraitTexture then
            SetPortraitTexture(tex, w.unit)
            tex:Show()
        else
            tex:Hide()
        end
    end
    if preview then
        pcall(SetPortraitTexture, tex, "player")
        return
    end
    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = lf, update = draw,
        clear = function() tex:Hide() end,
        events = { UNIT_PORTRAIT_UPDATE = true, UNIT_MODEL_CHANGED = true } })
end

-- "elite": the layer's picture, shown only when the unit is elite, rare or a boss.
local ELITE = { elite = true, rareelite = true, worldboss = true, rare = true }
local function BuildElite(lf, layout, l, unit, preview)
    local art = MakeVector(lf, layout, l.svg, "ARTWORK")
    if not art then
        art = lf:CreateTexture(nil, "ARTWORK")
        if not (art.SetAtlas and pcall(art.SetAtlas, art, "nameplates-icon-elite-gold")) then
            art:SetColorTexture(0.9, 0.75, 0.2, 0.9)
        end
    end
    art:SetAllPoints(lf)
    if preview then return end
    art:Hide()
    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = lf,
        clear = function() art:Hide() end,
        update = function(w)
            local c = UnitClassification and UnitClassification(w.unit)
            art:SetShown(not S.Bindings.IsSecret(c) and ELITE[c or ""] == true)
        end,
        events = { UNIT_CLASSIFICATION_CHANGED = true } })
end

-- "casticon": the icon of the spell the unit is casting, clipped to the region.
-- The whole layer is hidden while the unit isn't casting.
local function BuildCastIcon(lf, layout, l, unit, preview)
    local back = MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local tex = lf:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(lf)
    if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    if l.shape == "circle" and lf.CreateMaskTexture and tex.AddMaskTexture then
        pcall(function()
            local mask = lf:CreateMaskTexture()
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(tex)
            tex:AddMaskTexture(mask)
        end)
    end
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(lf:GetFrameLevel() + 2)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    if preview then
        tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        return
    end
    lf:Hide()
    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = lf,
        events = S.Bindings.CAST_EVENTS,
        clear = function() lf:Hide() end,
        update = function(w)
            local name, _, _, _, icon = S.Bindings.CastInfo(w.unit)
            if type(name) ~= "nil" or S.unlocked then
                tex:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                lf:Show()
            else
                lf:Hide()
            end
        end })
end

-- "minimap": moves the game's Minimap into the layer's box.
local minimapHome
function R.PlaceMinimap(lf, l)
    local mm = Minimap
    if not mm or not lf then return end
    if not minimapHome then
        local points = {}
        for i = 1, mm:GetNumPoints() do points[i] = { mm:GetPoint(i) } end
        minimapHome = { parent = mm:GetParent(), points = points, w = mm:GetWidth(), h = mm:GetHeight(),
            strata = mm:GetFrameStrata(), level = mm:GetFrameLevel() }
    end
    local size = math.max(16, math.min(lf:GetWidth(), lf:GetHeight()))
    pcall(function()
        mm:SetParent(lf)
        mm:ClearAllPoints()
        mm:SetPoint("CENTER", lf, "CENTER")
        mm:SetSize(size, size)
        mm:SetFrameLevel(lf:GetFrameLevel() + 2)
        if mm.SetMaskTexture then
            if l.shape == "circle" then
                mm:SetMaskTexture("Textures\\MinimapMask")
            else
                mm:SetMaskTexture("Interface\\ChatFrame\\ChatFrameBackground")
            end
        end
    end)
    for _, n in ipairs({ "MinimapBorder", "MinimapBorderTop", "MinimapCompassTexture", "MinimapBackdrop" }) do
        local t = _G[n]
        if t and t.Hide then pcall(t.Hide, t) end
    end
    R.minimapOwner = lf
end

function R.RestoreMinimap()
    local mm, home = Minimap, minimapHome
    if not mm or not home then return end
    pcall(function()
        mm:SetParent(home.parent)
        mm:ClearAllPoints()
        for _, p in ipairs(home.points) do mm:SetPoint(unpack(p)) end
        mm:SetSize(home.w, home.h)
        mm:SetFrameStrata(home.strata)
        mm:SetFrameLevel(home.level)
        if mm.SetMaskTexture then mm:SetMaskTexture("Textures\\MinimapMask") end
    end)
    for _, n in ipairs({ "MinimapBorder", "MinimapBorderTop", "MinimapCompassTexture", "MinimapBackdrop" }) do
        local t = _G[n]
        if t and t.Show then pcall(t.Show, t) end
    end
    R.minimapOwner = nil
end

local function BuildMinimap(lf, layout, l, preview)
    local back = MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(lf:GetFrameLevel() + 6)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    if preview then
        local fs = Label(lf, "Minimap", 14)
        fs:SetPoint("CENTER")
        return
    end
    lf.sUIteMinimap = l
end

-- Bar 1's keys press these buttons while the bar is shown (out of combat only).
-- (Each action bar layer binds its own bar's keys; see ActionBars.lua.)
function R.BindActionKeys(f, on)
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        if lf.sUIteBind then pcall(lf.sUIteBind, on and not lf.sUIteDisabled) end
    end
end

---------------------------------------------------------------------------
-- One layer. ctx: { preview = bool, remap = function(text) -> text for group cells,
--                   castParent = the parent frame, when the whole parent is a cast bar }
---------------------------------------------------------------------------
function R.Layer(layout, parentFrame, p, l, level, unit, ctx)
    ctx = ctx or {}
    local w, h = l.w or p.w or 100, l.h or p.h or 100
    local lf = CreateFrame("Frame", nil, parentFrame)
    lf.sUIteLayerDef = l
    lf:SetFrameLevel(level)
    lf:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", l.x or 0, -(l.y or 0))
    lf:SetSize(w, h)
    if l.alpha then lf:SetAlpha(l.alpha) end
    local remap = ctx.remap or function(s) return s end
    local preview = ctx.preview
    ctx.parentDef = ctx.parentDef or p

    local kind = tostring(l.kind or "shape"):lower()
    if kind == "bar" and R.TEMPLATE_SOURCES[tostring(l.source or "")] then
        -- a row template (R.CloneBar): the questlist / aura / meter layer of this parent draws it
        lf.sUIteTemplate = true
    elseif kind == "bar" then
        local widget
        if type(l.slices) == "table" and #l.slices > 0 then widget = BuildSlicedBar(lf, layout, l, w, h) end
        if not widget then widget = BuildSingleBar(lf, layout, l, w, h) end
        if preview then
            local f = tonumber(l.preview) or 0.7
            if widget.fill then
                S.Bindings.SetSlices(widget.fill, f)
                S.Bindings.SetSlices(widget.heal, math.min(1, f + 0.05))
                S.Bindings.SetSlices(widget.absorb, math.min(1, f + 0.1))
                S.Bindings.SetSlices(widget.rested, math.min(1, f + 0.15))
            else
                S.Bindings.SetSingle({ bar = widget.bar, clip = widget.clip }, f, 1)
                if widget.healS then S.Bindings.SetSingle(widget.healS, math.min(1, f + 0.05), 1) end
                if widget.absorbS then S.Bindings.SetSingle(widget.absorbS, math.min(1, f + 0.1), 1) end
                if widget.restedS then S.Bindings.SetSingle(widget.restedS, math.min(1, f + 0.15), 1) end
            end
            S.Bindings.SetLag({ lag = widget.lag, singleLag = widget.lagS }, 0.12, false)
            S.Bindings.PlaceSpark(widget, f)
        elseif l.source then
            local source = remap(l.source)
            -- A cast bar hides while its unit isn't casting: the whole parent if it is only a cast bar.
            local castFrame = source:match("%.cast$") and (ctx.castParent or lf) or nil
            -- power / health colours (R.BarColor; Bindings calls it after each update)
            local okC, colorize = pcall(R.BarColor, widget, layout, l, source)
            if not okC then colorize = nil end
            lf.sUIteColorState = colorize and widget.colorState or nil
            if widget.fill then
                widget.castFrame = castFrame
                widget.colorize = colorize
                S.Bindings.AttachBar(widget, source)
            else
                S.Bindings.AttachBar({ name = widget.name, frame = lf,
                    single = { bar = widget.bar, clip = widget.clip, smooth = widget.smooth },
                    singleHeal = widget.healS, singleAbsorb = widget.absorbS, singleRested = widget.restedS,
                    singleLag = widget.lagS, spark = widget.spark, sparkBox = widget.sparkBox,
                    castFrame = castFrame, colorize = colorize }, source)
            end
        elseif l.bind then
            S.Bindings.Attach(widget, l.bind, unit)
        end
        local tickSource = type(l.source) == "string" and remap(l.source) or nil
        AddTicks(lf, layout, l, widget, tickSource)
        if not preview and tickSource and tickSource:match("^uf%.") then
            R.ufBars[#R.ufBars + 1] = widget
            if R.Setting("unitframes.emptybehind", true) == false and widget.bgArt and widget.bgArt.SetAlpha then
                widget.bgArt:SetAlpha(0)
            end
        end
    elseif kind == "text" then
        local widget = BuildText(lf, layout, l)
        lf.sUIteFS = widget.fs   -- (live controls, Controls.lua, set some texts themselves)
        if preview then
            widget.fs:SetText(l.preview or l.text or "")
        elseif l.bind then
            S.Bindings.Attach(widget, l.bind, unit)
        elseif type(l.text) == "string" and l.text:find("{", 1, true) then
            widget.fs:SetText("")
            lf.sUIteTextW = S.Bindings.AttachText(widget.fs, lf, remap(l.text), l.name or l.id,
                { nameFormat = l.nameFormat, color = { ParseColor(l.color, 1, 1, 1, 1) } })
        end
        -- XP texts follow the setting xp.text
        if not preview and ((type(l.text) == "string" and l.text:find("{uf%.[%w]+%.xp"))
            or (type(l.bind) == "string" and l.bind:lower():find("%.xp"))) then
            AddToggle(lf, "xp.text", l)
        end
    elseif kind == "portrait" then
        BuildPortrait(lf, layout, l, remap(l.unit or unit or "player"), preview)
        if not preview then AddToggle(lf, "unitframes.portraits", l) end
    elseif kind == "elite" then
        BuildElite(lf, layout, l, remap(l.unit or unit or "target"), preview)
        if not preview then AddToggle(lf, "unitframes.elite", l) end
    elseif kind == "casticon" then
        BuildCastIcon(lf, layout, l, remap(l.unit or unit or "player"), preview)
        if not preview then AddToggle(lf, "castbar.icon", l) end
    elseif kind == "minimap" or kind == "map" then
        BuildMinimap(lf, layout, l, preview)
    elseif kind == "actionbar" and S.ActionBars then
        S.ActionBars.Build(lf, layout, l, preview, ctx)
    elseif kind == "aura" and S.Widgets then
        local au = (type(l.unit) == "string" and l.unit ~= "") and l.unit:lower() or unit or "player"
        if not S.Bindings.IsUnit(remap(au)) then au = unit or "player" end
        S.Widgets.BuildAura(lf, layout, l, remap(au), preview, ctx)
    elseif kind == "questlist" and S.Widgets then
        S.Widgets.BuildQuestList(lf, layout, l, preview, ctx)
    elseif kind == "chat" and S.Widgets then
        S.Widgets.BuildChat(lf, layout, l, preview)
    elseif kind == "chatinput" and S.Widgets then
        S.Widgets.BuildChatInput(lf, layout, l)
    elseif kind == "button" and S.Widgets then
        S.Widgets.BuildButton(lf, layout, l, preview)
    elseif S.Bags and S.Bags.LAYER_KINDS and S.Bags.LAYER_KINDS[kind] then
        -- the one-bag's layers and the bag bar (Bags.lua)
        S.Bags.BuildLayer(lf, layout, l, preview, kind)
    elseif (kind == "micromenu" or kind == "bags") and S.Widgets then
        S.Widgets.BuildMover(lf, layout, l, preview, kind)
    elseif kind == "meter" and S.Meter then
        S.Meter.Build(lf, layout, l, preview, ctx)
    elseif kind == "cooldowns" and S.Cooldowns then
        S.Cooldowns.Build(lf, layout, l, preview, ctx)
    elseif kind == "custom" then
        if l.svg then BuildShape(lf, layout, l) end
        if not preview and S.Sandbox then
            S.Sandbox.Run(lf, l, layout, remap(unit or ""), w, h)
        end
    else -- "shape" and anything unknown: the picture
        BuildShape(lf, layout, l)
    end
    -- A layer turned off in the designer (disabled) is built but hidden, and never moves
    -- Blizzard frames (chat, micro menu, bags) or takes key bindings.
    if l.disabled and not preview then lf.sUIteDisabled = true end
    if l.hidden or lf.sUIteDisabled then lf:Hide() end
    return lf
end

---------------------------------------------------------------------------
-- Parents
---------------------------------------------------------------------------
-- Where a parent sits on its page before the player moves it: its designed place,
-- or, for a parent outside the page (offscreen), the middle of the page.
function R.HomeXY(f, s)
    local p = f.sUIteDef
    if p.offscreen then
        local root = f.sUIteRoot or S.root
        local pw, ph = root.sUIteW or S.DESIGN_W, root.sUIteH or S.DESIGN_H
        return math.floor((pw - (p.w or 100) * s) / 2 + 0.5), math.floor((ph - (p.h or 100) * s) / 2 + 0.5)
    end
    return p.x or 0, p.y or 0
end

function R.Position(f)
    local off = sUIteDB.offsets[f.sUIteKey]
    local s = S.FrameScale(f)
    local hx, hy = R.HomeXY(f, s)
    -- group cells keep their spacing when the frame is scaled
    local x = hx + (f.sUIteCellX or 0) * s + (off and off[1] or 0)
    local y = hy + (f.sUIteCellY or 0) * s + (off and off[2] or 0)
    f:SetScale(s)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", f.sUIteRoot or S.root, "TOPLEFT", x / s, -y / s)
end

-- Blizzard frames a layout replaces are moved into a hidden frame. They keep
-- their events, so they still work and can be brought back. Edit Mode clients
-- (and some classic code) move or re-show frames later, so every hidden frame is
-- watched: if it gets a new parent or is shown again, it is hidden again (at once,
-- or when combat ends for protected frames, which meanwhile get alpha 0).
local hidden = {}   -- frame name -> { frame, original parent, was shown, alpha }
local rehideQueue = {}
R.hidden = hidden

-- The Blizzard frames each parent type replaces, for exports from before sUIte 0.4.0
-- (which have no `hideOthers`). Newer exports list them in `replaces`. (Action bars
-- are replaced per layer: only the Blizzard bars the design really shows.)
local TYPE_REPLACES = {
    ["pet bar"] = { "PetActionBar", "PetActionBarFrame" },
    ["stance bar"] = { "StanceBar", "StanceBarFrame" },
    ["micro menu"] = { "MicroMenuContainer", "MicroMenu", "MicroButtonAndBagsBar" },
    ["cast bar"] = { "PlayerCastingBarFrame", "CastingBarFrame" },
    ["xp bar"] = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer", "StatusTrackingBarManager",
        "MainMenuExpBar", "ReputationWatchBar", "MainMenuBarMaxLevelBar" },
    ["reputation bar"] = { "ReputationWatchBar", "SecondaryStatusTrackingBarContainer" },
    ["mini map"] = { "MinimapBorder", "MinimapBorderTop", "MinimapZoneTextButton", "MinimapCluster.BorderTop",
        "MiniMapWorldMapButton", "MinimapToggleButton", "MinimapZoomIn", "MinimapZoomOut", "GameTimeFrame" },
    ["chat widget"] = { "ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton", "ChatFrame1ButtonFrame" },
    ["quest tracker"] = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame" },
    ["buff bar"] = { "BuffFrame" },
    ["debuff bar"] = { "DebuffFrame" },
}
local BAR_REPLACES = {
    [1] = { "MainMenuBar", "MainActionBar", "MainMenuBarArtFrame" }, [2] = { "MultiBarBottomLeft" },
    [3] = { "MultiBarBottomRight" }, [4] = { "MultiBarRight" }, [5] = { "MultiBarLeft" }, [6] = { "MultiBar5" },
    [7] = { "MultiBar6" }, [8] = { "MultiBar7" }, pet = { "PetActionBar", "PetActionBarFrame" },
    stance = { "StanceBar", "StanceBarFrame" },
}

-- The names a parent hides: its `replaces` (newer exports, only when hideOthers is on), or
-- for older exports its `replaces` plus what its type and layers take over.
function R.ReplacesOf(p)
    if p.hideOthers == false or p.skin or p.settings then return {} end
    local list, seen = {}, {}
    local function add(names)
        for _, n in ipairs(names or {}) do
            if type(n) == "string" and not seen[n] then seen[n] = true; list[#list + 1] = n end
        end
    end
    if type(p.replaces) == "table" then add(p.replaces) elseif type(p.replaces) == "string" then add({ p.replaces }) end
    if p.hideOthers == nil then
        add(TYPE_REPLACES[tostring(p.type or ""):lower()])
        local index = 0
        for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
            local k = tostring(l.kind or ""):lower()
            if k == "actionbar" and S.ActionBars then
                index = index + 1
                add(BAR_REPLACES[S.ActionBars.ResolveBar(l, index)])
            elseif k == "micromenu" then add(TYPE_REPLACES["micro menu"])
            elseif k == "bags" then add({ "BagsBar" })
            elseif k == "chat" then add(TYPE_REPLACES["chat widget"])
            elseif k == "questlist" then add(TYPE_REPLACES["quest tracker"]) end
        end
        if p.group == "raid" then add({ "CompactRaidFrameContainer", "CompactRaidFrameManager" }) end
        if p.group == "party" then add({ "CompactPartyFrame" }) end
    end
    return list
end

local function Resolve(n)
    if S.Widgets then return S.Widgets.Resolve(n) end
    local fr = _G[n]
    return type(fr) == "table" and fr or nil
end

local function IsFrame(fr) return fr.GetObjectType ~= nil and fr.HookScript ~= nil end

-- Hides one Blizzard frame (or texture) the way that is safe for it right now.
local function HideNow(n, h)
    local fr = h[1]
    if InCombatLockdown() and fr.IsProtected and fr:IsProtected() then
        -- protected frames can't be moved or hidden in combat: make them invisible meanwhile
        pcall(fr.SetAlpha, fr, 0)
        rehideQueue[n] = true
        return
    end
    if fr.GetParent and fr:GetParent() ~= hiddenParent then pcall(fr.SetParent, fr, hiddenParent) end
    if fr.HideBase then pcall(fr.HideBase, fr) else pcall(fr.Hide, fr) end
end

-- (kept in a weak side table: writing keys into Blizzard frames taints them)
local watchedFrames = setmetatable({}, { __mode = "k" })
local function Watch(n, fr)
    if watchedFrames[fr] or not hooksecurefunc then return end
    watchedFrames[fr] = true
    local function again()
        local h = hidden[n]
        if not h or h[1] ~= fr or h.busy then return end
        h.busy = true
        HideNow(n, h)
        h.busy = false
    end
    if IsFrame(fr) then
        fr:HookScript("OnShow", again)
    else
        hooksecurefunc(fr, "Show", again)
    end
    if fr.SetParent then hooksecurefunc(fr, "SetParent", function(_, parent) if parent ~= hiddenParent then again() end end) end
end

function R.HideBlizzard(names)
    if not sUIteDB.hideBlizzard then return end
    if type(names) == "string" then names = { names } end
    for _, n in ipairs(names) do
        local fr = Resolve(n)
        if hidden[n] then hidden[n].keep = true end   -- (still wanted: see R.BeginHide)
        if not hidden[n] and type(fr) == "table" and fr.Hide and fr.GetParent then
            local okP, parent = pcall(fr.GetParent, fr)
            local okS, shown = pcall(fr.IsShown, fr)
            local okA, alpha = pcall(function() return fr:GetAlpha() end)
            local h = { fr, okP and parent or UIParent, okS and shown, okA and alpha or 1 }
            hidden[n] = h
            Watch(n, fr)
            h.busy = true
            HideNow(n, h)
            h.busy = false
        end
    end
end

-- S.ApplyActive (0.6.0): instead of giving every frame back and hiding it again (which moves
-- Blizzard frames back and forth on every change), BeginHide marks every hidden frame unwanted,
-- the parents in use mark theirs again (R.HideBlizzard), and EndHide gives back only the frames
-- nothing hides any more.
function R.BeginHide()
    for _, h in pairs(hidden) do h.keep = false end
end

function R.EndHide()
    local gone = {}
    for n, h in pairs(hidden) do
        if h.keep == false then gone[#gone + 1] = n end
    end
    R.RestoreBlizzard(gone)
end

-- names = nil: every hidden frame; else only those names.
function R.RestoreBlizzard(names)
    local list = names
    if not list then
        list = {}
        for n in pairs(hidden) do list[#list + 1] = n end
    end
    for _, n in ipairs(list) do
        local h = hidden[n]
        local fr, parent, wasShown, alpha = h and h[1], h and h[2], h and h[3], h and h[4]
        hidden[n] = nil
        rehideQueue[n] = nil
        if not fr then
            -- (already given back)
        elseif InCombatLockdown() and fr.IsProtected and fr:IsProtected() then
            pcall(fr.SetAlpha, fr, alpha or 1)
        else
            pcall(fr.SetParent, fr, parent)
            pcall(fr.SetAlpha, fr, alpha or 1)
            if wasShown then
                if fr.ShowBase then pcall(fr.ShowBase, fr) else pcall(fr.Show, fr) end
            end
        end
    end
end

-- Checks every hidden frame again (after login, Edit Mode layout changes, combat).
function R.ReHide()
    if InCombatLockdown() then return end
    for n, h in pairs(hidden) do
        rehideQueue[n] = nil
        local fr = h[1]
        if fr:GetParent() ~= hiddenParent or (fr.GetAlpha and fr:GetAlpha() == 0 and h[4] ~= 0) then
            pcall(fr.SetAlpha, fr, h[4] or 1)
            HideNow(n, h)
        end
    end
end

-- A parent hides Blizzard frames only while it is in use.
local function ParentInUse(layout, p)
    if p.sUIteSuppressed then return false end
    local key = layout.key .. "/" .. tostring(p.id or p.name)
    if p.disabled and not S.IsParentOff then return false end
    if p.disabled and S.IsParentOff(key, p) then return false end
    return true
end

-- Hides the Blizzard frames that the layout's shown parents replace.
function R.HideReplaced(layout)
    for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
        if ParentInUse(layout, p) then
            local names = R.ReplacesOf(p)
            if #names > 0 then pcall(R.HideBlizzard, names) end
        end
    end
end

-- Things a layer does while its parent is in use (move the chat in, take key bindings...).
local function Activate(f, on)
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        if lf.sUIteActivate then
            local ok, err = pcall(lf.sUIteActivate, on and not lf.sUIteDisabled)
            if not ok then S.Debug("Layer activation failed: " .. tostring(err)) end
        end
    end
end

local function TurnOff(f)
    f.sUIteOn = false
    if f.sUIteSkin then
        if S.Skins then S.Skins.Disable(f) end
        Activate(f, false)
        return
    end
    if f.sUIteMover then f.sUIteMover:Hide() end
    if f.sUIteWatched and UnregisterUnitWatch then UnregisterUnitWatch(f) end
    f:Hide()
    if f.sUIteHasActionBar then R.BindActionKeys(f, false) end
    if f.sUIteHasMinimap and R.minimapOwner and R.minimapOwner:GetParent() == f then R.RestoreMinimap() end
    Activate(f, false)
end

-- Hides a layout that is no longer in use. Its frames are kept (the game can't
-- delete frames); turning it on again shows them.
function R.HideLayout(layout)
    for _, f in ipairs(layout.frames or {}) do TurnOff(f) end
    for _, c in ipairs(layout.groupContainers or {}) do
        if UnregisterStateDriver then pcall(UnregisterStateDriver, c, "visibility") end
        c:Hide()
    end
end

function R.ShowLayout(layout)
    for _, f in ipairs(layout.frames or {}) do
        local def = f.sUIteDef
        if f.sUIteSkin then
            if def.sUIteSuppressed or S.FrameHidden(f) then
                TurnOff(f)
            else
                if S.Skins then S.Skins.Enable(f) end
                Activate(f, true)
            end
        elseif def.sUIteSuppressed or f.sUIteSettings or S.FrameHidden(f) then
            if f.sUIteSettings and not def.sUIteSuppressed and f:IsShown() then
                R.Position(f)   -- an open settings window stays open
            else
                TurnOff(f)
            end
        else
            f.sUIteOn = true
            R.Position(f)
            if f.sUIteWatched and RegisterUnitWatch then
                RegisterUnitWatch(f)
            else
                f:Show()
            end
            if f.sUIteHasActionBar then R.BindActionKeys(f, true) end
            if f.sUIteShowWhen then R.ApplyShowWhen(f) end
            if f.sUIteHasMinimap then
                for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                    if lf.sUIteMinimap and not lf.sUIteDisabled then R.PlaceMinimap(lf, lf.sUIteMinimap) end
                end
            end
            Activate(f, true)
        end
    end
    R.ApplyGroupDrivers(layout)
end

---------------------------------------------------------------------------
-- Parent visibility conditions (`showWhen` = always / target / combat / group) for plain,
-- non-secure parents. A "Threat Meter" parent follows the setting threat.show (always /
-- target) instead. target = the player has a target it can attack (UnitCanAttack).
---------------------------------------------------------------------------
R.conditional = {}   -- parent frames with a condition
local inCombat = false

function R.ShowWhenOf(p)
    if type(p) ~= "table" then return "always" end
    if tostring(p.type or ""):lower() == "threat meter" then
        local s = tostring(R.Setting("threat.show", "target")):lower()
        return s == "always" and "always" or "target"
    end
    local when = type(p.showWhen) == "string" and p.showWhen:lower() or "always"
    if when ~= "target" and when ~= "combat" and when ~= "group" then when = "always" end
    return when
end

local function ConditionMet(when)
    if when == "target" then
        if not (UnitExists and UnitExists("target")) then return false end
        if not UnitCanAttack then return true end
        local ok, can = pcall(UnitCanAttack, "player", "target")
        if not ok then return true end
        if S.Bindings and S.Bindings.IsSecret(can) then return true end
        return can == true or can == 1
    elseif when == "combat" then
        return inCombat or (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) == true
    elseif when == "group" then
        return (IsInGroup and IsInGroup()) == true or (IsInRaid and IsInRaid()) == true
    end
    return true
end
R.ConditionMet = ConditionMet

function R.ApplyShowWhen(f)
    if not f.sUIteShowWhen or not f.sUIteOn or f.sUIteWatched then return end
    if InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
    local want = S.unlocked or ConditionMet(R.ShowWhenOf(f.sUIteDef))
    if want and not f:IsShown() then f:Show() elseif not want and f:IsShown() then f:Hide() end
end

function R.ApplyAllShowWhen()
    for _, f in ipairs(R.conditional) do R.ApplyShowWhen(f) end
end

local condEvents = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
                     "PLAYER_ENTERING_WORLD", "UNIT_FACTION", "UNIT_FLAGS" }) do
    pcall(condEvents.RegisterEvent, condEvents, e)
end
condEvents:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then inCombat = false end
    if (event == "UNIT_FACTION" or event == "UNIT_FLAGS") and unit ~= "target" then return end
    if #R.conditional > 0 then R.ApplyAllShowWhen() end
end)

---------------------------------------------------------------------------
-- Party and raid frames. Each group parent's cells live in a container whose
-- visibility a secure state driver sets, so it switches in combat too:
--   Raid Frames, when = "raid":   shown in a raid
--   Raid Frames, when = "always": shown in a raid; in a party a second set of cells
--                                 (player, party1-4) drawn like the raid cells is shown
--   Party Frames: hidden in a raid when the design has Raid Frames in use, and also in a
--                 party when those Raid Frames have when = "always"
---------------------------------------------------------------------------
local function InUseFrames(layout, p)
    for _, f in ipairs(layout.frames or {}) do
        if f.sUIteDef == p and f.sUIteOn then return true end
    end
    return false
end

function R.GroupDriver(layout, c)
    local p = c.sUIteGroupDef
    if c.sUIteMode == "raid" then return "[group:raid] show; hide" end
    if c.sUIteMode == "partyAsRaid" then
        if R.RaidWhen(p) ~= "always" then return "hide" end
        return "[group:raid] hide; [group:party] show; hide"
    end
    -- party frames: look for raid frames in use in the same design
    for _, other in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
        if other ~= p and tostring(other.group or ""):lower() == "raid" and InUseFrames(layout, other) then
            if R.RaidWhen(other) == "always" then return "[group] hide; show" end
            return "[group:raid] hide; show"
        end
    end
    return nil
end

function R.ApplyGroupDrivers(layout)
    if InCombatLockdown() then return end
    for _, c in ipairs(layout.groupContainers or {}) do
        local driver = R.GroupDriver(layout, c)
        c.sUIteDriver = driver
        if UnregisterStateDriver then pcall(UnregisterStateDriver, c, "visibility") end
        if S.unlocked then
            -- unlocked: raid and party cells can be moved; the party copy of raid cells stays hidden
            c:SetShown(c.sUIteMode ~= "partyAsRaid")
        elseif driver and RegisterStateDriver then
            pcall(RegisterStateDriver, c, "visibility", driver)
        else
            c:Show()
        end
    end
end

-- Group parents (party, raid, boss, arena) get one cell per unit; the cell
-- replaces the unit in every id ("uf.party1.health" -> "uf.party3.health").
-- `as` puts another unit in a raid cell (the party version of raid frames).
local function CellRemap(group, i, as)
    if group == "party" then
        return function(s) return (s:gsub("party%d+", "party" .. i)) end, "party" .. i
    elseif group == "raid" then
        local u = as or ("raid" .. i)
        return function(s) return (s:gsub("uf%.raid%d*%.", "uf." .. u .. "."):gsub("^raid%d*$", u)) end, u
    elseif group == "boss" then
        return function(s) return (s:gsub("boss%d+", "boss" .. i)) end, "boss" .. i
    elseif group == "arena" then
        return function(s) return (s:gsub("arena%d+", "arena" .. i)) end, "arena" .. i
    end
    return nil, nil
end

-- The sections of a Settings Window that include this parent (see Settings.lua).
local TYPE_SECTIONS = {
    ["pet bar"] = "settings.bars.pet.bar", ["stance bar"] = "settings.bars.stance.bar",
    ["micro menu"] = "settings.bars.micro.menu", ["bag bar"] = "settings.bars.bag.bar", bags = "settings.widgets.bags",
    ["chat widget"] = "settings.widgets.chat", ["quest tracker"] = "settings.widgets.quest.tracker",
    ["damage meter"] = "settings.widgets.damage.meter", ["healing meter"] = "settings.widgets.healing.meter",
    ["threat meter"] = "settings.widgets.threat.meter", ["buff bar"] = "settings.bars.buff.bars",
    ["debuff bar"] = "settings.bars.debuff.bars", ["mini map"] = "settings.maps.mini.map",
    ["action bars"] = "settings.bars.action.bars", ["cast bar"] = "settings.bars.cast.bar",
    ["xp bar"] = "settings.bars.xp.bar", ["reputation bar"] = "settings.bars.reputation.bar",
}
local METER_SECTIONS = { healing = "settings.widgets.healing.meter", hps = "settings.widgets.healing.meter",
    threat = "settings.widgets.threat.meter" }

local function SectionsFor(p)
    local list, seen = {}, {}
    local function add(id) if id and not seen[id] then seen[id] = true; list[#list + 1] = id end end
    local unit = type(p.unit) == "string" and p.unit or nil
    local map = {
        player = "settings.unit.frames.player.frame", target = "settings.unit.frames.target.frame",
        targettarget = "settings.unit.frames.target.of.target", focus = "settings.unit.frames.focus.frame",
        focustarget = "settings.unit.frames.focus.target", pet = "settings.unit.frames.pet.frame",
    }
    local groups = {
        party = "settings.unit.frames.party.frames", raid = "settings.unit.frames.raid.frames",
        boss = "settings.unit.frames.boss.frames", arena = "settings.unit.frames.arena.frames",
    }
    if p.group and groups[p.group] then add(groups[p.group])
    elseif unit and map[unit] then add(map[unit]) end
    if p.skin then add("settings.windows.skins") end
    add(TYPE_SECTIONS[tostring(p.type or ""):lower()])
    local barIndex = 0
    for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
        local k = tostring(l.kind or ""):lower()
        if k == "actionbar" then
            barIndex = barIndex + 1
            local bar = S.ActionBars and S.ActionBars.ResolveBar(l, barIndex) or 1
            if bar == "pet" then add("settings.bars.pet.bar")
            elseif bar == "stance" then add("settings.bars.stance.bar")
            else add("settings.bars.action.bars") end
        end
        if k == "minimap" or k == "map" then add("settings.maps.mini.map") end
        if k == "custom" then add("settings.widgets.custom.elements") end
        if k == "micromenu" then add("settings.bars.micro.menu") end
        if k == "bags" then add("settings.bars.bag.bar"); add("settings.widgets.bags") end
        if k == "chat" or k == "chatinput" then add("settings.widgets.chat") end
        if k == "questlist" then add("settings.widgets.quest.tracker") end
        if k == "meter" then add(METER_SECTIONS[tostring(l.mode or ""):lower()] or "settings.widgets.damage.meter") end
        if k == "aura" and S.Widgets then
            add(S.Widgets.AuraFilter(l, p.type) == "HARMFUL" and "settings.bars.debuff.bars" or "settings.bars.buff.bars")
        end
        if k == "bar" and type(l.source) == "string" then
            if l.source:match("%.cast$") then add("settings.bars.cast.bar") end
            if l.source:match("%.xp$") or l.source:match("%.xp%.rested$") then add("settings.bars.xp.bar") end
            if l.source:match("%.reputation$") then add("settings.bars.reputation.bar") end
        end
    end
    return list
end
R.SectionsFor = SectionsFor

-- A parent that is only a cast bar (cast bars, pictures, texts, cast icons) is hidden
-- as a whole while its unit isn't casting, so it is a plain frame, not a unit button.
local function IsCastParent(p)
    if p.settings then return false end
    local cast = false
    for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
        local k = tostring(l.kind or "shape"):lower()
        if k == "bar" then
            if type(l.source) == "string" and l.source:match("%.cast$") then cast = true else return false end
        elseif k ~= "shape" and k ~= "text" and k ~= "casticon" then
            return false
        end
    end
    return cast
end
R.IsCastParent = IsCastParent

-- A parent outside the page may have a layer named "close": a button over it closes the parent.
local function AddCloseButton(f, p)
    for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
        if tostring(l.name or l.id or ""):lower():find("close", 1, true) then
            local close = CreateFrame("Button", nil, f)
            close:SetPoint("TOPLEFT", f, "TOPLEFT", l.x or 0, -(l.y or 0))
            close:SetSize(l.w or 24, l.h or 24)
            close:SetFrameLevel(f.sUIteTopLevel or (f:GetFrameLevel() + 40))
            local hl = close:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.15)
            close:SetScript("OnClick", function() S.SetOpened(f.sUIteKey, false) end)
            return
        end
    end
end

-- Draw order: parents with `stack = n` lie above every parent without it, n = 1 on top, then 2...
-- Each stack number gets a band of frame levels as tall as its tallest parent needs (12 per
-- layer, see BuildOne), counted over every registered design, so it works across designs.
local stackCache
function R.StackLevel(p)
    local n = tonumber(p and p.stack)
    if not n or n < 1 then return nil end
    n = math.floor(n)
    if not stackCache or stackCache.count ~= #S.layouts then
        local plainTop, spans = 0, {}
        for _, layout in ipairs(S.layouts) do
            for _, q in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
                local span = (type(q.layers) == "table" and #q.layers or 0) * 12 + 60
                local k = tonumber(q.stack)
                if k and k >= 1 then
                    k = math.floor(k)
                    spans[k] = math.max(spans[k] or 0, span)
                else
                    plainTop = math.max(plainTop, span)
                end
            end
        end
        local keys = {}
        for k in pairs(spans) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return a > b end)
        local levels, level = {}, 20 + plainTop
        for _, k in ipairs(keys) do
            levels[k] = level
            level = level + spans[k]
        end
        if level > 9900 then
            S.Debug("Stacked parents need frame levels up to " .. level .. "; the game allows 10000.")
        end
        stackCache = { count = #S.layouts, levels = levels }
    end
    local level = stackCache.levels[n]
    if level and level > 9000 then level = 9000 end
    return level
end

-- When Raid Frames show: the setting raid.when once the player has chosen it, else the design's `when`.
function R.RaidWhen(p)
    if S.Config and S.Config.IsSet and S.Config.Get then
        local ok, set = pcall(S.Config.IsSet, "raid.when")
        if ok and set then return tostring(S.Config.Get("raid.when") or "raid"):lower() end
    end
    return tostring(p and p.when or "raid"):lower()
end

local function BuildOne(layout, p, index, unit, cell, cellX, cellY, remap, holder)
    local key = layout.key .. "/" .. tostring(p.id or p.name or index)
    local root = S.RootFor(layout)
    local castParent = IsCastParent(p)
    local skin = type(p.skin) == "table"
    -- Unit frames are clickable: left-click targets the unit, right-click opens its menu.
    local f
    if unit and p.click ~= false and not castParent and not skin then
        local ok, btn = pcall(CreateFrame, "Button", nil, holder or root, "SecureUnitButtonTemplate")
        if ok and btn then
            f = btn
            f:SetAttribute("type1", "target")
            f:SetAttribute("type2", "togglemenu")
            -- Release only: SecureUnitButton_OnClick runs its action on EVERY click it gets (it has
            -- no ActionButtonUseKeyDown logic), so "AnyDown" too would target twice and open and
            -- close the menu again. (This is what Blizzard's own unit frames register.)
            f:RegisterForClicks("AnyUp")
        end
    end
    f = f or CreateFrame("Frame", nil, holder or root)
    f.sUIteDef, f.sUIteKey, f.sUIteLayout, f.sUIteRoot = p, key, layout, root
    f.sUIteCastParent = castParent
    f.sUIteSkin = skin or nil
    f.sUIteCell, f.sUIteCellX, f.sUIteCellY = cell, cellX, cellY
    f.sUIteSections = SectionsFor(p)
    if R.ShowWhenOf(p) ~= "always" or tostring(p.type or ""):lower() == "threat meter" then
        f.sUIteShowWhen = true
        R.conditional[#R.conditional + 1] = f
    end
    f.sUIteLayerFrames = {}
    pcall(f.SetFrameStrata, f, p.strata or (p.settings and "DIALOG") or "MEDIUM")
    f:SetSize(p.w or 100, p.h or 100)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    if p.alpha then f:SetAlpha(p.alpha) end
    R.Position(f)
    -- draw order (parent field `stack`, 1 = on top of everything else)
    local stackLevel = R.StackLevel(p)
    if stackLevel then
        pcall(f.SetFrameLevel, f, stackLevel)
        f.sUIteStack = math.floor(tonumber(p.stack))
    end

    local layers = type(p.layers) == "table" and p.layers or {}
    local base = f:GetFrameLevel()
    local barIndex = 0
    -- Each layer may use up to 10 frame levels (bar slices, heal, shields, outline),
    -- so space them 12 apart: a later layer always draws above an earlier one.
    for i, l in ipairs(layers) do
        local kind = tostring(l.kind or ""):lower()
        if kind == "actionbar" then barIndex = barIndex + 1 end
        local ok, lfOrErr = pcall(R.Layer, layout, f, p, l, base + i * 12, unit,
            { remap = remap, castParent = castParent and f or nil, barIndex = barIndex, parentType = p.type })
        if ok then
            f.sUIteLayerFrames[#f.sUIteLayerFrames + 1] = lfOrErr
            if kind == "actionbar" then f.sUIteHasActionBar = true end
            if kind == "minimap" or kind == "map" then f.sUIteHasMinimap = true end
        else
            S.Warn("layer:" .. key .. i, "Could not build layer '" .. tostring(l.name or l.id or i)
                .. "' in '" .. tostring(p.name or p.id) .. "': " .. tostring(lfOrErr))
        end
    end
    f.sUIteTopLevel = base + #layers * 12 + 12
    -- designed controls (toggles, sliders, tabs, scroll areas...) work in any parent
    if S.Controls and S.Controls.HasControls and S.Controls.HasControls(p) then
        local ok, err = pcall(S.Controls.Attach, f, layout, p)
        if not ok then S.Warn("controls:" .. key, "Could not set up the controls of '" .. tostring(p.name or p.id)
            .. "': " .. tostring(err)) end
    end

    -- (a window skin keeps the Blizzard window's own close button)
    if p.offscreen and not p.settings and not skin then
        pcall(AddCloseButton, f, p)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function() if not InCombatLockdown() then f:StartMoving() end end)
        f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    end
    if unit and not skin then
        f:SetAttribute("unit", unit)
        -- (a cast bar parent shows itself while its unit casts, so it isn't watched)
        if unit ~= "player" and RegisterUnitWatch and not castParent then
            RegisterUnitWatch(f)
            f.sUIteWatched = true
        end
    end
    if p.settings and S.Settings then
        f.sUIteSettings = true
        f:Hide()
        local ok, err = pcall(S.Settings.Attach, f, layout, p)
        if not ok then S.Warn("settings:" .. key, "Could not build the settings window: " .. tostring(err)) end
    end
    layout.frames = layout.frames or {}
    layout.frames[#layout.frames + 1] = f
    f:Hide()
    return f
end

-- A container for a party or raid parent's cells (see R.GroupDriver).
local function GroupContainer(layout, p, mode)
    local c = CreateFrame("Frame", nil, S.RootFor(layout))
    c:SetAllPoints(S.RootFor(layout))
    c.sUIteGroupDef, c.sUIteMode = p, mode
    layout.groupContainers = layout.groupContainers or {}
    layout.groupContainers[#layout.groupContainers + 1] = c
    return c
end

function R.Parent(layout, p, index)
    local unit = type(p.unit) == "string" and p.unit:lower() or nil
    if unit == "" then unit = nil end
    if unit and not S.Bindings.IsUnit(unit) then
        S.Warn("unit:" .. layout.key .. tostring(index), "Parent '" .. tostring(p.name or p.id) .. "' has an unknown unit: " .. unit)
        unit = nil
    end
    local group = type(p.group) == "string" and p.group:lower() or nil
    local count = tonumber(p.count) or 0
    if group and count > 0 then
        local gap = 4
        local holder
        if group == "raid" then holder = GroupContainer(layout, p, "raid")
        elseif group == "party" then holder = GroupContainer(layout, p, "party") end
        for i = 1, count do
            local remap, cellUnit = CellRemap(group, i)
            if remap then
                local col, row = 0, i - 1
                if group == "raid" then col, row = math.floor((i - 1) / 5), (i - 1) % 5 end
                BuildOne(layout, p, index, cellUnit, i, col * ((p.w or 100) + gap), row * ((p.h or 100) + gap), remap, holder)
            end
        end
        -- Raid frames that are also used in a party: the player and party1-4 in the first column.
        -- (Always built: the setting raid.when may turn them on later; R.GroupDriver hides them.)
        if group == "raid" then
            local partyHolder = GroupContainer(layout, p, "partyAsRaid")
            for i = 1, math.min(5, count) do
                local as = i == 1 and "player" or ("party" .. (i - 1))
                local remap, cellUnit = CellRemap("raid", i, as)
                local f = BuildOne(layout, p, index, cellUnit, i, 0, (i - 1) * ((p.h or 100) + gap), remap, partyHolder)
                f.sUItePartyCell = true
            end
        end
        return
    end
    BuildOne(layout, p, index, unit, nil, 0, 0, nil)
end

function R.Layout(layout)
    if type(layout.parents) ~= "table" then
        S.Warn("noparents:" .. layout.folder, "'" .. layout.name .. "' has no parents.")
        return
    end
    for i, p in ipairs(layout.parents) do
        local ok, err = pcall(R.Parent, layout, p, i)
        if not ok then
            S.Warn("parent:" .. layout.folder .. i, "Could not build parent '" .. tostring(p.name or p.id or i)
                .. "' in '" .. layout.name .. "': " .. tostring(err))
        end
    end
end

---------------------------------------------------------------------------
-- Previews (the conflict window's thumbnails): a parent drawn without secure
-- frames, bindings or custom code, scaled to fit `maxW` x `maxH`.
---------------------------------------------------------------------------
local previews = {}
function R.Preview(layout, p, holder, maxW, maxH)
    local key = layout.key .. "/" .. tostring(p.id or p.name)
    local box = previews[key]
    if not box then
        box = CreateFrame("Frame", nil, holder)
        box:SetSize(p.w or 100, p.h or 100)
        local remap = p.group and CellRemap(p.group, 1) or nil
        for i, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
            local ok, err = pcall(R.Layer, layout, box, p, l, box:GetFrameLevel() + i * 12, p.unit,
                { preview = true, remap = remap })
            if not ok then S.Debug("Preview of '" .. tostring(l.name) .. "' failed: " .. tostring(err)) end
        end
        previews[key] = box
    end
    box:SetParent(holder)
    local s = math.min(maxW / (p.w or 100), maxH / (p.h or 100))
    if s <= 0 then s = 1 end
    box:SetScale(s)
    box:ClearAllPoints()
    box:SetPoint("CENTER", holder, "CENTER", 0, 0)
    box:SetFrameLevel(holder:GetFrameLevel() + 1)
    box:Show()
    return box
end

function R.HidePreviews()
    for _, box in pairs(previews) do box:Hide() end
end

---------------------------------------------------------------------------
-- Moving frames: /suite unlock and /suite lock
---------------------------------------------------------------------------
local function SaveOffset(f)
    local root = f.sUIteRoot or S.root
    local s = f:GetEffectiveScale() / root:GetEffectiveScale()
    local left, top, rl, rt = f:GetLeft(), f:GetTop(), root:GetLeft(), root:GetTop()
    local hx, hy = R.HomeXY(f, S.FrameScale(f))
    if left and top and rl and rt then
        sUIteDB.offsets[f.sUIteKey] = {
            math.floor(left * s - rl - hx - (f.sUIteCellX or 0) * s + 0.5),
            math.floor(rt - top * s - hy - (f.sUIteCellY or 0) * s + 0.5),
        }
    end
    pcall(f.SetUserPlaced, f, false)
    -- group cells share one offset: move them all
    for _, other in ipairs(f.sUIteLayout and f.sUIteLayout.frames or {}) do
        if other.sUIteKey == f.sUIteKey then R.Position(other) end
    end
end

local function GetMover(f)
    if f.sUIteMover then return f.sUIteMover end
    local m = CreateFrame("Frame", nil, f)
    m:SetAllPoints(f)
    m:SetFrameLevel(f.sUIteTopLevel or (f:GetFrameLevel() + 20))
    local t = m:CreateTexture(nil, "OVERLAY")
    t:SetAllPoints()
    t:SetColorTexture(0.21, 0.65, 0.67, 0.35)
    local fs = m:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("CENTER")
    fs:SetText((f.sUIteDef.name or f.sUIteDef.id or "Frame") .. (f.sUIteCell and (" " .. f.sUIteCell) or ""))
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:SetScript("OnDragStart", function()
        if not InCombatLockdown() then f:StartMoving() end
    end)
    m:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if not InCombatLockdown() then SaveOffset(f) end
    end)
    f.sUIteMover = m
    return m
end

function R.SetUnlocked(on, quiet)
    if InCombatLockdown() then
        S.Print("You can't move frames in combat.")
        return
    end
    if #S.parents == 0 then
        S.Print("There is nothing to move yet.")
        return
    end
    -- set first: cast bars stay visible while unlocked (Bindings.ShowCast)
    S.unlocked = on
    for _, f in ipairs(S.parents) do
        if on then
            -- Show frames for missing units (no target etc.) so they can be moved too.
            if f.sUIteWatched and UnregisterUnitWatch then UnregisterUnitWatch(f) end
            f:Show()
            GetMover(f):Show()
        else
            if f.sUIteMover then f.sUIteMover:Hide() end
            if f.sUIteWatched and RegisterUnitWatch then RegisterUnitWatch(f) end
        end
    end
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then R.ApplyGroupDrivers(layout) end
    end
    if not on then pcall(S.Bindings.RefreshAll) end   -- idle cast bars hide again
    pcall(R.ApplyAllShowWhen)                         -- parents with a show condition
    if quiet then return end
    S.Print(on and "Frames unlocked. Drag them with the left mouse button, then type /suite lock."
                or "Frames locked.")
end

---------------------------------------------------------------------------
-- Settings this file owns: names, unit frame / cast bar / XP toggles, threat visibility.
---------------------------------------------------------------------------
-- combat = true: only values and texts change, nothing protected (safe to set in combat)
local function Bool(key, label, section, combat)
    R.DefineSetting(key, { kind = "bool", default = true, label = label, section = section, combat = combat })
end
R.DefineSetting("names.format", { kind = "choice", default = "full", label = "Names shown as", section = "names", combat = true,
    choices = { { value = "full", label = "Full name" }, { value = "first", label = "First name" },
        { value = "last", label = "Last name" } } })
Bool("unitframes.incomingheal", "Incoming heals", "unitframes", true)
Bool("unitframes.shield", "Shields", "unitframes", true)
Bool("unitframes.emptybehind", "Empty part shown behind", "unitframes")
Bool("unitframes.classcolors", "Class colours", "unitframes", true)
Bool("unitframes.portraits", "Portraits", "unitframes")
Bool("unitframes.elite", "Elite and rare icons", "unitframes")
Bool("unitframes.guild", "Guild names", "unitframes", true)
Bool("unitframes.powercolor", "Power type colours", "unitframes", true)
Bool("unitframes.healthgradient", "Health gradient", "unitframes", true)
Bool("castbar.lag", "Lag bar", "castbar", true)
Bool("castbar.spark", "Spark", "castbar", true)
Bool("castbar.icon", "Spell icon", "castbar")
Bool("xp.rested", "Rested XP", "xp", true)
Bool("xp.text", "XP text", "xp")
R.DefineSetting("xp.segments", { kind = "number", default = 10, min = 0, max = 20, step = 1, label = "Segments (0 = off)",
    section = "xp", combat = true })
R.DefineSetting("threat.show", { kind = "choice", default = "target", label = "Threat shown", section = "threat",
    choices = { { value = "always", label = "Always Visible" }, { value = "target", label = "Target Visible" } } })

local function RefreshValues()
    if S.Bindings and S.built then pcall(S.Bindings.RefreshAll) end
end
for _, key in ipairs({ "names.format", "unitframes.incomingheal", "unitframes.shield", "unitframes.classcolors",
                       "unitframes.guild", "castbar.lag", "castbar.spark", "xp.rested",
                       "unitframes.powercolor", "unitframes.healthgradient" }) do
    R.OnSetting(key, RefreshValues)
end
for _, key in ipairs({ "unitframes.portraits", "unitframes.elite", "unitframes.emptybehind", "castbar.icon", "xp.text" }) do
    R.OnSetting(key, function() R.ApplyToggles() end)
end
R.OnSetting("xp.segments", function()
    for _, t in ipairs(R.ticks) do
        if t.xp then pcall(R.DrawTicks, t) end
    end
end)
R.OnSetting("threat.show", function() R.ApplyAllShowWhen() end)
