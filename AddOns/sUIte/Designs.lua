-- sUIte: the designs window (/suite designs) and the conflict window (/suite conflicts).
--
-- Designs window: one checkbox per design or layout; several can be in use at once.
-- Conflict window: when two designs in use both provide the same thing (the
-- player frame, the target's health bar, the minimap...), it shows both parents
-- side by side, drawn from their real pictures and scaled down, with a button
-- under each to pick the one to keep. The choice is saved per slot; the other
-- parent is hidden. Until a choice is made, the design turned on first wins.

local S = sUIte
local D = {}
S.Designs = D

local WIDTH, ROW_H = 460, 30
local list, compare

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
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.08, 0.1, 0.95)
    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("TOPRIGHT")
    edge:SetHeight(2)
    edge:SetColorTexture(0.21, 0.65, 0.67, 1)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.title:SetText(titleText)
    local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
    if not ok then close = Button(f, "X", 24, 24) end
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() f:Hide() end)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
    f:Hide()
    return f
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
    c:SetSize(24, 24)
    return c
end

---------------------------------------------------------------------------
-- Designs window
---------------------------------------------------------------------------
local function ConflictCount(layout)
    local n = 0
    for _, c in ipairs(S.conflicts or {}) do
        if c.a.layout == layout or c.b.layout == layout then n = n + 1 end
    end
    return n
end

local function BuildList()
    local f = Window("sUIteDesignsWindow", WIDTH, 200, "sUIte designs")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", 14, -34)
    f.sub:SetWidth(WIDTH - 28)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetText("Tick the designs you want to use. Several can be used at once.")
    f.rows = {}
    f.conflictsButton = Button(f, "Compare conflicts", 150, 24)
    f.conflictsButton:SetScript("OnClick", function() D.ShowConflicts(true) end)
    f.settingsButton = Button(f, "Settings", 100, 24)
    f.settingsButton:SetScript("OnClick", function() if S.Settings then S.Settings.Toggle() end end)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetWidth(WIDTH - 28)
    f.hint:SetJustifyH("LEFT")
    f.hint:SetText("Exported a new design? Restart the game (a /reload is not enough for new files).")
    return f
end

function D.Refresh()
    if not list or not list:IsShown() then return end
    D.Show()
end

function D.Show()
    list = list or BuildList()
    S.ComputeConflicts()
    for i, layout in ipairs(S.layouts) do
        local r = list.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, list)
            r:SetSize(WIDTH - 24, ROW_H - 2)
            r:SetPoint("TOPLEFT", 12, -54 - (i - 1) * ROW_H)
            r.check = Check(r)
            r.check:SetPoint("LEFT", 0, 0)
            r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            r.name:SetPoint("LEFT", r.check, "RIGHT", 4, 0)
            r.name:SetPoint("RIGHT", r, "RIGHT", -150, 0)
            r.name:SetJustifyH("LEFT")
            r.info = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            r.info:SetPoint("RIGHT", -4, 0)
            r.info:SetWidth(146)
            r.info:SetJustifyH("RIGHT")
            list.rows[i] = r
        end
        r.name:SetText(layout.name)
        local info
        local n = S.IsActive(layout) and ConflictCount(layout) or 0
        if n > 0 then
            info = "|cffffb000" .. n .. (n == 1 and " conflict" or " conflicts") .. "|r"
        elseif layout.kind == "design" then
            info = layout.exported and ("exported " .. tostring(layout.exported)) or "design"
        else
            info = "layout addon"
        end
        r.info:SetText(info)
        r.check:SetChecked(S.IsActive(layout))
        r.check:SetScript("OnClick", function(self)
            if not S.SetActive(layout, self:GetChecked() and true or false) then
                self:SetChecked(S.IsActive(layout))
            end
            D.Show()
        end)
        r:Show()
    end
    for i = #S.layouts + 1, #list.rows do list.rows[i]:Hide() end
    local bottom = 54 + #S.layouts * ROW_H
    list.conflictsButton:ClearAllPoints()
    list.conflictsButton:SetPoint("TOPLEFT", 12, -(bottom + 6))
    list.conflictsButton:SetEnabled(#(S.conflicts or {}) > 0)
    list.settingsButton:ClearAllPoints()
    list.settingsButton:SetPoint("LEFT", list.conflictsButton, "RIGHT", 8, 0)
    list.hint:ClearAllPoints()
    list.hint:SetPoint("TOPLEFT", 14, -(bottom + 38))
    list:SetHeight(bottom + 66)
    list:Show()
end

---------------------------------------------------------------------------
-- Conflict window
---------------------------------------------------------------------------
local PANEL_W, PANEL_H = 320, 220

local function MakeSide(f, anchorX)
    local s = {}
    s.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    s.head:SetPoint("TOPLEFT", anchorX, -86)
    s.head:SetWidth(PANEL_W)
    s.head:SetJustifyH("CENTER")
    s.box = CreateFrame("Frame", nil, f)
    s.box:SetSize(PANEL_W, PANEL_H)
    s.box:SetPoint("TOPLEFT", anchorX, -106)
    s.box:SetClipsChildren(true)
    local bg = s.box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.02, 0.03, 0.04, 1)
    s.pick = Button(f, "Use this one", 160, 26)
    s.pick:SetPoint("TOP", s.box, "BOTTOM", 0, -8)
    s.state = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.state:SetPoint("TOP", s.pick, "BOTTOM", 0, -4)
    return s
end

local function BuildCompare()
    local f = Window("sUIteConflictWindow", PANEL_W * 2 + 48, PANEL_H + 200, "Two designs want the same frame")
    f.what = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.what:SetPoint("TOPLEFT", 14, -40)
    f.what:SetWidth(PANEL_W * 2 + 20)
    f.what:SetJustifyH("LEFT")
    f.counter = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.counter:SetPoint("TOPLEFT", 14, -62)
    f.left = MakeSide(f, 16)
    f.right = MakeSide(f, PANEL_W + 32)
    f.prev = Button(f, "<", 30, 22)
    f.prev:SetPoint("BOTTOMLEFT", 12, 12)
    f.nextB = Button(f, ">", 30, 22)
    f.nextB:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.later = Button(f, "Decide later", 120, 22)
    f.later:SetPoint("BOTTOMRIGHT", -12, 12)
    f.later:SetScript("OnClick", function() f:Hide() end)
    f.prev:SetScript("OnClick", function() f.index = f.index - 1; D.DrawConflict() end)
    f.nextB:SetScript("OnClick", function() f.index = f.index + 1; D.DrawConflict() end)
    f:SetScript("OnHide", function() S.Render.HidePreviews() end)
    return f
end

local function Describe(entry)
    return "|cff36a6aa" .. tostring(entry.layout.name) .. "|r\n" .. tostring(entry.p.name or entry.p.id or "?")
end

function D.DrawConflict()
    local f = compare
    local items = f.items
    if #items == 0 then f:Hide() return end
    if f.index < 1 then f.index = #items elseif f.index > #items then f.index = 1 end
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
        s.state:SetText(winning and (c.resolved and "|cff36a6aaIn use (your choice)|r" or "|cffffb000In use for now|r") or "Hidden")
        s.pick:SetEnabled(not (winning and c.resolved))
        s.pick:SetScript("OnClick", function()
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
