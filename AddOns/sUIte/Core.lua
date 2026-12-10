-- sUIte: runs UI layouts exported from sUIte Designer.
-- Core: global API, saved settings, start-up, scaling and slash commands.

local ADDON_NAME = ...

sUIte = sUIte or {}
local S = sUIte

S.VERSION = "0.1.0"
S.FORMAT = 1                      -- newest layout format this addon understands
S.DESIGN_W, S.DESIGN_H = 1920, 1080
S.layouts = {}                    -- registered layouts, in load order
S.parents = {}                    -- the parent frames of the layout in use
S.built = false

local PREFIX = "|cff36a6aasUIte|r: "

function S.Print(msg)
    print(PREFIX .. tostring(msg))
end

local warned = {}
function S.Warn(key, msg)
    if warned[key] then return end
    warned[key] = true
    print(PREFIX .. "|cffffb000" .. tostring(msg) .. "|r")
end

function S.Debug(msg)
    if sUIteDB and sUIteDB.debug then
        print(PREFIX .. "|cff8b9aa6" .. tostring(msg) .. "|r")
    end
end

---------------------------------------------------------------------------
-- Public API, called by exported layout addons:
--     sUIte.RegisterLayout((...), { format = 1, parents = { ... } })
-- The first argument is the layout addon's folder name; inside a layout
-- addon's Lua file, (...) gives exactly that.
---------------------------------------------------------------------------
function S.RegisterLayout(folder, layout)
    if type(folder) ~= "string" or type(layout) ~= "table" then
        error("Usage: sUIte.RegisterLayout(addonFolderName, layoutTable)", 2)
    end
    local fmt = tonumber(layout.format) or 0
    if fmt < 1 or fmt > S.FORMAT then
        S.Warn("fmt:" .. folder, folder .. " uses layout format " .. tostring(layout.format)
            .. ", but this version of sUIte understands format 1 to " .. S.FORMAT .. ". Please update sUIte.")
        return
    end
    layout.folder = folder
    -- One addon folder may hold several layouts (presets); each needs its own id.
    layout.key = layout.id and (folder .. ":" .. tostring(layout.id)) or folder
    layout.name = layout.name or layout.id or folder
    for _, other in ipairs(S.layouts) do
        if other.key == layout.key then
            S.Warn("dup:" .. layout.key, folder .. " registers two layouts with the same id. Give each one its own id.")
            return
        end
    end
    S.layouts[#S.layouts + 1] = layout
    -- Only one layout is shown at a time. A late layout is used only if none is shown yet.
    if S.built and not S.activeLayout and not InCombatLockdown() then
        S.Activate(layout)
    end
end

-- The layout the player picked with /suite layouts, or the first one loaded.
function S.ChooseLayout()
    for _, layout in ipairs(S.layouts) do
        if layout.key == sUIteDB.active then return layout end
    end
    return S.layouts[1]
end

---------------------------------------------------------------------------
-- Root frame: a 1920x1080 "design screen" scaled to fit the game window.
---------------------------------------------------------------------------
local function UpdateRootScale()
    local root = S.root
    if not root then return end
    if InCombatLockdown() then
        -- The root holds secure unit buttons, so it can't be rescaled in combat.
        S.pendingScale = true
        return
    end
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    root:SetScale(math.min(w / S.DESIGN_W, h / S.DESIGN_H))
end

function S.BuildLayout(layout)
    if layout.built then return end
    if InCombatLockdown() then
        S.pendingBuild = true
        return
    end
    local ok, err = pcall(S.Render.Layout, layout)
    if not ok then
        S.Warn("layout:" .. layout.folder, "Could not build layout '" .. layout.name .. "': " .. tostring(err))
    end
    layout.built = true
end

-- Makes `layout` the one on screen, right away and without reloading the UI.
-- Not possible in combat, because unit frames are secure frames.
function S.Activate(layout)
    if InCombatLockdown() then return false end
    local old = S.activeLayout
    if S.unlocked then S.Render.SetUnlocked(false, true) end
    if old and old ~= layout then S.Render.HideLayout(old) end
    S.Render.RestoreBlizzard()
    S.activeLayout = layout
    sUIteDB.active = layout.key
    if layout.built then
        S.Render.ShowLayout(layout)
    else
        S.BuildLayout(layout)
    end
    S.parents = layout.frames or {}
    S.Render.HideReplaced(layout)
    pcall(S.Bindings.RefreshAll)
    return true
end

function S.TryBuild()
    if InCombatLockdown() then
        S.pendingBuild = true
        S.Print("You are in combat. Your layout will appear when combat ends.")
        return
    end
    S.pendingBuild = false

    if not S.root then
        S.root = CreateFrame("Frame", "sUIteRoot", UIParent)
        S.root:SetSize(S.DESIGN_W, S.DESIGN_H)
        S.root:SetPoint("CENTER")
    end
    UpdateRootScale()
    S.built = true

    if #S.layouts == 0 then
        S.Print("No layout found. Export one from sUIte Designer and put its folder in Interface\\AddOns.")
        return
    end
    local layout = S.ChooseLayout()
    local firstTime = sUIteDB.active == nil
    S.Activate(layout)

    -- Tell the player about layouts they haven't seen before.
    sUIteDB.seen = sUIteDB.seen or {}
    if #S.layouts > 1 then
        if firstTime then
            S.Print("Using '" .. layout.name .. "'. Type /suite layouts to choose another one.")
        else
            for _, l in ipairs(S.layouts) do
                if not sUIteDB.seen[l.key] then
                    S.Print("New layout found: '" .. l.name .. "'. Type /suite layouts to use it.")
                end
            end
        end
    end
    for _, l in ipairs(S.layouts) do sUIteDB.seen[l.key] = true end

    pcall(S.Bindings.DetectPercentScale)
    S.Bindings.RefreshAll()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UI_SCALE_CHANGED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            sUIteDB = sUIteDB or {}
            sUIteDB.offsets = sUIteDB.offsets or {}
            if sUIteDB.hideBlizzard == nil then sUIteDB.hideBlizzard = true end
        end
    elseif event == "PLAYER_LOGIN" then
        S.TryBuild()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if S.pendingBuild then S.TryBuild() end
        if S.pendingScale then
            S.pendingScale = false
            UpdateRootScale()
        end
    else -- UI_SCALE_CHANGED, DISPLAY_SIZE_CHANGED
        UpdateRootScale()
    end
end)

---------------------------------------------------------------------------
-- Slash commands: /suite
---------------------------------------------------------------------------
-- Switches to another layout, right away.
function S.SwitchLayout(layout)
    if layout == S.activeLayout then
        S.Print("'" .. layout.name .. "' is already in use.")
        return
    end
    if InCombatLockdown() then
        S.Print("You can't switch layouts in combat.")
        return
    end
    if S.Activate(layout) then
        S.Print("Now using '" .. layout.name .. "'. Type /suite unlock to see and move its frames.")
    else
        S.Print("Could not switch right now. Try again out of combat.")
    end
end

local HELP = {
    "|cff36a6aa/suite layouts|r - open a window to choose your layout",
    "|cff36a6aa/suite list|r - list the layouts in chat",
    "|cff36a6aa/suite list <number or name>|r - switch to that layout",
    "|cff36a6aa/suite unlock|r - move frames with the mouse",
    "|cff36a6aa/suite lock|r - stop moving frames",
    "|cff36a6aa/suite reset|r - put every frame back where it was designed",
    "|cff36a6aa/suite blizzard|r - show or hide the default Blizzard frames your layout replaces",
    "|cff36a6aa/suite debug|r - turn extra messages on or off",
}

SLASH_SUITE1 = "/suite"
SlashCmdList.SUITE = function(msg)
    msg = msg or ""
    local cmd = msg:lower():match("^%s*(%S*)")
    if cmd == "unlock" then
        S.Render.SetUnlocked(true)
    elseif cmd == "lock" then
        S.Render.SetUnlocked(false)
    elseif cmd == "reset" then
        if InCombatLockdown() then S.Print("You can't do that in combat.") return end
        wipe(sUIteDB.offsets)
        for _, f in ipairs(S.parents) do S.Render.Position(f) end
        S.Print("All frames are back in their designed places.")
    elseif cmd == "layouts" or cmd == "layout" then
        if #S.layouts == 0 then S.Print("No layouts loaded.") return end
        if not (S.Picker and pcall(S.Picker.Show)) then SlashCmdList.SUITE("list") end
    elseif cmd == "list" or cmd == "preset" or cmd == "presets" then
        if #S.layouts == 0 then S.Print("No layouts loaded.") return end
        local arg = (msg:match("^%s*%S+%s+(.-)%s*$") or ""):lower()
        if arg == "" then
            S.Print("Layouts you can choose:")
            for i, layout in ipairs(S.layouts) do
                local mark = layout == S.activeLayout and " |cff36a6aa<- in use|r" or ""
                print("   " .. i .. ". " .. layout.name .. "  |cff8b9aa6(" .. layout.folder .. ")|r" .. mark)
            end
            print("   Type |cff36a6aa/suite list 2|r to switch, or |cff36a6aa/suite layouts|r for a window.")
            return
        end
        local pick = S.layouts[tonumber(arg) or 0]
        if not pick then
            for _, layout in ipairs(S.layouts) do
                if layout.name:lower() == arg or tostring(layout.id or ""):lower() == arg then pick = layout end
            end
        end
        if not pick then S.Print("No layout called '" .. arg .. "'. Type /suite list to see them all.") return end
        S.SwitchLayout(pick)
    elseif cmd == "blizzard" then
        if InCombatLockdown() then S.Print("You can't do that in combat.") return end
        sUIteDB.hideBlizzard = not sUIteDB.hideBlizzard
        S.Render.RestoreBlizzard()
        if S.activeLayout then S.Render.HideReplaced(S.activeLayout) end
        S.Print("The Blizzard frames your layout replaces are now "
            .. (sUIteDB.hideBlizzard and "hidden." or "shown."))
    elseif cmd == "debug" then
        sUIteDB.debug = not sUIteDB.debug
        S.Print("Debug messages " .. (sUIteDB.debug and "on." or "off."))
    else
        S.Print("version " .. S.VERSION .. ". Commands:")
        for _, line in ipairs(HELP) do print("   " .. line) end
    end
end
