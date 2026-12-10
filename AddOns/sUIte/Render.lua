-- sUIte: turns a layout table into frames.
--
-- Layout coordinates are design pixels on a 1920x1080 screen with (0,0) in
-- the top-left corner and y growing downwards, exactly like the designer's
-- canvas. Parent x/y are relative to the design screen; layer x/y are
-- relative to their parent.

local S = sUIte
local R = {}
S.Render = R

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"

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

-- "svg/hp.svg" inside layout folder "sUIte_MyUI" -> "Interface\AddOns\sUIte_MyUI\svg\hp.svg"
local function AssetPath(layout, file)
    if file:find("^[Ii]nterface[\\/]") or file:find("^[Ff]onts[\\/]") then
        return (file:gsub("/", "\\"))
    end
    return "Interface\\AddOns\\" .. layout.folder .. "\\" .. file:gsub("/", "\\")
end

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
            .. ". If you just added it, restart the game (a /reload is not enough for new files).")
        return nil
    end
    return vg
end

local function MakeBox(host, color, drawLayer)
    local t = host:CreateTexture(nil, drawLayer or "ARTWORK")
    t:SetColorTexture(ParseColor(color, 0.14, 0.17, 0.21, 0.8))
    return t
end

---------------------------------------------------------------------------
-- Layer kinds
---------------------------------------------------------------------------
-- "shape": a picture (SVG), or a coloured box if there is no SVG.
local function BuildShape(lf, layout, l)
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

-- "bar": a StatusBar. If the layer has an SVG, the SVG is the fill: it is
-- revealed by a clipping frame that follows the StatusBar's own fill texture.
-- The game moves that texture, so this works even when values are secret.
local function BuildBar(lf, layout, l, w, h)
    local bg = l.bg and MakeVector(lf, layout, l.bg, "BACKGROUND")
    if not bg and (l.bg or l.bgColor) then
        bg = MakeBox(lf, l.bgColor or "#0000007F", "BACKGROUND")
    end
    if bg then bg:SetAllPoints(lf) end

    local bar = CreateFrame("StatusBar", nil, lf)
    bar:SetFrameLevel(lf:GetFrameLevel() + 1)
    bar:SetAllPoints(lf)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local o = ORIENT[tostring(l.direction or "RIGHT"):upper()] or ORIENT.RIGHT
    bar:SetOrientation(o[1])
    bar:SetReverseFill(o[2])
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local tex = bar:GetStatusBarTexture()

    local fill, clip
    if l.svg then
        clip = CreateFrame("Frame", nil, bar)
        clip:SetFrameLevel(lf:GetFrameLevel() + 2)
        clip:SetClipsChildren(true)
        clip:SetAllPoints(tex)
        fill = MakeVector(clip, layout, l.svg, "ARTWORK")
        if fill then
            fill:SetPoint("TOPLEFT", lf, "TOPLEFT")
            fill:SetSize(w, h)
            tex:SetAlpha(0)     -- invisible: it only measures how full the bar is
        end
    end
    if not fill then
        if clip then clip:Hide() end
        clip = nil
        tex:SetVertexColor(ParseColor(l.color, 0.2, 0.75, 0.35, 1))
    end

    return { kind = "bar", bar = bar, clip = clip, name = l.name or l.id, smooth = l.smooth ~= false }
end

-- "text": a FontString, static (l.text) or bound to a value (l.bind).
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
    return { kind = "text", fs = fs, name = l.name or l.id }
end

function R.Layer(layout, parentFrame, p, l, level, unit)
    local w, h = l.w or p.w or 100, l.h or p.h or 100
    local lf = CreateFrame("Frame", nil, parentFrame)
    lf:SetFrameLevel(level)
    lf:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", l.x or 0, -(l.y or 0))
    lf:SetSize(w, h)
    if l.alpha then lf:SetAlpha(l.alpha) end

    local kind = tostring(l.kind or "shape"):lower()
    local widget
    if kind == "bar" then
        widget = BuildBar(lf, layout, l, w, h)
    elseif kind == "text" then
        widget = BuildText(lf, layout, l)
    else
        BuildShape(lf, layout, l)
    end
    if widget and l.bind then S.Bindings.Attach(widget, l.bind, unit) end
    if l.hidden then lf:Hide() end
end

---------------------------------------------------------------------------
-- Parents
---------------------------------------------------------------------------
function R.Position(f)
    local p = f.sUIteDef
    local off = sUIteDB.offsets[f.sUIteKey]
    local x = (p.x or 0) + (off and off[1] or 0)
    local y = (p.y or 0) + (off and off[2] or 0)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", S.root, "TOPLEFT", x, -y)
end

-- Blizzard frames a layout replaces are moved into a hidden frame. They keep
-- their events, so they still work and can be brought back when you switch to
-- a layout that doesn't replace them.
local hidden = {}   -- frame name -> { frame, original parent, was shown }

function R.HideBlizzard(names)
    if not sUIteDB.hideBlizzard then return end
    if type(names) == "string" then names = { names } end
    for _, n in ipairs(names) do
        local fr = _G[n]
        if not hidden[n] and type(fr) == "table" and fr.Hide and fr.GetParent then
            local okP, parent = pcall(fr.GetParent, fr)
            local okS, shown = pcall(fr.IsShown, fr)
            if pcall(fr.SetParent, fr, hiddenParent) then
                hidden[n] = { fr, okP and parent or UIParent, okS and shown }
            end
            pcall(fr.Hide, fr)
        end
    end
end

-- Puts back every Blizzard frame sUIte has hidden.
function R.RestoreBlizzard()
    for n, h in pairs(hidden) do
        local fr, parent, wasShown = h[1], h[2], h[3]
        pcall(fr.SetParent, fr, parent)
        if wasShown then pcall(fr.Show, fr) end
        hidden[n] = nil
    end
end

-- Hides the Blizzard frames the layout's parents replace.
function R.HideReplaced(layout)
    for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
        if p.replaces then pcall(R.HideBlizzard, p.replaces) end
    end
end

-- Hides a layout that is no longer in use. Its frames are kept, because the
-- game can't delete frames; switching back simply shows them again.
function R.HideLayout(layout)
    for _, f in ipairs(layout.frames or {}) do
        if f.sUIteMover then f.sUIteMover:Hide() end
        if f.sUIteWatched and UnregisterUnitWatch then UnregisterUnitWatch(f) end
        f:Hide()
    end
end

function R.ShowLayout(layout)
    for _, f in ipairs(layout.frames or {}) do
        R.Position(f)
        if f.sUIteWatched and RegisterUnitWatch then
            RegisterUnitWatch(f)
        else
            f:Show()
        end
    end
end

function R.Parent(layout, p, index)
    local key = layout.key .. "/" .. tostring(p.id or p.name or index)
    local unit = type(p.unit) == "string" and p.unit:lower() or nil
    if unit and not S.Bindings.IsUnit(unit) then
        S.Warn("unit:" .. key, "Parent '" .. tostring(p.name or p.id) .. "' has an unknown unit: " .. unit)
        unit = nil
    end

    -- Unit frames are clickable: left-click targets the unit, right-click opens its menu.
    local f
    if unit and p.click ~= false then
        local ok, btn = pcall(CreateFrame, "Button", nil, S.root, "SecureUnitButtonTemplate")
        if ok and btn then
            f = btn
            f:SetAttribute("type1", "target")
            f:SetAttribute("type2", "togglemenu")
            f:RegisterForClicks("AnyUp")
        end
    end
    f = f or CreateFrame("Frame", nil, S.root)

    f.sUIteDef, f.sUIteKey = p, key
    pcall(f.SetFrameStrata, f, p.strata or "MEDIUM")
    f:SetSize(p.w or 100, p.h or 100)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    if p.alpha then f:SetAlpha(p.alpha) end
    R.Position(f)

    local layers = type(p.layers) == "table" and p.layers or {}
    local base = f:GetFrameLevel()
    -- Each layer uses up to 3 frame levels (layer, bar, bar fill), so space them
    -- 4 apart: a later layer must always draw above an earlier layer's fill.
    for i, l in ipairs(layers) do
        local ok, err = pcall(R.Layer, layout, f, p, l, base + i * 4, unit)
        if not ok then
            S.Warn("layer:" .. key .. i, "Could not build layer '" .. tostring(l.name or l.id or i)
                .. "' in '" .. tostring(p.name or p.id) .. "': " .. tostring(err))
        end
    end
    f.sUIteTopLevel = base + #layers * 4 + 4

    -- Frames for units that may not exist (target, focus, party...) show and hide by themselves.
    if unit then
        f:SetAttribute("unit", unit)
        if unit ~= "player" and RegisterUnitWatch then
            RegisterUnitWatch(f)
            f.sUIteWatched = true
        end
    end

    layout.frames = layout.frames or {}
    layout.frames[#layout.frames + 1] = f
end

function R.Layout(layout)
    if type(layout.parents) ~= "table" then
        S.Warn("noparents:" .. layout.folder, "Layout '" .. layout.name .. "' has no parents.")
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
-- Moving frames: /suite unlock and /suite lock
---------------------------------------------------------------------------
local function SaveOffset(f)
    local root, p = S.root, f.sUIteDef
    local left, top, rl, rt = f:GetLeft(), f:GetTop(), root:GetLeft(), root:GetTop()
    if left and top and rl and rt then
        sUIteDB.offsets[f.sUIteKey] = {
            math.floor(left - rl - (p.x or 0) + 0.5),
            math.floor(rt - top - (p.y or 0) + 0.5),
        }
    end
    pcall(f.SetUserPlaced, f, false)
    R.Position(f)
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
    fs:SetText(f.sUIteDef.name or f.sUIteDef.id or "Frame")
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
    S.unlocked = on
    if quiet then return end
    S.Print(on and "Frames unlocked. Drag them with the left mouse button, then type /suite lock."
                or "Frames locked.")
end
