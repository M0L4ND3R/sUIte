-- sUIte: live values for texts, bars and other widgets.
--
-- Texts (format 2) are templates with {id} tokens, for example
--     "{uf.player.health.current} / {uf.player.health.max}"
-- The ids are the ones in sUIte Designer's objects/data/text_sources.txt. Every id
-- the client can provide is filled in live; an unknown or unsupported id shows
-- nothing. Bars (format 2) track an id from bar_sources.txt ("uf.target.health").
-- Format 1 bindings ("unit.health.percent") are turned into the same ids.
--
-- WoW Forever has "secret values": in some situations (combat, PvP) addon code
-- may not do math on health/power. Secrets can still be passed straight to
-- StatusBar:SetValue / SetMinMaxValues and FontString:SetFormattedText, so this
-- file never compares or calculates with a value that might be secret. Texts are
-- built as one format string plus arguments for that reason. Sliced bars use one
-- curve per slice (C_CurveUtil) with UnitHealthPercent / UnitPowerPercent, so the
-- game itself works out how full each slice is.

local S = sUIte
local B = {}
S.Bindings = B

B.pctIs100 = nil        -- does UnitHealthPercent return 0-100 (true) or 0-1 (false/nil)?
B.lastChat = ""

local function IsSecret(v)
    return type(v) ~= "nil" and issecretvalue ~= nil and issecretvalue(v) == true
end
B.IsSecret = IsSecret

---------------------------------------------------------------------------
-- Units
---------------------------------------------------------------------------
local VALID_UNIT = {
    player = true, target = true, focus = true, pet = true, vehicle = true,
    targettarget = true, focustarget = true,
}
for i = 1, 4 do VALID_UNIT["party" .. i] = true; VALID_UNIT["party" .. i .. "pet"] = true end
for i = 1, 40 do VALID_UNIT["raid" .. i] = true end
for i = 1, 8 do VALID_UNIT["boss" .. i] = true end
for i = 1, 5 do VALID_UNIT["arena" .. i] = true end

-- These units get no events of their own, so they are checked a few times a second.
local POLLED = { targettarget = true, focustarget = true }

function B.IsUnit(unit)
    return VALID_UNIT[unit] == true
end

---------------------------------------------------------------------------
-- Helpers that are safe with secret values
---------------------------------------------------------------------------
local function Short(v)
    if AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, v)
        if ok and s ~= nil then return s end
    end
    return v
end

-- A curve that turns 0-1 into 0-100, for the *Percent functions.
local curve100
local function PercentCurve()
    if curve100 == nil then
        curve100 = false
        if C_CurveUtil and C_CurveUtil.CreateCurve then
            local ok, c = pcall(C_CurveUtil.CreateCurve)
            if ok and c then
                c:AddPoint(0, 0)
                c:AddPoint(1, 100)
                curve100 = c
            end
        end
    end
    return curve100 or nil
end

-- One curve per bar slice: 0 before the slice, 1 after it, linear inside it.
local sliceCurves = {}
local curvesOk = C_CurveUtil ~= nil and C_CurveUtil.CreateCurve ~= nil
local function SliceCurve(f0, f1)
    if not curvesOk then return nil end
    local key = f0 .. ":" .. f1
    local c = sliceCurves[key]
    if c == nil then
        local ok, made = pcall(C_CurveUtil.CreateCurve)
        if ok and made then
            made:AddPoint(0, 0)
            if f0 > 0 then made:AddPoint(f0, 0) end
            made:AddPoint(f1, 1)
            if f1 < 1 then made:AddPoint(1, 1) end
            c = made
        else
            c = false
            curvesOk = false
        end
        sliceCurves[key] = c
    end
    return c or nil
end

-- Returns a 0-100 percent (possibly secret), or nil if it can't be worked out.
local function Percent(pctCall, cur, max)
    if pctCall then
        if B.pctIs100 then return pctCall(nil) end
        local c = PercentCurve()
        if c then return pctCall(c) end
    end
    if IsSecret(cur) or IsSecret(max) then return nil end
    cur, max = tonumber(cur) or 0, tonumber(max) or 0
    if max <= 0 then return 0 end
    return cur / max * 100
end

-- Works out the scale of UnitHealthPercent once, while values aren't secret.
function B.DetectPercentScale()
    if B.pctIs100 ~= nil or not UnitHealthPercent then return end
    local ok, p = pcall(UnitHealthPercent, "player", true)
    if not ok or IsSecret(p) then return end
    local cur, max = UnitHealth("player"), UnitHealthMax("player")
    if IsSecret(cur) or IsSecret(max) or not max or max <= 0 or not p then return end
    local frac = cur / max
    if frac < 0.05 then return end
    B.pctIs100 = math.abs(p - frac * 100) < math.abs(p - frac)
    S.Debug("UnitHealthPercent scale: " .. (B.pctIs100 and "0-100" or "0-1"))
end

local function Num(v)   -- a plain number that is known not to be secret, else nil
    if IsSecret(v) then return nil end
    return tonumber(v)
end

local function HealthPctFn(u)
    return UnitHealthPercent and function(c) return UnitHealthPercent(u, true, c) end or nil
end
local function PowerPctFn(u)
    return UnitPowerPercent and function(c) return UnitPowerPercent(u, nil, false, c) end or nil
end

-- A setting (S.Config through Render.lua's helper), or its default.
local function Setting(key, default)
    local R = S.Render
    if R and R.Setting then return R.Setting(key, default) end
    return default
end
B.Setting = Setting

-- A player's name cut by names.format (or `fmt`: full / first / last). Forever names are
-- always "First Last". Secret names are passed through untouched.
function B.FormatName(name, fmt)
    if type(name) ~= "string" or IsSecret(name) then return name end
    if fmt == nil or fmt == "setting" then fmt = Setting("names.format", "full") end
    if fmt == "first" then return name:match("^%s*(%S+)") or name end
    if fmt == "last" then return name:match("(%S+)%s*$") or name end
    return name
end

-- (unitframes.incomingheal / unitframes.shield off: no heals / shields on bars and texts)
local function IncomingHeal(u)
    if Setting("unitframes.incomingheal", true) == false then return nil end
    if UnitGetIncomingHeals then
        local ok, v = pcall(UnitGetIncomingHeals, u)
        if ok then return v end
    end
    return nil
end
-- Rested XP (nil when the setting xp.rested is off).
function B.Rested()
    if Setting("xp.rested", true) == false or not GetXPExhaustion then return nil end
    return Num(GetXPExhaustion())
end

local function Absorbs(u)
    if Setting("unitframes.shield", true) == false then return nil end
    if UnitGetTotalAbsorbs then
        local ok, v = pcall(UnitGetTotalAbsorbs, u)
        if ok then return v end
    end
    return nil
end

-- Classic-style clients may only have CastingInfo() / ChannelInfo() for the player.
local function Casting(u)
    if UnitCastingInfo then return UnitCastingInfo(u) end
    if CastingInfo and u == "player" then return CastingInfo() end
    return nil
end
local function Channeling(u)
    if UnitChannelInfo then return UnitChannelInfo(u) end
    if ChannelInfo and u == "player" then return ChannelInfo() end
    return nil
end

-- name, startMS, endMS, isChannel, icon of what the unit is casting, or nil.
-- (type() is used instead of a truth test, so a secret name still counts as casting.)
local function CastInfo(u)
    local name, _, icon, startMS, endMS = Casting(u)
    if type(name) ~= "nil" then return name, startMS, endMS, false, icon end
    name, _, icon, startMS, endMS = Channeling(u)
    if type(name) ~= "nil" then return name, startMS, endMS, true, icon end
    return nil
end
B.CastInfo = CastInfo

-- The part of a cast that latency eats (the Lag Bar), as a share of the cast, 0..1.
local function LagFraction(durationMS)
    if not durationMS or durationMS <= 0 or not GetNetStats then return 0 end
    local _, _, home, world = GetNetStats()
    local ms = Num(world)
    if not ms or ms <= 0 then ms = Num(home) or 0 end
    local f = ms / durationMS
    if f < 0 then f = 0 elseif f > 1 then f = 1 end
    return f
end

local function Threat(u)
    if not UnitDetailedThreatSituation then return nil end
    local ok, tanking, status, scaled
    if UnitCanAttack and UnitCanAttack("player", u) then
        ok, tanking, status, scaled = pcall(UnitDetailedThreatSituation, "player", u)
    else
        ok, tanking, status, scaled = pcall(UnitDetailedThreatSituation, u, "target")
    end
    if ok then return scaled end
    return nil
end

local CLASSIFICATION = { elite = "Elite", rareelite = "Rare Elite", rare = "Rare", worldboss = "Boss" }

local function Money()
    local m = GetMoney and Num(GetMoney()) or nil
    if not m then return "" end
    local g = math.floor(m / 10000)
    local s = math.floor((m % 10000) / 100)
    local c = m % 100
    if g > 0 then return "%dg %ds %dc", g, s, c end
    if s > 0 then return "%ds %dc", s, c end
    return "%dc", c
end

---------------------------------------------------------------------------
-- Text tokens. Each function returns a format piece and its arguments.
-- Unit tokens are "uf.<unit>.<name>"; the function gets the unit.
---------------------------------------------------------------------------
local UNIT_EVENTS_HEALTH = { "UNIT_HEALTH", "UNIT_MAXHEALTH" }
local UNIT_EVENTS_POWER = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }
local UNIT_EVENTS_PRED = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED" }
local UNIT_EVENTS_CAST = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
    "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_CHANNEL_UPDATE" }
B.CAST_EVENTS = {}
for _, e in ipairs(UNIT_EVENTS_CAST) do B.CAST_EVENTS[e] = true end
local UNIT_EVENTS_THREAT = { "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }

local function PercentPiece(pct)
    if not IsSecret(pct) and pct == nil then return "" end
    return "%.0f%%", pct
end

local function FullPiece(cur, max, pct)
    if not IsSecret(pct) and pct == nil then return "%s / %s", Short(cur), Short(max) end
    return "%s / %s (%.0f%%)", Short(cur), Short(max), pct
end

local UNIT_TOKENS = {
    -- w = the text widget: its nameFormat (text.name) or the setting names.format cuts player names
    name = { events = { "UNIT_NAME_UPDATE" }, fn = function(u, w)
        local n = UnitName(u)
        if not IsSecret(n) and n == nil then return "" end
        local isPlayer = UnitIsPlayer and UnitIsPlayer(u)
        if not IsSecret(isPlayer) and isPlayer then n = B.FormatName(n, w and w.nameFormat) end
        return "%s", n
    end },
    guild = { events = { "UNIT_NAME_UPDATE", "PLAYER_GUILD_UPDATE" }, poll = "slow", fn = function(u)
        if Setting("unitframes.guild", true) == false then return "" end
        local g = GetGuildInfo and GetGuildInfo(u)
        if not IsSecret(g) and (g == nil or g == "") then return "" end
        return "<%s>", g
    end },
    level = { events = { "UNIT_LEVEL", "PLAYER_LEVEL_UP" }, fn = function(u)
        local lvl = UnitLevel(u)
        if not IsSecret(lvl) and (lvl == nil or lvl < 1) then return "??" end
        return "%s", lvl
    end },
    class = { events = { "UNIT_NAME_UPDATE" }, fn = function(u)
        local c = UnitClass and UnitClass(u)
        if not IsSecret(c) and c == nil then return "" end
        return "%s", c
    end },
    race = { events = { "UNIT_NAME_UPDATE" }, fn = function(u)
        local r
        if UnitIsPlayer and UnitIsPlayer(u) then r = UnitRace and UnitRace(u)
        else r = UnitCreatureType and UnitCreatureType(u) end
        if not IsSecret(r) and r == nil then return "" end
        return "%s", r
    end },
    classification = { events = { "UNIT_CLASSIFICATION_CHANGED" }, fn = function(u)
        local c = UnitClassification and UnitClassification(u)
        if IsSecret(c) then return "" end
        local label = CLASSIFICATION[c or ""]
        if not label then return "" end
        return "%s", label
    end },

    health = { events = UNIT_EVENTS_HEALTH, fn = function(u) return "%s / %s", Short(UnitHealth(u)), Short(UnitHealthMax(u)) end },
    ["health.current"] = { events = UNIT_EVENTS_HEALTH, fn = function(u) return "%s", Short(UnitHealth(u)) end },
    ["health.max"] = { events = UNIT_EVENTS_HEALTH, fn = function(u) return "%s", Short(UnitHealthMax(u)) end },
    ["health.percent"] = { events = UNIT_EVENTS_HEALTH, fn = function(u)
        return PercentPiece(Percent(HealthPctFn(u), UnitHealth(u), UnitHealthMax(u)))
    end },
    ["health.full"] = { events = UNIT_EVENTS_HEALTH, fn = function(u)
        local cur, max = UnitHealth(u), UnitHealthMax(u)
        return FullPiece(cur, max, Percent(HealthPctFn(u), cur, max))
    end },
    ["health.deficit"] = { events = UNIT_EVENTS_HEALTH, fn = function(u)
        if UnitHealthMissing then
            local ok, m = pcall(UnitHealthMissing, u)
            if ok and IsSecret(m) then return "-%s", Short(m) end
            if ok and tonumber(m) then
                if m <= 0 then return "" end
                return "-%s", Short(m)
            end
        end
        local cur, max = Num(UnitHealth(u)), Num(UnitHealthMax(u))
        if not cur or not max or max - cur <= 0 then return "" end
        return "-%s", Short(max - cur)
    end },

    power = { events = UNIT_EVENTS_POWER, fn = function(u) return "%s / %s", Short(UnitPower(u)), Short(UnitPowerMax(u)) end },
    ["power.current"] = { events = UNIT_EVENTS_POWER, fn = function(u) return "%s", Short(UnitPower(u)) end },
    ["power.max"] = { events = UNIT_EVENTS_POWER, fn = function(u) return "%s", Short(UnitPowerMax(u)) end },
    ["power.percent"] = { events = UNIT_EVENTS_POWER, fn = function(u)
        return PercentPiece(Percent(PowerPctFn(u), UnitPower(u), UnitPowerMax(u)))
    end },
    ["power.full"] = { events = UNIT_EVENTS_POWER, fn = function(u)
        local cur, max = UnitPower(u), UnitPowerMax(u)
        return FullPiece(cur, max, Percent(PowerPctFn(u), cur, max))
    end },

    heal = { events = UNIT_EVENTS_PRED, fn = function(u)
        local h = IncomingHeal(u)
        if IsSecret(h) then return "+%s", Short(h) end
        h = tonumber(h)
        if not h or h <= 0 then return "" end
        return "+%s", Short(h)
    end },
    ["heal.percent"] = { events = UNIT_EVENTS_PRED, fn = function(u)
        local cur, max, h = Num(UnitHealth(u)), Num(UnitHealthMax(u)), Num(IncomingHeal(u))
        if not cur or not max or max <= 0 or not h then return "" end
        return "%.0f%%", math.min(100, (cur + h) / max * 100)
    end },
    absorb = { events = UNIT_EVENTS_PRED, fn = function(u)
        local a = Absorbs(u)
        if IsSecret(a) then return "%s", Short(a) end
        a = tonumber(a)
        if not a or a <= 0 then return "" end
        return "%s", Short(a)
    end },
    ["absorb.percent"] = { events = UNIT_EVENTS_PRED, fn = function(u)
        local cur, max = Num(UnitHealth(u)), Num(UnitHealthMax(u))
        local h, a = Num(IncomingHeal(u)) or 0, Num(Absorbs(u))
        if not cur or not max or max <= 0 or not a then return "" end
        return "%.0f%%", math.min(100, (cur + h + a) / max * 100)
    end },

    cast = { events = UNIT_EVENTS_CAST, fn = function(u)
        local name = CastInfo(u)
        if type(name) == "nil" then return "" end
        return "%s", name
    end },
    ["cast.time"] = { events = UNIT_EVENTS_CAST, poll = "fast", fn = function(u)
        local name, _, endMS = CastInfo(u)
        endMS = Num(endMS)
        if type(name) == "nil" or not endMS then return "" end
        local left = endMS / 1000 - GetTime()
        if left < 0 then left = 0 end
        return "%.1f", left
    end },
    threat = { events = UNIT_EVENTS_THREAT, poll = "slow", fn = function(u)
        local t = Threat(u)
        if not IsSecret(t) and t == nil then return "" end
        return "%.0f%%", t
    end },

    xp = { events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" }, fn = function()
        local cur, max = UnitXP("player"), UnitXPMax("player")
        if Num(max) == 0 then return "" end
        return "%s / %s", Short(cur), Short(max)
    end },
    ["xp.percent"] = { events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" }, fn = function()
        local cur, max = Num(UnitXP("player")), Num(UnitXPMax("player"))
        if not cur or not max or max <= 0 then return "" end
        return "%.1f%%", cur / max * 100
    end },
    -- "27.4K / 100K (27.4%)  Rested 15K (15%)" (the rested part only while there is rested XP)
    ["xp.full"] = { events = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP" }, fn = function()
        local cur, max = Num(UnitXP("player")), Num(UnitXPMax("player"))
        if not cur or not max or max <= 0 then return "" end
        local r = Num(B.Rested())
        if r and r > 0 then
            return "%s / %s (%.1f%%)  Rested %s (%d%%)", Short(cur), Short(max), cur / max * 100, Short(r),
                math.floor(r / max * 100 + 0.5)
        end
        return "%s / %s (%.1f%%)", Short(cur), Short(max), cur / max * 100
    end },
    ["xp.rested.percent"] = { events = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP" }, fn = function()
        local max, r = Num(UnitXPMax("player")), Num(B.Rested())
        if not r or r <= 0 or not max or max <= 0 then return "" end
        return "%d%%", math.floor(r / max * 100 + 0.5)
    end },
    ["xp.rested"] = { events = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP" }, fn = function()
        local r = B.Rested()
        if not r or r <= 0 then return "" end
        return "+%s", Short(r)
    end },
    money = { events = { "PLAYER_MONEY" }, fn = function() return Money() end },
    combo = { events = { "UNIT_POWER_FREQUENT", "PLAYER_TARGET_CHANGED" }, fn = function()
        local c
        if GetComboPoints then c = GetComboPoints("player", "target") end
        if (c == nil or c == 0) and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
            c = UnitPower("player", Enum.PowerType.ComboPoints)
        end
        if IsSecret(c) then return "%s", c end
        if not tonumber(c) or c <= 0 then return "" end
        return "%d", c
    end },
}
-- Format 1 names
UNIT_TOKENS["health.value"] = UNIT_TOKENS.health
UNIT_TOKENS["power.value"] = UNIT_TOKENS.power
UNIT_TOKENS["xp.current"] = { events = { "PLAYER_XP_UPDATE" }, fn = function() return "%s", Short(UnitXP("player")) end }

local function GroupUnits()
    local list = { "player" }
    if IsInRaid and IsInRaid() then
        list = {}
        for i = 1, 40 do list[#list + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do list[#list + 1] = "party" .. i end
    end
    return list
end

local function TrackedQuest()
    if C_QuestLog and C_QuestLog.GetQuestIDForQuestWatchIndex then
        local ok, id = pcall(C_QuestLog.GetQuestIDForQuestWatchIndex, 1)
        if ok and id then return id end
    end
    return nil
end

local TOKENS = {
    text = { fn = function() return "" end },
    ["chat.tab"] = { events = { "UPDATE_CHAT_WINDOWS" }, poll = "slow", fn = function()
        local f = SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
        local name = f and f.name
        if (not name or name == "") and f and GetChatWindowInfo and f.GetID then name = GetChatWindowInfo(f:GetID()) end
        if not name then return "" end
        return "%s", name
    end },
    ["chat.channel"] = { poll = "slow", fn = function()
        local eb = (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()) or (DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox)
        if not eb or not eb.GetAttribute then return "" end
        local chatType = eb:GetAttribute("chatType")
        if chatType == "CHANNEL" and GetChannelName then
            local target = eb:GetAttribute("channelTarget")
            local id, name = GetChannelName(target or 0)
            if id and name then return "[%s. %s]", id, name end
        end
        local label = chatType and _G[chatType]
        if type(label) ~= "string" then return "" end
        return "[%s]", label
    end },
    ["chat.last"] = { events = { "CHAT_MSG_SAY" }, fn = function()
        if B.lastChat == "" then return "" end
        return "%s", B.lastChat
    end },
    ["quest.title"] = { events = { "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED" }, poll = "slow", fn = function()
        local id = TrackedQuest()
        if id and C_QuestLog.GetTitleForQuestID then
            local t = C_QuestLog.GetTitleForQuestID(id)
            if t then return "%s", t end
        end
        if GetQuestIndexForWatch and GetQuestLogTitle then
            local index = GetQuestIndexForWatch(1)
            if index then
                local t = GetQuestLogTitle(index)
                if t then return "%s", t end
            end
        end
        return ""
    end },
    ["quest.objective"] = { events = { "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED" }, poll = "slow", fn = function()
        local id = TrackedQuest()
        if id and C_QuestLog.GetQuestObjectives then
            local obj = C_QuestLog.GetQuestObjectives(id)
            if type(obj) == "table" then
                for _, o in ipairs(obj) do
                    if o.text and not o.finished then return "%s", o.text end
                end
                if obj[1] and obj[1].text then return "%s", obj[1].text end
            end
        end
        if GetQuestIndexForWatch and GetQuestLogLeaderBoard then
            local index = GetQuestIndexForWatch(1)
            if index then
                local t = GetQuestLogLeaderBoard(1, index)
                if t then return "%s", t end
            end
        end
        return ""
    end },
    ["quest.count"] = { events = { "QUEST_LOG_UPDATE" }, poll = "slow", fn = function()
        local n
        if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
            local _, quests = C_QuestLog.GetNumQuestLogEntries()
            n = quests
        elseif GetNumQuestLogEntries then
            local _, quests = GetNumQuestLogEntries()
            n = quests
        end
        if not n then return "" end
        local max = (C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept())
            or MAX_QUESTS or 25
        return "%d/%d", n, max
    end },
    ["map.zone"] = { events = { "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "PLAYER_ENTERING_WORLD" }, fn = function()
        return "%s", GetZoneText and GetZoneText() or ""
    end },
    ["map.subzone"] = { events = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }, fn = function()
        local s = GetSubZoneText and GetSubZoneText() or ""
        if s == "" and GetMinimapZoneText then s = GetMinimapZoneText() or "" end
        return "%s", s
    end },
    ["minimap.zone"] = { events = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }, fn = function()
        return "%s", GetMinimapZoneText and GetMinimapZoneText() or ""
    end },
    ["map.coords"] = { poll = "fast", fn = function()
        if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
            local map = C_Map.GetBestMapForUnit("player")
            local pos = map and C_Map.GetPlayerMapPosition(map, "player")
            if pos and pos.GetXY then
                local x, y = pos:GetXY()
                if x and y and not IsSecret(x) and (x > 0 or y > 0) then return "%.1f, %.1f", x * 100, y * 100 end
            end
            return ""
        end
        if GetPlayerMapPosition then
            local x, y = GetPlayerMapPosition("player")
            if x and y and (x > 0 or y > 0) then return "%.1f, %.1f", x * 100, y * 100 end
        end
        return ""
    end },
    ["clock.time"] = { poll = "slow", fn = function() return "%s", date and date("%H:%M") or "" end },
    ["clock.date"] = { poll = "slow", fn = function() return "%s", date and date("%d %b") or "" end },
    -- meters (Meter.lua)
    ["meter.dps"] = { events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }, poll = "slow", fn = function()
        if S.Meter then return S.Meter.TextDps() end
        return ""
    end },
    ["meter.top"] = { events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }, poll = "slow", fn = function(_, w)
        if S.Meter then return S.Meter.TextTop(w) end
        return ""
    end },
    ["meter.title"] = { poll = "slow", fn = function(_, w)
        if S.Meter then return S.Meter.TextTitle(w) end
        return "%s", "Current Damage"
    end },
    ["threat.percent"] = { events = UNIT_EVENTS_THREAT, poll = "slow", fn = function()
        if not UnitExists("target") then return "" end
        local t = Threat("target")
        if not IsSecret(t) and t == nil then return "" end
        return "%.0f%%", t
    end },
    ["threat.tank"] = { events = UNIT_EVENTS_THREAT, poll = "slow", fn = function()
        if not UnitExists("target") or not UnitDetailedThreatSituation then return "" end
        for _, u in ipairs(GroupUnits()) do
            if UnitExists(u) then
                local ok, tanking = pcall(UnitDetailedThreatSituation, u, "target")
                if ok and not IsSecret(tanking) and tanking then return "%s", (UnitName(u)) end
            end
        end
        return ""
    end },
    ["system.fps"] = { poll = "fast", fn = function() return "%.0f fps", GetFramerate and GetFramerate() or 0 end },
    ["system.latency"] = { poll = "slow", fn = function()
        if not GetNetStats then return "" end
        local _, _, home, world = GetNetStats()
        return "%d ms", world or home or 0
    end },
    ["bags.money"] = { events = { "PLAYER_MONEY" }, poll = "slow", fn = function()
        if S.Bags and S.Bags.MoneyText then return "%s", S.Bags.MoneyText() end
        return Money()
    end },
    ["bags.free"] = { events = { "BAG_UPDATE" }, poll = "slow", fn = function()
        local free, total = 0, 0
        local numFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
        local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
        if not numFree or not numSlots then return "" end
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            free = free + (numFree(bag) or 0)
            total = total + (numSlots(bag) or 0)
        end
        return "%d/%d", free, total
    end },
}
TOKENS["chat.last"].events = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL",
    "CHAT_MSG_INSTANCE_CHAT" }
local CHAT_EVENTS = {}
for _, e in ipairs(TOKENS["chat.last"].events) do CHAT_EVENTS[e] = true end

-- Returns the token definition and unit for an id, or nil for ids this addon can't show.
-- {setting:<key>}: the label of a setting (S.Config), refreshed when any setting changes.
local settingDefs = {}
B.settingTexts = {}
local function SettingDef(key)
    local d = settingDefs[key]
    if not d then
        d = { setting = key, fn = function()
            local label = ""
            if S.Config and S.Config.Label then
                local ok, s = pcall(S.Config.Label, key)
                if ok and s ~= nil then label = tostring(s) end
            end
            return "%s", label
        end }
        settingDefs[key] = d
    end
    return d
end

function B.ParseId(id)
    if type(id) ~= "string" then return nil end
    local settingKey = id:match("^setting:(.+)$")
    if settingKey then return SettingDef(settingKey), nil end
    local unit, rest = id:match("^uf%.([%w]+)%.(.+)$")
    if unit then
        if unit == "raid" then unit = "raid1" end
        if not VALID_UNIT[unit] then return nil end
        return UNIT_TOKENS[rest], unit
    end
    return TOKENS[id], nil
end

---------------------------------------------------------------------------
-- Bar sources: return cur, max, heal, absorb, pctFn, extra (cur/max may be secret).
-- extra (optional, reused between calls): cast bars { casting, channel, duration },
-- XP bars { rested }. A source with cast = true is a cast bar (hidden while idle).
---------------------------------------------------------------------------
local castExtra, xpExtra = {}, {}
local BAR_UNIT = {
    health = { events = UNIT_EVENTS_PRED, fn = function(u)
        return UnitHealth(u), UnitHealthMax(u), IncomingHeal(u), Absorbs(u), HealthPctFn(u)
    end },
    power = { events = UNIT_EVENTS_POWER, fn = function(u)
        return UnitPower(u), UnitPowerMax(u), nil, nil, PowerPctFn(u)
    end },
    cast = { events = UNIT_EVENTS_CAST, poll = "frame", cast = true, fn = function(u)
        local name, startMS, endMS, channel = CastInfo(u)
        castExtra.casting = type(name) ~= "nil"
        castExtra.channel = channel == true
        castExtra.duration = nil
        startMS, endMS = Num(startMS), Num(endMS)
        if not castExtra.casting or not startMS or not endMS or endMS <= startMS then return 0, 1, nil, nil, nil, castExtra end
        castExtra.duration = endMS - startMS
        local f = (GetTime() * 1000 - startMS) / (endMS - startMS)
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        if channel then f = 1 - f end
        return f, 1, nil, nil, nil, castExtra
    end },
    threat = { events = UNIT_EVENTS_THREAT, poll = "slow", fn = function(u)
        local t = Num(Threat(u))
        return t or 0, 100
    end },
    xp = { events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION" }, fn = function()
        xpExtra.rested = B.Rested()
        return UnitXP("player"), UnitXPMax("player"), nil, nil, nil, xpExtra
    end },
    ["xp.rested"] = { events = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP" }, fn = function()
        local cur, max, r = Num(UnitXP("player")), Num(UnitXPMax("player")), B.Rested() or 0
        if not cur or not max then return 0, 1 end
        return math.min(max, cur + (r or 0)), max
    end },
    reputation = { events = { "UPDATE_FACTION" }, fn = function()
        if C_Reputation and C_Reputation.GetWatchedFactionData then
            local d = C_Reputation.GetWatchedFactionData()
            if d and d.nextReactionThreshold and d.currentReactionThreshold and d.currentStanding then
                return d.currentStanding - d.currentReactionThreshold, d.nextReactionThreshold - d.currentReactionThreshold
            end
        end
        if GetWatchedFactionInfo then
            local name, _, lo, hi, value = GetWatchedFactionInfo()
            if name and hi and lo and value then return value - lo, hi - lo end
        end
        return 0, 1
    end },
}
local function MirrorTimer(which)
    return { poll = "fast", fn = function()
        if not GetMirrorTimerInfo or not GetMirrorTimerProgress then return 0, 1 end
        for i = 1, (MIRRORTIMER_NUMTIMERS or 3) do
            local timer, _, max = GetMirrorTimerInfo(i)
            if timer == which and max and max > 0 then
                return GetMirrorTimerProgress(timer) or 0, max
            end
        end
        return 0, 1
    end }
end
local BAR_GLOBAL = {
    ["meter.row"] = { fn = function() return 0, 1 end },
    ["threat.percent"] = { events = UNIT_EVENTS_THREAT, poll = "slow", fn = function()
        if not UnitExists("target") then return 0, 100 end
        return Num(Threat("target")) or 0, 100
    end },
    ["mirror.breath"] = MirrorTimer("BREATH"),
    ["mirror.fatigue"] = MirrorTimer("EXHAUSTION"),
}

function B.ParseBarSource(source)
    if type(source) ~= "string" then return nil end
    local unit, rest = source:match("^uf%.([%w]+)%.(.+)$")
    if unit then
        if unit == "raid" then unit = "raid1" end
        if not VALID_UNIT[unit] then return nil end
        return BAR_UNIT[rest], unit
    end
    return BAR_GLOBAL[source], nil
end

---------------------------------------------------------------------------
-- Widgets. A widget is a table with:
--   update(w)   draws the current value
--   units       set of units it follows (refreshed when they change)
--   events      set of events that change it
--   poll        "frame" (every frame), "fast" (4 times a second), "slow" (once a second) or nil
--   frame       the frame it lives in (polling skips hidden widgets)
---------------------------------------------------------------------------
B.byUnit = {}      -- unit -> list of widgets
B.byEvent = {}     -- event -> list of widgets
B.polled = { frame = {}, fast = {}, slow = {} }
B.all = {}

local ev = CreateFrame("Frame")
local registered = {}
local function Listen(e)
    if registered[e] then return end
    registered[e] = true
    if not pcall(ev.RegisterEvent, ev, e) then S.Debug("Event not available: " .. e) end
end

local pollFrame
local function EnsurePolling()
    if pollFrame then return end
    pollFrame = CreateFrame("Frame")
    local tFrame, tFast, tSlow, tUnits = 0, 0, 0, 0
    pollFrame:SetScript("OnUpdate", function(_, dt)
        if not S.built then return end
        tFrame, tFast, tSlow, tUnits = tFrame + dt, tFast + dt, tSlow + dt, tUnits + dt
        local function run(list)
            for _, w in ipairs(list) do
                if not w.frame or w.frame:IsVisible() then B.Update(w) end
            end
        end
        if tFrame >= 0.03 then tFrame = 0; run(B.polled.frame) end
        if tFast >= 0.25 then tFast = 0; run(B.polled.fast) end
        if tSlow >= 1 then tSlow = 0; run(B.polled.slow) end
        if tUnits >= 0.25 then
            tUnits = 0
            for unit in pairs(POLLED) do B.RefreshUnit(unit) end
        end
    end)
end

function B.Register(w)
    B.all[#B.all + 1] = w
    for unit in pairs(w.units or {}) do
        B.byUnit[unit] = B.byUnit[unit] or {}
        table.insert(B.byUnit[unit], w)
        if POLLED[unit] then EnsurePolling() end
    end
    for e in pairs(w.events or {}) do
        B.byEvent[e] = B.byEvent[e] or {}
        table.insert(B.byEvent[e], w)
        Listen(e)
    end
    if w.poll and B.polled[w.poll] then
        table.insert(B.polled[w.poll], w)
        EnsurePolling()
    end
    if w.frame and w.frame.HookScript then
        w.frame:HookScript("OnShow", function() B.Update(w) end)
    end
    return w
end

local updateErrors = {}
function B.Update(w)
    if w.disabled then return end
    if w.unit and not UnitExists(w.unit) then
        if w.clear then pcall(w.clear, w) end
        return
    end
    local ok, err = pcall(w.update, w)
    if not ok and not updateErrors[w] then
        updateErrors[w] = true
        S.Warn("upd:" .. tostring(w.name), "Could not update '" .. tostring(w.name) .. "': " .. tostring(err))
    end
end

function B.RefreshUnit(unit)
    local list = B.byUnit[unit]
    if not list then return end
    for _, w in ipairs(list) do B.Update(w) end
end

function B.RefreshAll()
    for _, w in ipairs(B.all) do B.Update(w) end
end

---------------------------------------------------------------------------
-- Text widgets
---------------------------------------------------------------------------
local function CountArgs(piece)
    local n = 0
    for _ in piece:gsub("%%%%", ""):gmatch("%%") do n = n + 1 end
    return n
end

local function UpdateText(w)
    local fmt, args, n = {}, {}, 0
    for _, part in ipairs(w.parts) do
        if part.lit then
            fmt[#fmt + 1] = part.lit
        else
            local res = { pcall(part.def.fn, part.unit, w) }
            if res[1] and type(res[2]) == "string" then
                local piece = res[2]
                local want = CountArgs(piece)
                fmt[#fmt + 1] = piece
                for k = 1, want do
                    local a = res[2 + k]
                    if type(a) == "nil" then a = "" end
                    n = n + 1
                    args[n] = a
                end
            end
        end
    end
    local f = table.concat(fmt)
    if w.nameUnit and w.baseColor then B.ColorName(w) end
    if pcall(w.fs.SetFormattedText, w.fs, f, unpack(args, 1, n)) then return end
    local ok, s = pcall(string.format, f, unpack(args, 1, n))
    if not (ok and pcall(w.fs.SetText, w.fs, s)) then w.fs:SetText("") end
end

-- Parses "{id} text {id}" into parts. Unknown ids show nothing.
local function ParseTemplate(template, w)
    local pos = 1
    local parts = {}
    while pos <= #template do
        local a, b, id = template:find("{([%w%._:]+)}", pos)
        if not a then
            parts[#parts + 1] = { lit = template:sub(pos):gsub("%%", "%%%%") }
            break
        end
        if a > pos then parts[#parts + 1] = { lit = template:sub(pos, a - 1):gsub("%%", "%%%%") } end
        local def, unit = B.ParseId(id)
        if def then
            parts[#parts + 1] = { def = def, unit = unit }
            if def.setting then w.setting = true end
            if unit then w.units[unit] = true end
            if unit and id:match("%.name$") then w.nameUnit = w.nameUnit or unit end
            for _, e in ipairs(def.events or {}) do w.events[e] = true end
            if def.poll == "fast" or (def.poll == "slow" and w.poll ~= "fast") then w.poll = def.poll end
        else
            S.Debug("Text '" .. tostring(w.name) .. "': {" .. id .. "} is not supported and stays empty.")
        end
        pos = b + 1
    end
    -- lit parts may carry a second return value from gsub; keep only the string
    for _, p in ipairs(parts) do
        if p.lit then p.lit = tostring(p.lit) end
    end
    return parts
end

-- Name texts ({uf.<unit>.name}) of players take their class colour while unitframes.classcolors
-- is on, else the text's own colour (w.baseColor).
function B.ColorName(w)
    local c = w.baseColor
    local r, g, b, a = c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    if Setting("unitframes.classcolors", true) ~= false and UnitIsPlayer then
        local ok, isPlayer = pcall(UnitIsPlayer, w.nameUnit)
        if ok and isPlayer and not IsSecret(isPlayer) and UnitClass then
            local _, class = UnitClass(w.nameUnit)
            if type(class) == "string" and not IsSecret(class) then
                local cc = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
                if cc then r, g, b = cc.r, cc.g, cc.b end
            end
        end
    end
    w.fs:SetTextColor(r, g, b, a)
end

-- opts (optional): nameFormat = "full" | "first" | "last" (text.name; nil = the setting names.format),
-- color = { r, g, b, a } (the text's own colour, for class-coloured names)
function B.AttachText(fs, frame, template, name, opts)
    local w = { kind = "text", fs = fs, frame = frame, name = name, units = {}, events = {}, update = UpdateText }
    if type(opts) == "table" then
        local nf = opts.nameFormat
        if nf == "full" or nf == "first" or nf == "last" then w.nameFormat = nf end
        if type(opts.color) == "table" then w.baseColor = opts.color end
    end
    w.parts = ParseTemplate(tostring(template or ""), w)
    if w.setting then B.settingTexts[#B.settingTexts + 1] = w end
    B.Register(w)
    B.Update(w)
    return w
end

---------------------------------------------------------------------------
-- Bar widgets
--   w.single = { bar = StatusBar, clip = Frame, smooth = bool }   one bar filling in one direction
--   w.singleHeal / singleAbsorb / singleRested / singleLag         its overlays (same shape)
--   w.fill / w.heal / w.absorb / w.rested / w.lag = list of slices { bar = StatusBar, f0, f1, x, y, w, h, dir }
--   w.fallback = single bar used when values are secret and curves are missing
--   w.spark = { holder, glow, core }, w.sparkBox = { x, y, w, h, dir } (single bars)
--   w.castFrame = what to hide while a cast bar's unit isn't casting (the layer, or a cast bar parent)
---------------------------------------------------------------------------
local function SetSingle(s, cur, max)
    local bar = s.bar
    if not IsSecret(max) then
        max = tonumber(max) or 0
        if max <= 0 then
            bar:SetMinMaxValues(0, 1)
            bar:SetValue(0)
            if s.clip then s.clip:Hide() end
            return
        end
    end
    -- A StatusBar may hide its fill texture at 0, leaving the clip frame at an
    -- old size; so hide the SVG fill when the bar is known to be empty.
    if IsSecret(cur) then
        if s.clip then s.clip:Show() end
    else
        cur = tonumber(cur) or 0
        if s.clip then s.clip:SetShown(cur > 0) end
    end
    bar:SetMinMaxValues(0, max)
    if not (B.interp and s.smooth and pcall(bar.SetValue, bar, cur, B.interp)) then
        bar:SetValue(cur)
    end
end
B.SetSingle = SetSingle

-- Shows `frac` (0..1) of the bar on a set of slices.
function B.SetSlices(set, frac)
    if not set then return end
    for _, s in ipairs(set) do
        local v = (frac - s.f0) / (s.f1 - s.f0)
        if v < 0 then v = 0 elseif v > 1 then v = 1 end
        if s.v ~= v then
            s.v = v
            s.bar:SetValue(v)
        end
    end
end

-- The Lag Bar: `frac` of the bar at its end (a cast), or at its start (a channel,
-- which empties towards the start). The overlay fills backwards for a cast.
function B.SetLag(w, frac, channel)
    frac = tonumber(frac) or 0
    if w.singleLag then
        local s = w.singleLag
        local rev = (not channel) ~= (s.bar.sUIteRev == true)
        if s.rev ~= rev then
            s.rev = rev
            pcall(s.bar.SetReverseFill, s.bar, rev)
        end
        SetSingle(s, frac, 1)
    end
    if w.lag then
        local from = 1 - frac
        for _, s in ipairs(w.lag) do
            local v
            if channel then v = (frac - s.f0) / (s.f1 - s.f0) else v = (s.f1 - from) / (s.f1 - s.f0) end
            if v < 0 then v = 0 elseif v > 1 then v = 1 end
            local rev = (not channel) ~= (s.bar.sUIteRev == true)
            if s.rev ~= rev then
                s.rev = rev
                pcall(s.bar.SetReverseFill, s.bar, rev)
                s.v = nil
            end
            if s.v ~= v then
                s.v = v
                s.bar:SetValue(v)
            end
        end
    end
end

-- The spark: a bright line across the bar at its fill edge (frac 0..1, nil hides it).
local SPARK_GLOW, SPARK_CORE = 7, 2
function B.PlaceSpark(w, frac)
    local sp = w.spark
    if not sp then return end
    if w.def and w.def.cast and Setting("castbar.spark", true) == false then   -- cast bars: castbar.spark
        sp.holder:Hide()
        return
    end
    if type(frac) ~= "number" or frac <= 0.001 or frac >= 0.999 then
        sp.holder:Hide()
        return
    end
    local box, t
    if w.fill and #w.fill > 0 then
        for _, s in ipairs(w.fill) do
            if frac >= s.f0 and frac <= s.f1 then box = s break end
        end
        if not box or not box.w then sp.holder:Hide() return end
        t = (frac - box.f0) / math.max(0.0001, box.f1 - box.f0)
    else
        box, t = w.sparkBox, frac
        if not box then sp.holder:Hide() return end
    end
    local x, y, bw, bh, dir = box.x or 0, box.y or 0, box.w or 1, box.h or 1, tostring(box.dir or "RIGHT"):upper()
    local cx, cy, across, vertical
    if dir == "UP" or dir == "DOWN" then
        cx, cy = x + bw / 2, (dir == "DOWN") and (y + t * bh) or (y + (1 - t) * bh)
        across, vertical = bw, true
    else
        cx, cy = (dir == "LEFT") and (x + (1 - t) * bw) or (x + t * bw), y + bh / 2
        across, vertical = bh, false
    end
    for _, part in ipairs({ { sp.glow, SPARK_GLOW }, { sp.core, SPARK_CORE } }) do
        local tex, along = part[1], part[2]
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", w.frame, "TOPLEFT", cx, -cy)
        if vertical then tex:SetSize(across, along) else tex:SetSize(along, across) end
    end
    sp.holder:Show()
end

-- Cast bars are hidden while the unit isn't casting (and shown while frames are unlocked).
function B.ShowCast(w, on)
    local target = w.castFrame
    if not target then return end
    if on or S.unlocked then
        if target.sUIteDef and not target.sUIteOn then return end   -- a parent that is turned off
        if not target:IsShown() then
            if InCombatLockdown() and target.IsProtected and target:IsProtected() then return end
            target:Show()
        end
    elseif target:IsShown() then
        if InCombatLockdown() and target.IsProtected and target:IsProtected() then return end
        target:Hide()
    end
end

local function ShowSets(w, on)
    for _, set in pairs({ w.fill or false, w.heal or false, w.absorb or false, w.rested or false, w.lag or false }) do
        if set then
            for _, s in ipairs(set) do s.bar:SetShown(on) end
        end
    end
    if w.fallback then w.fallback.bar:SetShown(not on) end
end

local function UpdateBar(w)
    local cur, max, heal, absorb, pctFn, extra = w.def.fn(w.unit)
    if w.colorize then pcall(w.colorize, w, cur, max, pctFn) end   -- power / health colours (Render.BarColor)
    if w.def.cast then
        local casting = type(extra) == "table" and extra.casting == true
        B.ShowCast(w, casting)
        if w.lagOn then
            local lagOn = Setting("castbar.lag", true) ~= false
            B.SetLag(w, casting and lagOn and LagFraction(extra.duration) or 0, casting and extra.channel)
        end
    end
    local rested = type(extra) == "table" and Num(extra.rested) or 0
    if w.single then
        SetSingle(w.single, cur, max)
        local c, m = Num(cur), Num(max)
        local known = c ~= nil and m ~= nil and m > 0
        if w.singleHeal or w.singleAbsorb then
            if known then
                local h = c + (Num(heal) or 0)
                if w.singleHeal then SetSingle(w.singleHeal, math.min(h, m), m) end
                if w.singleAbsorb then SetSingle(w.singleAbsorb, math.min(h + (Num(absorb) or 0), m), m) end
            else
                -- secret values: heals and shields can't be placed without math
                if w.singleHeal then SetSingle(w.singleHeal, 0, 1) end
                if w.singleAbsorb then SetSingle(w.singleAbsorb, 0, 1) end
            end
        end
        if w.singleRested then
            if known then SetSingle(w.singleRested, math.min(c + rested, m), m) else SetSingle(w.singleRested, 0, 1) end
        end
        if w.spark then B.PlaceSpark(w, known and c / m or nil) end
        return
    end
    if not IsSecret(cur) and not IsSecret(max) then
        if w.showingFallback then ShowSets(w, true); w.showingFallback = false end
        cur, max = tonumber(cur) or 0, tonumber(max) or 0
        local f = max > 0 and cur / max or 0
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        B.SetSlices(w.fill, f)
        local h = Num(heal) or 0
        local a = Num(absorb) or 0
        if w.heal then B.SetSlices(w.heal, max > 0 and math.min(1, (cur + h) / max) or 0) end
        if w.absorb then B.SetSlices(w.absorb, max > 0 and math.min(1, (cur + h + a) / max) or 0) end
        if w.rested then B.SetSlices(w.rested, max > 0 and math.min(1, (cur + rested) / max) or 0) end
        if w.spark then B.PlaceSpark(w, f) end
        return
    end
    if w.spark then w.spark.holder:Hide() end
    B.SetSlices(w.rested, 0)
    -- Secret values: no math. Each slice asks the game how full it is.
    if pctFn and curvesOk then
        if w.showingFallback then ShowSets(w, true); w.showingFallback = false end
        for _, s in ipairs(w.fill) do
            local c = SliceCurve(s.f0, s.f1)
            if not c then break end
            s.v = nil
            s.bar:SetValue(pctFn(c))
        end
        B.SetSlices(w.heal, 0)     -- incoming heals and shields can't be placed without math
        B.SetSlices(w.absorb, 0)
        return
    end
    if w.fallback then
        if not w.showingFallback then ShowSets(w, false); w.showingFallback = true end
        SetSingle(w.fallback, cur, max)
    end
end

-- w must hold single or fill/heal/absorb (see above). Returns false if the source is unknown.
function B.AttachBar(w, source)
    local def, unit = B.ParseBarSource(source)
    if not def then
        S.Warn("src:" .. tostring(source), "Bar '" .. tostring(w.name) .. "' tracks '" .. tostring(source)
            .. "', which this version of sUIte doesn't know.")
        return false
    end
    w.def, w.unit, w.update = def, unit, UpdateBar
    w.units, w.events = {}, {}
    if unit then w.units[unit] = true end
    for _, e in ipairs(def.events or {}) do w.events[e] = true end
    w.poll = def.poll
    w.lagOn = (w.lag ~= nil or w.singleLag ~= nil) and def.cast == true
    if not def.cast then w.castFrame = nil end
    w.clear = function(self)
        if self.single then SetSingle(self.single, 0, 0) end
        if self.singleHeal then SetSingle(self.singleHeal, 0, 0) end
        if self.singleAbsorb then SetSingle(self.singleAbsorb, 0, 0) end
        if self.singleRested then SetSingle(self.singleRested, 0, 0) end
        B.SetSlices(self.fill, 0); B.SetSlices(self.heal, 0); B.SetSlices(self.absorb, 0); B.SetSlices(self.rested, 0)
        if self.lagOn then B.SetLag(self, 0, false) end
        if self.spark then self.spark.holder:Hide() end
        if self.def and self.def.cast then B.ShowCast(self, false) end
    end
    B.Register(w)
    B.Update(w)
    return true
end

---------------------------------------------------------------------------
-- Format 1 bindings: "<unit>.<value>[.<format>]", "unit" = the parent's unit
---------------------------------------------------------------------------
function B.ConvertBind(bind, parentUnit)
    if type(bind) ~= "string" then return nil, "binding must be text" end
    local parts = {}
    for p in bind:gmatch("[^%.]+") do parts[#parts + 1] = p:lower() end
    local unit, stat, fmt = parts[1], parts[2], parts[3]
    if unit == "unit" then
        unit = parentUnit
        if not unit then return nil, "'" .. bind .. "' uses 'unit' but its parent has no unit" end
    end
    if stat == "xp" then unit = "player" end
    if not unit or not VALID_UNIT[unit] then return nil, "unknown unit in '" .. bind .. "'" end
    if not stat then return nil, "no value in '" .. bind .. "'" end
    return "uf." .. unit .. "." .. stat .. (fmt and ("." .. fmt) or "")
end

-- w = { kind = "bar"|"text", bar = StatusBar, clip = Frame, fs = FontString, name, smooth, frame }
function B.Attach(w, bind, parentUnit)
    local id, err = B.ConvertBind(bind, parentUnit)
    local label = "Layer '" .. tostring(w.name or "?") .. "': "
    if not id then
        S.Warn("bind:" .. tostring(bind) .. tostring(w.name), label .. err)
        return false
    end
    if w.kind == "bar" then
        local source = id:match("^(uf%.[^%.]+%.[^%.]+)")
        local bw = { name = w.name, frame = w.frame, single = { bar = w.bar, clip = w.clip, smooth = w.smooth } }
        return B.AttachBar(bw, source)
    end
    local template = "{" .. id .. "}"
    if id:match("%.xp$") then template = "{" .. id .. "}" end
    B.AttachText(w.fs, w.frame, template, w.name)
    return true
end

---------------------------------------------------------------------------
-- Text of one id, for custom code (sUIte.Value). Only plain (non-secret) text.
---------------------------------------------------------------------------
function B.ValueText(id)
    local def, unit = B.ParseId(id)
    if not def then return "" end
    local res = { pcall(def.fn, unit) }
    if not res[1] or type(res[2]) ~= "string" then return "" end
    for k = 3, #res do
        if IsSecret(res[k]) then return "" end
    end
    local ok, s = pcall(string.format, res[2], unpack(res, 3, 2 + CountArgs(res[2])))
    return ok and s or ""
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UNIT_PET",
                     "UNIT_TARGET", "GROUP_ROSTER_UPDATE", "INSTANCE_ENCOUNTER_ENGAGE_UNIT",
                     "ARENA_OPPONENT_UPDATE" }) do
    Listen(e)
end

local function RefreshList(list, unitFilter)
    if not list then return end
    for _, w in ipairs(list) do
        if not unitFilter or (w.units and w.units[unitFilter]) or not w.units or next(w.units) == nil then
            B.Update(w)
        end
    end
end

ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if CHAT_EVENTS[event] then
        if not IsSecret(arg1) and not IsSecret(arg2) and type(arg1) == "string" then
            local who = type(arg2) == "string" and arg2 or "?"
            if Ambiguate then
                local ok, short = pcall(Ambiguate, who, "short")
                if ok and short then who = short end
            end
            B.lastChat = "[" .. who .. "]: " .. arg1
        end
    end
    if not S.built then return end
    if event == "PLAYER_TARGET_CHANGED" then
        B.RefreshUnit("target"); B.RefreshUnit("targettarget")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        B.RefreshUnit("focus"); B.RefreshUnit("focustarget")
    elseif event == "UNIT_PET" then
        if arg1 == "player" then B.RefreshUnit("pet") end
    elseif event == "UNIT_TARGET" then
        if arg1 == "target" then B.RefreshUnit("targettarget")
        elseif arg1 == "focus" then B.RefreshUnit("focustarget") end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "GROUP_ROSTER_UPDATE"
        or event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" or event == "ARENA_OPPONENT_UPDATE" then
        if event == "PLAYER_ENTERING_WORLD" then B.DetectPercentScale() end
        B.RefreshAll()
    end
    local list = B.byEvent[event]
    if list then
        if event:sub(1, 5) == "UNIT_" and type(arg1) == "string" then
            RefreshList(list, arg1)
        else
            RefreshList(list, nil)
        end
    end
end)

-- Smooth bar movement, if this client supports it.
B.interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut or nil
