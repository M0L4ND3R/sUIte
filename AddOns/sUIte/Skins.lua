-- sUIte: window skins.
--
-- 1. Skin parents (a parent with `skin = { frames = {...}, strip = true }`). A skin parent is
-- never shown at login. Whenever its Blizzard window shows (the first name in `frames` that
-- exists; load-on-demand windows are looked for again after each ADDON_LOADED), the parent is
-- shown behind it: parented to the window (so it moves, scales and hides with it), at the
-- window's own frame level (below its content), covering the window. Layer boxes follow the
-- window's size: with `stretch = "fit"` every layer keeps its distance to the nearest window
-- edges (wide layers stretch, small ones keep their size; shapes with `nine` keep their
-- corners), otherwise every box is scaled by window size / parent size (0.4.0). With strip =
-- true the window's own background art is set to alpha 0 (and again on every OnShow). Two
-- skin parents on the same window: the first one in use shows.
--
-- 2. The generic reskin (sUIte 0.5.0): while a complete UI is in use (S.Style.InUse), every
-- standard Blizzard window that appears (list below), StaticPopups, tooltips, dropdown/context
-- menus and Edit Mode get sUIte's style kit (S.Style): Blizzard art at alpha 0, and (0.6.0)
-- exactly ONE kit panel behind each window, anchored to the window's corners and grown by the
-- room its Blizzard border pieces (NineSlice, corners, edges) took, plus a kit title bar when
-- the window has a title region. Each real control (button, checkbox, slider, dropdown, edit
-- box, tab, scroll bar) gets its one kit art sized to the control. Border pieces, insets,
-- Left/Middle/Right textures and other decoration are only made invisible, never given kit
-- art. Pooled ScrollBox rows are reskinned too. Only cosmetic changes are made to Blizzard
-- frames; a protected window met in combat is finished when combat ends. Turning the design
-- off gives Blizzard's art back.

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
            if r.GetObjectType and r:GetObjectType() == "Texture" and not (S.Style and S.Style.IsOwn(r)) then add(r) end
        end
    end
    return list
end

local function Strip(f, on)
    local t = f.sUIteSkinTarget
    if not t then return end
    f.sUIteStripped = f.sUIteStripped or {}
    local Y = S.Style
    if on then
        for _, o in ipairs(K.Art(t)) do
            -- (one shared record with the generic reskin, so the original alpha is kept once)
            if Y and Y.StripRegion then
                f.sUIteStripped[o] = true
                Y.StripRegion(o, "skin")
            else
                if f.sUIteStripped[o] == nil then f.sUIteStripped[o] = o.GetAlpha and o:GetAlpha() or 1 end
                pcall(o.SetAlpha, o, 0)
            end
        end
    else
        for o, a in pairs(f.sUIteStripped) do
            if Y and Y.Unstrip and a == true then Y.Unstrip(o) else pcall(o.SetAlpha, o, a == true and 1 or a) end
        end
        f.sUIteStripped = {}
    end
end

-- "TOP" + "LEFT" -> "TOPLEFT", "CENTER" + "LEFT" -> "LEFT" ...
local function PointName(v, h)
    if v == "CENTER" and h == "CENTER" then return "CENTER" end
    if v == "CENTER" then return h end
    if h == "CENTER" then return v end
    return v .. h
end

-- stretch = "fit": one axis of a layer box -> "stretch" / "start" / "center" / "end".
local function FitMode(pos, size, total)
    if size >= total * 0.5 then return "stretch" end
    local c = pos + size / 2
    if math.abs(c - total / 2) < total * 0.1 then return "center" end
    return c < total / 2 and "start" or "end"
end
K.FitMode = FitMode

-- Anchors a layer frame inside its skin parent so it keeps its distances to the nearest edges.
function K.FitLayer(lf, f, l, p)
    local pw, ph = math.max(1, p.w or 1), math.max(1, p.h or 1)
    local x, y, w, h = l.x or 0, l.y or 0, l.w or pw, l.h or ph
    local hm, vm = FitMode(x, w, pw), FitMode(y, h, ph)
    local HREF = { start = { "LEFT", 0 }, center = { "CENTER", pw / 2 }, ["end"] = { "RIGHT", pw } }
    local VREF = { start = { "TOP", 0 }, center = { "CENTER", ph / 2 }, ["end"] = { "BOTTOM", ph } }
    local h1 = hm == "stretch" and HREF.start or HREF[hm]
    local h2 = hm == "stretch" and HREF["end"] or HREF[hm]
    local v1 = vm == "stretch" and VREF.start or VREF[vm]
    local v2 = vm == "stretch" and VREF["end"] or VREF[vm]
    lf:ClearAllPoints()
    lf:SetPoint("TOPLEFT", f, PointName(v1[1], h1[1]), x - h1[2], -(y - v1[2]))
    lf:SetPoint("BOTTOMRIGHT", f, PointName(v2[1], h2[1]), x + w - h2[2], -(y + h - v2[2]))
end

-- Stretches every layer box by window size / parent size (or fits it, stretch = "fit").
function K.Layout(f)
    local t = f.sUIteSkinTarget
    local p = f.sUIteDef
    if not t then return end
    if p.stretch == "fit" then
        for _, lf in ipairs(f.sUIteLayerFrames or {}) do
            local l = lf.sUIteLayerDef
            if l then K.FitLayer(lf, f, l, p) end
        end
        return
    end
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
        if c ~= f and not art[c] and c.GetFrameLevel and not (S.Style and S.Style.IsOwn(c)) then
            lowest = math.min(lowest, c:GetFrameLevel())
        end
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

local G = {}          -- the generic reskin (part 2)
K.Generic = G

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
    -- the design draws this window's background: the generic kit panel steps aside
    if G.on then pcall(G.Reskin, t) end
end

local skinHooked = setmetatable({}, { __mode = "k" })   -- (no keys written into Blizzard windows)
local function Hook(f, t)
    if skinHooked[t] then return end
    skinHooked[t] = true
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

---------------------------------------------------------------------------
-- 2. The generic reskin
---------------------------------------------------------------------------
local SCOPE = "generic"
local weak = { __mode = "k" }
local tracked = setmetatable({}, weak)    -- window -> true (OnShow hooked)
local queue = setmetatable({}, weak)      -- protected frames met in combat
local showHooked = setmetatable({}, weak)
local boxHooked = setmetatable({}, weak)
local itemHooked = setmetatable({}, weak)
local listHooked = setmetatable({}, weak)
G.on = false

-- Every standard window (contract §5) plus a few common dialogs. Missing names are skipped;
-- load-on-demand ones are looked for again after each ADDON_LOADED.
G.WINDOWS = { "GameMenuFrame", "CharacterFrame", "PlayerSpellsFrame", "SpellBookFrame", "ClassTalentFrame",
    "PlayerTalentFrame", "TalentFrame", "QuestLogFrame", "WorldMapFrame", "FriendsFrame", "CommunitiesFrame",
    "GuildFrame", "PVEFrame", "LFGParentFrame", "LFDParentFrame", "PVPUIFrame", "PVPFrame", "CollectionsJournal",
    "CalendarFrame", "BankFrame", "GuildBankFrame", "MailFrame", "MerchantFrame", "AuctionHouseFrame",
    "AuctionFrame", "TradeFrame", "GossipFrame", "QuestFrame", "LootFrame", "ProfessionsFrame", "TradeSkillFrame",
    "CraftFrame", "MacroFrame", "SettingsPanel", "InterfaceOptionsFrame", "VideoOptionsFrame", "KeyBindingFrame",
    "EditModeManagerFrame", "EditModeSystemSettingsDialog", "EditModeNewLayoutDialog", "EditModeImportLayoutDialog",
    "EditModeUnsavedChangesDialog", "DressUpFrame", "InspectFrame", "HelpFrame", "StableFrame", "PetStableFrame",
    "ClassTrainerFrame", "AchievementFrame", "EncounterJournal", "StaticPopup1", "StaticPopup2", "StaticPopup3",
    "StaticPopup4", "ChatConfigFrame", "AddonList", "ColorPickerFrame", "QuestLogPopupDetailFrame", "TabardFrame",
    "PetitionFrame", "TaxiFrame", "ItemTextFrame", "ReadyCheckFrame", "LFGDungeonReadyDialog", "RaidInfoFrame",
    "ChannelFrame", "ItemSocketingFrame", "BarberShopFrame", "ReportFrame" }
G.TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "ItemRefShoppingTooltip1",
    "ItemRefShoppingTooltip2", "EmbeddedItemTooltip", "FriendsTooltip" }
-- Per window: frame = the child holding the window's art and title/close (the map keeps its
-- canvas: only that child is stripped), walk = false (don't reskin the content), extra = a
-- function finishing the window (G.WorldMap).
G.SPECIAL = { WorldMapFrame = { frame = "BorderFrame", walk = false, extra = "WorldMap" } }

-- Border pieces of a window (keys / name suffixes): made invisible, and the one kit panel grows
-- to cover the room they took. Never given kit art themselves.
G.PIECE_KEYS = { "NineSlice", "Border", "BorderFrame", "Bg", "Background", "BG", "DialogBG", "Backdrop", "TitleBg",
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner", "TopEdge", "BottomEdge", "LeftEdge",
    "RightEdge", "TopBorder", "BottomBorder", "LeftBorder", "RightBorder", "Center" }
G.PIECE_SUFFIX = { "Bg", "TitleBg", "Border", "TopLeftCorner", "TopRightCorner", "BotLeftCorner", "BotRightCorner",
    "BottomLeftCorner", "BottomRightCorner", "TopBorder", "BottomBorder", "LeftBorder", "RightBorder" }
-- Child frames that are only decoration (skipped by the walk: no control lives in them).
G.DECOR_FRAMES = { "NineSlice", "Bg", "Background", "BG", "DialogBG", "Backdrop", "TopTileStreaks", "PortraitContainer",
    "PortraitFrame", "Shadow", "Shadows", "Center", "TitleBg", "Glow" }

local function St() return S.Style end
function G.Kit() return St() and St().Active() or nil end

local function IsProtected(f)
    local ok, p = pcall(f.IsProtected, f)
    return ok and p
end

local function NameOf(c)
    local ok, n = pcall(c.GetName, c)
    return ok and type(n) == "string" and n or nil
end

local function ObjType(c)
    if type(c) ~= "table" or not c.GetObjectType then return nil end
    local ok, t = pcall(c.GetObjectType, c)
    return ok and t or nil
end

-- One of sUIte's own frames (design parents, layers, kit art)?
local function IsOurs(c)
    if St() and St().IsOwn(c) then return true end
    return rawget(c, "sUIteKey") ~= nil or rawget(c, "sUIteLayerDef") ~= nil or rawget(c, "sUIteDef") ~= nil
end

local SKIP = { Model = true, PlayerModel = true, DressUpModel = true, ModelScene = true, CinematicModel = true,
    TabardModel = true, Minimap = true, Cooldown = true, MovieFrame = true, SimpleHTML = true, ColorSelect = true,
    Browser = true, ScrollingMessageFrame = true, MessageFrame = true, StatusBar = true, GameTooltip = true }

local function HasIcon(c)
    for _, k in ipairs({ "icon", "Icon", "IconTexture" }) do
        if type(rawget(c, k)) == "table" then return true end
    end
    local n = NameOf(c)
    return n ~= nil and (type(_G[n .. "IconTexture"]) == "table" or type(_G[n .. "Icon"]) == "table")
end

local function HasTriple(c)
    if type(rawget(c, "Left")) == "table" and type(rawget(c, "Right")) == "table" then return true end
    local n = NameOf(c)
    return n ~= nil and type(_G[n .. "Left"]) == "table" and type(_G[n .. "Right"]) == "table"
end

local function ButtonArt(c)
    if not c.GetNormalTexture then return false end
    local ok, t = pcall(c.GetNormalTexture, c)
    if not ok or type(t) ~= "table" then return false end
    local s = ""
    if t.GetAtlas then local ok2, a = pcall(t.GetAtlas, t); if ok2 and type(a) == "string" then s = s .. a end end
    if t.GetTexture then local ok2, f = pcall(t.GetTexture, t); if ok2 and type(f) == "string" then s = s .. " " .. f end end
    return s:lower():find("button", 1, true) ~= nil
end

-- What kind of control a child frame is (nil = a plain container).
function G.Classify(c)
    local Y = St()
    local ot = ObjType(c)
    if not ot then return nil end
    local n = NameOf(c) or ""
    local key = (Y.DebugName(c):match("([^%.]+)$") or ""):lower()
    if ot == "CheckButton" then
        if n:match("Tab%d*$") then return "tab" end
        if HasIcon(c) then return "slot" end
        return "check"
    elseif ot == "Slider" then
        if n:match("ScrollBar$") or key == "scrollbar" or type(rawget(c, "ScrollUpButton")) == "table"
            or (n ~= "" and type(_G[n .. "ScrollUpButton"]) == "table") then
            return "scrollbar"
        end
        return "slider"
    elseif ot == "EditBox" then
        return "editbox"
    elseif ot == "Button" or ot == "DropdownButton" then
        if Y.IsModernDropdown(c) then return "dropdown" end
        if n:match("CloseButton$") or key == "closebutton" then return "close" end
        if rawget(c, "LeftActive") or rawget(c, "MiddleActive") or rawget(c, "ActiveLeft") or n:match("Tab%d+$")
            or (n ~= "" and type(_G[n .. "LeftDisabled"]) == "table") then
            return "tab"
        end
        if HasIcon(c) then return "slot" end
        if Y.TextOf(c) and (HasTriple(c) or ButtonArt(c)) then return "button" end
        return nil
    elseif ot == "Frame" then
        local track = rawget(c, "Track")
        if type(track) == "table" and (rawget(c, "Back") or rawget(c, "Forward") or rawget(track, "Thumb") or rawget(c, "Thumb")) then
            return "scrollbar"
        end
        local sl = rawget(c, "Slider")
        if type(sl) == "table" and ObjType(sl) == "Slider" then return "slider" end
        if Y.IsOldDropdown(c) then return "dropdown" end
        if type(rawget(c, "ScrollTarget")) == "table" then return "scrollbox" end
    end
    return nil
end

local SKIN = { tab = "SkinTab", check = "SkinCheckButton", slot = "SkinSlot", scrollbar = "SkinScrollBar",
    slider = "SkinSlider", editbox = "SkinEditBox", dropdown = "SkinDropdown", close = "SkinClose", button = "SkinButton" }

function G.SkinWidget(c, kind, kit)
    -- one look per control: a control keeps the kind it was first skinned as (so it never
    -- carries the art of two kinds); one skinned by a special path (arrows ...) is left alone
    local prev = St().Skinned(c)
    if prev and prev.kind ~= kind then
        if not SKIN[prev.kind] then return end
        kind = prev.kind
    end
    local fn = SKIN[kind] and St()[SKIN[kind]]
    if fn then
        local ok, err = pcall(fn, c, kit, { scope = SCOPE })
        if not ok then S.Debug("Reskin " .. tostring(kind) .. ": " .. tostring(err)) end
    end
end

-- Decoration textures of a plain container (by name; anonymous textures may be content).
local DECOR = { "bg", "background", "border", "frame", "corner", "edge", "divider", "streak", "inset", "shadow",
    "trim", "ornament", "filigree", "backdrop", "tile", "header", "top", "bottom", "left", "right", "middle" }
local function IsDecor(r)
    local Y = St()
    local last = (Y.DebugName(r):match("([^%.]+)$") or ""):lower()
    if last == "" or last:find("anon", 1, true) or last:find("^%$") then return false end
    if Y.IsIcon(r) then return false end
    for _, w in ipairs(DECOR) do
        if last:find(w, 1, true) then return true end
    end
    return false
end

-- A plain container inside a window: its decoration made invisible. No kit art (0.6.0: the
-- window's one panel is the only background; sub-panels and insets just lose their art).
function G.Container(c)
    local Y = St()
    Y.StripBlizzard(c, { scope = SCOPE, regions = false })
    for _, r in ipairs({ c:GetRegions() }) do
        if ObjType(r) == "Texture" and IsDecor(r) then Y.StripRegion(r, SCOPE) end
    end
end

-- Is child `c` of `parent` one of its decoration frames (NineSlice, Bg ...)?
function G.IsDecorFrame(c, parent)
    for _, k in ipairs(G.DECOR_FRAMES) do
        if rawget(parent, k) == c then return true end
    end
    local pn, cn = NameOf(parent), NameOf(c)
    if pn and cn then
        for _, s in ipairs(G.PIECE_SUFFIX) do
            if cn == pn .. s then return true end
        end
    end
    return false
end

-- Pooled rows (ScrollBox): skin each row as the list initialises it.
function G.HookScrollBox(box)
    if boxHooked[box] then return end
    boxHooked[box] = true
    if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        pcall(ScrollUtil.AddInitializedFrameCallback, box, function(a, b)
            local frame = (type(b) == "table" and b.GetObjectType) and b or a
            if G.on and type(frame) == "table" and frame.GetObjectType then G.SkinTree(frame) end
        end, {}, true)
    end
end

-- Reskins one frame (a row, a page) and everything in it.
function G.SkinTree(frame, kit)
    if not G.on or type(frame) ~= "table" or IsOurs(frame) then return end
    if InCombatLockdown() and IsProtected(frame) then queue[frame] = true return end
    kit = kit or G.Kit()
    local kind = G.Classify(frame)
    if kind and kind ~= "scrollbox" then
        G.SkinWidget(frame, kind, kit)
        return
    end
    if kind == "scrollbox" then G.HookScrollBox(frame) end
    G.Walk(frame, kit, 0)
end

function G.Walk(frame, kit, depth)
    depth = depth or 0
    if depth > 14 or not frame.GetChildren then return end
    for _, c in ipairs({ frame:GetChildren() }) do
        if type(c) == "table" and not IsOurs(c) and not G.IsDecorFrame(c, frame) then
            local ot = ObjType(c)
            if ot and not SKIP[ot] then
                local kind = G.Classify(c)
                if kind == "scrollbox" then
                    G.HookScrollBox(c)
                    G.Walk(c, kit, depth + 1)
                elseif kind then
                    G.SkinWidget(c, kind, kit)
                else
                    G.Container(c)
                    -- pages shown later (tabs) are reskinned when they show
                    if depth <= 3 and not showHooked[c] and c.HookScript then
                        showHooked[c] = true
                        pcall(c.HookScript, c, "OnShow", function(self) if G.on then G.SkinTree(self) end end)
                    end
                    G.Walk(c, kit, depth + 1)
                end
            end
        end
    end
end

local function Resolve(n)
    if S.Widgets and S.Widgets.Resolve then return S.Widgets.Resolve(n) end
    local f = _G[n]
    return type(f) == "table" and f or nil
end

-- The border pieces of a window (and of its art frame `af`): their rects decide how far the
-- one kit panel reaches out. NineSlice frames add their corner/edge textures too.
function G.Pieces(win, af)
    local list, seen = {}, {}
    local function add(o)
        if type(o) == "table" and o.GetObjectType and not seen[o] and not IsOurs(o) then
            seen[o] = true
            list[#list + 1] = o
        end
    end
    local function from(f)
        if type(f) ~= "table" then return end
        for _, k in ipairs(G.PIECE_KEYS) do add(rawget(f, k)) end
        local n = NameOf(f)
        if n then
            for _, s in ipairs(G.PIECE_SUFFIX) do add(_G[n .. s]) end
        end
        local ns = rawget(f, "NineSlice") or (ObjType(rawget(f, "Border")) == "Frame" and rawget(f, "Border")) or nil
        if type(ns) == "table" then
            for _, k in ipairs({ "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner", "TopEdge",
                "BottomEdge", "LeftEdge", "RightEdge", "Center" }) do
                add(rawget(ns, k))
            end
        end
    end
    from(win)
    if af and af ~= win then add(af); from(af) end
    return list
end

local sizeHooked = setmetatable({}, weak)

-- Anchors the window's one kit panel: its corners on the window's corners, grown by the room
-- the border pieces took (so it follows every size change, e.g. Edit Mode's Advanced Options).
function G.PlacePanel(win, kit)
    local Y = St()
    local name = NameOf(win) or ""
    local spec = G.SPECIAL[name] or {}
    local af = spec.frame and type(rawget(win, spec.frame)) == "table" and rawget(win, spec.frame) or nil
    local l, t, r, b = Y.Outset(win, G.Pieces(win, af))
    return Y.Apply(win, "panel", kit, { scope = SCOPE, inset = { -l, -t, -r, -b } })
end

-- Kit panel (+ title bar) behind a window, its art stripped, its controls reskinned.
function G.Reskin(win)
    if not G.on or type(win) ~= "table" or not win.GetObjectType then return end
    local Y = St()
    local name = NameOf(win) or ""
    local spec = G.SPECIAL[name] or {}
    -- the frame holding the window's art, title and close button (the window itself, or the
    -- map's BorderFrame: then only that frame is stripped, the map canvas stays)
    local af = spec.frame and type(rawget(win, spec.frame)) == "table" and rawget(win, spec.frame) or win
    Y.StripBlizzard(af, { scope = SCOPE })
    if InCombatLockdown() and IsProtected(win) then
        -- only alpha changes now; our frames are made when combat ends
        queue[win] = true
        return
    end
    queue[win] = nil
    local kit = G.Kit()
    local designed = owners[win] and owners[win].sUIteSkinOn
    local tc = rawget(af, "TitleContainer") or rawget(af, "TitleBg") or (name ~= "" and _G[name .. "TitleBg"]) or nil
    if designed then
        -- the design's skin parent draws the background
        for _, a in ipairs({ Y.Art(win, "panel"), Y.Art(af, "panel"), type(tc) == "table" and Y.Art(tc, "titlebar") or nil }) do
            if a then a:Hide() end
        end
    else
        G.PlacePanel(win, kit)
        if type(tc) == "table" then
            local ok, lvl = pcall(af.GetFrameLevel, af)
            Y.Apply(tc, "titlebar", kit, { scope = SCOPE, parent = af, level = ok and lvl or nil })
        end
        if not sizeHooked[win] and win.HookScript then
            sizeHooked[win] = true
            pcall(win.HookScript, win, "OnSizeChanged", function(self)
                local o = owners[self]
                if G.on and not (o and o.sUIteSkinOn) and Y.Art(self, "panel") then pcall(G.PlacePanel, self, G.Kit()) end
            end)
        end
    end
    -- insets and sub-panels: art invisible, no kit art of their own
    for _, k in ipairs(INSETS) do
        local inset = rawget(af, k)
        if type(inset) == "table" and inset.GetObjectType and not IsOurs(inset) then
            Y.StripBlizzard(inset, { scope = SCOPE })
        end
    end
    local tcf = type(rawget(af, "TitleContainer")) == "table" and rawget(af, "TitleContainer") or nil
    local close = rawget(af, "CloseButton") or rawget(win, "CloseButton") or (name ~= "" and _G[name .. "CloseButton"])
        or (tcf and rawget(tcf, "CloseButton")) or nil
    if type(close) == "table" and close.GetObjectType then G.SkinWidget(close, "close", kit) end
    local title = (tcf and rawget(tcf, "TitleText")) or rawget(win, "TitleText") or rawget(win, "Title")
        or (name ~= "" and _G[name .. "TitleText"]) or nil
    if type(title) == "table" and title.SetTextColor then Y.StyleText(title, kit, "text") end
    if spec.walk ~= false then G.Walk(win, kit, 0) end
    if spec.extra and G[spec.extra] then
        local ok, err = pcall(G[spec.extra], win, kit)
        if not ok then S.Debug("Reskin " .. name .. ": " .. tostring(err)) end
    end
    if name == "EditModeManagerFrame" then pcall(G.EditModeSelections, kit) end
    if name:match("^StaticPopup%d$") then pcall(G.PopupButtons, win, kit) end
end

-- StaticPopup buttons always get the kit button (also an empty / hidden one the walk skipped):
-- button1-4 / extraButton (classic names) and ButtonContainer.Button1-4 (11.x). Textures only;
-- nothing is written into the popup (its OnClick runs protected actions).
function G.PopupButtons(win, kit)
    local name = NameOf(win) or ""
    local list = {}
    for _, k in ipairs({ "button1", "button2", "button3", "button4", "extraButton" }) do
        list[#list + 1] = rawget(win, k)
    end
    for i = 1, 4 do list[#list + 1] = _G[name .. "Button" .. i] end
    local bc = rawget(win, "ButtonContainer")
    if type(bc) == "table" then
        for i = 1, 4 do list[#list + 1] = rawget(bc, "Button" .. i) end
    end
    local seen = {}
    for _, b in ipairs(list) do
        if type(b) == "table" and b.GetObjectType and not seen[b] and not IsOurs(b) then
            seen[b] = true
            G.SkinWidget(b, "button", kit)
        end
    end
end

---------------------------------------------------------------------------
-- World map: only the kit panel and the map itself remain
---------------------------------------------------------------------------
local mapHooked = setmetatable({}, weak)
local glyphs = setmetatable({}, weak)

-- A button that is an icon (the map's tracking / pin buttons): kit button, Blizzard icon kept.
local function IconButton(b, kit)
    local Y = St()
    local keep = {}
    for _, k in ipairs({ "Icon", "icon", "IconOverlay", "ActiveTexture" }) do
        local o = rawget(b, k)
        if type(o) == "table" then keep[#keep + 1] = o end
    end
    local prev = Y.Skinned(b)
    if prev and prev.kind ~= "button" then return end   -- one look per control
    pcall(Y.SkinButton, b, kit, { scope = SCOPE, keep = keep })
end

-- The breadcrumb bar ("where you are"): its art invisible, its texts in the kit font on ONE
-- kit title bar; the buttons keep working.
function G.MapNav(nav, kit)
    if type(nav) ~= "table" or not nav.GetObjectType then return end
    local Y = St()
    kit = kit or G.Kit()
    Y.StripBlizzard(nav, { scope = SCOPE })
    for _, k in ipairs({ "overlay", "Overlay" }) do
        local o = rawget(nav, k)
        if type(o) == "table" and o.GetObjectType and not IsOurs(o) then Y.StripBlizzard(o, { scope = SCOPE }) end
    end
    Y.Apply(nav, "titlebar", kit, { scope = SCOPE })
    local buttons = {}
    for _, k in ipairs({ "home", "homeButton", "overflow", "overflowButton" }) do
        local b = rawget(nav, k)
        if type(b) == "table" then buttons[#buttons + 1] = b end
    end
    for _, b in ipairs(type(rawget(nav, "navList")) == "table" and rawget(nav, "navList") or {}) do
        buttons[#buttons + 1] = b
    end
    local r, g, bb = Y.Color(kit, "text")
    for _, b in ipairs(buttons) do
        if type(b) == "table" and b.GetObjectType and not IsOurs(b) then
            Y.StripBlizzard(b, { scope = SCOPE, widget = true })
            local fs = Y.TextOf(b)
            if fs then Y.StyleText(fs, kit, "text") end
            local arrow = rawget(b, "MenuArrowButton")
            if type(arrow) == "table" and arrow.GetObjectType then
                Y.StripBlizzard(arrow, { scope = SCOPE, widget = true })
                if not glyphs[arrow] and Y.Glyph then
                    glyphs[arrow] = Y.Glyph(arrow, "down", r, g, bb, 1, 0.5)
                end
            end
        end
    end
end

function G.WorldMap(win, kit)
    local Y = St()
    kit = kit or G.Kit()
    local bf = rawget(win, "BorderFrame")
    -- border / title art (the map's own frame art)
    for _, holder in ipairs({ win, bf }) do
        if type(holder) == "table" then
            for _, k in ipairs({ "NineSlice", "TitleCanvas", "InsetBorderTop" }) do
                local o = rawget(holder, k)
                if type(o) == "table" and o.GetObjectType and not IsOurs(o) then
                    if ObjType(o) == "Texture" then Y.StripRegion(o, SCOPE) else Y.StripBlizzard(o, { scope = SCOPE }) end
                end
            end
        end
    end
    -- maximize / minimize: small kit buttons (they keep working)
    local mm = (type(bf) == "table" and rawget(bf, "MaximizeMinimizeFrame")) or rawget(win, "MaximizeMinimizeFrame")
    if type(mm) == "table" and mm.GetObjectType then
        Y.StripBlizzard(mm, { scope = SCOPE })
        local maxB, minB = rawget(mm, "MaximizeButton"), rawget(mm, "MinimizeButton")
        if type(maxB) == "table" then pcall(Y.SkinArrow, maxB, kit, "up", { scope = SCOPE }) end
        if type(minB) == "table" then pcall(Y.SkinArrow, minB, kit, "down", { scope = SCOPE }) end
    end
    -- quest log toggle on the map's edge
    local spt = rawget(win, "SidePanelToggle")
    if type(spt) == "table" and spt.GetObjectType then
        Y.StripBlizzard(spt, { scope = SCOPE })
        local o, c = rawget(spt, "OpenButton"), rawget(spt, "CloseButton")
        if type(o) == "table" then pcall(Y.SkinArrow, o, kit, "right", { scope = SCOPE }) end
        if type(c) == "table" then pcall(Y.SkinArrow, c, kit, "left", { scope = SCOPE }) end
    end
    -- breadcrumb bar
    local nav = rawget(win, "NavBar") or (type(bf) == "table" and rawget(bf, "NavBar")) or nil
    if type(nav) == "table" then G.MapNav(nav, kit) end
    -- overlay buttons: the tracking / filter dropdown (kit dropdown or kit button + its icon) and
    -- its reset X (kit close button)
    for _, f in ipairs(type(rawget(win, "overlayFrames")) == "table" and rawget(win, "overlayFrames") or {}) do
        if type(f) == "table" and f.GetObjectType and not IsOurs(f) then
            local ot = ObjType(f)
            local hasText = Y.TextOf(f) ~= nil
            local reset = rawget(f, "ResetButton")
            if (ot == "Button" or ot == "DropdownButton") and HasIcon(f) and not (hasText and Y.IsModernDropdown(f)) then
                IconButton(f, kit)
            elseif Y.IsModernDropdown(f) or Y.IsOldDropdown(f) then
                G.SkinWidget(f, "dropdown", kit)
            elseif ot == "Button" and hasText then
                G.SkinWidget(f, "button", kit)
            end
            if type(reset) == "table" and reset.GetObjectType then G.SkinWidget(reset, "close", kit) end
        end
    end
    if not mapHooked[win] and hooksecurefunc then
        mapHooked[win] = true
        local again = function() S.After(0, function() if G.on and win:IsShown() then pcall(G.Reskin, win) end end) end
        for _, fn in ipairs({ "Maximize", "Minimize", "SynchronizeDisplayState", "OnMapChanged" }) do
            if type(win[fn]) == "function" then pcall(hooksecurefunc, win, fn, again) end
        end
        for _, fn in ipairs({ "NavBar_AddButton", "NavBar_Reset" }) do
            if type(_G[fn]) == "function" then
                pcall(hooksecurefunc, fn, function(bar)
                    if G.on and bar == nav then S.After(0, function() pcall(G.MapNav, bar) end) end
                end)
            end
        end
    end
end

-- Watches a window: reskinned whenever it shows (and once more just after, for rows filled late).
function G.Track(win)
    if type(win) ~= "table" or not win.HookScript or tracked[win] then return end
    tracked[win] = true
    win:HookScript("OnShow", function(self)
        if not G.on then return end
        pcall(G.Reskin, self)
        S.After(0.05, function() if G.on and self:IsShown() then pcall(G.Reskin, self) end end)
    end)
    if win:IsShown() then pcall(G.Reskin, win) end
end

-- Edit Mode: the dialog refills its controls per system; the selection boxes get kit hover art.
local emHooked = false
function G.EditModeSelections(kit)
    local m = EditModeManagerFrame
    if InCombatLockdown() or type(m) ~= "table" then return end
    local Y = St()
    kit = kit or G.Kit()
    local list = rawget(m, "registeredSystemFrames")
    for _, sys in ipairs(type(list) == "table" and list or {}) do
        local sel = type(sys) == "table" and rawget(sys, "Selection")
        if type(sel) == "table" and sel.GetObjectType then
            Y.StripBlizzard(sel, { scope = SCOPE })
            Y.Apply(sel, "button.hover", kit, { scope = SCOPE, levelOffset = 0 })
            local label = rawget(sel, "Label")
            if type(label) == "table" and label.SetTextColor then Y.StyleText(label, kit, "text") end
        end
    end
    if not emHooked and hooksecurefunc then
        emHooked = true
        local d = EditModeSystemSettingsDialog
        if type(d) == "table" then
            for _, fn in ipairs({ "UpdateDialog", "AttachToSystemFrame" }) do
                if type(d[fn]) == "function" then
                    pcall(hooksecurefunc, d, fn, function(self)
                        S.After(0, function() if G.on then pcall(G.Reskin, self) end end)
                    end)
                end
            end
        end
    end
end

-- Tooltips: Blizzard's NineSlice / backdrop at alpha 0, kit `tooltip` behind the text.
function G.Tooltip(tip)
    if type(tip) ~= "table" or not tip.GetObjectType then return end
    local Y = St()
    Y.StripBlizzard(tip, { scope = SCOPE, regions = false })
    Y.Apply(tip, "tooltip", G.Kit(), { scope = SCOPE })
    local tn = NameOf(tip)
    local bar = rawget(tip, "StatusBar") or (tn and _G[tn .. "StatusBar"])
    if type(bar) == "table" and bar.SetStatusBarTexture and not itemHooked[bar] then
        itemHooked[bar] = true
        pcall(bar.SetStatusBarTexture, bar, "Interface\\Buttons\\WHITE8X8")
    end
end

-- Menus. Modern Menu system (unit frame right-click, dropdowns): reskinned when a menu opens.
-- (Cosmetic only: the secure "togglemenu" path of unit frames is untouched.)
local function MenuItem(b, kit)
    local Y = St()
    for _, r in ipairs({ b:GetRegions() }) do
        local ot = ObjType(r)
        if ot == "Texture" then
            local n = Y.DebugName(r):lower()
            local atlas = ""
            if r.GetAtlas then local ok, a = pcall(r.GetAtlas, r); if ok and type(a) == "string" then atlas = a:lower() end end
            if n:find("highlight", 1, true) or atlas:find("highlight", 1, true) or atlas:find("hilight", 1, true) then
                Y.StripRegion(r, SCOPE)
            end
        elseif ot == "FontString" then
            Y.StyleText(r, kit, nil)
        end
    end
    if b.GetHighlightTexture then
        local ok, t = pcall(b.GetHighlightTexture, b)
        if ok and type(t) == "table" then Y.StripRegion(t, SCOPE) end
    end
    Y.Apply(b, "menu.highlight", kit, { scope = SCOPE, hidden = true })
    if not itemHooked[b] then
        itemHooked[b] = true
        pcall(b.HookScript, b, "OnEnter", function(self)
            local h = Y.Art(self, "menu.highlight")
            if h and G.on then h:Show() end
            S.After(0.05, function() pcall(G.Menus) end)   -- a submenu may open
        end)
        pcall(b.HookScript, b, "OnLeave", function(self)
            local h = Y.Art(self, "menu.highlight")
            if h then h:Hide() end
        end)
    end
end

local function IsMenu(f)
    return type(f) == "table" and (type(rawget(f, "GetMenuDescription")) == "function"
        or type(rawget(f, "SetMenuDescription")) == "function")
end

function G.Menu(m, kit)
    local Y = St()
    kit = kit or G.Kit()
    Y.StripBlizzard(m, { scope = SCOPE })
    for _, c in ipairs({ m:GetChildren() }) do
        if not IsOurs(c) then
            local ot = ObjType(c)
            if IsMenu(c) then
                G.Menu(c, kit)
            elseif ot == "Button" or ot == "CheckButton" then
                MenuItem(c, kit)
            elseif ot then
                -- the menu style's background frame
                Y.StripBlizzard(c, { scope = SCOPE })
            end
        end
    end
    Y.Apply(m, "menu", kit, { scope = SCOPE, inset = -2 })
end

function G.Menus()
    if not G.on then return end
    local kit = G.Kit()
    local man = G.manager
    if man and man.GetOpenMenu then
        local ok, m = pcall(man.GetOpenMenu, man)
        if ok and type(m) == "table" and m.GetObjectType then pcall(G.Menu, m, kit) end
    end
    -- submenus and other open menus
    if UIParent and UIParent.GetChildren then
        for _, c in ipairs({ UIParent:GetChildren() }) do
            if IsMenu(c) and c.IsShown and c:IsShown() then pcall(G.Menu, c, kit) end
        end
    end
end

-- Old UIDropDownMenu lists (DropDownList1..3).
function G.OldMenu(list)
    if not G.on or type(list) ~= "table" then return end
    local Y = St()
    local kit = G.Kit()
    local name = NameOf(list)
    if not name then return end
    for _, k in ipairs({ "Backdrop", "MenuBackdrop" }) do
        local o = _G[name .. k] or rawget(list, k)
        if type(o) == "table" then Y.StripRegion(o, SCOPE) end
    end
    Y.StripBlizzard(list, { scope = SCOPE })
    Y.Apply(list, "menu", kit, { scope = SCOPE })
    for j = 1, tonumber(UIDROPDOWNMENU_MAXBUTTONS) or 32 do
        local b = _G[name .. "Button" .. j]
        if type(b) ~= "table" then break end
        local hl = _G[name .. "Button" .. j .. "Highlight"]
        if type(hl) == "table" then Y.StripRegion(hl, SCOPE) end
        MenuItem(b, kit)
    end
end

local menusHooked = false
function G.HookMenus()
    if menusHooked or not hooksecurefunc then return end
    menusHooked = true
    if type(Menu) == "table" and type(Menu.GetManager) == "function" then
        local ok, man = pcall(Menu.GetManager)
        if ok and type(man) == "table" then
            G.manager = man
            for _, fn in ipairs({ "OpenMenu", "OpenContextMenu" }) do
                if type(man[fn]) == "function" then
                    pcall(hooksecurefunc, man, fn, function() S.After(0, function() pcall(G.Menus) end) end)
                end
            end
        end
    end
    if type(UnitPopup_OpenMenu) == "function" then
        pcall(hooksecurefunc, "UnitPopup_OpenMenu", function() S.After(0, function() pcall(G.Menus) end) end)
    end
    for i = 1, tonumber(UIDROPDOWNMENU_MAXLEVELS) or 3 do
        local list = _G["DropDownList" .. i]
        if type(list) == "table" and list.HookScript and not listHooked[list] then
            listHooked[list] = true
            list:HookScript("OnShow", function(self) pcall(G.OldMenu, self) end)
        end
    end
end

-- Forever's own windows (names containing "Legacy").
local lastScan = -1
function G.ScanLegacy()
    local now = GetTime and GetTime() or 0
    if lastScan >= 0 and now - lastScan < 1 then return end
    lastScan = now
    for name, v in pairs(_G) do
        if type(name) == "string" and type(v) == "table" and not tracked[v] and name:find("Legacy", 1, true) then
            local ok, isFrame = pcall(function()
                return v.GetObjectType ~= nil and v:GetObjectType() == "Frame" and v:GetParent() == UIParent
            end)
            if ok and isFrame then G.Track(v) end
        end
    end
end

-- Hooks every window / tooltip / menu that exists now.
function G.HookAll()
    for _, n in ipairs(G.WINDOWS) do
        local f = Resolve(n)
        if f then G.Track(f) end
    end
    pcall(G.ScanLegacy)
    for _, n in ipairs(G.TOOLTIPS) do
        local t = Resolve(n)
        if t then pcall(G.Tooltip, t) end
    end
    G.HookMenus()
end

-- After every change of the designs in use: on, off, or another kit.
function G.Refresh()
    local Y = St()
    if not Y then return end
    local on = Y.InUse()
    if on then
        Y.Resume(SCOPE)
        local kit = G.Kit()
        local changed = not G.on or kit ~= G.lastKit
        G.on = true
        G.lastKit = kit
        G.HookAll()
        if changed then
            for win in pairs(tracked) do
                if win:IsShown() then pcall(G.Reskin, win) end
            end
        end
    elseif G.on then
        G.on = false
        G.lastKit = nil
        Y.Release(SCOPE)
    end
end

if hooksecurefunc and type(S.ApplyActive) == "function" then
    hooksecurefunc(S, "ApplyActive", function() pcall(G.Refresh) end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event)
    if event == "ADDON_LOADED" then
        if S.built then K.OnAddonLoaded() end
        if G.on then pcall(G.HookAll) end
    else
        if K.waiting then
            K.waiting = false
            for t, f in pairs(owners) do
                if f.sUIteSkinOn and t:IsShown() then K.Attach(f) end
            end
        end
        for f in pairs(queue) do
            queue[f] = nil
            if G.on and f:IsShown() then
                if tracked[f] then pcall(G.Reskin, f) else pcall(G.SkinTree, f) end
            end
        end
    end
end)
