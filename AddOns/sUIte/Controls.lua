-- sUIte: live controls. Layers with a `control` table (designer props control.*) work in game,
-- in any parent (most of them live in a design's Settings Window):
--
--   control = { kind = "toggle"|"slider"|"dropdown"|"tab"|"page"|"scroll"|"list"|"value",
--               bind = <setting key, or the page name for tab/page, or "frames"/"profiles" for list>,
--               part = "box"|"on"|"off"|"track"|"fill"|"knob"|"text"|"selected"|"arrow"|"row" (default "box"),
--               options = { { value =, label = }, ... }   -- dropdown (else the setting's choices)
--               page = <page name> }                        -- shown only while that page is selected
--
-- The layers of one control share kind and bind (a toggle = its box + on tick + off picture + label...).
-- Settings are read and written through S.Config (Config.lua); every control follows changes made
-- anywhere else. Texts: "{value}" = the bound setting's label, "{setting:<key>}" = any setting's label
-- (also in plain text layers, see Bindings.lua), "{row.label}" = a list row's name.
-- Everything drawn here is the design's own art or the style kit (S.Style); without a kit, plain
-- flat colours. No Blizzard templates or art.

local S = sUIte
local K = {}
S.Controls = K

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"
local attached = {}   -- every parent frame with controls

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Ctl(l)
    if type(l) == "table" and type(l.control) == "table" then return l.control end
    return nil
end
local function KindOf(c) return tostring(c.kind or ""):lower() end
local function PartOf(c)
    local p = tostring(c.part or ""):lower()
    if p == "" then p = "box" end
    return p
end
local function Str(v)
    if v == nil then return nil end
    v = tostring(v)
    if v == "" then return nil end
    return v
end

function K.HasControls(p)
    for _, l in ipairs(type(p) == "table" and type(p.layers) == "table" and p.layers or {}) do
        local c = Ctl(l)
        if c and (KindOf(c) ~= "" or Str(c.page)) then return true end
    end
    return false
end

local function Get(key)
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok then return v end
    end
    return nil
end
local function Set(key, v)
    if S.Config and S.Config.Set then
        local ok, res = pcall(S.Config.Set, key, v)
        return ok and res
    end
    return false
end
local function Label(key, v)
    if S.Config and S.Config.Label then
        local ok, s = pcall(S.Config.Label, key, v)
        if ok and s ~= nil then return tostring(s) end
    end
    if v == nil then v = Get(key) end
    if type(v) == "boolean" then return v and "On" or "Off" end
    return v == nil and "" or tostring(v)
end
local function Def(key)
    return S.Config and S.Config.Def and S.Config.Def(key) or nil
end

-- The style kit of a design (S.Style), or nil.
local function Kit(layout)
    if S.Render and S.Render.Kit then
        local ok, kit = pcall(S.Render.Kit, layout)
        if ok and type(kit) == "table" then return kit end
        return nil
    end
    local St = S.Style
    if type(St) ~= "table" then return nil end
    if St.Get and type(layout) == "table" then
        local ok, kit = pcall(St.Get, layout.key)
        if ok and type(kit) == "table" then return kit end
    end
    if St.Active then
        local ok, kit = pcall(St.Active)
        if ok and type(kit) == "table" then return kit end
    end
    return nil
end
K.Kit = Kit

local function KitPart(frame, part, kit)
    local St = S.Style
    if not kit or type(St) ~= "table" or not St.Apply then return nil end
    local ok, art = pcall(St.Apply, frame, part, kit)
    if ok and art then return art end
    return nil
end
K.KitPart = KitPart

local function Color(c, r, g, b, a)
    if S.Render and S.Render.ParseColor then return S.Render.ParseColor(c, r, g, b, a) end
    return r, g, b, a
end

local function Font(fs, layout, kit, size)
    if S.Render and S.Render.KitFont then
        if pcall(S.Render.KitFont, fs, layout, kit, size, "", DEFAULT_FONT) then return end
    end
    fs:SetFont(DEFAULT_FONT, size, "")
end

local function Clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

-- Is a frame safe to show/hide right now?
local function CanToggle(fr)
    return not (InCombatLockdown() and fr.IsProtected and fr:IsProtected())
end

-- A layer's visibility: its page and its control state (on/off tick, template rows...).
local function Vis(lf)
    local l = lf.sUIteLayerDef or {}
    local show = not lf.sUIteCtlPageOff and not lf.sUIteCtlPartOff and not lf.sUIteCtlTemplate
        and not l.hidden and not lf.sUIteDisabled
    if CanToggle(lf) then lf:SetShown(show and true or false) end
end

-- A layer's place (design coordinates of its parent), also inside a scroll area.
local function Place(lf, x, y)
    local o = lf.sUIteCtlOrigin
    local ox, oy = o and o[1] or 0, o and o[2] or 0
    lf:ClearAllPoints()
    lf:SetPoint("TOPLEFT", lf:GetParent(), "TOPLEFT", x - ox, -(y - oy))
end

-- An invisible button over a layer, with hover and press feedback.
local function Hit(lf, onClick, opts)
    opts = opts or {}
    local b = CreateFrame("Button", nil, lf)
    b:SetAllPoints(lf)
    b:SetFrameLevel(lf:GetFrameLevel() + 11)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    if not opts.noFeedback then
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(b)
        hl:SetColorTexture(1, 1, 1, 0.10)
        if hl.SetBlendMode then pcall(hl.SetBlendMode, hl, "ADD") end
        local dark = b:CreateTexture(nil, "OVERLAY")
        dark:SetAllPoints(b)
        dark:SetColorTexture(0, 0, 0, 0.25)
        dark:Hide()
        b:SetScript("OnMouseDown", function() dark:Show() end)
        b:SetScript("OnMouseUp", function() dark:Hide() end)
        b:HookScript("OnHide", function() dark:Hide() end)
    end
    if onClick then b:SetScript("OnClick", function(self, button) onClick(button, self) end) end
    return b
end

-- Fills a text template: {value} (the bound setting), {setting:<key>}, {row.label}.
local function FillTemplate(template, bind, rowLabel)
    local s = tostring(template or "")
    s = s:gsub("{value}", function() return bind and Label(bind) or "" end)
    s = s:gsub("{setting:([^}]+)}", function(k) return Label(k) end)
    s = s:gsub("{row%.label}", function() return rowLabel or "" end)
    return s
end

-- Takes a text layer over: its text is set here from now on.
local function OwnText(lf)
    if lf.sUIteTextW then lf.sUIteTextW.disabled = true end
    return lf.sUIteFS
end

local function SetText(fs, s)
    if fs and not pcall(fs.SetText, fs, s) then fs:SetText("") end
end

---------------------------------------------------------------------------
-- The dropdown menu (one for everything; also for other widgets: S.Controls.OpenMenu)
---------------------------------------------------------------------------
local menu, catcher

function K.CloseMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end

local function MenuFrame()
    if menu then return menu end
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    pcall(catcher.SetFrameStrata, catcher, "FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
    catcher:SetScript("OnClick", K.CloseMenu)
    catcher:Hide()
    menu = CreateFrame("Frame", "sUIteControlsMenu", UIParent)
    pcall(menu.SetFrameStrata, menu, "FULLSCREEN_DIALOG")
    menu:SetFrameLevel(20)
    menu:EnableMouse(true)
    menu:SetClampedToScreen(true)
    menu:Hide()
    menu:SetScript("OnHide", function() if catcher then catcher:Hide() end end)
    menu.bgHolder = CreateFrame("Frame", nil, menu)
    menu.bgHolder:SetAllPoints(menu)
    menu.bgHolder:SetFrameLevel(menu:GetFrameLevel())
    menu.flat = menu:CreateTexture(nil, "BACKGROUND")
    menu.flat:SetAllPoints(menu)
    menu.flat:SetColorTexture(0.07, 0.08, 0.1, 0.97)
    menu.edge = {}
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = menu:CreateTexture(nil, "BORDER")
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", menu, side .. "LEFT")
            t:SetPoint(side .. "RIGHT", menu, side .. "RIGHT")
            t:SetHeight(1)
        else
            t:SetPoint("TOP" .. side, menu, "TOP" .. side)
            t:SetPoint("BOTTOM" .. side, menu, "BOTTOM" .. side)
            t:SetWidth(1)
        end
        menu.edge[i] = t
    end
    menu.rows = {}
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "sUIteControlsMenu") end   -- Escape
    return menu
end

-- Opens the menu under `anchor`: items = { { value =, label = } }, current = the chosen value,
-- onPick(value). kit/layout: the style kit (menu, menu.highlight, font).
function K.OpenMenu(anchor, items, current, onPick, kit, layout)
    local m = MenuFrame()
    if m:IsShown() and m.anchor == anchor then
        K.CloseMenu()
        return
    end
    m.anchor = anchor
    local scale = 1
    if anchor.GetEffectiveScale and UIParent.GetEffectiveScale then
        local a, u = anchor:GetEffectiveScale(), UIParent:GetEffectiveScale()
        if a and u and u > 0 then scale = a / u end
    end
    m:SetScale(scale)
    local aw, ah = anchor:GetWidth() or 120, anchor:GetHeight() or 22
    local rowH = math.floor(Clamp(ah, 18, 28))
    local w = math.max(aw, 120)
    m:SetSize(w, #items * rowH + 8)
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    local art = KitPart(m.bgHolder, "menu", kit)
    m.flat:SetShown(not art)
    local ar, ag, ab = Color(kit and kit.accent, 0.21, 0.65, 0.67, 1)
    for _, t in ipairs(m.edge) do
        t:SetColorTexture(ar, ag, ab, 0.6)
        t:SetShown(not art)
    end
    local tr, tg, tb = Color(kit and kit.text, 0.92, 0.94, 0.96, 1)
    for i, item in ipairs(items) do
        local row = m.rows[i]
        if not row then
            row = CreateFrame("Button", nil, m)
            row:SetFrameLevel(m:GetFrameLevel() + 3)
            if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
            row.hlHolder = CreateFrame("Frame", nil, row)
            row.hlHolder:SetAllPoints(row)
            row.hlHolder:SetFrameLevel(row:GetFrameLevel())
            row.hlHolder:Hide()
            row.hlFlat = row.hlHolder:CreateTexture(nil, "BACKGROUND")
            row.hlFlat:SetAllPoints(row.hlHolder)
            row.text = row:CreateFontString(nil, "OVERLAY")
            row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.text:SetJustifyH("LEFT")
            row:SetScript("OnEnter", function(self) self.hlHolder:Show() end)
            row:SetScript("OnLeave", function(self) self.hlHolder:Hide() end)
            m.rows[i] = row
        end
        row:SetSize(w - 8, rowH)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -4 - (i - 1) * rowH)
        local hl = KitPart(row.hlHolder, "menu.highlight", kit)
        row.hlFlat:SetColorTexture(ar, ag, ab, 0.3)
        row.hlFlat:SetShown(not hl)
        Font(row.text, layout, kit, math.max(10, math.floor(rowH * 0.5 + 0.5)))
        row.text:SetText(tostring(item.label or item.value))
        local chosen = current ~= nil and (item.value == current or tostring(item.value) == tostring(current))
        if chosen then row.text:SetTextColor(ar, ag, ab, 1) else row.text:SetTextColor(tr, tg, tb, 1) end
        local value = item.value
        row:SetScript("OnClick", function()
            K.CloseMenu()
            if onPick then onPick(value) end
        end)
        row:Show()
    end
    for i = #items + 1, #m.rows do m.rows[i]:Hide() end
    catcher:Show()
    m:Show()
end

---------------------------------------------------------------------------
-- A thin scrollbar (kit scrollbar.track / scrollbar.thumb, else flat)
---------------------------------------------------------------------------
local function ScrollBar(sf, content, kit)
    local bar = CreateFrame("Frame", nil, sf:GetParent())
    bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -1, -2)
    bar:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -1, 2)
    bar:SetWidth(6)
    bar:SetFrameLevel(sf:GetFrameLevel() + 40)
    if not KitPart(bar, "scrollbar.track", kit) then
        local t = bar:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints(bar)
        t:SetColorTexture(0, 0, 0, 0.35)
    end
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(6)
    thumb:SetFrameLevel(bar:GetFrameLevel() + 2)
    if not KitPart(thumb, "scrollbar.thumb", kit) then
        local t = thumb:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints(thumb)
        local r, g, b = Color(kit and kit.accent, 0.21, 0.65, 0.67, 1)
        t:SetColorTexture(r, g, b, 0.8)
    end
    local function Update()
        local h, ch = sf:GetHeight() or 0, content:GetHeight() or 0
        if ch <= h + 0.5 or h <= 0 then bar:Hide() return end
        bar:Show()
        local bh = bar:GetHeight() or h
        local th = math.max(16, bh * h / ch)
        local maxScroll = ch - h
        local f = Clamp((sf:GetVerticalScroll() or 0) / maxScroll, 0, 1)
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -f * (bh - th))
    end
    thumb:SetScript("OnMouseDown", function(self)
        local _, cy = GetCursorPosition()
        self.dragFrom = cy / (self:GetEffectiveScale() or 1)
        self.dragStart = sf:GetVerticalScroll() or 0
        self:SetScript("OnUpdate", function()
            local _, y = GetCursorPosition()
            y = y / (self:GetEffectiveScale() or 1)
            local h, ch, bh = sf:GetHeight() or 0, content:GetHeight() or 0, bar:GetHeight() or 1
            local th = self:GetHeight() or 16
            local per = (ch - h) / math.max(1, bh - th)
            sf:SetVerticalScroll(Clamp(self.dragStart + (self.dragFrom - y) * per, 0, math.max(0, ch - h)))
            Update()
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    return Update
end

-- A scroll area over `host` (the layer whose box scrolls): returns the ScrollFrame, its content
-- frame and a function that updates the scrollbar.
local function MakeScrollArea(f, host, w, h, contentH, kit)
    local sf = CreateFrame("ScrollFrame", nil, host)
    sf:SetAllPoints(host)
    sf:SetFrameLevel(host:GetFrameLevel() + 1)
    local content = CreateFrame("Frame", nil, sf)
    content.sUIteOwner = f
    content:SetSize(w, math.max(h, contentH))
    sf:SetScrollChild(content)
    local update = ScrollBar(sf, content, kit)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        self:SetVerticalScroll(Clamp((self:GetVerticalScroll() or 0) - delta * 40, 0, max))
        update()
    end)
    sf:HookScript("OnShow", update)
    update()
    return sf, content, update
end

---------------------------------------------------------------------------
-- Lists: frames and profiles
---------------------------------------------------------------------------
-- Every parent of the designs in use (show + size), as the settings window lists them.
function K.FrameEntries()
    if S.Settings and S.Settings.FrameEntries then
        local ok, list = pcall(S.Settings.FrameEntries)
        if ok and type(list) == "table" then return list end
    end
    return {}
end

function K.ProfileEntries()
    local out = {}
    local names = S.Config and S.Config.Profiles and S.Config.Profiles() or {}
    local current = S.Config and S.Config.ProfileName and S.Config.ProfileName()
    local seen = {}
    for _, n in ipairs(names) do out[#out + 1] = { kind = "profile", label = n, key = n }; seen[n] = true end
    if current and not seen[current] then out[#out + 1] = { kind = "profile", label = current, key = current } end
    return out
end

-- Row state: shown (frames: on screen / profiles: in use) and size.
local function RowShown(e)
    if e.kind == "profile" then
        return S.Config and S.Config.ProfileName and S.Config.ProfileName() == e.key
    end
    if S.Settings and S.Settings.GetHidden then return not S.Settings.GetHidden(e) end
    return true
end
local function RowSetShown(e, on)
    if e.kind == "profile" then
        if on and S.Config and S.Config.UseProfile then S.Config.UseProfile(e.key) end
        return
    end
    if S.Settings and S.Settings.SetHidden then S.Settings.SetHidden(e, not on) end
end
local function RowScale(e)
    if e.kind == "profile" then return 1 end
    if S.Settings and S.Settings.GetScale then return S.Settings.GetScale(e) end
    return 1
end
local function RowSetScale(e, v)
    if e.kind == "profile" then return end
    if S.Settings and S.Settings.SetScale then S.Settings.SetScale(e, v) end
end
local ROW_MIN, ROW_MAX, ROW_STEP = 0.5, 2, 0.05

---------------------------------------------------------------------------
-- Building the controls of one parent
---------------------------------------------------------------------------
local function Box(lf)
    local l = lf.sUIteLayerDef or {}
    return l.x or 0, l.y or 0, l.w or (lf:GetWidth() or 0), l.h or (lf:GetHeight() or 0)
end

local function Inside(l, x, y, w, h)
    local lx, ly, lw, lh = l.x or 0, l.y or 0, l.w or 0, l.h or 0
    return lx >= x - 1 and ly >= y - 1 and lx + lw <= x + w + 1 and ly + lh <= y + h + 1
end

-- Slider maths shared by settings and list rows.
local function SliderRange(bind)
    local d = Def(bind)
    if bind == "row.scale" then return ROW_MIN, ROW_MAX, ROW_STEP end
    if d and d.kind == "number" then
        local lo, hi = d.min or 0, d.max or 1
        if hi <= lo then hi = lo + 1 end
        return lo, hi, d.step or ((hi - lo) / 20)
    end
    return 0, 1, 0.05
end

local function Snap(v, lo, hi, step)
    if step and step > 0 then v = lo + math.floor((v - lo) / step + 0.5) * step end
    return Clamp(v, lo, hi)
end

-- Wires a slider (track / fill / knob / text parts) to get() and set(v).
local function WireSlider(st, parts, bind, get, set, rowLabel)
    local track = (parts.track and parts.track[1]) or (parts.box and parts.box[1])
    if not track then return nil end
    local tx, ty, tw, th = Box(track)
    local vertical = th > tw
    local lo, hi, step = SliderRange(bind)
    local dragValue
    local function Show(v)
        v = tonumber(v) or lo
        local frac = Clamp((v - lo) / (hi - lo), 0, 1)
        for _, fl in ipairs(parts.fill or {}) do
            local fx, fy, fw, fh = Box(fl)
            if vertical then
                local inset = math.max(0, (ty + th) - (fy + fh))
                local full = math.max(1, th - 2 * inset)
                local hh = math.max(1, full * frac)
                fl:SetHeight(hh)
                Place(fl, fx, ty + th - inset - hh)
            else
                local inset = math.max(0, fx - tx)
                local full = math.max(1, tw - 2 * inset)
                fl:SetWidth(math.max(1, full * frac))
                Place(fl, fx, fy)
            end
            fl.sUIteCtlPartOff = frac <= 0
            Vis(fl)
        end
        for _, kn in ipairs(parts.knob or {}) do
            local kx, ky, kw, kh = Box(kn)
            if vertical then
                Place(kn, kx, ty + (th - kh) * (1 - frac))
            else
                Place(kn, tx + (tw - kw) * frac, ky)
            end
        end
        for _, t in ipairs(parts.text or {}) do
            local tpl = t.sUIteLayerDef and t.sUIteLayerDef.text
            if t.sUIteCtlOwned then
                local label = bind == "row.scale" and string.format("%d%%", math.floor(v * 100 + 0.5)) or Label(bind, v)
                SetText(t.sUIteFS, (tostring(tpl or ""):gsub("{value}", function() return label end)
                    :gsub("{setting:([^}]+)}", function(k) return Label(k) end)
                    :gsub("{row%.label}", function() return rowLabel and rowLabel() or "" end)))
            end
        end
    end
    local function Refresh() Show(dragValue or get()) end
    local function FromCursor(hit)
        local x, y = GetCursorPosition()
        local s = track:GetEffectiveScale() or 1
        x, y = x / s, y / s
        local frac
        if vertical then
            local bottom, height = track:GetBottom(), track:GetHeight()
            if not bottom or not height or height <= 0 then return nil end
            frac = (y - bottom) / height
        else
            local left, width = track:GetLeft(), track:GetWidth()
            if not left or not width or width <= 0 then return nil end
            frac = (x - left) / width
        end
        return Snap(lo + Clamp(frac, 0, 1) * (hi - lo), lo, hi, step)
    end
    local function StartDrag(hit)
        hit:SetScript("OnUpdate", function()
            local v = FromCursor(hit)
            if v then dragValue = v; Show(v) end
        end)
    end
    local function StopDrag(hit)
        hit:SetScript("OnUpdate", nil)
        local v = dragValue
        dragValue = nil
        if v then set(v) end
        Refresh()
    end
    local function Wheel(_, delta)
        set(Snap((tonumber(get()) or lo) + (delta > 0 and step or -step), lo, hi, step))
        Refresh()
    end
    local hits = {}
    for _, lf in ipairs({ track, unpack(parts.knob or {}) }) do
        local hit = Hit(lf, nil, { noFeedback = true })
        hit:SetScript("OnMouseDown", function(self) StartDrag(self) end)
        hit:SetScript("OnMouseUp", function(self) StopDrag(self) end)
        hit:HookScript("OnHide", function(self) if self:GetScript("OnUpdate") then StopDrag(self) end end)
        hit:EnableMouseWheel(true)
        hit:SetScript("OnMouseWheel", Wheel)
        hits[#hits + 1] = hit
    end
    -- for tests and other code: set as if dragged to fraction f
    return { Refresh = Refresh, hits = hits,
        SetFraction = function(f) set(Snap(lo + Clamp(f, 0, 1) * (hi - lo), lo, hi, step)); Refresh() end,
        Wheel = function(delta) Wheel(nil, delta) end }
end

local function WireToggle(parts, get, set)
    local function Refresh()
        local on = get() and true or false
        for _, lf in ipairs(parts.on or {}) do lf.sUIteCtlPartOff = not on; Vis(lf) end
        for _, lf in ipairs(parts.off or {}) do lf.sUIteCtlPartOff = on; Vis(lf) end
        for _, lf in ipairs(parts.selected or {}) do lf.sUIteCtlPartOff = not on; Vis(lf) end
    end
    local function Click() set(not get()); Refresh() end
    local hits = {}
    for _, lf in ipairs(parts.box or {}) do hits[#hits + 1] = Hit(lf, Click) end
    for _, lf in ipairs(parts.text or {}) do hits[#hits + 1] = Hit(lf, Click, { noFeedback = true }) end
    if #hits == 0 then
        -- no box: the on / off pictures are the click area
        for _, lf in ipairs(parts.off or {}) do hits[#hits + 1] = Hit(lf, Click) end
        for _, lf in ipairs(parts.on or {}) do hits[#hits + 1] = Hit(lf, Click) end
    end
    return { Refresh = Refresh, Click = Click, hits = hits }
end

-- Options of a dropdown: control.options of any part, else the setting's choices.
local function Options(group)
    for _, lf in ipairs(group.all) do
        local c = Ctl(lf.sUIteLayerDef)
        local o = c and c.options
        if type(o) == "string" and o ~= "" then
            local list = {}
            for piece in o:gmatch("[^|]+") do
                local v, lab = piece:match("^%s*(.-)%s*=%s*(.-)%s*$")
                if not v then v, lab = piece, piece end
                list[#list + 1] = { value = v, label = lab }
            end
            if #list > 0 then return list end
        elseif type(o) == "table" and #o > 0 then
            local list = {}
            for _, it in ipairs(o) do
                if type(it) == "table" then list[#list + 1] = { value = it.value, label = it.label or it.value }
                else list[#list + 1] = { value = it, label = tostring(it) } end
            end
            return list
        end
    end
    if S.Config and S.Config.Choices then return S.Config.Choices(group.bind) end
    return {}
end

-- Builds one row of a list from the template layers (fresh layer frames, built like any layer).
local function BuildRow(st, list, i)
    local rowF = CreateFrame("Frame", nil, list.content)
    rowF:SetSize(list.w, list.rowH)
    rowF:SetFrameLevel(list.content:GetFrameLevel() + 1)
    local row = { frame = rowF, parts = {} }
    local base = rowF:GetFrameLevel()
    for n, l in ipairs(list.template) do
        local copy = {}
        for k, v in pairs(l) do copy[k] = v end
        copy.x = (l.x or 0) - list.x
        copy.y = (l.y or 0) - list.rowTop
        copy.hidden, copy.disabled, copy.control = nil, nil, nil
        local tpl = l.text
        if type(tpl) == "string" and tpl:find("{", 1, true) then copy.text = "" end
        local ok, lf = pcall(S.Render.Layer, st.layout, rowF, st.p, copy, base + n * 12, nil, {})
        if ok and lf then
            lf.sUIteRowTemplate = tpl
            local c = Ctl(l) or {}
            local bind = Str(c.bind) or ""
            local part = PartOf(c)
            if tostring(tpl or ""):find("{", 1, true) then lf.sUIteCtlOwned = true end
            local key = (bind ~= "" and KindOf(c) ~= "list") and bind or "row"
            row.parts[key] = row.parts[key] or {}
            row.parts[key][part] = row.parts[key][part] or {}
            table.insert(row.parts[key][part], lf)
            row.parts[key].kind = row.parts[key].kind or KindOf(c)
        end
    end
    local function entry() return row.entry end
    local show = row.parts["row.show"]
    if show then
        row.toggle = WireToggle(show, function() local e = entry(); return e and RowShown(e) end,
            function(v) local e = entry(); if e then RowSetShown(e, v) end end)
    end
    local scale = row.parts["row.scale"]
    if scale then
        if scale.track or scale.knob or scale.fill then
            row.slider = WireSlider(st, scale, "row.scale", function() local e = entry(); return e and RowScale(e) or 1 end,
                function(v) local e = entry(); if e then RowSetScale(e, v) end end,
                function() local e = entry(); return e and e.label or "" end)
        end
        -- a value text on its own: the mouse wheel changes the size
        for _, lf in ipairs(scale.text or scale.box or {}) do
            if not (scale.track or scale.knob) then
                local hit = Hit(lf, nil, { noFeedback = true })
                hit:EnableMouseWheel(true)
                hit:SetScript("OnMouseWheel", function(_, delta)
                    local e = entry()
                    if e then RowSetScale(e, Snap(RowScale(e) + (delta > 0 and ROW_STEP or -ROW_STEP), ROW_MIN, ROW_MAX, ROW_STEP)) end
                end)
            end
        end
    end
    function row.Refresh()
        local e = row.entry
        if not e then return end
        for key, parts in pairs(row.parts) do
            for part, lfs in pairs(parts) do
                if type(lfs) == "table" then
                    for _, lf in ipairs(lfs) do
                        if lf.sUIteCtlOwned and lf.sUIteFS and not (key == "row.scale" and row.slider) then
                            local label = key == "row.scale" and string.format("%d%%", math.floor(RowScale(e) * 100 + 0.5)) or nil
                            local s = tostring(lf.sUIteRowTemplate or "")
                            s = s:gsub("{row%.label}", function() return tostring(e.label or "") end)
                            s = s:gsub("{value}", function() return label or "" end)
                            s = s:gsub("{setting:([^}]+)}", function(k) return Label(k) end)
                            SetText(lf.sUIteFS, s)
                        end
                    end
                end
            end
        end
        if row.toggle then row.toggle.Refresh() end
        if row.slider then row.slider.Refresh() end
    end
    return row
end

local function RefreshList(st, list)
    local entries = (list.bind == "profiles") and K.ProfileEntries() or K.FrameEntries()
    for i, e in ipairs(entries) do
        local row = list.rows[i]
        if not row then
            row = BuildRow(st, list, i)
            list.rows[i] = row
        end
        row.entry = e
        row.frame:ClearAllPoints()
        row.frame:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(i - 1) * list.rowH)
        row.frame:Show()
        row.Refresh()
    end
    for i = #entries + 1, #list.rows do list.rows[i].frame:Hide() list.rows[i].entry = nil end
    list.content:SetHeight(math.max(list.h, #entries * list.rowH))
    if list.updateBar then list.updateBar() end
    list.entries = entries
end

---------------------------------------------------------------------------
-- Pages and tabs
---------------------------------------------------------------------------
local function ApplyPages(st)
    for lf, page in pairs(st.pageOf) do
        lf.sUIteCtlPageOff = st.page ~= nil and page ~= st.page
        Vis(lf)
    end
    for _, g in ipairs(st.tabs) do
        local active = g.bind == st.page
        for _, lf in ipairs(g.parts.selected or {}) do lf.sUIteCtlPartOff = not active; Vis(lf) end
    end
end

function K.SelectPage(f, page)
    local st = f and f.sUIteCtl
    if not st then return end
    st.page = page
    ApplyPages(st)
    K.CloseMenu()
end

---------------------------------------------------------------------------
-- Attach: f = the parent frame, p = its table
---------------------------------------------------------------------------
function K.Attach(f, layout, p)
    local st = { f = f, layout = layout, p = p, pageOf = {}, groups = {}, order = {}, tabs = {}, refresh = {},
        lists = {}, scrolls = {}, kit = Kit(layout) }
    f.sUIteCtl = st
    attached[#attached + 1] = f

    -- every layer frame with a control
    local items = {}
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        local c = Ctl(lf.sUIteLayerDef)
        if c and KindOf(c) ~= "" then items[#items + 1] = { lf = lf, c = c, l = lf.sUIteLayerDef } end
    end
    -- pages (any layer may carry control.page; a "page" layer is its page's background)
    for _, lf in ipairs(f.sUIteLayerFrames or {}) do
        local c = Ctl(lf.sUIteLayerDef)
        if c then
            local page = Str(c.page)
            if KindOf(c) == "page" then page = Str(c.bind) or page end
            if page then st.pageOf[lf] = page end
        end
    end

    -- A list drawn only as its row (list layers with part "row"/"text", no "box" layer): the list's
    -- box starts at the row and goes down to the bottom of the smallest layer around it on its page.
    local hasBox = {}
    for _, it in ipairs(items) do
        if KindOf(it.c) == "list" and PartOf(it.c) == "box" then hasBox[Str(it.c.bind) or "frames"] = true end
    end
    for _, it in ipairs(items) do
        local bind = Str(it.c.bind) or "frames"
        if KindOf(it.c) == "list" and PartOf(it.c) == "row" and not hasBox[bind] then
            hasBox[bind] = true
            local rx, ry, rw, rh = Box(it.lf)
            local page = st.pageOf[it.lf]
            local best, bestArea
            for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                local l = lf.sUIteLayerDef or {}
                local c = Ctl(l)
                local k = c and KindOf(c) or ""
                local lx, ly, lw, lh = l.x or 0, l.y or 0, l.w or 0, l.h or 0
                if lf ~= it.lf and k ~= "list" and (page == nil or st.pageOf[lf] == nil or st.pageOf[lf] == page)
                    and lx <= rx + 1 and ly <= ry + 1 and lx + lw >= rx + rw - 1 and ly + lh >= ry + rh + 1 then
                    local area = lw * lh
                    if not bestArea or area < bestArea then best, bestArea = l, area end
                end
            end
            local h = best and ((best.y or 0) + (best.h or 0) - ry - 4) or rh * 8
            if h < rh then h = rh end
            local def = { x = rx, y = ry, w = rw, h = h, name = "List " .. bind }
            local host = CreateFrame("Frame", nil, f)
            host.sUIteLayerDef = def
            host:SetPoint("TOPLEFT", f, "TOPLEFT", rx, -ry)
            host:SetSize(rw, h)
            host:SetFrameLevel(it.lf:GetFrameLevel())
            if page then st.pageOf[host] = page end
            items[#items + 1] = { lf = host, l = def, c = { kind = "list", part = "box", bind = bind } }
        end
    end

    -- lists first: their row template layers are not controls of the parent
    local template = {}
    for _, it in ipairs(items) do
        if KindOf(it.c) == "list" and PartOf(it.c) == "box" then
            local x, y, w, h = Box(it.lf)
            local list = { lf = it.lf, bind = Str(it.c.bind) or "frames", x = x, y = y, w = w, h = h,
                template = {}, rows = {} }
            local top, bottom = math.huge, -math.huge
            for _, o in ipairs(items) do
                if o ~= it and not template[o.lf] and Inside(o.l, x, y, w, h) then
                    local b = tostring(o.c.bind or "")
                    local isRow = PartOf(o.c) == "row" or b:sub(1, 4) == "row." or tostring(o.l.text or ""):find("{row.", 1, true)
                    if isRow then
                        template[o.lf] = true
                        o.lf.sUIteCtlTemplate = true
                        Vis(o.lf)
                        table.insert(list.template, o.l)
                        top = math.min(top, o.l.y or 0)
                        bottom = math.max(bottom, (o.l.y or 0) + (o.l.h or 0))
                    end
                end
            end
            -- plain text layers with {row.label} inside the box belong to the row too
            for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                local l = lf.sUIteLayerDef or {}
                if not template[lf] and not Ctl(l) and Inside(l, x, y, w, h)
                    and tostring(l.text or ""):find("{row.", 1, true) then
                    template[lf] = true
                    lf.sUIteCtlTemplate = true
                    Vis(lf)
                    table.insert(list.template, l)
                    top = math.min(top, l.y or 0)
                    bottom = math.max(bottom, (l.y or 0) + (l.h or 0))
                end
            end
            if #list.template > 0 then
                list.rowTop = top
                list.rowH = math.max(8, bottom - top)
                local sf, content, update = MakeScrollArea(f, it.lf, w, h, h, st.kit)
                list.sf, list.content, list.updateBar = sf, content, update
                st.lists[#st.lists + 1] = list
            end
        end
    end

    -- scroll areas: the layers below the box top (same page, inside its width) move into it
    for _, it in ipairs(items) do
        if KindOf(it.c) == "scroll" then
            local sx, sy, sw, sh = Box(it.lf)
            local page = st.pageOf[it.lf] or Str(it.c.bind)
            local members, bottom = {}, sy + sh
            for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                local l = lf.sUIteLayerDef or {}
                local c = Ctl(l)
                local k = c and KindOf(c) or ""
                local okKind = lf ~= it.lf and not template[lf] and k ~= "tab" and k ~= "scroll" and k ~= "page"
                local lx, ly, lw = l.x or 0, l.y or 0, l.w or 0
                local inBox = ly >= sy - 1 and lx >= sx - 1 and lx + lw <= sx + sw + 1
                local member
                if page then
                    member = okKind and inBox and st.pageOf[lf] == page
                else
                    -- no page: everything inside the box's width below its top (not the window's buttons)
                    member = okKind and inBox and tostring(l.kind or ""):lower() ~= "button" and not st.pageOf[lf]
                end
                if member and not lf.sUIteCtlScroll then
                    members[#members + 1] = lf
                    bottom = math.max(bottom, ly + (l.h or 0))
                end
            end
            if #members > 0 then
                local sf, content, update = MakeScrollArea(f, it.lf, sw, sh, bottom - sy + 4, st.kit)
                for _, lf in ipairs(members) do
                    local l = lf.sUIteLayerDef or {}
                    local level = lf:GetFrameLevel()
                    lf:SetParent(content)
                    lf.sUIteCtlOrigin = { sx, sy }
                    lf.sUIteCtlScroll = sf
                    Place(lf, l.x or 0, l.y or 0)
                    lf:SetFrameLevel(level)
                end
                st.scrolls[#st.scrolls + 1] = { sf = sf, content = content, update = update }
            end
        end
    end

    -- groups: the layers of one control (same kind and bind)
    for _, it in ipairs(items) do
        local kind = KindOf(it.c)
        if not template[it.lf] and kind ~= "page" and kind ~= "scroll" and kind ~= "list" then
            local bind = Str(it.c.bind) or ""
            local gk = kind .. "|" .. bind
            local g = st.groups[gk]
            if not g then
                g = { kind = kind, bind = bind, parts = {}, all = {} }
                st.groups[gk] = g
                st.order[#st.order + 1] = g
            end
            local part = PartOf(it.c)
            g.parts[part] = g.parts[part] or {}
            table.insert(g.parts[part], it.lf)
            table.insert(g.all, it.lf)
        end
    end

    -- text parts whose text has tokens are set here
    local function OwnTexts(g, always)
        for _, lf in ipairs(g.parts.text or {}) do
            local tpl = tostring(lf.sUIteLayerDef and lf.sUIteLayerDef.text or "")
            if lf.sUIteFS and (always or tpl:find("{value}", 1, true)) then
                OwnText(lf)
                lf.sUIteCtlOwned = true
            end
        end
    end
    local function TextRefresher(g, whole)
        return function()
            for _, lf in ipairs(g.parts.text or {}) do
                if lf.sUIteCtlOwned then
                    local tpl = tostring(lf.sUIteLayerDef and lf.sUIteLayerDef.text or "")
                    if whole and not tpl:find("{value}", 1, true) then tpl = "{value}" end
                    SetText(lf.sUIteFS, FillTemplate(tpl, g.bind))
                end
            end
        end
    end

    for _, g in ipairs(st.order) do
        local bind = g.bind
        if g.kind == "toggle" and bind ~= "" then
            OwnTexts(g, false)
            local t = WireToggle(g.parts, function() return Get(bind) end, function(v) Set(bind, v) end)
            local texts = TextRefresher(g, false)
            g.Refresh = function() t.Refresh(); texts() end
            g.Click = t.Click
        elseif g.kind == "slider" and bind ~= "" then
            OwnTexts(g, false)
            local sl = WireSlider(st, g.parts, bind, function() return Get(bind) end, function(v) Set(bind, v) end)
            if sl then
                g.Refresh = sl.Refresh
                g.SetFraction, g.Wheel = sl.SetFraction, sl.Wheel
            end
        elseif g.kind == "dropdown" and bind ~= "" then
            OwnTexts(g, true)
            local texts = TextRefresher(g, true)
            local anchor = (g.parts.box and g.parts.box[1]) or g.all[1]
            local function Open()
                K.OpenMenu(anchor, Options(g), Get(bind), function(v) Set(bind, v) end, st.kit, layout)
            end
            for _, lf in ipairs(g.parts.box or {}) do Hit(lf, Open) end
            for _, lf in ipairs(g.parts.arrow or {}) do Hit(lf, Open, { noFeedback = true }) end
            for _, lf in ipairs(g.parts.text or {}) do Hit(lf, Open, { noFeedback = true }) end
            g.Refresh = texts
            g.Open = Open
            g.Options = function() return Options(g) end
        elseif g.kind == "tab" and bind ~= "" then
            st.tabs[#st.tabs + 1] = g
            local function Pick() K.SelectPage(f, bind) end
            for _, lf in ipairs(g.parts.box or {}) do Hit(lf, Pick) end
            for _, lf in ipairs(g.parts.text or {}) do Hit(lf, Pick, { noFeedback = true }) end
            if not g.parts.box and not g.parts.text then
                for _, lf in ipairs(g.parts.selected or {}) do Hit(lf, Pick) end
            end
            g.Click = Pick
        elseif g.kind == "value" and bind ~= "" then
            -- the value of a setting: the whole text, or its {value}
            for _, lf in ipairs(g.all) do
                local tpl = tostring(lf.sUIteLayerDef and lf.sUIteLayerDef.text or "")
                if lf.sUIteFS and not tpl:find("{setting:", 1, true) then
                    OwnText(lf)
                    lf.sUIteCtlOwned = true
                end
            end
            g.Refresh = function()
                for _, lf in ipairs(g.all) do
                    if lf.sUIteCtlOwned then
                        local tpl = tostring(lf.sUIteLayerDef and lf.sUIteLayerDef.text or "")
                        if not tpl:find("{value}", 1, true) then tpl = "{value}" end
                        SetText(lf.sUIteFS, FillTemplate(tpl, bind))
                    end
                end
            end
        end
        if g.Refresh then st.refresh[#st.refresh + 1] = g.Refresh end
    end

    -- the first page: the tab highest up (then leftmost); without tabs the first page met
    local first, fx, fy
    for _, g in ipairs(st.tabs) do
        local lf = (g.parts.box and g.parts.box[1]) or g.all[1]
        local x, y = Box(lf)
        if not first or y < fy or (y == fy and x < fx) then first, fx, fy = g.bind, x, y end
    end
    if not first then
        for _, it in ipairs(items) do
            if st.pageOf[it.lf] then first = st.pageOf[it.lf] break end
        end
    end
    st.page = first
    ApplyPages(st)

    -- Cancel puts back what changed since the window opened
    f:HookScript("OnShow", function()
        K.Snapshot(f)
        K.Refresh(f)
    end)
    f:HookScript("OnHide", function() K.CloseMenu() end)
    K.Refresh(f)
    return st
end

---------------------------------------------------------------------------
-- Refreshing, snapshots and the button actions
---------------------------------------------------------------------------
function K.Refresh(f)
    local st = f and f.sUIteCtl
    if not st then return end
    for _, fn in ipairs(st.refresh) do
        local ok, err = pcall(fn)
        if not ok then S.Debug("Control refresh: " .. tostring(err)) end
    end
    for _, list in ipairs(st.lists) do
        local ok, err = pcall(RefreshList, st, list)
        if not ok then S.Debug("List refresh: " .. tostring(err)) end
    end
    for _, sc in ipairs(st.scrolls) do pcall(sc.update) end
end

function K.RefreshAll()
    for _, f in ipairs(attached) do K.Refresh(f) end
end

local FRAME_TABLES = { "parentHidden", "parentShown", "parentScale", "sectionHidden", "sectionScale" }

function K.Snapshot(f)
    local st = f and f.sUIteCtl
    if not st then return end
    st.snapshot = S.Config and S.Config.Snapshot and S.Config.Snapshot() or nil
    st.frameSnap = {}
    for _, name in ipairs(FRAME_TABLES) do
        local copy = {}
        for k, v in pairs(type(sUIteDB) == "table" and type(sUIteDB[name]) == "table" and sUIteDB[name] or {}) do copy[k] = v end
        st.frameSnap[name] = copy
    end
end

-- The setting keys the controls of a parent show (the selected page's when it has pages).
function K.BoundKeys(f, wholeParent)
    local st = f and f.sUIteCtl
    local keys, seen = {}, {}
    if not st then return keys end
    for _, g in ipairs(st.order) do
        if (g.kind == "toggle" or g.kind == "slider" or g.kind == "dropdown" or g.kind == "value")
            and g.bind ~= "" and g.bind:sub(1, 4) ~= "row." and not seen[g.bind] then
            local onPage = wholeParent or st.page == nil
            if not onPage then
                for _, lf in ipairs(g.all) do
                    local pg = st.pageOf[lf]
                    if pg == nil or pg == st.page then onPage = true break end
                end
            end
            if onPage then
                seen[g.bind] = true
                keys[#keys + 1] = g.bind
            end
        end
    end
    return keys
end

local function Close(f)
    if S.Widgets and S.Widgets.RunAction then
        S.Widgets.RunAction("close", f)
    elseif f and CanToggle(f) then
        f:Hide()
    end
end

-- Button actions for designed windows: reset, ok, cancel, profile:<name>. Returns true when handled.
function K.RunAction(action, f)
    action = tostring(action or "")
    local low = action:lower()
    if f and f.sUIteOwner then f = f.sUIteOwner end
    if low == "reset" then
        local keys = K.BoundKeys(f)
        if S.Config and S.Config.Reset and #keys > 0 then S.Config.Reset(keys) end
        K.Refresh(f)
        return true
    elseif low == "ok" then
        Close(f)
        return true
    elseif low == "cancel" then
        local st = f and f.sUIteCtl
        if st and st.snapshot and S.Config and S.Config.Restore then S.Config.Restore(st.snapshot) end
        if st and st.frameSnap and type(sUIteDB) == "table" and not InCombatLockdown() then
            local changed = false
            for _, name in ipairs(FRAME_TABLES) do
                local now, was = sUIteDB[name] or {}, st.frameSnap[name] or {}
                for k, v in pairs(now) do if was[k] ~= v then changed = true end end
                for k, v in pairs(was) do if now[k] ~= v then changed = true end end
                if changed then
                    local copy = {}
                    for k, v in pairs(was) do copy[k] = v end
                    sUIteDB[name] = copy
                end
            end
            if changed then S.ApplyActive(true) end
        end
        Close(f)
        return true
    elseif low:sub(1, 8) == "profile:" then
        local name = action:sub(9):gsub("^%s+", ""):gsub("%s+$", "")
        if S.Config and S.Config.UseProfile then S.Config.UseProfile(name) end
        K.RefreshAll()
        return true
    end
    return false
end

-- Any setting changed: every control and every {setting:<key>} text follows.
if S.Config and S.Config.OnChange then
    S.Config.OnChange("*", function()
        K.RefreshAll()
        local B = S.Bindings
        for _, w in ipairs(B and B.settingTexts or {}) do B.Update(w) end
    end)
    -- raid.when: the party copy of raid cells, and party frames, switch at once (out of combat)
    S.Config.OnChange("raid.when", function()
        if InCombatLockdown() or not S.Render or not S.Render.ApplyGroupDrivers then return end
        for _, layout in ipairs(S.layouts or {}) do
            if S.IsActive and S.IsActive(layout) then pcall(S.Render.ApplyGroupDrivers, layout) end
        end
    end)
end
