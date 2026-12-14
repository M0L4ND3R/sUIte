-- sUIte: the design chooser (/suite designs) and the conflict window (/suite conflicts).
--
-- Design chooser (sUIte 0.6.0): opens at login when several designs are installed and the
-- character hasn't chosen yet (or a new design appeared). Two ways:
--   * "One whole UI": pick a design; every parent of every other design is off.
--   * "Per widget": one row per slot (S.ChoiceRows: player frame, buffs, quest tracker, the
--     meter, each action bar, each window skin...): pick the design that provides it, or none.
--     A design's packs (export `packs`: UF Pack, Action Bar Pack...) fill their rows in one click.
-- The choice is saved per character (S.SetChoice). Parents that lose are fully unloaded.
-- Conflict window: two designs in use providing the same thing (only possible for slots no one
-- has picked yet) side by side, from their real pictures, with a button under each.
-- Everything is drawn with the style kit (S.Style) or its flat look: no Blizzard templates.

local S = sUIte
local D = {}
S.Designs = D

local FONT = "Fonts\\FRIZQT__.TTF"
local compare, chooser

---------------------------------------------------------------------------
-- Kit helpers
---------------------------------------------------------------------------
local function Kit()
    local Y = S.Style
    if not Y then return nil end
    local ok, kit = pcall(Y.Active)
    if ok and kit then return kit end
    for _, l in ipairs(S.layouts) do
        if type(l.style) == "table" and Y.Get then
            local ok2, k = pcall(Y.Get, l)
            if ok2 and k then return k end
        end
    end
    return nil
end

-- Kit art for `part` over `frame` (S.Style.Apply: the kit's, or its flat look), else a plain colour.
local function Art(frame, part, kit, opts, r, g, b, a)
    if S.Style and S.Style.Apply then
        local ok, art = pcall(S.Style.Apply, frame, part, kit, opts)
        if ok and art then
            if frame.sUIteFlat then frame.sUIteFlat:Hide() end
            return art
        end
    end
    if not frame.sUIteFlat then
        frame.sUIteFlat = frame:CreateTexture(nil, "BACKGROUND")
        frame.sUIteFlat:SetAllPoints(frame)
    end
    frame.sUIteFlat:SetColorTexture(r or 0.06, g or 0.08, b or 0.1, a or 0.95)
    frame.sUIteFlat:Show()
    return nil
end

local function Color(kit, which)
    if S.Style and S.Style.Color then return S.Style.Color(kit, which) end
    if which == "accent" then return 0.21, 0.65, 0.67, 1 end
    if which == "muted" then return 0.58, 0.63, 0.69, 1 end
    return 0.92, 0.94, 0.96, 1
end

local function Text(parent, size, which, kit)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    if not fs:SetFont(FONT, size or 12, "") then fs:SetFont(FONT, size or 12, "") end
    fs:SetJustifyH("LEFT")
    if S.Style and S.Style.StyleText then pcall(S.Style.StyleText, fs, kit, which or "text", size)
    else fs:SetTextColor(Color(kit, which or "text")) end
    fs.sUIteWhich, fs.sUIteSize = which or "text", size or 12
    return fs
end

local function Restyle(fs, kit, which)
    if S.Style and S.Style.StyleText then pcall(S.Style.StyleText, fs, kit, which or fs.sUIteWhich, fs.sUIteSize)
    else fs:SetTextColor(Color(kit, which or fs.sUIteWhich)) end
end

-- A push button: kit `button` (+ `button.hover`), or a flat one. part = "tab" for tabs.
local function Button(parent, text, w, h, onClick, part)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
    b.text = Text(b, math.max(10, math.min(13, math.floor(h * 0.48))), "text")
    b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.text:SetJustifyH("CENTER")
    b.text:SetText(text or "")
    b.part = part or "button"
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.08)
    b.SetLabel = function(self, t) self.text:SetText(t or "") end
    b.Skin = function(self, kit, selected)
        local p = self.part
        if p == "tab" and selected then p = "tab.selected" end
        Art(self, p, kit, nil, 0.16, 0.19, 0.23, 0.95)
        if self.sUIteSelectedArt == nil and p == "tab.selected" then self.sUIteSelectedArt = true end
        Restyle(self.text, kit, selected and "accent" or (self.disabled and "muted" or "text"))
    end
    b.SetOn = function(self, on)
        self.disabled = not on
        if self.SetEnabled then self:SetEnabled(on and true or false) end
        self:SetAlpha(on and 1 or 0.5)
    end
    b:SetScript("OnClick", function(self) if onClick and not self.disabled then onClick(self) end end)
    return b
end

local function Window(name, w, h, titleText)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f.titleBar = CreateFrame("Frame", nil, f)
    f.titleBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.titleBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    f.titleBar:SetHeight(34)
    f.titleBar:SetSize(w, 34)
    f.title = Text(f.titleBar, 15, "accent")
    f.title:SetPoint("LEFT", f.titleBar, "LEFT", 14, 0)
    f.title:SetText(titleText)
    f.close = Button(f, "x", 24, 24, function() f:Hide() end)
    f.close.part = "close"
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -5)
    f.close:SetFrameLevel(f:GetFrameLevel() + 10)
    f.Skin = function(self, kit)
        Art(self, "panel", kit, nil, 0.06, 0.08, 0.1, 0.95)
        Art(self.titleBar, "titlebar", kit, nil, 0.1, 0.13, 0.16, 1)
        Restyle(self.title, kit, "accent")
        self.close:Skin(kit)
        self.close.text:SetShown(not (S.Style and S.Style.Art and S.Style.Art(self.close, "close")))
    end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
    f:Hide()
    return f
end

---------------------------------------------------------------------------
-- The design chooser
---------------------------------------------------------------------------
local CW, CH, ROW = 600, 520, 26
local LIST_TOP, LIST_BOTTOM = 108, 52

local function DesignInfo(l)
    local packs = S.PacksOf(l)
    local n = 0
    for _, pk in ipairs(packs) do if tostring(pk.kind or "") ~= "UI" then n = n + 1 end end
    local s = l.kind == "design" and (l.exported and ("exported " .. tostring(l.exported)) or "design") or "layout addon"
    if n > 0 then s = s .. ", " .. n .. (n == 1 and " pack" or " packs") end
    return s
end

-- The draft the player edits (applied with "Use").
local function NewDraft()
    local c = S.Choice()
    local d = { mode = c and c.mode or "ui", ui = c and c.ui, slots = {} }
    if c and type(c.slots) == "table" then for k, v in pairs(c.slots) do d.slots[k] = v end end
    if not d.ui or not S.LayoutByKey(d.ui) then
        for _, l in ipairs(S.layouts) do if S.IsActive(l) then d.ui = l.key break end end
    end
    -- per widget, rows not chosen yet: the design in use that provides it, else the first one
    for _, r in ipairs(S.ChoiceRows()) do
        if d.slots[r.slot] == nil then
            local pick
            for _, e in ipairs(r.providers) do
                if S.IsActive(e.layout) and not e.p.sUIteUnchosen and not e.p.sUIteSuppressed and not pick then pick = e.layout.key end
            end
            d.slots[r.slot] = pick or (r.providers[1] and r.providers[1].layout.key) or "none"
        end
    end
    return d
end

local function ProviderName(key)
    if key == "none" then return "None" end
    local l = S.LayoutByKey(key)
    return l and l.name or "None"
end

-- Every slot a pack's parents provide (for the one-click pack buttons).
function D.PackSlots(layout, pack)
    local ids = {}
    for _, id in ipairs(type(pack.parents) == "table" and pack.parents or {}) do ids[tostring(id)] = true end
    local slots = {}
    for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
        if ids[tostring(p.id or p.name or "?")] then
            for _, s in ipairs(S.MainSlots(layout, p)) do slots[#slots + 1] = s end
        end
    end
    return slots
end

local function BuildChooser()
    local f = Window("sUIteDesignChooser", CW, CH, "Choose your design")
    f.sub = Text(f, 11, "muted")
    f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -42)
    f.sub:SetWidth(CW - 32)
    f.tabUI = Button(f, "Use one whole UI", 180, 26, function() f.draft.mode = "ui"; D.DrawChooser() end, "tab")
    f.tabUI:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -70)
    f.tabWidget = Button(f, "Choose per widget", 180, 26, function() f.draft.mode = "widget"; D.DrawChooser() end, "tab")
    f.tabWidget:SetPoint("LEFT", f.tabUI, "RIGHT", 6, 0)
    -- the list (clipped, mouse wheel scrolls)
    f.clip = CreateFrame("Frame", nil, f)
    f.clip:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -LIST_TOP)
    f.clip:SetSize(CW - 28, CH - LIST_TOP - LIST_BOTTOM)
    f.clip:SetClipsChildren(true)
    f.clip:EnableMouseWheel(true)
    f.content = CreateFrame("Frame", nil, f.clip)
    f.content:SetPoint("TOPLEFT", f.clip, "TOPLEFT", 0, 0)
    f.content:SetSize(CW - 28, 10)
    f.scroll = 0
    f.clip:SetScript("OnMouseWheel", function(_, delta)
        local max = math.max(0, (f.contentH or 0) - (CH - LIST_TOP - LIST_BOTTOM))
        f.scroll = math.max(0, math.min(max, f.scroll - delta * ROW * 2))
        f.content:ClearAllPoints()
        f.content:SetPoint("TOPLEFT", f.clip, "TOPLEFT", 0, f.scroll)
    end)
    f.rows = {}
    f.use = Button(f, "Use", 120, 28, function() D.ApplyDraft() end)
    f.use:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    f.later = Button(f, "Later", 100, 28, function() f:Hide() end)
    f.later:SetPoint("RIGHT", f.use, "LEFT", -8, 0)
    f.hint = Text(f, 10, "muted")
    f.hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 20)
    f.hint:SetWidth(CW - 290)
    f.hint:SetText("Exported a new design? Restart the game (a /reload is not enough for new files).")
    return f
end

local function Row(i)
    local f = chooser
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, f.content)
    r:SetSize(CW - 40, ROW - 2)
    if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp") end
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(10, 10)
    r.mark:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.label = Text(r, 12, "text")
    r.label:SetPoint("LEFT", r, "LEFT", 22, 0)
    r.label:SetWidth(260)
    r.info = Text(r, 11, "muted")
    r.info:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.info:SetWidth(280)
    r.info:SetJustifyH("RIGHT")
    r.pick = Button(r, "", 210, ROW - 4)
    r.pick:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(r)
    hl:SetColorTexture(1, 1, 1, 0.05)
    f.rows[i] = r
    return r
end

function D.DrawChooser()
    local f = chooser
    local kit = Kit()
    f:Skin(kit)
    local d = f.draft
    local ui = d.mode ~= "widget"
    f.tabUI:Skin(kit, ui)
    f.tabWidget:Skin(kit, not ui)
    f.use:Skin(kit)
    f.later:Skin(kit)
    Restyle(f.sub, kit, "muted")
    Restyle(f.hint, kit, "muted")
    local newOnes = {}
    local c = S.Choice()
    for _, l in ipairs(S.layouts) do
        if c and not (type(c.known) == "table" and c.known[l.key]) then newOnes[#newOnes + 1] = l.name end
    end
    local sub = ui and "Pick one design: every frame of the other designs is turned off."
        or "Pick the design that provides each frame (or none). Packs fill their rows in one click."
    if #newOnes > 0 then sub = "New: " .. table.concat(newOnes, ", ") .. ". " .. sub end
    f.sub:SetText(sub)
    local ar, ag, ab = Color(kit, "accent")
    local n, y = 0, 0
    local function nextRow()
        n = n + 1
        local r = Row(n)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
        y = y + ROW
        r:Show()
        r.pick:Hide()
        r.info:Show()
        r.mark:Show()
        Restyle(r.label, kit, "text")
        Restyle(r.info, kit, "muted")
        return r
    end
    if ui then
        for _, l in ipairs(S.layouts) do
            local r = nextRow()
            local chosen = d.ui == l.key
            r.label:SetText(l.name)
            Restyle(r.label, kit, chosen and "accent" or "text")
            r.info:SetText(DesignInfo(l))
            r.mark:SetColorTexture(ar, ag, ab, chosen and 1 or 0.2)
            r:SetScript("OnClick", function() d.ui = l.key; D.DrawChooser() end)
        end
    else
        -- packs: one click fills their rows
        for _, l in ipairs(S.layouts) do
            for _, pk in ipairs(S.PacksOf(l)) do
                local r = nextRow()
                r.mark:Hide()
                r.label:SetText(tostring(pk.name or pk.id or "Pack"))
                r.info:Hide()
                r.pick:Show()
                r.pick:SetLabel("Use " .. tostring(pk.kind or "pack") .. " of " .. l.name)
                r.pick:Skin(kit)
                r.pick:SetScript("OnClick", function()
                    for _, s in ipairs(D.PackSlots(l, pk)) do d.slots[s] = l.key end
                    D.DrawChooser()
                end)
                r:SetScript("OnClick", nil)
            end
        end
        y = y + 6
        for _, row in ipairs(S.ChoiceRows()) do
            local r = nextRow()
            r.mark:SetColorTexture(ar, ag, ab, d.slots[row.slot] ~= "none" and 0.9 or 0.15)
            r.label:SetText(row.label)
            r.info:Hide()
            r.pick:Show()
            r.pick:SetLabel(ProviderName(d.slots[row.slot] or "none"))
            r.pick:Skin(kit)
            local items = {}
            for _, e in ipairs(row.providers) do items[#items + 1] = { value = e.layout.key, label = e.layout.name } end
            items[#items + 1] = { value = "none", label = "None" }
            r.pick:SetScript("OnClick", function(self)
                local function pick(v) d.slots[row.slot] = v; D.DrawChooser() end
                if S.Controls and S.Controls.OpenMenu then
                    S.Controls.OpenMenu(self, items, d.slots[row.slot], pick, kit, nil)
                else
                    -- no menu: cycle through the choices
                    local cur = 1
                    for i, it in ipairs(items) do if it.value == d.slots[row.slot] then cur = i end end
                    pick(items[cur % #items + 1].value)
                end
            end)
            r:SetScript("OnClick", nil)
        end
    end
    for i = n + 1, #f.rows do f.rows[i]:Hide() end
    f.contentH = y
    f.content:SetHeight(math.max(10, y))
    local max = math.max(0, y - (CH - LIST_TOP - LIST_BOTTOM))
    if f.scroll > max then f.scroll = max end
    f.content:ClearAllPoints()
    f.content:SetPoint("TOPLEFT", f.clip, "TOPLEFT", 0, f.scroll)
    f.use:SetOn(not InCombatLockdown())
end

-- Saves the draft (one whole UI, or per widget) and uses it.
function D.ApplyDraft()
    local f = chooser
    if not f then return false end
    if InCombatLockdown() then S.Print("You can't change designs in combat.") return false end
    local d = f.draft
    local c
    if d.mode == "widget" then
        c = { mode = "widget", slots = {} }
        for k, v in pairs(d.slots) do c.slots[k] = v end
    else
        c = { mode = "ui", ui = d.ui }
    end
    S.SetChoice(c)
    f:Hide()
    if d.mode == "widget" then
        S.Print("Saved: frames chosen per widget. Type /suite designs to change it.")
    else
        local l = S.LayoutByKey(d.ui)
        S.Print("Now using '" .. tostring(l and l.name or "?") .. "'. Type /suite designs to change it.")
    end
    return true
end

-- Opens the chooser (fresh draft from the saved choice).
function D.ShowChooser()
    if #S.layouts == 0 then return end
    chooser = chooser or BuildChooser()
    chooser.draft = NewDraft()
    chooser.scroll = 0
    D.DrawChooser()
    chooser:Show()
end
D.Show = D.ShowChooser   -- (older callers: /suite designs used to open a checkbox list)
D.chooser = function() return chooser end

function D.Refresh()
    if chooser and chooser:IsShown() then D.DrawChooser() end
end

---------------------------------------------------------------------------
-- Conflict window
---------------------------------------------------------------------------
local PANEL_W, PANEL_H = 320, 220

local function MakeSide(f, anchorX)
    local s = {}
    s.head = Text(f, 12, "text")
    s.head:SetPoint("TOPLEFT", f, "TOPLEFT", anchorX, -86)
    s.head:SetWidth(PANEL_W)
    s.head:SetJustifyH("CENTER")
    s.box = CreateFrame("Frame", nil, f)
    s.box:SetSize(PANEL_W, PANEL_H)
    s.box:SetPoint("TOPLEFT", f, "TOPLEFT", anchorX, -106)
    s.box:SetClipsChildren(true)
    local bg = s.box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.02, 0.03, 0.04, 1)
    s.pick = Button(f, "Use this one", 160, 26)
    s.pick:SetPoint("TOP", s.box, "BOTTOM", 0, -8)
    s.state = Text(f, 11, "text")
    s.state:SetPoint("TOP", s.pick, "BOTTOM", 0, -4)
    return s
end

local function BuildCompare()
    local f = Window("sUIteConflictWindow", PANEL_W * 2 + 48, PANEL_H + 200, "Two designs want the same frame")
    f.what = Text(f, 12, "text")
    f.what:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -40)
    f.what:SetWidth(PANEL_W * 2 + 20)
    f.counter = Text(f, 11, "muted")
    f.counter:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -62)
    f.left = MakeSide(f, 16)
    f.right = MakeSide(f, PANEL_W + 32)
    f.prev = Button(f, "<", 30, 22, function() f.index = f.index - 1; D.DrawConflict() end)
    f.prev:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    f.nextB = Button(f, ">", 30, 22, function() f.index = f.index + 1; D.DrawConflict() end)
    f.nextB:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.later = Button(f, "Decide later", 120, 22, function() f:Hide() end)
    f.later:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)
    f:SetScript("OnHide", function() S.Render.HidePreviews() end)
    return f
end

local function Describe(entry)
    return tostring(entry.layout.name) .. "\n" .. tostring(entry.p.name or entry.p.id or "?")
end

function D.DrawConflict()
    local f = compare
    local items = f.items
    if #items == 0 then f:Hide() return end
    if f.index < 1 then f.index = #items elseif f.index > #items then f.index = 1 end
    local kit = Kit()
    f:Skin(kit)
    for _, b in ipairs({ f.prev, f.nextB, f.later, f.left.pick, f.right.pick }) do b:Skin(kit) end
    local c = items[f.index]
    local labels = {}
    for _, slot in ipairs(c.slots) do labels[#labels + 1] = S.SlotLabel(slot) end
    f.what:SetText("Both provide: " .. table.concat(labels, ", ") .. ". Pick the one to keep; the other is hidden.")
    f.counter:SetText(#items > 1 and ("Conflict " .. f.index .. " of " .. #items) or "")
    f.prev:SetShown(#items > 1)
    f.nextB:SetShown(#items > 1)
    S.Render.HidePreviews()
    for side, entry in pairs({ left = c.a, right = c.b }) do
        local s = f[side]
        s.head:SetText(Describe(entry))
        local ok, err = pcall(S.Render.Preview, entry.layout, entry.p, s.box, PANEL_W - 16, PANEL_H - 16)
        if not ok then S.Debug("Preview failed: " .. tostring(err)) end
        local winning = c.winner == entry
        s.state:SetText(winning and (c.resolved and "In use (your choice)" or "In use for now") or "Hidden")
        Restyle(s.state, kit, winning and "accent" or "muted")
        s.pick:SetOn(not (winning and c.resolved))
        s.pick:SetScript("OnClick", function(self)
            if self.disabled then return end
            if InCombatLockdown() then S.Print("You can't change designs in combat.") return end
            S.ChooseWinner(c, entry)
            S.ComputeConflicts()
            -- move on to the next conflict that still needs a choice
            local keep = {}
            for _, other in ipairs(S.conflicts) do
                if f.all or not other.resolved then keep[#keep + 1] = other end
            end
            f.items = keep
            if #keep == 0 then
                f:Hide()
                S.Print("Choice saved. Type /suite conflicts to change it.")
                return
            end
            D.DrawConflict()
        end)
    end
    f:Show()
end

-- all = true: show every conflict (also those already decided); else only undecided ones.
function D.ShowConflicts(all)
    S.ComputeConflicts()
    local items = {}
    for _, c in ipairs(S.conflicts or {}) do
        if all or not c.resolved then items[#items + 1] = c end
    end
    if #items == 0 then
        if all then S.Print("The designs in use don't conflict.") end
        return
    end
    compare = compare or BuildCompare()
    compare.items, compare.index, compare.all = items, 1, all and true or false
    D.DrawConflict()
end
