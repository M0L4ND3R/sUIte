-- sUIte: data bindings. Connects bars and texts to live game values.
--
-- A binding is a string "<unit>.<value>[.<format>]", for example:
--     "player.health"            bar or text (text shows "current / max")
--     "target.health.percent"    text "87%"
--     "unit.power.current"       "unit" means the parent's unit
--     "player.xp"                bar (player only)
--     "focus.name", "target.level"
--
-- WoW Forever has "secret values": in some situations (combat, PvP) addon
-- code may not do math on health/power. Secrets can still be passed straight
-- to StatusBar:SetValue / SetMinMaxValues and FontString text functions, so
-- this file never compares or calculates with a value that might be secret.

local S = sUIte
local B = {}
S.Bindings = B

B.byUnit = {}           -- unit -> list of widgets
B.pctIs100 = nil        -- does UnitHealthPercent return 0-100 (true) or 0-1 (false/nil)?

local function IsSecret(v)
    return type(v) ~= "nil" and issecretvalue ~= nil and issecretvalue(v) == true
end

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
local function SetBar(w, cur, max)
    local bar = w.bar
    if not IsSecret(max) then
        max = tonumber(max) or 0
        if max <= 0 then
            bar:SetMinMaxValues(0, 1)
            bar:SetValue(0)
            if w.clip then w.clip:Hide() end
            return
        end
    end
    -- A StatusBar may hide its fill texture at 0, leaving the clip frame at an
    -- old size; so hide the SVG fill when the bar is known to be empty.
    -- (Secret values can't be checked; then the clip is simply left shown.)
    if IsSecret(cur) then
        if w.clip then w.clip:Show() end
    else
        cur = tonumber(cur) or 0
        if w.clip then w.clip:SetShown(cur > 0) end
    end
    bar:SetMinMaxValues(0, max)
    if not (B.interp and w.smooth and pcall(bar.SetValue, bar, cur, B.interp)) then
        bar:SetValue(cur)
    end
end

local function SetText(fs, fmt, ...)
    if pcall(fs.SetFormattedText, fs, fmt, ...) then return end
    local first = ...
    if not pcall(fs.SetText, fs, first) then fs:SetText("?") end
end

local function Short(v)
    if AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, v)
        if ok then return s end
    end
    return v
end

-- A curve that turns 0-1 into 0-100, for the *Percent functions.
local curve
local function PercentCurve()
    if curve == nil then
        curve = false
        if C_CurveUtil and C_CurveUtil.CreateCurve then
            local ok, c = pcall(C_CurveUtil.CreateCurve)
            if ok and c then
                c:AddPoint(0, 0)
                c:AddPoint(1, 100)
                curve = c
            end
        end
    end
    return curve or nil
end

-- Returns a 0-100 percent (possibly secret), or nil if it can't be worked out.
-- pctCall(curve) calls UnitHealthPercent/UnitPowerPercent with that curve (or
-- none); it is nil when the client has no such function.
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
    -- Near 0 health both scales look alike; wait for a clearer sample.
    if frac < 0.05 then return end
    B.pctIs100 = math.abs(p - frac * 100) < math.abs(p - frac)
    S.Debug("UnitHealthPercent scale: " .. (B.pctIs100 and "0-100" or "0-1"))
end

local function PercentText(w, pct)
    if not IsSecret(pct) and pct == nil then
        w.fs:SetText("")
    else
        SetText(w.fs, "%.0f%%", pct)
    end
end

-- "cur / max  (69%)"; just "cur / max" when the percent can't be worked out.
local function FullText(w, cur, max, pct)
    if not IsSecret(pct) and pct == nil then
        SetText(w.fs, "%s / %s", Short(cur), Short(max))
    else
        SetText(w.fs, "%s / %s  (%.0f%%)", Short(cur), Short(max), pct)
    end
end

---------------------------------------------------------------------------
-- Value sources. Each has the events that change it, and a function for
-- each widget kind it supports ("bar" and/or "text").
---------------------------------------------------------------------------
local SOURCES = {}

SOURCES.health = {
    events = { "UNIT_HEALTH", "UNIT_MAXHEALTH" },
    bar = function(w)
        SetBar(w, UnitHealth(w.unit), UnitHealthMax(w.unit))
    end,
    text = function(w)
        local u, f = w.unit, w.fmt
        local cur, max = UnitHealth(u), UnitHealthMax(u)
        if f == "percent" then
            PercentText(w, Percent(UnitHealthPercent and function(c) return UnitHealthPercent(u, true, c) end, cur, max))
        elseif f == "full" then
            FullText(w, cur, max, Percent(UnitHealthPercent and function(c) return UnitHealthPercent(u, true, c) end, cur, max))
        elseif f == "current" then
            SetText(w.fs, "%s", Short(cur))
        elseif f == "max" then
            SetText(w.fs, "%s", Short(max))
        else
            SetText(w.fs, "%s / %s", Short(cur), Short(max))
        end
    end,
}

SOURCES.power = {
    events = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" },
    bar = function(w)
        SetBar(w, UnitPower(w.unit), UnitPowerMax(w.unit))
    end,
    text = function(w)
        local u, f = w.unit, w.fmt
        local cur, max = UnitPower(u), UnitPowerMax(u)
        if f == "percent" then
            PercentText(w, Percent(UnitPowerPercent and function(c) return UnitPowerPercent(u, nil, false, c) end, cur, max))
        elseif f == "full" then
            FullText(w, cur, max, Percent(UnitPowerPercent and function(c) return UnitPowerPercent(u, nil, false, c) end, cur, max))
        elseif f == "current" then
            SetText(w.fs, "%s", Short(cur))
        elseif f == "max" then
            SetText(w.fs, "%s", Short(max))
        else
            SetText(w.fs, "%s / %s", Short(cur), Short(max))
        end
    end,
}

SOURCES.xp = {
    playerOnly = true,
    events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" },
    bar = function(w)
        SetBar(w, UnitXP("player"), UnitXPMax("player"))
    end,
    -- XP is never secret, but check anyway before doing math on it.
    text = function(w)
        local cur, max = UnitXP("player"), UnitXPMax("player")
        if IsSecret(cur) or IsSecret(max) then
            SetText(w.fs, "%s / %s", Short(cur), Short(max))
            return
        end
        cur, max = tonumber(cur) or 0, tonumber(max) or 0
        if max <= 0 then w.fs:SetText("") return end        -- max level
        local pct = cur / max * 100
        if w.fmt == "percent" then
            SetText(w.fs, "%.1f%%", pct)
        elseif w.fmt == "full" then
            SetText(w.fs, "%s / %s  (%.1f%%)", Short(cur), Short(max), pct)
        else
            SetText(w.fs, "%s / %s", Short(cur), Short(max))
        end
    end,
}

SOURCES.name = {
    events = { "UNIT_NAME_UPDATE" },
    text = function(w)
        -- UnitName also returns the realm; only the name is wanted.
        if not pcall(w.fs.SetText, w.fs, (UnitName(w.unit))) then w.fs:SetText("") end
    end,
}

SOURCES.level = {
    events = { "UNIT_LEVEL", "PLAYER_LEVEL_UP" },
    text = function(w)
        local lvl = UnitLevel(w.unit)
        if not IsSecret(lvl) and (lvl == nil or lvl < 1) then
            w.fs:SetText("??")
        else
            SetText(w.fs, "%s", lvl)
        end
    end,
}

-- event -> { stat = true }
local EVENT_STATS = {}
for stat, src in pairs(SOURCES) do
    for _, e in ipairs(src.events) do
        EVENT_STATS[e] = EVENT_STATS[e] or {}
        EVENT_STATS[e][stat] = true
    end
end

---------------------------------------------------------------------------
-- Attaching widgets
---------------------------------------------------------------------------
-- Returns unit, stat, format; or nil and an error message.
function B.Parse(bind, parentUnit)
    if type(bind) ~= "string" then return nil, "binding must be text" end
    local parts = {}
    for p in bind:gmatch("[^%.]+") do parts[#parts + 1] = p:lower() end
    local unit, stat, fmt = parts[1], parts[2], parts[3]
    if unit == "unit" then
        unit = parentUnit
        if not unit then return nil, "'" .. bind .. "' uses 'unit' but its parent has no unit" end
    end
    if not unit or not VALID_UNIT[unit] then return nil, "unknown unit in '" .. bind .. "'" end
    if not stat or not SOURCES[stat] then return nil, "unknown value in '" .. bind .. "'" end
    return unit, stat, fmt
end

local pollFrame
local function EnsurePolling()
    if pollFrame then return end
    pollFrame = CreateFrame("Frame")
    local elapsed = 0
    pollFrame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        for unit in pairs(POLLED) do B.RefreshUnit(unit) end
    end)
end

-- w = { kind = "bar"|"text", bar = StatusBar, fs = FontString, name = "...", smooth = bool }
function B.Attach(w, bind, parentUnit)
    local unit, statOrErr, fmt = B.Parse(bind, parentUnit)
    local label = "Layer '" .. tostring(w.name or "?") .. "': "
    if not unit then
        S.Warn("bind:" .. tostring(bind) .. tostring(w.name), label .. statOrErr)
        return false
    end
    local src = SOURCES[statOrErr]
    if not src[w.kind] then
        S.Warn("kind:" .. bind, label .. "'" .. bind .. "' can't be shown as a " .. w.kind .. ".")
        return false
    end
    if src.playerOnly and unit ~= "player" then
        S.Warn("player:" .. bind, label .. "'" .. statOrErr .. "' only works for the player.")
        return false
    end
    w.unit, w.stat, w.fmt, w.update = unit, statOrErr, fmt, src[w.kind]
    B.byUnit[unit] = B.byUnit[unit] or {}
    table.insert(B.byUnit[unit], w)
    if POLLED[unit] then EnsurePolling() end
    return true
end

function B.Update(w)
    if not UnitExists(w.unit) then return end
    local ok, err = pcall(w.update, w)
    if not ok then
        S.Warn("upd:" .. w.unit .. w.stat .. w.kind, "Could not update " .. w.unit .. "." .. w.stat .. ": " .. tostring(err))
    end
end

function B.RefreshUnit(unit, onlyStats)
    local list = B.byUnit[unit]
    if not list then return end
    for _, w in ipairs(list) do
        if not onlyStats or onlyStats[w.stat] then B.Update(w) end
    end
end

function B.RefreshAll()
    for unit in pairs(B.byUnit) do B.RefreshUnit(unit) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local function TryRegister(e)
    if not pcall(ev.RegisterEvent, ev, e) then S.Debug("Event not available: " .. e) end
end
for e in pairs(EVENT_STATS) do TryRegister(e) end
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
                     "UNIT_PET", "UNIT_TARGET", "GROUP_ROSTER_UPDATE", "INSTANCE_ENCOUNTER_ENGAGE_UNIT" }) do
    TryRegister(e)
end

ev:SetScript("OnEvent", function(_, event, arg1)
    if not S.built then return end
    local stats = EVENT_STATS[event]
    if stats then
        if type(arg1) == "string" and arg1 ~= "" then
            B.RefreshUnit(arg1, stats)          -- unit events: only that unit
        else
            for unit in pairs(B.byUnit) do B.RefreshUnit(unit, stats) end
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        B.RefreshUnit("target"); B.RefreshUnit("targettarget")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        B.RefreshUnit("focus"); B.RefreshUnit("focustarget")
    elseif event == "UNIT_PET" then
        if arg1 == "player" then B.RefreshUnit("pet") end
    elseif event == "UNIT_TARGET" then
        if arg1 == "target" then B.RefreshUnit("targettarget")
        elseif arg1 == "focus" then B.RefreshUnit("focustarget") end
    else
        if event == "PLAYER_ENTERING_WORLD" then B.DetectPercentScale() end
        B.RefreshAll()
    end
end)

-- Smooth bar movement, if this client supports it.
B.interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut or nil
