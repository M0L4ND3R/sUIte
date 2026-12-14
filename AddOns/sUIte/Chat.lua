-- sUIte: sUIte's own chat (layer kinds `chat` and `chatinput`; Widgets.lua dispatches here).
--
-- Blizzard's chat frames stay the game's chat engine (channels, chat filters of other addons,
-- message formatting, the secure edit box) but, while a design holds the chat, they are only
-- invisible data sources: alpha 0, click-through, never moved. Every message a Blizzard chat frame
-- shows is mirrored, after Blizzard's formatting and after every chat filter, by a hooksecurefunc
-- hook on its AddMessage into a plain ScrollingMessageFrame of sUIte's (no Blizzard art): one tab
-- per Blizzard chat window (General, Combat Log, windows and whisper windows opened later).
-- Tabs, wheel scrolling, scroll bar, jump to bottom, copy, links, fading, font size, timestamps
-- and the combat log filters ("My actions" / "What happened to me?") are sUIte's own, drawn
-- with the style kit.
-- Input: Blizzard's edit box keeps its function (slash commands, /cast and /target stay secure);
-- its art is at alpha 0, it sits in the design's `chatinput` box with the kit `editbox`, and the
-- arrow keys move the cursor / browse the history without Alt (SetAltArrowKeyMode(false)).
-- Turning the design off gives everything back.
--
-- Taint rules kept here: nothing is ever written into a Blizzard frame or table (all state is in
-- weak tables keyed by the Blizzard object); Blizzard code is only hooked (hooksecurefunc,
-- HookScript); calls on Blizzard frames are cosmetic (alpha, mouse, the edit box's place), never
-- on a protected frame in combat; Blizzard's dock, tab selection and chat settings are never
-- changed (sUIte's tabs are its own).
--
-- Settings: chat.fade (bool, def true), chat.fontsize (10-18, def 13), chat.timestamps (bool, def
-- false; skipped while Blizzard's own chat timestamps are on).

local S = sUIte
local C = { active = nil }
S.Chat = C
if S.Widgets then S.Widgets.Chat = C end

local FONT = "Fonts\\ARIALN.TTF"
local INSET = 6          -- the text starts 6 px from the box's left edge
local TAB_H = 20         -- tab strip
local SUB_H = 16         -- combat log filter strip
local SB_W = 6           -- scroll bar
local MAX_LINES = 1000   -- kept per tab
local TRIM = 100

local weak = { __mode = "k" }
local sources = setmetatable({}, weak)    -- Blizzard chat frame -> source record
local order = {}                           -- source records, in the order they were found
local hooked = setmetatable({}, weak)      -- Blizzard object -> { [method] = true }
local mouseSaved = setmetatable({}, weak)  -- Blizzard object -> { mouse, wheel } before it was muted
local ebSaved = setmetatable({}, weak)     -- Blizzard edit box -> how it was
local ebScripts = setmetatable({}, weak)   -- Blizzard edit box -> its scripts are hooked
local guard = false

local function St() return S.Style end

local function Setting(key, default)
    if S.Render and S.Render.Setting then return S.Render.Setting(key, default) end
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok and v ~= nil then return v end
    end
    return default
end

local function Secret(v)
    if S.Bindings and S.Bindings.IsSecret then return S.Bindings.IsSecret(v) == true end
    if type(issecretvalue) == "function" then
        local ok, s = pcall(issecretvalue, v)
        return ok and s == true
    end
    return false
end

local function Protected(o)
    if type(o) ~= "table" or not o.IsProtected then return false end
    local ok, p = pcall(o.IsProtected, o)
    return ok and p and true or false
end

-- May this Blizzard frame get non-cosmetic calls (mouse, points) right now?
local function CanTouch(o)
    return not (InCombatLockdown and InCombatLockdown() and Protected(o))
end

local function Call(o, method, ...)
    if type(o) ~= "table" or type(o[method]) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(o[method], o, ...)
    if ok then return a, b, c, d, e, f end
    return nil
end

-- hooksecurefunc on a Blizzard object's method, once per object and method.
local function Hook(obj, method, fn)
    if type(obj) ~= "table" or not hooksecurefunc then return false end
    local h = hooked[obj]
    if not h then h = {}; hooked[obj] = h end
    if h[method] then return true end
    if type(obj[method]) ~= "function" then return false end
    local ok = pcall(hooksecurefunc, obj, method, fn)
    if ok then h[method] = true end
    return ok
end

local globalHooked = {}
local function HookGlobal(name, fn)
    if globalHooked[name] or not hooksecurefunc or type(_G[name]) ~= "function" then return end
    if pcall(hooksecurefunc, name, fn) then globalHooked[name] = true end
end

---------------------------------------------------------------------------
-- Sources: Blizzard chat frames and their messages
---------------------------------------------------------------------------
local function NameOf(o)
    if type(o) ~= "table" or not o.GetName then return nil end
    local ok, n = pcall(o.GetName, o)
    return ok and type(n) == "string" and n or nil
end

local function IsCombatLog(cf)
    if cf == nil then return false end
    if rawget(_G, "COMBATLOG") == cf then return true end
    if type(_G.IsCombatLog) == "function" then
        local ok, v = pcall(_G.IsCombatLog, cf)
        if ok and v then return true end
    end
    return false
end

-- Can the frame's whole history be read (to copy it again after Blizzard clears / refilters)?
local function Readable(cf)
    if type(cf.GetNumMessages) ~= "function" or type(cf.GetMessageInfo) ~= "function" then return false end
    return tonumber(Call(cf, "GetNumMessages")) ~= nil
end

local driver = CreateFrame("Frame")
driver:Hide()
local pendingRefresh = false
local function Wake() driver:Show() end

local OnMessage, OnChanged, OnRecolor

-- Starts mirroring a Blizzard chat frame (once). Messages it already shows are copied.
local function Track(cf)
    if type(cf) ~= "table" or type(cf.AddMessage) ~= "function" then return nil end
    local src = sources[cf]
    if src then return src end
    local name = NameOf(cf)
    src = { frame = cf, lines = {}, name = name, index = name and tonumber(name:match("^ChatFrame(%d+)$")) }
    sources[cf] = src
    order[#order + 1] = src
    if not Hook(cf, "AddMessage", function(self, text, r, g, b, id) OnMessage(self, text, r, g, b, id) end) then
        -- (never seen: such a frame keeps Blizzard's look and gets no sUIte tab)
        src.failed = true
        S.Debug("Chat: can't mirror " .. tostring(name) .. "; it keeps Blizzard's look")
        return src
    end
    for _, m in ipairs({ "Clear", "BackFillMessage", "RemoveMessagesByPredicate", "RemoveMessagesByAccessID",
        "RemoveMessagesByLineID", "AdjustMessageColors", "TransformMessages" }) do
        local method = m
        Hook(cf, method, function(self, ...) OnChanged(self, method, ...) end)
    end
    Hook(cf, "UpdateColorByID", function(self, id, r, g, b) OnRecolor(self, id, r, g, b) end)
    if Readable(cf) then src.dirty = true; Wake() end
    return src
end

-- Every Blizzard chat frame there is (permanent windows and the temporary whisper windows).
function C.Discover()
    for i = 1, (tonumber(NUM_CHAT_WINDOWS) or 10) do Track(_G["ChatFrame" .. i]) end
    if type(CHAT_FRAMES) == "table" then
        for _, n in ipairs(CHAT_FRAMES) do
            if type(n) == "string" then Track(_G[n]) elseif type(n) == "table" then Track(n) end
        end
    end
    if DEFAULT_CHAT_FRAME then Track(DEFAULT_CHAT_FRAME) end
end

-- Is this Blizzard chat window in use (so it gets a sUIte tab)?
local function InUse(src)
    if src.failed then return false end
    local cf = src.frame
    if cf == ChatFrame1 or (cf == DEFAULT_CHAT_FRAME and src.index == 1) then return true end
    if src.dismissed then return false end
    if cf.isDocked then return true end
    return Call(cf, "IsShown") == true
end

local function TabText(src)
    local cf = src.frame
    local t
    local tab = src.name and _G[src.name .. "Tab"]
    if type(tab) == "table" then
        t = Call(tab, "GetText")
        if (type(t) ~= "string" or t == "") and St() then
            local fs = St().TextOf(tab)
            if fs then t = Call(fs, "GetText") end
        end
    end
    if (type(t) ~= "string" or t == "") and src.index and type(GetChatWindowInfo) == "function" then
        local ok, n = pcall(GetChatWindowInfo, src.index)
        if ok and type(n) == "string" then t = n end
    end
    if (type(t) ~= "string" or t == "") and type(cf.name) == "string" then t = cf.name end
    if type(t) ~= "string" or t == "" then t = "Chat" .. (src.index and (" " .. src.index) or "") end
    return t
end

-- Blizzard's own chat timestamps are on (then sUIte adds none).
local function BlizzardStamps()
    return type(CHAT_TIMESTAMP_FORMAT) == "string" and CHAT_TIMESTAMP_FORMAT ~= ""
end

local function Hex(r, g, b)
    return string.format("%02x%02x%02x", math.floor((r or 1) * 255 + 0.5), math.floor((g or 1) * 255 + 0.5),
        math.floor((b or 1) * 255 + 0.5))
end

local function Format(ui, line)
    local text = line[1]
    if line[6] and Setting("chat.timestamps", false) == true and not BlizzardStamps() and not Secret(text)
        and type(text) == "string" then
        local ok, stamp = pcall(date, "%H:%M", line[6])
        if ok and type(stamp) == "string" then
            local r, g, b = 0.58, 0.63, 0.69
            if St() then r, g, b = St().Color(ui and ui.kit, "muted") end
            text = "|cff" .. Hex(r, g, b) .. stamp .. "|r " .. text
        end
    end
    return text
end

local function Show(ui, src, line)
    local smf = ui.smfs[src]
    if not smf then return end
    local r, g, b = line[2], line[3], line[4]
    if type(r) == "nil" then r = 1 end
    if type(g) == "nil" then g = 1 end
    if type(b) == "nil" then b = 1 end
    pcall(smf.AddMessage, smf, Format(ui, line), r, g, b, line[5])
end

local function Rerender(src)
    local ui = C.active
    if not ui or not ui.smfs[src] then return end
    local smf = ui.smfs[src]
    pcall(smf.Clear, smf)
    for _, line in ipairs(src.lines) do Show(ui, src, line) end
end

local function Trim(lines)
    if #lines <= MAX_LINES + TRIM then return end
    local drop = #lines - MAX_LINES
    local n = #lines
    for i = 1, n - drop do lines[i] = lines[i + drop] end
    for i = n - drop + 1, n do lines[i] = nil end
end

local UpdateTab, LayoutTabs

OnMessage = function(cf, text, r, g, b, id)
    local src = sources[cf]
    if not src or type(text) == "nil" then return end
    local line = { text, r, g, b, id, time and time() or nil }
    src.lines[#src.lines + 1] = line
    Trim(src.lines)
    local ui = C.active
    if not ui then return end
    Show(ui, src, line)
    if src.dismissed then
        src.dismissed = nil
        pendingRefresh = true; Wake()
    end
    if ui.selected ~= src and not IsCombatLog(cf) and not src.unread then
        src.unread = true
        if UpdateTab then pcall(UpdateTab, ui, src) end
    end
end

OnChanged = function(cf, what, text, r, g, b, id)
    local src = sources[cf]
    if not src then return end
    if Readable(cf) then
        -- copy the frame's history again (once per frame; Blizzard refilters in chunks)
        if what == "Clear" then
            src.lines = {}
            Rerender(src)
        end
        src.dirty = true
        Wake()
        return
    end
    if what == "Clear" then
        src.lines = {}
        Rerender(src)
    elseif what == "BackFillMessage" and type(text) ~= "nil" then
        table.insert(src.lines, 1, { text, r, g, b, id })
        Trim(src.lines)
        src.rerender = true
        Wake()
    end
end

OnRecolor = function(cf, id, r, g, b)
    local src = sources[cf]
    if not src or type(id) == "nil" then return end
    for _, line in ipairs(src.lines) do
        if line[5] == id then line[2], line[3], line[4] = r, g, b end
    end
    local ui = C.active
    local smf = ui and ui.smfs[src]
    if smf then pcall(smf.UpdateColorByID, smf, id, r, g, b) end
end

-- Copies a Blizzard frame's whole history (keeping the times sUIte saw for known lines).
local function Resync(src)
    src.dirty = nil
    local cf = src.frame
    if not Readable(cf) then return end
    local n = tonumber(Call(cf, "GetNumMessages")) or 0
    local times = {}
    for _, l in ipairs(src.lines) do
        if l[6] and type(l[1]) == "string" and not Secret(l[1]) then times[l[1]] = l[6] end
    end
    local lines = {}
    for i = math.max(1, n - MAX_LINES + 1), n do
        local ok, text, r, g, b, id = pcall(cf.GetMessageInfo, cf, i)
        if ok and type(text) ~= "nil" then
            local t
            if type(text) == "string" and not Secret(text) then t = times[text] end
            lines[#lines + 1] = { text, r, g, b, id, t }
        end
    end
    src.lines = lines
    Rerender(src)
end

---------------------------------------------------------------------------
-- The Blizzard side: invisible, click-through, never moved
---------------------------------------------------------------------------
local EXTRA = { "GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
    "ChatFrameToggleVoiceMuteButton", "QuickJoinToastButton", "CombatLogQuickButtonFrame_Custom" }

local function EditBoxOf(cf)
    local eb = cf.editBox
    if type(eb) ~= "table" then
        local n = NameOf(cf)
        eb = n and _G[n .. "EditBox"]
    end
    return type(eb) == "table" and eb.GetObjectType and eb or nil
end

local function EditBoxes()
    local list, seen = {}, {}
    for _, src in ipairs(order) do
        local eb = EditBoxOf(src.frame)
        if eb and not seen[eb] then seen[eb] = true; list[#list + 1] = eb end
    end
    return list, seen
end

local function MuteOne(o, skip)
    if type(o) ~= "table" or not o.EnableMouse or skip[o] or (St() and St().IsOwn(o)) then return end
    if not CanTouch(o) then C.queued = true; return end
    if mouseSaved[o] == nil then
        local m = Call(o, "IsMouseEnabled")
        local w = Call(o, "IsMouseWheelEnabled")
        mouseSaved[o] = { m, w }
    end
    Call(o, "EnableMouse", false)
    if o.EnableMouseWheel then Call(o, "EnableMouseWheel", false) end
end

local function MuteTree(o, skip, depth)
    if type(o) ~= "table" or skip[o] then return end
    MuteOne(o, skip)
    if depth >= 6 or type(o.GetChildren) ~= "function" then return end
    local ok, kids = pcall(function() return { o:GetChildren() } end)
    if not ok then return end
    for _, k in ipairs(kids) do MuteTree(k, skip, depth + 1) end
end

-- Alpha 0 (kept at 0 when Blizzard fades it in again) and no mouse.
local function Invisible(o, skip)
    if type(o) ~= "table" or not o.SetAlpha then return end
    if St() then St().StripRegion(o, "chat") else Call(o, "SetAlpha", 0) end
    MuteTree(o, skip, 0)
end

-- Blizzard's edit box, in the chatinput box (or just under the chat box).
local function PinEditBox(ui, eb)
    if not CanTouch(eb) then C.queued = true; return end
    local was = guard
    guard = true
    pcall(function()
        eb:ClearAllPoints()
        if ui.input then
            eb:SetPoint("TOPLEFT", ui.input, "TOPLEFT", 0, 0)
            eb:SetPoint("BOTTOMRIGHT", ui.input, "BOTTOMRIGHT", 0, 0)
        else
            eb:SetPoint("TOPLEFT", ui.lf, "BOTTOMLEFT", 0, -2)
            eb:SetPoint("TOPRIGHT", ui.lf, "BOTTOMRIGHT", 0, -2)
        end
    end)
    guard = was
end

local function NoAlt(eb)
    if eb.SetAltArrowKeyMode then Call(eb, "SetAltArrowKeyMode", false) end
end

local function PlaceEditBox(ui, eb)
    local sv = ebSaved[eb]
    if not sv then
        sv = { points = {} }
        pcall(function()
            sv.parent = eb:GetParent()
            sv.strata = eb:GetFrameStrata()
            sv.level = eb:GetFrameLevel()
            for i = 1, (eb:GetNumPoints() or 0) do sv.points[i] = { eb:GetPoint(i) } end
        end)
        if eb.GetIgnoreParentAlpha then sv.ignore = Call(eb, "GetIgnoreParentAlpha") end
        if eb.GetAltArrowKeyMode then sv.alt = Call(eb, "GetAltArrowKeyMode") end
        ebSaved[eb] = sv
    end
    -- the chat frame (its parent) is at alpha 0: the edit box ignores that, or (old clients)
    -- moves into sUIte's box
    if eb.SetIgnoreParentAlpha then
        Call(eb, "SetIgnoreParentAlpha", true)
    elseif CanTouch(eb) and Call(eb, "GetParent") ~= ui.root then
        Call(eb, "SetParent", ui.root)
        sv.reparented = true
    end
    PinEditBox(ui, eb)
    local strata = Call(ui.lf, "GetFrameStrata")
    if strata then Call(eb, "SetFrameStrata", strata) end
    Call(eb, "SetFrameLevel", (Call(ui.lf, "GetFrameLevel") or 1) + 12)
    local Y = St()
    if Y then
        Y.StripBlizzard(eb, { widget = true, scope = "chat" })
        local n = NameOf(eb)
        for _, k in ipairs({ "Left", "Mid", "Middle", "Right", "FocusLeft", "FocusMid", "FocusRight", "focusLeft",
            "focusMid", "focusRight" }) do
            if type(eb[k]) == "table" then Y.StripRegion(eb[k], "chat") end
            if n and type(_G[n .. k]) == "table" then Y.StripRegion(_G[n .. k], "chat") end
        end
        -- kit editbox (the design's own input picture stays when the kit has none)
        if not ui.input or (ui.kit and ui.kit.parts and ui.kit.parts.editbox) then
            Y.Apply(eb, "editbox", ui.kit, { scope = "chat" })
        end
    end
    NoAlt(eb)
    -- Blizzard re-anchors / re-arms Alt mode: undo at once (hooks only, nothing written into it)
    Hook(eb, "SetPoint", function(self)
        if guard or not C.active or not ebSaved[self] then return end
        PinEditBox(C.active, self)
    end)
    Hook(eb, "SetAltArrowKeyMode", function(self, on)
        if on and C.active and ebSaved[self] then pcall(self.SetAltArrowKeyMode, self, false) end
    end)
    if not ebScripts[eb] and eb.HookScript then
        ebScripts[eb] = true
        for _, sc in ipairs({ "OnEditFocusGained", "OnShow" }) do
            pcall(eb.HookScript, eb, sc, function(self)
                if C.active and ebSaved[self] then NoAlt(self) end
            end)
        end
    end
end

local function RestoreEditBoxes()
    for eb, sv in pairs(ebSaved) do
        ebSaved[eb] = nil
        if CanTouch(eb) then
            if sv.reparented and sv.parent then Call(eb, "SetParent", sv.parent) end
            pcall(function()
                eb:ClearAllPoints()
                for _, p in ipairs(sv.points) do eb:SetPoint(unpack(p)) end
            end)
            if sv.strata then Call(eb, "SetFrameStrata", sv.strata) end
            if sv.level then Call(eb, "SetFrameLevel", sv.level) end
        end
        if eb.SetIgnoreParentAlpha then Call(eb, "SetIgnoreParentAlpha", sv.ignore == true) end
        if eb.SetAltArrowKeyMode and sv.alt ~= nil then Call(eb, "SetAltArrowKeyMode", sv.alt and true or false) end
    end
end

local function BlizzardSide(ui)
    local ebs, skip = EditBoxes()
    for _, src in ipairs(order) do
        if not src.failed then
            Invisible(src.frame, skip)
            if src.name then Invisible(_G[src.name .. "Tab"], skip) end
        end
    end
    for _, n in ipairs(EXTRA) do Invisible(_G[n], skip) end
    for _, eb in ipairs(ebs) do PlaceEditBox(ui, eb) end
end

---------------------------------------------------------------------------
-- sUIte's chat: tabs, message frames, scroll bar, buttons
---------------------------------------------------------------------------
local function KitFont(ui)
    local path = St() and St().FontPath(ui.kit)
    if path then return path end
    if type(ChatFontNormal) == "table" and ChatFontNormal.GetFont then
        local f = Call(ChatFontNormal, "GetFont")
        if type(f) == "string" then return f end
    end
    return FONT
end

local function SetFont(fs, ui, size, flags)
    local ok, done = pcall(fs.SetFont, fs, KitFont(ui), size, flags or "")
    if not ok or done == false then pcall(fs.SetFont, fs, FONT, size, flags or "") end
end

local function Offset(smf)
    local v = tonumber(Call(smf, "GetScrollOffset"))
    if v == nil then v = tonumber(Call(smf, "GetCurrentScroll")) end
    return v or 0
end
local function MaxRange(smf) return tonumber(Call(smf, "GetMaxScrollRange")) or 0 end
local function AtBottom(smf)
    if smf.AtBottom then
        local ok, v = pcall(smf.AtBottom, smf)
        if ok and type(v) == "boolean" then return v end
    end
    return Offset(smf) <= 0
end

local function UpdateScroll(ui)
    local src = ui.selected
    local smf = src and ui.smfs[src]
    local max = smf and MaxRange(smf) or 0
    local track, thumb = ui.track, ui.thumb
    if max <= 0 or not smf then
        track:Hide()
    else
        track:Show()
        local h = track:GetHeight() or 0
        local th = math.max(12, h * 0.18)
        if h > 0 and th > h then th = h end
        local f = Offset(smf) / max
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT", 0, math.max(0, (h - th) * f))
        thumb:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", 0, math.max(0, (h - th) * f))
    end
    local up = smf ~= nil and not AtBottom(smf)
    if up ~= (ui.bottom:IsShown() and true or false) then ui.bottom:SetShown(up) end
end

local function ScrollTo(ui, frac)
    local src = ui.selected
    local smf = src and ui.smfs[src]
    if not smf then return end
    local max = MaxRange(smf)
    if max <= 0 then return end
    local off = math.floor(frac * max + 0.5)
    if smf.SetScrollOffset then Call(smf, "SetScrollOffset", off) end
    UpdateScroll(ui)
end

local function Wheel(ui, smf, delta)
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    local ctrl = IsControlKeyDown and IsControlKeyDown()
    if delta > 0 then
        if shift then Call(smf, "ScrollToTop") elseif ctrl then Call(smf, "PageUp") else Call(smf, "ScrollUp") end
    else
        if shift then Call(smf, "ScrollToBottom") elseif ctrl then Call(smf, "PageDown") else Call(smf, "ScrollDown") end
    end
    Call(smf, "ResetAllFadeTimes")
    UpdateScroll(ui)
end

-- Links: shift-click puts item / spell / quest links into the edit box; everything else goes to
-- Blizzard's SetItemRef with ChatFrame1 as the chat frame (tooltips, whispers, player menus).
local NAME_LINKS = { player = true, BNplayer = true, playerCommunity = true, BNplayerCommunity = true, channel = true }
local function Link(_, link, text, button)
    if type(link) ~= "string" then return end
    local kind = link:match("^([^:]+)")
    local shift = (IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())
    if shift and not NAME_LINKS[kind] and type(ChatEdit_InsertLink) == "function" then
        local ok, done = pcall(ChatEdit_InsertLink, text)
        if ok and done then return end
    end
    if type(SetItemRef) == "function" then
        pcall(SetItemRef, link, text, button, ChatFrame1 or DEFAULT_CHAT_FRAME)
    end
end

local function MakeSMF(ui, src)
    local ok, smf = pcall(CreateFrame, "ScrollingMessageFrame", nil, ui.body)
    if not ok or type(smf) ~= "table" then return nil end
    SetFont(smf, ui, tonumber(Setting("chat.fontsize", 13)) or 13, "")
    Call(smf, "SetJustifyH", "LEFT")
    Call(smf, "SetMaxLines", MAX_LINES)
    Call(smf, "SetHyperlinksEnabled", true)
    Call(smf, "SetTimeVisible", 120)
    Call(smf, "SetFadeDuration", 3)
    Call(smf, "SetShadowOffset", 1, -1)
    Call(smf, "SetShadowColor", 0, 0, 0, 0.9)
    Call(smf, "SetFading", Setting("chat.fade", true) ~= false)
    smf:SetPoint("TOPLEFT", ui.body, "TOPLEFT", INSET, -2)
    smf:SetPoint("BOTTOMRIGHT", ui.body, "BOTTOMRIGHT", -(INSET + SB_W + 2), INSET)
    smf:EnableMouse(true)
    Call(smf, "EnableMouseWheel", true)
    smf:SetScript("OnMouseWheel", function(self, delta) Wheel(ui, self, delta) end)
    smf:SetScript("OnHyperlinkClick", Link)
    smf:Hide()
    ui.smfs[src] = smf
    for _, line in ipairs(src.lines) do Show(ui, src, line) end
    return smf
end

-- Looks of one tab (kit tab / tab.selected, kit text colours; unread tabs in the accent colour).
UpdateTab = function(ui, src)
    local tab = ui.tabs[src]
    if not tab then return end
    local sel = ui.selected == src
    local Y = St()
    if Y then
        Y.Apply(tab, "tab", ui.kit, { scope = "chat", hidden = sel })
        Y.Apply(tab, "tab.selected", ui.kit, { scope = "chat", hidden = not sel })
        local which = sel and "text" or (src.unread and "accent" or "muted")
        tab.text:SetTextColor(Y.Color(ui.kit, which))
    end
end

local function SubTabs(ui)
    -- Blizzard_CombatLog's quick filters, as small kit tabs
    local list = {}
    local F = rawget(_G, "Blizzard_CombatLog_Filters")
    if type(F) == "table" and type(F.filters) == "table" and type(Blizzard_CombatLog_QuickButton_OnClick) == "function" then
        local any = false
        for _, flt in ipairs(F.filters) do if type(flt) == "table" and flt.onQuickBar then any = true end end
        for i, flt in ipairs(F.filters) do
            if type(flt) == "table" and type(flt.name) == "string" and (flt.onQuickBar or not any) then
                list[#list + 1] = { name = flt.name, selected = F.currentFilter == i, click = function()
                    pcall(Blizzard_CombatLog_QuickButton_OnClick, i)
                end }
            end
        end
    else
        for i = 1, 10 do
            local b = _G["CombatLogQuickButtonFrameButton" .. i]
            if type(b) ~= "table" then break end
            local t = Call(b, "GetText")
            if type(t) == "string" and t ~= "" and Call(b, "IsShown") ~= false then
                local checked = Call(b, "GetChecked")
                list[#list + 1] = { name = t, selected = checked == true or checked == 1, click = function()
                    Call(b, "Click")
                end }
            end
        end
    end
    return list
end

local function LayoutSub(ui)
    local list = (ui.selected and IsCombatLog(ui.selected.frame)) and SubTabs(ui) or {}
    ui.subList = list
    local x = 0
    for i, e in ipairs(list) do
        local b = ui.subs[i]
        if not b then
            b = CreateFrame("Button", nil, ui.subRow)
            b:RegisterForClicks("AnyUp")
            b.text = b:CreateFontString(nil, "OVERLAY")
            b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(b)
            hl:SetColorTexture(1, 1, 1, 0.08)
            b:SetScript("OnClick", function(self)
                if self.entry then self.entry.click() end
                C.Soon()
            end)
            ui.subs[i] = b
        end
        b.entry = e
        SetFont(b.text, ui, 10, "")
        b.text:SetText(e.name)
        local w = math.max(40, (tonumber(Call(b.text, "GetStringWidth")) or (#e.name * 5)) + 14)
        b:SetSize(w, SUB_H)
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", ui.subRow, "BOTTOMLEFT", x, 0)
        x = x + w + 2
        local Y = St()
        if Y then
            Y.Apply(b, "tab", ui.kit, { scope = "chat", hidden = e.selected })
            Y.Apply(b, "tab.selected", ui.kit, { scope = "chat", hidden = not e.selected })
            b.text:SetTextColor(Y.Color(ui.kit, e.selected and "text" or "muted"))
        end
        b:Show()
    end
    for i = #list + 1, #ui.subs do ui.subs[i]:Hide() end
    return #list > 0
end

-- Places the tab strip, the combat log filters and the message area.
local function LayoutBody(ui)
    local lf = ui.lf
    local top = 0
    ui.tabRow:ClearAllPoints()
    if ui.tabLayer then
        ui.tabRow:SetAllPoints(ui.tabLayer)
    else
        ui.tabRow:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, 0)
        ui.tabRow:SetPoint("TOPRIGHT", lf, "TOPRIGHT", 0, 0)
        ui.tabRow:SetHeight(TAB_H)
        top = TAB_H
    end
    local sub = LayoutSub(ui)
    ui.subRow:ClearAllPoints()
    ui.subRow:SetPoint("TOPLEFT", lf, "TOPLEFT", INSET, -(top + 2))
    ui.subRow:SetPoint("TOPRIGHT", lf, "TOPRIGHT", -INSET, -(top + 2))
    ui.subRow:SetHeight(SUB_H)
    ui.subRow:SetShown(sub)
    if sub then top = top + SUB_H + 2 end
    ui.body:ClearAllPoints()
    ui.body:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -(top + 2))
    ui.body:SetPoint("BOTTOMRIGHT", lf, "BOTTOMRIGHT", 0, 0)
end

function C.Select(src)
    local ui = C.active
    if not ui or not src then return end
    ui.selected = src
    src.unread = nil
    for s, smf in pairs(ui.smfs) do smf:SetShown(s == src) end
    for s in pairs(ui.tabs) do UpdateTab(ui, s) end
    LayoutBody(ui)
    UpdateScroll(ui)
end

LayoutTabs = function(ui)
    local list = {}
    for _, src in ipairs(order) do
        if InUse(src) then list[#list + 1] = src end
    end
    -- the dock's order first (General, Combat Log, ...), then floating / whisper windows
    local rank = {}
    if type(FCFDock_GetChatFrames) == "function" and GENERAL_CHAT_DOCK then
        local ok, docked = pcall(FCFDock_GetChatFrames, GENERAL_CHAT_DOCK)
        if ok and type(docked) == "table" then
            for i, cf in ipairs(docked) do rank[cf] = i end
        end
    end
    local pos = {}
    for i, src in ipairs(list) do pos[src] = i end
    table.sort(list, function(a, b)
        local ra, rb = rank[a.frame] or (100 + pos[a]), rank[b.frame] or (100 + pos[b])
        return ra < rb
    end)
    ui.list = list
    local Y = St()
    local widths, total = {}, 0
    for i, src in ipairs(list) do
        local tab = ui.tabs[src]
        if not tab then
            tab = CreateFrame("Button", nil, ui.tabRow)
            tab:RegisterForClicks("AnyUp")
            tab.text = tab:CreateFontString(nil, "OVERLAY")
            tab.text:SetPoint("LEFT", tab, "LEFT", 6, 0)
            tab.text:SetPoint("RIGHT", tab, "RIGHT", -6, 0)
            Call(tab.text, "SetWordWrap", false)
            local hl = tab:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(tab)
            hl:SetColorTexture(1, 1, 1, 0.07)
            local s = src
            tab:SetScript("OnClick", function(_, button)
                if button == "RightButton" and s.frame.isTemporary and C.active and C.active.selected ~= s then
                    -- a whisper window's tab: put away (it comes back with the next message)
                    s.dismissed = true
                    C.Refresh()
                    return
                end
                C.Select(s)
            end)
            ui.tabs[src] = tab
        end
        if not ui.smfs[src] then MakeSMF(ui, src) end
        SetFont(tab.text, ui, 12, "")
        local label = TabText(src)
        tab.text:SetText(label)
        local w = (tonumber(Call(tab.text, "GetStringWidth")) or (#label * 6)) + 16
        if w < 36 then w = 36 end
        widths[i] = w
        total = total + w + 2
    end
    for src, tab in pairs(ui.tabs) do
        local shown = false
        for _, s in ipairs(list) do if s == src then shown = true end end
        tab:SetShown(shown)
        if not shown and ui.smfs[src] then ui.smfs[src]:Hide() end
    end
    -- room: the row minus the copy button; tabs shrink evenly when there are many
    local rowW = tonumber(Call(ui.tabRow, "GetWidth")) or 0
    if rowW <= 1 then rowW = tonumber(Call(ui.tabLayer or ui.lf, "GetWidth")) or 0 end
    local avail = rowW - 2 - (ui.copy:GetWidth() or 0) - 6
    local scale = (avail > 0 and total > avail) and avail / total or 1
    local x = 2
    for i, src in ipairs(list) do
        local tab = ui.tabs[src]
        local w = math.max(24, math.floor(widths[i] * scale))
        tab:SetSize(w, TAB_H - 2)
        tab:ClearAllPoints()
        tab:SetPoint("BOTTOMLEFT", ui.tabRow, "BOTTOMLEFT", x, 0)
        x = x + w + 2
    end
    -- keep the selection; else the first tab
    local keep = false
    for _, s in ipairs(list) do if s == ui.selected then keep = true end end
    if not keep then ui.selected = list[1] end
    if Y then
        for _, src in ipairs(list) do UpdateTab(ui, src) end
    end
end

---------------------------------------------------------------------------
-- Copy window: a selectable, read-only edit box with the tab's text
---------------------------------------------------------------------------
local function Plain(text)
    if type(text) ~= "string" or Secret(text) then return "[hidden]" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", "?")
    return text
end

local copyWin
local function CopyWindow(kit)
    local Y = St()
    if not copyWin then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetSize(560, 380)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        Call(f, "SetMovable", true)
        Call(f, "SetClampedToScreen", true)
        Call(f, "RegisterForDrag", "LeftButton")
        f:SetScript("OnDragStart", function(self) Call(self, "StartMoving") end)
        f:SetScript("OnDragStop", function(self) Call(self, "StopMovingOrSizing") end)
        f.title = f:CreateFontString(nil, "OVERLAY")
        f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -9)
        f.close = CreateFrame("Button", nil, f)
        f.close:SetSize(20, 20)
        f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -5)
        f.close:RegisterForClicks("AnyUp")
        f.close:SetScript("OnClick", function() f:Hide() end)
        local sf = CreateFrame("ScrollFrame", nil, f)
        sf:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -32)
        sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
        local eb = CreateFrame("EditBox", nil, sf)
        Call(eb, "SetMultiLine", true)
        Call(eb, "SetAutoFocus", false)
        eb:SetWidth(530)
        eb:SetHeight(330)
        Call(eb, "SetTextInsets", 4, 4, 4, 4)
        Call(sf, "SetScrollChild", eb)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, delta)
            local cur = tonumber(Call(self, "GetVerticalScroll")) or 0
            local max = tonumber(Call(self, "GetVerticalScrollRange")) or 0
            local v = cur - delta * 40
            if v < 0 then v = 0 elseif v > max then v = max end
            Call(self, "SetVerticalScroll", v)
        end)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        eb:SetScript("OnTextChanged", function(self, user)
            if user then
                self:SetText(f.text or "")
                Call(self, "HighlightText")
            end
        end)
        f.scroll, f.edit = sf, eb
        f:Hide()
        copyWin = f
    end
    local f = copyWin
    if Y then
        Y.Apply(f, "panel", kit, { scope = "chat" })
        Y.Apply(f.scroll, "inset", kit, { scope = "chat", inset = -2 })
        Y.Apply(f.close, "close", kit, { scope = "chat" })
        Y.StyleText(f.title, kit, "text")
    end
    SetFont(f.title, { kit = kit }, 13, "")
    SetFont(f.edit, { kit = kit }, 12, "")
    if Y then Call(f.edit, "SetTextColor", Y.Color(kit, "text")) end
    return f
end

function C.Copy(src)
    local ui = C.active
    src = src or (ui and ui.selected)
    if not src then return end
    local out = {}
    for _, line in ipairs(src.lines) do out[#out + 1] = Plain(line[1]) end
    local f = CopyWindow(ui and ui.kit)
    f.text = table.concat(out, "\n")
    f.title:SetText("Copy: " .. TabText(src))
    f:Show()
    f.edit:SetText(f.text)
    Call(f.edit, "SetFocus")
    Call(f.edit, "HighlightText")
    Call(f.scroll, "SetVerticalScroll", tonumber(Call(f.scroll, "GetVerticalScrollRange")) or 0)
    return f
end

---------------------------------------------------------------------------
-- Building the chat into a layer
---------------------------------------------------------------------------
local function MakeUI(lf)
    local ui = lf.sUIteChatUI
    if ui then return ui end
    ui = { lf = lf, smfs = {}, tabs = {}, subs = {} }
    local root = CreateFrame("Frame", nil, lf)
    root:SetAllPoints(lf)
    ui.root = root
    ui.tabRow = CreateFrame("Frame", nil, root)
    ui.subRow = CreateFrame("Frame", nil, root)
    ui.body = CreateFrame("Frame", nil, root)
    -- copy button (right end of the tab strip)
    local copy = CreateFrame("Button", nil, ui.tabRow)
    copy:SetSize(34, TAB_H - 4)
    copy:SetPoint("RIGHT", ui.tabRow, "RIGHT", -2, 1)
    copy:RegisterForClicks("AnyUp")
    copy.text = copy:CreateFontString(nil, "OVERLAY")
    copy.text:SetPoint("CENTER", copy, "CENTER", 0, 0)
    copy:SetScript("OnClick", function() C.Copy() end)
    copy:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Copy this tab's text")
        GameTooltip:Show()
    end)
    copy:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    ui.copy = copy
    -- scroll bar (kit scrollbar.track / scrollbar.thumb): click or drag to scroll
    local track = CreateFrame("Frame", nil, ui.body)
    track:SetWidth(SB_W)
    track:SetPoint("TOPRIGHT", ui.body, "TOPRIGHT", -INSET, -2)
    track:SetPoint("BOTTOMRIGHT", ui.body, "BOTTOMRIGHT", -INSET, INSET)
    track:EnableMouse(true)
    track:SetScript("OnMouseDown", function() ui.dragging = true end)
    track:SetScript("OnMouseUp", function() ui.dragging = false end)
    track:Hide()
    local thumb = CreateFrame("Frame", nil, track)
    thumb:SetWidth(SB_W)
    thumb:SetHeight(12)
    thumb:SetPoint("BOTTOM", track, "BOTTOM", 0, 0)
    ui.track, ui.thumb = track, thumb
    -- jump to the bottom (shown while the tab is scrolled up)
    local bottom = CreateFrame("Button", nil, ui.body)
    bottom:SetSize(18, 18)
    bottom:SetPoint("BOTTOMRIGHT", ui.body, "BOTTOMRIGHT", -(INSET + SB_W + 4), INSET)
    bottom:RegisterForClicks("AnyUp")
    bottom:SetScript("OnClick", function()
        local src = ui.selected
        local smf = src and ui.smfs[src]
        if smf then Call(smf, "ScrollToBottom") end
        UpdateScroll(ui)
    end)
    bottom:Hide()
    ui.bottom = bottom
    -- watcher: scroll bar, jump button, dragging
    local wait = 0
    root:SetScript("OnUpdate", function(_, dt)
        if C.active ~= ui then return end
        if ui.dragging then
            local cy = GetCursorPosition and select(2, GetCursorPosition())
            local bot, h = Call(track, "GetBottom"), track:GetHeight()
            local s = Call(track, "GetEffectiveScale") or 1
            if cy and bot and h and h > 0 then ScrollTo(ui, (cy / s - bot) / h) end
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then ui.dragging = false end
            return
        end
        wait = wait + (dt or 0)
        if wait < 0.15 then return end
        wait = 0
        pcall(UpdateScroll, ui)
    end)
    root:SetScript("OnSizeChanged", function() if C.active == ui then C.Soon() end end)
    lf.sUIteChatUI = ui
    return ui
end

local function Decorate(ui)
    local Y = St()
    local lvl = (Call(ui.lf, "GetFrameLevel") or 1) + 4
    ui.root:SetFrameLevel(lvl)
    if not Y then return end
    Y.Apply(ui.copy, "button", ui.kit, { scope = "chat" })
    SetFont(ui.copy.text, ui, 10, "")
    ui.copy.text:SetText("Copy")
    ui.copy.text:SetTextColor(Y.Color(ui.kit, "muted"))
    Y.Apply(ui.track, "scrollbar.track", ui.kit, { scope = "chat" })
    Y.Apply(ui.thumb, "scrollbar.thumb", ui.kit, { scope = "chat", levelOffset = 1 })
    Y.Apply(ui.bottom, "button", ui.kit, { scope = "chat", levelOffset = 0 })
    if not ui.bottom.glyph then
        local r, g, b = Y.Color(ui.kit, "accent")
        ui.bottom.glyph = Y.Glyph(ui.bottom, "down", r, g, b, 1, 0.55)
    end
end

-- chat.fontsize and chat.fade on sUIte's message frames.
function C.ApplyText()
    local ui = C.active
    if not ui then return end
    local size = tonumber(Setting("chat.fontsize", 13)) or 13
    local fade = Setting("chat.fade", true) ~= false
    for _, smf in pairs(ui.smfs) do
        SetFont(smf, ui, size, "")
        Call(smf, "SetFading", fade)
        if not fade then Call(smf, "ResetAllFadeTimes") end
    end
end

function C.RerenderAll()
    for _, src in ipairs(order) do Rerender(src) end
end

-- Everything again: new windows, Blizzard side, tabs, layout.
function C.Refresh()
    local ui = C.active
    if not ui then return end
    pendingRefresh = false
    C.queued = nil
    C.Discover()
    if ui.legacy then
        if C.LegacyApply then pcall(C.LegacyApply, ui) end
        return
    end
    local was = guard
    guard = true
    local ok, err = pcall(BlizzardSide, ui)
    if not ok then S.Debug("Chat: " .. tostring(err)) end
    guard = was
    ok, err = pcall(LayoutTabs, ui)
    if not ok then S.Debug("Chat tabs: " .. tostring(err)) end
    pcall(Decorate, ui)
    pcall(C.ApplyText)
    if ui.selected then C.Select(ui.selected) end
end

-- Blizzard re-lays its chat out after FCF_* calls and Edit Mode: once per frame, later.
function C.Soon()
    if not C.active then return end
    pendingRefresh = true
    Wake()
end

driver:SetScript("OnUpdate", function(self)
    local busy = false
    for _, src in ipairs(order) do
        if src.dirty then pcall(Resync, src); busy = true end
        if src.rerender then src.rerender = nil; pcall(Rerender, src) end
    end
    if pendingRefresh and C.active then pcall(C.Refresh) end
    pendingRefresh = false
    -- (a refresh may have found new windows: keep running while anything is left)
    for _, src in ipairs(order) do
        if src.dirty or src.rerender then busy = true end
    end
    if not busy then self:Hide() end
end)

local function HookBlizzard()
    for _, fn in ipairs({ "FCF_DockUpdate", "FCF_RestorePositionAndDimensions", "FCF_Close", "FCF_DockFrame",
        "FCF_UnDockFrame", "FCF_SelectDockFrame", "FCF_Tab_OnClick", "FCF_StopDragging", "FCF_SetChatWindowFontSize",
        "FCF_UpdateButtonSide", "FCFDock_SelectWindow", "FCFDock_UpdateTabs", "FCF_SetLocked", "FCF_ToggleLock",
        "FCF_ResetChatWindows", "FCF_SetWindowName", "FCF_SetUninteractable", "FCF_SetTemporaryWindowType",
        "FCF_FadeInChatFrame", "FCF_FadeOutChatFrame" }) do
        HookGlobal(fn, function() C.Soon() end)
    end
    -- windows opened later: mirrored at once, so their first message is not missed
    for _, fn in ipairs({ "FCF_OpenNewWindow", "FCF_OpenTemporaryWindow" }) do
        HookGlobal(fn, function() C.Discover(); C.Soon() end)
    end
    HookGlobal("Blizzard_CombatLog_Update_QuickButtons", function()
        local ui = C.active
        if ui and ui.selected and IsCombatLog(ui.selected.frame) then pcall(LayoutBody, ui) end
    end)
    if type(EditModeManagerFrame) == "table" and EditModeManagerFrame.HookScript and not globalHooked.editMode then
        globalHooked.editMode = true
        pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnShow", function() C.Soon() end)
        pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnHide", function() C.Soon() end)
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_CHAT_WINDOWS", "UPDATE_FLOATING_CHAT_WINDOWS", "PLAYER_ENTERING_WORLD",
    "EDIT_MODE_LAYOUTS_UPDATED", "ADDON_LOADED", "PLAYER_REGEN_ENABLED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, arg)
    if not C.active then return end
    if event == "ADDON_LOADED" then
        if arg == "Blizzard_CombatLog" then HookBlizzard(); C.Soon() end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" and not C.queued then return end
    C.Soon()
end)

---------------------------------------------------------------------------
-- Fallback (no hooksecurefunc / no ScrollingMessageFrame on this client): the 0.5 restyle,
-- Blizzard's chat frame shown inside the box without its art.
---------------------------------------------------------------------------
local legacy = setmetatable({}, weak)   -- frame -> saved points
function C.CanMirror()
    if not hooksecurefunc then return false end
    local ok, f = pcall(CreateFrame, "ScrollingMessageFrame")
    if ok and type(f) == "table" then pcall(f.Hide, f) end
    return ok and type(f) == "table"
end

local function LegacyApply(ui)
    C.Discover()
    local Y = St()
    local cf = ChatFrame1 or DEFAULT_CHAT_FRAME
    if not cf or not CanTouch(cf) then C.queued = true; return end
    local function save(f)
        if legacy[f] then return end
        local pts = {}
        for i = 1, (Call(f, "GetNumPoints") or 0) do pts[i] = { f:GetPoint(i) } end
        legacy[f] = pts
    end
    save(cf)
    guard = true
    pcall(function()
        cf:ClearAllPoints()
        cf:SetPoint("TOPLEFT", ui.lf, "TOPLEFT", INSET, -(TAB_H + INSET))
        cf:SetPoint("BOTTOMRIGHT", ui.lf, "BOTTOMRIGHT", -INSET, INSET)
        local dock = GeneralDockManager
        if dock then
            save(dock)
            dock:ClearAllPoints()
            dock:SetPoint("BOTTOMLEFT", cf, "TOPLEFT", 0, 2)
            dock:SetPoint("BOTTOMRIGHT", cf, "TOPRIGHT", 0, 2)
        end
    end)
    guard = false
    local ebs, skip = EditBoxes()
    for _, src in ipairs(order) do
        local f = src.frame
        if Y then Y.StripBlizzard(f, { scope = "chat" }) end
        for _, k in ipairs({ "buttonFrame", "ScrollBar", "ScrollToBottomButton", "ResizeButton" }) do
            if type(f[k]) == "table" then Invisible(f[k], skip) end
        end
        local tab = src.name and _G[src.name .. "Tab"]
        if Y and type(tab) == "table" then Y.SkinTab(tab, ui.kit, { scope = "chat" }) end
    end
    for _, eb in ipairs(ebs) do PlaceEditBox(ui, eb) end
end

C.LegacyApply = LegacyApply

local function LegacyRestore()
    guard = true
    for f, pts in pairs(legacy) do
        legacy[f] = nil
        pcall(function()
            f:ClearAllPoints()
            for _, p in ipairs(pts) do f:SetPoint(unpack(p)) end
        end)
    end
    guard = false
end

---------------------------------------------------------------------------
-- Turning on / off
---------------------------------------------------------------------------
function C.Place(lf)
    if lf.sUIteDisabled then return end
    local kit
    if St() then
        local f = lf:GetParent()
        kit = (f and f.sUIteLayout and St().Get(f.sUIteLayout)) or St().Active()
    end
    if C.active and C.active.lf ~= lf then C.Restore(C.active.lf) end
    if St() then St().Resume("chat") end
    local ui = MakeUI(lf)
    ui.kit = kit
    ui.input = lf.sUIteChatInput
    ui.tabLayer = lf.sUIteChatTab
    local fresh = C.active ~= ui
    C.active = ui
    HookBlizzard()
    if ui.legacy == nil then ui.legacy = not C.CanMirror() end
    if ui.legacy then
        ui.root:Hide()
        LegacyApply(ui)
        return
    end
    ui.root:Show()
    C.Refresh()
    if fresh then C.RerenderAll() end
end

function C.Restore(lf)
    local ui = C.active
    if not ui or (lf and ui.lf ~= lf) then return end
    C.active = nil
    ui.dragging = false
    ui.root:Hide()
    if copyWin then copyWin:Hide() end
    for o, s in pairs(mouseSaved) do
        mouseSaved[o] = nil
        if CanTouch(o) then
            if s[1] ~= nil then Call(o, "EnableMouse", s[1] and true or false) end
            if s[2] ~= nil then Call(o, "EnableMouseWheel", s[2] and true or false) end
        end
    end
    RestoreEditBoxes()
    LegacyRestore()
    if St() then St().Release("chat") end
end

-- The chat layer (called by Widgets.BuildChat after it drew the layer's picture).
function C.Build(lf, layout, l, preview)
    if preview then return end
    lf.sUIteChat = true
    lf.sUIteActivate = function(on)
        if on then
            -- the input box (and an old-style separate tab strip layer) of the same parent / design
            local f = lf:GetParent()
            lf.sUIteChatTab, lf.sUIteChatInput = nil, nil
            for _, other in ipairs(f and f.sUIteLayerFrames or {}) do
                local d = other.sUIteLayerDef
                if other ~= lf and d then
                    local k = tostring(d.kind or ""):lower()
                    if k == "chatinput" and not other.sUIteDisabled then lf.sUIteChatInput = other
                    elseif k ~= "chat" and tostring(d.name or d.id or ""):lower():find("tab", 1, true) then
                        lf.sUIteChatTab = lf.sUIteChatTab or other
                    end
                end
            end
            if not lf.sUIteChatInput and f and f.sUIteLayout then
                for _, pf in ipairs(f.sUIteLayout.frames or {}) do
                    for _, other in ipairs(pf.sUIteLayerFrames or {}) do
                        if other.sUIteLayerDef and tostring(other.sUIteLayerDef.kind or ""):lower() == "chatinput"
                            and not other.sUIteDisabled and pf.sUIteOn then
                            lf.sUIteChatInput = lf.sUIteChatInput or other
                        end
                    end
                end
            end
            C.Place(lf)
        else
            C.Restore(lf)
        end
    end
end

function C.BuildInput(lf)
    lf.sUIteChatInputBox = true
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local function Define(key, spec)
    if S.Config and S.Config.Define then
        local ok, err = pcall(S.Config.Define, key, spec)
        if not ok then S.Debug("Setting " .. key .. ": " .. tostring(err)) end
    elseif S.Render and S.Render.DefineSetting then
        S.Render.DefineSetting(key, spec)
    end
end
local function OnSetting(key, fn)
    if S.Render and S.Render.OnSetting then S.Render.OnSetting(key, fn)
    elseif S.Config and S.Config.OnChange then pcall(S.Config.OnChange, key, fn) end
end

Define("chat.fade", { kind = "bool", default = true, label = "Fade old messages", section = "chat", combat = true })
Define("chat.fontsize", { kind = "number", default = 13, min = 10, max = 18, step = 1, label = "Font size",
    section = "chat", combat = true })
Define("chat.timestamps", { kind = "bool", default = false, label = "Show timestamps", section = "chat", combat = true })
OnSetting("chat.fade", function() if C.active then pcall(C.ApplyText) end end)
OnSetting("chat.fontsize", function() if C.active then pcall(C.ApplyText); C.Soon() end end)
OnSetting("chat.timestamps", function() if C.active then pcall(C.RerenderAll) end end)
