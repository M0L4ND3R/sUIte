-- sUIte: runs a design's custom code (layers with role "custom") in a sandbox.
--
-- The code is a Lua chunk written in sUIte Designer. It runs once when the layer
-- is built and sees only a small, safe set of names:
--   frame (or self)  the layer's own frame (a guarded copy, see below)
--   width, height    the layer's size in design pixels
--   unit             the parent's unit ("player", "party2"...) or ""
--   Value(id)        the text of any text_sources id, e.g. Value("uf.player.health.percent")
--   After(sec, fn)   run fn later
--   CreateFrame(type [, parent])   "Frame", "Button" or "StatusBar"; parent defaults to `frame`
--   print(...)       prints to chat, prefixed with the design name
--   plus math, string, table, pairs, ipairs, select, type, tostring, tonumber, date, time,
--   GetTime and read-only game functions such as UnitName, UnitHealth, GetZoneText.
--
-- Not reachable: _G, getfenv, setfenv, loadstring, load, RunScript, SendChatMessage,
-- SendAddonMessage, any secure template or protected action, other addons' frames
-- (GetParent / GetChildren / GetRegions are blocked), attributes, and web links.
-- Errors are caught and shown once. Scripts (OnUpdate, OnEvent...) are timed; a layer
-- whose scripts use more than 30 ms of every second has its OnUpdate scripts stopped.
-- What a sandbox in the game can't do: stop an endless loop in the code's first run
-- (the game freezes until it ends) or stop ("x"):rep(huge) using a lot of memory.

local S = sUIte
local X = {}
S.Sandbox = X

---------------------------------------------------------------------------
-- The same check the exporter runs: blocked names and web links.
---------------------------------------------------------------------------
local BLOCKED_NAMES = {
    loadstring = true, load = true, dofile = true, require = true, getfenv = true, setfenv = true,
    rawset = true, rawget = true, debug = true, io = true, os = true, _G = true, RunScript = true,
    SendAddonMessage = true, SendChatMessage = true, ChatThrottleLib = true,
    getmetatable = true, hooksecurefunc = true, securecall = true, issecure = true,
    CreateMacro = true, EditMacro = true, SetBinding = true, SetBindingClick = true,
    SetOverrideBinding = true, SetOverrideBindingClick = true, C_ChatInfo = true,
    BNSendWhisper = true, BNSendGameData = true, GuildRoster = true, InviteUnit = true,
}
local BLOCKED_TEXT = { "://", "www%.", "%.exe", "%.dll", "%.%.\\", "[cC]:\\" }

-- Returns nil if the code is allowed, else a message naming the line.
function X.Check(code)
    if type(code) ~= "string" then return "the code is not text" end
    local line = 1
    local i, n = 1, #code
    local function report(what) return "line " .. line .. " uses \"" .. what .. "\", which is blocked in custom code" end
    while i <= n do
        local c = code:sub(i, i)
        if c == "\n" then
            line = line + 1
            i = i + 1
        elseif code:sub(i, i + 1) == "--" then
            local long = code:match("^%-%-%[(=*)%[", i)
            if long then
                local close = "]" .. long .. "]"
                local e = code:find(close, i, true) or n
                local body = code:sub(i, e)
                for _ in body:gmatch("\n") do line = line + 1 end
                i = e + #close
            else
                local e = code:find("\n", i, true) or (n + 1)
                i = e
            end
        elseif c == "\"" or c == "'" then
            local j = i + 1
            while j <= n do
                local d = code:sub(j, j)
                if d == "\\" then j = j + 2
                elseif d == c or d == "\n" then break
                else j = j + 1 end
            end
            local s = code:sub(i + 1, j - 1)
            for _, pat in ipairs(BLOCKED_TEXT) do
                if s:find(pat) then return "line " .. line .. " has a web link or file path in a text, which is blocked in custom code" end
            end
            if s:lower():find("^https?") then return report(s) end
            i = j + 1
        elseif code:match("^%[=*%[", i) then
            local eq = code:match("^%[(=*)%[", i)
            local close = "]" .. eq .. "]"
            local e = code:find(close, i, true) or n
            local s = code:sub(i, e)
            for _, pat in ipairs(BLOCKED_TEXT) do
                if s:find(pat) then return "line " .. line .. " has a web link or file path in a text, which is blocked in custom code" end
            end
            for _ in s:gmatch("\n") do line = line + 1 end
            i = e + #close
        elseif c:match("[%a_]") then
            local word = code:match("^[%w_]+", i)
            if BLOCKED_NAMES[word] then return report(word) end
            local lw = word:lower()
            if lw == "http" or lw == "https" then return report(word) end
            i = i + #word
        else
            i = i + 1
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Text going to the screen or chat: no links, textures or web addresses.
---------------------------------------------------------------------------
local function Clean(s)
    s = tostring(s)
    s = s:gsub("|", "||")
    s = s:gsub("||(c%x%x%x%x%x%x%x%x)", "|%1"):gsub("||r", "|r")
    s = s:gsub("[%w%.%-]+://%S*", "[link removed]"):gsub("www%.%S+", "[link removed]")
    return s
end
X.Clean = Clean

---------------------------------------------------------------------------
-- Guarded copies of frames, textures and font strings.
---------------------------------------------------------------------------
local realOf = setmetatable({}, { __mode = "k" })    -- proxy -> real object
local proxyOf = setmetatable({}, { __mode = "k" })   -- real object -> proxy
local stateOf = setmetatable({}, { __mode = "k" })   -- real object -> layer state

local BLOCKED_METHODS = {
    GetParent = true, GetChildren = true, GetRegions = true, GetScript = true, Click = true,
    GetAttribute = true, SetAttribute = true, ExecuteAttribute = true, EnableKeyboard = true,
    SetPropagateKeyboardInput = true, SetUserPlaced = true, SetToplevel = true, GetNumChildren = true,
    GetNumRegions = true, CreateAnimationGroup = false, IsProtected = false,
}
local ALLOWED_TYPES = { Frame = true, Button = true, StatusBar = true }

local function IsObject(v)
    return type(v) == "table" and type(rawget(v, 0)) == "userdata" and type(v.GetObjectType) == "function"
end

local Wrap, WrapAll, Unwrap, UnwrapAll, Guard

local proxyMeta = {
    __metatable = false,
    __tostring = function() return "sUIte frame" end,
}

function Wrap(v, state)
    if not IsObject(v) then return v end
    local p = proxyOf[v]
    if p then return p end
    p = setmetatable({}, proxyMeta)
    realOf[p], proxyOf[v], stateOf[v] = v, p, state
    return p
end

function WrapAll(state, ...)
    local n = select("#", ...)
    if n == 0 then return end
    local t = { ... }
    for i = 1, n do t[i] = Wrap(t[i], state) end
    return unpack(t, 1, n)
end

function Unwrap(v, state)
    if type(v) == "table" then
        local r = realOf[v]
        if r then return r end
        if IsObject(v) then error("only frames made by this code can be used here", 3) end
    elseif type(v) == "function" then
        return function(...) return Guard(state, "script", v, WrapAll(state, ...)) end
    end
    return v
end

function UnwrapAll(state, ...)
    local n = select("#", ...)
    if n == 0 then return end
    local t = { ... }
    for i = 1, n do t[i] = Unwrap(t[i], state) end
    return unpack(t, 1, n)
end

-- Runs fn with error catching and timing. Returns fn's results, or nothing on error.
function Guard(state, what, fn, ...)
    if state.dead then return end
    local t0 = debugprofilestop and debugprofilestop()
    local res = { pcall(fn, ...) }
    if t0 then state.used = state.used + (debugprofilestop() - t0) end
    if not res[1] then
        state.errors = state.errors + 1
        S.Warn("custom:" .. state.key, "Custom code in '" .. state.name .. "' (" .. state.design .. ") failed: "
            .. Clean(res[2]) .. ". It will not run again until you reload.")
        state.dead = true
        for real in pairs(state.scripted) do
            for script in pairs(state.scripted[real]) do pcall(real.SetScript, real, script, nil) end
        end
        return
    end
    return unpack(res, 2, table.maxn(res))
end

local function SetScriptGuarded(state, real, script, fn)
    if type(script) ~= "string" then error("SetScript needs a script name", 3) end
    state.scripted[real] = state.scripted[real] or {}
    if fn == nil then
        state.scripted[real][script] = nil
        return real:SetScript(script, nil)
    end
    if type(fn) ~= "function" then error("SetScript needs a function", 3) end
    state.scripted[real][script] = true
    if script == "OnUpdate" then state.onUpdate[real] = true end
    return real:SetScript(script, function(self, ...)
        return Guard(state, script, fn, Wrap(self, state), WrapAll(state, ...))
    end)
end

local methodCache = setmetatable({}, { __mode = "k" })

proxyMeta.__index = function(p, key)
    local real = realOf[p]
    if not real or type(key) ~= "string" then return nil end
    local m = real[key]
    if type(m) ~= "function" then return nil end
    local state = stateOf[real]
    if BLOCKED_METHODS[key] or key:find("Secure") or key:find("Attribute") then
        return function() error(key .. " is not allowed in custom code", 2) end
    end
    methodCache[real] = methodCache[real] or {}
    local cached = methodCache[real][key]
    if cached then return cached end
    local f
    if key == "SetScript" then
        f = function(_, script, fn) return SetScriptGuarded(state, real, script, fn) end
    elseif key == "HookScript" then
        f = function(_, script, fn)
            if type(fn) ~= "function" then error("HookScript needs a function", 2) end
            return real:HookScript(script, function(self, ...)
                return Guard(state, script, fn, Wrap(self, state), WrapAll(state, ...))
            end)
        end
    elseif key == "SetText" or key == "AddMessage" then
        f = function(_, text, ...)
            return m(real, text ~= nil and Clean(text) or nil, UnwrapAll(state, ...))
        end
    elseif key == "SetFormattedText" then
        f = function(_, fmt, ...)
            local ok, s = pcall(string.format, tostring(fmt), ...)
            return real:SetText(ok and Clean(s) or "")
        end
    else
        f = function(_, ...)
            return WrapAll(state, m(real, UnwrapAll(state, ...)))
        end
    end
    methodCache[real][key] = f
    return f
end

proxyMeta.__newindex = function(p, key, value)
    rawset(p, key, value)   -- custom fields stay on the copy, never on the real frame
end

---------------------------------------------------------------------------
-- Timing: a layer whose scripts use more than 30 ms per second loses its OnUpdate scripts.
---------------------------------------------------------------------------
local states = {}
local BUDGET_MS = 30
local clock = CreateFrame("Frame")
local acc = 0
clock:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 1 then return end
    for _, st in ipairs(states) do
        if st.used > BUDGET_MS * acc and not st.dead then
            for real in pairs(st.onUpdate) do
                pcall(real.SetScript, real, "OnUpdate", nil)
                if st.scripted[real] then st.scripted[real].OnUpdate = nil end
            end
            st.onUpdate = {}
            S.Warn("slow:" .. st.key, "Custom code in '" .. st.name .. "' (" .. st.design
                .. ") was too slow, so its OnUpdate scripts were stopped.")
        end
        st.used = 0
    end
    acc = 0
end)

---------------------------------------------------------------------------
-- The environment
---------------------------------------------------------------------------
local function CopyLib(lib, skip)
    local t = {}
    for k, v in pairs(lib or {}) do
        if not (skip and skip[k]) then t[k] = v end
    end
    return t
end

local SAFE_GLOBALS = {
    "pairs", "ipairs", "next", "select", "type", "tostring", "tonumber", "unpack", "error", "assert",
    "pcall", "xpcall", "date", "time", "GetTime", "format", "strsplit", "strjoin", "strtrim", "strlen",
    "strsub", "strlower", "strupper", "strfind", "strmatch", "gsub", "tinsert", "tremove", "wipe", "sort",
    "floor", "ceil", "abs", "min", "max", "random", "issecretvalue", "tostringall",
    -- read-only game information
    "UnitName", "UnitExists", "UnitIsPlayer", "UnitIsDead", "UnitIsGhost", "UnitIsDeadOrGhost",
    "UnitHealth", "UnitHealthMax", "UnitPower", "UnitPowerMax", "UnitPowerType", "UnitLevel",
    "UnitClass", "UnitRace", "UnitClassification", "UnitCreatureType", "UnitReaction", "UnitIsEnemy",
    "UnitIsFriend", "UnitCanAttack", "UnitAffectingCombat", "UnitInParty", "UnitInRaid", "UnitIsUnit",
    "UnitCastingInfo", "UnitChannelInfo", "UnitXP", "UnitXPMax", "UnitGUID", "UnitSex", "UnitFactionGroup",
    "UnitHealthPercent", "UnitPowerPercent", "GetXPExhaustion", "GetMoney", "GetZoneText", "GetSubZoneText",
    "GetMinimapZoneText", "GetRealZoneText", "GetFramerate", "GetNetStats", "InCombatLockdown", "IsInGroup",
    "IsInRaid", "IsInInstance", "GetNumGroupMembers", "GetComboPoints", "GetSpellInfo", "GetItemInfo",
    "GetActionTexture", "GetServerTime", "GetGameTime", "IsResting", "IsMounted", "IsFlying", "IsSwimming",
    "GetSpecialization", "AbbreviateNumbers", "BreakUpLargeNumbers", "RAID_CLASS_COLORS",
    "CreateColor", "C_CurveUtil", "Enum",
}

local function MakeEnv(state, lf, l, unit, w, h)
    local env = {}
    for _, name in ipairs(SAFE_GLOBALS) do
        local v = _G[name]
        if v ~= nil then env[name] = v end
    end
    env.math = CopyLib(math)
    env.table = CopyLib(table)
    env.bit = bit and CopyLib(bit) or nil
    local str = CopyLib(string, { dump = true })
    local realRep = string.rep
    str.rep = function(s, n, sep)
        n = tonumber(n) or 0
        if (#tostring(s) + #tostring(sep or "")) * n > 100000 then error("string.rep result is too long", 2) end
        return realRep(s, n, sep)
    end
    env.string = str
    env.strrep = str.rep
    env.setmetatable = function(t, mt)
        if realOf[t] then error("can't change a frame's metatable", 2) end
        return setmetatable(t, mt)
    end
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = Clean(tostring((select(i, ...)))) end
        print("|cff36a6aa" .. Clean(state.design) .. "|r: " .. table.concat(parts, " "))
    end
    env.Value = function(id) return S.Bindings.ValueText(id) end
    env.sUIte = { Value = env.Value, version = S.VERSION }
    env.After = function(sec, fn)
        if type(fn) ~= "function" then error("After needs a function", 2) end
        S.After(tonumber(sec) or 0, function() Guard(state, "After", fn) end)
    end
    env.CreateFrame = function(ftype, parent, template)
        ftype = tostring(ftype or "Frame")
        if not ALLOWED_TYPES[ftype] then error("CreateFrame: only Frame, Button and StatusBar are allowed", 2) end
        if type(parent) == "string" or (template ~= nil and template ~= "BackdropTemplate") then
            error("CreateFrame(type, parent): frame names and templates are not allowed", 2)
        end
        local p = parent and realOf[parent] or lf
        if parent and not realOf[parent] then error("CreateFrame: the parent must be a frame made by this code", 2) end
        local f = CreateFrame(ftype, nil, p, template)
        return Wrap(f, state)
    end
    env.frame = Wrap(lf, state)
    env.self = env.frame
    env.width, env.height = w, h
    env.unit = unit or ""
    env.layer = { name = l.name, id = l.id }
    env._ENV = nil
    return env
end

---------------------------------------------------------------------------
-- Runs the code of one layer.
---------------------------------------------------------------------------
function X.Run(lf, l, layout, unit, w, h)
    local code = l.code
    if type(code) ~= "string" or code == "" then return end
    local name = tostring(l.name or l.id or "custom")
    local key = layout.key .. "/" .. tostring(l.id or name) .. "/" .. tostring(unit)
    local problem = X.Check(code)
    if problem then
        S.Warn("customcheck:" .. key, "Custom code in '" .. name .. "' was not run: " .. problem .. ".")
        return
    end
    if not (loadstring and setfenv) then
        S.Warn("nosandbox", "This game client can't run custom code safely, so custom code is switched off.")
        return
    end
    local fn, err = loadstring(code, "sUIte custom code: " .. name)
    if not fn then
        S.Warn("customsyntax:" .. key, "Custom code in '" .. name .. "' has a mistake: " .. Clean(err))
        return
    end
    local state = { key = key, name = name, design = tostring(layout.name), used = 0, errors = 0,
        scripted = {}, onUpdate = {} }
    states[#states + 1] = state
    setfenv(fn, MakeEnv(state, lf, l, unit, w, h))
    Guard(state, "main", fn)
end
