-- sUIte: the settings window (/suite settings).
--
-- A design may contain a "Settings Window" parent. Its pictures are drawn as
-- usual; on top of them this file adds a close button and a list of rows:
--   * one row per linked parent (settings.links): show/hide and size. A linked parent
--     drawn outside the page ("hidden until opened") gets an Open box instead: it
--     opens centred on the screen and is closed again at the next login.
--   * one row per section (settings.sections): show/hide and size of every frame
--     in that section (Player Frame, Minimap, Action Bars...). Sections sUIte
--     can't control yet say "coming soon".
-- Without such a parent, /suite settings opens a plain window listing every
-- frame on screen (and the frames outside the page, to open them). Changes are
-- saved per character (sUIteDB) and can't be made in combat.

local S = sUIte
local T = {}
S.Settings = T

local panels = {}        -- every row list made (to refresh them)
local fallback

local CATEGORY = {
    ["unit.frames"] = "Unit Frames", maps = "Maps", general = "General", bars = "Bars", widgets = "Widgets",
    chat = "Chat", quests = "Quests", combat = "Combat", social = "Social", windows = "Windows",
}

local function TitleCase(s)
    return (s:gsub("%.", " "):gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end))
end

function T.SectionLabel(id)
    local rest = tostring(id):gsub("^settings%.", "")
    for prefix, label in pairs(CATEGORY) do
        if rest:sub(1, #prefix + 1) == prefix .. "." then
            return label .. ": " .. TitleCase(rest:sub(#prefix + 2))
        end
    end
    return TitleCase(rest)
end

-- Is any frame on screen (or hidden by this setting) in this section?
local function SectionUsed(id)
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            for _, f in ipairs(layout.frames or {}) do
                for _, sec in ipairs(f.sUIteSections or {}) do
                    if sec == id then return true end
                end
            end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Changing a setting
---------------------------------------------------------------------------
local function Change(fn)
    if InCombatLockdown() then
        S.Print("Settings can't be changed in combat.")
        return
    end
    fn()
    S.ApplyActive(true)
end

local function GetHidden(e)
    if e.kind == "parent" and e.offscreen then return not S.IsOpened(e.key) end
    if e.kind == "parent" then return S.IsParentOff(e.key, e.def or S.DefByKey(e.key)) end
    if e.kind == "section" then return sUIteDB.sectionHidden[e.key] == true end
    return false
end

local function GetScale(e)
    if e.kind == "parent" then return tonumber(sUIteDB.parentScale[e.key]) or 1 end
    if e.kind == "section" then return tonumber(sUIteDB.sectionScale[e.key]) or 1 end
    if e.kind == "global" then return tonumber(sUIteDB.globalScale) or 1 end
    return 1
end

local function SetHidden(e, hide)
    if e.kind == "parent" and e.offscreen then
        S.SetOpened(e.key, not hide)
        return
    end
    Change(function()
        if e.kind == "parent" then
            S.SetParentShown(e.key, e.def or S.DefByKey(e.key), not hide)
        else
            sUIteDB.sectionHidden[e.key] = hide or nil
        end
    end)
end

local function StepScale(e, step)
    Change(function()
        local v = math.floor((GetScale(e) + step) * 10 + 0.5) / 10
        if v < 0.5 then v = 0.5 elseif v > 2 then v = 2 end
        if v == 1 then v = nil end
        if e.kind == "parent" then sUIteDB.parentScale[e.key] = v
        elseif e.kind == "section" then sUIteDB.sectionScale[e.key] = v
        elseif e.kind == "global" then
            sUIteDB.globalScale = v
            S.UpdateRootScale()
        end
    end)
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local function Button(parent, text, w, h)
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if not ok or not b then
        b = CreateFrame("Button", nil, parent)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.2, 0.24, 0.28, 0.95)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER")
        b:SetFontString(fs)
    end
    b:SetSize(w, h)
    b:SetText(text)
    return b
end

local function Check(parent)
    local ok, c = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
    if not ok or not c then
        c = CreateFrame("CheckButton", nil, parent)
        local bg = c:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.15, 0.18, 0.21, 1)
        local tick = c:CreateTexture(nil, "ARTWORK")
        tick:SetPoint("TOPLEFT", 4, -4)
        tick:SetPoint("BOTTOMRIGHT", -4, 4)
        tick:SetColorTexture(0.21, 0.65, 0.67, 1)
        c:SetCheckedTexture(tick)
    end
    c:SetSize(22, 22)
    return c
end

local ROW_H = 28

-- Fills the box (x, y, w, h inside host) with rows for `entries`, in a scrolling list.
local function BuildPanel(host, x, y, w, h, entries)
    local scroll = CreateFrame("ScrollFrame", nil, host)
    scroll:SetPoint("TOPLEFT", host, "TOPLEFT", x, -y)
    scroll:SetSize(w, h)
    scroll:SetFrameLevel(host:GetFrameLevel() + 30)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(w, math.max(h, #entries * ROW_H + 8))
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, content:GetHeight() - self:GetHeight())
        local v = math.min(max, math.max(0, self:GetVerticalScroll() - delta * ROW_H * 2))
        self:SetVerticalScroll(v)
    end)
    local panel = { rows = {} }
    for i, e in ipairs(entries) do
        local row = CreateFrame("Frame", nil, content)
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        row:SetSize(w - 8, ROW_H - 2)
        if e.kind == "heading" then
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("LEFT", 2, -2)
            fs:SetText(e.label)
        else
            local label = row:CreateFontString(nil, "OVERLAY", e.kind == "soon" and "GameFontDisable" or "GameFontHighlight")
            label:SetPoint("LEFT", 6, 0)
            label:SetPoint("RIGHT", row, "RIGHT", -150, 0)
            label:SetJustifyH("LEFT")
            label:SetText(e.label)
            if e.kind == "soon" then
                local soon = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                soon:SetPoint("RIGHT", -8, 0)
                soon:SetText("coming soon")
            else
                local plus = Button(row, "+", 24, 22)
                plus:SetPoint("RIGHT", -2, 0)
                local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                value:SetPoint("RIGHT", plus, "LEFT", -4, 0)
                value:SetWidth(40)
                local minus = Button(row, "-", 24, 22)
                minus:SetPoint("RIGHT", value, "LEFT", -4, 0)
                plus:SetScript("OnClick", function() StepScale(e, 0.1) end)
                minus:SetScript("OnClick", function() StepScale(e, -0.1) end)
                local r = { e = e, value = value }
                if e.kind ~= "global" then
                    local show = Check(row)
                    show:SetPoint("RIGHT", minus, "LEFT", -10, 0)
                    show:SetScript("OnClick", function(self) SetHidden(e, not self:GetChecked()) end)
                    local sl = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    sl:SetPoint("RIGHT", show, "LEFT", -2, 0)
                    sl:SetText(e.offscreen and "Open" or "Show")
                    r.show = show
                end
                table.insert(panel.rows, r)
            end
        end
    end
    function panel.Refresh()
        for _, r in ipairs(panel.rows) do
            r.value:SetText(string.format("%d%%", GetScale(r.e) * 100 + 0.5))
            if r.show then r.show:SetChecked(not GetHidden(r.e)) end
        end
    end
    panel.Refresh()
    panels[#panels + 1] = panel
    return panel
end

function T.Refresh()
    for _, p in ipairs(panels) do pcall(p.Refresh) end
end

---------------------------------------------------------------------------
-- A design's Settings Window parent. f = its frame, p = its table.
---------------------------------------------------------------------------
local function FindLayer(p, word)
    for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
        local n = tostring(l.name or l.id or ""):lower()
        if n:find(word, 1, true) then return l end
    end
    return nil
end

function T.Attach(f, layout, p)
    local cfg = type(p.settings) == "table" and p.settings or {}
    local entries = {}
    local byId = {}
    for _, other in ipairs(layout.parents or {}) do
        if other.id ~= nil then byId[tostring(other.id)] = other end
    end
    local links = type(cfg.links) == "table" and cfg.links or {}
    local linked = {}
    if #links > 0 then
        entries[#entries + 1] = { kind = "heading", label = "Frames" }
        for _, id in ipairs(links) do
            local other = byId[tostring(id)]
            if other and other ~= p then
                local skin = type(other.skin) == "table"
                entries[#entries + 1] = { kind = "parent", label = tostring(other.name or id) .. (skin and "  |cff8b9aa6(skin)|r" or ""),
                    key = layout.key .. "/" .. tostring(other.id), offscreen = other.offscreen == true and not skin, def = other }
                linked[other] = true
            end
        end
    end
    -- parents turned off in the designer, and window skins, can always be turned on and off here
    local extra = { off = {}, skins = {} }
    for _, other in ipairs(layout.parents or {}) do
        if other ~= p and not linked[other] and not other.settings then
            local e = { kind = "parent", label = tostring(other.name or other.id), key = layout.key .. "/" .. tostring(other.id or other.name),
                def = other }
            if type(other.skin) == "table" then
                e.label = e.label .. "  |cff8b9aa6(skin)|r"
                table.insert(extra.skins, e)
            elseif other.disabled then
                e.offscreen = other.offscreen == true
                table.insert(extra.off, e)
            end
        end
    end
    if #extra.off > 0 then
        entries[#entries + 1] = { kind = "heading", label = "Turned off in the design" }
        for _, e in ipairs(extra.off) do entries[#entries + 1] = e end
    end
    if #extra.skins > 0 then
        entries[#entries + 1] = { kind = "heading", label = "Window skins" }
        for _, e in ipairs(extra.skins) do entries[#entries + 1] = e end
    end
    local sections = type(cfg.sections) == "table" and cfg.sections or {}
    if #sections > 0 then
        entries[#entries + 1] = { kind = "heading", label = "Sections" }
        for _, id in ipairs(sections) do
            entries[#entries + 1] = { kind = "section-pending", label = T.SectionLabel(id), key = id }
        end
    end
    entries[#entries + 1] = { kind = "heading", label = "Everything" }
    entries[#entries + 1] = { kind = "global", label = "Size of the whole UI", key = "global" }

    -- Sections are checked when the window opens (frames may not be built yet).
    f.sUIteSettingsEntries = entries

    local area = FindLayer(p, "content")
    local x, y, w, h
    if area then
        x, y, w, h = area.x or 0, area.y or 0, area.w or (p.w or 300), area.h or (p.h or 300)
    else
        x, y, w, h = 12, 44, (p.w or 400) - 24, (p.h or 400) - 56
    end
    f.sUIteSettingsArea = { x, y, w, h }

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText(tostring(p.name or "Settings"))
    local tl = FindLayer(p, "title")
    if tl then
        title:ClearAllPoints()
        title:SetPoint("LEFT", f, "TOPLEFT", (tl.x or 0) + 12, -((tl.y or 0) + (tl.h or 30) / 2))
    end

    -- Close: a real button over the designed close button, or the standard one.
    local cl = FindLayer(p, "close")
    local close
    if cl then
        close = CreateFrame("Button", nil, f)
        close:SetPoint("TOPLEFT", f, "TOPLEFT", cl.x or 0, -(cl.y or 0))
        close:SetSize(cl.w or 24, cl.h or 24)
        local hl = close:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
    else
        local ok, b = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
        close = ok and b or Button(f, "X", 24, 24)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    end
    close:SetFrameLevel(f:GetFrameLevel() + 40)
    close:SetScript("OnClick", function() f:Hide() end)

    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() if not InCombatLockdown() then f:StartMoving() end end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
end

local function EnsurePanel(f)
    if f.sUItePanel then return end
    local list = {}
    for _, e in ipairs(f.sUIteSettingsEntries or {}) do
        if e.kind == "section-pending" then
            list[#list + 1] = { kind = SectionUsed(e.key) and "section" or "soon", label = e.label, key = e.key }
        else
            list[#list + 1] = e
        end
    end
    local a = f.sUIteSettingsArea
    f.sUItePanel = BuildPanel(f, a[1], a[2], a[3], a[4], list)
end

---------------------------------------------------------------------------
-- The plain window, used when no design in use has a Settings Window.
---------------------------------------------------------------------------
local function BuildFallback()
    local f = CreateFrame("Frame", "sUIteSettingsWindow", UIParent)
    f:SetSize(460, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.08, 0.1, 0.94)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("sUIte settings")
    local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
    if not ok then close = Button(f, "X", 24, 24) end
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() f:Hide() end)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "sUIteSettingsWindow") end
    f:Hide()
    return f
end

local function ShowFallback()
    fallback = fallback or BuildFallback()
    if fallback.panel then
        -- rebuild the list: the frames on screen may have changed
        for i, p in ipairs(panels) do if p == fallback.panel then table.remove(panels, i) break end end
        fallback.panelHost:Hide()
    end
    local host = CreateFrame("Frame", nil, fallback)
    host:SetAllPoints()
    local entries = { { kind = "heading", label = "Frames on screen" } }
    local seen = {}
    for _, f in ipairs(S.parents) do
        if not seen[f.sUIteKey] then
            seen[f.sUIteKey] = true
            entries[#entries + 1] = { kind = "parent", label = tostring(f.sUIteDef.name or f.sUIteDef.id)
                .. "  |cff8b9aa6(" .. tostring(f.sUIteLayout and f.sUIteLayout.name or "") .. ")|r", key = f.sUIteKey,
                offscreen = f.sUIteDef.offscreen == true }
        end
    end
    -- frames outside the page (hidden until opened), so they can be opened from here
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            for _, f in ipairs(layout.frames or {}) do
                local def = f.sUIteDef
                if def.offscreen and not f.sUIteSettings and not def.sUIteSuppressed and not seen[f.sUIteKey] then
                    seen[f.sUIteKey] = true
                    entries[#entries + 1] = { kind = "parent", offscreen = true, label = tostring(def.name or def.id)
                        .. "  |cff8b9aa6(" .. tostring(layout.name or "") .. ")|r", key = f.sUIteKey }
                end
            end
        end
    end
    -- parents turned off in the designer (Show unticked) and window skins
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            for _, f in ipairs(layout.frames or {}) do
                local def = f.sUIteDef
                if not seen[f.sUIteKey] and not f.sUIteSettings and not def.sUIteSuppressed and (def.disabled or f.sUIteSkin) then
                    seen[f.sUIteKey] = true
                    entries[#entries + 1] = { kind = "parent", def = def, offscreen = def.offscreen == true and not f.sUIteSkin,
                        label = tostring(def.name or def.id) .. (f.sUIteSkin and "  |cff8b9aa6(skin)|r" or "")
                            .. "  |cff8b9aa6(" .. tostring(layout.name or "") .. ")|r", key = f.sUIteKey }
                end
            end
        end
    end
    -- hidden frames are not in S.parents; list them too so they can be shown again
    for key in pairs(sUIteDB.parentHidden) do
        if not seen[key] then
            seen[key] = true
            entries[#entries + 1] = { kind = "parent", label = tostring(key), key = key }
        end
    end
    entries[#entries + 1] = { kind = "heading", label = "Everything" }
    entries[#entries + 1] = { kind = "global", label = "Size of the whole UI", key = "global" }
    fallback.panel = BuildPanel(host, 12, 44, 436, 364, entries)
    fallback.panelHost = host
    fallback:Show()
end

---------------------------------------------------------------------------
-- /suite settings
---------------------------------------------------------------------------
function T.Toggle()
    local window
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            for _, f in ipairs(layout.frames or {}) do
                if f.sUIteSettings and not f.sUIteDef.sUIteSuppressed then window = window or f end
            end
        end
    end
    if window then
        if window:IsShown() then
            window:Hide()
            return
        end
        if InCombatLockdown() then
            S.Print("The settings window can't open in combat.")
            return
        end
        EnsurePanel(window)
        window.sUItePanel.Refresh()
        S.Render.Position(window)
        window:Show()
        return
    end
    if fallback and fallback:IsShown() then
        fallback:Hide()
        return
    end
    ShowFallback()
end
