-- sUIte: the settings window (/suite settings and the minimap gear).
--
-- A design may contain a "Settings Window" parent.
--   * With control layers (designer props control.*, see Controls.lua) the DESIGNED controls are
--     the settings: toggles, sliders, dropdowns, tabs, the frames list... Nothing is drawn over it.
--   * Without control layers (older exports) its pictures are drawn as usual and this file adds,
--     over them, a list of rows: one per linked parent (settings.links: show/hide and size; a
--     parent drawn outside the page gets an Open box), one per section (settings.sections),
--     and one per setting of S.Config.
-- Without such a parent, /suite settings opens a plain window listing every frame on screen
-- (and those outside the page, to open them) and every setting of S.Config.
-- Everything here is drawn with the design's style kit (S.Style) or a neutral flat look: no
-- Blizzard templates or art. Changes are saved per character and can't be made in combat.

local S = sUIte
local T = {}
S.Settings = T

local panels = {}        -- every row list made (to refresh them)
local fallback

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"

local CATEGORY = {
    ["unit.frames"] = "Unit Frames", maps = "Maps", general = "General", bars = "Bars", widgets = "Widgets",
    chat = "Chat", quests = "Quests", combat = "Combat", social = "Social", windows = "Windows",
}

-- Headings of the setting sections (S.Config definitions' `section`, else the key's first word).
local SECTION_TITLES = {
    general = "General", actionbars = "Action Bars", raid = "Raid Frames", names = "Names", unitframes = "Unit Frames",
    castbar = "Cast Bars", xp = "XP Bar", threat = "Threat", meter = "Meter", chat = "Chat", quest = "Quest Tracker",
    micromenu = "Micro Menu", bags = "Bags", buffs = "Buffs & Debuffs",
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

local function GlobalScale()
    if S.GlobalScale then return S.GlobalScale() end
    return tonumber(sUIteDB.globalScale) or 1
end

-- Entries: { kind = "parent"|"section"|"global", key, def, offscreen }
function T.GetHidden(e)
    if e.kind == "parent" and e.offscreen then return not S.IsOpened(e.key) end
    if e.kind == "parent" then return S.IsParentOff(e.key, e.def or S.DefByKey(e.key)) end
    if e.kind == "section" then return sUIteDB.sectionHidden[e.key] == true end
    return false
end

function T.GetScale(e)
    if e.kind == "parent" then return tonumber(sUIteDB.parentScale[e.key]) or 1 end
    if e.kind == "section" then return tonumber(sUIteDB.sectionScale[e.key]) or 1 end
    if e.kind == "global" then return GlobalScale() end
    return 1
end

function T.SetHidden(e, hide)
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

function T.SetScale(e, v)
    if e.kind == "global" then
        if S.Config and S.Config.Set then
            S.Config.Set("general.scale", v)
        else
            sUIteDB.globalScale = v
            S.UpdateRootScale()
        end
        return
    end
    Change(function()
        v = math.floor((tonumber(v) or 1) * 100 + 0.5) / 100
        if v < 0.5 then v = 0.5 elseif v > 2 then v = 2 end
        if v == 1 then v = nil end
        if e.kind == "parent" then sUIteDB.parentScale[e.key] = v
        elseif e.kind == "section" then sUIteDB.sectionScale[e.key] = v end
    end)
end

local function StepScale(e, step)
    T.SetScale(e, math.floor((T.GetScale(e) + step) * 100 + 0.5) / 100)
end

-- Every parent of the designs in use, as rows (show + size): on screen, outside the page (to
-- open), turned off in the designer, window skins, and hidden ones.
function T.FrameEntries()
    local entries, seen = {}, {}
    -- in design order, shown or not, so rows don't move when a frame is turned off
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            for _, f in ipairs(layout.frames or {}) do
                local def = f.sUIteDef
                if not seen[f.sUIteKey] and not f.sUIteSettings and not def.sUIteSuppressed and not f.sUItePartyCell then
                    seen[f.sUIteKey] = true
                    entries[#entries + 1] = { kind = "parent", def = def, offscreen = def.offscreen == true and not f.sUIteSkin,
                        label = tostring(def.name or def.id) .. (f.sUIteSkin and " (skin)" or ""), key = f.sUIteKey,
                        design = layout.name }
                end
            end
        end
    end
    -- hidden frames of designs not in use any more are not built: list them so they can be shown again
    for key in pairs(sUIteDB.parentHidden or {}) do
        if not seen[key] then
            seen[key] = true
            entries[#entries + 1] = { kind = "parent", label = tostring(key), key = key }
        end
    end
    return entries
end

---------------------------------------------------------------------------
-- Widgets: the style kit (S.Style) or a flat look
---------------------------------------------------------------------------
local function Kit(layout)
    if S.Controls and S.Controls.Kit then return S.Controls.Kit(layout) end
    return nil
end

-- Art for `part` over `frame`: the kit's, S.Style's flat look, or a plain colour.
local function Art(frame, part, kit, r, g, b, a, opts)
    if S.Style and S.Style.Apply then
        local ok, art = pcall(S.Style.Apply, frame, part, kit, opts)
        if ok and art then return art end
    end
    if r then
        local t = frame:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints(frame)
        t:SetColorTexture(r, g, b, a)
        return t
    end
    return nil
end

local function Text(parent, size, kit, which)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    local path = kit and (kit.fontPath or kit.font)
    if not (type(path) == "string" and fs:SetFont(path, size, "")) then fs:SetFont(DEFAULT_FONT, size, "") end
    local r, g, b, a = 0.92, 0.94, 0.96, 1
    if S.Style and S.Style.Color then
        local ok, cr, cg, cb, ca = pcall(S.Style.Color, kit, which or "text")
        if ok and cr then r, g, b, a = cr, cg, cb, ca or 1 end
    elseif which == "muted" then
        r, g, b = 0.55, 0.6, 0.66
    elseif which == "accent" then
        r, g, b = 0.21, 0.65, 0.67
    end
    fs:SetTextColor(r, g, b, a)
    return fs
end

local function Button(parent, text, w, h, kit)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    Art(b, "button", kit, 0.2, 0.24, 0.28, 0.95)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    local fs = Text(b, 12, kit)
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    b.label = fs
    function b.SetLabel(_, s) fs:SetText(s or "") end
    return b
end

-- A check box: GetChecked / SetChecked like a CheckButton; the state flips before OnClick runs.
local function Check(parent, kit)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(20, 20)
    Art(c, "checkbox", kit, 0.15, 0.18, 0.21, 1)
    local holder = CreateFrame("Frame", nil, c)
    holder:SetAllPoints(c)
    holder:SetFrameLevel(c:GetFrameLevel() + 2)
    if not Art(holder, "checkbox.tick", kit) then
        local tick = holder:CreateTexture(nil, "ARTWORK")
        tick:SetPoint("TOPLEFT", 4, -4)
        tick:SetPoint("BOTTOMRIGHT", -4, 4)
        tick:SetColorTexture(0.21, 0.65, 0.67, 1)
    end
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    local on = false
    function c.SetChecked(_, v) on = v and true or false; holder:SetShown(on) end
    function c.GetChecked() return on end
    c:SetScript("PreClick", function(self) self:SetChecked(not on) end)
    c:SetChecked(false)
    return c
end

local ROW_H = 28

local function SettingSection(key)
    local d = S.Config and S.Config.Def and S.Config.Def(key)
    local sec = d and d.section or tostring(key):match("^([^%.]+)") or "general"
    return sec, SECTION_TITLES[sec] or TitleCase(sec)
end

-- The rows for every setting of S.Config, by section.
local function SettingEntries()
    local out = {}
    if not (S.Config and S.Config.Keys) then return out end
    local lastSec
    for _, key in ipairs(S.Config.Keys()) do
        local d = S.Config.Def(key)
        local sec, title = SettingSection(key)
        if sec ~= lastSec then
            out[#out + 1] = { kind = "heading", label = title }
            lastSec = sec
        end
        out[#out + 1] = { kind = "setting", label = tostring(d.label or key), key = key, def = d }
    end
    return out
end

-- Fills the box (x, y, w, h inside host) with rows for `entries`, in a scrolling list.
local function BuildPanel(host, x, y, w, h, entries, kit)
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
            local fs = Text(row, 13, kit, "accent")
            fs:SetPoint("LEFT", 2, -2)
            fs:SetText(e.label)
        else
            local label = Text(row, 12, kit, e.kind == "soon" and "muted" or "text")
            label:SetPoint("LEFT", 6, 0)
            label:SetPoint("RIGHT", row, "RIGHT", -170, 0)
            label:SetJustifyH("LEFT")
            label:SetText(e.label)
            local r = { e = e }
            if e.kind == "soon" then
                local soon = Text(row, 11, kit, "muted")
                soon:SetPoint("RIGHT", -8, 0)
                soon:SetText("coming soon")
            elseif e.kind == "setting" then
                local d = e.def or {}
                if d.kind == "bool" then
                    local c = Check(row, kit)
                    c:SetPoint("RIGHT", -4, 0)
                    c:SetScript("OnClick", function(self) S.Config.Set(e.key, self:GetChecked()) end)
                    r.check = c
                elseif d.kind == "number" then
                    local step = tonumber(d.step) or 0.05
                    local plus = Button(row, "+", 24, 22, kit)
                    plus:SetPoint("RIGHT", -2, 0)
                    local value = Text(row, 11, kit)
                    value:SetPoint("RIGHT", plus, "LEFT", -4, 0)
                    value:SetWidth(44)
                    local minus = Button(row, "-", 24, 22, kit)
                    minus:SetPoint("RIGHT", value, "LEFT", -4, 0)
                    plus:SetScript("OnClick", function() S.Config.Set(e.key, (tonumber(S.Config.Get(e.key)) or 0) + step) end)
                    minus:SetScript("OnClick", function() S.Config.Set(e.key, (tonumber(S.Config.Get(e.key)) or 0) - step) end)
                    r.value = value
                elseif d.kind == "choice" then
                    -- one button showing the choice: left-click the next one, right-click the one before
                    local b = Button(row, "", 160, 22, kit)
                    b:SetPoint("RIGHT", -2, 0)
                    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
                    b:SetScript("OnClick", function(_, button)
                        local list = S.Config.Choices(e.key)
                        if #list == 0 then return end
                        local cur, at = S.Config.Get(e.key), 1
                        for n, c in ipairs(list) do if c.value == cur then at = n end end
                        at = at + (button == "RightButton" and -1 or 1)
                        if at > #list then at = 1 elseif at < 1 then at = #list end
                        S.Config.Set(e.key, list[at].value)
                    end)
                    r.choice = b
                else
                    local value = Text(row, 11, kit, "muted")
                    value:SetPoint("RIGHT", -8, 0)
                    r.value = value
                end
                table.insert(panel.rows, r)
            else
                local plus = Button(row, "+", 24, 22, kit)
                plus:SetPoint("RIGHT", -2, 0)
                local value = Text(row, 11, kit)
                value:SetPoint("RIGHT", plus, "LEFT", -4, 0)
                value:SetWidth(40)
                local minus = Button(row, "-", 24, 22, kit)
                minus:SetPoint("RIGHT", value, "LEFT", -4, 0)
                plus:SetScript("OnClick", function() StepScale(e, 0.1) end)
                minus:SetScript("OnClick", function() StepScale(e, -0.1) end)
                r.value = value
                if e.kind ~= "global" then
                    local show = Check(row, kit)
                    show:SetPoint("RIGHT", minus, "LEFT", -10, 0)
                    show:SetScript("OnClick", function(self) T.SetHidden(e, not self:GetChecked()) end)
                    local sl = Text(row, 11, kit, "muted")
                    sl:SetPoint("RIGHT", show, "LEFT", -4, 0)
                    sl:SetText(e.offscreen and "Open" or "Show")
                    r.show = show
                end
                table.insert(panel.rows, r)
            end
        end
    end
    function panel.Refresh()
        for _, r in ipairs(panel.rows) do
            if r.e.kind == "setting" then
                if r.check then r.check:SetChecked(S.Config.Get(r.e.key) and true or false) end
                if r.value then r.value:SetText(S.Config.Label(r.e.key)) end
                if r.choice then r.choice:SetLabel(S.Config.Label(r.e.key)) end
            else
                r.value:SetText(string.format("%d%%", T.GetScale(r.e) * 100 + 0.5))
                if r.show then r.show:SetChecked(not T.GetHidden(r.e)) end
            end
        end
    end
    panel.Refresh()
    panels[#panels + 1] = panel
    return panel
end

function T.Refresh()
    for _, p in ipairs(panels) do pcall(p.Refresh) end
    if S.Controls and S.Controls.RefreshAll then pcall(S.Controls.RefreshAll) end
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
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() if not InCombatLockdown() then f:StartMoving() end end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    -- A close button over a designed close picture (a layer named "close" that isn't a button layer).
    local cl = FindLayer(p, "close")
    if cl and tostring(cl.kind or ""):lower() ~= "button" then
        local close = CreateFrame("Button", nil, f)
        close:SetPoint("TOPLEFT", f, "TOPLEFT", cl.x or 0, -(cl.y or 0))
        close:SetSize(cl.w or 24, cl.h or 24)
        local hl = close:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
        close:SetFrameLevel(f.sUIteTopLevel or (f:GetFrameLevel() + 40))
        close:SetScript("OnClick", function() f:Hide() end)
    end

    -- The designed controls are the settings: nothing is drawn over them.
    if f.sUIteCtl or (S.Controls and S.Controls.HasControls and S.Controls.HasControls(p)) then
        f.sUIteDesigned = true
        f.sUItePanel = { Refresh = function() if S.Controls then S.Controls.Refresh(f) end end }
        return
    end

    local kit = Kit(layout)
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
                entries[#entries + 1] = { kind = "parent", label = tostring(other.name or id) .. (skin and "  (skin)" or ""),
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
                e.label = e.label .. "  (skin)"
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
    for _, e in ipairs(SettingEntries()) do entries[#entries + 1] = e end
    if not (S.Config and S.Config.Def and S.Config.Def("general.scale")) then
        entries[#entries + 1] = { kind = "heading", label = "Everything" }
        entries[#entries + 1] = { kind = "global", label = "Size of the whole UI", key = "global" }
    end

    -- Sections are checked when the window opens (frames may not be built yet).
    f.sUIteSettingsEntries = entries
    f.sUIteSettingsKit = kit

    local area = FindLayer(p, "content")
    local x, y, w, h
    if area then
        x, y, w, h = area.x or 0, area.y or 0, area.w or (p.w or 300), area.h or (p.h or 300)
    else
        x, y, w, h = 12, 44, (p.w or 400) - 24, (p.h or 400) - 56
    end
    f.sUIteSettingsArea = { x, y, w, h }

    local title = Text(f, 14, kit, "text")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText(tostring(p.name or "Settings"))
    local tl = FindLayer(p, "title")
    if tl then
        title:ClearAllPoints()
        title:SetPoint("LEFT", f, "TOPLEFT", (tl.x or 0) + 12, -((tl.y or 0) + (tl.h or 30) / 2))
    end
    if not cl then
        local close = CreateFrame("Button", nil, f)
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
        if not Art(close, "close", kit) then
            local fs = Text(close, 14, kit)
            fs:SetPoint("CENTER")
            fs:SetText("x")
        end
        local hl = close:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
        close:SetFrameLevel(f:GetFrameLevel() + 40)
        close:SetScript("OnClick", function() f:Hide() end)
    end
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
    local a = f.sUIteSettingsArea or { 12, 44, 376, 344 }
    f.sUItePanel = BuildPanel(f, a[1], a[2], a[3], a[4], list, f.sUIteSettingsKit)
end

---------------------------------------------------------------------------
-- The plain window, used when no design in use has a Settings Window.
---------------------------------------------------------------------------
local function BuildFallback()
    local kit = Kit(nil)
    local f = CreateFrame("Frame", "sUIteSettingsWindow", UIParent)
    f:SetSize(480, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    Art(f, "panel", kit, 0.06, 0.08, 0.1, 0.94)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    bar:SetHeight(30)
    Art(bar, "titlebar", kit)
    local title = Text(bar, 15, kit, "text")
    title:SetPoint("LEFT", bar, "LEFT", 10, 0)
    title:SetText("sUIte settings")
    local inset = CreateFrame("Frame", nil, f)
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -40)
    inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
    Art(inset, "inset", kit)
    local close = CreateFrame("Button", nil, f)
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    close:SetFrameLevel(bar:GetFrameLevel() + 5)
    if not Art(close, "close", kit) then
        local fs = Text(close, 14, kit)
        fs:SetPoint("CENTER")
        fs:SetText("x")
    end
    local hl = close:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    close:SetScript("OnClick", function() f:Hide() end)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "sUIteSettingsWindow") end
    f.kit = kit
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
    local entries = { { kind = "heading", label = "Frames" } }
    for _, e in ipairs(T.FrameEntries()) do
        if e.design then e.label = e.label .. "  (" .. tostring(e.design) .. ")" end
        entries[#entries + 1] = e
    end
    for _, e in ipairs(SettingEntries()) do entries[#entries + 1] = e end
    if not (S.Config and S.Config.Def and S.Config.Def("general.scale")) then
        entries[#entries + 1] = { kind = "heading", label = "Everything" }
        entries[#entries + 1] = { kind = "global", label = "Size of the whole UI", key = "global" }
    end
    fallback.panel = BuildPanel(host, 12, 46, 456, 462, entries, fallback.kit)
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

if S.Config and S.Config.OnChange then
    S.Config.OnChange("*", function()
        for _, p in ipairs(panels) do pcall(p.Refresh) end
    end)
end
