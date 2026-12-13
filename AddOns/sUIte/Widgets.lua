-- sUIte: layer kinds that show game data or move real Blizzard widgets into a design.
--   aura        a row of the unit's buffs (filter HELPFUL) or debuffs (HARMFUL)
--   questlist   a scrollable list of every quest in the quest log, by zone
--   chat        the box the real chat (ChatFrame1 and its docked tabs) is moved into
--   chatinput   the box the chat edit box is moved into
--   button      a clickable picture that opens a game window or a sUIte window
--   micromenu   the real micro menu buttons, moved into the box
--   bags        the real bag buttons, moved into the box (backpack last)
-- Kinds that move Blizzard frames do it while the layer is in use (lf.sUIteActivate) and
-- put everything back when the design is turned off.

local S = sUIte
local W = {}
S.Widgets = W

local FONT = "Fonts\\FRIZQT__.TTF"
local NUMBER_FONT = "Fonts\\ARIALN.TTF"

local function IsSecret(v) return S.Bindings and S.Bindings.IsSecret(v) end
local function Vector(lf, layout, l)
    local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    return back
end

-- "MinimapCluster.BorderTop" -> MinimapCluster.BorderTop
function W.Resolve(name)
    if type(name) ~= "string" or name == "" then return nil end
    local obj
    for part in name:gmatch("[^%.]+") do
        if obj == nil then obj = _G[part] elseif type(obj) == "table" then obj = obj[part] else return nil end
        if obj == nil then return nil end
    end
    if type(obj) ~= "table" then return nil end
    return obj
end

-- Remembers where a frame was, once, so it can be put back.
local homes = setmetatable({}, { __mode = "k" })
local function SaveHome(fr)
    if homes[fr] then return homes[fr] end
    local h = { points = {} }
    pcall(function()
        h.parent = fr:GetParent()
        h.scale = fr.GetScale and fr:GetScale() or 1
        h.strata = fr.GetFrameStrata and fr:GetFrameStrata() or nil
        h.level = fr.GetFrameLevel and fr:GetFrameLevel() or nil
        h.alpha = fr.GetAlpha and fr:GetAlpha() or 1
        for i = 1, (fr:GetNumPoints() or 0) do h.points[i] = { fr:GetPoint(i) } end
    end)
    homes[fr] = h
    return h
end
local function RestoreHome(fr, keepParent)
    local h = homes[fr]
    if not h then return end
    pcall(function()
        if not keepParent and h.parent then fr:SetParent(h.parent) end
        if h.scale and fr.SetScale then fr:SetScale(h.scale) end
        if h.strata and fr.SetFrameStrata then fr:SetFrameStrata(h.strata) end
        if h.level and fr.SetFrameLevel then fr:SetFrameLevel(h.level) end
        fr:ClearAllPoints()
        for _, p in ipairs(h.points) do fr:SetPoint(unpack(p)) end
    end)
    homes[fr] = nil
end
W.SaveHome, W.RestoreHome = SaveHome, RestoreHome

---------------------------------------------------------------------------
-- aura: icons in a row (box height = icon size), duration over the icon's
-- bottom, stack count, cooldown swipe, tooltip, debuff border by type.
-- Right-click cancels a player buff through a secure button ("cancelaura"),
-- which the game only allows out of combat; otherwise nothing happens.
---------------------------------------------------------------------------
local DEBUFF_COLORS = {
    Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
    none = { 0.8, 0, 0 },
}

-- The aura filter of a layer. Exports from before 0.4.0 have none: a layer in a
-- "Debuff Bar" parent, or whose name says "debuff", shows debuffs.
function W.AuraFilter(l, parentType)
    local f = type(l.filter) == "string" and l.filter:upper() or nil
    if f == "HELPFUL" or f == "HARMFUL" then return f end
    local name = tostring(l.name or l.id or ""):lower()
    if tostring(parentType or ""):lower() == "debuff bar" or name:find("debuff", 1, true) then return "HARMFUL" end
    return "HELPFUL"
end

-- name, icon, count, dispelType, duration, expirationTime, auraInstanceID of aura i, or nil.
function W.AuraAt(unit, i, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if ok then
            if type(d) ~= "table" then return nil end
            return d.name, d.icon, d.applications, d.dispelName, d.duration, d.expirationTime, d.auraInstanceID
        end
    end
    if UnitAura then
        local name, icon, count, dtype, duration, expires = UnitAura(unit, i, filter)
        return name, icon, count, dtype, duration, expires
    end
    local fn = filter == "HARMFUL" and UnitDebuff or UnitBuff
    if fn then
        local name, icon, count, dtype, duration, expires = fn(unit, i)
        return name, icon, count, dtype, duration, expires
    end
    return nil
end

function W.FormatTime(left)
    if left >= 3600 then return string.format("%dh", math.floor(left / 3600 + 0.5)) end
    if left >= 60 then return string.format("%dm", math.floor(left / 60 + 0.5)) end
    if left >= 10 then return string.format("%d", math.floor(left + 0.5)) end
    return string.format("%.1f", left)
end

function W.BuildAura(lf, layout, l, unit, preview, ctx)
    Vector(lf, layout, l)
    local filter = W.AuraFilter(l, ctx and ctx.parentType)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local gap = math.max(1, math.floor(h * 0.08 + 0.5))
    local fits = math.max(1, math.floor((w + gap) / (h + gap)))
    local n = math.floor(tonumber(l.count) or fits)
    if n > fits then n = fits end
    if n < 1 then n = 1 elseif n > 40 then n = 40 end
    lf.sUIteAuraFilter = filter
    local cancel = unit == "player" and filter == "HELPFUL"
    local icons = {}
    for i = 1, n do
        local b
        if cancel and not preview then
            local ok, made = pcall(CreateFrame, "Button", nil, lf, "SecureActionButtonTemplate")
            if ok and made then
                b = made
                b:SetAttribute("type2", "cancelaura")
                b:SetAttribute("unit", "player")
                b:SetAttribute("index", i)
                b:SetAttribute("filter", "HELPFUL")
                b:RegisterForClicks("RightButtonUp")
                b.sUIteSecure = true
            end
        end
        b = b or CreateFrame("Button", nil, lf)
        b:SetSize(h, h)
        b:SetPoint("TOPLEFT", lf, "TOPLEFT", (i - 1) * (h + gap), 0)
        -- everything visible sits in a plain holder, so empty icons can be hidden in combat
        local holder = CreateFrame("Frame", nil, b)
        holder:SetAllPoints(b)
        local border = holder:CreateTexture(nil, "BACKGROUND")
        border:SetAllPoints(holder)
        border:SetColorTexture(0, 0, 0, 0.8)
        local inset = math.max(1, math.floor(h / 20 + 0.5))
        local tex = holder:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", holder, "TOPLEFT", inset, -inset)
        tex:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inset, inset)
        if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        local cd
        local okC, made = pcall(CreateFrame, "Cooldown", nil, holder, "CooldownFrameTemplate")
        if okC and made then
            cd = made
            cd:SetAllPoints(tex)
            if cd.SetReverse then cd:SetReverse(true) end
            if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
            if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        end
        local over = CreateFrame("Frame", nil, holder)
        over:SetAllPoints(holder)
        over:SetFrameLevel(holder:GetFrameLevel() + 3)
        local fsize = math.max(7, math.floor(h * 0.32 + 0.5))
        local count = over:CreateFontString(nil, "OVERLAY")
        count:SetFont(NUMBER_FONT, fsize + 1, "OUTLINE")
        count:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -inset, -inset)
        local time = over:CreateFontString(nil, "OVERLAY")
        time:SetFont(NUMBER_FONT, fsize, "OUTLINE")
        time:SetPoint("BOTTOM", holder, "BOTTOM", 0, inset)
        if preview then
            tex:SetColorTexture(0.3, 0.3, 0.35, 0.8)
        else
            holder:Hide()
            if not b.sUIteSecure then b:Hide() end
        end
        icons[i] = { button = b, holder = holder, border = border, tex = tex, cd = cd, count = count, time = time, index = i }
        b:SetScript("OnEnter", function(self)
            local ic = icons[i]
            if not GameTooltip or not ic.has then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            local ok = pcall(GameTooltip.SetUnitAura, GameTooltip, ic.unit, i, filter)
            if not ok and ic.auraID and GameTooltip.SetUnitBuffByAuraInstanceID then
                ok = pcall(filter == "HARMFUL" and GameTooltip.SetUnitDebuffByAuraInstanceID or GameTooltip.SetUnitBuffByAuraInstanceID,
                    GameTooltip, ic.unit, ic.auraID)
            end
            if ok then GameTooltip:Show() else GameTooltip:Hide() end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    lf.sUIteAuraIcons = icons
    if preview then return end

    local function setIcon(ic, u, name, icon, cnt, dtype, duration, expires, auraID)
        ic.unit, ic.auraID = u, auraID
        if type(name) == "nil" then
            ic.has = false
            ic.holder:Hide()
            -- (secure cancel buttons always stay shown: showing them again in combat is not allowed,
            -- and an empty one does nothing when clicked)
            if not ic.button.sUIteSecure then ic.button:Hide() end
            return
        end
        ic.has = true
        ic.tex:SetTexture(icon)
        if IsSecret(cnt) then
            local shown = false
            if auraID and C_UnitAuras and C_UnitAuras.GetAuraApplicationDisplayCount then
                local ok, s = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, u, auraID, 2, 999)
                shown = ok and pcall(ic.count.SetText, ic.count, s)
            end
            if not shown then ic.count:SetText("") end
        else
            cnt = tonumber(cnt) or 0
            ic.count:SetText(cnt > 1 and tostring(cnt) or "")
        end
        if filter == "HARMFUL" then
            local c = DEBUFF_COLORS.none
            if not IsSecret(dtype) and type(dtype) == "string" and DEBUFF_COLORS[dtype] then c = DEBUFF_COLORS[dtype] end
            ic.border:SetColorTexture(c[1], c[2], c[3], 1)
        else
            ic.border:SetColorTexture(0, 0, 0, 0.8)
        end
        if not IsSecret(duration) and not IsSecret(expires) and tonumber(duration) and duration > 0 and tonumber(expires) then
            ic.expires = expires
            if ic.cd then pcall(ic.cd.SetCooldown, ic.cd, expires - duration, duration) end
        else
            ic.expires = nil
            if ic.cd then
                if ic.cd.Clear then pcall(ic.cd.Clear, ic.cd) else pcall(ic.cd.SetCooldown, ic.cd, 0, 0) end
            end
        end
        if ic.expires then
            local left = ic.expires - GetTime()
            ic.time:SetText(left > 0 and W.FormatTime(left) or "")
        else
            ic.time:SetText("")
        end
        ic.holder:Show()
        if not ic.button.sUIteSecure then ic.button:Show() end
    end

    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = lf, poll = "fast",
        events = { UNIT_AURA = true, PLAYER_ENTERING_WORLD = true },
        clear = function() for _, ic in ipairs(icons) do setIcon(ic, unit, nil) end end,
        update = function(wg)
            for k = 1, #icons do setIcon(icons[k], wg.unit, W.AuraAt(wg.unit, k, filter)) end
        end })
end

---------------------------------------------------------------------------
-- questlist: "[25] The Hermit" coloured by difficulty under its zone, then the
-- objectives ("0/10 Ghoul Fang", or "Quest Complete!" in green). Mouse wheel scrolls,
-- a thin scrollbar shows when it overflows. Left-click a title opens the quest log at
-- it, shift-click tracks / untracks it, a click on a zone folds it.
---------------------------------------------------------------------------
local function Objective(text, done, have, need)
    if type(text) ~= "string" then text = "" end
    -- "Ghoul Fang: 0/10" -> "0/10 Ghoul Fang"
    local what, a, b = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
    if what and what ~= "" then return a .. "/" .. b .. " " .. what end
    if text == "" and have and need then return tostring(have) .. "/" .. tostring(need) end
    return text
end
W.Objective = Objective

-- Every quest in the log: { { zone = "Duskwood", quests = { {title, level, id, index, complete, objectives={...}} } } }
function W.ReadQuests()
    local zones, zone = {}, nil
    local function addZone(name)
        zone = { zone = name or "", quests = {} }
        zones[#zones + 1] = zone
    end
    local function addQuest(q)
        if not zone then addZone("") end
        zone.quests[#zone.quests + 1] = q
    end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local n = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            if type(info) == "table" then
                if info.isHeader then
                    addZone(info.title)
                elseif not info.isHidden and info.title then
                    local id = info.questID
                    local complete = info.isComplete
                    if complete == nil and id and C_QuestLog.IsComplete then complete = C_QuestLog.IsComplete(id) end
                    local objs = {}
                    local list = id and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
                    for _, o in ipairs(type(list) == "table" and list or {}) do
                        objs[#objs + 1] = { text = Objective(o.text, o.finished, o.numFulfilled, o.numRequired), done = o.finished == true }
                    end
                    addQuest({ title = info.title, level = info.difficultyLevel or info.level, id = id, index = i,
                        complete = complete == true or complete == 1, group = info.suggestedGroup, objectives = objs })
                end
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local n = GetNumQuestLogEntries() or 0
        for i = 1, n do
            local title, level, group, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if isHeader then
                addZone(title)
            elseif title then
                local objs = {}
                local num = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
                for j = 1, num do
                    local text, _, finished = GetQuestLogLeaderBoard(j, i)
                    objs[#objs + 1] = { text = Objective(text), done = finished == true or finished == 1 }
                end
                addQuest({ title = title, level = level, id = questID, index = i, complete = isComplete == 1 or isComplete == true,
                    group = group, objectives = objs })
            end
        end
    end
    -- drop empty zones (collapsed headers)
    local out = {}
    for _, z in ipairs(zones) do
        if #z.quests > 0 then out[#out + 1] = z end
    end
    return out
end

function W.QuestColor(level)
    level = tonumber(level)
    if level and GetQuestDifficultyColor then
        local ok, c = pcall(GetQuestDifficultyColor, level)
        if ok and type(c) == "table" and c.r then return c.r, c.g, c.b end
    end
    local me = UnitLevel and tonumber(UnitLevel("player")) or level or 1
    local d = (level or me) - me
    if d >= 5 then return 1, 0.1, 0.1 elseif d >= 3 then return 1, 0.5, 0.25
    elseif d >= -2 then return 1, 0.82, 0 elseif d >= -8 then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

local function OpenQuest(q)
    if q.id and QuestMapFrame_OpenToQuestDetails then
        if pcall(QuestMapFrame_OpenToQuestDetails, q.id) then return end
    end
    pcall(function()
        if QuestLogFrame and not QuestLogFrame:IsShown() then
            if ShowUIPanel then ShowUIPanel(QuestLogFrame) elseif ToggleQuestLog then ToggleQuestLog() end
        elseif not QuestLogFrame and ToggleQuestLog then
            ToggleQuestLog()
        end
        if QuestLog_SetSelection then QuestLog_SetSelection(q.index)
        elseif SelectQuestLogEntry then SelectQuestLogEntry(q.index) end
        if QuestLog_Update then QuestLog_Update() end
    end)
end

local function ToggleTrack(q)
    pcall(function()
        if q.id and C_QuestLog and C_QuestLog.GetQuestWatchType and C_QuestLog.AddQuestWatch then
            if C_QuestLog.GetQuestWatchType(q.id) ~= nil then C_QuestLog.RemoveQuestWatch(q.id)
            else C_QuestLog.AddQuestWatch(q.id) end
        elseif IsQuestWatched and AddQuestWatch then
            if IsQuestWatched(q.index) then RemoveQuestWatch(q.index) else AddQuestWatch(q.index) end
            if QuestWatch_Update then QuestWatch_Update() end
        end
    end)
end

function W.BuildQuestList(lf, layout, l, preview)
    Vector(lf, layout, l)
    local size = tonumber(l.size) or 12
    local r0, g0, b0 = S.Render.ParseColor(l.color or "#E6EDF3", 0.9, 0.93, 0.95, 1)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local lineH = math.max(8, math.floor(size * 1.3 + 0.5))
    local visible = math.max(1, math.floor(h / lineH))
    local rows = {}
    for i = 1, visible do
        local row = CreateFrame("Button", nil, lf)
        row:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -(i - 1) * lineH)
        row:SetSize(math.max(1, w - 6), lineH)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local fs = row:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FONT, size, "OUTLINE")
        fs:SetPoint("LEFT", row, "LEFT", 2, 0)
        fs:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.fs = fs
        rows[i] = row
    end
    local track = lf:CreateTexture(nil, "OVERLAY")
    track:SetPoint("TOPRIGHT", lf, "TOPRIGHT", 0, 0)
    track:SetSize(3, h)
    track:SetColorTexture(1, 1, 1, 0.08)
    local thumb = lf:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 0.45)
    thumb:SetWidth(3)

    local state = { offset = 0, lines = {}, folded = {}, rows = rows, visible = visible }
    lf.sUIteQuestList = state

    local function render()
        local lines = state.lines
        local maxOff = math.max(0, #lines - visible)
        if state.offset > maxOff then state.offset = maxOff end
        if state.offset < 0 then state.offset = 0 end
        for i, row in ipairs(rows) do
            local line = lines[state.offset + i]
            row.line = line
            if line then
                row.fs:SetText(line.text)
                row.fs:SetTextColor(line.r, line.g, line.b, 1)
                row.fs:ClearAllPoints()
                row.fs:SetPoint("LEFT", row, "LEFT", 2 + (line.indent or 0), 0)
                row.fs:SetPoint("RIGHT", row, "RIGHT", -2, 0)
                row:Show()
            else
                row.fs:SetText("")
                row:Hide()
            end
        end
        if #lines > visible then
            local th = math.max(8, h * visible / #lines)
            thumb:SetHeight(th)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", lf, "TOPRIGHT", 0, -(h - th) * state.offset / maxOff)
            track:Show()
            thumb:Show()
        else
            track:Hide()
            thumb:Hide()
        end
    end
    state.render = render

    local function rebuild()
        local lines = {}
        local zones = preview and {
            { zone = "Duskwood", quests = { { title = "The Hermit", level = 25, complete = true, objectives = {} },
                { title = "The Totem of Infliction", level = 25, objectives = { { text = "0/10 Ghoul Fang" } } } } },
        } or W.ReadQuests()
        local total = 0
        for _, z in ipairs(zones) do
            lines[#lines + 1] = { kind = "zone", text = z.zone ~= "" and z.zone or "Quests", zone = z.zone,
                r = 0.95, g = 0.95, b = 0.95, indent = 0 }
            total = total + #z.quests
            if not state.folded[z.zone] then
                for _, q in ipairs(z.quests) do
                    local lvl = tonumber(q.level)
                    local tag = (tonumber(q.group) and q.group > 1) and "+" or ""
                    local r, g, b = W.QuestColor(lvl)
                    lines[#lines + 1] = { kind = "quest", quest = q, indent = math.floor(size * 0.6),
                        text = (lvl and ("[" .. lvl .. tag .. "] ") or "") .. tostring(q.title), r = r, g = g, b = b }
                    if q.complete then
                        lines[#lines + 1] = { kind = "obj", quest = q, text = "Quest Complete!", indent = math.floor(size * 1.6),
                            r = 0.25, g = 0.9, b = 0.3 }
                    else
                        for _, o in ipairs(q.objectives) do
                            local dim = o.done and 0.6 or 1
                            lines[#lines + 1] = { kind = "obj", quest = q, text = o.text, indent = math.floor(size * 1.6),
                                r = r0 * dim, g = g0 * dim, b = b0 * dim }
                        end
                    end
                end
            end
        end
        state.lines, state.total = lines, total
        render()
    end
    state.rebuild = rebuild

    lf:EnableMouseWheel(true)
    lf:SetScript("OnMouseWheel", function(_, delta)
        state.offset = state.offset - (delta or 0) * 3
        render()
    end)
    for _, row in ipairs(rows) do
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta)
            state.offset = state.offset - (delta or 0) * 3
            render()
        end)
        row:SetScript("OnClick", function(self, button)
            local line = self.line
            if not line or preview then return end
            if line.kind == "zone" then
                state.folded[line.zone] = not state.folded[line.zone] or nil
                rebuild()
            elseif line.quest then
                if IsShiftKeyDown and IsShiftKeyDown() then ToggleTrack(line.quest) else OpenQuest(line.quest) end
            end
        end)
    end
    if preview then rebuild() return end
    S.Bindings.Register({ name = l.name, frame = lf, poll = "slow",
        events = { QUEST_LOG_UPDATE = true, QUEST_WATCH_LIST_CHANGED = true, UNIT_QUEST_LOG_CHANGED = true,
                   PLAYER_LEVEL_UP = true, PLAYER_ENTERING_WORLD = true, QUEST_ACCEPTED = true, QUEST_REMOVED = true },
        update = function() rebuild() end })
end

---------------------------------------------------------------------------
-- chat / chatinput: the real chat is moved into the design.
---------------------------------------------------------------------------
local Chat = { active = nil }
W.Chat = Chat
local CHAT_TEXTURES = { "Background", "TopLeftTexture", "BottomLeftTexture", "TopRightTexture", "BottomRightTexture",
    "LeftTexture", "RightTexture", "BottomTexture", "TopTexture" }

local function ChatFrames()
    local list = {}
    local n = NUM_CHAT_WINDOWS or 10
    for i = 1, n do
        local cf = _G["ChatFrame" .. i]
        if cf and (i == 1 or cf.isDocked) then list[#list + 1] = cf end
    end
    if #list == 0 and DEFAULT_CHAT_FRAME then list[1] = DEFAULT_CHAT_FRAME end
    return list
end

local function EditBoxes()
    local list = {}
    for _, cf in ipairs(ChatFrames()) do
        local eb = cf.editBox or (cf.GetName and _G[cf:GetName() .. "EditBox"])
        if eb then list[#list + 1] = eb end
    end
    return list
end

local chatAlpha = setmetatable({}, { __mode = "k" })
local function Fade(obj, on)
    if type(obj) ~= "table" or not obj.SetAlpha then return end
    if on then
        if chatAlpha[obj] == nil then chatAlpha[obj] = obj.GetAlpha and obj:GetAlpha() or 1 end
        if not obj.sUIteFadeHooked and hooksecurefunc then
            obj.sUIteFadeHooked = true
            hooksecurefunc(obj, "SetAlpha", function(self, a)
                if chatAlpha[self] ~= nil and Chat.active and a ~= 0 then self:SetAlpha(0) end
            end)
        end
        obj:SetAlpha(0)
    elseif chatAlpha[obj] ~= nil then
        local a = chatAlpha[obj]
        chatAlpha[obj] = nil
        obj:SetAlpha(a)
    end
end

local guard = false
local function HookPoints(fr)
    if not fr or fr.sUIteChatHooked or not hooksecurefunc then return end
    fr.sUIteChatHooked = true
    hooksecurefunc(fr, "SetPoint", function()
        if guard or not Chat.active then return end
        Chat.Apply()
    end)
end

local function Pin(fr, a, rel, ra, x, y, b, rel2, rb, x2, y2)
    if not fr then return end
    fr:ClearAllPoints()
    fr:SetPoint(a, rel, ra, x, y)
    if b then fr:SetPoint(b, rel2, rb, x2, y2) end
end

-- Places the chat, its tabs and its edit box in the active chat layer.
function Chat.Apply()
    local c = Chat.active
    if not c then return end
    guard = true
    pcall(function()
        local box, tab, input = c.lf, c.tab, c.input
        local strata = box:GetFrameStrata()
        local level = box:GetFrameLevel() + 6
        local dock = GeneralDockManager
        local tabH = (dock and dock.GetHeight and dock:GetHeight()) or 20
        if not tonumber(tabH) or tabH <= 0 then tabH = 20 end
        local cf = ChatFrame1 or DEFAULT_CHAT_FRAME
        if tab then
            Pin(cf, "TOPLEFT", box, "TOPLEFT", 4, -4, "BOTTOMRIGHT", box, "BOTTOMRIGHT", -4, 4)
        else
            Pin(cf, "TOPLEFT", box, "TOPLEFT", 4, -(tabH + 4), "BOTTOMRIGHT", box, "BOTTOMRIGHT", -4, 4)
        end
        for _, f in ipairs(ChatFrames()) do
            if f.SetFrameStrata then f:SetFrameStrata(strata) end
            if f.SetFrameLevel then f:SetFrameLevel(level) end
            local name = f.GetName and f:GetName()
            for _, t in ipairs(type(CHAT_FRAME_TEXTURES) == "table" and CHAT_FRAME_TEXTURES or CHAT_TEXTURES) do
                if name then Fade(_G[name .. t], true) end
            end
            if f.Background then Fade(f.Background, true) end
        end
        if dock then
            if tab then
                Pin(dock, "BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
            else
                Pin(dock, "BOTTOMLEFT", cf, "TOPLEFT", 0, 2, "BOTTOMRIGHT", cf, "TOPRIGHT", 0, 2)
            end
            if dock.SetFrameStrata then dock:SetFrameStrata(strata) end
            if dock.SetFrameLevel then dock:SetFrameLevel(level + 2) end
        end
        for i = 1, (NUM_CHAT_WINDOWS or 10) do
            local t = _G["ChatFrame" .. i .. "Tab"]
            if t and t.SetFrameStrata then t:SetFrameStrata(strata) end
        end
        for _, eb in ipairs(EditBoxes()) do
            if input then
                Pin(eb, "TOPLEFT", input, "TOPLEFT", 0, 0, "BOTTOMRIGHT", input, "BOTTOMRIGHT", 0, 0)
                local n = eb.GetName and eb:GetName()
                if n then
                    for _, t in ipairs({ "Left", "Mid", "Right" }) do Fade(_G[n .. t], true) end
                end
            else
                Pin(eb, "TOPLEFT", box, "BOTTOMLEFT", 0, -2, "TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
            end
            if eb.SetFrameStrata then eb:SetFrameStrata(strata) end
            if eb.SetFrameLevel then eb:SetFrameLevel(level + 4) end
        end
    end)
    guard = false
end

function Chat.Place(lf)
    if lf.sUIteDisabled then return end
    local cf = ChatFrame1 or DEFAULT_CHAT_FRAME
    if not cf then return end
    if Chat.active and Chat.active.lf == lf then Chat.Apply() return end
    if Chat.active then Chat.Restore(Chat.active.lf) end
    local frames = { cf, GeneralDockManager }
    for _, f in ipairs(ChatFrames()) do frames[#frames + 1] = f end
    for _, eb in ipairs(EditBoxes()) do frames[#frames + 1] = eb end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local t = _G["ChatFrame" .. i .. "Tab"]
        if t then frames[#frames + 1] = t end
    end
    local saved = {}
    for _, f in ipairs(frames) do
        if f and not saved[f] then saved[f] = true; SaveHome(f) end
    end
    Chat.active = { lf = lf, tab = lf.sUIteChatTab, input = lf.sUIteChatInput, saved = saved }
    for f in pairs(saved) do HookPoints(f) end
    Chat.Apply()
end

function Chat.Restore(lf)
    local c = Chat.active
    if not c or (lf and c.lf ~= lf) then return end
    Chat.active = nil
    guard = true
    for f in pairs(c.saved) do RestoreHome(f, true) end
    for obj in pairs(chatAlpha) do Fade(obj, false) end
    guard = false
    if FCF_DockUpdate then pcall(FCF_DockUpdate) end
end

function W.BuildChat(lf, layout, l, preview)
    Vector(lf, layout, l)
    if preview then return end
    lf.sUIteChat = true
    lf.sUIteActivate = function(on)
        if on then
            -- the tab strip and input box of the same parent (found when the parent is complete)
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
            Chat.Place(lf)
        else
            Chat.Restore(lf)
        end
    end
end

function W.BuildChatInput(lf, layout, l)
    Vector(lf, layout, l)
    lf.sUIteChatInputBox = true
end

---------------------------------------------------------------------------
-- micromenu / bags: real Blizzard buttons moved into the box.
---------------------------------------------------------------------------
local MICRO_NAMES = { "CharacterMicroButton", "ProfessionMicroButton", "PlayerSpellsMicroButton", "SpellbookMicroButton",
    "TalentMicroButton", "AchievementMicroButton", "QuestLogMicroButton", "HousingMicroButton", "GuildMicroButton",
    "SocialsMicroButton", "LFDMicroButton", "LFGMicroButton", "PVPMicroButton", "CollectionsMicroButton", "EJMicroButton",
    "WorldMapMicroButton", "StoreMicroButton", "MainMenuMicroButton", "HelpMicroButton" }
local BAG_NAMES = { "CharacterReagentBag0Slot", "CharacterBag3Slot", "CharacterBag2Slot", "CharacterBag1Slot",
    "CharacterBag0Slot", "MainMenuBarBackpackButton" }

local movers = {}   -- "micromenu" / "bags" -> { lf = owner, buttons = {...} }

local function MoverButtons(what)
    local list = {}
    local names = BAG_NAMES
    if what == "micromenu" then
        names = MICRO_NAMES
        if type(MICRO_BUTTONS) == "table" and #MICRO_BUTTONS > 0 then names = MICRO_BUTTONS end
    end
    for _, n in ipairs(names) do
        local b = type(n) == "string" and _G[n] or nil
        if type(b) == "table" and b.SetPoint then list[#list + 1] = b end
    end
    return list
end

local moving = false
local function LayoutMover(what)
    local m = movers[what]
    if not m or moving then return end
    moving = true
    pcall(function()
        local lf = m.lf
        local shown = {}
        for _, b in ipairs(m.buttons) do
            if b:IsShown() then shown[#shown + 1] = b end
        end
        local n = #shown
        if n == 0 then return end
        local w, h = lf:GetWidth(), lf:GetHeight()
        local vertical = h > w
        local cw, ch = vertical and w or (w / n), vertical and (h / n) or h
        for i, b in ipairs(shown) do
            local bw, bh = b:GetWidth(), b:GetHeight()
            if not bw or bw <= 0 then bw = cw end
            if not bh or bh <= 0 then bh = ch end
            local s = math.min(cw / bw, ch / bh)
            if s <= 0 then s = 1 end
            local cx = vertical and (w / 2) or ((i - 0.5) * cw)
            local cy = vertical and ((i - 0.5) * ch) or (h / 2)
            if b:GetParent() ~= lf then b:SetParent(lf) end
            b:SetScale(s)
            b:ClearAllPoints()
            b:SetPoint("CENTER", lf, "TOPLEFT", cx / s, -cy / s)
            if b.SetFrameLevel then b:SetFrameLevel(lf:GetFrameLevel() + 3) end
        end
    end)
    moving = false
end
W.LayoutMover = LayoutMover

local function HookMover(what, b)
    if b.sUIteMoverHooked or not hooksecurefunc then return end
    b.sUIteMoverHooked = true
    local function again()
        local m = movers[what]
        if m and not moving then LayoutMover(what) end
    end
    hooksecurefunc(b, "SetPoint", again)
    hooksecurefunc(b, "SetParent", again)
    hooksecurefunc(b, "Show", again)
    hooksecurefunc(b, "Hide", again)
    if b.HookScript then
        b:HookScript("OnShow", again)
        b:HookScript("OnHide", again)
    end
end

local globalHooks = false
local function HookBlizzardLayouts()
    if globalHooks or not hooksecurefunc then return end
    globalHooks = true
    local function again() for what in pairs(movers) do LayoutMover(what) end end
    for _, fn in ipairs({ "UpdateMicroButtons", "UpdateMicroButtonsParent", "MoveMicroButtons" }) do
        if type(_G[fn]) == "function" then hooksecurefunc(fn, again) end
    end
    for _, n in ipairs({ "MicroMenu", "MicroMenuContainer", "BagsBar" }) do
        local fr = _G[n]
        if type(fr) == "table" and type(fr.Layout) == "function" then hooksecurefunc(fr, "Layout", again) end
    end
end

function W.PlaceMover(what, lf)
    if lf.sUIteDisabled then return end
    local m = movers[what]
    if m and m.lf == lf then LayoutMover(what) return end
    if m then W.RestoreMover(what, m.lf) end
    local buttons = MoverButtons(what)
    for _, b in ipairs(buttons) do SaveHome(b); HookMover(what, b) end
    movers[what] = { lf = lf, buttons = buttons }
    if what == "bags" and BagBarExpandToggle and BagBarExpandToggle.Hide then
        SaveHome(BagBarExpandToggle)
        pcall(BagBarExpandToggle.Hide, BagBarExpandToggle)
    end
    HookBlizzardLayouts()
    LayoutMover(what)
end

function W.RestoreMover(what, lf)
    local m = movers[what]
    if not m or (lf and m.lf ~= lf) then return end
    movers[what] = nil
    moving = true
    for _, b in ipairs(m.buttons) do RestoreHome(b) end
    moving = false
    if what == "bags" and BagBarExpandToggle and BagBarExpandToggle.Show then pcall(BagBarExpandToggle.Show, BagBarExpandToggle) end
    pcall(function()
        if what == "micromenu" then
            if MicroMenu and MicroMenu.Layout then MicroMenu:Layout() end
            if UpdateMicroButtons then UpdateMicroButtons() end
        elseif BagsBar and BagsBar.Layout then
            BagsBar:Layout()
        end
    end)
end

function W.BuildMover(lf, layout, l, preview, what)
    Vector(lf, layout, l)
    if preview then return end
    lf.sUIteActivate = function(on)
        if on then W.PlaceMover(what, lf) else W.RestoreMover(what, lf) end
    end
end

---------------------------------------------------------------------------
-- button: a clickable picture. Game windows open through a secure "/click
-- <MicroButton>" when the client has that micro button (no taint), else through
-- the game's Toggle function. settings / close / open:<id> are plain Lua.
---------------------------------------------------------------------------
local function Call(...)
    for i = 1, select("#", ...) do
        local fn = select(i, ...)
        if type(fn) == "function" then
            if pcall(fn) then return true end
        end
    end
    return false
end

local ACTIONS = {
    character = { micro = { "CharacterMicroButton" }, fn = function() Call(function() ToggleCharacter("PaperDollFrame") end) end },
    spellbook = { micro = { "SpellbookMicroButton", "PlayerSpellsMicroButton" }, fn = function()
        Call(PlayerSpellsUtil and PlayerSpellsUtil.ToggleSpellBookFrame, function() ToggleSpellBook(BOOKTYPE_SPELL or "spell") end)
    end },
    talents = { micro = { "TalentMicroButton", "PlayerSpellsMicroButton" }, fn = function()
        Call(PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentOrSpecFrame, ToggleTalentFrame)
    end },
    questlog = { micro = { "QuestLogMicroButton" }, fn = function() Call(ToggleQuestLog) end },
    worldmap = { micro = { "WorldMapMicroButton" }, fn = function() Call(ToggleWorldMap) end },
    social = { micro = { "SocialsMicroButton", "FriendsMicroButton" }, fn = function() Call(ToggleFriendsFrame) end },
    guild = { micro = { "GuildMicroButton" }, fn = function() Call(ToggleGuildFrame) end },
    lfg = { micro = { "LFDMicroButton", "LFGMicroButton" }, fn = function() Call(PVEFrame_ToggleFrame, ToggleLFDParentFrame, ToggleLFGParentFrame) end },
    pvp = { micro = { "PVPMicroButton" }, fn = function() Call(TogglePVPUI, TogglePVPFrame) end },
    collections = { micro = { "CollectionsMicroButton" }, fn = function() Call(ToggleCollectionsJournal) end },
    achievements = { micro = { "AchievementMicroButton" }, fn = function() Call(ToggleAchievementFrame) end },
    calendar = { micro = { "GameTimeFrame" }, fn = function() Call(ToggleCalendar, Calendar_Toggle) end },
    bags = { fn = function() Call(ToggleAllBags) end },
    macros = { fn = function() Call(ShowMacroFrame) end },
    keybinds = { fn = function()
        Call(function()
            if Settings and Settings.OpenToCategory and Settings.KEYBINDINGS_CATEGORY_ID then
                Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
            else
                error("no settings")
            end
        end, function()
            if KeyBindingFrame_LoadUI then KeyBindingFrame_LoadUI() end
            ShowUIPanel(KeyBindingFrame)
        end)
    end },
    help = { micro = { "HelpMicroButton" }, fn = function() Call(ToggleHelpFrame) end },
    shop = { micro = { "StoreMicroButton" }, fn = function() Call(ToggleStoreUI) end },
    menu = { micro = { "MainMenuMicroButton" }, fn = function() Call(ToggleGameMenu) end },
}
W.ACTIONS = ACTIONS

-- The micro button a game-window action clicks, or nil.
function W.MicroFor(action)
    local a = ACTIONS[action]
    for _, n in ipairs(a and a.micro or {}) do
        local b = _G[n]
        if type(b) == "table" and b.Click then return n end
    end
    return nil
end

-- Runs a plain-Lua action for the button in parent frame f.
function W.RunAction(action, f)
    action = tostring(action or "")
    local low = action:lower()
    if low == "settings" then
        if S.Settings and S.Settings.Toggle then pcall(S.Settings.Toggle) end
    elseif low == "close" then
        if not f then return end
        if f.sUIteSkin and f.sUIteSkinTarget then
            local t = f.sUIteSkinTarget
            if not pcall(HideUIPanel, t) then pcall(t.Hide, t) end
        elseif f.sUIteDef and f.sUIteDef.offscreen then
            S.SetOpened(f.sUIteKey, false)
        elseif not (InCombatLockdown() and f.IsProtected and f:IsProtected()) then
            f:Hide()
        end
    elseif low:sub(1, 5) == "open:" then
        local id = action:sub(6)
        local layout = f and f.sUIteLayout
        if not layout then return end
        local key = layout.key .. "/" .. id
        S.SetOpened(key, not S.IsOpened(key))
    else
        local a = ACTIONS[low]
        if a and a.fn then a.fn() end
    end
end

function W.BuildButton(lf, layout, l, preview)
    local art = Vector(lf, layout, l)
    if preview then return end
    local action = tostring(l.action or "")
    local low = action:lower()
    local micro = ACTIONS[low] and W.MicroFor(low) or nil
    local b
    if micro then
        local ok, made = pcall(CreateFrame, "Button", nil, lf, "SecureActionButtonTemplate")
        if ok and made then
            b = made
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", "/click " .. micro)
        end
    end
    if not b then
        b = CreateFrame("Button", nil, lf)
        b:SetScript("OnClick", function() W.RunAction(action, lf:GetParent()) end)
    end
    b:SetAllPoints(lf)
    b:SetFrameLevel(lf:GetFrameLevel() + 4)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(lf)
    hl:SetColorTexture(1, 1, 1, 0.14)
    if hl.SetBlendMode then pcall(hl.SetBlendMode, hl, "ADD") end
    local dark = b:CreateTexture(nil, "OVERLAY")
    dark:SetAllPoints(lf)
    dark:SetColorTexture(0, 0, 0, 0.3)
    dark:Hide()
    b:HookScript("OnMouseDown", function() dark:Show() end)
    b:HookScript("OnMouseUp", function() dark:Hide() end)
    b:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tostring(l.name or l.id or action))
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() dark:Hide(); if GameTooltip then GameTooltip:Hide() end end)
    lf.sUIteButton, lf.sUIteButtonAction, lf.sUIteButtonMicro = b, action, micro
    return art
end
