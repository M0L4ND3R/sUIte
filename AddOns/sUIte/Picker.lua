-- sUIte: the layout picker window (/suite layouts): use only one design or layout.
-- Lists every layout the game loaded: the presets and every folder exported
-- from sUIte Designer. Clicking one switches to it right away.

local S = sUIte
local P = {}
S.Picker = P

local ROW_H, WIDTH = 30, 340
local frame

local function MakeButton(parent)
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if ok and b then return b end
    -- Fallback if the template is missing: a plain button with a label.
    b = CreateFrame("Button", nil, parent)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.16, 0.2, 0.25, 1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.21, 0.65, 0.67, 0.35)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("CENTER")
    b:SetFontString(fs)
    return b
end

local function Build()
    local f = CreateFrame("Frame", "sUIteLayoutPicker", UIParent)
    f:SetSize(WIDTH, 120)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.08, 0.1, 0.13, 0.95)
    local line = f:CreateTexture(nil, "BORDER")
    line:SetPoint("TOPLEFT")
    line:SetPoint("TOPRIGHT")
    line:SetHeight(2)
    line:SetColorTexture(0.21, 0.65, 0.67, 1)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -12)
    title:SetText("sUIte layouts")

    local close = MakeButton(f)
    close:SetSize(24, 22)
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetText("X")
    close:SetScript("OnClick", function() f:Hide() end)

    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetWidth(WIDTH - 24)
    f.hint:SetText("Click one to use only that design. /suite designs lets you use several at once. Exported a new one? Restart the game.")
    f.buttons = {}

    -- Escape closes the window.
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "sUIteLayoutPicker") end
    f:Hide()
    return f
end

function P.Show()
    frame = frame or Build()
    for i, layout in ipairs(S.layouts) do
        local b = frame.buttons[i]
        if not b then
            b = MakeButton(frame)
            b:SetSize(WIDTH - 40, ROW_H - 4)
            b:SetPoint("TOP", 0, -42 - (i - 1) * ROW_H)
            frame.buttons[i] = b
        end
        local inUse = S.IsActive(layout)
        b:SetText(layout.name .. (inUse and "  (in use)" or ""))
        b:SetEnabled(true)
        b:SetScript("OnClick", function()
            frame:Hide()
            S.SwitchLayout(layout)
        end)
        b:Show()
    end
    for i = #S.layouts + 1, #frame.buttons do frame.buttons[i]:Hide() end

    local listBottom = 42 + #S.layouts * ROW_H
    frame.hint:ClearAllPoints()
    frame.hint:SetPoint("TOP", 0, -(listBottom + 4))
    frame:SetHeight(listBottom + 40)
    frame:Show()
end
