-- sUIte: meters (kind = "meter") and the meter text ids.
--
-- `mode` = damage | healing | dps | hps | taken | threat, `rows` = how many bars fit in the box.
-- Data comes from the client's own damage meter (C_DamageMeter) when it has one, else from a
-- small combat log counter kept here: the group's damage, healing and damage taken, pets added
-- to their owners, for the current fight (from PLAYER_REGEN_DISABLED) and overall. Threat comes
-- from UnitDetailedThreatSituation against the target. Without any of these the meter says so.
--
-- On a meter: mouse wheel scrolls, right-click switches current / overall, shift-right-click
-- resets. Text ids: {meter.dps} (your dps this fight), {meter.top} (who is first, and how much),
-- {meter.title} (mode and segment of the first meter, e.g. "Damage - Current").

local S = sUIte
local M = {}
S.Meter = M

M.LABELS = { damage = "Damage", healing = "Healing", dps = "DPS", hps = "HPS", taken = "Damage Taken", threat = "Threat" }
local FIELD = { damage = "damage", dps = "damage", healing = "healing", hps = "healing", taken = "taken" }
local PER_SECOND = { dps = true, hps = true }
local DM_TYPE = { damage = "DamageDone", dps = "Dps", healing = "HealingDone", hps = "Hps", taken = "DamageTaken" }
local FONT = "Fonts\\ARIALN.TTF"

local function IsSecret(v) return S.Bindings and S.Bindings.IsSecret(v) end

M.meters = {}         -- every meter layer built: { mode, segment, offset, ... }
M.data = { overall = nil, current = nil, pets = {}, names = {} }

local function NewSegment(t)
    return { start = t or GetTime(), stop = nil, actors = {} }
end

function M.Reset()
    M.data.overall = NewSegment()
    M.data.current = nil
    if C_DamageMeter and C_DamageMeter.ResetAllCombatSessions then pcall(C_DamageMeter.ResetAllCombatSessions) end
    M.RefreshAll()
end

function M.Short(v)
    if IsSecret(v) then
        if AbbreviateNumbers then
            local ok, s = pcall(AbbreviateNumbers, v)
            if ok then return s end
        end
        return v
    end
    v = tonumber(v) or 0
    if v >= 1e9 then return string.format("%.2fB", v / 1e9) end
    if v >= 1e6 then return string.format("%.2fM", v / 1e6) end
    if v >= 1e4 then return string.format("%.1fK", v / 1e3) end
    if v >= 100 then return string.format("%d", math.floor(v + 0.5)) end
    return string.format("%.1f", v)
end

---------------------------------------------------------------------------
-- The combat log counter
---------------------------------------------------------------------------
local band = bit and bit.band or (bit32 and bit32.band) or nil
local GROUP = 0x00000007     -- affiliation mine / party / raid
local PLAYER = 0x00000400
local PETLIKE = 0x00003000   -- pet, guardian
local MINE = 0x00000001

local function InGroup(flags) return band and type(flags) == "number" and band(flags, GROUP) ~= 0 end

local function ClassOf(guid)
    if GetPlayerInfoByGUID and type(guid) == "string" then
        local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
        if ok and class then return class end
    end
    return nil
end

-- Owners of pets and guardians, from the group roster.
function M.ScanRoster()
    local d = M.data
    local units = { "player", "pet" }
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do units[#units + 1] = "raid" .. i; units[#units + 1] = "raidpet" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i; units[#units + 1] = "partypet" .. i end
    end
    local function owner(petUnit)
        if petUnit == "pet" then return "player" end
        return (petUnit:gsub("pet", ""))
    end
    for _, u in ipairs(units) do
        if UnitExists and UnitExists(u) and UnitGUID then
            local guid = UnitGUID(u)
            if type(guid) == "string" and not IsSecret(guid) then
                if u:find("pet", 1, true) then
                    local og = UnitGUID(owner(u))
                    if type(og) == "string" and not IsSecret(og) then d.pets[guid] = og end
                else
                    local name = UnitName(u)
                    if not IsSecret(name) then
                        local _, class = UnitClass(u)
                        d.names[guid] = { name = name, class = not IsSecret(class) and class or nil }
                    end
                end
            end
        end
    end
end

local function Actor(seg, guid, name, flags)
    local a = seg.actors[guid]
    if not a then
        local known = M.data.names[guid]
        a = { guid = guid, name = (known and known.name) or name or "?", class = (known and known.class) or ClassOf(guid),
              damage = 0, healing = 0, taken = 0 }
        if Ambiguate and type(a.name) == "string" then
            local ok, short = pcall(Ambiguate, a.name, "short")
            if ok and short then a.name = short end
        end
        seg.actors[guid] = a
    end
    return a
end

-- The group member a source belongs to (pets and guardians count for their owner).
local function Owner(guid, name, flags)
    local d = M.data
    if d.pets[guid] then
        local og = d.pets[guid]
        local known = d.names[og]
        return og, known and known.name or name
    end
    if band and type(flags) == "number" and band(flags, PETLIKE) ~= 0 then
        if band(flags, MINE) ~= 0 and UnitGUID then
            local og = UnitGUID("player")
            return og, UnitName("player")
        end
        return nil
    end
    return guid, name
end

local function Add(field, guid, name, flags, amount)
    local d = M.data
    local segs = { d.overall }
    if d.current and not d.current.stop then segs[2] = d.current end
    for _, seg in ipairs(segs) do
        local a = Actor(seg, guid, name, flags)
        a[field] = a[field] + amount
    end
end

local DAMAGE = { SPELL_DAMAGE = 15, SPELL_PERIODIC_DAMAGE = 15, RANGE_DAMAGE = 15, DAMAGE_SHIELD = 15,
    DAMAGE_SPLIT = 15, SWING_DAMAGE = 12, SPELL_BUILDING_DAMAGE = 15 }
local HEAL = { SPELL_HEAL = 15, SPELL_PERIODIC_HEAL = 15 }

-- One combat log event (the values CombatLogGetCurrentEventInfo returns).
function M.OnCombatEvent(...)
    local _, sub, _, srcGUID, srcName, srcFlags, _, dstGUID, dstName, dstFlags = ...
    if IsSecret(sub) or type(sub) ~= "string" then return end
    if not M.data.overall then M.data.overall = NewSegment() end
    if sub == "SPELL_SUMMON" then
        if InGroup(srcFlags) and type(dstGUID) == "string" then
            local og = M.data.pets[srcGUID] or srcGUID
            M.data.pets[dstGUID] = og
        end
        return
    end
    local at = DAMAGE[sub]
    if at or sub == "ENVIRONMENTAL_DAMAGE" then
        local amount = select(sub == "ENVIRONMENTAL_DAMAGE" and 13 or at, ...)
        local overkill = select((sub == "ENVIRONMENTAL_DAMAGE" and 13 or at) + 1, ...)
        if IsSecret(amount) or type(amount) ~= "number" then return end
        if not IsSecret(overkill) and type(overkill) == "number" and overkill > 0 then amount = amount - overkill end
        if amount <= 0 then return end
        if at and InGroup(srcFlags) then
            local og, oname = Owner(srcGUID, srcName, srcFlags)
            if og then Add("damage", og, oname, srcFlags, amount) end
        end
        if InGroup(dstFlags) and band and band(dstFlags, PLAYER) ~= 0 then
            Add("taken", dstGUID, dstName, dstFlags, amount)
        end
        return
    end
    at = HEAL[sub]
    if at and InGroup(srcFlags) then
        local amount, over = select(at, ...)
        if IsSecret(amount) or IsSecret(over) or type(amount) ~= "number" then return end
        amount = amount - (tonumber(over) or 0)
        if amount <= 0 then return end
        local og, oname = Owner(srcGUID, srcName, srcFlags)
        if og then Add("healing", og, oname, srcFlags, amount) end
    end
end

---------------------------------------------------------------------------
-- Rows for a mode and segment: list of { name, class, value, text }, plus a message.
---------------------------------------------------------------------------
local function ClassColor(class)
    if type(class) ~= "string" then return 0.55, 0.6, 0.65 end
    local c = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
    if c then return c.r, c.g, c.b end
    return 0.55, 0.6, 0.65
end
M.ClassColor = ClassColor

local function HasDamageMeterApi()
    return C_DamageMeter ~= nil and C_DamageMeter.GetCombatSessionFromType ~= nil and Enum ~= nil
        and Enum.DamageMeterType ~= nil
end

local function FromApi(mode, segment)
    local t = Enum.DamageMeterType[DM_TYPE[mode]]
    if t == nil then return nil end
    local st = Enum.DamageMeterSessionType
        and Enum.DamageMeterSessionType[segment == "overall" and "Overall" or "Current"] or (segment == "overall" and 0 or 1)
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, st, t)
    if not ok or type(session) ~= "table" then return nil end
    local list = session.combatSources or session.sources or session
    local rows = {}
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" then
            local v = PER_SECOND[mode] and (e.amountPerSecond or e.totalAmount) or (e.totalAmount or e.amount or e.value)
            rows[#rows + 1] = { name = e.name, class = e.classFilename or e.class, value = v, text = M.Short(v),
                isPlayer = e.isLocalPlayer }
        end
    end
    rows.max = session.maxAmount or (rows[1] and rows[1].value)
    return rows
end

local function GroupUnits()
    local list = { "player" }
    if IsInRaid and IsInRaid() then
        list = {}
        for i = 1, 40 do list[#list + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do list[#list + 1] = "party" .. i end
    end
    if UnitExists and UnitExists("pet") then list[#list + 1] = "pet" end
    return list
end

function M.Rows(mode, segment)
    mode = M.LABELS[mode] and mode or "damage"
    if mode == "threat" then
        if not UnitDetailedThreatSituation then return {}, "No data on this client" end
        if not (UnitExists and UnitExists("target")) then return {}, "No target" end
        local rows = {}
        for _, u in ipairs(GroupUnits()) do
            if UnitExists(u) then
                local ok, _, _, scaled = pcall(UnitDetailedThreatSituation, u, "target")
                if ok and type(scaled) == "number" and not IsSecret(scaled) then
                    local _, class = UnitClass(u)
                    rows[#rows + 1] = { name = UnitName(u), class = class, value = scaled,
                        text = string.format("%d%%", math.floor(scaled + 0.5)) }
                end
            end
        end
        table.sort(rows, function(a, b) return a.value > b.value end)
        rows.max = 100
        return rows, (#rows == 0) and "No threat" or nil
    end
    if HasDamageMeterApi() then
        local rows = FromApi(mode, segment)
        if rows then return rows, nil end
    end
    if not M.cleu then return {}, "No data on this client" end
    local seg = segment == "overall" and M.data.overall or M.data.current
    if not seg then return {}, nil end
    local dur = math.max(1, (seg.stop or GetTime()) - seg.start)
    local field = FIELD[mode]
    local rows = {}
    for _, a in pairs(seg.actors) do
        local v = a[field] or 0
        if v > 0 then
            if PER_SECOND[mode] then v = v / dur end
            rows[#rows + 1] = { name = a.name, class = a.class, value = v, text = M.Short(v), guid = a.guid }
        end
    end
    table.sort(rows, function(a, b) return a.value > b.value end)
    rows.max = rows[1] and rows[1].value or 1
    return rows, nil
end

---------------------------------------------------------------------------
-- Text ids
---------------------------------------------------------------------------
function M.TextDps()
    M.Need()
    local rows = M.Rows("dps", "current")
    local me = UnitGUID and UnitGUID("player")
    local myName = UnitName and UnitName("player")
    for _, r in ipairs(rows) do
        if r.isPlayer or (me and r.guid == me) or (not r.guid and r.name == myName) then return "%s", r.text end
    end
    return ""
end

function M.TextTop()
    M.Need()
    local first = M.meters[1]
    local mode = first and first.mode or "damage"
    local rows = M.Rows(mode, first and first.segment or "current")
    local top = rows[1]
    if not top then return "" end
    return "%s %s", top.name or "?", top.text or ""
end

function M.TextTitle()
    local first = M.meters[1]
    local mode = first and first.mode or "damage"
    local seg = first and first.segment or "current"
    return "%s - %s", M.LABELS[mode] or "Damage", seg == "overall" and "Overall" or "Current"
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
function M.Need()
    if M.started then return end
    M.started = true
    M.data.overall = M.data.overall or NewSegment()
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "UNIT_PET",
                         "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "UNIT_THREAT_LIST_UPDATE" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    if not HasDamageMeterApi() and (CombatLogGetCurrentEventInfo or true) then
        M.cleu = pcall(ev.RegisterEvent, ev, "COMBAT_LOG_EVENT_UNFILTERED")
    end
    pcall(M.ScanRoster)
end

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if CombatLogGetCurrentEventInfo then
            M.OnCombatEvent(CombatLogGetCurrentEventInfo())
        else
            M.OnCombatEvent(...)
        end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        M.data.current = NewSegment()
        pcall(M.ScanRoster)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if M.data.current then M.data.current.stop = GetTime() end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "UNIT_PET" or event == "PLAYER_ENTERING_WORLD" then
        pcall(M.ScanRoster)
    end
    M.RefreshAll()
end)

function M.RefreshAll()
    for _, m in ipairs(M.meters) do
        if m.frame and m.frame:IsVisible() then pcall(m.render) end
    end
end

---------------------------------------------------------------------------
-- The meter layer
---------------------------------------------------------------------------
function M.Build(lf, layout, l, preview)
    local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local mode = tostring(l.mode or "damage"):lower()
    if not M.LABELS[mode] then mode = "damage" end
    local n = math.floor(tonumber(l.rows) or 8)
    if n < 1 then n = 1 elseif n > 40 then n = 40 end
    local w, h = lf:GetWidth(), lf:GetHeight()
    local rowH = h / n
    local gap = rowH >= 10 and 1 or 0
    local fsize = math.max(7, math.min(16, math.floor(rowH * 0.62 + 0.5)))
    local m = { mode = mode, segment = "current", offset = 0, frame = lf, rows = {} }
    for i = 1, n do
        local bar = CreateFrame("StatusBar", nil, lf)
        bar:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -(i - 1) * rowH)
        bar:SetSize(math.max(1, w), math.max(1, rowH - gap))
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        local bg = bar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(bar)
        bg:SetColorTexture(0, 0, 0, 0.25)
        local name = bar:CreateFontString(nil, "OVERLAY")
        name:SetFont(FONT, fsize, "OUTLINE")
        name:SetPoint("LEFT", bar, "LEFT", 3, 0)
        name:SetPoint("RIGHT", bar, "RIGHT", -50, 0)
        name:SetJustifyH("LEFT")
        if name.SetWordWrap then name:SetWordWrap(false) end
        local value = bar:CreateFontString(nil, "OVERLAY")
        value:SetFont(FONT, fsize, "OUTLINE")
        value:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
        value:SetJustifyH("RIGHT")
        bar:Hide()
        m.rows[i] = { bar = bar, name = name, value = value }
    end
    local msg = lf:CreateFontString(nil, "OVERLAY")
    msg:SetFont(FONT, fsize, "OUTLINE")
    msg:SetPoint("CENTER", lf, "CENTER")
    msg:SetTextColor(0.7, 0.75, 0.8, 1)
    m.msg = msg
    lf.sUIteMeter = m

    m.render = function()
        local rows, message
        if preview then
            rows = { { name = "Testy", class = "MAGE", value = 900, text = "900" }, { name = "Friend", class = "PRIEST", value = 400, text = "400" } }
            rows.max = 900
        else
            rows, message = M.Rows(m.mode, m.segment)
        end
        m.list = rows
        local maxOff = math.max(0, #rows - n)
        if m.offset > maxOff then m.offset = maxOff end
        if m.offset < 0 then m.offset = 0 end
        local max = rows.max
        if not IsSecret(max) and (not tonumber(max) or max <= 0) then max = 1 end
        for i, r in ipairs(m.rows) do
            local row = rows[m.offset + i]
            if row then
                r.bar:SetMinMaxValues(0, max)
                pcall(r.bar.SetValue, r.bar, row.value)
                local cr, cg, cb = ClassColor(not IsSecret(row.class) and row.class or nil)
                r.bar:GetStatusBarTexture():SetVertexColor(cr, cg, cb, 0.85)
                if not pcall(r.name.SetFormattedText, r.name, "%d. %s", m.offset + i, row.name or "?") then
                    r.name:SetText("?")
                end
                if not pcall(r.value.SetFormattedText, r.value, "%s", row.text or "") then r.value:SetText("") end
                r.bar:Show()
            else
                r.bar:Hide()
            end
        end
        msg:SetText(#rows == 0 and (message or "") or "")
    end

    lf:EnableMouse(true)
    lf:EnableMouseWheel(true)
    lf:SetScript("OnMouseWheel", function(_, delta)
        m.offset = m.offset - (delta or 0)
        m.render()
    end)
    lf:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" or preview then return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            M.Reset()
        else
            m.segment = m.segment == "current" and "overall" or "current"
            m.offset = 0
            M.RefreshAll()
            if S.Bindings then pcall(S.Bindings.RefreshAll) end
        end
    end)
    if preview then m.render() return end
    M.meters[#M.meters + 1] = m
    M.Need()
    S.Bindings.Register({ name = l.name, frame = lf, poll = mode == "threat" and "fast" or "slow",
        events = { PLAYER_TARGET_CHANGED = true, UNIT_THREAT_LIST_UPDATE = true, GROUP_ROSTER_UPDATE = true },
        update = function() m.render() end })
end
