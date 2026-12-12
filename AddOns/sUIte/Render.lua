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
        healS = heal, absorbS = absorb, restedS = rested, lagS = lag,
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
                local bar = ClipBar(lf, layout, file, sx, sy, s.w or 1, s.h or 1, s.dir, level, -0.001)
                set[#set + 1] = { bar = bar, f0 = tonumber(s.f0) or 0, f1 = tonumber(s.f1) or 1,
                    x = sx, y = sy, w = s.w or 1, h = s.h or 1, dir = s.dir }
            end
        end
        return set
    end
    local widget = { kind = "bar", name = l.name or l.id, frame = lf }
    widget.absorb = l.absorb and Set(sl.absorb, base + 1) or nil
    widget.rested = l.rested and Set(sl.rested, base + 2) or nil
    widget.heal = l.heal and Set(sl.heal, base + 3) or nil
    widget.fill = Set(sl.file, base + 5) or {}
    widget.lag = l.lag and Set(sl.lag, base + 7) or nil
    widget.spark = l.spark and MakeSpark(lf, base + 10) or nil
    -- used when values are secret and the client has no curves
    local fb = ClipBar(lf, layout, l.svg, 0, 0, w, h, l.direction, base + 7, 0)
    fb:Hide()
    widget.fallback = { bar = fb, smooth = false }
    if l.line then
        local holder = CreateFrame("Frame", nil, lf)
        holder:SetAllPoints(lf)
        holder:SetFrameLevel(base + 9)
        local line = MakeVector(holder, layout, l.line, "OVERLAY")
        if line then line:SetAllPoints(holder) end
    end
    return widget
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

-- "actionbar": rows of secure action buttons. Bar 1 also takes the keys bound to
-- the default action bar (override bindings), so the usual keys press these buttons.
local abCount = 0
local function BuildActionBar(lf, layout, l, preview)
    local back = MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local rows = math.max(1, math.min(8, tonumber(l.count) or 1))
    local cols = math.max(1, math.min(12, tonumber(l.buttons) or 12))
    local w, h = lf:GetWidth(), lf:GetHeight()
    local gap = 4
    local size = math.floor(math.min((w - gap * (cols + 1)) / cols, (h - gap * (rows + 1)) / rows))
    if size < 8 then size = 8 end
    local buttons = {}
    for r = 1, rows do
        for c = 1, cols do
            local slot = (r - 1) * 12 + c
            local x = gap + (c - 1) * (size + gap)
            local y = gap + (r - 1) * (size + gap)
            local b
            if preview then
                b = CreateFrame("Frame", nil, lf)
                local t = b:CreateTexture(nil, "ARTWORK")
                t:SetAllPoints()
                t:SetColorTexture(0.1, 0.12, 0.15, 0.9)
            else
                abCount = abCount + 1
                local name = "sUIteActionButton" .. abCount
                local ok, made = pcall(CreateFrame, "CheckButton", name, lf, "SecureActionButtonTemplate, ActionButtonTemplate")
                if not ok then ok, made = pcall(CreateFrame, "CheckButton", name, lf, "SecureActionButtonTemplate") end
                if ok and made then
                    b = made
                    b:SetAttribute("type", "action")
                    b:SetAttribute("action", slot)
                    b:RegisterForClicks("AnyUp")
                    b.sUIteSlot, b.sUIteBarButton = slot, (r == 1) and c or nil
                    local function part(field, suffix)
                        local v = b[field]
                        if type(v) ~= "table" then v = _G[name .. suffix] end
                        return type(v) == "table" and v or nil
                    end
                    b.sUIteIcon = part("icon", "Icon")
                    if not b.sUIteIcon then
                        b.sUIteIcon = b:CreateTexture(nil, "ARTWORK")
                        b.sUIteIcon:SetAllPoints()
                    end
                    b.sUIteCooldown = part("cooldown", "Cooldown")
                    b.sUIteCount = part("Count", "Count")
                    b.sUIteHotKey = part("HotKey", "HotKey")
                end
            end
            if b then
                b:SetSize(size, size)
                b:SetPoint("TOPLEFT", lf, "TOPLEFT", x, -y)
                buttons[#buttons + 1] = b
            end
        end
    end
    if preview then return end
    lf.sUIteActionButtons = buttons
    S.Bindings.Register({ name = l.name, frame = lf,
        events = { ACTIONBAR_SLOT_CHANGED = true, ACTIONBAR_UPDATE_COOLDOWN = true, ACTIONBAR_UPDATE_STATE = true,
                   ACTIONBAR_UPDATE_USABLE = true, UPDATE_BINDINGS = true, SPELL_UPDATE_CHARGES = true,
                   ACTIONBAR_PAGE_CHANGED = true, PLAYER_ENTERING_WORLD = true },
        update = function()
            for _, b in ipairs(buttons) do
                local slot = b.sUIteSlot
                local tex = GetActionTexture and GetActionTexture(slot)
                b.sUIteIcon:SetTexture(tex)
                b.sUIteIcon:SetShown(tex ~= nil)
                if b.sUIteCooldown and GetActionCooldown then
                    local start, dur, enable = GetActionCooldown(slot)
                    if CooldownFrame_Set then
                        pcall(CooldownFrame_Set, b.sUIteCooldown, start, dur, enable)
                    elseif b.sUIteCooldown.SetCooldown then
                        pcall(b.sUIteCooldown.SetCooldown, b.sUIteCooldown, start or 0, dur or 0)
                    end
                end
                if b.sUIteCount and GetActionCount then
                    local n = GetActionCount(slot)
                    b.sUIteCount:SetText((n and n > 1) and n or "")
                end
                if b.sUIteHotKey and b.sUIteBarButton and GetBindingKey then
                    local key = GetBindingKey("ACTIONBUTTON" .. b.sUIteBarButton)
                    b.sUIteHotKey:SetText(key and (GetBindingText and GetBindingText(key, true) or key) or "")
                end
                if b.SetChecked and IsCurrentAction then
                    b:SetChecked((IsCurrentAction(slot) or (IsAutoRepeatAction and IsAutoRepeatAction(slot))) and true or false)
                end
            end
        end })
end

-- Bar 1's keys press these buttons while the bar is shown (out of combat only).
function R.BindActionKeys(f, on)
    if not (SetOverrideBindingClick and ClearOverrideBindings) or InCombatLockdown() then return end
    ClearOverrideBindings(f)
    if not on then return end
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        for _, b in ipairs(lf.sUIteActionButtons or {}) do
            if b.sUIteBarButton and b:GetName() and GetBindingKey then
                local k1, k2 = GetBindingKey("ACTIONBUTTON" .. b.sUIteBarButton)
                if k1 then SetOverrideBindingClick(f, false, k1, b:GetName(), "LeftButton") end
                if k2 then SetOverrideBindingClick(f, false, k2, b:GetName(), "LeftButton") end
            end
        end
    end
end

-- "aura": a row of the unit's buff icons (a simple version).
local function BuildAura(lf, layout, l, unit, preview)
    local back = MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local h = lf:GetHeight()
    local n = math.max(1, math.floor(lf:GetWidth() / (h + 2)))
    local icons = {}
    for i = 1, math.min(n, 40) do
        local t = lf:CreateTexture(nil, "ARTWORK")
        t:SetSize(h, h)
        t:SetPoint("TOPLEFT", lf, "TOPLEFT", (i - 1) * (h + 2), 0)
        if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        if preview then t:SetColorTexture(0.3, 0.3, 0.35, 0.8) else t:Hide() end
        icons[i] = t
    end
    if preview then return end
    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = lf,
        events = { UNIT_AURA = true },
        clear = function() for _, t in ipairs(icons) do t:Hide() end end,
        update = function(w)
            for i, t in ipairs(icons) do
                local icon
                if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
                    local d = C_UnitAuras.GetBuffDataByIndex(w.unit, i)
                    icon = d and d.icon
                elseif UnitBuff then
                    local _, tex = UnitBuff(w.unit, i)
                    icon = tex
                end
                if icon then t:SetTexture(icon); t:Show() else t:Hide() end
            end
        end })
end

---------------------------------------------------------------------------
-- One layer. ctx: { preview = bool, remap = function(text) -> text for group cells,
--                   castParent = the parent frame, when the whole parent is a cast bar }
---------------------------------------------------------------------------
function R.Layer(layout, parentFrame, p, l, level, unit, ctx)
    ctx = ctx or {}
    local w, h = l.w or p.w or 100, l.h or p.h or 100
    local lf = CreateFrame("Frame", nil, parentFrame)
    lf:SetFrameLevel(level)
    lf:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", l.x or 0, -(l.y or 0))
    lf:SetSize(w, h)
    if l.alpha then lf:SetAlpha(l.alpha) end
    local remap = ctx.remap or function(s) return s end
    local preview = ctx.preview

    local kind = tostring(l.kind or "shape"):lower()
    if kind == "bar" then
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
            if widget.fill then
                widget.castFrame = castFrame
                S.Bindings.AttachBar(widget, source)
            else
                S.Bindings.AttachBar({ name = widget.name, frame = lf,
                    single = { bar = widget.bar, clip = widget.clip, smooth = widget.smooth },
                    singleHeal = widget.healS, singleAbsorb = widget.absorbS, singleRested = widget.restedS,
                    singleLag = widget.lagS, spark = widget.spark, sparkBox = widget.sparkBox,
                    castFrame = castFrame }, source)
            end
        elseif l.bind then
            S.Bindings.Attach(widget, l.bind, unit)
        end
    elseif kind == "text" then
        local widget = BuildText(lf, layout, l)
        if preview then
            widget.fs:SetText(l.preview or l.text or "")
        elseif l.bind then
            S.Bindings.Attach(widget, l.bind, unit)
        elseif type(l.text) == "string" and l.text:find("{", 1, true) then
            widget.fs:SetText("")
            S.Bindings.AttachText(widget.fs, lf, remap(l.text), l.name or l.id)
        end
    elseif kind == "portrait" then
        BuildPortrait(lf, layout, l, remap(l.unit or unit or "player"), preview)
    elseif kind == "elite" then
        BuildElite(lf, layout, l, remap(l.unit or unit or "target"), preview)
    elseif kind == "casticon" then
        BuildCastIcon(lf, layout, l, remap(l.unit or unit or "player"), preview)
    elseif kind == "minimap" or kind == "map" then
        BuildMinimap(lf, layout, l, preview)
    elseif kind == "actionbar" then
        BuildActionBar(lf, layout, l, preview)
    elseif kind == "aura" then
        BuildAura(lf, layout, l, remap(l.unit or unit or "player"), preview)
    elseif kind == "custom" then
        if l.svg then BuildShape(lf, layout, l) end
        if not preview and S.Sandbox then
            S.Sandbox.Run(lf, l, layout, remap(unit or ""), w, h)
        end
    else -- "shape", "meter" and anything unknown: the picture
        BuildShape(lf, layout, l)
    end
    if l.hidden then lf:Hide() end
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
-- their events, so they still work and can be brought back.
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

function R.RestoreBlizzard()
    for n, h in pairs(hidden) do
        local fr, parent, wasShown = h[1], h[2], h[3]
        pcall(fr.SetParent, fr, parent)
        if wasShown then pcall(fr.Show, fr) end
        hidden[n] = nil
    end
end

-- Hides the Blizzard frames that the layout's shown parents replace.
function R.HideReplaced(layout)
    for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
        if p.replaces and not p.sUIteSuppressed then pcall(R.HideBlizzard, p.replaces) end
    end
end

local function TurnOff(f)
    f.sUIteOn = false
    if f.sUIteMover then f.sUIteMover:Hide() end
    if f.sUIteWatched and UnregisterUnitWatch then UnregisterUnitWatch(f) end
    f:Hide()
    if f.sUIteHasActionBar then R.BindActionKeys(f, false) end
    if f.sUIteHasMinimap and R.minimapOwner and R.minimapOwner:GetParent() == f then R.RestoreMinimap() end
end

-- Hides a layout that is no longer in use. Its frames are kept (the game can't
-- delete frames); turning it on again shows them.
function R.HideLayout(layout)
    for _, f in ipairs(layout.frames or {}) do TurnOff(f) end
end

function R.ShowLayout(layout)
    for _, f in ipairs(layout.frames or {}) do
        local def = f.sUIteDef
        if def.sUIteSuppressed or f.sUIteSettings or S.FrameHidden(f) then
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
            if f.sUIteHasMinimap then
                for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                    if lf.sUIteMinimap then R.PlaceMinimap(lf, lf.sUIteMinimap) end
                end
            end
        end
    end
end

-- Group parents (party, raid, boss, arena) get one cell per unit; the cell
-- replaces the unit in every id ("uf.party1.health" -> "uf.party3.health").
local function CellRemap(group, i)
    if group == "party" then
        return function(s) return (s:gsub("party%d+", "party" .. i)) end, "party" .. i
    elseif group == "raid" then
        return function(s) return (s:gsub("uf%.raid%d*%.", "uf.raid" .. i .. "."):gsub("^raid%d*$", "raid" .. i)) end, "raid" .. i
    elseif group == "boss" then
        return function(s) return (s:gsub("boss%d+", "boss" .. i)) end, "boss" .. i
    elseif group == "arena" then
        return function(s) return (s:gsub("arena%d+", "arena" .. i)) end, "arena" .. i
    end
    return nil, nil
end

-- The sections of a Settings Window that include this parent (see Settings.lua).
local function SectionsFor(p)
    local list = {}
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
    if p.group and groups[p.group] then list[#list + 1] = groups[p.group]
    elseif unit and map[unit] then list[#list + 1] = map[unit] end
    for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
        if l.kind == "actionbar" then list[#list + 1] = "settings.bars.action.bars" end
        if l.kind == "minimap" or l.kind == "map" then list[#list + 1] = "settings.maps.mini.map" end
        if l.kind == "custom" then list[#list + 1] = "settings.widgets.custom.elements" end
        if l.kind == "bar" and type(l.source) == "string" then
            if l.source:match("%.cast$") then list[#list + 1] = "settings.bars.cast.bar" end
            if l.source:match("%.xp$") or l.source:match("%.xp%.rested$") then list[#list + 1] = "settings.bars.xp.bar" end
            if l.source:match("%.reputation$") then list[#list + 1] = "settings.bars.reputation.bar" end
        end
    end
    return list
end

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

local function BuildOne(layout, p, index, unit, cell, cellX, cellY, remap)
    local key = layout.key .. "/" .. tostring(p.id or p.name or index)
    local root = S.RootFor(layout)
    local castParent = IsCastParent(p)
    -- Unit frames are clickable: left-click targets the unit, right-click opens its menu.
    local f
    if unit and p.click ~= false and not castParent then
        local ok, btn = pcall(CreateFrame, "Button", nil, root, "SecureUnitButtonTemplate")
        if ok and btn then
            f = btn
            f:SetAttribute("type1", "target")
            f:SetAttribute("type2", "togglemenu")
            f:RegisterForClicks("AnyUp")
        end
    end
    f = f or CreateFrame("Frame", nil, root)
    f.sUIteDef, f.sUIteKey, f.sUIteLayout, f.sUIteRoot = p, key, layout, root
    f.sUIteCastParent = castParent
    f.sUIteCell, f.sUIteCellX, f.sUIteCellY = cell, cellX, cellY
    f.sUIteSections = SectionsFor(p)
    f.sUIteLayerFrames = {}
    pcall(f.SetFrameStrata, f, p.strata or (p.settings and "DIALOG") or "MEDIUM")
    f:SetSize(p.w or 100, p.h or 100)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    if p.alpha then f:SetAlpha(p.alpha) end
    R.Position(f)

    local layers = type(p.layers) == "table" and p.layers or {}
    local base = f:GetFrameLevel()
    -- Each layer may use up to 10 frame levels (bar slices, heal, shields, outline),
    -- so space them 12 apart: a later layer always draws above an earlier one.
    for i, l in ipairs(layers) do
        local ok, lfOrErr = pcall(R.Layer, layout, f, p, l, base + i * 12, unit,
            { remap = remap, castParent = castParent and f or nil })
        if ok then
            f.sUIteLayerFrames[#f.sUIteLayerFrames + 1] = lfOrErr
            if l.kind == "actionbar" then f.sUIteHasActionBar = true end
            if l.kind == "minimap" or l.kind == "map" then f.sUIteHasMinimap = true end
        else
            S.Warn("layer:" .. key .. i, "Could not build layer '" .. tostring(l.name or l.id or i)
                .. "' in '" .. tostring(p.name or p.id) .. "': " .. tostring(lfOrErr))
        end
    end
    f.sUIteTopLevel = base + #layers * 12 + 12

    if p.offscreen and not p.settings then
        pcall(AddCloseButton, f, p)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function() if not InCombatLockdown() then f:StartMoving() end end)
        f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    end
    if unit then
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

function R.Parent(layout, p, index)
    local unit = type(p.unit) == "string" and p.unit:lower() or nil
    if unit and not S.Bindings.IsUnit(unit) then
        S.Warn("unit:" .. layout.key .. tostring(index), "Parent '" .. tostring(p.name or p.id) .. "' has an unknown unit: " .. unit)
        unit = nil
    end
    local group = type(p.group) == "string" and p.group:lower() or nil
    local count = tonumber(p.count) or 0
    if group and count > 0 then
        local gap = 4
        for i = 1, count do
            local remap, cellUnit = CellRemap(group, i)
            if remap then
                local col, row = 0, i - 1
                if group == "raid" then col, row = math.floor((i - 1) / 5), (i - 1) % 5 end
                BuildOne(layout, p, index, cellUnit, i, col * ((p.w or 100) + gap), row * ((p.h or 100) + gap), remap)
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
    if not on then pcall(S.Bindings.RefreshAll) end   -- idle cast bars hide again
    if quiet then return end
    S.Print(on and "Frames unlocked. Drag them with the left mouse button, then type /suite lock."
                or "Frames locked.")
end
