-- sUIte: runs UI designs exported from sUIte Designer.
-- Core: global API, saved settings, which designs are active, conflicts
-- between designs, start-up, scaling and slash commands.
--
-- Two kinds of exports are loaded:
--   * designs (format 2): Interface\AddOns\sUIte\Designs\<Name>\layout.lua, loaded by
--     Designs\Designs.xml and registered with sUIte.RegisterDesign. Several can be active
--     at once; two active designs that provide the same thing (the player's health bar,
--     the target frame, the minimap...) conflict, and the player picks one.
--   * layouts (format 1): separate addon folders (sUIte_Layout_<Name>, sUIte_Presets)
--     registered with sUIte.RegisterLayout. Still loaded and shown as before.

local ADDON_NAME = ...

sUIte = sUIte or {}
local S = sUIte

S.VERSION = "0.6.0"
S.FORMAT = 2                      -- newest export format this addon understands
S.DESIGN_W, S.DESIGN_H = 1920, 1080   -- the page size when a layout doesn't give one (design = { width, height })
S.roots = {}                      -- one "design screen" per page size ("2560x1080" -> frame), see S.RootFor
S.opened = {}                     -- parents outside the page that were opened this session (key -> true)
S.layouts = {}                    -- every registered layout and design, in load order
S.parents = {}                    -- parent frames on screen (for unlock / reset)
S.conflicts = {}                  -- conflicts between active designs (see ComputeConflicts)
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

-- Runs fn after `delay` seconds (or right away if the client has no timer API).
function S.After(delay, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
    else
        fn()
    end
end

---------------------------------------------------------------------------
-- Public API
--   sUIte.RegisterLayout((...), { format = 1, parents = { ... } })   -- layout addon folders
--   sUIte.RegisterDesign("<Name>", { format = 2, parents = { ... } }) -- Designs\<Name>\layout.lua
---------------------------------------------------------------------------
function S.RegisterLayout(folder, layout)
    if type(folder) ~= "string" or type(layout) ~= "table" then
        error("Usage: sUIte.RegisterLayout(addonFolderName, layoutTable)", 2)
    end
    local fmt = tonumber(layout.format) or 0
    if fmt < 1 or fmt > S.FORMAT then
        S.Warn("fmt:" .. folder, folder .. " uses export format " .. tostring(layout.format)
            .. ", but this version of sUIte understands format 1 to " .. S.FORMAT .. ". Please update sUIte.")
        return
    end
    layout.folder = folder
    layout.kind = layout.kind or "layout"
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
    if S.built then S.OnLateLayout(layout) end
end

function S.RegisterDesign(name, layout)
    if type(name) ~= "string" or name == "" or type(layout) ~= "table" then
        error("Usage: sUIte.RegisterDesign(designName, designTable)", 2)
    end
    layout.kind = "design"
    layout.id = nil
    layout.designName = name
    layout.name = layout.name or name
    S.RegisterLayout("sUIte\\Designs\\" .. name, layout)
end

---------------------------------------------------------------------------
-- Which designs are active
---------------------------------------------------------------------------
local orderCounter = 0

function S.IsActive(layout)
    return sUIteDB.activeSet ~= nil and sUIteDB.activeSet[layout.key] == true
end

local function MarkActive(layout, on)
    if on then
        sUIteDB.activeSet[layout.key] = true
        orderCounter = orderCounter + 1
        sUIteDB.activeOrder[layout.key] = sUIteDB.activeOrder[layout.key] or ((time and time() or 0) + orderCounter / 1000)
    else
        sUIteDB.activeSet[layout.key] = nil
        sUIteDB.activeOrder[layout.key] = nil
    end
end

local function ActiveCount()
    local n = 0
    for _, l in ipairs(S.layouts) do
        if S.IsActive(l) then n = n + 1 end
    end
    return n
end

-- The default when nothing is chosen yet: the most recently exported design, or the first layout.
local function DefaultLayout()
    local best
    for _, l in ipairs(S.layouts) do
        if l.kind == "design" and (not best or (tonumber(l.exportedAt) or 0) > (tonumber(best.exportedAt) or 0)) then
            best = l
        end
    end
    return best or S.layouts[1]
end

-- Turns one design on or off, right away (not in combat).
function S.SetActive(layout, on)
    if InCombatLockdown() then
        S.Print("You can't change designs in combat.")
        return false
    end
    MarkActive(layout, on)
    return S.ApplyActive()
end

-- /suite layouts, /suite list: use only this one (saved as the "one whole UI" choice).
function S.Activate(layout)
    if InCombatLockdown() then return false end
    if S.SetChoice then return S.SetChoice({ mode = "ui", ui = layout.key }) end
    for _, l in ipairs(S.layouts) do MarkActive(l, false) end
    MarkActive(layout, true)
    return S.ApplyActive()
end

function S.SwitchLayout(layout)
    if S.IsActive(layout) and ActiveCount() == 1 then
        S.Print("'" .. layout.name .. "' is already in use.")
        return
    end
    if InCombatLockdown() then
        S.Print("You can't switch layouts in combat.")
        return
    end
    if S.Activate(layout) then
        S.Print("Now using only '" .. layout.name .. "'. Type /suite designs to use several at once.")
    else
        S.Print("Could not switch right now. Try again out of combat.")
    end
end

-- A layout registered after start-up (a load-on-demand addon): use it if nothing is shown.
function S.OnLateLayout(layout)
    if ActiveCount() == 0 and not InCombatLockdown() then
        MarkActive(layout, true)
        S.ApplyActive()
    end
end

---------------------------------------------------------------------------
-- Choosing designs (sUIte 0.6.0): per UI or per widget, saved per character.
--
-- Every parent has one or more MAIN slots (S.MainSlots): what it is, from its type ("Buff Bar"
-- -> "buffs", "Player Frame" -> "frame.player", one "actionbar.<bar>" per action bar layer,
-- window skins by their Blizzard frame, "custom:<design>/<id>" for anything else, which never
-- conflicts). The choice (sUIteDB.choices[<character>]) is
--   { mode = "ui", ui = <layout key> }                    one whole design, every other one off
--   { mode = "widget", slots = { [slot] = <layout key> | "none" } }   per slot
-- plus known = { [layout key] = true } (the designs the player has seen in the chooser: a new
-- one opens it again). Parents of a design in use whose slot went to another design (or "none")
-- are fully unloaded: hidden, key bindings and widget updates off, Blizzard frames given back.
---------------------------------------------------------------------------
local TYPE_SLOT = {
    ["player frame"] = "frame.player", ["target frame"] = "frame.target", ["target of target frame"] = "frame.targettarget",
    ["focus frame"] = "frame.focus", ["focus target frame"] = "frame.focustarget", ["pet frame"] = "frame.pet",
    ["party frames"] = "group.party", ["raid frames"] = "group.raid", ["boss frames"] = "group.boss",
    ["arena frames"] = "group.arena", ["buff bar"] = "buffs", ["debuff bar"] = "debuffs",
    ["quest tracker"] = "questtracker", ["damage meter"] = "meter", ["healing meter"] = "meter",
    ["threat meter"] = "threat", ["chat widget"] = "chat", ["mini map"] = "minimap", ["micro menu"] = "micromenu",
    ["bag bar"] = "bags", ["pet bar"] = "actionbar.pet", ["stance bar"] = "actionbar.stance",
    ["settings window"] = "settings", ["bag window"] = "onebag", ["xp bar"] = "xpbar", ["reputation bar"] = "repbar",
}
local KIND_SLOT = { questlist = "questtracker", meter = "meter", chat = "chat", micromenu = "micromenu", bags = "bags",
    minimap = "minimap", map = "minimap", bagitems = "onebag" }
S.TYPE_SLOT = TYPE_SLOT

local function ParentId(p) return tostring(p.id or p.name or "?") end

-- The main slots of a parent (list, the first is the parent's own; cached on the parent table).
function S.MainSlots(layout, p)
    if type(p.sUIteMain) == "table" then return p.sUIteMain end
    local list, seen = {}, {}
    local function add(s) if s and not seen[s] then seen[s] = true; list[#list + 1] = s end end
    local t = tostring(p.type or ""):lower()
    local layers = type(p.layers) == "table" and p.layers or {}
    if type(p.skin) == "table" then
        local names = S.Skins and S.Skins.Names and S.Skins.Names(p) or {}
        add("skin." .. tostring(names[1] or (t ~= "" and t) or ParentId(p)))
    elseif p.settings then
        add("settings")
    else
        if TYPE_SLOT[t] then
            add(TYPE_SLOT[t])
        elseif t == "cast bar" then
            add("castbar." .. tostring(type(p.unit) == "string" and p.unit:lower() or "player"))
        elseif t ~= "action bars" then
            local g = type(p.group) == "string" and p.group:lower() or nil
            local u = type(p.unit) == "string" and p.unit:lower() or nil
            if g and g ~= "" then add("group." .. g)
            elseif u and u ~= "" then add("frame." .. u) end
        end
        local index = 0
        for _, l in ipairs(layers) do
            local k = tostring(l.kind or ""):lower()
            if k == "actionbar" then
                index = index + 1
                local bar = S.ActionBars and S.ActionBars.ResolveBar(l, index) or index
                add("actionbar." .. tostring(bar))
            end
        end
        if #list == 0 then
            for _, l in ipairs(layers) do
                local k = tostring(l.kind or ""):lower()
                if k == "aura" and S.Widgets and S.Widgets.AuraFilter then
                    local ok, f = pcall(S.Widgets.AuraFilter, l, p.type)
                    add((ok and f == "HARMFUL") and "debuffs" or "buffs")
                elseif KIND_SLOT[k] then
                    add(KIND_SLOT[k])
                end
                if #list > 0 then break end
            end
        end
        if #list == 0 then add("custom:" .. tostring(layout.key) .. "/" .. ParentId(p)) end
    end
    p.sUIteMain = list
    return list
end

-- Is this parent only action bars (its slots are all "actionbar.*")?
local function OnlyBars(slots)
    for _, s in ipairs(slots) do
        if not s:find("^actionbar%.") then return false end
    end
    return #slots > 0
end

function S.CharKey()
    local n = UnitName and UnitName("player") or nil
    local r = GetRealmName and GetRealmName() or nil
    n = type(n) == "string" and n or "?"
    if type(r) == "string" and r ~= "" then n = n .. "-" .. r end
    return n
end

function S.Choice()
    if type(sUIteDB) ~= "table" or type(sUIteDB.choices) ~= "table" then return nil end
    local c = sUIteDB.choices[S.CharKey()]
    if type(c) ~= "table" then return nil end
    return c
end

function S.LayoutByKey(key)
    for _, l in ipairs(S.layouts) do
        if l.key == key then return l end
    end
    return nil
end

-- Does the chooser need to be shown (several designs, and no choice yet or a new design)?
function S.NeedsChoice()
    if #S.layouts < 2 then return false end
    local c = S.Choice()
    if not c then return true end
    for _, l in ipairs(S.layouts) do
        if not (type(c.known) == "table" and c.known[l.key]) then return true end
    end
    return false
end

-- In per-widget mode: is this parent picked? (A slot nobody picked yet: yes, if its design is in use.)
function S.ParentChosen(layout, p, c)
    c = c or S.Choice()
    if not c or c.mode ~= "widget" or type(c.slots) ~= "table" then return true end
    local slots = S.MainSlots(layout, p)
    local check = OnlyBars(slots) and slots or { slots[1] }
    for _, s in ipairs(check) do
        local v = c.slots[s]
        if v == nil or v == layout.key then return true end
    end
    return false
end

-- In per-widget mode: is this action bar (layer) picked from this design?
function S.BarChosen(layout, bar)
    local c = S.Choice()
    if not c or c.mode ~= "widget" or type(c.slots) ~= "table" then return true end
    local v = c.slots["actionbar." .. tostring(bar)]
    return v == nil or v == layout.key
end

-- The packs of a design (export `packs`; without them one "UI" pack with every parent).
function S.PacksOf(layout)
    local list = {}
    if type(layout.packs) == "table" then
        for _, pk in ipairs(layout.packs) do
            if type(pk) == "table" and type(pk.parents) == "table" then list[#list + 1] = pk end
        end
    end
    if #list == 0 then
        local ids = {}
        for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do ids[#ids + 1] = ParentId(p) end
        list[1] = { id = "ui", name = layout.name, kind = "UI", parents = ids }
    end
    return list
end

-- Every slot any design provides: { slot =, label =, rank =, providers = { { layout =, p = }, ... } }, sorted.
local SLOT_RANK = { frame = 1, group = 2, castbar = 3, actionbar = 4, buffs = 5, debuffs = 5, questtracker = 6,
    meter = 6, threat = 6, chat = 6, minimap = 6, micromenu = 6, bags = 6, xpbar = 6, repbar = 6, settings = 7,
    onebag = 7, skin = 8, custom = 9 }
function S.ChoiceRows()
    local rows, byslot = {}, {}
    for _, layout in ipairs(S.layouts) do
        for _, p in ipairs(type(layout.parents) == "table" and layout.parents or {}) do
            for _, s in ipairs(S.MainSlots(layout, p)) do
                local r = byslot[s]
                if not r then
                    local head = s:match("^([%a]+)") or s
                    r = { slot = s, rank = SLOT_RANK[head] or 6, providers = {} }
                    if head == "custom" or head == "skin" then
                        r.label = tostring(p.name or p.type or p.id) .. (head == "custom" and (" (" .. layout.name .. ")") or "")
                    else
                        r.label = S.SlotLabel(s)
                    end
                    byslot[s] = r
                    rows[#rows + 1] = r
                end
                local dup = false
                for _, e in ipairs(r.providers) do if e.layout == layout then dup = true end end
                if not dup then r.providers[#r.providers + 1] = { layout = layout, p = p } end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.label < b.label
    end)
    return rows
end

-- Saves a choice for this character and uses it now (out of combat; else when combat ends).
function S.SetChoice(c)
    if type(c) ~= "table" then return false end
    sUIteDB.choices = sUIteDB.choices or {}
    c.known = {}
    for _, l in ipairs(S.layouts) do c.known[l.key] = true end
    if c.mode ~= "widget" then c.mode = "ui"; c.slots = nil end
    if c.mode == "widget" then c.slots = type(c.slots) == "table" and c.slots or {} end
    sUIteDB.choices[S.CharKey()] = c
    S.UseChoice(c)
    return S.ApplyActive(true)
end

-- Marks the designs a choice uses as active (nothing else), without rebuilding.
function S.UseChoice(c)
    c = c or S.Choice()
    if not c then return end
    local want = {}
    if c.mode == "widget" and type(c.slots) == "table" then
        for _, key in pairs(c.slots) do
            if key ~= "none" and S.LayoutByKey(key) then want[key] = true end
        end
        -- slots nobody picked yet keep the designs that already provide them (none, if none)
    else
        local l = S.LayoutByKey(c.ui) or DefaultLayout()
        if l then want[l.key] = true end
    end
    for _, l in ipairs(S.layouts) do
        local on = want[l.key] == true
        if on ~= S.IsActive(l) then MarkActive(l, on) end
    end
end

---------------------------------------------------------------------------
-- Conflicts: two active designs that provide the same slot.
-- A slot is something only one frame should do: "frame.player" (a player unit
-- frame), "uf.player.health" (a bar tracking the player's health), "group.party",
-- "actionbar", "minimap", "settings". The exporter lists them per parent
-- (`slots`); for format 1 layouts they are worked out here.
---------------------------------------------------------------------------
local SLOT_UNITS = {
    player = "Player", target = "Target", targettarget = "Target of Target", focus = "Focus",
    focustarget = "Focus Target", pet = "Pet",
}
local SLOT_STATS = {
    health = "Health", power = "Resource", cast = "Cast Bar", threat = "Threat", xp = "XP",
    ["xp.rested"] = "Rested XP", reputation = "Reputation",
}

function S.SlotLabel(slot)
    local u = slot:match("^frame%.(.+)$")
    if u then return (SLOT_UNITS[u] or u) .. " frame" end
    local g = slot:match("^group%.(.+)$")
    if g then return g:sub(1, 1):upper() .. g:sub(2) .. " frames" end
    local unit, stat = slot:match("^uf%.([^%.]+)%.(.+)$")
    if unit then
        local un = SLOT_UNITS[unit] or (unit:sub(1, 1):upper() .. unit:sub(2))
        return un .. " " .. (SLOT_STATS[stat] or stat) .. " bar"
    end
    if slot == "actionbar" then return "Action bars" end
    local bar = slot:match("^actionbar%.(.+)$")
    if bar == "pet" then return "Pet bar" end
    if bar == "stance" then return "Stance bar" end
    if bar then return "Action bar " .. bar end
    if slot == "minimap" then return "Minimap" end
    if slot == "settings" then return "Settings window" end
    if slot == "chat" then return "Chat" end
    if slot == "micromenu" then return "Micro menu" end
    if slot == "bags" then return "Bag buttons" end
    local named = { buffs = "Buffs", debuffs = "Debuffs", questtracker = "Quest tracker", meter = "Damage meter",
        threat = "Threat meter", onebag = "Bag window", xpbar = "XP bar", repbar = "Reputation bar" }
    if named[slot] then return named[slot] end
    local cast = slot:match("^castbar%.(.+)$")
    if cast then return (SLOT_UNITS[cast] or cast) .. " cast bar" end
    local custom = slot:match("^custom:.-/([^/]+)$")
    if custom then return "Custom: " .. custom end
    local skin = slot:match("^skin%.(.+)$")
    if skin then return "Window skin (" .. skin .. ")" end
    return slot
end

function S.SlotsOf(p)
    if p.sUIteSlots then return p.sUIteSlots end
    local set = {}
    if type(p.slots) == "table" then
        for _, s in ipairs(p.slots) do set[s] = true end
        -- "actionbar" is split per Blizzard bar: two designs with bar 1 conflict, bar 1 and bar 2 don't
        if set.actionbar and S.ActionBars then
            set.actionbar = nil
            local index = 0
            for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
                if tostring(l.kind or ""):lower() == "actionbar" then
                    index = index + 1
                    set["actionbar." .. tostring(S.ActionBars.ResolveBar(l, index))] = true
                end
            end
            if index == 0 then set.actionbar = true end
        end
    else
        local unit = type(p.unit) == "string" and p.unit:lower() or nil
        if unit then set["frame." .. unit] = true end
        for _, l in ipairs(type(p.layers) == "table" and p.layers or {}) do
            if l.kind == "bar" and type(l.bind) == "string" then
                local u, stat = l.bind:lower():match("^([^%.]+)%.([^%.]+)")
                if u == "unit" then u = unit end
                if u and stat then set["uf." .. u .. "." .. stat] = true end
            elseif l.kind == "bar" and type(l.source) == "string" then
                set[l.source] = true
            end
        end
    end
    p.sUIteSlots = set
    return set
end

function S.ComputeConflicts()
    local owners = {}   -- slot -> list of { layout, p }
    local choice = S.Choice()
    local perWidget = choice and choice.mode == "widget" and type(choice.slots) == "table"
    for _, layout in ipairs(S.layouts) do
        if type(layout.parents) == "table" then
            for _, p in ipairs(layout.parents) do p.sUIteSuppressed = nil; p.sUIteUnchosen = nil end
        end
        if S.IsActive(layout) and type(layout.parents) == "table" then
            for _, p in ipairs(layout.parents) do
                -- a parent that is turned off (disabled in the designer) provides nothing
                local off = p.disabled and S.IsParentOff(layout.key .. "/" .. tostring(p.id or p.name), p)
                local slots
                if perWidget then
                    -- per widget: only the slots picked from this design (or not picked yet) count
                    slots = {}
                    if S.ParentChosen(layout, p, choice) then
                        for _, s in ipairs(S.MainSlots(layout, p)) do
                            local v = choice.slots[s]
                            if v == nil or v == layout.key then slots[s] = true end
                        end
                    else
                        p.sUIteSuppressed, p.sUIteUnchosen = true, true
                    end
                else
                    slots = {}
                    for s in pairs(S.SlotsOf(p)) do slots[s] = true end
                    for _, s in ipairs(S.MainSlots(layout, p)) do slots[s] = true end
                end
                for slot in pairs(off and {} or slots) do
                    owners[slot] = owners[slot] or {}
                    table.insert(owners[slot], { layout = layout, p = p })
                end
            end
        end
    end
    local byPair, list = {}, {}
    for slot, entries in pairs(owners) do
        for i = 1, #entries do
            for j = i + 1, #entries do
                local a, b = entries[i], entries[j]
                if a.layout ~= b.layout then
                    if a.layout.key > b.layout.key then a, b = b, a end
                    local key = a.layout.key .. "/" .. tostring(a.p.id or a.p.name) .. "|"
                        .. b.layout.key .. "/" .. tostring(b.p.id or b.p.name)
                    local c = byPair[key]
                    if not c then
                        c = { a = a, b = b, slots = {}, key = key }
                        byPair[key] = c
                        list[#list + 1] = c
                    end
                    table.insert(c.slots, slot)
                end
            end
        end
    end
    table.sort(list, function(x, y) return x.key < y.key end)
    local unresolved = 0
    for _, c in ipairs(list) do
        table.sort(c.slots)
        local winner
        for _, slot in ipairs(c.slots) do
            local w = sUIteDB.winner[slot]
            if w == c.a.layout.key then winner = c.a elseif w == c.b.layout.key then winner = c.b end
        end
        -- a parent that hides others like it wins against one that doesn't (no window needed)
        if not winner then
            local ha, hb = c.a.p.hideOthers == true, c.b.p.hideOthers == true
            if ha ~= hb then winner = ha and c.a or c.b end
        end
        c.resolved = winner ~= nil
        if not winner then
            unresolved = unresolved + 1
            -- Until the player chooses, the design that was turned on first wins.
            local oa = sUIteDB.activeOrder[c.a.layout.key] or math.huge
            local ob = sUIteDB.activeOrder[c.b.layout.key] or math.huge
            winner = (oa <= ob) and c.a or c.b
        end
        c.winner = winner
        local loser = winner == c.a and c.b or c.a
        loser.p.sUIteSuppressed = true
    end
    S.conflicts = list
    S.unresolved = unresolved
    return list
end

-- The player picked `entry` (c.a or c.b) for conflict c.
function S.ChooseWinner(c, entry)
    for _, slot in ipairs(c.slots) do sUIteDB.winner[slot] = entry.layout.key end
    return S.ApplyActive(true)
end

---------------------------------------------------------------------------
-- Per-frame settings (Settings window): hidden and scale
---------------------------------------------------------------------------
-- Is a parent turned off: hidden in the settings window, or disabled in the designer
-- (exported with disabled = true) and not turned on in the settings window since.
function S.IsParentOff(key, def)
    if sUIteDB.parentHidden[key] then return true end
    if type(def) == "table" and def.disabled and not (sUIteDB.parentShown and sUIteDB.parentShown[key]) then return true end
    return false
end

-- Turns a parent on or off (saved per character).
function S.SetParentShown(key, def, on)
    sUIteDB.parentShown = sUIteDB.parentShown or {}
    if on then
        sUIteDB.parentHidden[key] = nil
        if type(def) == "table" and def.disabled then sUIteDB.parentShown[key] = true end
    else
        sUIteDB.parentHidden[key] = true
        sUIteDB.parentShown[key] = nil
    end
end

-- The parent table for a frame key ("<layout key>/<parent id>"), or nil.
function S.DefByKey(key)
    for _, layout in ipairs(S.layouts) do
        for _, f in ipairs(layout.frames or {}) do
            if f.sUIteKey == key then return f.sUIteDef end
        end
    end
    return nil
end

function S.FrameHidden(f)
    -- A parent drawn outside the page is hidden until something opens it (S.SetOpened).
    -- (A window skin shows with its Blizzard window instead.)
    if f.sUIteDef and f.sUIteDef.offscreen and not f.sUIteSkin and not f.sUIteSettings and not S.opened[f.sUIteKey] then
        return true
    end
    if S.IsParentOff(f.sUIteKey, f.sUIteDef) then return true end
    for _, sec in ipairs(f.sUIteSections or {}) do
        if sUIteDB.sectionHidden[sec] then return true end
    end
    return false
end

function S.FrameScale(f)
    local s = tonumber(sUIteDB.parentScale[f.sUIteKey]) or 1
    for _, sec in ipairs(f.sUIteSections or {}) do
        s = s * (tonumber(sUIteDB.sectionScale[sec]) or 1)
    end
    if s < 0.25 then s = 0.25 elseif s > 4 then s = 4 end
    return s
end

-- Opens or closes a parent that lies outside the page ("hidden until opened"). It
-- opens centred on the screen and closes again at the next login.
function S.SetOpened(key, on)
    if InCombatLockdown() then
        S.Print("You can't open or close frames in combat.")
        return false
    end
    S.opened[key] = on and true or nil
    if on then S.SetParentShown(key, S.DefByKey(key), true) end
    return S.ApplyActive(true)
end

function S.IsOpened(key)
    return S.opened[key] == true
end

---------------------------------------------------------------------------
-- Root frames: the design's page (design.width x design.height, 1920x1080 when
-- a layout doesn't say) as a "design screen", scaled to fit the game window
-- with its proportions kept. Designs with different page sizes get one root each.
---------------------------------------------------------------------------
function S.PageSize(layout)
    local d = type(layout) == "table" and type(layout.design) == "table" and layout.design or {}
    local w, h = tonumber(d.width), tonumber(d.height)
    if not w or w < 16 then w = S.DESIGN_W end
    if not h or h < 16 then h = S.DESIGN_H end
    return w, h
end

-- The size and opacity of the whole UI: settings general.scale / general.opacity (Config.lua),
-- or the older saved globalScale.
local function SettingNumber(key, fallback)
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return fallback
end
function S.GlobalScale()
    return SettingNumber("general.scale", tonumber(sUIteDB and sUIteDB.globalScale) or 1)
end
function S.GlobalAlpha()
    return SettingNumber("general.opacity", 1)
end

local function ScaleRoot(root, w, h, extra)
    root:SetScale(math.min(w / root.sUIteW, h / root.sUIteH) * extra)
    root:SetAlpha(S.GlobalAlpha())
end

function S.UpdateRootScale()
    if not S.root then return end
    if InCombatLockdown() then
        -- The roots hold secure unit buttons, so they can't be rescaled in combat.
        S.pendingScale = true
        return
    end
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local extra = S.GlobalScale()
    for _, root in pairs(S.roots) do ScaleRoot(root, w, h, extra) end
end

-- The root frame for a layout's page size (made the first time it is needed).
function S.RootFor(layout)
    local pw, ph = S.PageSize(layout)
    local key = pw .. "x" .. ph
    local root = S.roots[key]
    if root then return root end
    root = CreateFrame("Frame", nil, UIParent)
    root:SetSize(pw, ph)
    root:SetPoint("CENTER")
    root.sUIteW, root.sUIteH = pw, ph
    S.roots[key] = root
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if w and w > 0 and h and h > 0 and not InCombatLockdown() then
        ScaleRoot(root, w, h, S.GlobalScale())
    end
    return root
end

function S.BuildLayout(layout)
    if layout.built then return end
    local ok, err = pcall(S.Render.Layout, layout)
    if not ok then
        S.Warn("layout:" .. layout.folder, "Could not build '" .. layout.name .. "': " .. tostring(err))
    end
    layout.built = true
end

-- The parent frame (with sUIteKey) a widget's frame lives in, or nil.
local function OwnerOf(fr)
    local n = 0
    while type(fr) == "table" and n < 30 do
        if rawget(fr, "sUIteKey") ~= nil then return fr end
        local ok, p = pcall(fr.GetParent, fr)
        if not ok then return nil end
        fr, n = p, n + 1
    end
    return nil
end

-- Widgets (S.Bindings) of parents not in use stop updating: a design that is off, a parent
-- another design provides, or one turned off in the settings. (Only widgets this turned off
-- are turned on again: Controls.lua turns some off for good.)
function S.UnloadWidgets()
    if not (S.Bindings and type(S.Bindings.all) == "table") then return end
    for _, w in ipairs(S.Bindings.all) do
        if w.sUIteOwner == nil then w.sUIteOwner = OwnerOf(w.frame) or false end
        local f = w.sUIteOwner
        if f then
            local def, layout = f.sUIteDef, f.sUIteLayout
            local off = (layout and not S.IsActive(layout)) or (def and def.sUIteSuppressed)
                or S.IsParentOff(f.sUIteKey, def)
            if off and not w.disabled then
                w.disabled, w.sUIteCoreOff = true, true
            elseif not off and w.sUIteCoreOff then
                w.disabled, w.sUIteCoreOff = nil, nil
            end
        end
    end
end

-- Builds, shows and hides frames so the screen matches the active set.
-- Not possible in combat, because unit frames are secure frames.
function S.ApplyActive(quietConflicts)
    if not S.built then return false end
    if InCombatLockdown() then
        S.pendingApply = true
        return false
    end
    S.pendingApply = false
    if S.unlocked then S.Render.SetUnlocked(false, true) end
    -- Blizzard frames: only those no parent in use hides any more are given back (at the end)
    local partial = S.Render.BeginHide and S.Render.EndHide
    if partial then S.Render.BeginHide() else S.Render.RestoreBlizzard() end
    S.ComputeConflicts()
    S.parents = {}
    -- turn off first, then on: a parent of another design that takes over the same Blizzard
    -- frames (minimap, micro buttons, chat) gets them last
    for _, layout in ipairs(S.layouts) do
        if not S.IsActive(layout) and layout.built then S.Render.HideLayout(layout) end
    end
    for _, layout in ipairs(S.layouts) do
        if S.IsActive(layout) then
            S.BuildLayout(layout)
            S.Render.ShowLayout(layout)
            for _, f in ipairs(layout.frames or {}) do
                if f.sUIteOn and not f.sUIteSettings and not f.sUIteSkin and not f.sUItePartyCell then
                    S.parents[#S.parents + 1] = f
                end
            end
            S.Render.HideReplaced(layout)
        end
    end
    if partial then S.Render.EndHide() end
    S.UnloadWidgets()
    pcall(S.Bindings.RefreshAll)
    if S.ActionBars and S.ActionBars.ApplyCollapse then pcall(S.ActionBars.ApplyCollapse) end
    if S.Settings and S.Settings.Refresh then pcall(S.Settings.Refresh) end
    if S.Designs and S.Designs.Refresh then pcall(S.Designs.Refresh) end
    if S.unresolved and S.unresolved > 0 and not quietConflicts and S.Designs and not S.NeedsChoice() then
        S.After(1, function()
            if not InCombatLockdown() then pcall(S.Designs.ShowConflicts) end
        end)
    end
    return true
end

function S.TryBuild()
    if InCombatLockdown() then
        S.pendingBuild = true
        S.Print("You are in combat. Your design will appear when combat ends.")
        return
    end
    S.pendingBuild = false

    if not S.root then
        S.root = CreateFrame("Frame", "sUIteRoot", UIParent)
        S.root:SetSize(S.DESIGN_W, S.DESIGN_H)
        S.root:SetPoint("CENTER")
        S.root.sUIteW, S.root.sUIteH = S.DESIGN_W, S.DESIGN_H
        S.roots[S.DESIGN_W .. "x" .. S.DESIGN_H] = S.root
    end
    S.UpdateRootScale()
    S.built = true

    if #S.layouts == 0 then
        S.Print("No design found. Export one from sUIte Designer (it goes to Interface\\AddOns\\sUIte\\Designs).")
        return
    end

    -- Saved choice: which designs are active. Older saves had one "active" layout.
    local firstTime = false
    if sUIteDB.activeSet == nil then
        sUIteDB.activeSet = {}
        if sUIteDB.active then
            for _, l in ipairs(S.layouts) do
                if l.key == sUIteDB.active then MarkActive(l, true) end
            end
        end
        firstTime = true
    end
    sUIteDB.seen = sUIteDB.seen or {}
    sUIteDB.choices = sUIteDB.choices or {}
    if S.Choice() then
        -- the player's choice (a design that appeared since stays off until chosen)
        S.UseChoice()
    elseif #S.layouts == 1 then
        if ActiveCount() == 0 then MarkActive(S.layouts[1], true) end
    elseif ActiveCount() ~= 1 then
        -- several designs and no choice yet: one whole UI (the newest export) until the player
        -- chooses, never two at once (0.5 turned every new design on, so they overlapped)
        local d = DefaultLayout()
        for _, l in ipairs(S.layouts) do
            if S.IsActive(l) and l ~= d then MarkActive(l, false) end
        end
        if d and not S.IsActive(d) then MarkActive(d, true) end
    end
    if ActiveCount() == 0 then
        local d = DefaultLayout()
        if d then MarkActive(d, true) end
    end
    for _, l in ipairs(S.layouts) do sUIteDB.seen[l.key] = true end

    S.ApplyActive(true)
    pcall(S.Bindings.DetectPercentScale)
    if S.NeedsChoice() then S.PromptChoice() end
end

-- Opens the design chooser (now, or when combat ends).
function S.PromptChoice()
    if InCombatLockdown() then S.pendingChooser = true return end
    S.pendingChooser = false
    S.After(1, function()
        if InCombatLockdown() then S.pendingChooser = true return end
        if not (S.Designs and S.Designs.ShowChooser and pcall(S.Designs.ShowChooser, true)) then
            S.Print("Several designs are installed. Type /suite designs to choose which to use.")
        end
    end)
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
events:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(events.RegisterEvent, events, "EDIT_MODE_LAYOUTS_UPDATED")
pcall(events.RegisterEvent, events, "ADDON_ACTION_BLOCKED")
pcall(events.RegisterEvent, events, "ADDON_ACTION_FORBIDDEN")

---------------------------------------------------------------------------
-- Blocked actions (/suite taint): the game reports a protected call it refused with
-- ADDON_ACTION_BLOCKED (only in combat) or ADDON_ACTION_FORBIDDEN (never allowed to addons: the
-- "sUIte has been blocked from an action only available to the Blizzard UI" window), naming the
-- addon whose code tainted the call and the function. The last ones are kept (also across a
-- /reload, in sUIteDB.taintLog) so the player can report them.
---------------------------------------------------------------------------
S.taintLog = {}
function S.OnActionBlocked(event, addon, fn)
    if addon ~= ADDON_NAME then return end
    local e = { event = event, fn = tostring(fn or "?"), combat = InCombatLockdown() and true or false,
        at = date and date("%H:%M:%S") or "", version = S.VERSION }
    if debugstack then
        local ok, st = pcall(debugstack, 2, 8, 0)
        if ok and type(st) == "string" then e.stack = st end
    end
    table.insert(S.taintLog, e)
    while #S.taintLog > 20 do table.remove(S.taintLog, 1) end
    if type(sUIteDB) == "table" then
        sUIteDB.taintLog = sUIteDB.taintLog or {}
        table.insert(sUIteDB.taintLog, e)
        while #sUIteDB.taintLog > 10 do table.remove(sUIteDB.taintLog, 1) end
    end
    S.Warn("taint:" .. e.fn, "The game blocked " .. e.fn .. " (" .. (event == "ADDON_ACTION_FORBIDDEN" and "forbidden"
        or "in combat") .. "). Type /suite taint for details and please report it.")
end

function S.PrintTaint(arg)
    local log = S.taintLog
    if #log == 0 and type(sUIteDB) == "table" and type(sUIteDB.taintLog) == "table" then log = sUIteDB.taintLog end
    if arg == "clear" then
        S.taintLog = {}
        if type(sUIteDB) == "table" then sUIteDB.taintLog = {} end
        S.Print("Blocked-action log cleared.")
        return
    end
    if #log == 0 then
        S.Print("The game has not blocked anything sUIte did.")
        return
    end
    local e = log[#log]
    S.Print("Last blocked action: |cffffb000" .. e.fn .. "|r (" .. tostring(e.event) .. ", "
        .. (e.combat and "in combat" or "out of combat") .. ", " .. tostring(e.at) .. ", sUIte " .. tostring(e.version) .. ")")
    if #log > 1 then
        local seen, names = {}, {}
        for i = #log - 1, 1, -1 do
            local n = log[i].fn
            if not seen[n] then seen[n] = true; names[#names + 1] = n end
        end
        print("   Earlier: " .. table.concat(names, ", "))
    end
    if e.stack and arg == "stack" then print(e.stack) elseif e.stack then print("   Type /suite taint stack for the call stack.") end
end

-- Blizzard may move or show frames a design replaces after login (Edit Mode layouts,
-- the classic action bar code): look again a little later.
local function ReHideSoon()
    if not S.built then return end
    for _, delay in ipairs({ 0.2, 1.5, 4 }) do
        S.After(delay, function() if S.Render and S.Render.ReHide then pcall(S.Render.ReHide) end end)
    end
end

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        pcall(S.OnActionBlocked, event, arg1, arg2)
    elseif event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            sUIteDB = sUIteDB or {}
            sUIteDB.offsets = sUIteDB.offsets or {}
            sUIteDB.activeOrder = sUIteDB.activeOrder or {}
            sUIteDB.winner = sUIteDB.winner or {}
            sUIteDB.parentHidden = sUIteDB.parentHidden or {}
            sUIteDB.parentShown = sUIteDB.parentShown or {}
            sUIteDB.parentScale = sUIteDB.parentScale or {}
            sUIteDB.sectionHidden = sUIteDB.sectionHidden or {}
            sUIteDB.sectionScale = sUIteDB.sectionScale or {}
            if sUIteDB.hideBlizzard == nil then sUIteDB.hideBlizzard = true end
        end
    elseif event == "PLAYER_LOGIN" then
        S.TryBuild()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "EDIT_MODE_LAYOUTS_UPDATED" then
        ReHideSoon()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if S.pendingBuild then S.TryBuild() end
        if S.pendingApply then S.ApplyActive() end
        if S.Render and S.Render.ReHide then pcall(S.Render.ReHide) end
        if S.pendingChooser then S.PromptChoice() end
        if S.pendingScale then
            S.pendingScale = false
            S.UpdateRootScale()
        end
    else -- UI_SCALE_CHANGED, DISPLAY_SIZE_CHANGED
        S.UpdateRootScale()
    end
end)

---------------------------------------------------------------------------
-- Slash commands: /suite
---------------------------------------------------------------------------
local HELP = {
    "|cff36a6aa/suite designs|r - choose the design to use: one whole UI, or per widget",
    "|cff36a6aa/suite conflicts|r - compare designs that both provide the same frame or bar",
    "|cff36a6aa/suite settings|r - open or close the settings window",
    "|cff36a6aa/suite layouts|r - use only one design or layout (a window)",
    "|cff36a6aa/suite list|r - list designs and layouts in chat; /suite list <number or name> uses only that one",
    "|cff36a6aa/suite unlock|r - move frames with the mouse",
    "|cff36a6aa/suite lock|r - stop moving frames",
    "|cff36a6aa/suite reset|r - put every frame back where it was designed",
    "|cff36a6aa/suite blizzard|r - show or hide the default Blizzard frames your designs replace",
    "|cff36a6aa/suite taint|r - show the last action the game blocked for sUIte (/suite taint clear)",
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
        for _, layout in ipairs(S.layouts) do
            for _, f in ipairs(layout.frames or {}) do S.Render.Position(f) end
        end
        S.Print("All frames are back in their designed places.")
    elseif cmd == "designs" or cmd == "design" then
        if #S.layouts == 0 then S.Print("No designs loaded.") return end
        local ok, err = false, "no chooser"
        if S.Designs and S.Designs.ShowChooser then ok, err = pcall(S.Designs.ShowChooser) end
        if not ok then
            S.Debug("Chooser: " .. tostring(err))
            SlashCmdList.SUITE("list")
        end
    elseif cmd == "taint" or cmd == "blocked" then
        S.PrintTaint((msg:match("^%s*%S+%s+(%S+)") or ""):lower())
    elseif cmd == "conflicts" or cmd == "conflict" then
        if not S.built then return end
        S.ComputeConflicts()
        if #S.conflicts == 0 then S.Print("The designs in use don't conflict.") return end
        if not (S.Designs and pcall(S.Designs.ShowConflicts, true)) then S.Print("Could not open the window.") end
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        if not (S.Settings and S.Settings.Toggle) then return end
        local ok, err = pcall(S.Settings.Toggle)
        if not ok then S.Print("Could not open the settings window: " .. tostring(err)) end
    elseif cmd == "layouts" or cmd == "layout" then
        if #S.layouts == 0 then S.Print("No layouts loaded.") return end
        if not (S.Picker and pcall(S.Picker.Show)) then SlashCmdList.SUITE("list") end
    elseif cmd == "list" or cmd == "preset" or cmd == "presets" then
        if #S.layouts == 0 then S.Print("No designs loaded.") return end
        local arg = (msg:match("^%s*%S+%s+(.-)%s*$") or ""):lower()
        if arg == "" then
            S.Print("Designs and layouts:")
            for i, layout in ipairs(S.layouts) do
                local mark = S.IsActive(layout) and " |cff36a6aa<- in use|r" or ""
                print("   " .. i .. ". " .. layout.name .. "  |cff8b9aa6(" .. layout.folder .. ")|r" .. mark)
            end
            print("   Type |cff36a6aa/suite list 2|r to use only that one, or |cff36a6aa/suite designs|r to choose several.")
            return
        end
        local pick = S.layouts[tonumber(arg) or 0]
        if not pick then
            for _, layout in ipairs(S.layouts) do
                if layout.name:lower() == arg or tostring(layout.id or ""):lower() == arg then pick = layout end
            end
        end
        if not pick then S.Print("Nothing called '" .. arg .. "'. Type /suite list to see them all.") return end
        S.SwitchLayout(pick)
    elseif cmd == "blizzard" then
        if InCombatLockdown() then S.Print("You can't do that in combat.") return end
        sUIteDB.hideBlizzard = not sUIteDB.hideBlizzard
        S.ApplyActive(true)
        S.Print("The Blizzard frames your designs replace are now "
            .. (sUIteDB.hideBlizzard and "hidden." or "shown."))
    elseif cmd == "debug" then
        sUIteDB.debug = not sUIteDB.debug
        S.Print("Debug messages " .. (sUIteDB.debug and "on." or "off."))
    else
        S.Print("version " .. S.VERSION .. ". Commands:")
        for _, line in ipairs(HELP) do print("   " .. line) end
    end
end
