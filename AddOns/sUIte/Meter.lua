-- sUIte: the meter (kind = "meter") and the meter text ids.
--
-- ONE meter widget for everything. What it shows is the setting meter.mode:
--   damage | dps | taken | healing | hps | mitigation | utility | impaired
-- (the layer's `mode` is used until the player picks one; old exports with mode = "threat" stay
-- a threat meter). meter.segment = current | overall, meter.rows = rows in the box (the layer's
-- `rows` until the player picks a number).
--
-- Data: the client's own damage meter (C_DamageMeter) when it has the mode, else a small combat
-- log counter kept here (group members, pets and guardians added to their owners, the current
-- fight from PLAYER_REGEN_DISABLED, and overall):
--   mitigation = damage prevented on a group member: absorbs (SPELL_ABSORBED, or the absorbed
--                part of damage events / *_MISSED ABSORB), blocks (blocked part, *_MISSED BLOCK)
--                and parries / dodges / deflects when the log gives an amount
--   utility    = interrupts (SPELL_INTERRUPT) + dispels (SPELL_DISPEL, SPELL_STOLEN) + crowd
--                control broken (SPELL_AURA_BROKEN, SPELL_AURA_BROKEN_SPELL), counted per player
--   impaired   = seconds a group member was movement impaired: rooted / stunned / feared /
--                incapacitated (C_LossOfControl, for the player), harmful auras with a known
--                snare / root / stun name, and for the player a run speed below normal while not
--                mounted. Checked twice a second, no combat log needed.
-- Threat (old exports) comes from UnitDetailedThreatSituation. Without data: "No data on this client".
--
-- Rows clone the parent's `meter.row` template bar when there is one (Render.lua R.CloneBar),
-- else a kit `row` with a class-coloured fill. The parent's {meter.title} text is clickable:
-- left-click opens a menu of the 8 modes (kit `menu` / `menu.highlight`), right-click switches
-- current / overall, Shift + right-click resets. On the meter itself: mouse wheel scrolls,
-- right-click / Shift + right-click as on the title.
-- Text ids: {meter.dps} (your dps this fight), {meter.top} (who is first, and how much),
-- {meter.title} (what the meter in the same parent shows, e.g. "Current Damage").

local S = sUIte
local M = {}
S.Meter = M

M.MODES = { "damage", "dps", "taken", "healing", "hps", "mitigation", "utility", "impaired" }
M.LABELS = { damage = "Current Damage", dps = "Current DPS", taken = "Current Damage Taken", healing = "Current Healing",
    hps = "Current HPS", mitigation = "Current Mitigation", utility = "Current Utility",
    impaired = "Time Spent Movement Impaired", threat = "Threat" }
local VALID = {}
for _, m in ipairs(M.MODES) do VALID[m] = true end
local FIELD = { damage = "damage", dps = "damage", healing = "healing", hps = "healing", taken = "taken",
    mitigation = "mitigation", utility = "utility", impaired = "impaired" }
local PER_SECOND = { dps = true, hps = true }
local DM_TYPE = { damage = { "DamageDone" }, dps = { "Dps" }, healing = { "HealingDone" }, hps = { "Hps" },
    taken = { "DamageTaken" }, mitigation = { "Absorbs" }, utility = { "Interrupts", "Dispels" } }
local FONT = "Fonts\\ARIALN.TTF"

local function IsSecret(v) return S.Bindings and S.Bindings.IsSecret(v) end
local function R() return S.Render end
local function Setting(key, default)
    if S.Render and S.Render.Setting then return S.Render.Setting(key, default) end
    return default
end
local function Chosen(key) return S.Render and S.Render.SettingChosen and S.Render.SettingChosen(key) end

M.meters = {}         -- every meter layer built: m = { mode, frame, rows, ... }
M.byParent = {}       -- parent frame -> its meter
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

-- 75 -> "1:15", 12.34 -> "12.3s"
function M.Seconds(v)
    if IsSecret(v) then return v end
    v = tonumber(v) or 0
    if v >= 60 then return string.format("%d:%02d", math.floor(v / 60), math.floor(v % 60)) end
    return string.format("%.1fs", v)
end

local function ValueText(mode, v)
    if IsSecret(v) then return M.Short(v) end
    if mode == "impaired" then return M.Seconds(v) end
    if mode == "utility" then return string.format("%d", math.floor((tonumber(v) or 0) + 0.5)) end
    return M.Short(v)
end

-- "Current Damage" / "Overall Damage", "Time Spent Movement Impaired (Overall)"
function M.Title(mode, segment)
    local label = M.LABELS[mode] or M.LABELS.damage
    if mode == "threat" or segment ~= "overall" then return label end
    if label:find("^Current ") then return (label:gsub("^Current ", "Overall ")) end
    return label .. " (Overall)"
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
if S.Render and S.Render.DefineSetting then
    local choices = {}
    for _, m in ipairs(M.MODES) do choices[#choices + 1] = { value = m, label = M.LABELS[m] } end
    S.Render.DefineSetting("meter.mode", { kind = "choice", default = "damage", label = "Meter shows", section = "meter",
        choices = choices, combat = true })
    S.Render.DefineSetting("meter.segment", { kind = "choice", default = "current", label = "Fight", section = "meter",
        choices = { { value = "current", label = "Current fight" }, { value = "overall", label = "Overall" } }, combat = true })
    S.Render.DefineSetting("meter.rows", { kind = "number", default = 8, min = 3, max = 20, step = 1, label = "Rows",
        section = "meter", combat = true })
end

local segmentFallback = "current"   -- without S.Config
function M.Segment()
    local s = Setting("meter.segment", segmentFallback)
    return s == "overall" and "overall" or "current"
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
local function GroupPlayer(flags) return InGroup(flags) and band(flags, PLAYER) ~= 0 end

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

local function Actor(seg, guid, name)
    local a = seg.actors[guid]
    if not a then
        local known = M.data.names[guid]
        a = { guid = guid, name = (known and known.name) or name or "?", class = (known and known.class) or ClassOf(guid),
              damage = 0, healing = 0, taken = 0, mitigation = 0, utility = 0, impaired = 0 }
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

local function Add(field, guid, name, amount)
    local d = M.data
    if not d.overall then d.overall = NewSegment() end
    local a = Actor(d.overall, guid, name)
    a[field] = a[field] + amount
    if d.current and not d.current.stop then
        a = Actor(d.current, guid, name)
        a[field] = a[field] + amount
    end
end
M.Add = Add

-- amount index of each damage event (overkill, school, resisted, blocked, absorbed follow it)
local DAMAGE = { SPELL_DAMAGE = 15, SPELL_PERIODIC_DAMAGE = 15, RANGE_DAMAGE = 15, DAMAGE_SHIELD = 15,
    DAMAGE_SPLIT = 15, SWING_DAMAGE = 12, SPELL_BUILDING_DAMAGE = 15, ENVIRONMENTAL_DAMAGE = 13 }
local HEAL = { SPELL_HEAL = 15, SPELL_PERIODIC_HEAL = 15 }
-- missType index of each miss event (isOffHand, amountMissed follow it)
local MISSED = { SWING_MISSED = 12, SPELL_MISSED = 15, RANGE_MISSED = 15, SPELL_PERIODIC_MISSED = 15,
    SPELL_BUILDING_MISSED = 15, DAMAGE_SHIELD_MISSED = 15 }
local MITIGATING = { ABSORB = true, BLOCK = true, PARRY = true, DODGE = true, DEFLECT = true }
local UTILITY = { SPELL_INTERRUPT = true, SPELL_DISPEL = true, SPELL_STOLEN = true, SPELL_AURA_BROKEN = true,
    SPELL_AURA_BROKEN_SPELL = true }

local function Plain(v) -- a usable, non-secret positive number or nil
    if IsSecret(v) or type(v) ~= "number" or v <= 0 then return nil end
    return v
end

-- One combat log event (the values CombatLogGetCurrentEventInfo returns).
function M.OnCombatEvent(...)
    local _, sub, _, srcGUID, srcName, srcFlags, _, dstGUID, dstName, dstFlags = ...
    if IsSecret(sub) or type(sub) ~= "string" then return end
    M.cleuSeen = true
    if not M.data.overall then M.data.overall = NewSegment() end
    if sub == "SPELL_SUMMON" then
        if InGroup(srcFlags) and type(dstGUID) == "string" then
            local og = M.data.pets[srcGUID] or srcGUID
            M.data.pets[dstGUID] = og
        end
        return
    end
    local at = DAMAGE[sub]
    if at then
        local amount, overkill, _, _, blocked, absorbed = select(at, ...)
        local hit = Plain(amount)
        if hit then
            local ok = Plain(overkill)
            if ok then hit = hit - ok end
            if hit > 0 then
                if sub ~= "ENVIRONMENTAL_DAMAGE" and InGroup(srcFlags) then
                    local og, oname = Owner(srcGUID, srcName, srcFlags)
                    if og then Add("damage", og, oname, hit) end
                end
                if GroupPlayer(dstFlags) then Add("taken", dstGUID, dstName, hit) end
            end
        end
        if GroupPlayer(dstFlags) then
            local saved = (Plain(blocked) or 0) + ((not M.absorbEvents) and Plain(absorbed) or 0)
            if saved > 0 then Add("mitigation", dstGUID, dstName, saved) end
        end
        return
    end
    at = MISSED[sub]
    if at then
        if not GroupPlayer(dstFlags) then return end
        local missType, _, amount = select(at, ...)
        if IsSecret(missType) or not MITIGATING[missType or ""] then return end
        if missType == "ABSORB" and M.absorbEvents then return end   -- counted by SPELL_ABSORBED
        local v = Plain(amount)
        if v then Add("mitigation", dstGUID, dstName, v) end
        return
    end
    if sub == "SPELL_ABSORBED" then
        M.absorbEvents = true
        if not GroupPlayer(dstFlags) then return end
        -- after a spell: spellId, name, school, then caster (4), absorb spell (3), amount
        local amount = select(type((select(12, ...))) == "number" and 22 or 19, ...)
        local v = Plain(amount)
        if v then Add("mitigation", dstGUID, dstName, v) end
        return
    end
    if UTILITY[sub] then
        if not InGroup(srcFlags) then return end
        local og, oname = Owner(srcGUID, srcName, srcFlags)
        if og then Add("utility", og, oname, 1) end
        return
    end
    at = HEAL[sub]
    if at and InGroup(srcFlags) then
        local amount, over = select(at, ...)
        if IsSecret(amount) or IsSecret(over) or type(amount) ~= "number" then return end
        amount = amount - (tonumber(over) or 0)
        if amount <= 0 then return end
        local og, oname = Owner(srcGUID, srcName, srcFlags)
        if og then Add("healing", og, oname, amount) end
    end
end

---------------------------------------------------------------------------
-- Movement impaired time (no combat log needed)
---------------------------------------------------------------------------
local LOC_TYPES = { ROOT = true, STUN = true, STUN_MECHANIC = true, FEAR = true, FEAR_MECHANIC = true, CONFUSE = true,
    CHARM = true, POSSESS = true, SLEEP = true, DISORIENT = true, INCAPACITATE = true }
-- Harmful auras that slow, root, stun, fear or incapacitate (English names; auras carry no mechanic).
local IMPAIRING = {}
for name in ([[Frost Nova|Frostbolt|Cone of Cold|Chilled|Frost Armor|Ice Armor|Blizzard|Slow|Freeze|Frost Shock|
Earthbind|Hamstring|Improved Hamstring|Piercing Howl|Wing Clip|Improved Wing Clip|Concussive Shot|Entrapment|
Frost Trap Aura|Freezing Trap Effect|Scatter Shot|Intimidation|Crippling Poison|Mind-numbing Poison|Gouge|Sap|Blind|
Cheap Shot|Kidney Shot|Kick - Silenced|Entangling Roots|Hibernate|Bash|Pounce|Feral Charge Effect|Infected Wounds|Dazed|
Mind Flay|Psychic Scream|Mind Control|Shackle Undead|Fear|Howl of Terror|Death Coil|Seduction|Curse of Exhaustion|
Hammer of Justice|Repentance|Charge Stun|Intercept Stun|Concussion Blow|Intimidating Shout|War Stomp|Polymorph|
Polymorph: Pig|Polymorph: Turtle|Net|Web|Web Spray|Frost Breath|Slowing Poison|Crippling Poison II|Thunderclap|
Ice Trap|Frozen|Stun|Stunned|Knockdown|Hex|Cyclone|Banish|Root|Rooted|Snare|Ensnare|Entangle|Frostbite|
Improved Concussive Shot|Blast Wave|Dragon's Breath|Shockwave|Holy Wrath|Turn Undead|Turn Evil|Scare Beast|
Terrify|Terrifying Screech|Horrify|Sleep|Wyvern Sting|Silencing Shot]]):gmatch("[^|\n]+") do
    IMPAIRING[name] = true
end
M.IMPAIRING = IMPAIRING

local function LossOfControl()
    local L = C_LossOfControl
    if type(L) ~= "table" then return false end
    if L.GetActiveLossOfControlDataCount and L.GetActiveLossOfControlData then
        local ok, n = pcall(L.GetActiveLossOfControlDataCount)
        if ok and type(n) == "number" and not IsSecret(n) then
            for i = 1, n do
                local ok2, d = pcall(L.GetActiveLossOfControlData, i)
                if ok2 and type(d) == "table" and not IsSecret(d.locType) and LOC_TYPES[d.locType or ""] then return true end
            end
        end
        return false
    end
    if L.GetNumEvents and L.GetEventInfo then
        local ok, n = pcall(L.GetNumEvents)
        if ok and type(n) == "number" and not IsSecret(n) then
            for i = 1, n do
                local ok2, locType = pcall(L.GetEventInfo, i)
                if ok2 and not IsSecret(locType) and LOC_TYPES[locType or ""] then return true end
            end
        end
    end
    return false
end

local function HarmfulName(unit, i)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
        if ok then
            if type(d) ~= "table" then return nil end
            return d.name
        end
    end
    if UnitAura then return (UnitAura(unit, i, "HARMFUL")) end
    if UnitDebuff then return (UnitDebuff(unit, i)) end
    return nil
end

local function ImpairingAura(unit)
    for i = 1, 40 do
        local name = HarmfulName(unit, i)
        if type(name) == "nil" then return false end
        if not IsSecret(name) and IMPAIRING[name] then return true end
    end
    return false
end

local function PlayerSlowed()
    if not GetUnitSpeed then return false end
    if (IsMounted and IsMounted()) or (UnitOnTaxi and UnitOnTaxi("player")) or (UnitInVehicle and UnitInVehicle("player"))
        or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
        return false
    end
    local ok, _, run = pcall(GetUnitSpeed, "player")
    if not ok or IsSecret(run) or type(run) ~= "number" or run <= 0 then return false end
    return run < (BASE_MOVEMENT_SPEED or 7) * 0.97
end

function M.IsImpaired(unit)
    if unit == "player" and (LossOfControl() or PlayerSlowed()) then return true end
    return ImpairingAura(unit)
end

M.CanTrackImpaired = function()
    return C_LossOfControl ~= nil or GetUnitSpeed ~= nil or UnitAura ~= nil or UnitDebuff ~= nil
        or (C_UnitAuras ~= nil and C_UnitAuras.GetAuraDataByIndex ~= nil)
end

local function ShowingImpaired()
    for _, m in ipairs(M.meters) do
        if m.mode == "impaired" and m.frame:IsVisible() then return true end
    end
    return false
end

-- Adds `dt` seconds for every group member who is impaired right now.
function M.TickImpaired(dt)
    if not dt or dt <= 0 then return end
    local units = { "player" }
    -- the whole group only while someone looks (or in a party); a raid is too many auras to read
    if (IsInGroup and IsInGroup()) and (not (IsInRaid and IsInRaid()) or ShowingImpaired()) then
        units = {}
        if IsInRaid and IsInRaid() then
            for i = 1, 40 do units[#units + 1] = "raid" .. i end
        else
            units[1] = "player"
            for i = 1, 4 do units[#units + 1] = "party" .. i end
        end
    end
    for _, u in ipairs(units) do
        if UnitExists and UnitExists(u) then
            local guid = UnitGUID and UnitGUID(u)
            if type(guid) == "string" and not IsSecret(guid) and M.IsImpaired(u) then
                local name = UnitName(u)
                Add("impaired", guid, not IsSecret(name) and name or "?", dt)
            end
        end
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
    local types = DM_TYPE[mode]
    if not types then return nil end
    local st = Enum.DamageMeterSessionType
        and Enum.DamageMeterSessionType[segment == "overall" and "Overall" or "Current"] or (segment == "overall" and 0 or 1)
    local rows, byName, any, maxAmount = {}, {}, false, nil
    for _, tn in ipairs(types) do
        local t = Enum.DamageMeterType[tn]
        if t ~= nil then
            local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, st, t)
            if ok and type(session) == "table" then
                any = true
                local list = session.combatSources or session.sources or session
                for _, e in ipairs(type(list) == "table" and list or {}) do
                    if type(e) == "table" then
                        local v = PER_SECOND[mode] and (e.amountPerSecond or e.totalAmount) or (e.totalAmount or e.amount or e.value)
                        local key = (not IsSecret(e.name) and e.name) or nil
                        local row = #types > 1 and key and byName[key]
                        if row and not IsSecret(v) and not IsSecret(row.value) then
                            row.value = (tonumber(row.value) or 0) + (tonumber(v) or 0)
                        else
                            row = { name = e.name, class = e.classFilename or e.class, value = v, isPlayer = e.isLocalPlayer }
                            rows[#rows + 1] = row
                            if key then byName[key] = row end
                        end
                    end
                end
                if #types == 1 then maxAmount = session.maxAmount end
            end
        end
    end
    if not any then return nil end
    for _, r in ipairs(rows) do r.text = ValueText(mode, r.value) end
    if #types > 1 then
        local sortable = true
        for _, r in ipairs(rows) do if IsSecret(r.value) then sortable = false end end
        if sortable then table.sort(rows, function(a, b) return (a.value or 0) > (b.value or 0) end) end
    end
    rows.max = maxAmount or (rows[1] and rows[1].value)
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

local CLEU_ONLY = { mitigation = true, utility = true }

function M.Rows(mode, segment)
    if mode ~= "threat" and not VALID[mode] then mode = "damage" end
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
    if mode ~= "impaired" and HasDamageMeterApi() then
        local rows = FromApi(mode, segment)
        if rows then return rows, nil end
        -- the client's meter has no such mode and its combat log never reached us
        if CLEU_ONLY[mode] and not M.cleuSeen then return {}, "No data on this client" end
    end
    if mode == "impaired" then
        if not M.CanTrackImpaired() then return {}, "No data on this client" end
    elseif not M.cleu then
        return {}, "No data on this client"
    end
    local seg = segment == "overall" and M.data.overall or M.data.current
    if not seg then return {}, nil end
    local dur = math.max(1, (seg.stop or GetTime()) - seg.start)
    local field = FIELD[mode]
    local rows = {}
    for _, a in pairs(seg.actors) do
        local v = a[field] or 0
        if v > 0 then
            if PER_SECOND[mode] then v = v / dur end
            rows[#rows + 1] = { name = a.name, class = a.class, value = v, text = ValueText(mode, v), guid = a.guid }
        end
    end
    table.sort(rows, function(a, b) return a.value > b.value end)
    rows.max = rows[1] and rows[1].value or 1
    return rows, nil
end

---------------------------------------------------------------------------
-- Which mode a meter shows
---------------------------------------------------------------------------
-- The first meter of a design follows the setting meter.mode (its own `mode` until the player
-- picks one); other meters of the same design (old exports with several) keep their own mode,
-- changed through their own title menu and saved per meter.
function M.ModeFor(m)
    if m.legacy then return m.legacy end
    if m.primary then
        if Chosen("meter.mode") then
            local s = Setting("meter.mode", m.layerMode)
            if VALID[s] then return s end
        end
        return m.layerMode
    end
    local saved = type(sUIteDB) == "table" and type(sUIteDB.meterModes) == "table" and sUIteDB.meterModes[m.key] or nil
    if VALID[saved] then return saved end
    return m.layerMode
end

function M.SetMode(m, mode)
    if not VALID[mode] or m.legacy then return end
    if m.primary then
        local ok = S.Config and S.Config.Set and S.Config.Set("meter.mode", mode)
        if not ok and S.Render and S.Render.MarkChosen then S.Render.MarkChosen("meter.mode") end
    elseif type(sUIteDB) == "table" then
        sUIteDB.meterModes = sUIteDB.meterModes or {}
        sUIteDB.meterModes[m.key] = mode
    end
    m.mode = mode
    m.offset = 0
    M.UpdateModes()
end

function M.ToggleSegment()
    local nextSeg = M.Segment() == "current" and "overall" or "current"
    if not (S.Config and S.Config.Set and S.Config.Set("meter.segment", nextSeg)) then
        segmentFallback = nextSeg
        M.UpdateModes()
    end
end

function M.UpdateModes()
    for _, m in ipairs(M.meters) do
        local mode = M.ModeFor(m)
        if mode ~= m.mode then m.mode, m.offset = mode, 0 end
        m.segment = M.Segment()
    end
    M.RefreshAll()
    if S.Bindings then pcall(S.Bindings.RefreshAll) end
end

---------------------------------------------------------------------------
-- Text ids (w = the text widget, so a title shows the meter of its own parent)
---------------------------------------------------------------------------
local function MeterOf(w)
    local f = w and w.frame and w.frame.GetParent and w.frame:GetParent()
    return (f and M.byParent[f]) or M.meters[1]
end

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

function M.TextTop(w)
    M.Need()
    local m = MeterOf(w)
    local rows = M.Rows(m and m.mode or "damage", m and m.segment or M.Segment())
    local top = rows[1]
    if not top then return "" end
    local name = top.name
    if S.Bindings and S.Bindings.FormatName then name = S.Bindings.FormatName(name) end
    return "%s %s", name or "?", top.text or ""
end

function M.TextTitle(w)
    local m = MeterOf(w)
    return "%s", M.Title(m and m.mode or "damage", m and m.segment or M.Segment())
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
    -- the combat log adds what the client's own meter doesn't have (mitigation, utility)
    M.cleu = pcall(ev.RegisterEvent, ev, "COMBAT_LOG_EVENT_UNFILTERED") == true
    pcall(M.ScanRoster)
    local last, acc = GetTime(), 0
    ev:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.5 then return end
        acc = 0
        local now = GetTime()
        local dt = now - last
        last = now
        if dt > 2 then dt = 0.5 end   -- loading screens
        local ok, err = pcall(M.TickImpaired, dt)
        if not ok then S.Debug("Meter: " .. tostring(err)) end
    end)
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

if S.Render and S.Render.OnSetting then
    S.Render.OnSetting("meter.mode", function() M.UpdateModes() end)
    S.Render.OnSetting("meter.segment", function() M.UpdateModes() end)
    S.Render.OnSetting("meter.rows", function()
        for _, m in ipairs(M.meters) do pcall(M.Layout, m) end
        M.RefreshAll()
    end)
    S.Render.OnSetting("names.format", function() M.RefreshAll() end)
end

---------------------------------------------------------------------------
-- The mode menu (kit `menu` + `menu.highlight`; never Blizzard's dropdown art)
---------------------------------------------------------------------------
local menu
local function MenuFrame()
    if menu then return menu end
    menu = CreateFrame("Frame", "sUIteMeterMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "sUIteMeterMenu") end   -- Escape closes it
    -- a click anywhere else closes it
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
    catcher:SetScript("OnClick", function() menu:Hide() end)
    catcher:Hide()
    menu:SetFrameLevel(20)
    menu:SetScript("OnShow", function() catcher:Show() end)
    menu:SetScript("OnHide", function() catcher:Hide() end)
    menu.catcher = catcher
    menu.rows = {}
    return menu
end
M.MenuFrame = MenuFrame

local function Skin(frame, part, kit, r, g, b, a)
    local art = S.Render and S.Render.KitPart(frame, part, kit)
    if art then return art end
    local t = frame:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints(frame)
    t:SetColorTexture(r, g, b, a)
    return t
end

-- The shared kit-styled dropdown (Controls.lua) when present, else the one above.
function M.OpenMenu(m, anchor)
    local K = S.Controls
    if K and K.OpenMenu then
        local Rr = R()
        local items = {}
        for i, mode in ipairs(M.MODES) do items[i] = { value = mode, label = M.Title(mode, m.segment) } end
        K.OpenMenu(anchor, items, m.mode, function(mode) M.SetMode(m, mode) end, Rr and Rr.Kit(m.layout) or nil, m.layout)
        return
    end
    local f = MenuFrame()
    if f:IsShown() and f.owner == m then f:Hide() return end
    local Rr = R()
    local kit = Rr and Rr.Kit(m.layout) or nil
    if f.kit ~= kit or not f.bg then
        f.kit = kit
        f.bg = Skin(f, "menu", kit, 0.07, 0.08, 0.1, 0.96)
    end
    local rowH, pad, width = 20, 4, 200
    local current = m.mode
    for i, mode in ipairs(M.MODES) do
        local row = f.rows[i]
        if not row then
            row = CreateFrame("Button", nil, f)
            row:SetHeight(rowH)
            if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
            row.text = row:CreateFontString(nil, "OVERLAY")
            row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.text:SetJustifyH("LEFT")
            row:SetScript("OnEnter", function(self) if self.hl then self.hl:Show() end end)
            row:SetScript("OnLeave", function(self) if self.hl then self.hl:Hide() end end)
            f.rows[i] = row
        end
        if row.kit ~= kit or not row.hl then
            row.kit = kit
            if row.hl then row.hl:Hide() end
            local ar, ag, ab = 0.21, 0.65, 0.67
            if Rr then ar, ag, ab = Rr.KitAccent(kit) end
            row.hl = Skin(row, "menu.highlight", kit, ar, ag, ab, 0.25)
            row.hl:Hide()
        end
        if Rr then Rr.KitFont(row.text, m.layout, kit, 12, "") else row.text:SetFont(FONT, 12, "") end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad - (i - 1) * rowH)
        row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -pad - (i - 1) * rowH)
        row:SetWidth(width - 2 * pad)
        row.text:SetText(M.Title(mode, m.segment))
        if mode == current then
            if Rr then row.text:SetTextColor(Rr.KitAccent(kit)) else row.text:SetTextColor(0.21, 0.65, 0.67, 1) end
        elseif Rr then
            row.text:SetTextColor(Rr.KitTextColor(kit))
        else
            row.text:SetTextColor(0.92, 0.94, 0.96, 1)
        end
        local w = row.text.GetStringWidth and tonumber(row.text:GetStringWidth()) or nil
        if w and w + 2 * pad + 20 > width then width = w + 2 * pad + 20 end
        row:SetScript("OnClick", function()
            f:Hide()
            M.SetMode(m, mode)
        end)
        row:Show()
    end
    f:SetSize(width, #M.MODES * rowH + 2 * pad)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    local scale = anchor.GetEffectiveScale and anchor:GetEffectiveScale() or 1
    local ui = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    if scale and ui and ui > 0 then f:SetScale(math.max(0.5, math.min(2, scale / ui))) end
    f.owner = m
    f:Show()
end

-- Right-click: current / overall; Shift + right-click: reset; left-click: the mode menu.
local function Click(m, button, anchor)
    if button == "RightButton" then
        if IsShiftKeyDown and IsShiftKeyDown() then M.Reset() else M.ToggleSegment() end
    elseif button == "LeftButton" and not m.legacy then
        M.OpenMenu(m, anchor)
    end
end
M.Click = Click

-- Makes the parent's {meter.title} text clickable (once the parent's layers exist).
function M.AttachTitle(m)
    if m.titleButton then return end
    local f = m.frame:GetParent()
    for _, other in ipairs(f and f.sUIteLayerFrames or {}) do
        local d = other.sUIteLayerDef
        if d and tostring(d.kind or ""):lower() == "text" and type(d.text) == "string" and d.text:find("{meter.title}", 1, true) then
            local b = CreateFrame("Button", nil, other)
            b:SetAllPoints(other)
            b:SetFrameLevel(other:GetFrameLevel() + 6)
            if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(b)
            hl:SetColorTexture(1, 1, 1, 0.08)
            b:SetScript("OnClick", function(self, button) Click(m, button, self) end)
            b:SetScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(M.Title(m.mode, m.segment))
                if GameTooltip.AddLine then
                    if not m.legacy then GameTooltip:AddLine("Left-click: choose what the meter shows", 0.8, 0.8, 0.8) end
                    GameTooltip:AddLine("Right-click: current fight / overall", 0.8, 0.8, 0.8)
                    GameTooltip:AddLine("Shift + right-click: reset", 0.8, 0.8, 0.8)
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            m.titleButton = b
            return b
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- The meter layer
---------------------------------------------------------------------------
local function RowsWanted(m)
    local n
    if Chosen("meter.rows") or not tonumber(m.l.rows) then n = Setting("meter.rows", 8) else n = m.l.rows end
    n = math.floor(tonumber(n) or 8)
    if n < 1 then n = 1 elseif n > 40 then n = 40 end
    return n
end

local function MakeRow(m, rowW, rowH)
    local Rr = R()
    local level = m.frame:GetFrameLevel() + 1
    local row
    if m.template and Rr then
        row = Rr.CloneBar(m.frame, m.layout, m.template, rowW, rowH, level)
    elseif Rr and Rr.KitBar then
        row = Rr.KitBar(m.frame, m.layout, m.kit, rowW, rowH, level, 0.5)
    else
        local bar = CreateFrame("StatusBar", nil, m.frame)
        bar:SetSize(rowW, rowH)
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        local bg = bar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(bar)
        bg:SetColorTexture(0, 0, 0, 0.25)
        row = { frame = bar, widget = { bar = bar }, colorFill = true, kit = true }
    end
    local holder = CreateFrame("Frame", nil, row.frame)
    holder:SetAllPoints(row.frame)
    holder:SetFrameLevel(row.frame:GetFrameLevel() + 12)
    local fsize = math.max(7, math.min(16, math.floor(rowH * 0.62 + 0.5)))
    local name = holder:CreateFontString(nil, "OVERLAY")
    local value = holder:CreateFontString(nil, "OVERLAY")
    for _, fs in ipairs({ name, value }) do
        if Rr then Rr.KitFont(fs, m.layout, m.kit, fsize, "OUTLINE", FONT) else fs:SetFont(FONT, fsize, "OUTLINE") end
        if fs.SetWordWrap then fs:SetWordWrap(false) end
    end
    name:SetPoint("LEFT", holder, "LEFT", 3, 0)
    name:SetPoint("RIGHT", holder, "RIGHT", -50, 0)
    name:SetJustifyH("LEFT")
    value:SetPoint("RIGHT", holder, "RIGHT", -3, 0)
    value:SetJustifyH("RIGHT")
    row.name, row.value, row.holder = name, value, holder
    row.bar = row.widget.bar   -- (0.4.0 name)
    row.frame:Hide()
    return row
end

-- Sets a row to value / max; secret values go straight to a StatusBar.
local function SetRow(row, value, max)
    local wd = row.widget
    if not IsSecret(value) and not IsSecret(max) then
        if row.secret then
            row.secret = false
            if wd.fill then
                for _, s in ipairs(wd.fill) do s.bar:Show() end
                if wd.fallback then wd.fallback.bar:Hide() end
            end
        end
        local m = tonumber(max) or 0
        S.Render.SetClone(row, m > 0 and (tonumber(value) or 0) / m or 0)
        return
    end
    if wd.fill then
        if not wd.fallback then return end
        if not row.secret then
            row.secret = true
            for _, s in ipairs(wd.fill) do s.bar:Hide() end
            wd.fallback.bar:Show()
        end
        pcall(S.Bindings.SetSingle, wd.fallback, value, max)
    elseif wd.bar then
        pcall(wd.bar.SetMinMaxValues, wd.bar, 0, max)
        pcall(wd.bar.SetValue, wd.bar, value)
        if wd.clip then wd.clip:Show() end
    end
end

-- (Re)lays out the rows for the number of rows wanted.
function M.Layout(m)
    local n = RowsWanted(m)
    if m.rows and m.n == n then return end
    for _, r in ipairs(m.rows or {}) do r.frame:Hide() end
    m.sets = m.sets or {}
    local set = m.sets[n]
    if not set then
        set = {}
        local w, h = m.frame:GetWidth(), m.frame:GetHeight()
        local rowH = h / n
        local gap = rowH >= 10 and 1 or 0
        for i = 1, n do
            local row = MakeRow(m, math.max(1, w), math.max(1, rowH - gap))
            row.frame:ClearAllPoints()
            row.frame:SetPoint("TOPLEFT", m.frame, "TOPLEFT", 0, -(i - 1) * rowH)
            set[i] = row
        end
        m.sets[n] = set
    end
    m.rows, m.n = set, n
    if m.msg then
        local fsize = math.max(7, math.min(16, math.floor((m.frame:GetHeight() / n) * 0.62 + 0.5)))
        if S.Render then S.Render.KitFont(m.msg, m.layout, m.kit, fsize, "OUTLINE", FONT) end
    end
end

function M.Build(lf, layout, l, preview, ctx)
    local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local mode = tostring(l.mode or "damage"):lower()
    local legacy = mode == "threat" and "threat" or nil
    if not VALID[mode] then mode = "damage" end
    local p = ctx and ctx.parentDef
    local m = { layerMode = mode, legacy = legacy, l = l, layout = layout, frame = lf, offset = 0,
        key = tostring(layout.key) .. "/" .. tostring(p and (p.id or p.name) or "?") .. "/" .. tostring(l.id or l.name or "meter"),
        template = S.Render.FindTemplate and S.Render.FindTemplate(p, "meter.row") or nil,
        kit = S.Render.Kit and S.Render.Kit(layout) or nil }
    -- the first meter of a design follows meter.mode
    if not legacy and not preview then
        M.primaryOf = M.primaryOf or {}
        if not M.primaryOf[layout.key] then
            M.primaryOf[layout.key] = m
            m.primary = true
        end
    end
    m.mode = preview and (legacy or mode) or M.ModeFor(m)
    m.segment = M.Segment()
    local msg = lf:CreateFontString(nil, "OVERLAY")
    msg:SetFont(FONT, 12, "OUTLINE")
    msg:SetPoint("CENTER", lf, "CENTER")
    msg:SetTextColor(0.7, 0.75, 0.8, 1)
    m.msg = msg
    M.Layout(m)
    lf.sUIteMeter = m

    m.render = function()
        if m.n ~= RowsWanted(m) then M.Layout(m) end
        local rows, message
        if preview then
            rows = { { name = "Testy", class = "MAGE", value = 900, text = "900" }, { name = "Friend", class = "PRIEST", value = 400, text = "400" } }
            rows.max = 900
        else
            rows, message = M.Rows(m.mode, m.segment)
        end
        m.list = rows
        local n = m.n
        local maxOff = math.max(0, #rows - n)
        if m.offset > maxOff then m.offset = maxOff end
        if m.offset < 0 then m.offset = 0 end
        local max = rows.max
        if not IsSecret(max) and (not tonumber(max) or max <= 0) then max = 1 end
        for i, r in ipairs(m.rows) do
            local row = rows[m.offset + i]
            if row then
                SetRow(r, row.value, max)
                local cr, cg, cb = ClassColor(not IsSecret(row.class) and row.class or nil)
                -- a template with a picture keeps its colours; its name takes the class colour instead
                if S.Render.TintClone(r, cr, cg, cb, 0.85) then
                    r.name:SetTextColor(1, 1, 1, 1)
                else
                    r.name:SetTextColor(cr, cg, cb, 1)
                end
                local nm = row.name
                if S.Bindings and S.Bindings.FormatName then nm = S.Bindings.FormatName(nm) end
                if not pcall(r.name.SetFormattedText, r.name, "%d. %s", m.offset + i, nm or "?") then
                    r.name:SetText("?")
                end
                if not pcall(r.value.SetFormattedText, r.value, "%s", row.text or "") then r.value:SetText("") end
                r.frame:Show()
            else
                r.frame:Hide()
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
    lf:SetScript("OnMouseUp", function(self, button)
        if preview then return end
        if button == "RightButton" or not m.titleButton then Click(m, button, self) end
    end)
    if preview then m.render() return end
    M.meters[#M.meters + 1] = m
    if lf:GetParent() then M.byParent[lf:GetParent()] = M.byParent[lf:GetParent()] or m end
    lf.sUIteActivate = function(on)
        if on then pcall(M.AttachTitle, m) end
    end
    M.Need()
    S.Bindings.Register({ name = l.name, frame = lf, poll = legacy and "fast" or "slow",
        events = { PLAYER_TARGET_CHANGED = true, UNIT_THREAT_LIST_UPDATE = true, GROUP_ROSTER_UPDATE = true },
        update = function() m.render() end })
end
