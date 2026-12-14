-- sUIte: the one-bag. One window holds every bag (normal bags, reagent bag, quiver / ammo
-- pouch / soul bag / profession bags, keyring), sorted into logical sections ("flags",
-- BagsFlags.lua) with virtual stacks, automatic restacking and special-bag filling
-- (BagsData.lua), search, money, tracked currencies, a bag bar, "Switch character" and
-- the bank (live at the banker, from saved data elsewhere).
--
-- Where it is drawn:
--   * a design's "Bag Window" parent: its layers of kind bagitems (item area), bagsearch,
--     bagmoney, bagcurrency, bagbar and bagtools are filled in here (S.Bags.BuildLayer is
--     called by Render.Layer). The parent is offscreen = hidden until the bags are opened.
--   * otherwise a standalone sUIte window (style kit look, or the neutral flat look).
-- Everything visible is sUIte art (S.Style kit parts slot, slot.border, row, panel, inset,
-- titlebar, editbox, dropdown, menu, menu.highlight, button, scrollbar.*), never Blizzard's.
-- Item buttons use the game's ContainerFrameItemButtonTemplate for their FUNCTION (use,
-- equip, pick up, split, sell, tooltips) with all of its art set to alpha 0.
--
-- The `bags` layer on the page is the bag bar: sUIte slot buttons with the bag icons;
-- clicking opens the one-bag, dropping a bag on a slot equips it.

local S = sUIte
local B = S.Bags or {}
S.Bags = B
local D, F = B.Data, B.Flags
local ADDON_NAME = ... or "sUIte"

local FONT = "Fonts\\FRIZQT__.TTF"
local GAP = 3            -- between slots
local PAD = 6            -- inside the item area
local HEAD_H = 18        -- section heading row
local SECTION_GAP = 6
local SCROLLBAR = 8
local TITLE_H = 24
local TOOLS_H = 24
local FOOT_H = 24
local BORDER = 4

B.TEMPLATE = "ContainerFrameItemButtonTemplate"   -- (tests set it to false for plain buttons)

local function Clamp(v, lo, hi)
    v = tonumber(v) or lo
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

---------------------------------------------------------------------------
-- Settings (S.Config registry, INTERACTION's Config.lua; a small fallback store when
-- it isn't there)
---------------------------------------------------------------------------
B.DEFAULTS = {
    ["bags.onebag"] = true, ["bags.separate"] = "none", ["bags.sort"] = "type", ["bags.sections"] = true,
    ["bags.sectionorder"] = "", ["bags.virtualstack"] = true, ["bags.autofill"] = true, ["bags.slotcolors"] = true,
    ["bags.newglow"] = true, ["bags.junkbutton"] = true, ["bags.itemlevel"] = true, ["bags.quality"] = true,
    ["bags.columns"] = 12, ["bags.slotsize"] = 36, ["bags.character"] = "", ["bags.location"] = "bags",
}
local SPECS = {
    { "bags.onebag", { kind = "bool", label = "All bags in one window" } },
    { "bags.separate", { kind = "choice", label = "Separate windows", choices = {
        { value = "none", label = "Everything in one window" }, { value = "reagent", label = "Reagents separate" },
        { value = "keys", label = "Keys separate" }, { value = "both", label = "Reagents and keys separate" } } } },
    { "bags.sort", { kind = "choice", label = "Sort", choices = F.SORTS } },
    { "bags.sections", { kind = "bool", label = "Sections" } },
    { "bags.sectionorder", { kind = "string", label = "Section order" } },
    { "bags.virtualstack", { kind = "bool", label = "Stack items on one slot" } },
    { "bags.autofill", { kind = "bool", label = "Fill special bags first" } },
    { "bags.slotcolors", { kind = "bool", label = "Colour special bag slots" } },
    { "bags.newglow", { kind = "bool", label = "Glow on new items" } },
    { "bags.junkbutton", { kind = "bool", label = "Sell junk button" } },
    { "bags.itemlevel", { kind = "bool", label = "Item level" } },
    { "bags.quality", { kind = "bool", label = "Quality borders" } },
    { "bags.columns", { kind = "number", label = "Columns", min = 6, max = 24, step = 1 } },
    { "bags.slotsize", { kind = "number", label = "Slot size", min = 28, max = 48, step = 1 } },
    { "bags.character", { kind = "string", label = "Character" } },
    { "bags.location", { kind = "choice", label = "Location", choices = {
        { value = "bags", label = "Bags" }, { value = "bank", label = "Bank" },
        { value = "reagentbank", label = "Reagent bank" }, { value = "keys", label = "Keys" },
        { value = "all", label = "All" } } } },
}
B.SPECS = SPECS

local defined = false
local function DefineAll()
    if defined or not (S.Config and S.Config.Define) then return end
    defined = true
    for _, d in ipairs(SPECS) do
        local spec = {}
        for k, v in pairs(d[2]) do spec[k] = v end
        spec.default = B.DEFAULTS[d[1]]
        spec.section = "bags"
        spec.combat = true   -- only looks change: fine in combat
        pcall(S.Config.Define, d[1], spec)
    end
    if S.Config.OnChange then
        for _, d in ipairs(SPECS) do
            pcall(S.Config.OnChange, d[1], function(_, key) B.OnSetting(key or d[1]) end)
        end
    end
end
B.DefineSettings = DefineAll
DefineAll()

function B.Get(key)
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok and v ~= nil then return v end
    end
    local store = type(sUIteDB) == "table" and sUIteDB.bagsFallback
    if type(store) == "table" and store[key] ~= nil then return store[key] end
    return B.DEFAULTS[key]
end

function B.Set(key, value)
    local done = false
    if defined and S.Config.Set then
        local ok, res = pcall(S.Config.Set, key, value)
        done = ok and res ~= false
    end
    if not done and type(sUIteDB) == "table" then
        sUIteDB.bagsFallback = sUIteDB.bagsFallback or {}
        sUIteDB.bagsFallback[key] = value
    end
    B.OnSetting(key)
end

local VIEW_KEYS = { ["bags.onebag"] = true, ["bags.separate"] = true, ["bags.location"] = true, ["bags.character"] = true }
function B.OnSetting(key)
    if VIEW_KEYS[key] then B.viewsDirty = true end
    if key == "bags.autofill" and B.Get("bags.autofill") then D.KickMover({ autofill = true }) end
    B.ScheduleLayout()
end

---------------------------------------------------------------------------
-- Style kit (SKIN's Style.lua) with a neutral flat fallback made of colour textures
---------------------------------------------------------------------------
local function Kit()
    if S.Style and S.Style.Active then
        local ok, k = pcall(S.Style.Active)
        if ok and type(k) == "table" then return k end
    end
    return nil
end
B.Kit = Kit

local function HasPart(part)
    local k = Kit()
    return k ~= nil and type(k.parts) == "table" and k.parts[part] ~= nil
end

local function Color(c, r, g, b)
    if S.Render and S.Render.ParseColor then
        local rr, gg, bb = S.Render.ParseColor(c, r, g, b, 1)
        return rr, gg, bb
    end
    return r, g, b
end
local function Accent() local k = Kit(); return Color(k and k.accent, 0.21, 0.65, 0.67) end
local function TextColor() local k = Kit(); return Color(k and k.text, 0.90, 0.93, 0.95) end
local function Muted() local k = Kit(); return Color(k and k.muted, 0.55, 0.60, 0.66) end

local function FontPath()
    local k = Kit()
    if k and S.Style and S.Style.FontPath then
        local ok, f = pcall(S.Style.FontPath, k)
        if ok and type(f) == "string" and f ~= "" then return f end
    end
    local f = k and k.font
    if type(f) == "string" and (f:find("^[Ii]nterface[\\/]") or f:find("^[Ff]onts[\\/]")) then return f end
    return FONT
end

local function SetFont(fs, size, flags)
    local ok, res = pcall(fs.SetFont, fs, FontPath(), size, flags or "")
    if not ok or res == false then pcall(fs.SetFont, fs, FONT, size, flags or "") end
end

local function Text(parent, size, flags, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    SetFont(fs, size or 12, flags)
    fs:SetTextColor(TextColor())
    fs.sUIteSize, fs.sUIteFlags = size or 12, flags
    return fs
end

-- A ring of four textures around (offset > 0) or inside (offset < 0) a frame.
local function Edges(frame, size, offset, layer)
    local o = offset or 0
    local function T() return frame:CreateTexture(nil, layer or "OVERLAY") end
    local r = { T(), T(), T(), T() }
    r[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, o); r[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", o, o); r[1]:SetHeight(size)
    r[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -o, -o); r[2]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -o); r[2]:SetHeight(size)
    r[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, o); r[3]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -o, -o); r[3]:SetWidth(size)
    r[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", o, o); r[4]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -o); r[4]:SetWidth(size)
    local ring = { parts = r }
    function ring:SetColor(cr, cg, cb, ca) for _, t in ipairs(self.parts) do t:SetColorTexture(cr, cg, cb, ca or 1) end end
    function ring:SetShown(on) for _, t in ipairs(self.parts) do if on then t:Show() else t:Hide() end end self.shown = on and true or false end
    function ring:SetAlpha(a) for _, t in ipairs(self.parts) do t:SetAlpha(a) end end
    return ring
end
B.Edges = Edges

local FLAT = {
    panel = { bg = { 0.06, 0.07, 0.09, 0.95 }, edge = { 0.24, 0.26, 0.30, 1 } },
    inset = { bg = { 0.03, 0.04, 0.05, 0.6 } },
    titlebar = { bg = { 0.11, 0.12, 0.15, 1 } },
    slot = { bg = { 0.09, 0.10, 0.12, 0.92 } },
    ["slot.border"] = { edge = { 0.27, 0.29, 0.33, 1 } },
    row = { bg = { 0.15, 0.17, 0.21, 0.85 } },
    editbox = { bg = { 0.03, 0.04, 0.05, 0.95 }, edge = { 0.26, 0.28, 0.32, 1 } },
    dropdown = { bg = { 0.12, 0.14, 0.17, 1 }, edge = { 0.26, 0.28, 0.32, 1 } },
    button = { bg = { 0.12, 0.14, 0.17, 1 }, edge = { 0.26, 0.28, 0.32, 1 } },
    menu = { bg = { 0.06, 0.07, 0.09, 0.97 }, edge = { 0.30, 0.32, 0.36, 1 } },
    ["menu.highlight"] = { bg = { 0.21, 0.65, 0.67, 0.30 } },
    ["scrollbar.track"] = { bg = { 0, 0, 0, 0.35 } },
    ["scrollbar.thumb"] = { bg = { 0.36, 0.39, 0.44, 0.9 } },
    close = { },
}

local function Flat(frame, part)
    frame.sUIteFlat = frame.sUIteFlat or {}
    local have = frame.sUIteFlat[part]
    if have then return have end
    local spec = FLAT[part] or FLAT.panel
    local art = { flat = true }
    if spec.bg then
        art.bg = frame:CreateTexture(nil, "BACKGROUND")
        art.bg:SetAllPoints(frame)
        art.bg:SetColorTexture(spec.bg[1], spec.bg[2], spec.bg[3], spec.bg[4])
    end
    if spec.edge then
        art.edge = Edges(frame, 1, 0, "BORDER")
        art.edge:SetColor(spec.edge[1], spec.edge[2], spec.edge[3], spec.edge[4])
    end
    function art:SetShown(on)
        if self.bg then if on then self.bg:Show() else self.bg:Hide() end end
        if self.edge then self.edge:SetShown(on) end
    end
    frame.sUIteFlat[part] = art
    return art
end

local styled = {}   -- every frame drawn with a kit part, re-applied when the design changes
-- onlyKit: parts that only make sense when the kit has them (slot.border, close, arrows)
local function Art(frame, part, onlyKit)
    local entry = frame.sUIteArtParts and frame.sUIteArtParts[part]
    if not entry then
        frame.sUIteArtParts = frame.sUIteArtParts or {}
        frame.sUIteArtParts[part] = { onlyKit = onlyKit }
        styled[#styled + 1] = { frame = frame, part = part, onlyKit = onlyKit }
    end
    if S.Style and S.Style.Apply and (not onlyKit or HasPart(part)) then
        local ok, art = pcall(S.Style.Apply, frame, part, Kit())
        if ok and art then
            if art.Show then pcall(art.Show, art) end
            local flat = frame.sUIteFlat and frame.sUIteFlat[part]
            if flat then flat:SetShown(false) end
            frame.sUIteKitArt = frame.sUIteKitArt or {}
            frame.sUIteKitArt[part] = art
            return art
        end
    end
    local kitArt = frame.sUIteKitArt and frame.sUIteKitArt[part]
    if kitArt and kitArt.Hide then pcall(kitArt.Hide, kitArt) end
    local flat = Flat(frame, part)
    flat:SetShown(true)
    return flat
end
B.Art = Art

function B.Restyle()
    for _, s in ipairs(styled) do pcall(Art, s.frame, s.part, s.onlyKit) end
    if B.RestyleIcons then pcall(B.RestyleIcons) end
end

local QUALITY = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 }, [7] = { 0, 0.8, 1 }, [8] = { 0, 0.8, 1 },
}
local function QualityColor(q)
    q = tonumber(q)
    if not q then return nil end
    local fn = (_G.C_Item and _G.C_Item.GetItemQualityColor) or _G.GetItemQualityColor
    if fn then
        local ok, r, g, b = pcall(fn, q)
        if ok and type(r) == "number" then return r, g, b end
    end
    local c = QUALITY[q]
    if c then return c[1], c[2], c[3] end
    return nil
end
B.QualityColor = QualityColor

-- Colour ring of special slots (sUIteBagsDB.colors[group] = "#RRGGBB" overrides).
B.SPECIAL_COLORS = {
    reagent = { 0.30, 0.85, 0.40 }, ammo = { 0.82, 0.68, 0.47 }, soul = { 0.66, 0.38, 0.92 },
    profession = { 0.30, 0.62, 1.00 }, keys = { 1.00, 0.82, 0.20 },
}
function B.SpecialGroup(ctype)
    if ctype == "reagent" or ctype == "reagentbank" then return "reagent" end
    if ctype == "quiver" or ctype == "ammo" then return "ammo" end
    if ctype == "soul" then return "soul" end
    if ctype == "keyring" then return "keys" end
    if D.PROFESSION_TYPES[ctype] then return "profession" end
    return nil
end
function B.SpecialColor(ctype)
    local g = B.SpecialGroup(ctype)
    if not g then return nil end
    local over = D.DB().colors[g]
    if type(over) == "string" then
        local r, gg, b = Color(over, nil, nil, nil)
        if r then return r, gg, b end
    end
    local c = B.SPECIAL_COLORS[g]
    return c[1], c[2], c[3]
end

local function Short(n)
    n = tonumber(n) or 0
    if n >= 100000 then return string.format("%dk", math.floor(n / 1000)) end
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    return tostring(math.floor(n))
end

local function Tooltip(owner, anchor)
    if not GameTooltip then return nil end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    return GameTooltip
end
local function HideTooltip() if GameTooltip then GameTooltip:Hide() end end

local function Sub(parent, x, y, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    f:SetSize(math.max(1, w), math.max(1, h))
    f.sUIteW, f.sUIteH = math.max(1, w), math.max(1, h)
    return f
end

---------------------------------------------------------------------------
-- Menus (sort, location, character, options): drawn with kit menu + menu.highlight
---------------------------------------------------------------------------
local Menu = {}
B.Menu = Menu
local menuFrames, catcher = {}, nil
local ROW_H = 18

local function MenuFrame(level)
    if menuFrames[level] then return menuFrames[level] end
    local name = "sUIteBagsMenu" .. level
    local m = CreateFrame("Frame", name, UIParent)
    pcall(m.SetFrameStrata, m, "FULLSCREEN_DIALOG")
    m:SetFrameLevel(20 + level * 10)
    m:EnableMouse(true)
    pcall(m.SetClampedToScreen, m, true)
    Art(m, "menu")
    m.rows = {}
    m.level = level
    m:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    menuFrames[level] = m
    if not catcher then
        catcher = CreateFrame("Frame", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        pcall(catcher.SetFrameStrata, catcher, "FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(5)
        catcher:EnableMouse(true)
        catcher:SetScript("OnMouseDown", function() Menu.CloseAll() end)
        catcher:Hide()
    end
    return m
end

local function MenuRow(m, i)
    local r = m.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, m)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.hl = CreateFrame("Frame", nil, r)
    r.hl:SetAllPoints(r)
    Art(r.hl, "menu.highlight")
    r.hl:Hide()
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetSize(8, 8)
    r.check:SetPoint("LEFT", r, "LEFT", 5, 0)
    r.text = Text(r, 12, "")
    r.text:SetPoint("LEFT", r, "LEFT", 18, 0)
    r.text:SetJustifyH("LEFT")
    r.arrow = Text(r, 12, "")
    r.arrow:SetPoint("RIGHT", r, "RIGHT", -5, 0)
    r:SetScript("OnEnter", function(self)
        if not self.item or self.item.isTitle then return end
        self.hl:Show()
        if self.item.sub then
            Menu.Open(self, type(self.item.sub) == "function" and self.item.sub() or self.item.sub, m.level + 1)
        elseif menuFrames[m.level + 1] and menuFrames[m.level + 1]:IsShown() then
            Menu.CloseFrom(m.level + 1)
        end
        if self.item.tooltip then
            local tt = Tooltip(self, "ANCHOR_RIGHT")
            if tt then tt:SetText(self.item.tooltip, 1, 1, 1, 1, true); tt:Show() end
        end
    end)
    r:SetScript("OnLeave", function(self) self.hl:Hide(); HideTooltip() end)
    r:SetScript("OnClick", function(self, button)
        local it = self.item
        if not it or it.isTitle or it.sub then return end
        if it.func then it.func(button) end
        if it.keepOpen then
            Menu.Open(m.anchor, m.items, m.level)   -- redraw checks
        else
            Menu.CloseAll()
        end
    end)
    m.rows[i] = r
    return r
end

function Menu.CloseFrom(level)
    for l = level, #menuFrames do if menuFrames[l] then menuFrames[l]:Hide() end end
    if level <= 1 and catcher then catcher:Hide() end
end
function Menu.CloseAll() Menu.CloseFrom(1) end
function Menu.IsOpenFor(anchor)
    local m = menuFrames[1]
    return m ~= nil and m:IsShown() and m.anchor == anchor
end

-- items: { { text, checked = bool|fn, func = fn(button), sub = items|fn, isTitle, keepOpen, tooltip }, ... }
function Menu.Open(anchor, items, level)
    level = level or 1
    Menu.CloseFrom(level + 1)
    local m = MenuFrame(level)
    m.anchor, m.items = anchor, items
    local width = 120
    for i, it in ipairs(items) do
        local r = MenuRow(m, i)
        r.item = it
        r.text:SetText(it.text or "")
        local tw = r.text.GetStringWidth and r.text:GetStringWidth() or nil
        width = math.max(width, (tonumber(tw) or (#(it.text or "") * 7)) + 40)
        if it.isTitle then r.text:SetTextColor(Muted()) else r.text:SetTextColor(TextColor()) end
        local checked = it.checked
        if type(checked) == "function" then checked = checked() end
        if checked then r.check:SetColorTexture(Accent()); r.check:Show() else r.check:Hide() end
        r.arrow:SetText(it.sub and ">" or "")
        r:Show()
    end
    for i = #items + 1, #m.rows do m.rows[i]:Hide() end
    for i = 1, #items do
        local r = m.rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        r:SetSize(width - 8, ROW_H)
    end
    m:SetSize(width, #items * ROW_H + 8)
    m:ClearAllPoints()
    if level == 1 then
        m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    else
        m:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 4)
    end
    if catcher then catcher:Show() end
    m:Show()
    return m
end

---------------------------------------------------------------------------
-- Small controls
---------------------------------------------------------------------------
local function Dropdown(parent, getLabel, getItems)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(80, 20)
    Art(b, "dropdown")
    b.text = Text(b, 11, "")
    b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", -14, 0)
    b.text:SetJustifyH("LEFT")
    if HasPart("dropdown.arrow") then
        local a = CreateFrame("Frame", nil, b)
        a:SetSize(10, 10)
        a:SetPoint("RIGHT", b, "RIGHT", -3, 0)
        Art(a, "dropdown.arrow", true)
    else
        b.arrow = Text(b, 10, "")
        b.arrow:SetPoint("RIGHT", b, "RIGHT", -5, 0)
        b.arrow:SetText("v")
        b.arrow:SetTextColor(Muted())
    end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.07)
    b.getLabel, b.getItems = getLabel, getItems
    function b:Update() self.text:SetText(self.getLabel() or "") end
    b:SetScript("OnClick", function(self)
        if Menu.IsOpenFor(self) then Menu.CloseAll() return end
        Menu.Open(self, self.getItems())
    end)
    b:Update()
    return b
end

local function PushButton(parent, label, onClick, icon)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(60, 20)
    Art(b, "button")
    if icon then
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
        b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
        b.icon:SetTexture(icon)
        if b.icon.SetTexCoord then b.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9) end
    end
    b.text = Text(b, 11, "")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(label or "")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.08)
    b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
    return b
end

---------------------------------------------------------------------------
-- Item buttons
---------------------------------------------------------------------------
local hiddenFrame = CreateFrame("Frame")
hiddenFrame:Hide()
local holders = {}   -- bag -> frame whose ID is the bag (the template reads its parent's ID)
local real = {}      -- "bag:slot" -> button
B.real, B.holders = real, holders

local function Holder(bag)
    local h = holders[bag]
    if h then return h end
    h = CreateFrame("Frame", nil, hiddenFrame)
    h:SetID(bag)
    h:SetSize(1, 1)
    h.sUIteBag = bag
    holders[bag] = h
    return h
end

-- Blizzard art of ItemButton / ContainerFrameItemButtonTemplate: kept but invisible.
local STRIP_KEYS = { "IconBorder", "IconOverlay", "IconOverlay2", "NewItemTexture", "BattlepayItemTexture", "flash",
    "JunkIcon", "UpgradeIcon", "searchOverlay", "ExtendedSlot", "ExtendedOverlay", "ExtendedOverlay2",
    "ItemContextOverlay", "IconQuestTexture", "ItemSlotBackground", "Count", "Stock", "icon", "Icon",
    "SlotHighlightTexture", "ProfessionQualityOverlay", "LevelLinkLockTexture", "BagIndicator", "Cooldown" }

local function StripTemplate(b)
    for _, k in ipairs(STRIP_KEYS) do
        local r = b[k]
        if type(r) == "table" and r.SetAlpha then pcall(r.SetAlpha, r, 0) end
    end
    local function recolor(getter, r, g, bl, a)
        local fn = b[getter]
        if type(fn) ~= "function" then return end
        local ok, t = pcall(fn, b)
        if ok and type(t) == "table" then
            if a == nil then
                pcall(t.SetAlpha, t, 0)
            else
                pcall(t.SetColorTexture, t, r, g, bl, a)
                pcall(t.ClearAllPoints, t)
                pcall(t.SetAllPoints, t, b)
            end
        end
    end
    recolor("GetNormalTexture")
    recolor("GetPushedTexture", 0, 0, 0, 0.35)
    recolor("GetHighlightTexture", 1, 1, 1, 0.12)
    recolor("GetCheckedTexture")
end

-- sUIte look of a slot: kit slot behind, icon, cooldown, kit slot.border, rings, texts.
-- Places a dressed button's icon in the kit slot's inner rectangle (S.Style.PlaceSlotIcon, via
-- ActionBars.PlaceIcon); without a kit the 3 px inset stays.
local iconButtons = setmetatable({}, { __mode = "k" })
local function PlaceIcon(b)
    local icon = b.sUIteIcon
    if not icon then return end
    iconButtons[b] = true
    local kit = Kit()
    local w = b.GetWidth and b:GetWidth() or 0
    if kit and S.ActionBars and S.ActionBars.PlaceIcon then
        pcall(S.ActionBars.PlaceIcon, icon, b, kit, (w and w > 0) and w or 36, 3)
    end
end
B.PlaceIcon = PlaceIcon
function B.RestyleIcons()
    for b in pairs(iconButtons) do pcall(PlaceIcon, b) end
end

local function Dress(b)
    if b.sUIteDressed then return b end
    b.sUIteDressed = true
    StripTemplate(b)
    Art(b, "slot")
    local lvl = b:GetFrameLevel()
    local iconHost = CreateFrame("Frame", nil, b)
    iconHost:SetAllPoints(b)
    iconHost:SetFrameLevel(lvl + 2)
    local icon = iconHost:CreateTexture(nil, "ARTWORK")
    -- (0.6.0) the icon is scaled into the kit slot's inner rectangle, cropped and masked (PlaceIcon)
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
    if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    b.sUIteIcon = icon
    PlaceIcon(b)
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
    if ok and cd then
        cd:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, 0)
        cd:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0, 0)
        cd:SetFrameLevel(lvl + 3)
        if cd.SetDrawEdge then pcall(cd.SetDrawEdge, cd, false) end
        b.sUIteCD = cd
    end
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(lvl + 4)
    b.sUIteTop = top
    Art(top, "slot.border", true)
    b.sUIteQuality = Edges(top, 2, -1, "OVERLAY")
    b.sUIteQuality:SetShown(false)
    b.sUIteSpecial = Edges(top, 2, 0, "OVERLAY")
    b.sUIteSpecial:SetShown(false)
    b.sUIteGlow = Edges(top, 2, -3, "OVERLAY")
    b.sUIteGlow:SetShown(false)
    b.sUIteGlowFill = top:CreateTexture(nil, "OVERLAY")
    b.sUIteGlowFill:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
    b.sUIteGlowFill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
    b.sUIteGlowFill:Hide()
    b.sUIteActive = Edges(top, 1, 1, "OVERLAY")   -- bag bar: the bag shown alone
    b.sUIteActive:SetShown(false)
    local tx = CreateFrame("Frame", nil, b)
    tx:SetAllPoints(b)
    tx:SetFrameLevel(lvl + 6)
    b.sUIteCount = Text(tx, 11, "OUTLINE")
    b.sUIteCount:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.sUIteCount:SetJustifyH("RIGHT")
    b.sUIteLevel = Text(tx, 10, "OUTLINE")
    b.sUIteLevel:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
    b.sUIteLevel:SetJustifyH("LEFT")
    b.sUIteMark = Text(tx, 13, "OUTLINE")
    b.sUIteMark:SetPoint("TOPRIGHT", b, "TOPRIGHT", -2, -1)
    b.sUIteMark:SetTextColor(1, 0.82, 0)
    return b
end

local function SetFontSizes(b, size)
    if b.sUIteFontFor == size then return end
    b.sUIteFontFor = size
    local s = size / 36
    SetFont(b.sUIteCount, math.max(9, math.floor(12 * s + 0.5)), "OUTLINE")
    SetFont(b.sUIteLevel, math.max(8, math.floor(10 * s + 0.5)), "OUTLINE")
    SetFont(b.sUIteMark, math.max(10, math.floor(14 * s + 0.5)), "OUTLINE")
end

-- Extra tooltip lines: virtual stack totals and empty-slot counts.
local function AfterEnter(b)
    local e = b.sUIteEntry
    if not e or not GameTooltip then return end
    if e.empty then
        local tt = Tooltip(b, "ANCHOR_RIGHT")
        tt:SetText(D.TYPE_LABELS[e.ctype] or "Bags")
        tt:AddLine(e.count .. " free " .. (e.count == 1 and "slot" or "slots"), TextColor())
        tt:Show()
        return
    end
    if #e.members > 1 then
        local r, g, bl = Accent()
        GameTooltip:AddLine(string.format("Total: %d (%d stacks)", e.count, #e.members), r, g, bl)
        GameTooltip:Show()
    end
    if B.Data.CursorBusy and e.item and e.item.bag and B.OnHoverItem then pcall(B.OnHoverItem, e.item) end
end

local function PlainItemScripts(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.12)
    b:SetScript("OnClick", function(self, button)
        local it = self.sUIteItem
        if it and it.link and IsModifiedClick and IsModifiedClick() then
            if IsModifiedClick("SPLITSTACK") and (it.count or 1) > 1 and OpenStackSplitFrame then
                pcall(OpenStackSplitFrame, it.count, self, "BOTTOMRIGHT", "TOPRIGHT")
                return
            end
            if HandleModifiedItemClick then pcall(HandleModifiedItemClick, it.link) end
            return
        end
        if button == "RightButton" then D.Use(self.sUIteBag, self.sUIteSlot) else D.Pickup(self.sUIteBag, self.sUIteSlot) end
    end)
    b.SplitStack = function(self, n)
        local fn = (_G.C_Container and _G.C_Container.SplitContainerItem) or _G.SplitContainerItem
        if fn then pcall(fn, self.sUIteBag, self.sUIteSlot, n) end
    end
    b:SetScript("OnDragStart", function(self) D.Pickup(self.sUIteBag, self.sUIteSlot) end)
    b:SetScript("OnReceiveDrag", function(self) D.Pickup(self.sUIteBag, self.sUIteSlot) end)
    b:SetScript("OnEnter", function(self)
        local tt = Tooltip(self, "ANCHOR_RIGHT")
        if tt and self.sUIteItem and tt.SetBagItem then pcall(tt.SetBagItem, tt, self.sUIteBag, self.sUIteSlot) end
        if tt then tt:Show() end
        AfterEnter(self)
    end)
    b:SetScript("OnLeave", HideTooltip)
end

local function RealButton(bag, slot)
    local key = bag .. ":" .. slot
    local b = real[key]
    if b then return b end
    local holder = Holder(bag)
    if B.TEMPLATE then
        for _, kind in ipairs({ "ItemButton", "Button" }) do
            local ok, made = pcall(CreateFrame, kind, nil, holder, B.TEMPLATE)
            if ok and made then b = made break end
        end
    end
    if b then
        b.sUIteTemplate = true
        if b.HookScript then
            b:HookScript("OnEnter", AfterEnter)
            b:HookScript("OnLeave", function(self) if self.sUIteEntry and self.sUIteEntry.empty then HideTooltip() end end)
        end
    else
        b = CreateFrame("Button", nil, holder)
        PlainItemScripts(b)
    end
    b:SetID(slot)
    -- the template finds its bag through the parent's ID; newer ones may keep their own
    if b.GetBagID and b.SetBagID then
        local ok, cur = pcall(b.GetBagID, b)
        if not ok or cur ~= bag then pcall(b.SetBagID, b, bag) end
    end
    b.sUIteBag, b.sUIteSlot = bag, slot
    Dress(b)
    b:Hide()
    if b.IsProtected and b:IsProtected() then B.protectedButtons = true end
    real[key] = b
    return b
end
B.RealButton = RealButton

-- Read-only buttons (another character, the bank away from the bank): tooltips and links only.
local function ReadOnlyButton(v, i)
    v.ro[i] = v.ro[i] or nil
    local b = v.ro[i]
    if b then return b end
    b = CreateFrame("Button", nil, v.content)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.12)
    Dress(b)
    b:SetScript("OnEnter", function(self)
        local e = self.sUIteEntry
        if not e then return end
        if e.empty then AfterEnter(self) return end
        local tt = Tooltip(self, "ANCHOR_RIGHT")
        if not tt then return end
        if e.item.link and tt.SetHyperlink then pcall(tt.SetHyperlink, tt, e.item.link) else tt:SetText(e.item.name or "") end
        if e.count > 1 then tt:AddLine("Count: " .. e.count, TextColor()) end
        tt:Show()
        if #e.members > 1 then AfterEnter(self) end
    end)
    b:SetScript("OnLeave", HideTooltip)
    b:SetScript("OnClick", function(self)
        local e = self.sUIteEntry
        if e and e.item and e.item.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            pcall(HandleModifiedItemClick, e.item.link)
        end
    end)
    b.sUIteReadOnly = true
    v.ro[i] = b
    return b
end

local glowing = {}
B.glowing = glowing

-- Shows entry e on button b.
local function Paint(b, e, size)
    b.sUIteEntry = e
    SetFontSizes(b, size or 36)
    local it = e.item
    local live = not it.readonly and not b.sUIteReadOnly
    if e.empty then
        b.sUIteItem = nil
        b.sUIteIcon:SetTexture(nil)
        b.sUIteIcon:Hide()
        b.sUIteCount:SetText(e.count > 0 and tostring(e.count) or "")
        b.sUIteCount:SetTextColor(Muted())
        b.sUIteLevel:SetText("")
        b.sUIteMark:SetText("")
        b.sUIteQuality:SetShown(false)
        b.sUIteGlow:SetShown(false)
        b.sUIteGlowFill:Hide()
        glowing[b] = nil
        if b.sUIteCD and b.sUIteCD.Clear then pcall(b.sUIteCD.Clear, b.sUIteCD) end
        b.count = 0
    else
        b.sUIteItem = it
        b.sUIteIcon:SetTexture(it.icon)
        b.sUIteIcon:Show()
        if b.sUIteIcon.SetDesaturated then pcall(b.sUIteIcon.SetDesaturated, b.sUIteIcon, it.locked and true or false) end
        b.sUIteCount:SetText(e.count > 1 and Short(e.count) or "")
        b.sUIteCount:SetTextColor(TextColor())
        local lvl = tonumber(it.ilvl) or 0
        if B.Get("bags.itemlevel") and F.IsEquipment(it) and lvl > 1 then
            b.sUIteLevel:SetText(tostring(math.floor(lvl)))
            local r, g, bl = QualityColor(it.quality)
            b.sUIteLevel:SetTextColor(r or 1, g or 1, bl or 1)
        else
            b.sUIteLevel:SetText("")
        end
        local q = tonumber(it.quality)
        if B.Get("bags.quality") and q and q ~= 1 then
            local r, g, bl = QualityColor(q)
            if r then b.sUIteQuality:SetColor(r, g, bl, 0.95) end
            b.sUIteQuality:SetShown(r ~= nil)
        else
            b.sUIteQuality:SetShown(false)
        end
        b.sUIteMark:SetText(it.questStarter and "!" or "")
        local glow = B.Get("bags.newglow") and e.isNew and true or false
        if glow then
            local r, g, bl = Accent()
            b.sUIteGlow:SetColor(r, g, bl, 1)
            b.sUIteGlowFill:SetColorTexture(r, g, bl, 0.18)
            b.sUIteGlowFill:Show()
            glowing[b] = true
        else
            b.sUIteGlowFill:Hide()
            glowing[b] = nil
        end
        b.sUIteGlow:SetShown(glow)
        -- the template's split-stack path reads `count` (a modified click, nothing protected). sUIte
        -- 0.6.0 no longer writes `hasItem` / `readable`: values written by addon code are tainted,
        -- and the template's click handler reading them before C_Container.UseContainerItem can
        -- turn right-clicking a usable item into an ADDON_ACTION_FORBIDDEN for sUIte.
        b.count = it.count or 1
        if b.sUIteCD then
            if live then
                local start, dur, enable = D.Cooldown(it.bag, it.slot)
                if CooldownFrame_Set then
                    pcall(CooldownFrame_Set, b.sUIteCD, start, dur, enable)
                elseif b.sUIteCD.SetCooldown then
                    pcall(b.sUIteCD.SetCooldown, b.sUIteCD, start, dur)
                end
            elseif b.sUIteCD.Clear then
                pcall(b.sUIteCD.Clear, b.sUIteCD)
            end
        end
    end
    local ctype = e.ctype or it.ctype
    local r, g, bl = nil, nil, nil
    if B.Get("bags.slotcolors") then r, g, bl = B.SpecialColor(ctype) end
    if r then b.sUIteSpecial:SetColor(r, g, bl, 1) end
    b.sUIteSpecial:SetShown(r ~= nil)
    -- hovering a bag on a bag bar shows its slots
    local hb = B.highlightBag
    local inBag = true
    if hb ~= nil then
        inBag = false
        for _, m in ipairs(e.members or {}) do if m.bag == hb then inBag = true end end
        if e.empty or #(e.members or {}) == 0 then inBag = it.bag == hb end
    end
    b:SetAlpha(inBag and 1 or 0.3)
end
B.Paint = Paint

---------------------------------------------------------------------------
-- Bag buttons (the bag bar on the page and the one inside the bag window)
---------------------------------------------------------------------------
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
local KEYRING_ICON = "Interface\\Icons\\INV_Misc_Key_14"
local REAGENT_ICON = "Interface\\Icons\\INV_Misc_Bag_10_Green"
B.BLIZZ_BAG_BUTTONS = { "MainMenuBarBackpackButton", "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot",
    "CharacterBag3Slot", "CharacterReagentBag0Slot", "BagBarExpandToggle", "KeyRingButton" }

local function BagLabel(bag)
    if bag == D.BACKPACK then return "Backpack" end
    if bag == D.KEYRING then return "Keyring" end
    if bag == D.BANK then return "Bank" end
    if bag == D.REAGENTBANK then return "Reagent bank" end
    if bag == D.ReagentBag() then return "Reagent bag" end
    local inv = D.InvSlot(bag)
    if inv and GetInventoryItemLink then
        local ok, link = pcall(GetInventoryItemLink, "player", inv)
        if ok and link then return D.NameFromLink(link) or ("Bag " .. bag) end
    end
    return "Bag " .. bag
end
B.BagLabel = BagLabel

local function PutInto(bag)
    if not (CursorHasItem and CursorHasItem()) then return false end
    if bag == D.BACKPACK then
        if PutItemInBackpack then pcall(PutItemInBackpack) end
    elseif bag == D.KEYRING then
        if PutKeyInKeyRing then pcall(PutKeyInKeyRing) end
    else
        local inv = D.InvSlot(bag)
        if inv and PutItemInBag then pcall(PutItemInBag, inv) end
    end
    return true
end
B.PutInto = PutInto

local function BagFree(bag)
    local c = B.live and B.live[bag]
    if not c then return nil, nil end
    local free = 0
    for slot = 1, c.size do if not c.slots[slot] then free = free + 1 end end
    return free, c.size
end

local function InventoryFree()
    local free, total = 0, 0
    for bag, c in pairs(B.live or {}) do
        if c.kind == "bags" then
            total = total + c.size
            for slot = 1, c.size do if not c.slots[slot] then free = free + 1 end end
        end
    end
    return free, total
end
B.InventoryFree = InventoryFree

local function NewBagButton(parent, bar)
    local b = CreateFrame("Button", nil, parent)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.12)
    Dress(b)
    b.sUIteBar = bar
    b:SetScript("OnClick", function(self, button)
        if PutInto(self.sUIteBag) then return end
        if bar.mode == "page" or button == "RightButton" then
            if B.IsOn() then B.Toggle() elseif ToggleAllBags then pcall(ToggleAllBags) end
        else
            B.FilterBag(bar.view, self.sUIteBag)
        end
    end)
    b:SetScript("OnReceiveDrag", function(self) PutInto(self.sUIteBag) end)
    b:SetScript("OnDragStart", function(self)
        local inv = D.InvSlot(self.sUIteBag)
        if not inv then return end
        if PickupBagFromSlot then pcall(PickupBagFromSlot, inv) elseif PickupInventoryItem then pcall(PickupInventoryItem, inv) end
    end)
    b:SetScript("OnEnter", function(self)
        local bag = self.sUIteBag
        local tt = Tooltip(self, "ANCHOR_TOP")
        if tt then
            local inv = D.InvSlot(bag)
            local shown = false
            if inv and tt.SetInventoryItem then
                local ok, has = pcall(tt.SetInventoryItem, tt, "player", inv)
                shown = ok and has ~= false
            end
            if not shown then tt:SetText(BagLabel(bag)) end
            local free, size = BagFree(bag)
            if free then tt:AddLine(free .. "/" .. size .. " free", TextColor()) end
            if bar.mode == "page" then
                tt:AddLine("Click: open the bags", Muted())
            else
                tt:AddLine("Click: show only this bag", Muted())
            end
            tt:Show()
        end
        B.SetHighlightBag(bag)
    end)
    b:SetScript("OnLeave", function() HideTooltip(); B.SetHighlightBag(nil) end)
    return b
end

local function UpdateBagButton(b, size)
    local bag = b.sUIteBag
    SetFontSizes(b, size or 30)
    local tex
    if bag == D.BACKPACK then tex = BACKPACK_ICON
    elseif bag == D.KEYRING then tex = KEYRING_ICON
    else
        local inv = D.InvSlot(bag)
        if inv and GetInventoryItemTexture then
            local ok, t = pcall(GetInventoryItemTexture, "player", inv)
            if ok then tex = t end
        end
        if not tex and bag == D.ReagentBag() and D.NumSlots(bag) > 0 then tex = REAGENT_ICON end
    end
    b.sUIteIcon:SetTexture(tex)
    if tex then b.sUIteIcon:Show() else b.sUIteIcon:Hide() end
    local inv = D.InvSlot(bag)
    local locked = inv and IsInventoryItemLocked and IsInventoryItemLocked(inv)
    if b.sUIteIcon.SetDesaturated then pcall(b.sUIteIcon.SetDesaturated, b.sUIteIcon, locked and true or false) end
    local free = BagFree(bag)
    if b.sUIteBar.mode == "page" and bag == D.BACKPACK then free = InventoryFree() end
    b.sUIteCount:SetText(free and tostring(free) or "")
    b.sUIteCount:SetTextColor(Muted())
    local c = B.live and B.live[bag]
    local r, g, bl = nil, nil, nil
    if c and B.Get("bags.slotcolors") then r, g, bl = B.SpecialColor(c.type) end
    if r then b.sUIteSpecial:SetColor(r, g, bl, 1) end
    b.sUIteSpecial:SetShown(r ~= nil)
    local view = b.sUIteBar.view
    local active = view and view.bagFilter == bag
    if active then b.sUIteActive:SetColor(Accent()) end
    b.sUIteActive:SetShown(active and true or false)
end

local pageBars, windowBars = {}, {}
B.pageBars = pageBars

-- Which bags a bar shows.
local function BarBags(bar)
    local list = {}
    if bar.mode == "page" then
        if D.NumSlots(D.KEYRING) > 0 then list[#list + 1] = D.KEYRING end
        local rb = D.ReagentBag()
        if rb then list[#list + 1] = rb end
        for i = D.NumBagSlots(), 1, -1 do list[#list + 1] = D.BACKPACK + i end
        list[#list + 1] = D.BACKPACK
        return list
    end
    local spec = bar.view and bar.view.spec
    for _, bag in ipairs(spec and spec.bags or {}) do
        if bag ~= D.BANK and bag ~= D.REAGENTBANK and (bag == D.BACKPACK or bag == D.KEYRING or D.InvSlot(bag)) then
            if bag ~= D.KEYRING or D.NumSlots(D.KEYRING) > 0 then list[#list + 1] = bag end
        end
    end
    return list
end

function B.LayoutBagBar(bar)
    local bags = BarBags(bar)
    local n = #bags
    local w, h = bar.w or 100, bar.h or 30
    local vertical = h > w * 1.5
    local gap = 3
    local size
    if vertical then size = math.min(w, (h - (n - 1) * gap) / math.max(1, n))
    else size = math.min(h, (w - (n - 1) * gap) / math.max(1, n)) end
    size = math.max(12, math.floor(size))
    local span = n * size + (n - 1) * gap
    for i, bag in ipairs(bags) do
        local b = bar.buttons[i] or NewBagButton(bar.host, bar)
        bar.buttons[i] = b
        b.sUIteBag = bag
        b:ClearAllPoints()
        b:SetSize(size, size)
        if vertical then
            b:SetPoint("TOPLEFT", bar.host, "TOPLEFT", math.floor((w - size) / 2), -(math.floor((h - span) / 2) + (i - 1) * (size + gap)))
        else
            b:SetPoint("TOPLEFT", bar.host, "TOPLEFT", math.floor((w - span) / 2) + (i - 1) * (size + gap), -math.floor((h - size) / 2))
        end
        b:Show()
        UpdateBagButton(b, size)
    end
    for i = n + 1, #bar.buttons do bar.buttons[i]:Hide() end
    bar.size = size
end

function B.UpdateBagBars()
    for _, bar in ipairs(pageBars) do if bar.host:IsShown() then B.LayoutBagBar(bar) end end
    for _, bar in ipairs(windowBars) do if bar.view and bar.view.frame and bar.view.frame:IsShown() then B.LayoutBagBar(bar) end end
end

function B.SetHighlightBag(bag)
    if B.highlightBag == bag then return end
    B.highlightBag = bag
    for _, v in ipairs(B.views or {}) do
        for b in pairs(v.used or {}) do if b.sUIteEntry then Paint(b, b.sUIteEntry, v.slotSize) end end
    end
end

---------------------------------------------------------------------------
-- Views: one per window (the main one in the design's Bag Window or a standalone
-- window; extra ones for separated reagents / keys / bank / single bags)
---------------------------------------------------------------------------
local hosts, hostsByFrame = {}, {}
B.hosts = hosts
local windows = {}
B.windows = windows
B.views = {}
local viewCache = {}
B.query = ""

local function CurrentCharKey()
    local c = B.Get("bags.character")
    if type(c) ~= "string" or c == "" or not D.DB().chars[c] then return D.CharKey() end
    return c
end
B.CurrentCharKey = CurrentCharKey

local function Concat(...)
    local out = {}
    for i = 1, select("#", ...) do
        local t = select(i, ...)
        if type(t) == "table" then for _, v in ipairs(t) do out[#out + 1] = v end
        elseif t ~= nil and t ~= false then out[#out + 1] = t end
    end
    return out
end

local function KeysFilter(it) return it.flag == "keys" or it.bag == D.KEYRING end
local function KeyringEmpty(c) return c.type == "keyring" end

-- The windows to show for the current settings: { { id, title, bags, filter, emptyFilter }, ... }
function B.ComputeSpecs()
    local sep = B.Get("bags.separate") or "none"
    local reagentSep = sep == "reagent" or sep == "both"
    local keysSep = sep == "keys" or sep == "both"
    local onebag = B.Get("bags.onebag") ~= false
    local loc = B.Get("bags.location") or "bags"
    local inv, rb, kr = D.InventoryBags(), D.ReagentBag(), D.KEYRING
    local bank, rbank = D.BankBags(), D.REAGENTBANK
    local specs = {}
    local main = { id = "main", title = "Bags" }
    if loc == "bank" then
        main.bags, main.title = Concat(bank, not reagentSep and rbank), "Bank"
    elseif loc == "reagentbank" then
        main.bags, main.title = { rbank }, "Reagent bank"
    elseif loc == "keys" then
        main.bags, main.title, main.filter, main.emptyFilter = Concat(inv, rb, kr), "Keys", KeysFilter, KeyringEmpty
    elseif loc == "all" then
        main.bags, main.title = Concat(inv, rb, kr, bank, rbank), "All items"
    else
        loc = "bags"
        main.bags = Concat(inv, not reagentSep and rb, not keysSep and kr)
    end
    specs[1] = main
    if loc == "bags" then
        if not onebag then
            main.bags, main.title = { D.BACKPACK }, "Backpack"
            for i = 1, D.NumBagSlots() do
                specs[#specs + 1] = { id = "bag" .. i, bags = { D.BACKPACK + i }, title = BagLabel(D.BACKPACK + i), single = true }
            end
            if rb and not reagentSep then specs[#specs + 1] = { id = "rbag", bags = { rb }, title = "Reagent bag", single = true } end
            if not keysSep then specs[#specs + 1] = { id = "keyring", bags = { kr }, title = "Keyring", single = true } end
        end
        if reagentSep and (rb or B.bankOpen) then
            specs[#specs + 1] = { id = "reagent", bags = Concat(rb, B.bankOpen and rbank), title = "Reagents" }
        end
        if keysSep then specs[#specs + 1] = { id = "keys", bags = { kr }, title = "Keys" } end
        if B.bankOpen then
            specs[#specs + 1] = { id = "bank", bags = Concat(bank, not reagentSep and rbank), title = "Bank" }
        end
    end
    return specs
end

-- The containers of a spec: live ones for this character, saved ones otherwise.
local function ContainersFor(spec, charKey)
    local list = {}
    local current = charKey == D.CharKey()
    for _, bag in ipairs(spec.bags or {}) do
        local c
        local kind = D.KindOf(bag)
        local liveOK = kind == "bags" or kind == "keys" or B.bankOpen
        if current and liveOK and B.live and B.live[bag] then
            c = B.live[bag]
        elseif current and B.live and (kind == "bags" or kind == "keys" or B.bankOpen) then
            c = nil   -- (no bag in that slot)
        else
            c = D.LoadSaved(charKey, bag)
        end
        if c and (c.size or 0) > 0 then list[#list + 1] = c end
    end
    return list
end
B.ContainersFor = ContainersFor

-- The design's Bag Window in use (newest active design), or nil.
function B.CurrentHost()
    local best, bestOrder
    for _, h in ipairs(hosts) do
        local layout, def = h.layout, h.def
        local inUse = S.IsActive and S.IsActive(layout) and not def.sUIteSuppressed
            and not (S.IsParentOff and S.IsParentOff(h.key, def))
        if inUse then
            local o = (sUIteDB and sUIteDB.activeOrder and tonumber(sUIteDB.activeOrder[layout.key])) or 0
            if not best or o > bestOrder then best, bestOrder = h, o end
        end
    end
    return best
end

function B.HostByKey(key)
    for _, h in ipairs(hosts) do if h.key == key then return h end end
    return nil
end

-- scroll area with a thin kit scrollbar
local function MakeScroll(v, area)
    local sf = CreateFrame("ScrollFrame", nil, area)
    sf:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
    sf:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(10, 10)
    if sf.SetScrollChild then sf:SetScrollChild(content) end
    sf:EnableMouseWheel(true)
    local track = CreateFrame("Frame", nil, area)
    track:SetPoint("TOPRIGHT", area, "TOPRIGHT", -1, -2)
    track:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -1, 2)
    track:SetWidth(SCROLLBAR - 3)
    track:SetFrameLevel(sf:GetFrameLevel() + 20)
    Art(track, "scrollbar.track")
    local thumb = CreateFrame("Frame", nil, track)
    thumb:SetWidth(SCROLLBAR - 3)
    thumb:SetHeight(20)
    thumb:SetPoint("TOP", track, "TOP", 0, 0)
    Art(thumb, "scrollbar.thumb")
    thumb:EnableMouse(true)
    track:Hide()
    v.scroll, v.content, v.track, v.thumb = sf, content, track, thumb
    local function SetScroll(value)
        local max = v.scrollMax or 0
        value = Clamp(value, 0, max)
        if sf.SetVerticalScroll then sf:SetVerticalScroll(value) end
        v.scrollValue = value
        local th = track.GetHeight and track:GetHeight() or 0
        th = (th and th > 0) and th or (v.visibleH or 100)
        local h = math.max(16, th * (v.visibleH or 1) / math.max(1, (v.visibleH or 1) + max))
        thumb:SetHeight(h)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -((th - h) * (max > 0 and value / max or 0)))
    end
    v.SetScroll = SetScroll
    sf:SetScript("OnMouseWheel", function(_, delta)
        SetScroll((v.scrollValue or 0) - delta * ((v.slotSize or 36) + GAP) * 2)
    end)
    thumb:SetScript("OnMouseDown", function()
        local _, y = GetCursorPosition()
        thumb.drag = { y = y, value = v.scrollValue or 0 }
    end)
    thumb:SetScript("OnMouseUp", function() thumb.drag = nil end)
    thumb:SetScript("OnUpdate", function()
        if not thumb.drag or not thumb:IsVisible() then return end
        local _, y = GetCursorPosition()
        local scale = thumb:GetEffectiveScale() or 1
        local th = track:GetHeight() or 1
        local max = v.scrollMax or 0
        local dy = (thumb.drag.y - y) / scale
        local travel = math.max(1, th - (thumb:GetHeight() or 16))
        SetScroll(thumb.drag.value + dy * max / travel)
    end)
end

local function SortLabel()
    local cur = B.Get("bags.sort")
    for _, s in ipairs(F.SORTS) do if s.value == cur then return "Sort: " .. s.label end end
    return "Sort"
end
local function SortItems()
    local items = {}
    for _, s in ipairs(F.SORTS) do
        items[#items + 1] = { text = s.label, checked = function() return B.Get("bags.sort") == s.value end,
            func = function() B.Set("bags.sort", s.value) end }
    end
    return items
end

local LOCATIONS = { { value = "bags", label = "Bags" }, { value = "bank", label = "Bank" },
    { value = "reagentbank", label = "Reagent bank" }, { value = "keys", label = "Keys" }, { value = "all", label = "All" } }
local function LocationLabel()
    local cur = B.Get("bags.location")
    for _, l in ipairs(LOCATIONS) do if l.value == cur then return l.label end end
    return "Bags"
end
local function HasContainer(bag)
    if D.NumSlots(bag) > 0 then return true end
    local ch = D.CharData(CurrentCharKey())
    return ch ~= nil and ch.containers[bag] ~= nil
end
local function LocationItems()
    local items = {}
    for _, l in ipairs(LOCATIONS) do
        local ok = true
        if l.value == "reagentbank" then ok = HasContainer(D.REAGENTBANK) end
        if l.value == "keys" then ok = HasContainer(D.KEYRING) or true end
        if ok then
            items[#items + 1] = { text = l.label, checked = function() return B.Get("bags.location") == l.value end,
                func = function() B.Set("bags.location", l.value) end }
        end
    end
    return items
end

local function CharLabel()
    local key = CurrentCharKey()
    local ch = D.CharData(key)
    local name = ch and ch.name or key
    if type(name) == "string" then name = name:match("^(%S+)") or name end
    return name or "Character"
end
local function CharItems()
    local items = { { text = "Switch character", isTitle = true } }
    local cur = CurrentCharKey()
    for _, c in ipairs(D.Characters()) do
        local label = tostring(c.name) .. (c.realm and c.realm ~= "" and (" (" .. c.realm .. ")") or "")
        if c.key == D.CharKey() then label = label .. " - you" end
        items[#items + 1] = { text = label, checked = function() return CurrentCharKey() == c.key end,
            tooltip = D.MoneyString(c.money or 0),
            func = function() B.Set("bags.character", c.key == D.CharKey() and "" or c.key) end }
    end
    if cur ~= D.CharKey() then
        items[#items + 1] = { text = "Forget this character", func = function()
            D.DB().chars[cur] = nil
            B.Set("bags.character", "")
        end }
    end
    return items
end

local function Toggle(key, text)
    return { text = text, keepOpen = true, checked = function() return B.Get(key) and true or false end,
        func = function() B.Set(key, not B.Get(key)) end }
end

local function SectionItems()
    local order, off = F.ParseOrder(B.Get("bags.sectionorder"))
    local items = { { text = "Click: on/off. Right-click: move up", isTitle = true } }
    for i, k in ipairs(order) do
        items[#items + 1] = { text = F.LABEL[k] or k, keepOpen = true, checked = not off[k], func = function(button)
            local o2, off2 = F.ParseOrder(B.Get("bags.sectionorder"))
            if button == "RightButton" then
                for j, kk in ipairs(o2) do
                    if kk == k and j > 1 then o2[j], o2[j - 1] = o2[j - 1], o2[j] break end
                end
            else
                off2[k] = not off2[k] or nil
            end
            B.Set("bags.sectionorder", F.FormatOrder(o2, off2))
            -- redraw this submenu with the new order
            S.After(0, function()
                local m = menuFrames[2]
                if m and m:IsShown() then Menu.Open(m.anchor, SectionItems(), 2) end
            end)
        end }
        local _ = i
    end
    items[#items + 1] = { text = "Reset order", func = function() B.Set("bags.sectionorder", "") end }
    return items
end

local function NumberItems(key, values)
    local items = {}
    for _, n in ipairs(values) do
        items[#items + 1] = { text = tostring(n), checked = function() return tonumber(B.Get(key)) == n end,
            func = function() B.Set(key, n) end }
    end
    return items
end

local function SettingsItems()
    local separate = {}
    for _, c in ipairs(SPECS[2][2].choices) do
        separate[#separate + 1] = { text = c.label, checked = function() return B.Get("bags.separate") == c.value end,
            func = function() B.Set("bags.separate", c.value) end }
    end
    return {
        Toggle("bags.sections", "Sections"),
        Toggle("bags.virtualstack", "Stack items on one slot"),
        Toggle("bags.autofill", "Fill special bags first"),
        Toggle("bags.slotcolors", "Colour special bag slots"),
        Toggle("bags.newglow", "Glow on new items"),
        Toggle("bags.itemlevel", "Item level"),
        Toggle("bags.quality", "Quality borders"),
        Toggle("bags.junkbutton", "Sell junk button"),
        Toggle("bags.onebag", "All bags in one window"),
        { text = "Separate windows", sub = separate },
        { text = "Columns", sub = function() return NumberItems("bags.columns", { 6, 8, 10, 12, 14, 16, 18, 20, 24 }) end },
        { text = "Slot size", sub = function() return NumberItems("bags.slotsize", { 28, 32, 36, 40, 44, 48 }) end },
        { text = "Sections order", sub = SectionItems },
    }
end
B.SettingsItems = SettingsItems

-- Junk at a vendor
local function JunkList()
    local list, value = {}, 0
    for bag, c in pairs(B.live or {}) do
        if c.kind == "bags" then
            for slot = 1, c.size do
                local it = c.slots[slot]
                if it and it.quality == 0 and not it.locked and not it.noValue and (tonumber(it.sellPrice) or 0) > 0 then
                    list[#list + 1] = it
                    value = value + it.sellPrice * (it.count or 1)
                end
            end
        end
    end
    return list, value
end

function B.SellJunk()
    if not B.merchantOpen then return 0 end
    local list, value = JunkList()
    for _, it in ipairs(list) do D.Use(it.bag, it.slot) end
    if #list > 0 then
        S.Print(string.format("Sold %d junk item%s for %s.", #list, #list == 1 and "" or "s", D.MoneyString(value)))
    end
    return #list
end

-- tools row: [search][free] ... [junk][sort][location][character][options]
local function BuildTools(v, host, withSearch)
    v.toolsHost = host
    v.sortDD = Dropdown(host, SortLabel, SortItems)
    v.locDD = Dropdown(host, LocationLabel, LocationItems)
    v.charDD = Dropdown(host, CharLabel, CharItems)
    v.gear = PushButton(host, "", function(self)
        if Menu.IsOpenFor(self) then Menu.CloseAll() else Menu.Open(self, SettingsItems()) end
    end, "Interface\\Icons\\INV_Misc_Gear_01")
    v.junk = PushButton(host, "Sell junk", function() B.SellJunk() end)
    v.junk:Hide()
    if withSearch then v.searchHost = host end
end

local function LayoutTools(v, w, h)
    local host = v.toolsHost
    if not host then return end
    h = math.max(16, math.min(h or TOOLS_H, 24))
    local y = -math.floor(((v.toolsH or h) - h) / 2)
    local widths = { gear = h, char = 92, loc = 78, sort = 104, junk = 72 }
    local showJunk = B.merchantOpen and B.Get("bags.junkbutton") and (#(JunkList()) > 0)
    local need = widths.gear + widths.char + widths.loc + widths.sort + 4 * 4 + (showJunk and (widths.junk + 4) or 0)
    local searchW = v.searchInTools and 120 or 0
    local scale = 1
    if need + searchW > w then scale = math.max(0.5, (w - searchW) / (need + searchW)) end
    local x = w
    local function place(b, bw)
        bw = math.floor(bw * scale)
        x = x - bw
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", host, "TOPLEFT", x, y)
        b:SetSize(bw, h)
        b:Show()
        x = x - 4
    end
    place(v.gear, widths.gear)
    place(v.charDD, widths.char)
    place(v.locDD, widths.loc)
    place(v.sortDD, widths.sort)
    if showJunk then
        local list = JunkList()
        v.junk.text:SetText("Sell junk (" .. #list .. ")")
        place(v.junk, widths.junk)
    else
        v.junk:Hide()
    end
    v.sortDD:Update(); v.locDD:Update(); v.charDD:Update()
    if v.searchBox and v.searchInTools then
        v.searchBox:ClearAllPoints()
        v.searchBox:SetPoint("TOPLEFT", host, "TOPLEFT", 0, y)
        v.searchBox:SetSize(math.max(40, x), h)
    end
end

local function BuildSearch(v, host, w, h)
    local eb = CreateFrame("EditBox", nil, host)
    eb:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    eb:SetSize(math.max(40, w or 120), math.max(16, math.min(h or 22, 24)))
    if eb.SetAutoFocus then eb:SetAutoFocus(false) end
    SetFont(eb, 12, "")
    if eb.SetTextColor then eb:SetTextColor(TextColor()) end
    if eb.SetTextInsets then eb:SetTextInsets(6, 6, 0, 0) end
    Art(eb, "editbox")
    eb.hint = Text(eb, 11, "")
    eb.hint:SetPoint("LEFT", eb, "LEFT", 7, 0)
    eb.hint:SetText("Search")
    eb.hint:SetTextColor(Muted())
    eb:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        if t ~= "" then self.hint:Hide() else self.hint:Show() end
        if t ~= B.query then
            B.query = t
            for _, other in ipairs(B.searchBoxes) do
                if other ~= self and (other:GetText() or "") ~= t then other:SetText(t) end
            end
            B.ScheduleLayout(0.05)
        end
    end)
    eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    v.searchBox = eb
    B.searchBoxes = B.searchBoxes or {}
    table.insert(B.searchBoxes, eb)
    return eb
end
B.searchBoxes = {}

local function MoneyTooltip(self)
    local tt = Tooltip(self, "ANCHOR_TOP")
    if not tt then return end
    tt:SetText("Money")
    local total = 0
    for _, c in ipairs(D.Characters()) do
        tt:AddDoubleLine(tostring(c.name), D.MoneyString(c.money or 0), 1, 1, 1, 1, 1, 1)
        total = total + (c.money or 0)
    end
    tt:AddDoubleLine("Total", D.MoneyString(total), 1, 0.82, 0, 1, 1, 1)
    tt:Show()
end

local function BuildMoney(v, host, w, h)
    local f = CreateFrame("Frame", nil, host)
    f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    f:SetSize(math.max(20, w or 120), math.max(12, h or 20))
    f:EnableMouse(true)
    f.text = Text(f, 12, "")
    f.text:SetAllPoints(f)
    f.text:SetJustifyH("RIGHT")
    f:SetScript("OnEnter", MoneyTooltip)
    f:SetScript("OnLeave", HideTooltip)
    v.money = f
    return f
end

local function BuildCurrency(v, host, w, h)
    local f = CreateFrame("Frame", nil, host)
    f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    f:SetSize(math.max(20, w or 120), math.max(12, h or 20))
    f:EnableMouse(true)
    f.text = Text(f, 12, "")
    f.text:SetAllPoints(f)
    f.text:SetJustifyH("LEFT")
    f:SetScript("OnEnter", function(self)
        local list = D.Currencies()
        if #list == 0 then return end
        local tt = Tooltip(self, "ANCHOR_TOP")
        if not tt then return end
        tt:SetText("Currencies")
        for _, c in ipairs(list) do tt:AddDoubleLine(c.name, tostring(c.count), 1, 1, 1, 1, 1, 1) end
        tt:Show()
    end)
    f:SetScript("OnLeave", HideTooltip)
    v.currency = f
    return f
end

local function BuildWindowBagBar(v, host, w, h)
    local bar = { host = host, w = w, h = h, buttons = {}, mode = "window", view = v }
    v.bagbar = bar
    windowBars[#windowBars + 1] = bar
    return bar
end

-- standalone window (index 1 = main)
local function SavePosition(win)
    local p, _, rp, x, y = win:GetPoint(1)
    if p then D.DB().windows[win:GetName() or "?"] = { p, rp, x, y } end
end

local function WindowHidden()
    if B.isOpen and not B.closingNow then B.Close() end
end

local function Window(index)
    if windows[index] then return windows[index] end
    local name = index == 1 and "sUIteBagsWindow" or ("sUIteBagsWindow" .. index)
    local w = CreateFrame("Frame", name, UIParent)
    pcall(w.SetFrameStrata, w, "HIGH")
    if w.SetToplevel then pcall(w.SetToplevel, w, true) end
    w:EnableMouse(true)
    w:SetMovable(true)
    pcall(w.SetClampedToScreen, w, true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) self:StartMoving() end)
    w:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.sUIteMoved = true
        SavePosition(self)
    end)
    w:SetSize(400, 300)
    Art(w, "panel")
    local tb = CreateFrame("Frame", nil, w)
    tb:SetPoint("TOPLEFT", w, "TOPLEFT", 1, -1)
    tb:SetPoint("TOPRIGHT", w, "TOPRIGHT", -1, -1)
    tb:SetHeight(TITLE_H)
    Art(tb, "titlebar")
    w.sUIteTitle = Text(tb, 13, "")
    w.sUIteTitle:SetPoint("LEFT", tb, "LEFT", 8, 0)
    w.sUIteTitle:SetJustifyH("LEFT")
    w.sUIteFree = Text(tb, 11, "")
    w.sUIteFree:SetPoint("RIGHT", tb, "RIGHT", -28, 0)
    w.sUIteFree:SetTextColor(Muted())
    local close = CreateFrame("Button", nil, tb)
    close:SetSize(TITLE_H - 6, TITLE_H - 6)
    close:SetPoint("RIGHT", tb, "RIGHT", -3, 0)
    if HasPart("close") then
        Art(close, "close", true)
    else
        close.x = Text(close, 13, "")
        close.x:SetPoint("CENTER", close, "CENTER", 0, 0)
        close.x:SetText("x")
        close.x:SetTextColor(Muted())
    end
    local chl = close:CreateTexture(nil, "HIGHLIGHT")
    chl:SetAllPoints(close)
    chl:SetColorTexture(1, 1, 1, 0.12)
    close:SetScript("OnClick", function() B.Close() end)
    w.sUIteClose = close
    w.sUIteInset = CreateFrame("Frame", nil, w)
    Art(w.sUIteInset, "inset")
    if index == 1 then
        w.sUIteTools = CreateFrame("Frame", nil, w)
        w.sUIteFoot = CreateFrame("Frame", nil, w)
    end
    local pos = D.DB().windows[name]
    if index == 1 then
        if type(pos) == "table" and pos[1] then
            w:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
            w.sUIteMoved = true
        else
            w:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 110)
        end
    end
    w:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    w:HookScript("OnHide", WindowHidden)
    windows[index] = w
    return w
end
B.Window = Window

local function BuildWindowView(v, index)
    local w = Window(index)
    v.frame, v.standalone, v.index = w, true, index
    v.itemsArea = w.sUIteInset
    MakeScroll(v, w.sUIteInset)
    if index == 1 then
        BuildTools(v, w.sUIteTools, true)
        v.searchInTools = true
        BuildSearch(v, w.sUIteTools, 120, TOOLS_H)
        local foot = w.sUIteFoot
        BuildCurrency(v, foot, 100, FOOT_H)
        BuildMoney(v, foot, 140, FOOT_H)
        v.footBag = Sub(foot, 0, 0, 100, FOOT_H)
        BuildWindowBagBar(v, v.footBag, 100, FOOT_H)
    end
end

local function BuildHostView(v, h)
    local f = h.frame
    v.frame, v.host = f, h
    local L = h.layers
    local area, aw, ah
    if L.bagitems then
        area, aw, ah = L.bagitems.lf, L.bagitems.l.w or 300, L.bagitems.l.h or 300
    else
        local def = h.def
        aw, ah = (def.w or 400) - 16, (def.h or 400) - 36 - 12
        area = Sub(f, 8, 36, aw, ah)
        area:SetFrameLevel(f.sUIteTopLevel or (f:GetFrameLevel() + 20))
    end
    local top, bottom = 0, 0
    if not L.bagtools then
        v.toolsArea = Sub(area, 0, 0, aw, TOOLS_H)
        top = TOOLS_H + 3
    end
    if not L.bagmoney and not L.bagcurrency then
        v.footArea = Sub(area, 0, ah - FOOT_H, aw, FOOT_H)
        bottom = FOOT_H + 2
    end
    v.itemsArea = Sub(area, 0, top, aw, ah - top - bottom)
    v.areaW, v.areaH = aw, ah - top - bottom
    MakeScroll(v, v.itemsArea)
    local tl = L.bagtools
    local toolsHost = tl and tl.lf or v.toolsArea
    local toolsW = tl and (tl.l.w or 300) or aw
    v.toolsW, v.toolsH = toolsW, tl and (tl.l.h or TOOLS_H) or TOOLS_H
    BuildTools(v, toolsHost, not L.bagsearch)
    if L.bagsearch then
        BuildSearch(v, L.bagsearch.lf, L.bagsearch.l.w, L.bagsearch.l.h)
    else
        v.searchInTools = true
        BuildSearch(v, toolsHost, 120, TOOLS_H)
    end
    if L.bagmoney then BuildMoney(v, L.bagmoney.lf, L.bagmoney.l.w, L.bagmoney.l.h)
    elseif v.footArea then
        local m = BuildMoney(v, v.footArea, math.floor(aw / 2), FOOT_H)
        m:ClearAllPoints()
        m:SetPoint("TOPRIGHT", v.footArea, "TOPRIGHT", 0, 0)
    end
    if L.bagcurrency then BuildCurrency(v, L.bagcurrency.lf, L.bagcurrency.l.w, L.bagcurrency.l.h)
    elseif v.footArea then BuildCurrency(v, v.footArea, math.floor(aw / 2), FOOT_H) end
    if L.bagbar then BuildWindowBagBar(v, L.bagbar.lf, L.bagbar.l.w or 200, L.bagbar.l.h or 30) end
    -- Escape closes it
    if f.HookScript and not f.sUIteBagsHooked then
        f.sUIteBagsHooked = true
        f:HookScript("OnHide", function()
            if B.mainHostFrame == f then WindowHidden() end
        end)
    end
end

local function GetView(key, spec, host, index)
    local v = viewCache[key]
    if not v then
        v = { key = key, ro = {}, rows = {}, used = {} }
        if host then BuildHostView(v, host) else BuildWindowView(v, index) end
        viewCache[key] = v
    end
    v.spec = spec
    v.main = spec.id == "main"
    return v
end

local function ShowFrame(v)
    local f = v.frame
    if v.host then
        local key = f.sUIteKey
        if S.opened then S.opened[key] = true end
        if not f:IsShown() and S.Render and S.Render.Position then pcall(S.Render.Position, f) end
        f.sUIteOn = true
        B.mainHostFrame = f
        _G.sUIteBagsHostWindow = f
    end
    local ok = pcall(f.Show, f)
    if not ok then S.Warn("bagscombat", "The bags can't be opened in combat on this client.") end
end

local function HideFrame(v)
    local f = v.frame
    if v.host and S.opened then S.opened[f.sUIteKey] = nil end
    pcall(f.Hide, f)
end

function B.RebuildViews()
    B.viewsDirty = false
    local specs = B.ComputeSpecs()
    local host = B.CurrentHost()
    B.lastHost = host
    local new = {}
    for i, spec in ipairs(specs) do
        local key, v
        if i == 1 and host then
            key = "host:" .. tostring(host.key)
            v = GetView(key, spec, host)
        else
            local index = (i == 1) and 1 or i
            if host and i > 1 then index = i end
            v = GetView("win:" .. index, spec, nil, index)
        end
        new[#new + 1] = v
    end
    -- windows no longer used
    for _, old in ipairs(B.views) do
        local keep = false
        for _, v in ipairs(new) do if v == old then keep = true end end
        if not keep and old.frame:IsShown() then
            B.closingNow = true
            HideFrame(old)
            B.closingNow = false
        end
    end
    B.views = new
    return new
end

local function HeadingRow(v, i)
    local r = v.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, v.content)
    Art(r, "row")
    r.text = Text(r, 11, "")
    r.text:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.text:SetJustifyH("LEFT")
    r.count = Text(r, 10, "")
    r.count:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.count:SetTextColor(Muted())
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnClick", function(self)
        local db = D.DB()
        db.collapsed = db.collapsed or {}
        db.collapsed[self.sUIteKey] = not db.collapsed[self.sUIteKey] or nil
        B.LayoutAll()
    end)
    v.rows[i] = r
    return r
end

local claimed = {}

-- Lays out one view: sections, slots, scroll range, window size.
function B.LayoutView(v)
    local spec = v.spec
    local charKey = CurrentCharKey()
    local containers = ContainersFor(spec, charKey)
    v.containers = containers
    local order, off = F.ParseOrder(B.Get("bags.sectionorder"))
    local opts = {
        virtual = B.Get("bags.virtualstack") and true or false,
        sections = B.Get("bags.sections") and true or false,
        sort = B.Get("bags.sort"), query = B.query, order = order, off = off, setIDs = B.setIDs,
        filter = spec.filter, bagFilter = v.bagFilter,
    }
    local list = containers
    if spec.emptyFilter then
        -- (keys: only the keyring's empty slots count)
        list = {}
        for _, c in ipairs(containers) do
            if spec.emptyFilter(c) then list[#list + 1] = c
            else
                local copy = { bag = c.bag, size = 0, slots = {}, type = c.type, kind = c.kind, readonly = c.readonly }
                local extra = {}
                for slot = 1, c.size do if c.slots[slot] then extra[#extra + 1] = c.slots[slot] end end
                copy.size = #extra
                for i, it in ipairs(extra) do copy.slots[i] = it end
                copy.remapped = true
                list[#list + 1] = copy
            end
        end
    end
    local sections, stats = F.Build(list, opts)
    v.stats, v.sections = stats, sections
    -- claim the live bags this view shows
    for _, c in ipairs(containers) do
        if not c.readonly and not claimed[c.bag] then
            claimed[c.bag] = v
            local h = Holder(c.bag)
            if h:GetParent() ~= v.content then h:SetParent(v.content) end
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", v.content, "TOPLEFT", 0, 0)
            h:Show()
        end
    end
    local size = Clamp(B.Get("bags.slotsize"), 20, 64)
    v.slotSize = size
    local cols = Clamp(B.Get("bags.columns"), 1, 40)
    local availW
    if v.standalone then
        local most = 0
        for _, s in ipairs(sections) do most = most + #s.entries end
        if not v.main then cols = math.max(4, math.min(cols, most)) end
        availW = cols * (size + GAP) - GAP + 2 * PAD
    else
        availW = (v.areaW or 300) - SCROLLBAR
        local fit = math.floor((availW - 2 * PAD + GAP) / (size + GAP))
        cols = math.max(1, math.min(cols, fit))
    end
    local gridW = cols * (size + GAP) - GAP
    local x0 = math.floor((availW - gridW) / 2)
    local used, roUsed, rowsUsed = {}, 0, 0
    local db = D.DB()
    local y = PAD
    for _, s in ipairs(sections) do
        local collapsed = opts.sections and db.collapsed and db.collapsed[s.key]
        if opts.sections then
            rowsUsed = rowsUsed + 1
            local r = HeadingRow(v, rowsUsed)
            r.sUIteKey = s.key
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", v.content, "TOPLEFT", x0, -y)
            r:SetSize(gridW, HEAD_H)
            r.text:SetText((collapsed and "+ " or "") .. s.label)
            local n = 0
            for _, e in ipairs(s.entries) do n = n + (e.empty and 0 or 1) end
            r.count:SetText(s.key == "empty" and tostring(stats.free) or tostring(n))
            r:Show()
            y = y + HEAD_H + 3
        end
        if not collapsed then
            for idx, e in ipairs(s.entries) do
                local col = (idx - 1) % cols
                local row = math.floor((idx - 1) / cols)
                local b
                local it = e.item
                if not it.readonly and claimed[it.bag] == v then
                    b = RealButton(it.bag, it.slot)
                else
                    roUsed = roUsed + 1
                    b = ReadOnlyButton(v, roUsed)
                end
                used[b] = true
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", v.content, "TOPLEFT", x0 + col * (size + GAP), -(y + row * (size + GAP)))
                b:SetSize(size, size)
                b:Show()
                Paint(b, e, size)
            end
            y = y + math.ceil(#s.entries / cols) * (size + GAP) - GAP + SECTION_GAP
        end
    end
    if #sections == 0 then
        v.emptyText = v.emptyText or Text(v.content, 12, "")
        v.emptyText:ClearAllPoints()
        v.emptyText:SetPoint("TOP", v.content, "TOP", 0, -20)
        v.emptyText:SetWidth(math.max(100, availW - 20))
        local msg = "Nothing here."
        if B.query ~= "" then msg = "No items match \"" .. B.query .. "\"."
        elseif #containers == 0 then
            local loc = spec.id == "bank" or B.Get("bags.location") == "bank" or B.Get("bags.location") == "reagentbank"
            msg = loc and "Visit a bank once to see it here." or "Nothing saved for this character yet."
        end
        v.emptyText:SetText(msg)
        v.emptyText:Show()
        y = y + 60
    elseif v.emptyText then
        v.emptyText:Hide()
    end
    -- everything else of this view is hidden (virtual stack members, collapsed sections, old slots)
    for _, b in pairs(real) do
        if claimed[b.sUIteBag] == v and not used[b] then b:Hide() end
    end
    for i = roUsed + 1, #v.ro do v.ro[i]:Hide() end
    for i = rowsUsed + 1, #v.rows do v.rows[i]:Hide() end
    v.used = used
    local contentH = y + PAD
    v.content:SetSize(availW, contentH)
    -- window size (standalone) and scroll range
    local visibleH
    if v.standalone then
        local w = v.frame
        local winW = math.max(availW + SCROLLBAR + 2 * BORDER, v.main and 430 or 180)
        local headerH = TITLE_H + 2 + (v.main and (TOOLS_H + 4) or 0)
        local footH = v.main and (FOOT_H + 4) or 0
        local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
        local maxH = math.max(160, screenH * 0.7 - headerH - footH)
        visibleH = math.min(contentH, maxH)
        local winH = headerH + visibleH + footH + BORDER * 2
        w:SetSize(winW, winH)
        local inset = w.sUIteInset
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", w, "TOPLEFT", BORDER, -headerH)
        inset:SetSize(winW - 2 * BORDER, visibleH)
        local innerW = winW - 2 * BORDER
        if innerW > availW + SCROLLBAR then
            -- centre the grid in a wider window
            v.content:SetSize(innerW - SCROLLBAR, contentH)
            local shift = math.floor((innerW - SCROLLBAR - availW) / 2)
            if shift > 0 then
                for b in pairs(used) do
                    local p, rel, rp, bx, by = b:GetPoint(1)
                    if p then b:ClearAllPoints(); b:SetPoint(p, rel, rp, (bx or 0) + shift, by) end
                end
                for i = 1, rowsUsed do
                    local r = v.rows[i]
                    local p, rel, rp, bx, by = r:GetPoint(1)
                    if p then r:ClearAllPoints(); r:SetPoint(p, rel, rp, (bx or 0) + shift, by) end
                end
            end
        end
        local charKey2 = CurrentCharKey()
        local who = ""
        if charKey2 ~= D.CharKey() then
            local ch = D.CharData(charKey2)
            who = (ch and ch.name or charKey2) .. " - "
        end
        w.sUIteTitle:SetText(who .. (spec.title or "Bags"))
        w.sUIteFree:SetText(stats.free .. "/" .. stats.total)
        if v.main and w.sUIteTools then
            w.sUIteTools:ClearAllPoints()
            w.sUIteTools:SetPoint("TOPLEFT", w, "TOPLEFT", BORDER + 2, -(TITLE_H + 4))
            w.sUIteTools:SetSize(winW - 2 * BORDER - 4, TOOLS_H)
            LayoutTools(v, winW - 2 * BORDER - 4, TOOLS_H)
            local foot = w.sUIteFoot
            foot:ClearAllPoints()
            foot:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", BORDER + 2, BORDER)
            foot:SetSize(winW - 2 * BORDER - 4, FOOT_H)
            local fw = winW - 2 * BORDER - 4
            local nb = #BarBags(v.bagbar)
            local barW = math.min(math.floor(fw * 0.45), nb * (FOOT_H + 3))
            v.footBag:SetSize(barW, FOOT_H)
            v.bagbar.w, v.bagbar.h = barW, FOOT_H
            v.money:ClearAllPoints()
            v.money:SetPoint("TOPRIGHT", foot, "TOPRIGHT", 0, 0)
            v.money:SetSize(math.floor(fw * 0.3), FOOT_H)
            v.currency:ClearAllPoints()
            v.currency:SetPoint("TOPLEFT", foot, "TOPLEFT", barW + 8, 0)
            v.currency:SetSize(math.max(20, fw - barW - 8 - math.floor(fw * 0.3) - 4), FOOT_H)
        end
    else
        visibleH = v.areaH or 300
        if v.toolsHost then LayoutTools(v, v.toolsW or v.areaW or 300, v.toolsH or TOOLS_H) end
    end
    v.visibleH = visibleH
    v.scrollMax = math.max(0, contentH - visibleH)
    if v.track then
        if v.scrollMax > 0 then v.track:Show() else v.track:Hide() end
    end
    if v.SetScroll then v.SetScroll(v.scrollValue or 0) end
    if v.bagbar then B.LayoutBagBar(v.bagbar) end
    B.UpdateMoney(v)
    B.UpdateCurrency(v)
end

function B.LayoutAll()
    if B.protectedButtons and InCombatLockdown() then
        B.pendingLayout = true
        return
    end
    B.pendingLayout = false
    if B.viewsDirty then B.RebuildViews() end
    for k in pairs(claimed) do claimed[k] = nil end
    for _, v in ipairs(B.views) do
        local ok, err = pcall(B.LayoutView, v)
        if not ok then S.Warn("bagslayout", "Bags: could not lay out a window: " .. tostring(err)) end
    end
    for bag, h in pairs(holders) do
        if not claimed[bag] and h:GetParent() ~= hiddenFrame then h:SetParent(hiddenFrame) end
    end
    -- extra windows sit to the left of the main one, in a row
    local prev = B.views[1] and B.views[1].frame
    for i = 2, #B.views do
        local w = B.views[i].frame
        if not w.sUIteMoved then
            w:ClearAllPoints()
            w:SetPoint("BOTTOMRIGHT", prev, "BOTTOMLEFT", -8, 0)
        end
        prev = w
    end
end

function B.FilterBag(v, bag)
    if not v then return end
    if v.bagFilter == bag then v.bagFilter = nil else v.bagFilter = bag end
    B.LayoutAll()
end

function B.UpdateMoney(only)
    for _, v in ipairs(B.views) do
        if v.money and (not only or only == v) then
            local ch = D.CharData(CurrentCharKey())
            local m = ch and ch.money or 0
            if CurrentCharKey() == D.CharKey() and GetMoney then m = tonumber(GetMoney()) or m end
            v.money.text:SetText(D.MoneyString(m))
        end
    end
end

function B.UpdateCurrency(only)
    for _, v in ipairs(B.views) do
        if v.currency and (not only or only == v) then
            local parts = {}
            if CurrentCharKey() == D.CharKey() then
                for _, c in ipairs(D.Currencies()) do
                    parts[#parts + 1] = (c.icon and ("|T" .. tostring(c.icon) .. ":0:0:0:0|t ") or "") .. Short(c.count)
                end
            end
            v.currency.text:SetText(table.concat(parts, "  "))
        end
    end
end

---------------------------------------------------------------------------
-- Refresh, open / close
---------------------------------------------------------------------------
function B.IsOn()
    if D.DB().off then return false end
    if not S.built then return false end
    for _, l in ipairs(S.layouts or {}) do
        if S.IsActive(l) then return true end
    end
    return false
end

function B.Scan()
    B.live = D.ScanAll(B.bankOpen)
    return B.live
end

D.moverSource = function()
    local out = {}
    local list = D.InventoryBags()
    local rb = D.ReagentBag()
    if rb then list[#list + 1] = rb end
    list[#list + 1] = D.KEYRING
    if B.bankOpen then
        for _, b in ipairs(D.BankBags()) do list[#list + 1] = b end
        list[#list + 1] = D.REAGENTBANK
    end
    for _, bag in ipairs(list) do
        local c = D.ScanContainer(bag)
        if c then out[bag] = c end
    end
    return out
end

function B.Refresh()
    if not B.IsOn() then return end
    B.Scan()
    B.setIDs = D.SetItemIDs()
    if B.isOpen then B.LayoutAll() end
    B.UpdateBagBars()
    if not D.MoverRunning() then
        for k in pairs(D.failed) do D.failed[k] = nil end
        if not InCombatLockdown() then D.KickMover({ autofill = B.Get("bags.autofill") and true or false }) end
    end
end

local scheduled = false
function B.ScheduleRefresh(delay)
    if scheduled then return end
    scheduled = true
    S.After(delay or 0.05, function()
        scheduled = false
        B.Refresh()
    end)
end

local layoutScheduled = false
function B.ScheduleLayout(delay)
    if layoutScheduled then return end
    layoutScheduled = true
    S.After(delay or 0, function()
        layoutScheduled = false
        if B.viewsDirty and B.isOpen then
            B.RebuildViews()
            for _, v in ipairs(B.views) do ShowFrame(v) end
        end
        if B.isOpen then B.LayoutAll() end
        B.UpdateBagBars()
    end)
end

local glowDriver = CreateFrame("Frame")
glowDriver:Hide()
local glowT = 0
glowDriver:SetScript("OnUpdate", function(self, elapsed)
    if not self:IsShown() then return end
    glowT = glowT + (elapsed or 0)
    local a = 0.55 + 0.45 * math.sin(glowT * 3)
    for b in pairs(glowing) do
        if b.sUIteGlow and b:IsVisible() then b.sUIteGlow:SetAlpha(a); b.sUIteGlowFill:SetAlpha(a) end
    end
end)

function B.Open()
    if not B.IsOn() then return false end
    B.EnsureInit()
    if B.viewsDirty or #B.views == 0 or B.CurrentHost() ~= B.lastHost then B.RebuildViews() end
    B.isOpen = true
    B.Scan()
    B.setIDs = D.SetItemIDs()
    B.LayoutAll()
    for _, v in ipairs(B.views) do ShowFrame(v) end
    glowDriver:Show()
    B.UpdateBagBars()
    return true
end

function B.Close(fromBlizzard)
    local was = B.isOpen
    B.isOpen = false
    B.closingNow = true
    for _, v in ipairs(B.views) do
        if v.frame:IsShown() then HideFrame(v) end
        if v.searchBox and v.searchBox.ClearFocus then pcall(v.searchBox.ClearFocus, v.searchBox) end
    end
    B.closingNow = false
    Menu.CloseAll()
    glowDriver:Hide()
    if was then
        D.AcknowledgeNew(B.live)
        if not fromBlizzard and CloseAllBags then
            B.syncing = true
            pcall(CloseAllBags)
            B.syncing = false
        end
    end
    B.UpdateBagBars()
end

function B.Toggle()
    if B.isOpen then B.Close() else B.Open() end
end

-- Blizzard's bag functions call each other (ToggleAllBags opens bags one by one...):
-- collect what was asked during this frame and act once.
local intents = {}
local intentScheduled = false
local function Resolve()
    intentScheduled = false
    local i = intents
    intents = {}
    if not B.IsOn() then return end
    if i.toggle then B.Toggle()
    elseif i.open then if not B.isOpen then B.Open() end
    elseif i.close then if B.isOpen then B.Close(true) end end
end
function B.Request(what)
    if B.syncing or not B.IsOn() then return end
    intents[what] = true
    if not intentScheduled then
        intentScheduled = true
        S.After(0, Resolve)
    end
end

---------------------------------------------------------------------------
-- Blizzard's bag frames: hidden (function kept) while the one-bag is on
---------------------------------------------------------------------------
local blizzParent = CreateFrame("Frame")
blizzParent:Hide()
local blizzHomes = {}
B.blizzHomes = blizzHomes

local function BlizzardBagFrames()
    local list = { "ContainerFrameCombinedBags" }
    for i = 1, (tonumber(_G.NUM_CONTAINER_FRAMES) or 13) do list[#list + 1] = "ContainerFrame" .. i end
    return list
end

local bagsWatched = setmetatable({}, { __mode = "k" })
local function HideBlizzardBags()
    for _, name in ipairs(BlizzardBagFrames()) do
        local fr = _G[name]
        if type(fr) == "table" and fr.SetParent and fr.GetParent and not blizzHomes[name] then
            if not (InCombatLockdown() and fr.IsProtected and fr:IsProtected()) then
                blizzHomes[name] = fr:GetParent() or UIParent
                pcall(fr.SetParent, fr, blizzParent)
                if hooksecurefunc and not bagsWatched[fr] then
                    bagsWatched[fr] = true   -- (side table: no keys written into Blizzard frames)
                    hooksecurefunc(fr, "SetParent", function(self, p)
                        if blizzHomes[name] and p ~= blizzParent and not InCombatLockdown() then
                            self:SetParent(blizzParent)
                        end
                    end)
                end
            end
        end
    end
end

local function RestoreBlizzardBags()
    for name, parent in pairs(blizzHomes) do
        blizzHomes[name] = nil
        local fr = _G[name]
        if fr and not (InCombatLockdown() and fr.IsProtected and fr:IsProtected()) then pcall(fr.SetParent, fr, parent) end
    end
end

-- The bank window stays (tabs, buying bag slots); its item slots are shown by the one-bag.
local bankHidden = {}
local function BankItemButtons()
    local list = {}
    for i = 1, (tonumber(_G.NUM_BANKGENERIC_SLOTS) or 28) do
        local b = _G["BankFrameItem" .. i]
        if type(b) == "table" then list[#list + 1] = b end
    end
    return list
end
local function HideBankItems()
    for _, b in ipairs(BankItemButtons()) do
        if not bankHidden[b] then
            bankHidden[b] = true
            pcall(b.SetAlpha, b, 0)
            pcall(b.EnableMouse, b, false)
        end
    end
end
local function RestoreBankItems()
    for b in pairs(bankHidden) do
        bankHidden[b] = nil
        pcall(b.SetAlpha, b, 1)
        pcall(b.EnableMouse, b, true)
    end
end

local hooked = false
local function HookBlizzard()
    if hooked or not hooksecurefunc then return end
    hooked = true
    local function hook(name, what)
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function() B.Request(what) end)
        end
    end
    hook("ToggleAllBags", "toggle")
    hook("ToggleBackpack", "toggle")
    hook("ToggleBag", "toggle")
    hook("OpenAllBags", "open")
    hook("OpenBackpack", "open")
    hook("OpenBag", "open")
    hook("CloseAllBags", "close")
    hook("CloseBackpack", "close")
end

local initDone = false
function B.EnsureInit()
    if initDone then return end
    initDone = true
    DefineAll()
    HookBlizzard()
end

-- Designs were turned on/off (or the Bag Window parent): where to draw, on or off.
function B.OnDesignsChanged()
    B.EnsureInit()
    if B.IsOn() then
        HideBlizzardBags()
        if B.bankOpen then HideBankItems() end
    else
        if B.isOpen then B.Close(true) end
        RestoreBlizzardBags()
        RestoreBankItems()
        return
    end
    B.Restyle()
    if B.CurrentHost() ~= B.lastHost then
        B.viewsDirty = true
        if B.isOpen then
            B.RebuildViews()
            B.LayoutAll()
            for _, v in ipairs(B.views) do ShowFrame(v) end
        end
    end
    B.ScheduleRefresh(0.1)
end

---------------------------------------------------------------------------
-- Layers (called by Render.Layer for kinds bagitems, bagsearch, bagmoney,
-- bagcurrency, bagbar, bagtools and the page's bag bar `bags`)
---------------------------------------------------------------------------
B.LAYER_KINDS = { bagitems = true, bagsearch = true, bagmoney = true, bagcurrency = true, bagbar = true, bagtools = true,
    bags = true }

function B.BuildPageBagBar(lf, l)
    local bar = { host = lf, w = l.w or lf:GetWidth() or 100, h = l.h or lf:GetHeight() or 30, buttons = {}, mode = "page" }
    pageBars[#pageBars + 1] = bar
    lf.sUIteBagBar = bar
    lf.sUIteActivate = function(on)
        bar.active = on
        if on and B.IsOn() and S.Render and S.Render.HideBlizzard then
            pcall(S.Render.HideBlizzard, B.BLIZZ_BAG_BUTTONS)
        end
        if on then B.LayoutBagBar(bar) end
    end
    B.LayoutBagBar(bar)
    return bar
end

function B.BuildLayer(lf, layout, l, preview, kind)
    if S.Render and S.Render.MakeVector then
        local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
        if back then back:SetAllPoints(lf) end
    end
    if preview then return end
    if kind == "bags" then return B.BuildPageBagBar(lf, l) end
    local f = lf:GetParent()
    if not f or type(f.sUIteDef) ~= "table" then return end
    if type(f.sUIteDef.skin) == "table" then return end   -- a window skin can't hold the one-bag
    local h = hostsByFrame[f]
    if not h then
        h = { frame = f, layout = layout, def = f.sUIteDef, key = f.sUIteKey, layers = {} }
        hostsByFrame[f] = h
        hosts[#hosts + 1] = h
    end
    h.layers[kind] = { lf = lf, l = l }
    lf.sUIteBagLayer = kind
end

---------------------------------------------------------------------------
-- Opening the Bag Window parent goes through the one-bag (also in combat), and the
-- one-bag follows designs being turned on and off.
---------------------------------------------------------------------------
if type(S.SetOpened) == "function" then
    local origSetOpened = S.SetOpened
    S.SetOpened = function(key, on)
        if B.HostByKey(key) and B.IsOn() then
            if on then B.Open() else B.Close() end
            return true
        end
        return origSetOpened(key, on)
    end
end
if type(S.ApplyActive) == "function" and hooksecurefunc then
    hooksecurefunc(S, "ApplyActive", function() pcall(B.OnDesignsChanged) end)
end

-- /suite bags [on|off]
if SlashCmdList and type(SlashCmdList.SUITE) == "function" then
    local origSlash = SlashCmdList.SUITE
    SlashCmdList.SUITE = function(msg)
        local cmd, rest = tostring(msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
        if cmd == "bags" or cmd == "bag" then
            if rest == "off" then
                D.DB().off = true
                B.OnDesignsChanged()
                S.Print("sUIte bags are off: the game's own bags are back. /suite bags on turns them on again.")
            elseif rest == "on" then
                D.DB().off = nil
                B.OnDesignsChanged()
                S.Print("sUIte bags are on.")
            elseif B.IsOn() then
                B.Toggle()
            else
                S.Print("sUIte bags are off (/suite bags on), or no design is in use.")
            end
            return
        end
        return origSlash(msg)
    end
end

-- text source {bags.money}
function B.MoneyText()
    if not GetMoney then return "" end
    return D.MoneyString(GetMoney())
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE", "BAG_UPDATE_DELAYED",
    "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE", "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED", "MERCHANT_SHOW", "MERCHANT_CLOSED",
    "GET_ITEM_INFO_RECEIVED", "BAG_NEW_ITEMS_UPDATED", "BAG_CONTAINER_UPDATE", "PLAYER_EQUIPMENT_CHANGED",
    "EQUIPMENT_SETS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "BAG_SLOT_FLAGS_UPDATED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
B.eventFrame = ev

local hasDelayed = false
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_LOADED" then
        if a1 == ADDON_NAME then D.DB() end
        return
    end
    if event == "PLAYER_LOGIN" then
        DefineAll()
        S.After(0, function()
            B.EnsureInit()
            B.OnDesignsChanged()
            if B.IsOn() then B.Refresh() end
        end)
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        if B.IsOn() then B.ScheduleRefresh(1) end
        return
    end
    if not B.IsOn() then return end
    if event == "BAG_UPDATE_DELAYED" then
        hasDelayed = true
        B.Refresh()
    elseif event == "BAG_UPDATE" or event == "BAG_CONTAINER_UPDATE" or event == "BAG_NEW_ITEMS_UPDATED"
        or event == "PLAYER_EQUIPMENT_CHANGED" or event == "EQUIPMENT_SETS_CHANGED" or event == "BAG_SLOT_FLAGS_UPDATED" then
        B.ScheduleRefresh(hasDelayed and 0.3 or 0.05)
    elseif event == "ITEM_LOCK_CHANGED" then
        local bag, slot = a1, a2
        if bag and slot then
            local b = real[bag .. ":" .. slot]
            local info = D.SlotInfo(bag, slot)
            local c = B.live and B.live[bag]
            if c and c.slots[slot] and info then c.slots[slot].locked = info.locked end
            if b and b:IsShown() and b.sUIteIcon and b.sUIteIcon.SetDesaturated then
                pcall(b.sUIteIcon.SetDesaturated, b.sUIteIcon, info and info.locked or false)
            end
        end
        B.UpdateBagBars()
    elseif event == "BAG_UPDATE_COOLDOWN" then
        for _, v in ipairs(B.views) do
            for b in pairs(v.used or {}) do
                local e = b.sUIteEntry
                if e and not e.empty and b.sUIteCD and not b.sUIteReadOnly and not e.item.readonly then
                    local start, dur, enable = D.Cooldown(e.item.bag, e.item.slot)
                    if CooldownFrame_Set then pcall(CooldownFrame_Set, b.sUIteCD, start, dur, enable)
                    elseif b.sUIteCD.SetCooldown then pcall(b.sUIteCD.SetCooldown, b.sUIteCD, start, dur) end
                end
            end
        end
    elseif event == "PLAYER_MONEY" then
        D.SaveMoney()
        B.UpdateMoney()
    elseif event == "CURRENCY_DISPLAY_UPDATE" then
        B.UpdateCurrency()
    elseif event == "BANKFRAME_OPENED" then
        B.bankOpen = true
        B.viewsDirty = true
        HideBankItems()
        B.Scan()
        if B.isOpen then
            B.RebuildViews()
            B.LayoutAll()
            for _, v in ipairs(B.views) do ShowFrame(v) end
        else
            B.Open()
        end
    elseif event == "BANKFRAME_CLOSED" then
        B.bankOpen = false
        B.viewsDirty = true
        B.Scan()
        if B.isOpen then
            B.RebuildViews()
            B.LayoutAll()
        end
    elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERREAGENTBANKSLOTS_CHANGED" then
        if B.bankOpen then B.ScheduleRefresh(0.1) end
    elseif event == "MERCHANT_SHOW" then
        B.merchantOpen = true
        B.ScheduleLayout()
    elseif event == "MERCHANT_CLOSED" then
        B.merchantOpen = false
        B.ScheduleLayout()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if D.waiting then
            D.waiting = false
            B.ScheduleRefresh(0.3)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        D.StopMover()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if B.pendingLayout and B.isOpen then B.LayoutAll() end
        D.KickMover({ autofill = B.Get("bags.autofill") and true or false })
    end
end)
