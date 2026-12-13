-- sUIte: window skins (a parent with `skin = { frames = {...}, strip = true }`).
--
-- A skin parent is never shown at login. Whenever its Blizzard window shows (the first name
-- in `frames` that exists; load-on-demand windows are looked for again after each
-- ADDON_LOADED), the parent is shown behind it: parented to the window (so it moves, scales
-- and hides with it), at the window's own frame level (below its content), stretched to the
-- window's size (each layer box is scaled by window width / parent width and window height /
-- parent height). With strip = true the window's own background art is set to alpha 0 (and
-- again on every OnShow); its buttons and texts stay. Two skin parents on the same window:
-- the first one in use shows.

local S = sUIte
local K = {}
S.Skins = K

local pending = {}   -- skin parent frames whose window doesn't exist yet
local owners = {}    -- Blizzard window -> the skin parent frame drawn behind it

-- The `frames` of a skin: a list, or one string with names separated by ";".
function K.Names(def)
    local skin = type(def) == "table" and def.skin
    if type(skin) ~= "table" then return {} end
    local list = {}
    local function add(s)
        for n in tostring(s):gmatch("[^;]+") do
            n = n:gsub("^%s+", ""):gsub("%s+$", "")
            if n ~= "" then list[#list + 1] = n end
        end
    end
    if type(skin.frames) == "table" then
        for _, s in ipairs(skin.frames) do add(s) end
    elseif type(skin.frames) == "string" then
        add(skin.frames)
    elseif type(skin.frame) == "string" then
        add(skin.frame)
    end
    return list
end

function K.Target(f)
    for _, n in ipairs(K.Names(f.sUIteDef)) do
        local fr = S.Widgets and S.Widgets.Resolve(n) or _G[n]
        if type(fr) == "table" and fr.HookScript and fr.GetWidth then return fr end
    end
    return nil
end

local ART_KEYS = { "NineSlice", "Bg", "Background", "BG", "TitleBg", "TopTileStreaks", "PortraitContainer",
    "PortraitFrame", "portrait", "Portrait", "PortraitButton", "Border", "TitleContainer" }
local ART_SUFFIX = { "Bg", "TitleBg", "Portrait", "PortraitFrame", "TopTileStreaks", "InsetBg", "BgTop", "BgBottom" }
local INSETS = { "Inset", "LeftInset", "RightInset", "BottomInset" }

-- The window's own background art (not its buttons, texts or content frames).
function K.Art(t)
    local list, seen = {}, {}
    local function add(o)
        if type(o) == "table" and o.SetAlpha and not seen[o] then
            -- keep the title text and close button of a TitleContainer
            seen[o] = true
            list[#list + 1] = o
        end
    end
    for _, k in ipairs(ART_KEYS) do
        if k ~= "TitleContainer" then add(t[k]) end
    end
    for _, k in ipairs(INSETS) do
        local inset = t[k]
        if type(inset) == "table" then add(inset.Bg); add(inset.NineSlice); add(inset.Background) end
    end
    local name = t.GetName and t:GetName()
    if name then
        for _, s in ipairs(ART_SUFFIX) do add(_G[name .. s]) end
    end
    -- older windows draw their art as textures directly on the window
    if t.GetRegions then
        for _, r in ipairs({ t:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "Texture" then add(r) end
        end
    end
    return list
end

local function Strip(f, on)
    local t = f.sUIteSkinTarget
    if not t then return end
    f.sUIteStripped = f.sUIteStripped or {}
    if on then
        for _, o in ipairs(K.Art(t)) do
            if f.sUIteStripped[o] == nil then f.sUIteStripped[o] = o.GetAlpha and o:GetAlpha() or 1 end
            pcall(o.SetAlpha, o, 0)
        end
    else
        for o, a in pairs(f.sUIteStripped) do pcall(o.SetAlpha, o, a) end
        f.sUIteStripped = {}
    end
end

-- Stretches every layer box by window size / parent size.
function K.Layout(f)
    local t = f.sUIteSkinTarget
    local p = f.sUIteDef
    if not t then return end
    local bw, bh = t:GetWidth(), t:GetHeight()
    if not bw or bw <= 0 or not bh or bh <= 0 then return end
    local sx, sy = bw / math.max(1, p.w or bw), bh / math.max(1, p.h or bh)
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        local l = lf.sUIteLayerDef
        if l then
            lf:ClearAllPoints()
            lf:SetPoint("TOPLEFT", f, "TOPLEFT", (l.x or 0) * sx, -(l.y or 0) * sy)
            lf:SetSize(math.max(1, (l.w or p.w or 1) * sx), math.max(1, (l.h or p.h or 1) * sy))
        end
    end
end

-- Puts our frames between the window's level and its lowest content frame, so the window's
-- buttons and texts draw on top. Layers keep their order when there is room; otherwise
-- they all share the window's level.
local function Level(f, t)
    local base = t:GetFrameLevel()
    local art = {}
    for _, o in ipairs(K.Art(t)) do art[o] = true end
    local lowest = math.huge
    for _, c in ipairs({ t:GetChildren() }) do
        if c ~= f and not art[c] and c.GetFrameLevel then lowest = math.min(lowest, c:GetFrameLevel()) end
    end
    local layers = f.sUIteLayerFrames or {}
    local room = lowest - base - 1
    local function set(fr, level)
        if fr.SetFrameLevel then pcall(fr.SetFrameLevel, fr, level) end
        if fr.GetChildren then
            for _, c in ipairs({ fr:GetChildren() }) do set(c, level) end
        end
    end
    pcall(f.SetFrameLevel, f, base)
    for i, lf in ipairs(layers) do
        set(lf, (room >= #layers) and (base + i) or base)
    end
end

function K.Attach(f)
    local t = f.sUIteSkinTarget
    if not f.sUIteSkinOn or not t then return end
    if owners[t] and owners[t] ~= f and owners[t].sUIteSkinOn then return end
    owners[t] = f
    if InCombatLockdown() and f.IsProtected and f:IsProtected() then
        K.waiting = true
        return
    end
    local ok = pcall(function()
        if f:GetParent() ~= t then f:SetParent(t) end
        f:SetScale(1)
        f:ClearAllPoints()
        f:SetAllPoints(t)
        f:SetFrameStrata(t:GetFrameStrata())
        Level(f, t)
    end)
    if not ok then return end
    K.Layout(f)
    if f.sUIteDef.skin.strip ~= false then Strip(f, true) end
    f.sUIteOn = true
    f:Show()
end

local function Hook(f, t)
    if t.sUIteSkinHooked then return end
    t.sUIteSkinHooked = true
    t:HookScript("OnShow", function(self)
        local owner = owners[self]
        if owner and owner.sUIteSkinOn then
            K.Attach(owner)
            return
        end
        -- the first skin parent in use for this window
        for _, layout in ipairs(S.layouts) do
            for _, other in ipairs(layout.frames or {}) do
                if other.sUIteSkin and other.sUIteSkinOn and other.sUIteSkinTarget == self then
                    owners[self] = other
                    K.Attach(other)
                    return
                end
            end
        end
    end)
    t:HookScript("OnSizeChanged", function(self)
        local owner = owners[self]
        if owner and owner.sUIteSkinOn and owner:GetParent() == self then K.Layout(owner) end
    end)
end

-- The skin parent is in use (design on, not turned off in the settings).
function K.Enable(f)
    f.sUIteSkinOn = true
    local t = f.sUIteSkinTarget or K.Target(f)
    if not t then
        pending[f] = true
        return
    end
    pending[f] = nil
    f.sUIteSkinTarget = t
    Hook(f, t)
    if not owners[t] or not owners[t].sUIteSkinOn then owners[t] = f end
    if owners[t] == f and t:IsShown() then K.Attach(f) end
end

-- Not in use: back on the page, hidden, the window's art restored.
function K.Disable(f)
    f.sUIteSkinOn = false
    f.sUIteOn = false
    pending[f] = nil
    local t = f.sUIteSkinTarget
    if t and owners[t] == f then owners[t] = nil end
    Strip(f, false)
    if InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
    pcall(function()
        if f.sUIteRoot and f:GetParent() ~= f.sUIteRoot then f:SetParent(f.sUIteRoot) end
        f:Hide()
    end)
end

function K.IsOwner(f)
    return f.sUIteSkinTarget ~= nil and owners[f.sUIteSkinTarget] == f
end

-- A load-on-demand window may exist now.
function K.OnAddonLoaded()
    for f in pairs(pending) do
        if f.sUIteSkinOn then K.Enable(f) end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event)
    if event == "ADDON_LOADED" then
        if S.built then K.OnAddonLoaded() end
    elseif K.waiting then
        K.waiting = false
        for t, f in pairs(owners) do
            if f.sUIteSkinOn and t:IsShown() then K.Attach(f) end
        end
    end
end)
